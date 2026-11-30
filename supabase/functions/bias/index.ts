// Bias Web API — Supabase Edge Function (Deno).
//
// Routes (proxied from usebias.win/api/* and bias.webingwme.workers.dev/api/*
// by the Cloudflare Worker):
//   GET  /account             -> account, plan, limits, today's usage
//   POST /v2/delete-account   -> permanently delete the authenticated user
//   POST /v2/obf              -> full obfuscation pipeline
//   POST /v2/minify           -> pipeline optimizer only
//
// Auth: `Authorization: Bearer <api_key>` (api_keys table, SHA-256 hashed), or a
// Supabase session access token (validated via /auth/v1/user) for the web Studio.

// WASM Lua runtime (wasmoon, Deno-patched) — fast enough to run the full
// pipeline INCLUDING Vmify, which the previous pure-JS runtime (fengari) could
// not fit in the edge function's CPU budget. wasmoon.js is vendored + patched
// to use the browser fetch path (no window/process/importScripts required).
// It's a UMD bundle: in Deno's ESM evaluation it populates `globalThis.wasmoon`
// instead of exporting a default, so import it for side effects only.
import "./wasmoon.js"
import { bundleBase64, polyfillsBase64 } from "./bundle-b64.ts"
import { glueWasmBase64 } from "./wasm-b64.ts"
import { DEFAULT_VM_MODE, VM_MODES } from "./vm-modes.ts"

type LuaEngine = {
  doString(code: string): Promise<unknown>
  global: { close(): void }
}
type LuaFactoryCtor = new (wasmUri: string) => {
  createEngine(options?: { openStandardLibs?: boolean }): Promise<LuaEngine>
}

function resolveLuaFactoryCtor(): LuaFactoryCtor {
  const globalWasmoon = (globalThis as { wasmoon?: { LuaFactory?: unknown } }).wasmoon
  const candidate = globalWasmoon?.LuaFactory
  if (typeof candidate !== "function") {
    throw new Error("Unable to resolve LuaFactory from vendored wasmoon.js")
  }
  return candidate as LuaFactoryCtor
}

const GLUE_WASM_URI = "data:application/octet-stream;base64," + glueWasmBase64

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "https://dtfnhmehvzqcgwwdkmzh.supabase.co"
const SERVICE_ROLE = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? ""
const ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY") ?? ""

// Script size cap. wasmoon (WASM) is fast enough for the full pipeline (incl.
// Vmify); this is the server's own budget, tighter than any plan's char limit.
// Very large scripts may still hit the platform's CPU limit
// (546 WORKER_RESOURCE_LIMIT).
const SERVER_MAX_SCRIPT_CHARS = 400_000

const PLANS: Record<
  string,
  { monthly: number; chars: number; tokenPriceCents: number; obfPerMinute: number; minifyPerMinute: number }
> = {
  free: { monthly: 31, chars: 400_000, tokenPriceCents: 80, obfPerMinute: 10, minifyPerMinute: 30 },
  basic: { monthly: 62, chars: 10_000_000, tokenPriceCents: 30, obfPerMinute: 30, minifyPerMinute: 90 },
  plus: { monthly: 80, chars: 25_000_000, tokenPriceCents: 15, obfPerMinute: 60, minifyPerMinute: 180 },
  // Secret internal admin tier — effectively unlimited.
  admin: { monthly: 1_000_000_000, chars: 1_000_000_000, tokenPriceCents: 0, obfPerMinute: 10_000, minifyPerMinute: 10_000 },
}

const CONFIGURABLE_STEPS = [
  "Macros",
  "FunctionInliner",
  "ControlFlowScrambling",
  "ControlFlowTraps",
  "ControlFlowFlattening",
  "ArithmeticToExpression",
  "SplitStrings",
  "NumbersToExpressions",
  "BoolToExpression",
  "ProxifyLocals",
  "AntiTamper",
  "Vmify",
  "Compression",
]

// VM modes come from src/Data/Config.json via gen-bundle.cjs. The engine falls
// back to `VmModes.Default` for an unknown name, so validating here is what
// turns a silent downgrade into a message that names the valid modes.
function isVmMode(value: unknown): boolean {
  return typeof value === "string" && (VM_MODES as readonly string[]).includes(value)
}

