import { FileCode2 } from "lucide-react"

import { useAuth } from "@/lib/auth"

import DocsView from "./dashboard/DocsView"

/**
 * Public documentation shell. Renders the same DocsView as the dashboard, but
 * without the authenticated app chrome so `#/docs` works for signed-out
 * visitors (the landing page nav links here).
 */
export default function DocsPage() {
  const { user } = useAuth()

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
          <a href="#/" className="text-white/60 transition-colors hover:text-white">
            Home
          </a>
          <a href="#/legal" className="text-white/60 transition-colors hover:text-white">
            Legal
          </a>
          <a
            href={user ? "#/dashboard/overview" : "#/auth"}
            className="rounded-md border border-white/15 px-2.5 py-1 font-medium text-white/90 transition-colors hover:bg-white/10"
          >
            {user ? "Dashboard" : "Sign in"}
          </a>
        </div>
      </header>

      <main className="min-w-0 flex-1 overflow-y-auto">
        <DocsView />
      </main>
    </div>
  )
}
