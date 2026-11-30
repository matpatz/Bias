import { useCallback, useEffect, useState } from "react"

import { DEFAULT_PLAN, isPlanName, PLANS, type PlanName } from "./plans"
import { supabase } from "./supabase"

export type UsageRow = {
  usage_date: string
  request_count: number
}

export type DashboardData = {
  plan: PlanName
  /** Extra obfuscations from top-up tokens (added to the monthly quota). */
  extraObfuscations: number
  todayCount: number
  /** Obfuscations used this calendar month. */
  monthCount: number
  /** Total obfuscations available this month (plan quota + tokens). */
  monthlyQuota: number
  charLimit: number
  totalCount: number
  recent: UsageRow[]
  loading: boolean
}

const emptyData: DashboardData = {
  plan: DEFAULT_PLAN,
  extraObfuscations: 0,
  todayCount: 0,
  monthCount: 0,
  monthlyQuota: PLANS[DEFAULT_PLAN].monthlyObfuscations,
  charLimit: PLANS[DEFAULT_PLAN].charLimit,
  totalCount: 0,
  recent: [],
  loading: true,
}

export function useDashboardData(userId: string): DashboardData & { reload: () => void } {
  const [data, setData] = useState<DashboardData>(emptyData)
  const [version, setVersion] = useState(0)
  const reload = useCallback(() => setVersion((value) => value + 1), [])

  useEffect(() => {
    if (!userId) {
      return
    }
    let cancelled = false

    async function load() {
      let plan: PlanName = DEFAULT_PLAN
      let extraObfuscations = 0
      let todayCount = 0
      let monthCount = 0
      let totalCount = 0
      let recent: UsageRow[] = []

      if (supabase) {
        const [profileResult, usageResult] = await Promise.all([
          supabase.from("profiles").select("plan, extra_obfuscations").eq("user_id", userId).maybeSingle(),
          supabase.from("usage").select("usage_date, request_count").eq("user_id", userId),
        ])

        if (!cancelled && !profileResult.error && profileResult.data && isPlanName(profileResult.data.plan)) {
          plan = profileResult.data.plan
          extraObfuscations = Number(profileResult.data.extra_obfuscations ?? 0)
        }
        if (!cancelled && !usageResult.error && usageResult.data) {
          const today = new Date().toISOString().slice(0, 10)
          const monthPrefix = today.slice(0, 7)
          recent = usageResult.data
            .slice()
            .sort((a, b) => b.usage_date.localeCompare(a.usage_date))
            .slice(0, 10)
          for (const row of usageResult.data) {
            const count = Number(row.request_count ?? 0)
            totalCount += count
            if (row.usage_date === today) {
              todayCount += count
            }
            if (row.usage_date.startsWith(monthPrefix)) {
              monthCount += count
            }
          }
        }
      }

      const planInfo = PLANS[plan]
      if (!cancelled) {
        setData({
          plan,
          extraObfuscations,
          todayCount,
          monthCount,
          monthlyQuota: planInfo.monthlyObfuscations + extraObfuscations,
          charLimit: planInfo.charLimit,
          totalCount,
          recent,
          loading: false,
        })
      }
    }

    void load()
    return () => {
      cancelled = true
    }
  }, [userId, version])

  return { ...data, reload }
}