const ALLOWED_ORIGINS = [
  "https://usebias.win",
  "https://bias.webingwme.workers.dev",
  "http://localhost:5173",
  "http://localhost:3000",
  "http://localhost:4173",
  "http://127.0.0.1:5173",
]

function json(body: unknown, status = 200, extraHeaders: Record<string, string> = {}): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json", ...extraHeaders },
  })
}

// Fixed-window in-memory rate limiter. Per-isolate (like the auth cache above);
// entry count is bounded so a flood of unique keys can't grow memory without
// limit. Returns 429 + Retry-After when the key exceeds its window budget.
class RateLimiter {
  private buckets = new Map<string, { count: number; resetAt: number }>()
  private readonly maxEntries: number

  constructor(maxEntries: number) {
    this.maxEntries = maxEntries
  }

  allow(key: string, limit: number, windowMs: number): { allowed: boolean; retryAfterSec: number } {
    const now = Date.now()
    let bucket = this.buckets.get(key)
    if (!bucket || bucket.resetAt <= now) {
      bucket = { count: 0, resetAt: now + windowMs }
      if (this.buckets.size >= this.maxEntries) {
        const oldest = this.buckets.keys().next().value
        if (oldest !== undefined) this.buckets.delete(oldest)
      }
      this.buckets.set(key, bucket)
    }
    bucket.count += 1
    if (bucket.count > limit) {
      return { allowed: false, retryAfterSec: Math.max(1, Math.ceil((bucket.resetAt - now) / 1000)) }
    }
    return { allowed: true, retryAfterSec: 0 }
  }
}

function clientIp(request: Request): string {
  const cf = request.headers.get("cf-connecting-ip")
  if (cf) return cf
  const real = request.headers.get("x-real-ip")
  if (real) return real
  const forwarded = request.headers.get("x-forwarded-for")
  const first = forwarded?.split(",")[0]?.trim()
  if (first) return first
  return "unknown"
}

function rateLimited(retryAfterSec: number): Response {
  return json(
    { error: "You are being rate limited. Please wait and retry." },
    429,
    { "Retry-After": String(retryAfterSec) },
  )
}

// Short-window limits, enforced per user per action on top of the monthly
// quota (PLANS carries the per-plan obfuscation/minify windows). Account
// endpoints get a fixed window; the admin tier's windows are effectively
// unlimited.
const RATE_LIMIT_MAX_ENTRIES = 5000
const GLOBAL_IP_LIMIT_PER_MINUTE = 300
const AUTH_FAIL_LIMIT_PER_MINUTE = 30
const ACCOUNT_LIMIT_PER_MINUTE = 60
const userRateLimiter = new RateLimiter(RATE_LIMIT_MAX_ENTRIES)
const ipRateLimiter = new RateLimiter(RATE_LIMIT_MAX_ENTRIES)
const authFailRateLimiter = new RateLimiter(RATE_LIMIT_MAX_ENTRIES)

function text(body: string, status = 200): Response {
  return new Response(body, {
    status,
    headers: { "Content-Type": "text/plain; charset=utf-8" },
  })
}

function decodeB64(b64: string): string {
  const bin = atob(b64)
  const bytes = Uint8Array.from(bin, (c) => c.charCodeAt(0))
  return new TextDecoder().decode(bytes)
}

const polyfillsSource = decodeB64(polyfillsBase64)
const bundleSource = decodeB64(bundleBase64)

async function sha256Hex(input: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(input))
  return Array.from(new Uint8Array(digest), (b) => b.toString(16).padStart(2, "0")).join("")
}

// In-memory (per-isolate) TTL cache for /auth/v1/user results. There is no
// rate limiter in front of this function, so without a cache a bot stuffing
// bearer tokens would force one outbound auth call per request (and even a
// legit user spamming the API would too). Failed lookups are cached 10s to
// stop token hammering; successes 30s to cut redundant calls without letting
// a revoked session linger. Bounded so a flood of unique tokens can't grow
// memory without limit.
const AUTH_CACHE_MAX_ENTRIES = 1000
const AUTH_CACHE_FAIL_TTL_MS = 10_000
const AUTH_CACHE_OK_TTL_MS = 30_000
const authCache = new Map<string, { expiresAt: number; userId: string | null }>()

