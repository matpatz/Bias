import type { BiasCompilerOptions, BiasLog, BiasResult, BiasStepOverrides } from "./biasTypes"

// Proxied by the Cloudflare Worker from /api/* to the Supabase Edge Function,
// which runs the obfuscation server-side so the engine source is never shipped
// to the browser.
//
// The Bias Worker serves the app and proxies /api/* to the Supabase Edge
// Function (which runs the obfuscation server-side, so the engine source never
// reaches the browser) — so the deployed domain (usebias.win) calls the API
// same-origin. That keeps obfuscation working on any custom domain without CORS;
// the edge function's allow-list only has to cover origins that reach it
// cross-origin (e.g. a local dev server).
const FALLBACK_API_BASE = "https://usebias.win/api/v2"
const LOCAL_HOSTNAMES = new Set(["localhost", "127.0.0.1", "[::1]"])

export function resolveApiBase(): string {
  const override = import.meta.env.VITE_BIAS_API_URL as string | undefined
  if (override) return override
  const { protocol, hostname, origin } = window.location
  // Local dev/preview servers don't proxy /api, so they use the deployed Worker.
  if ((protocol === "http:" || protocol === "https:") && !LOCAL_HOSTNAMES.has(hostname)) {
    return `${origin}/api/v2`
  }
  return FALLBACK_API_BASE
}

const API_BASE = resolveApiBase()

export interface ObfuscateApiParams {
  source: string
  seed: number
  minify: boolean
  stepOverrides: BiasStepOverrides
  compilerOptions: BiasCompilerOptions
  /** Supabase session access token — the Studio passes the logged-in user's session. */
  accessToken: string
  signal?: AbortSignal
}

function failure(message: string): BiasResult {
  return { ok: false, error: message, logs: [] }
}

/**
 * Runs the obfuscation pipeline server-side (Supabase Edge Function) instead of
 * in the browser, so the engine bundle never reaches the client.
 */
export async function obfuscateViaApi(params: ObfuscateApiParams): Promise<BiasResult> {
  const { source, seed, minify, stepOverrides, compilerOptions, accessToken, signal } = params
  try {
    const response = await fetch(`${API_BASE}/obf`, {
      method: "POST",
      signal,
      headers: {
        Authorization: `Bearer ${accessToken}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        script: source,
        seed,
        minify,
        options: {
          ...stepOverrides,
          Security: { Level: compilerOptions.securityLevel },
        },
      }),
    })

    if (response.status === 401) {
      return failure("Your session expired. Please log in again and retry.")
    }
    if (response.status === 429) {
      return failure("Monthly quota reached, or you are being rate limited.")
    }

    const text = await response.text()
    if (!response.ok) {
      let message = text
      try {
        const parsed = JSON.parse(text) as { error?: string }
        message = parsed.error ?? text
      } catch {
        // plain-text error body
      }
      if (response.status === 546) {
        message =
          "This script is too large for the web playground's server budget. Use the desktop Bias CLI for larger scripts."
      }
      const logs: BiasLog[] = [{ level: "error", message }]
      return { ok: false, error: message, logs }
    }

    return { ok: true, output: text, logs: [] }
  } catch (error) {
    if (error instanceof DOMException && error.name === "AbortError") {
      return failure("Obfuscation stopped by user.")
    }
    const message = error instanceof Error ? error.message : String(error)
    return failure(message)
  }
}
