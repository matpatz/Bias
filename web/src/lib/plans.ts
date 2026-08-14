export type PlanName = "free" | "basic" | "plus"

export type PlanInfo = {
  label: string
  requestsPerDay: number
  charLimit: number
}

/** Per-plan limits shown in the dashboard and used to display usage. */
export const PLANS: Record<PlanName, PlanInfo> = {
  free: { label: "Free", requestsPerDay: 0, charLimit: 200_000 },
  basic: { label: "Basic", requestsPerDay: 10, charLimit: 5_000_000 },
  plus: { label: "Plus", requestsPerDay: 80, charLimit: 10_000_000 },
}

export const PLAN_NAMES: PlanName[] = ["free", "basic", "plus"]

export function isPlanName(value: string): value is PlanName {
  return PLAN_NAMES.includes(value as PlanName)
}
