import { Plus, KeyRound } from "lucide-react"
import { toast } from "sonner"

import { Button } from "@/components/ui/button"

type ApiKeyRow = {
  name: string
  key: string
  created: string
  lastUsed: string
  status: "active" | "revoked"
}

const SAMPLE_KEYS: ApiKeyRow[] = []

export default function ApiKeysView() {
  return (
    <div className="mx-auto max-w-3xl px-6 py-10">
      <div className="flex items-start justify-between">
        <div>
          <h1 className="text-xl font-semibold text-white">API Keys</h1>
          <p className="mt-1 max-w-xl text-sm text-muted-foreground">
            Use API keys to authenticate with the Bias Web API from your own scripts and pipelines. Keys inherit the
            limits of your plan.
          </p>
        </div>
        <Button
          onClick={() => toast("API key creation is coming soon.")}
          className="shrink-0"
        >
          <Plus />
          Create API key
        </Button>
      </div>

      <div className="mt-8 overflow-hidden rounded-lg border border-white/10 bg-card">
        {SAMPLE_KEYS.length === 0 ? (
          <div className="flex flex-col items-center gap-2 p-10 text-center">
            <KeyRound className="size-6 text-white/30" />
            <p className="text-sm text-muted-foreground">No API keys yet.</p>
            <p className="text-xs text-white/40">Keys you create will show up here.</p>
          </div>
        ) : (
          <table className="w-full text-sm">
            <thead>
              <tr className="border-b border-white/10 text-left text-xs uppercase tracking-wide text-white/50">
                <th className="px-4 py-2 font-medium">Name</th>
                <th className="px-4 py-2 font-medium">Key</th>
                <th className="px-4 py-2 font-medium">Created</th>
                <th className="px-4 py-2 font-medium">Last used</th>
                <th className="px-4 py-2 font-medium">Status</th>
              </tr>
            </thead>
            <tbody>
              {SAMPLE_KEYS.map((row) => (
                <tr key={row.key} className="border-b border-white/5 last:border-b-0">
                  <td className="px-4 py-2 text-white/80">{row.name}</td>
                  <td className="px-4 py-2 font-mono text-xs text-white/60">{row.key}</td>
                  <td className="px-4 py-2 text-white/60">{row.created}</td>
                  <td className="px-4 py-2 text-white/60">{row.lastUsed}</td>
                  <td className="px-4 py-2">
                    <span
                      className={
                        row.status === "active"
                          ? "rounded-full bg-emerald-500/15 px-2 py-0.5 text-xs text-emerald-300"
                          : "rounded-full bg-white/10 px-2 py-0.5 text-xs text-white/50"
                      }
                    >
                      {row.status}
                    </span>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        )}
      </div>

      <div className="mt-6 rounded-lg border border-white/10 bg-card p-4 text-sm text-muted-foreground">
        <span className="font-medium text-white/80">How it works:</span> send the key as a{" "}
        <code className="text-white/80">Bearer</code> token to the Web API. Keep keys secret — treat them like
        passwords. You can revoke a key at any time.
      </div>
    </div>
  )
}
