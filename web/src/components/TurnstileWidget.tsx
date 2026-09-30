import { useEffect, useRef, useState } from "react"

import { TURNSTILE_SITE_KEY, loadTurnstileScript } from "@/lib/turnstile"

type TurnstileWidgetProps = {
  onToken: (token: string) => void
  onExpire: () => void
  onError: () => void
}

export default function TurnstileWidget({ onToken, onExpire, onError }: TurnstileWidgetProps) {
  const containerRef = useRef<HTMLDivElement | null>(null)
  const widgetIdRef = useRef<string | null>(null)
  const callbacksRef = useRef({ onToken, onExpire, onError })
  callbacksRef.current = { onToken, onExpire, onError }
  const [failed, setFailed] = useState(false)

  useEffect(() => {
    let cancelled = false
    const container = containerRef.current
    if (!container) return

    void loadTurnstileScript()
      .then(() => {
        if (cancelled || !window.turnstile || !container) return
        widgetIdRef.current = window.turnstile.render(container, {
          sitekey: TURNSTILE_SITE_KEY,
          theme: "dark",
          callback: (token) => callbacksRef.current.onToken(token),
          "expired-callback": () => callbacksRef.current.onExpire(),
          "error-callback": () => {
            setFailed(true)
            callbacksRef.current.onError()
          },
        })
      })
      .catch(() => {
        if (!cancelled) setFailed(true)
      })

    return () => {
      cancelled = true
      if (widgetIdRef.current && window.turnstile) {
        window.turnstile.remove(widgetIdRef.current)
        widgetIdRef.current = null
      }
    }
  }, [])

  if (failed) {
    return (
      <p className="rounded-md border border-red-400/30 bg-red-400/10 px-3 py-2 text-sm text-red-200">
        The security check failed to load. Please refresh the page and try again.
      </p>
    )
  }

  return <div ref={containerRef} className="min-h-[65px]" aria-label="CAPTCHA security check" />
}