function setAuthCache(key: string, userId: string | null, ttlMs: number): void {
  if (authCache.size >= AUTH_CACHE_MAX_ENTRIES) {
    // Map iterates in insertion order — drop the oldest entry.
    const oldest = authCache.keys().next().value
    if (oldest !== undefined) authCache.delete(oldest)
  }
  authCache.set(key, { expiresAt: Date.now() + ttlMs, userId })
}

/**
 * Validates a Supabase session access token and returns the user id.
 * Lets the web playground call the API with the logged-in user's session
 * (no API key needed). Returns null when the token is missing/invalid/expired.
 * Results are cached briefly (keyed on a hash of the token) so repeated
 * requests don't hammer Supabase Auth.
 */
async function resolveSessionUserId(
  token: string,
): Promise<{ userId: string | null; cacheKey: string }> {
  const cacheKey = await sha256Hex(token)
  if (!ANON_KEY) return { userId: null, cacheKey }
  const cached = authCache.get(cacheKey)
  if (cached) {
    if (cached.expiresAt > Date.now()) return { userId: cached.userId, cacheKey }
    authCache.delete(cacheKey)
  }
  try {
    const res = await fetch(`${SUPABASE_URL}/auth/v1/user`, {
      headers: { apikey: ANON_KEY, Authorization: `Bearer ${token}` },
    })
    if (!res.ok) {
      setAuthCache(cacheKey, null, AUTH_CACHE_FAIL_TTL_MS)
      return { userId: null, cacheKey }
    }
    const data = (await res.json()) as { id?: string }
    const userId = typeof data.id === "string" ? data.id : null
    setAuthCache(cacheKey, userId, userId ? AUTH_CACHE_OK_TTL_MS : AUTH_CACHE_FAIL_TTL_MS)
    return { userId, cacheKey }
  } catch {
    setAuthCache(cacheKey, null, AUTH_CACHE_FAIL_TTL_MS)
    return { userId: null, cacheKey }
  }
}

async function supabaseFetch(path: string, init: RequestInit): Promise<{ status: number; data: unknown }> {
  const res = await fetch(`${SUPABASE_URL}/rest/v1/${path}`, {
    ...init,
    headers: {
      apikey: SERVICE_ROLE,
      Authorization: `Bearer ${SERVICE_ROLE}`,
      "Content-Type": "application/json",
      ...(init.headers ?? {}),
    },
  })
  const raw = await res.text()
  let data: unknown = null
  try {
    data = raw ? JSON.parse(raw) : null
  } catch {
    data = raw
  }
  return { status: res.status, data }
}

function luaValue(value: boolean | number | string): string {
  if (typeof value === "boolean") return value ? "true" : "false"
  if (typeof value === "number") return Number.isFinite(value) ? String(value) : "0"
  return `"${String(value)
    .replace(/\\/g, "\\\\")
    .replace(/"/g, '\\"')
    .replace(/\n/g, "\\n")
    .replace(/\r/g, "\\r")
    .replace(/\t/g, "\\t")
    .replace(/\0/g, "\\0")}"`
}

function toLongString(source: string): string {
  let equals = ""
  while (source.includes(`]${equals}]`)) equals += "="
  return `[${equals}[${source}]${equals}]`
}

