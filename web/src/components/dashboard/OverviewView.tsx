import type { User } from "@supabase/supabase-js"

import type { DashboardData } from "@/lib/dashboardData"
import { PLANS } from "@/lib/plans"

function SummaryCard({ label, title, sub }: { label: string; title: string; sub: string }) {
  return (
    <div className="rounded-xl border border-white/10 bg-card p-5">
      <p className="text-xs font-medium uppercase tracking-wide text-white/50">{label}</p>
      <p className="mt-2 text-2xl font-semibold text-white">{title}</p>
      <p className="mt-1 text-sm text-muted-foreground">{sub}</p>
    </div>
  )
}

export default function OverviewView({ user, data }: { user: User; data: DashboardData }) {
  const planInfo = PLANS[data.plan]
  const name = user.user_metadata?.full_name || user.email?.split("@")[0] || "there"

  return (
    <div className="mx-auto max-w-4xl px-6 py-10">
      <h1 className="text-xl font-semibold text-white">Welcome back, {name}</h1>
      <p className="mt-1 text-sm text-muted-foreground">Here&rsquo;s where things stand.</p>

      <div className="mt-8 grid gap-4 sm:grid-cols-3">
        <SummaryCard
          label="Plan"
          title={planInfo.label}
          sub={`${planInfo.charLimit.toLocaleString()} chars • ${planInfo.monthlyObfuscations}/month`}
        />
        <SummaryCard
          label="This month"
          title={`${data.monthCount} / ${data.monthlyQuota}`}
          sub="obfuscations used"
        />
        <SummaryCard label="All time" title={String(data.totalCount)} sub="scripts obfuscated" />
      </div>

      <div className="mt-10">
        <h2 className="text-sm font-semibold uppercase tracking-wide text-white/70">Recent Activity</h2>
        {data.recent.length === 0 ? (
          <div className="mt-3 rounded-lg border border-white/10 bg-card p-6 text-center text-sm text-muted-foreground">
            No observations yet
          </div>
        ) : (
          <div className="mt-3 overflow-hidden rounded-lg border border-white/10 bg-card">
            {data.recent.map((row, index) => (
              <div
                key={`${row.usage_date}-${index}`}
                className="flex items-center justify-between border-b border-white/5 px-4 py-2.5 text-sm last:border-b-0"
              >
                <span className="text-white/80">{row.usage_date}</span>
                <span className="text-muted-foreground">
                  {row.request_count} obfuscation{row.request_count === 1 ? "" : "s"}
                </span>
              </div>
            ))}
          </div>
        )}
      </div>
    </div>
  )
}
