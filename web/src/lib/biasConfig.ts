import rawConfig from "../../../src/Data/Config.json"

type RawStep = {
  Configural?: boolean
  Enabled?: boolean
  [key: string]: unknown
}

export type ConfigValue = boolean | number | string

export type StepOption = {
  key: string
  value: ConfigValue
}

export type ConfigurableStep = {
  name: string
  enabled: boolean
  options: StepOption[]
}

const steps = rawConfig.Steps as Record<string, RawStep>

/** Sub-options that must never be exposed to the user, per step. */
const HIDDEN_OPTIONS: Record<string, string[]> = {
  AntiTamper: ["InjectionMethod"],
}

/** Human-friendly descriptions shown next to each option in the Studio. */
export const STEP_DESCRIPTIONS: Record<string, string> = {
  Macros: "Applies function-based macros (e.g. `ENCSTR`, `OMIT(fn)`) to control obfuscation.",
  FunctionInliner: "Inlines small non-recursive functions so more of the script passes through the pipeline.",
  ControlFlowScrambling: "Scrambles branch evaluation order to dissolve conditional structure.",
  ControlFlowTraps: "Plants inert junk loops and breaks in the output to derail Lua decompilers.",
  ControlFlowFlattening: "Flattens branches and loops into an opaque state machine.",
  ArithmeticToExpression: "Rewrites arithmetic into equivalent but harder-to-read expressions.",
  SplitStrings: "Splits string literals across multiple chunks.",
  NumbersToExpressions: "Rewrites number literals into computed expressions.",
  BoolToExpression: "Rewrites boolean literals into computed expressions.",
  ProxifyLocals: "Wraps locals in proxy tables to hide access patterns.",
  AntiTamper: "Instruments the script to detect debuggers and tampering.",
  Vmify: "Compiles the script into a custom virtual machine.",
  Compression: "Compresses the final output with a runtime decoder.",
}

/**
 * The pipeline steps a user can toggle in the Studio, derived from
 * `src/Data/Config.json` (filtered on the `Configural` flag — spelled that
 * way in the config file).
 */
export const CONFIGURABLE_STEPS: ConfigurableStep[] = Object.entries(steps)
  .filter(([, step]) => step.Configural === true)
  .map(([name, step]) => ({
    name,
    enabled: Boolean(step.Enabled),
    options: Object.entries(step)
      .filter(([key]) => key !== "Configural" && key !== "Enabled")
      .filter(([key]) => !(HIDDEN_OPTIONS[name] ?? []).includes(key))
      .filter(([, value]) => typeof value === "boolean" || typeof value === "number" || typeof value === "string")
      .map(([key, value]) => ({ key, value: value as ConfigValue })),
  }))

/** Empty overrides (every configurable step at its baked-in default). */
export function defaultStepOverrides(): Record<string, { enabled: boolean; [key: string]: ConfigValue }> {
  const overrides: Record<string, { enabled: boolean; [key: string]: ConfigValue }> = {}
  for (const step of CONFIGURABLE_STEPS) {
    overrides[step.name] = { enabled: step.enabled }
  }
  return overrides
}