function buildLua(
  source: string,
  seed: number,
  minify: boolean,
  stepOverrides: Record<string, { enabled?: boolean; [key: string]: unknown }>,
  securityLevel: "Fast" | "Balanced" | "Maximum",
): string {
  const overrides: string[] = []
  for (const [name, ov] of Object.entries(stepOverrides ?? {})) {
    if (!/^[A-Za-z_][A-Za-z0-9_]*$/.test(name)) continue
    overrides.push(`UserConfig.Steps.${name} = UserConfig.Steps.${name} or {}`)
    if (typeof ov.enabled === "boolean") {
      overrides.push(`UserConfig.Steps.${name}.Enabled = ${ov.enabled}`)
    }
    for (const [key, value] of Object.entries(ov)) {
      if (key === "enabled") continue
      if (!/^[A-Za-z_][A-Za-z0-9_]*$/.test(key)) continue
      if (typeof value === "boolean" || typeof value === "number" || typeof value === "string") {
        overrides.push(`UserConfig.Steps.${name}.${key} = ${luaValue(value)}`)
      }
    }
  }
  return `
warn = function() end
${polyfillsSource}
package.preload["bias"] = function()
${bundleSource}
end
local Obfuscator = require("bias")
math.randomseed(${seed})
local UserConfig = Obfuscator.Config:GetConfig("Default")
UserConfig.Debug = UserConfig.Debug or {}
-- TempFiles only: the sandbox has no filesystem. LuneCompatibility is
-- deliberately left alone - the bundle entry point sets it to false, and these
-- requests build output for Roblox.
UserConfig.Debug.TempFiles = false
UserConfig.Steps = UserConfig.Steps or {}
UserConfig.Steps.Minify = UserConfig.Steps.Minify or {}
UserConfig.Steps.Minify.Enabled = ${minify}
UserConfig.Security = UserConfig.Security or {}
UserConfig.Security.Level = ${luaValue(securityLevel)}
${overrides.join("\n")}
local ok, outputOrError = xpcall(function()
  return Obfuscator.Obfuscate(${toLongString(source)}, UserConfig)
end, debug.traceback)
if not ok then
  return "BIAS_ERROR:" .. tostring(outputOrError)
end
return outputOrError
`
}

let luaFactoryPromise: Promise<InstanceType<LuaFactoryCtor>> | null = null

function getLuaFactory(): Promise<InstanceType<LuaFactoryCtor>> {
  luaFactoryPromise ??= Promise.resolve(new (resolveLuaFactoryCtor())(GLUE_WASM_URI))
  return luaFactoryPromise
}

// Runs the generated Lua program in wasmoon (WASM). The factory (which holds the
// instantiated wasm) is cached; a fresh engine is created per request so globals
// never leak between requests. wasmoon surfaces Lua errors as JS exceptions.
async function runLua(code: string): Promise<{ ok: boolean; output?: string; error?: string }> {
  let engine: LuaEngine | null = null
  try {
    const factory = await getLuaFactory()
    engine = await factory.createEngine({ openStandardLibs: true })
    const value = await engine.doString(code)
    const output = value instanceof Uint8Array ? new TextDecoder().decode(value) : String(value ?? "")
    return { ok: true, output }
  } catch (error) {
    return { ok: false, error: error instanceof Error ? error.message : String(error) }
  } finally {
    engine?.global.close()
  }
}

type Authed = {
  userId: string
  plan: string
  extraObfuscations: number
  monthUsed: number
  // Only set for Supabase session auth — lets account deletion drop the cached
  // session lookup so the deleted user's token stops working immediately.
  sessionCacheKey?: string
}

