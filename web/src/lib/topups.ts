import { supabase } from "./supabase"

/**
 * Purchases top-up tokens. Calls the server-side `buy_topup` RPC which records
 * the purchase and atomically credits the account's extra obfuscations, so the
 * balance can't be forged by editing the profile directly.
 */
export async function buyTopup(tokens: number, priceCents: number): Promise<void> {
  if (!supabase) {
    throw new Error("Supabase is not configured")
  }
  const { error } = await supabase.rpc("buy_topup", { tokens, price_cents: priceCents })
  if (error) {
    throw error
  }
}

export type TopupRow = {
  id: number
  tokens: number
  price_cents: number
  created_at: string
}

export async function listTopups(userId: string): Promise<TopupRow[]> {
  if (!supabase) {
    return []
  }
  const { data, error } = await supabase
    .from("topups")
    .select("id, tokens, price_cents, created_at")
    .eq("user_id", userId)
    .order("created_at", { ascending: false })
    .limit(20)
  if (error) {
    throw error
  }
  return (data ?? []) as TopupRow[]
}
