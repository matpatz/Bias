export type PlanName = "free" | "basic" | "plus"

export type PlanInfo = {
  label: string
  /** Obfuscations included per month. */
  monthlyObfuscations: number
  /** Max characters per script. */
  charLimit: number
  /** Monthly subscription price in cents (0 = free). */
  priceCents: number
  /** Price per top-up token in cents (1 token = 1 extra obfuscation this month). */
  tokenPriceCents: number
}

export const PLANS: Record<PlanName, PlanInfo> = {
  free: { label: "Free", monthlyObfuscations: 15, charLimit: 200_000, priceCents: 0, tokenPriceCents: 60 },
  basic: { label: "Basic", monthlyObfuscations: 30, charLimit: 5_000_000, priceCents: 700, tokenPriceCents: 30 },
  plus: { label: "Plus", monthlyObfuscations: 80, charLimit: 10_000_000, priceCents: 1400, tokenPriceCents: 15 },
}

export const PLAN_NAMES: PlanName[] = ["free", "basic", "plus"]

export function isPlanName(value: string): value is PlanName {
  return PLAN_NAMES.includes(value as PlanName)
}

export function formatCents(cents: number): string {
  return `$${(cents / 100).toFixed(cents % 100 === 0 ? 0 : 2)}`
}
