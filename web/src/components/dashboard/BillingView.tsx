import type { User } from "@supabase/supabase-js"

// Purchasing is commented out while Bias is free. Restore these imports together
// with the Top Ups and Plans sections and the purchase dialog below.
// import { useEffect, useState } from "react"
// import { Check, Coins, Loader2 } from "lucide-react"
// import { toast } from "sonner"
// import { Button } from "@/components/ui/button"
// import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog"
// import { Input } from "@/components/ui/input"
// import { Label } from "@/components/ui/label"
// import { formatCents } from "@/lib/plans"
// import { buyTopup, listTopups, type TopupRow } from "@/lib/topups"

import type { DashboardData } from "@/lib/dashboardData"
import { PLANS } from "@/lib/plans"
import { cn } from "@/lib/utils"

// /** Hard ceiling on top-up token balance, enforced server-side in buy_topup. */
// const MAX_TOKEN_BALANCE = 2000

function ProgressBar({ used, total }: { used: number; total: number }) {
  const pct = total > 0 ? Math.min(100, Math.round((used / total) * 100)) : 0
  return (
    <div className="mt-2 h-2 w-full overflow-hidden rounded-full bg-white/10">
      <div
        className={cn("h-full rounded-full", pct >= 100 ? "bg-red-400" : "bg-emerald-400")}
        style={{ width: `${pct}%` }}
      />
    </div>
  )
}

