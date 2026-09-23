import { useEffect, useState } from "react"
import {
  BookText,
  CreditCard,
  FileCode2,
  KeyRound,
  LayoutDashboard,
  LogOut,
  Settings,
  Terminal,
} from "lucide-react"

import { Toaster } from "@/components/ui/sonner"
import { useAuth } from "@/lib/auth"
import { useDashboardData } from "@/lib/dashboardData"
import { PLANS } from "@/lib/plans"
import { cn } from "@/lib/utils"

import ApiKeysView from "./ApiKeysView"
import BillingView from "./BillingView"
import DocsView from "./DocsView"
import OverviewView from "./OverviewView"
import SettingsView from "./SettingsView"
import StudioView from "./StudioView"

export type DashboardView = "overview" | "studio" | "docs" | "api-keys" | "billing" | "settings"

const NAV: { view: DashboardView; label: string; icon: typeof LayoutDashboard; href: string }[] = [
  { view: "overview", label: "Overview", icon: LayoutDashboard, href: "#/dashboard/overview" },
  { view: "studio", label: "Studio", icon: Terminal, href: "#/dashboard/studio" },
  { view: "docs", label: "Docs", icon: BookText, href: "#/dashboard/docs" },
  { view: "api-keys", label: "API Keys", icon: KeyRound, href: "#/dashboard/api-keys" },
  { view: "billing", label: "Billing", icon: CreditCard, href: "#/dashboard/billing" },
  { view: "settings", label: "Settings", icon: Settings, href: "#/dashboard/settings" },
]

function parseView(hash: string): DashboardView {
  if (hash.startsWith("#/playground")) {
    return "studio"
  }
  const segment = hash.match(/^#\/dashboard(?:\/([a-z-]+))?/)?.[1] ?? ""
  switch (segment) {
    case "studio":
      return "studio"
    case "docs":
      return "docs"
    case "api-keys":
      return "api-keys"
    case "billing":
      return "billing"
    case "settings":
      return "settings"
    default:
      return "overview"
  }
}

export default function Dashboard() {
  const { user, loading, signOut } = useAuth()
  const [view, setView] = useState<DashboardView>(() => parseView(window.location.hash))

  useEffect(() => {
    const onHashChange = () => setView(parseView(window.location.hash))
    window.addEventListener("hashchange", onHashChange)
    return () => window.removeEventListener("hashchange", onHashChange)
  }, [])

  useEffect(() => {
    if (!loading && !user) {
      // Docs are public — send signed-out visitors to the standalone page
      // instead of bouncing them to the login screen.
      window.location.hash = view === "docs" ? "#/docs" : "#/auth"
    }
  }, [user, loading, view])

  const data = useDashboardData(user?.id ?? "")

  if (loading) {
    return (
      <div className="dashboard flex h-screen items-center justify-center bg-background text-muted-foreground">
        Loading…
      </div>
    )
  }

  if (!user) {
    return null
  }

  const planInfo = PLANS[data.plan]

  return (
    <div className="dashboard flex h-screen min-h-0 flex-col overflow-hidden bg-background text-foreground">
      <header className="flex h-14 shrink-0 items-center justify-between border-b border-white/10 px-4">
        <a href="#/" className="flex items-center gap-2 text-white" aria-label="Bias home">
          <span className="flex size-7 items-center justify-center rounded-md bg-white text-neutral-900">
            <FileCode2 className="size-4" />
          </span>
          <span className="text-base font-semibold tracking-tight">Bias</span>
        </a>
        <div className="flex items-center gap-4 text-sm">
          <span className="text-white/70">
            {data.monthCount} / {data.monthlyQuota} this month
          </span>
          <span className="rounded-full border border-white/15 px-2 py-0.5 text-xs font-medium text-white/80">
            {planInfo.label}
          </span>
          <button
            type="button"
            onClick={() => void signOut()}
            className="inline-flex items-center gap-1.5 text-sm text-white/60 transition-colors hover:text-white"
          >
            <LogOut className="size-4" />
            Logout
          </button>
        </div>
      </header>

      <div className="flex min-h-0 flex-1">
        <aside className="flex w-52 shrink-0 flex-col gap-1 border-r border-white/10 p-3">
          {NAV.map((item) => {
            const Icon = item.icon
            return (
              <a
                key={item.view}
                href={item.href}
                className={cn(
                  "flex items-center gap-2.5 rounded-md px-3 py-2 text-sm font-medium transition-colors",
                  view === item.view
                    ? "bg-white/10 text-white"
                    : "text-white/60 hover:bg-white/5 hover:text-white",
                )}
              >
                <Icon className="size-4" />
                {item.label}
              </a>
            )
          })}
        </aside>

        <main className="min-w-0 flex-1 overflow-y-auto">
          {view === "overview" ? <OverviewView user={user} data={data} /> : null}
          {view === "studio" ? <StudioView planLabel={planInfo.label} charLimit={planInfo.charLimit} /> : null}
          {view === "docs" ? <DocsView /> : null}
          {view === "api-keys" ? <ApiKeysView data={data} /> : null}
          {view === "billing" ? <BillingView user={user} data={data} onChanged={data.reload} /> : null}
          {view === "settings" ? <SettingsView user={user} data={data} /> : null}
        </main>
      </div>

      <Toaster />
    </div>
  )
}