async function authenticate(request: Request): Promise<{ authed: Authed } | { error: Response }> {
  const authHeader = request.headers.get("Authorization") ?? ""
  const token = authHeader.startsWith("Bearer ") ? authHeader.slice("Bearer ".length).trim() : ""
  if (!token) {
    return { error: json({ error: "Missing or invalid API key / session." }, 401) }
  }
  let userId: string
  let sessionCacheKey: string | undefined
  if (token.startsWith("bias_")) {
    // API key (stored as a SHA-256 hash).
    const keyHash = await sha256Hex(token)
    const keyResult = await supabaseFetch(
      `api_keys?select=id,user_id,revoked&key_hash=eq.${keyHash}`,
      { method: "GET" },
    )
    const keys = Array.isArray(keyResult.data) ? keyResult.data : []
    const key = keys.find((k: Record<string, unknown>) => !k.revoked)
    if (!key) {
      return { error: json({ error: "Missing or invalid API key / session." }, 401) }
    }
    userId = String(key.user_id)
    void supabaseFetch("rpc/touch_api_key", {
      method: "POST",
      body: JSON.stringify({ p_key_id: key.id }),
    })
  } else {
    // Supabase session token from the web playground.
    const session = await resolveSessionUserId(token)
    if (!session.userId) {
      return { error: json({ error: "Missing or invalid API key / session." }, 401) }
    }
    userId = session.userId
    sessionCacheKey = session.cacheKey
  }

  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(userId)) {
    return { error: json({ error: "Invalid session." }, 401) }
  }

  const profileResult = await supabaseFetch(`profiles?select=plan,extra_obfuscations&user_id=eq.${userId}`, { method: "GET" })
  const profile = Array.isArray(profileResult.data) ? (profileResult.data[0] as Record<string, unknown> | undefined) : undefined
  // Purchasing is disabled while the site is free, so a missing profile falls
  // back to the plan every account starts on.
  const plan = typeof profile?.plan === "string" ? profile.plan : "basic"
  const extraObfuscations = typeof profile?.extra_obfuscations === "number" ? profile.extra_obfuscations : 0

  const now = new Date()
  const monthPrefix = now.toISOString().slice(0, 7)
  const usageResult = await supabaseFetch(
    `usage?select=request_count&user_id=eq.${userId}&usage_date=gte.${monthPrefix}-01`,
    { method: "GET" },
  )
  const usageRows = Array.isArray(usageResult.data) ? (usageResult.data as Record<string, unknown>[]) : []
  let monthUsed = 0
  for (const row of usageRows) {
    monthUsed += typeof row.request_count === "number" ? row.request_count : 0
  }

  return { authed: { userId, plan, extraObfuscations, monthUsed, sessionCacheKey } }
}

function recordUsage(userId: string): void {
  const today = new Date().toISOString().slice(0, 10)
  void supabaseFetch("rpc/record_usage", {
    method: "POST",
    body: JSON.stringify({ p_user_id: userId, p_usage_date: today }),
  }).catch(() => {
    // usage tracking is best-effort; never fail the request for it
  })
}

function checkLimits(authed: Authed, source: string): { error?: Response } {
  const plan = PLANS[authed.plan] ?? PLANS.basic
  const quota = plan.monthly + authed.extraObfuscations
  if (authed.monthUsed >= quota) {
    return { error: json({ error: "Monthly quota reached, or you are being rate limited." }, 429) }
  }
  if (source.length > plan.chars) {
    return { error: json({ error: "The script exceeds your character limit." }, 400) }
  }
  return {}
}

function enforceUserRateLimit(authed: Authed, action: "obf" | "minify" | "account"): Response | null {
  const plan = PLANS[authed.plan] ?? PLANS.basic
  const limit =
    action === "obf" ? plan.obfPerMinute : action === "minify" ? plan.minifyPerMinute : ACCOUNT_LIMIT_PER_MINUTE
  const result = userRateLimiter.allow(`${authed.userId}:${action}`, limit, 60_000)
  if (!result.allowed) {
    return rateLimited(result.retryAfterSec)
  }
  return null
}

