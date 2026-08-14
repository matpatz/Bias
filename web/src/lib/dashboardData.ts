import { useEffect, useState } from "react"

import { isPlanName, type PlanName } from "./plans"
import { supabase } from "./supabase"

export type UsageRow = {
  usage_date: string
  request_count: number
}

export type DashboardData = {
  plan: PlanName
  todayCount: number
  totalCount: number
  recent: UsageRow[]
  loading: boolean
}

const emptyData: DashboardData = { plan: "free", todayCount: 0, totalCount: 0, recent: [], loading: true }

export function useDashboardData(userId: string): DashboardData {
  const [data, setData] = useState<DashboardData>(emptyData)

  useEffect(() => {
    if (!userId) {
      return
    }
    let cancelled = false

    async function load() {
      let plan: PlanName = "free"
      let todayCount = 0
      let totalCount = 0
      let recent: UsageRow[] = []

      if (supabase) {
        const [profileResult, usageResult] = await Promise.all([
          supabase.from("profiles").select("plan").eq("user_id", userId).maybeSingle(),
          supabase.from("usage").select("usage_date, request_count").eq("user_id", userId),
        ])

        if (!cancelled && !profileResult.error && profileResult.data && isPlanName(profileResult.data.plan)) {
          plan = profileResult.data.plan
        }
        if (!cancelled && !usageResult.error && usageResult.data) {
          const today = new Date().toISOString().slice(0, 10)
          recent = usageResult.data
            .slice()
            .sort((a, b) => b.usage_date.localeCompare(a.usage_date))
            .slice(0, 10)
          for (const row of usageResult.data) {
            totalCount += row.request_count
            if (row.usage_date === today) {
              todayCount += row.request_count
            }
          }
        }
      }

      if (!cancelled) {
        setData({ plan, todayCount, totalCount, recent, loading: false })
      }
    }

    void load()
    return () => {
      cancelled = true
    }
  }, [userId])

  return data
}
