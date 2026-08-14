import type { User } from "@supabase/supabase-js"
import { Check } from "lucide-react"
import { toast } from "sonner"

import { Button } from "@/components/ui/button"
import type { DashboardData } from "@/lib/dashboardData"
import { PLANS, type PlanName } from "@/lib/plans"
import { cn } from "@/lib/utils"

const PRICES: Record<PlanName, number> = { free: 0, basic: 7, plus: 14 }

export default function BillingView({ user, data }: { user: User; data: DashboardData }) {
  const currentPlan = data.plan
  const plans: PlanName[] = ["free", "basic", "plus"]

  return (
    <div className="mx-auto max-w-3xl px-6 py-10">
      <div>
        <h1 className="text-xl font-semibold text-white">Billing</h1>
        <p className="mt-1 text-sm text-muted-foreground">Manage your plan and usage limits.</p>
      </div>

      <div className="mt-8 rounded-xl border border-white/10 bg-card p-6">
        <div className="flex items-center justify-between">
          <div>
            <p className="text-xs font-medium uppercase tracking-wide text-white/50">Current plan</p>
            <p className="mt-1 text-2xl font-semibold text-white">{PLANS[currentPlan].label}</p>
            <p className="mt-1 text-sm text-muted-foreground">
              {PLANS[currentPlan].requestsPerDay} requests/day • {PLANS[currentPlan].charLimit.toLocaleString()} chars
              per script
            </p>
          </div>
          <Button variant="outline" className="border-white/20" onClick={() => toast("Billing management is coming soon.")}>
            Manage billing
          </Button>
        </div>
        <div className="mt-4 border-t border-white/10 pt-4 text-sm text-muted-foreground">
          Signed in as <span className="text-white/80">{user.email}</span>. Usage resets daily at midnight.
        </div>
      </div>

      <h2 className="mt-10 text-sm font-semibold uppercase tracking-wide text-white/70">Plans</h2>
      <div className="mt-3 grid gap-4 sm:grid-cols-3">
        {plans.map((plan) => {
          const info = PLANS[plan]
          const isCurrent = plan === currentPlan
          return (
            <div
              key={plan}
              className={cn(
                "flex flex-col rounded-xl border bg-card p-5",
                isCurrent ? "border-white/30 ring-1 ring-white/10" : "border-white/10",
              )}
            >
              <div className="flex items-baseline gap-1">
                <span className="text-2xl font-semibold text-white">${PRICES[plan]}</span>
                {PRICES[plan] > 0 ? <span className="text-sm text-muted-foreground">/ month</span> : null}
              </div>
              <h3 className="mt-1 text-base font-semibold text-white">{info.label}</h3>
              <ul className="mt-4 flex flex-col gap-2 text-sm text-white/70">
                <li className="flex items-center gap-2">
                  <Check className="size-3.5 text-white/50" />
                  {info.requestsPerDay} requests / day
                </li>
                <li className="flex items-center gap-2">
                  <Check className="size-3.5 text-white/50" />
                  {info.charLimit.toLocaleString()} character limit
                </li>
              </ul>
              <Button
                className="mt-5 w-full"
                variant={isCurrent ? "outline" : "default"}
                disabled={isCurrent}
                onClick={() => toast(`${info.label} upgrade is coming soon.`)}
              >
                {isCurrent ? "Current plan" : `Upgrade to ${info.label}`}
              </Button>
            </div>
          )
        })}
      </div>

      <div className="mt-6 rounded-lg border border-white/10 bg-card p-4 text-sm text-muted-foreground">
        Payments are not wired up yet — this page is a preview. Plans and limits are stored in your profile and will be
        enforced as billing goes live.
      </div>
    </div>
  )
}
