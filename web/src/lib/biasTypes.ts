export const PRESETS = ["Minify", "Weak", "Medium", "Strong"] as const
export const LUA_VERSIONS = ["Lua51", "LuaU"] as const

export type PresetName = (typeof PRESETS)[number]
export type LuaVersion = (typeof LUA_VERSIONS)[number]
export type LogLevel = "info" | "warn" | "error" | "debug"

/** Overrides for individual pipeline steps (from src/Data/Config.json). */
export interface BiasStepOverrides {
  [stepName: string]: {
    enabled?: boolean
    [key: string]: boolean | number | string | undefined
  }
}

export interface BiasOptions {
  source: string
  filename: string
  seed?: number
  minify?: boolean
  stepOverrides?: BiasStepOverrides
  // Legacy fields kept optional for backward compatibility with App.tsx.
  preset?: PresetName
  luaVersion?: LuaVersion
  prettyPrint?: boolean
}

export interface BiasLog {
  level: LogLevel
  message: string
}

export interface BiasSuccess {
  ok: true
  output: string
  logs: BiasLog[]
}

export interface BiasFailure {
  ok: false
  error: string
  logs: BiasLog[]
}

export type BiasResult = BiasSuccess | BiasFailure

export type WorkerRequest =
  | {
      id: number
      action: "obfuscate"
      options: BiasOptions
    }
  | {
      id: number
      action: "runScript"
      source: string
      filename: string
    }

export type WorkerResponse =
  | {
      id: number
      type: "result"
      result: BiasResult
    }
  | {
      id: number
      type: "log"
      log: BiasLog
    }
