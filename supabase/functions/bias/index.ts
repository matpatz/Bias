// Bias Web API — Supabase Edge Function (Deno).
//
// Routes (proxied from bias.webingwme.workers.dev/api/* by the Cloudflare Worker):
//   GET  /account        -> account, plan, limits, today's usage
//   POST /v2/obf         -> full obfuscation pipeline
//   POST /v2/minify      -> pipeline optimizer only
//
// Auth: `Authorization: Bearer <api_key>` (api_keys table, SHA-256 hashed).

import fengariModule from "./fengari-web.js"
import { bundleBase64, polyfillsBase64 } from "./bundle-b64.ts"

// @ts-expect-error fengari-web is a CJS UMD bundle
const { lua, lauxlib, lualib, to_luastring } = fengariModule

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "https://dtfnhmehvzqcgwwdkmzh.supabase.co"
const SERVICE_ROLE = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? ""

const PLANS: Record<string, { monthly: number; chars: number; tokenPriceCents: number }> = {
  free: { monthly: 15, chars: 200_000, tokenPriceCents: 60 },
  basic: { monthly: 30, chars: 5_000_000, tokenPriceCents: 30 },
  plus: { monthly: 80, chars: 10_000_000, tokenPriceCents: 15 },
  // Secret internal admin tier — effectively unlimited.
  admin: { monthly: 1_000_000_000, chars: 1_000_000_000, tokenPriceCents: 0 },
}

const CONFIGURABLE_STEPS = [
  "Macros",
  "FunctionInliner",
  "ControlFlowScrambling",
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

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
  "Access-Control-Allow-Headers": "Authorization, Content-Type",
  "Access-Control-Max-Age": "86400",
}

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  })
}

