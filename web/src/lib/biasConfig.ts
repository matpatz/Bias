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
