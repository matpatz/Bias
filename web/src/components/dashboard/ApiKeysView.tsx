import { useCallback, useEffect, useState } from "react"
import { Ban, Check, Copy, KeyRound, Loader2, Plus, RotateCcw } from "lucide-react"
import { toast } from "sonner"

import { Button } from "@/components/ui/button"
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog"
import { Input } from "@/components/ui/input"
import { Label } from "@/components/ui/label"
import { useAuth } from "@/lib/auth"
import { createApiKey, listApiKeys, rerollApiKey, revokeApiKey, type ApiKeyRow } from "@/lib/apiKeys"
import type { DashboardData } from "@/lib/dashboardData"

function formatDate(value: string | null): string {
  if (!value) {
    return "—"
  }
  const date = new Date(value)
  return Number.isNaN(date.getTime()) ? "—" : date.toLocaleDateString()
}

export default function ApiKeysView({ data }: { data: DashboardData }) {
  const { user } = useAuth()
  const userId = user?.id ?? ""
  const isFree = data.plan === "free"

  const [keys, setKeys] = useState<ApiKeyRow[]>([])
  const [loading, setLoading] = useState(true)
  const [creating, setCreating] = useState(false)
  const [revokingId, setRevokingId] = useState<string | null>(null)
  const [showCreate, setShowCreate] = useState(false)
  const [name, setName] = useState("")
  const [newKey, setNewKey] = useState<string | null>(null)
  const [copied, setCopied] = useState(false)
  const [revokeTarget, setRevokeTarget] = useState<{ id: string; name: string } | null>(null)
  const [rerollingId, setRerollingId] = useState<string | null>(null)
  const [rerollTarget, setRerollTarget] = useState<{ id: string; name: string } | null>(null)

  const load = useCallback(async () => {
    if (!userId) {
      setLoading(false)
      return
    }
    try {
      const rows = await listApiKeys(userId)
      setKeys(rows)
    } catch (error) {
      const message = error instanceof Error ? error.message : String(error)
      toast.error(`Failed to load API keys: ${message}`)
    } finally {
      setLoading(false)
    }
  }, [userId])

  useEffect(() => {
    setLoading(true)
    void load()
  }, [load])

  async function handleCreate() {
    if (!userId) {
      return
    }
    setCreating(true)
    try {
      const secret = await createApiKey(userId, name.trim() || "default")
      setNewKey(secret)
      setShowCreate(false)
      setName("")
      await load()
    } catch (error) {
      const message = error instanceof Error ? error.message : String(error)
      toast.error(`Failed to create API key: ${message}`)
    } finally {
      setCreating(false)
    }
  }

  async function handleRevoke(id: string) {
    setRevokingId(id)
    try {
      await revokeApiKey(id)
      setKeys((current) => current.map((key) => (key.id === id ? { ...key, revoked: true } : key)))
      toast.success("API key revoked")
    } catch (error) {
      const message = error instanceof Error ? error.message : String(error)
      toast.error(`Failed to revoke API key: ${message}`)
    } finally {
      setRevokingId(null)
    }
  }

  async function handleReroll(id: string, name: string) {
    setRerollingId(id)
    try {
      const secret = await rerollApiKey(id)
      setNewKey(secret)
      setRerollTarget(null)
      await load()
      toast.success(`API key "${name}" rerolled — old secret is now invalid`)
    } catch (error) {
      const message = error instanceof Error ? error.message : String(error)
      toast.error(`Failed to reroll API key: ${message}`)
    } finally {
      setRerollingId(null)
    }
  }

  async function copyNewKey() {
    if (!newKey) {
      return
    }
    await navigator.clipboard.writeText(newKey)
    setCopied(true)
    window.setTimeout(() => setCopied(false), 1200)
  }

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
          onClick={() =>
            isFree ? toast("API keys are available on Basic and Plus plans — upgrade to create one.") : setShowCreate(true)
          }
          className="shrink-0"
        >
          <Plus />
          Create API key
        </Button>
      </div>

      {isFree ? (
        <div className="mt-3 rounded-lg border border-white/10 bg-card px-2.5 py-2 text-xs text-muted-foreground">
          API keys require a <span className="text-white/80">Basic</span> or <span className="text-white/80">Plus</span>{" "}
          plan — upgrade in Billing to create one.
        </div>
      ) : null}

      <div className="mt-8 overflow-x-auto rounded-lg border border-white/10 bg-card">
        {loading ? (
          <div className="flex items-center justify-center gap-2 p-10 text-sm text-white/50">
            <Loader2 className="size-4 animate-spin" />
            Loading…
          </div>
        ) : keys.length === 0 ? (
          <div className="flex flex-col items-center gap-2 p-10 text-center">
            <KeyRound className="size-6 text-white/30" />
            <p className="text-sm text-muted-foreground">No API keys yet.</p>
            <p className="text-xs text-white/40">Keys you create will show up here.</p>
          </div>
        ) : (
          <table className="w-full text-sm">
            <thead>
              <tr className="border-b border-white/10 text-left text-xs uppercase tracking-wide text-white/50">
                <th className="whitespace-nowrap px-2.5 py-2 font-medium">Name</th>
                <th className="whitespace-nowrap px-2.5 py-2 font-medium">Key</th>
                <th className="whitespace-nowrap px-2.5 py-2 font-medium">Created</th>
                <th className="whitespace-nowrap px-2.5 py-2 font-medium">Last used</th>
                <th className="whitespace-nowrap px-2.5 py-2 font-medium">Requests</th>
                <th className="whitespace-nowrap px-2.5 py-2 font-medium">Status</th>
                <th className="w-full px-2.5 py-2 font-medium" />
              </tr>
            </thead>
            <tbody>
              {keys.map((row) => (
                <tr key={row.id} className="border-b border-white/5 last:border-b-0">
                  <td className="whitespace-nowrap px-2.5 py-2 text-white/80">{row.name}</td>
                  <td className="whitespace-nowrap px-2.5 py-2 font-mono text-xs text-white/60">{row.key_prefix}…</td>
                  <td className="whitespace-nowrap px-2.5 py-2 text-white/60">{formatDate(row.created_at)}</td>
                  <td className="whitespace-nowrap px-2.5 py-2 text-white/60">{formatDate(row.last_used_at)}</td>
                  <td className="whitespace-nowrap px-2.5 py-2 text-white/60">{row.request_count.toLocaleString()}</td>
                  <td className="whitespace-nowrap px-2.5 py-2">
                    <span
                      className={
                        row.revoked
                          ? "rounded-full bg-white/10 px-2 py-0.5 text-xs text-white/50"
                          : "rounded-full bg-emerald-500/15 px-2 py-0.5 text-xs text-emerald-300"
                      }
                    >
                      {row.revoked ? "revoked" : "active"}
                    </span>
                  </td>
                  <td className="w-full whitespace-nowrap px-2.5 py-2 text-right">
                    {!row.revoked ? (
                      <div className="flex items-center justify-end gap-1">
                        <Button
                          variant="ghost"
                          size="sm"
                          className="text-white/50 hover:text-white"
                          onClick={() => setRerollTarget({ id: row.id, name: row.name })}
                          disabled={rerollingId === row.id || revokingId === row.id}
                        >
                          {rerollingId === row.id ? (
                            <Loader2 className="size-3.5 animate-spin" />
                          ) : (
                            <RotateCcw className="size-3.5" />
                          )}
                          Reroll
                        </Button>
                        <Button
                          variant="ghost"
                          size="sm"
                          className="text-white/50 hover:text-red-300"
                          onClick={() => setRevokeTarget({ id: row.id, name: row.name })}
                          disabled={revokingId === row.id || rerollingId === row.id}
                        >
                          {revokingId === row.id ? <Loader2 className="size-3.5 animate-spin" /> : <Ban className="size-3.5" />}
                          Revoke
                        </Button>
                      </div>
                    ) : null}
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
        passwords. You can revoke a key at any time. <span className="text-white/80">Requests</span> counts every
        request authenticated with that key, so the dashboard shows how much each one is used.
      </div>

      <Dialog open={showCreate} onOpenChange={setShowCreate}>
        <DialogContent className="sm:max-w-sm">
          <DialogHeader>
            <DialogTitle>Create API key</DialogTitle>
            <DialogDescription>Give the key a name so you can tell it apart later.</DialogDescription>
          </DialogHeader>
          <div className="space-y-2">
            <Label htmlFor="api-key-name">Name</Label>
            <Input
              id="api-key-name"
              placeholder="e.g. ci-pipeline"
              value={name}
              onChange={(event) => setName(event.target.value)}
              onKeyDown={(event) => {
                if (event.key === "Enter") {
                  void handleCreate()
                }
              }}
              autoFocus
            />
          </div>
          <DialogFooter>
            <Button variant="outline" onClick={() => setShowCreate(false)} disabled={creating}>
              Cancel
            </Button>
            <Button onClick={() => void handleCreate()} disabled={creating}>
              {creating ? <Loader2 className="size-4 animate-spin" /> : <Plus />}
              Create
            </Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>

      <Dialog open={Boolean(rerollTarget)} onOpenChange={(open) => !open && setRerollTarget(null)}>
        <DialogContent className="sm:max-w-sm">
          <DialogHeader>
            <DialogTitle>Reroll API key?</DialogTitle>
            <DialogDescription>
              This immediately invalidates the current secret for{" "}
              <span className="font-mono text-white/80">{rerollTarget?.name}</span> and replaces it with a new one.
              Anything using the old key will stop working until updated.
            </DialogDescription>
          </DialogHeader>
          <DialogFooter>
            <Button variant="outline" onClick={() => setRerollTarget(null)} disabled={rerollingId === rerollTarget?.id}>
              Cancel
            </Button>
            <Button
              onClick={() => {
                if (rerollTarget) {
                  void handleReroll(rerollTarget.id, rerollTarget.name)
                }
              }}
              disabled={rerollingId === rerollTarget?.id}
            >
              {rerollingId === rerollTarget?.id ? (
                <Loader2 className="size-4 animate-spin" />
              ) : (
                <RotateCcw className="size-4" />
              )}
              Reroll
            </Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>

      <Dialog open={Boolean(revokeTarget)} onOpenChange={(open) => !open && setRevokeTarget(null)}>
        <DialogContent className="sm:max-w-sm">
          <DialogHeader>
            <DialogTitle>Revoke API key?</DialogTitle>
            <DialogDescription>
              This immediately invalidates{" "}
              <span className="font-mono text-white/80">{revokeTarget?.name}</span> and cannot be undone.
            </DialogDescription>
          </DialogHeader>
          <DialogFooter>
            <Button variant="outline" onClick={() => setRevokeTarget(null)}>
              No
            </Button>
            <Button
              variant="destructive"
              onClick={() => {
                if (revokeTarget) {
                  void handleRevoke(revokeTarget.id)
                }
                setRevokeTarget(null)
              }}
            >
              Yes, revoke
            </Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>

      <Dialog open={Boolean(newKey)} onOpenChange={(open) => !open && setNewKey(null)}>
        <DialogContent className="sm:max-w-md">
          <DialogHeader>
            <DialogTitle>Copy your API key</DialogTitle>
            <DialogDescription>
              This is the only time the full key is shown. Store it somewhere safe — you can't view it again.
            </DialogDescription>
          </DialogHeader>
          <div className="flex items-center gap-2 rounded-md border border-white/10 bg-background p-3">
            <code className="min-w-0 flex-1 break-all font-mono text-xs text-white/90">{newKey}</code>
            <Button variant="outline" size="icon" onClick={() => void copyNewKey()} aria-label="Copy API key">
              {copied ? <Check className="size-4" /> : <Copy className="size-4" />}
            </Button>
          </div>
          <DialogFooter>
            <Button onClick={() => setNewKey(null)}>Done</Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </div>
  )
}