function text(body: string, status = 200): Response {
  return new Response(body, { status, headers: { ...corsHeaders, "Content-Type": "text/plain; charset=utf-8" } })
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
  if (typeof value === "number") return String(value)
  return `"${String(value).replace(/\\/g, "\\\\").replace(/"/g, '\\"')}"`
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
UserConfig.Debug.TempFiles = false
UserConfig.Debug.LuneCompatibility = true
UserConfig.Steps = UserConfig.Steps or {}
UserConfig.Steps.Minify = UserConfig.Steps.Minify or {}
UserConfig.Steps.Minify.Enabled = ${minify}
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

function runLua(code: string): { ok: boolean; output?: string; error?: string } {
  const L = lauxlib.luaL_newstate()
  lualib.luaL_openlibs(L)
  lauxlib.luaL_loadstring(L, to_luastring(code))
  const status = lua.lua_pcall(L, 0, 1, 0)
  const read = (idx: number): string => {
    const tojs = (lua as Record<string, unknown>).lua_tojsstring
    if (typeof tojs === "function") {
      return String((tojs as (L: unknown, i: number) => string)(L, idx) ?? "")
    }
    const ts = lua.lua_tostring(L, idx)
    return ts == null ? "" : String(ts)
  }
  if (status !== lua.LUA_OK) {
    const err = read(-1)
    lua.lua_close(L)
    return { ok: false, error: err }
  }
  const output = read(-1)
  lua.lua_close(L)
  return { ok: true, output }
}

type Authed = {
  userId: string
  plan: string
  extraObfuscations: number
  monthUsed: number
}

async function authenticate(request: Request): Promise<{ authed: Authed } | { error: Response }> {
  const authHeader = request.headers.get("Authorization") ?? ""
  const token = authHeader.startsWith("Bearer ") ? authHeader.slice("Bearer ".length).trim() : ""
  if (!token) {
    return { error: json({ error: "Missing or invalid API key / session." }, 401) }
  }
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
  const userId = String(key.user_id)
  void supabaseFetch(`api_keys?id=eq.${key.id}`, {
    method: "PATCH",
    body: JSON.stringify({ last_used_at: new Date().toISOString() }),
  })

  const profileResult = await supabaseFetch(`profiles?select=plan,extra_obfuscations&user_id=eq.${userId}`, { method: "GET" })
  const profile = Array.isArray(profileResult.data) ? (profileResult.data[0] as Record<string, unknown> | undefined) : undefined
  const plan = typeof profile?.plan === "string" ? profile.plan : "free"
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

  return { authed: { userId, plan, extraObfuscations, monthUsed } }
}

function recordUsage(userId: string): void {
  const today = new Date().toISOString().slice(0, 10)
  void supabaseFetch(`usage?select=id,request_count&user_id=eq.${userId}&usage_date=eq.${today}`, {
    method: "GET",
  })
    .then((existing) => {
      const row = Array.isArray(existing.data) ? (existing.data[0] as Record<string, unknown> | undefined) : undefined
      if (row && row.id != null) {
        return supabaseFetch(`usage?id=eq.${row.id}`, {
          method: "PATCH",
          body: JSON.stringify({ request_count: Number(row.request_count ?? 0) + 1 }),
        })
      }
      return supabaseFetch("usage", {
        method: "POST",
        body: JSON.stringify({ user_id: userId, usage_date: today, request_count: 1 }),
      })
    })
    .catch(() => {
      // usage tracking is best-effort; never fail the request for it
    })
}

function checkLimits(authed: Authed, source: string): { error?: Response } {
  const plan = PLANS[authed.plan] ?? PLANS.free
  const quota = plan.monthly + authed.extraObfuscations
  if (authed.monthUsed >= quota) {
    return { error: json({ error: "Monthly quota reached, or you are being rate limited." }, 429) }
  }
  if (source.length > plan.chars) {
    return { error: json({ error: "The script exceeds your character limit." }, 400) }
  }
  return {}
}

async function handleObfuscate(request: Request, authed: Authed): Promise<Response> {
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

  const options = (body.options ?? {}) as Record<string, { enabled?: boolean; [key: string]: unknown }>

  // The VM compiler exceeds the free Edge Function's compute/memory cap (546
  // WORKER_RESOURCE_LIMIT), so it cannot run server-side right now. Reject it
  // cleanly instead of crashing, and keep it off by default so plain requests
  // always succeed.
  if (options.Vmify && typeof options.Vmify === "object" && options.Vmify.enabled === true) {
    return json({ error: "Vmify is not available on the API server (compute limit) — disable it." }, 403)
  }

  const stepOverrides: Record<string, { enabled?: boolean; [key: string]: unknown }> = { Vmify: { enabled: false } }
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

  recordUsage(authed.userId)
  const code = buildLua(body.script, seed, minify, stepOverrides)
  const result = runLua(code)
  if (!result.ok || !result.output) {
    return json({ error: "Obfuscation failed: " + (result.error ?? "unknown") }, 500)
  }
  if (result.output.startsWith("BIAS_ERROR:")) {
    return json({ error: "Obfuscation failed: " + result.output.slice(11, 2000) }, 500)
  }
  return text(result.output)
}

async function handleMinify(request: Request, authed: Authed): Promise<Response> {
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

  const stepOverrides: Record<string, { enabled?: boolean }> = {}
  for (const step of CONFIGURABLE_STEPS) {
    stepOverrides[step] = { enabled: false }
  }
  const seed = Math.floor(Math.random() * 2147483646) + 1

  recordUsage(authed.userId)
  const code = buildLua(body.script, seed, true, stepOverrides)
  const result = runLua(code)
  if (!result.ok || !result.output) {
    return json({ error: "Minification failed: " + (result.error ?? "unknown") }, 500)
  }
  if (result.output.startsWith("BIAS_ERROR:")) {
    return json({ error: "Minification failed: " + result.output.slice(11, 2000) }, 500)
  }
  return text(result.output)
}

async function handleAccount(authed: Authed): Promise<Response> {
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
  const plan = PLANS[authed.plan] ?? PLANS.free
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

Deno.serve(async (request: Request) => {
  if (request.method === "OPTIONS") {
    return new Response(null, { status: 204, headers: corsHeaders })
  }
  const url = new URL(request.url)
  // Supabase serves the function under /functions/v1/bias, but its own runtime
  // presents the path as /bias/... — strip either prefix.
  const path = url.pathname.replace(/^\/functions\/v1\/bias/, "").replace(/^\/bias/, "") || "/"

  const auth = await authenticate(request)
  if ("error" in auth) return auth.error

  if (request.method === "GET" && path === "/account") {
    return handleAccount(auth.authed)
  }
  if (request.method === "POST" && path === "/v2/obf") {
    return handleObfuscate(request, auth.authed)
  }
  if (request.method === "POST" && path === "/v2/minify") {
    return handleMinify(request, auth.authed)
  }
  return json({ error: "Not found." }, 404)
})