async function handleObfuscate(request: Request, authed: Authed): Promise<Response> {
  const rateLimitError = enforceUserRateLimit(authed, "obf")
  if (rateLimitError) return rateLimitError
  let body: { script?: unknown; options?: unknown; seed?: unknown; minify?: unknown }
  try {
    body = await request.json()
  } catch {
    return json({ error: "Malformed JSON." }, 400)
  }
  if (typeof body.script !== "string" || body.script.length === 0) {
    return json({ error: "Malformed JSON." }, 400)
  }
  const limitError = checkLimits(authed, body.script)
  if (limitError.error) return limitError.error
  if (body.script.length > SERVER_MAX_SCRIPT_CHARS) {
    return json(
      {
        error: `This script is too large for the web API's server budget (currently ~${Math.floor(SERVER_MAX_SCRIPT_CHARS / 1000)}KB). Use the desktop Bias CLI for larger scripts.`,
      },
      400,
    )
  }

  const options = (body.options ?? {}) as Record<string, { enabled?: boolean; [key: string]: unknown }>

  if (options.Vmify?.Mode !== undefined && !isVmMode(options.Vmify.Mode)) {
    return json(
      {
        error: `Unknown VM mode ${JSON.stringify(options.Vmify.Mode)}. Valid modes: ${VM_MODES.join(", ")} (default ${DEFAULT_VM_MODE}).`,
      },
      400,
    )
  }

  const stepOverrides: Record<string, { enabled?: boolean; [key: string]: unknown }> = {}
  for (const step of CONFIGURABLE_STEPS) {
    if (options[step] && typeof options[step] === "object") {
      stepOverrides[step] = options[step] as { enabled?: boolean; [key: string]: unknown }
    }
  }
  const seed =
    typeof body.seed === "number" && Number.isFinite(body.seed)
      ? Math.max(1, Math.floor(body.seed))
      : Math.floor(Math.random() * 2147483646) + 1
  const minify = body.minify !== false
  const securityLevel = options.Security?.Level === "Fast" || options.Security?.Level === "Maximum"
    ? options.Security.Level
    : "Balanced"

  recordUsage(authed.userId)
  const code = buildLua(body.script, seed, minify, stepOverrides, securityLevel)
  const result = await runLua(code)
  if (!result.ok || !result.output) {
    return json({ error: "Obfuscation failed: " + (result.error ?? "unknown") }, 500)
  }
  if (result.output.startsWith("BIAS_ERROR:")) {
    return json({ error: "Obfuscation failed: " + result.output.slice(11, 2000) }, 500)
  }
  return text(result.output)
}

async function handleMinify(request: Request, authed: Authed): Promise<Response> {
  const rateLimitError = enforceUserRateLimit(authed, "minify")
  if (rateLimitError) return rateLimitError
  let body: { script?: unknown }
  try {
    body = await request.json()
  } catch {
    return json({ error: "Malformed JSON." }, 400)
  }
  if (typeof body.script !== "string" || body.script.length === 0) {
    return json({ error: "Malformed JSON." }, 400)
  }
  const limitError = checkLimits(authed, body.script)
  if (limitError.error) return limitError.error
  if (body.script.length > SERVER_MAX_SCRIPT_CHARS) {
    return json(
      {
        error: `This script is too large for the web API's server budget (currently ~${Math.floor(SERVER_MAX_SCRIPT_CHARS / 1000)}KB). Use the desktop Bias CLI for larger scripts.`,
      },
      400,
    )
  }

  const stepOverrides: Record<string, { enabled?: boolean }> = {}
  for (const step of CONFIGURABLE_STEPS) {
    stepOverrides[step] = { enabled: false }
  }
  const seed = Math.floor(Math.random() * 2147483646) + 1

  recordUsage(authed.userId)
  const code = buildLua(body.script, seed, true, stepOverrides, "Balanced")
  const result = await runLua(code)
  if (!result.ok || !result.output) {
    return json({ error: "Minification failed: " + (result.error ?? "unknown") }, 500)
  }
  if (result.output.startsWith("BIAS_ERROR:")) {
    return json({ error: "Minification failed: " + result.output.slice(11, 2000) }, 500)
  }
  return text(result.output)
}

async function handleAccount(authed: Authed): Promise<Response> {
  const rateLimitError = enforceUserRateLimit(authed, "account")
  if (rateLimitError) return rateLimitError
  let email = ""
  try {
    const adminRes = await fetch(`${SUPABASE_URL}/auth/v1/admin/users/${authed.userId}`, {
      headers: { apikey: SERVICE_ROLE, Authorization: `Bearer ${SERVICE_ROLE}` },
    })
    const admin = (await adminRes.json()) as { email?: string }
    email = admin.email ?? ""
  } catch {
    // email is best-effort
  }
  const plan = PLANS[authed.plan] ?? PLANS.basic
  const quota = plan.monthly + authed.extraObfuscations
  const now = new Date()
  const nextMonth = new Date(now.getUTCFullYear(), now.getUTCMonth() + 1, 1).toISOString()
  return json({
    id: authed.userId,
    email,
    plan: {
      name: authed.plan,
      maxScriptChars: plan.chars,
      monthlyQuota: plan.monthly,
      tokenPriceCents: plan.tokenPriceCents,
      allowedOptions: CONFIGURABLE_STEPS,
      vmModes: VM_MODES,
      defaultVmMode: DEFAULT_VM_MODE,
    },
    tokens: authed.extraObfuscations,
    usage: {
      used: authed.monthUsed,
      quota,
      obfuscationCount: authed.monthUsed,
      resetsAt: nextMonth,
    },
  })
}

