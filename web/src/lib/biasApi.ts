import type { BiasLog, BiasResult, BiasStepOverrides } from "./biasTypes"

// Proxied by the Cloudflare Worker from bias.webingwme.workers.dev/api/* to the
// Supabase Edge Function, which runs the obfuscation server-side so the engine
// source is never shipped to the browser.
const API_BASE = (import.meta.env.VITE_BIAS_API_URL as string | undefined) ?? "https://bias.webingwme.workers.dev/api/v2"

export interface ObfuscateApiParams {
  source: string
  seed: number
  minify: boolean
  stepOverrides: BiasStepOverrides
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
  const { source, seed, minify, stepOverrides, accessToken, signal } = params
  try {
    const response = await fetch(`${API_BASE}/obf`, {
      method: "POST",
      signal,
      headers: {
        Authorization: `Bearer ${accessToken}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({ script: source, seed, minify, options: stepOverrides }),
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
