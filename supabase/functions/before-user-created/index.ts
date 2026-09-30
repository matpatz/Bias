// Supabase Auth `before_user_created` hook (HTTP).
//
// Runs before every new signup and rejects:
//   1. Disposable/temporary email domains (generated list — always on).
//   2. Emails the verification provider flags as undeliverable/abusive
//      (optional — set EMAIL_VERIFY_PROVIDER + EMAIL_VERIFY_API_KEY).
//
// Setup:
//   supabase functions deploy before-user-created --project-ref <ref> --no-verify-jwt
//   supabase secrets set BEFORE_USER_CREATED_HOOK_SECRET=... \
//       EMAIL_VERIFY_PROVIDER=kickbox EMAIL_VERIFY_API_KEY=...
//   Dashboard: Authentication -> Hooks -> Add hook -> Before User Created
//     -> HTTP -> https://<project>.functions.supabase.co/before-user-created
//   (copy the signing secret the dashboard generates into BEFORE_USER_CREATED_HOOK_SECRET)
//
//   --no-verify-jwt is required: Supabase Auth calls this hook with a webhook
//   signature (not a JWT), so JWT verification must stay off or every signup 401s.

import { Webhook } from "https://esm.sh/standardwebhooks@1.0.0"

import { BLOCKED_DOMAINS, WILDCARD_DOMAINS } from "./blocked-domains.ts"

const HOOK_SECRET = Deno.env.get("BEFORE_USER_CREATED_HOOK_SECRET") ?? ""
const VERIFY_PROVIDER = (Deno.env.get("EMAIL_VERIFY_PROVIDER") ?? "off").toLowerCase()
const VERIFY_API_KEY = Deno.env.get("EMAIL_VERIFY_API_KEY") ?? ""

// Signup rate limiting. Keyed per email AND per client IP (Supabase sends the
// IP in `metadata.ip_address`), so repeated attempts for one address and mass
// account creation from one network are both throttled. Per-isolate state is
// best-effort: Supabase Auth's own per-IP signup limit is the primary backstop;
// this adds a per-address ceiling regardless of how attempts are distributed.
const SIGNUP_WINDOW_MS = 60 * 60 * 1000
const SIGNUP_MAX_PER_EMAIL = 5
const SIGNUP_MAX_PER_IP = 20
const SIGNUP_RATE_LIMIT_MAX_ENTRIES = 5000
const signupAttempts = new Map<string, { count: number; resetAt: number }>()

function signupRateLimited(key: string, maxAttempts: number): boolean {
  const now = Date.now()
  const bucket = signupAttempts.get(key)
  if (!bucket || bucket.resetAt <= now) {
    if (!bucket && signupAttempts.size >= SIGNUP_RATE_LIMIT_MAX_ENTRIES) {
      const oldest = signupAttempts.keys().next().value
      if (oldest !== undefined) signupAttempts.delete(oldest)
    }
    signupAttempts.set(key, { count: 1, resetAt: now + SIGNUP_WINDOW_MS })
    return false
  }
  bucket.count += 1
  return bucket.count > maxAttempts
}

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  })
}

function isDisposableDomain(domain: string): boolean {
  if (BLOCKED_DOMAINS.has(domain)) {
    return true
  }
  for (const base of WILDCARD_DOMAINS) {
    if (domain === base || domain.endsWith("." + base)) {
      return true
    }
  }
  return false
}

/**
 * Returns false only when the provider confidently says the address will
 * bounce. Anything ambiguous (unknown, catch-all, risky, provider error)
 * fails open so an outage or bad key never bricks legitimate signups.
 */
