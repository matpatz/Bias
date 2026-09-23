import { useState } from "react"
import type { User } from "@supabase/supabase-js"
import { Loader2, Trash2 } from "lucide-react"
import { toast } from "sonner"

import { Button } from "@/components/ui/button"
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog"
import type { DashboardData } from "@/lib/dashboardData"
import { resolveApiBase } from "@/lib/biasApi"
import { supabase } from "@/lib/supabase"

export default function SettingsView({
  user,
  data,
}: {
  user: User
  data: DashboardData
}) {
  const [confirming, setConfirming] = useState(false)
  const [deleting, setDeleting] = useState(false)

  async function handleDelete() {
    setDeleting(true)
    try {
      if (!supabase) {
        toast.error("Supabase is not configured on this deployment.")
        return
      }
      const { data: session } = await supabase.auth.getSession()
      const token = session.session?.access_token
      if (!token) {
        toast.error("Session expired. Please log in again.")
        return
      }
      const apiBase = resolveApiBase()
      const res = await fetch(`${apiBase}/delete-account`, {
        method: "POST",
        headers: {
          Authorization: `Bearer ${token}`,
          "Content-Type": "application/json",
        },
      })
      if (!res.ok) {
        const body = await res.json().catch(() => null)
        toast.error(body?.error ?? "Failed to delete account.")
        return
      }
      toast.success("Account deleted.")
      await supabase.auth.signOut()
      window.location.hash = "#/auth"
    } catch (error) {
      const message = error instanceof Error ? error.message : String(error)
      toast.error(`Failed to delete account: ${message}`)
    } finally {
      setDeleting(false)
      setConfirming(false)
    }
  }

  return (
    <div className="mx-auto max-w-3xl px-6 py-10">
      <div>
        <h1 className="text-xl font-semibold text-white">Settings</h1>
        <p className="mt-1 text-sm text-muted-foreground">Manage your account settings.</p>
      </div>

      <div className="mt-8 rounded-xl border border-white/10 bg-card p-6">
        <div>
          <h2 className="text-base font-semibold text-white">Account</h2>
          <p className="mt-1 text-sm text-muted-foreground">
            Signed in as <span className="text-white/80">{user.email}</span>.
          </p>
          <p className="mt-0.5 text-xs text-muted-foreground">
            Plan: {data.plan} &middot; Created {new Date(user.created_at).toLocaleDateString()}
          </p>
        </div>
      </div>

      <div className="mt-8 rounded-xl border border-red-500/20 bg-card p-6">
        <div className="flex items-start gap-4">
          <div className="flex size-10 shrink-0 items-center justify-center rounded-lg bg-red-500/10">
            <Trash2 className="size-5 text-red-400" />
          </div>
          <div>
            <h2 className="text-base font-semibold text-white">Delete Account</h2>
            <p className="mt-1 text-sm text-muted-foreground">
              Permanently delete your account and all associated data. This action cannot be undone.
            </p>
            <Button
              variant="destructive"
              className="mt-4"
              onClick={() => setConfirming(true)}
              disabled={deleting}
            >
              {deleting ? <Loader2 className="size-4 animate-spin" /> : null}
              Delete Account
            </Button>
          </div>
        </div>
      </div>

      <Dialog open={confirming} onOpenChange={(open) => !open && setConfirming(false)}>
        <DialogContent className="sm:max-w-sm">
          <DialogHeader>
            <DialogTitle>Delete account?</DialogTitle>
            <DialogDescription>
              This will permanently delete your account and all associated data. This cannot be undone.
            </DialogDescription>
          </DialogHeader>
          <DialogFooter>
            <Button variant="outline" onClick={() => setConfirming(false)} disabled={deleting}>
              Cancel
            </Button>
            <Button variant="destructive" onClick={() => void handleDelete()} disabled={deleting}>
              {deleting ? <Loader2 className="size-4 animate-spin" /> : null}
              Delete
            </Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </div>
  )
}