async function handleDeleteAccount(authed: Authed): Promise<Response> {
  const rateLimitError = enforceUserRateLimit(authed, "account")
  if (rateLimitError) return rateLimitError
  try {
    const res = await fetch(`${SUPABASE_URL}/auth/v1/admin/users/${authed.userId}`, {
      method: "DELETE",
      headers: { apikey: SERVICE_ROLE, Authorization: `Bearer ${SERVICE_ROLE}` },
    })
    if (!res.ok) {
      console.error("delete-account failed:", res.status, await res.text())
      return json({ error: "Failed to delete account." }, res.status >= 500 ? res.status : 500)
    }
    // Deleting the auth user cascades to profiles/usage/api_keys (FK on delete
    // cascade). Drop the cached session lookup too, otherwise this now-deleted
    // user's token would keep authenticating until the cache entry expires.
    if (authed.sessionCacheKey) authCache.delete(authed.sessionCacheKey)
    return json({ ok: true })
  } catch (error) {
    console.error("delete-account failed:", error)
    return json({ error: "Failed to delete account." }, 500)
  }
}

Deno.serve(async (request: Request) => {
  const origin = request.headers.get("Origin") ?? ""
  const originAllowed = ALLOWED_ORIGINS.includes(origin)
  const corsHeaders: Record<string, string> = { "Vary": "Origin" }
  if (originAllowed) {
    corsHeaders["Access-Control-Allow-Origin"] = origin
    corsHeaders["Access-Control-Allow-Methods"] = "GET, POST, OPTIONS"
    corsHeaders["Access-Control-Allow-Headers"] = "Authorization, Content-Type"
    corsHeaders["Access-Control-Max-Age"] = "86400"
  }

  if (request.method === "OPTIONS") {
    // Reject preflights from disallowed origins instead of echoing a default
    // allow-origin back at them, so a hostile site never gets a usable CORS
    // grant for the account/obfuscation endpoints.
    if (!originAllowed) {
      return new Response(null, { status: 403 })
    }
    return new Response(null, { status: 204, headers: corsHeaders })
  }

  const ip = clientIp(request)
  const ipLimit = ipRateLimiter.allow(ip, GLOBAL_IP_LIMIT_PER_MINUTE, 60_000)
  if (!ipLimit.allowed) {
    return rateLimited(ipLimit.retryAfterSec)
  }

  const handle = async (): Promise<Response> => {
    const url = new URL(request.url)
    // Supabase serves the function under /functions/v1/bias, but its own runtime
    // presents the path as /bias/... — strip either prefix.
    const path = url.pathname.replace(/^\/functions\/v1\/bias/, "").replace(/^\/bias/, "") || "/"

    const auth = await authenticate(request)
    if ("error" in auth) {
      // Count failed auth per IP so a brute-force flood can't keep hammering
      // the Supabase auth/db lookups behind `authenticate`.
      const failLimit = authFailRateLimiter.allow(ip, AUTH_FAIL_LIMIT_PER_MINUTE, 60_000)
      if (!failLimit.allowed) {
        return rateLimited(failLimit.retryAfterSec)
      }
      return auth.error
    }

    if (request.method === "GET" && path === "/account") {
      return handleAccount(auth.authed)
    }
    if (request.method === "POST" && path === "/v2/delete-account") {
      return handleDeleteAccount(auth.authed)
    }
    if (request.method === "POST" && path === "/v2/obf") {
      return handleObfuscate(request, auth.authed)
    }
    if (request.method === "POST" && path === "/v2/minify") {
      return handleMinify(request, auth.authed)
    }
    return json({ error: "Not found." }, 404)
  }

  const response = await handle()
  for (const [key, value] of Object.entries(corsHeaders)) {
    response.headers.set(key, value)
  }
  return response
})
