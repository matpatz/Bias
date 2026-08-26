import glueWasmUrl from "wasmoon/dist/glue.wasm?url"

import type { BiasLog, BiasResult } from "@/lib/biasTypes"
import { toLuaLongString } from "./luaString"

// This module only RUNS USER SCRIPTS (wasmoon) — the obfuscation engine is NOT
// bundled here. Obfuscation happens server-side via the Supabase Edge Function
// (see @/lib/biasApi), so the engine source never ships to the browser.

type LuaFactoryConstructor = new (
  customWasmUri?: string,
  environmentVariables?: Record<string, string>,
) => {
  createEngine(options?: { openStandardLibs?: boolean }): Promise<{
    doString(luaCode: string): Promise<unknown>
    global: { close(): void }
  }>
}

let luaFactoryCtorPromise: Promise<LuaFactoryConstructor> | null = null

function resolveWasmUri(wasmUrl: string): string {
  if (typeof process !== "undefined" && process.versions?.node) {
    // Vite 7 exposed `/@fs/<abs>` in dev/test; Vite 8 exposes the raw absolute
    // path (which on Windows starts with a `/` before the drive letter, e.g.
    // `/C:/…`). In both cases Node's `fs` needs a plain filesystem path.
    let path = wasmUrl.startsWith("/@fs/") ? wasmUrl.slice("/@fs".length) : wasmUrl

    if (path.startsWith("file://")) {
      try {
        return new URL(path).pathname.replace(/^\/([A-Za-z]:)/, "$1")
      } catch {
        // fall through
      }
    }

    // Strip the leading `/` in front of a Windows drive letter (`/C:/…` → `C:/…`).
    path = path.replace(/^\/([A-Za-z]:)/, "$1")

    return path
  }

  return wasmUrl
}

async function getLuaFactoryConstructor(): Promise<LuaFactoryConstructor> {
  if (luaFactoryCtorPromise) {
    return luaFactoryCtorPromise
  }

  luaFactoryCtorPromise = import("wasmoon/dist/index.js").then((mod) => {
    const globalCandidate = (globalThis as { wasmoon?: { LuaFactory?: unknown } }).wasmoon?.LuaFactory
    const moduleCandidate = (mod as { LuaFactory?: unknown }).LuaFactory
    const defaultCandidate = (mod as { default?: { LuaFactory?: unknown } }).default?.LuaFactory
    const candidate = (globalCandidate ?? moduleCandidate ?? defaultCandidate) as LuaFactoryConstructor | undefined

    if (typeof candidate !== "function") {
      throw new Error("Unable to resolve LuaFactory export from wasmoon.")
    }

    return candidate
  })

  return luaFactoryCtorPromise
}

interface LuaScriptOptions {
  source: string
  filename: string
}

export function buildScriptRunLua(options: LuaScriptOptions): string {
  return `
local logs = {}
local unpackFn = table.unpack or unpack
local function pushLog(level, ...)
  local parts = {}
  for i = 1, select("#", ...) do
    parts[#parts + 1] = tostring(select(i, ...))
  end
  if type(_G.__biasPushLog) == "function" then
    _G.__biasPushLog(level, unpackFn(parts))
  end
  logs[#logs + 1] = { level = level, message = table.concat(parts, " ") }
end

print = function(...)
  pushLog("info", ...)
end

local ok, err = xpcall(function()
  local chunk, loadErr = load(${toLuaLongString(options.source)}, ${toLuaLongString(options.filename)}, "t")
  if not chunk then
    error(loadErr)
  end
  chunk()
end, debug.traceback)

if not ok then
  pushLog("error", err)
end

return { ok = ok, output = "", error = ok and "" or err, logs = logs }
`
}

function normalizeLogs(logs: unknown): BiasLog[] {
  if (!Array.isArray(logs)) {
    return []
  }

  return logs.map((entry) => {
    const candidate = entry as { level?: unknown; message?: unknown }
    return {
      level: candidate.level === "warn" || candidate.level === "error" || candidate.level === "debug" ? candidate.level : "info",
      message: String(candidate.message ?? ""),
    }
  })
}

export async function runLuaScript(
  options: LuaScriptOptions,
  onLog?: (log: BiasLog) => void,
): Promise<BiasResult> {
  let lua: Awaited<ReturnType<InstanceType<LuaFactoryConstructor>["createEngine"]>> | null = null

  try {
    const LuaFactory = await getLuaFactoryConstructor()
    lua = await new LuaFactory(resolveWasmUri(glueWasmUrl)).createEngine({ openStandardLibs: true })
    if (onLog) {
      const luaGlobal = lua.global as unknown as {
        set?: (name: string, value: (...args: unknown[]) => void) => void
      }
      luaGlobal.set?.("__biasPushLog", (level: unknown, ...parts: unknown[]) => {
        const normalized: BiasLog = {
          level: level === "warn" || level === "error" || level === "debug" ? level : "info",
          message: parts.map((part) => String(part)).join(" "),
        }
        onLog(normalized)
      })
    }

    const result = (await lua.doString(buildScriptRunLua(options))) as {
      ok?: unknown
      output?: unknown
      error?: unknown
      logs?: unknown
    }
    if (result.ok === false) {
      return {
        ok: false,
        error: String(result.error ?? "Script execution failed"),
        logs: normalizeLogs(result.logs),
      }
    }

    return { ok: true, output: String(result.output ?? ""), logs: normalizeLogs(result.logs) }
  } catch (error) {
    return {
      ok: false,
      error: error instanceof Error ? error.message : String(error),
      logs: [],
    }
  } finally {
    lua?.global.close()
  }
}
