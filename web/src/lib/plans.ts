export type PlanName = "free" | "basic" | "plus" | "admin"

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

/** Effectively unlimited cap used by the internal admin tier. */
export const UNLIMITED = 1_000_000_000

export const PLANS: Record<PlanName, PlanInfo> = {
  free: { label: "Free", monthlyObfuscations: 31, charLimit: 400_000, priceCents: 0, tokenPriceCents: 80 },
  basic: { label: "Basic", monthlyObfuscations: 62, charLimit: 10_000_000, priceCents: 700, tokenPriceCents: 30 },
  plus: { label: "Plus", monthlyObfuscations: 80, charLimit: 25_000_000, priceCents: 1400, tokenPriceCents: 15 },
  // Secret internal tier — never listed on pricing/landing/Billing.
  admin: { label: "Admin", monthlyObfuscations: UNLIMITED, charLimit: UNLIMITED, priceCents: 0, tokenPriceCents: 0 },
}

export const PLAN_NAMES: PlanName[] = ["free", "basic", "plus", "admin"]

/**
 * Plan every account starts on. Purchasing is disabled while the site is free,
 * so new profiles land on Basic (limits included) rather than the free tier.
 */
export const DEFAULT_PLAN: PlanName = "basic"

export function isPlanName(value: string): value is PlanName {
  return PLAN_NAMES.includes(value as PlanName)
}

export function formatCents(cents: number): string {
  return `$${(cents / 100).toFixed(cents % 100 === 0 ? 0 : 2)}`
}
