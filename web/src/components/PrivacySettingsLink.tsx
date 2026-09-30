import { useEffect, useState } from "react"

import { cn } from "@/lib/utils"

declare global {
  interface Window {
    googlefc?: {
      callbackQueue?: Array<Record<string, () => void>>
      showRevocationMessage?: () => void
    }
  }
}

/**
 * Re-opens the Google Privacy & messaging consent dialog so users in the EEA, the
 * UK, and Switzerland can change their consent decision.
 *
 * The IAB TCF requires consent to be revocable, and Google's consent API
 * (`googlefc`) is injected by the AdSense tag once a European regulations message
 * is published. Until then the API never becomes ready, so the control stays
 * hidden instead of rendering as a dead link.
 */
export default function PrivacySettingsLink({ className }: { className?: string }) {
  const [available, setAvailable] = useState(false)

  useEffect(() => {
    const googlefc = (window.googlefc = window.googlefc || {})
    googlefc.callbackQueue = googlefc.callbackQueue || []
    googlefc.callbackQueue.push({
      CONSENT_API_READY: () => setAvailable(true),
    })
  }, [])

  if (!available) return null

  return (
    <button
      type="button"
      onClick={() => window.googlefc?.showRevocationMessage?.()}
      className={cn("text-left transition-colors hover:text-white", className)}
    >
      Privacy &amp; cookie settings
    </button>
  )
}
