// Purchasing is disabled while Bias is free. Restore this module (and the
// commented-out Top Ups section in dashboard/BillingView.tsx) to sell top-ups again.
//
// import { supabase } from "./supabase"
//
// /**
//  * Purchases top-up tokens. The client only sends the quantity — the server-side
//  * `buy_topup` RPC derives the token price from the caller's plan, records the
//  * purchase, and atomically credits the balance.
//  */
// export async function buyTopup(tokens: number): Promise<void> {
//   if (!supabase) {
//     throw new Error("Supabase is not configured")
//   }
//   const { error } = await supabase.rpc("buy_topup", { tokens })
//   if (error) {
//     throw error
//   }
// }
//
// export type TopupRow = {
//   id: number
//   tokens: number
//   price_cents: number
//   created_at: string
// }
//
// export async function listTopups(userId: string): Promise<TopupRow[]> {
//   if (!supabase) {
//     return []
//   }
//   const { data, error } = await supabase
//     .from("topups")
//     .select("id, tokens, price_cents, created_at")
//     .eq("user_id", userId)
//     .order("created_at", { ascending: false })
//     .limit(20)
//   if (error) {
//     throw error
//   }
//   return (data ?? []) as TopupRow[]
// }