async function verifyDeliverability(email: string): Promise<boolean> {
  if (VERIFY_PROVIDER === "off" || VERIFY_PROVIDER === "" || VERIFY_API_KEY === "") {
    return true
  }

  const url =
    VERIFY_PROVIDER === "kickbox"
      ? `https://api.kickbox.com/v2/verify?email=${encodeURIComponent(email)}&apikey=${encodeURIComponent(VERIFY_API_KEY)}`
      : VERIFY_PROVIDER === "zerobounce"
        ? `https://api.zerobounce.net/v2/validate?api_key=${encodeURIComponent(VERIFY_API_KEY)}&email=${encodeURIComponent(email)}`
        : null

  if (!url) {
    console.warn(`Unknown EMAIL_VERIFY_PROVIDER "${VERIFY_PROVIDER}"; skipping verification.`)
    return true
  }

  const controller = new AbortController()
  const timeout = setTimeout(() => controller.abort(), 4000)
  try {
    const res = await fetch(url, { signal: controller.signal })
    const data = (await res.json()) as Record<string, unknown>

    if (VERIFY_PROVIDER === "kickbox") {
      if (data.success === true) {
        const result = String(data.result ?? "")
        if (result === "undeliverable" || data.disposable === true) {
          return false
        }
        return true
      }
      console.warn("Kickbox verification skipped (failing open):", data.message ?? data)
      return true
    }

    if (VERIFY_PROVIDER === "zerobounce") {
      if (data.success === false || data.error) {
        console.warn("ZeroBounce verification skipped (failing open):", data.error ?? data)
        return true
      }
      const status = String(data.status ?? "")
      return !["invalid", "spamtrap", "do_not_mail", "abuse"].includes(status)
    }

    return true
  } catch (err) {
    console.error("Email verification failed (failing open):", err)
    return true
  } finally {
    clearTimeout(timeout)
  }
}

Deno.serve(async (request) => {
  if (request.method !== "POST") {
    return new Response(null, { status: 405, headers: { Allow: "POST" } })
  }

  // Fail closed: without the signing secret we cannot tell a genuine Supabase
  // Auth hook call from a random POST to this public endpoint, so reject the
  // signup rather than letting unauthenticated traffic through.
  if (!HOOK_SECRET) {
    console.error("before-user-created: BEFORE_USER_CREATED_HOOK_SECRET is not set; rejecting signup.")
    return json({ error: { http_code: 500, message: "Signup is temporarily unavailable." } }, 500)
  }

  let event: { user?: { email?: string | null }; metadata?: { ip_address?: string | null } }

  const payload = await request.text()
  const webhook = new Webhook(HOOK_SECRET.replace(/^v1,whsec_/, ""))
  const headers = Object.fromEntries(request.headers)
  try {
    event = webhook.verify(payload, headers) as typeof event
  } catch (err) {
    console.error("Hook signature verification failed:", err)
    return json({ error: { http_code: 400, message: "Invalid hook signature." } }, 400)
  }

  const email = (event.user?.email ?? "").trim().toLowerCase()
  if (!email) {
    return json({})
  }

  const atIndex = email.lastIndexOf("@")
  const domain = atIndex >= 0 ? email.slice(atIndex + 1) : ""
  if (!domain) {
    return json(
      { error: { http_code: 400, message: "Please enter a valid email address." } },
      400,
    )
  }

  const clientIp = event.metadata?.ip_address ?? "unknown"
  const emailLimited = signupRateLimited(email, SIGNUP_MAX_PER_EMAIL)
  const ipLimited = signupRateLimited("ip:" + clientIp, SIGNUP_MAX_PER_IP)
  if (emailLimited || ipLimited) {
    return json(
      {
        error: {
          http_code: 429,
          message: "Too many signup attempts. Please wait and try again.",
        },
      },
      429,
    )
  }

  if (isDisposableDomain(domain)) {
    return json(
      {
        error: {
          http_code: 400,
          message: "Disposable or temporary email addresses are not allowed. Please use a real email address.",
        },
      },
      400,
    )
  }

  if (!(await verifyDeliverability(email))) {
    return json(
      {
        error: {
          http_code: 400,
          message: "That email address doesn't look deliverable. Please double-check it or use a different address.",
        },
      },
      400,
    )
  }

  return json({})
})
