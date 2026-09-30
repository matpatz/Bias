/**
 * Cloudflare Turnstile integration.
 *
 * The widget is only rendered when VITE_TURNSTILE_SITE_KEY is set. Supabase
 * Auth verifies the token server-side (Authentication -> Security -> CAPTCHA in
 * the dashboard), so this module only needs the public site key — the secret
 * never ships to the browser.
 */

const TURNSTILE_SCRIPT_URL = "https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit"

export const TURNSTILE_SITE_KEY = (import.meta.env.VITE_TURNSTILE_SITE_KEY as string | undefined)?.trim() ?? ""

export const isTurnstileConfigured = TURNSTILE_SITE_KEY.length > 0

interface TurnstileRenderOptions {
  sitekey: string
  theme?: "light" | "dark" | "auto"
  callback?: (token: string) => void
  "expired-callback"?: () => void
  "error-callback"?: () => void
}

declare global {
  interface Window {
    turnstile?: {
      render: (container: HTMLElement, options: TurnstileRenderOptions) => string
      reset: (widgetId?: string) => void
      remove: (widgetId: string) => void
    }
  }
}

let scriptPromise: Promise<void> | null = null

/** Loads the Turnstile API script once, resolving when it is ready to render. */
export function loadTurnstileScript(): Promise<void> {
  if (typeof window === "undefined") {
    return Promise.reject(new Error("Turnstile requires a browser."))
  }
  if (window.turnstile) {
    return Promise.resolve()
  }

  scriptPromise ??= new Promise<void>((resolve, reject) => {
    const script = document.createElement("script")
    script.src = TURNSTILE_SCRIPT_URL
    script.async = true
    script.defer = true
    script.onload = () => resolve()
    script.onerror = () => {
      scriptPromise = null
      reject(new Error("Failed to load the Cloudflare Turnstile script."))
    }
    document.head.appendChild(script)
  })

  return scriptPromise
}