export default function BillingView({ user, data }: { user: User; data: DashboardData }) {
  const planInfo = PLANS[data.plan]
  const used = data.monthCount
  const quota = data.monthlyQuota

  // Purchasing is commented out while Bias is free.
  // const currentPlan = data.plan
  // const plans: PlanName[] = ["free", "basic", "plus"]
  //
  // const [topups, setTopups] = useState<TopupRow[]>([])
  // const [tokens, setTokens] = useState(1)
  // const [confirming, setConfirming] = useState(false)
  // const [buying, setBuying] = useState(false)
  //
  // useEffect(() => {
  //   if (!user.id) {
  //     return
  //   }
  //   void listTopups(user.id)
  //     .then(setTopups)
  //     .catch(() => {
  //       /* best-effort */
  //     })
  // }, [user.id, data.extraObfuscations])
  //
  // const totalPriceCents = tokens * planInfo.tokenPriceCents
  // const remainingTokens = Math.max(0, MAX_TOKEN_BALANCE - data.extraObfuscations)
  // const maxBuyable = Math.min(100, remainingTokens)
  //
  // async function confirmPurchase() {
  //   if (tokens < 1) {
  //     toast.error("Enter at least 1 token")
  //     return
  //   }
  //   setBuying(true)
  //   try {
  //     await buyTopup(tokens)
  //     toast.success(`Added ${tokens} top-up token${tokens === 1 ? "" : "s"}`)
  //     setConfirming(false)
  //     onChanged()
  //   } catch (error) {
  //     const message = error instanceof Error ? error.message : String(error)
  //     toast.error(`Purchase failed: ${message}`)
  //   } finally {
  //     setBuying(false)
  //   }
  // }

  return (
    <div className="mx-auto max-w-3xl px-6 py-10">
      <div>
        <h1 className="text-xl font-semibold text-white">Usage</h1>
        <p className="mt-1 text-sm text-muted-foreground">Your plan and this month's obfuscation usage.</p>
      </div>

      {/* Current plan + usage */}
      <div className="mt-8 rounded-xl border border-white/10 bg-card p-6">
        <div className="flex items-center justify-between">
          <div>
            <p className="text-xs font-medium uppercase tracking-wide text-white/50">Current plan</p>
            <p className="mt-1 text-2xl font-semibold text-white">{planInfo.label}</p>
            <p className="mt-1 text-sm text-muted-foreground">
              {planInfo.monthlyObfuscations} obfuscations / month • {planInfo.charLimit.toLocaleString()} chars per
              script
            </p>
          </div>
          {/* Purchasing is disabled while Bias is free.
          <div className="text-right text-sm text-muted-foreground">
            <p>
              Balance: <span className="font-semibold text-white/90">{data.extraObfuscations} token</span>
              {data.extraObfuscations === 1 ? "" : "s"}
            </p>
            <p className="mt-0.5 text-xs">resets at the end of the month</p>
          </div>
          */}
        </div>

        <div className="mt-4 border-t border-white/10 pt-4">
          <div className="flex items-center justify-between text-sm">
            <span className="font-medium text-white/80">Obfuscations this month</span>
            <span className="text-muted-foreground">
              {used} / {quota}
            </span>
          </div>
          <ProgressBar used={used} total={quota} />
        </div>

        <div className="mt-4 border-t border-white/10 pt-4 text-sm text-muted-foreground">
          Signed in as <span className="text-white/80">{user.email}</span>. Quota resets at the start of each month.
        </div>
      </div>

      {/* Top ups are disabled while Bias is free. Restore this block (and the
          matching imports/state above) to sell tokens again.
      <div className="mt-8 rounded-xl border border-white/10 bg-card p-6">
        <div className="flex items-center gap-2">
          <Coins className="size-5 text-white/70" />
          <h2 className="text-base font-semibold text-white">Top Ups</h2>
        </div>
        <p className="mt-1 text-sm text-muted-foreground">
          Buy tokens to add more obfuscations to this month's quota. 1 token = 1 extra obfuscation.
        </p>

        <div className="mt-4 flex flex-wrap items-end gap-3">
          <div className="space-y-1.5">
            <Label htmlFor="topup-tokens">Tokens</Label>
            <Input
              id="topup-tokens"
              type="number"
              min={1}
              max={maxBuyable}
              value={tokens}
              onChange={(event) => {
                const value = Number(event.target.value)
                setTokens(Math.min(maxBuyable, Math.max(1, Number.isFinite(value) ? Math.floor(value) : 1)))
              }}
              className="w-28"
            />
          </div>
          <div className="space-y-1.5">
            <Label>Price</Label>
            <p className="rounded-md border border-white/10 px-3 py-2 text-sm text-white/90">
              {formatCents(totalPriceCents)}{" "}
              <span className="text-xs text-muted-foreground">({formatCents(planInfo.tokenPriceCents)} / token)</span>
            </p>
          </div>
          <Button onClick={() => setConfirming(true)} disabled={tokens < 1 || maxBuyable === 0} className="ml-auto">
            Buy {tokens} token{tokens === 1 ? "" : "s"}
          </Button>
        </div>
        <p className="mt-2 text-xs text-muted-foreground">
          {maxBuyable === 0
            ? `You've reached the ${MAX_TOKEN_BALANCE.toLocaleString()} token cap.`
            : `You can add up to ${maxBuyable} more token${maxBuyable === 1 ? "" : "s"} (${MAX_TOKEN_BALANCE.toLocaleString()} max balance).`}
        </p>

        {topups.length > 0 ? (
          <div className="mt-6">
            <h3 className="text-xs font-semibold uppercase tracking-wide text-white/50">Recent top-ups</h3>
            <div className="mt-2 divide-y divide-white/5 overflow-hidden rounded-lg border border-white/10">
              {topups.slice(0, 5).map((row) => (
                <div key={row.id} className="flex items-center justify-between px-4 py-2 text-sm">
                  <span className="text-white/80">
                    +{row.tokens} token{row.tokens === 1 ? "" : "s"}
                  </span>
                  <span className="text-muted-foreground">
                    {formatCents(row.price_cents)} • {new Date(row.created_at).toLocaleDateString()}
                  </span>
                </div>
              ))}
            </div>
          </div>
        ) : null}
      </div>
      */}

      {/* Plan upgrades are disabled while Bias is free.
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
                <span className="text-2xl font-semibold text-white">{formatCents(info.priceCents)}</span>
                {info.priceCents > 0 ? <span className="text-sm text-muted-foreground">/ month</span> : null}
              </div>
              <h3 className="mt-1 text-base font-semibold text-white">{info.label}</h3>
              <ul className="mt-4 flex flex-col gap-2 text-sm text-white/70">
                <li className="flex items-center gap-2">
                  <Check className="size-3.5 text-white/50" />
                  {info.monthlyObfuscations} obfuscations / month
                </li>
                <li className="flex items-center gap-2">
                  <Check className="size-3.5 text-white/50" />
                  {info.charLimit.toLocaleString()} character limit
                </li>
                <li className="flex items-center gap-2">
                  <Check className="size-3.5 text-white/50" />
                  {formatCents(info.tokenPriceCents)} / top-up token
                </li>
              </ul>
              <Button
                className="mt-5 w-full"
                variant={isCurrent ? "outline" : "default"}
                disabled={isCurrent}
                onClick={() => toast(`${info.label} upgrades are coming soon.`)}
              >
                {isCurrent ? "Current plan" : `Upgrade to ${info.label}`}
              </Button>
            </div>
          )
        })}
      </div>
      */}

      {/* Purchase confirmation is disabled while Bias is free.
      <Dialog open={confirming} onOpenChange={setConfirming}>
        <DialogContent className="sm:max-w-sm">
          <DialogHeader>
            <DialogTitle>Confirm top-up</DialogTitle>
            <DialogDescription>
              You're buying {tokens} token{tokens === 1 ? "" : "s"} for{" "}
              <span className="text-white/90">{formatCents(totalPriceCents)}</span> ({" "}
              {formatCents(planInfo.tokenPriceCents)} each). They'll be added to this month's quota immediately.
            </DialogDescription>
          </DialogHeader>
          <DialogFooter>
            <Button variant="outline" onClick={() => setConfirming(false)} disabled={buying}>
              No
            </Button>
            <Button onClick={() => void confirmPurchase()} disabled={buying}>
              {buying ? <Loader2 className="size-4 animate-spin" /> : null}
              Yes, buy
            </Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
      */}
    </div>
  )
}
