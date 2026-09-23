import { supabase } from "./supabase"

export type ApiKeyRow = {
  id: string
  name: string
  key_prefix: string
  created_at: string
  last_used_at: string | null
  /** Authenticated requests made with this key. */
  request_count: number
  revoked: boolean
}

function randomHex(bytes: number): string {
  const arr = new Uint8Array(bytes)
  crypto.getRandomValues(arr)
  return Array.from(arr, (b) => b.toString(16).padStart(2, "0")).join("")
}

export async function sha256Hex(input: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(input))
  return Array.from(new Uint8Array(digest), (b) => b.toString(16).padStart(2, "0")).join("")
}

export async function listApiKeys(userId: string): Promise<ApiKeyRow[]> {
  if (!supabase) {
    return []
  }
  const { data, error } = await supabase
    .from("api_keys")
    .select("id, name, key_prefix, created_at, last_used_at, request_count, revoked")
    .eq("user_id", userId)
    .order("created_at", { ascending: false })
  if (error) {
    throw error
  }
  return (data ?? []) as ApiKeyRow[]
}

/**
 * Creates a new API key, storing only a SHA-256 hash server-side.
 * Returns the raw secret exactly once — it cannot be recovered later.
 */
export async function createApiKey(userId: string, name: string): Promise<string> {
  if (!supabase) {
    throw new Error("Supabase is not configured")
  }
  const secret = `bias_${randomHex(32)}`
  const keyHash = await sha256Hex(secret)
  const keyPrefix = `bias_${secret.slice(5, 13)}`
  const { error } = await supabase.from("api_keys").insert({
    user_id: userId,
    name,
    key_hash: keyHash,
    key_prefix: keyPrefix,
  })
  if (error) {
    throw error
  }
  return secret
}

export async function revokeApiKey(id: string): Promise<void> {
  if (!supabase) {
    return
  }
  const { error } = await supabase.from("api_keys").update({ revoked: true }).eq("id", id)
  if (error) {
    throw error
  }
}

/**
 * Rerolls (rotates) an existing API key's secret. The new secret is hashed
 * client-side and stored via the ownership-checked `reroll_api_key` RPC; the
 * old secret is immediately invalidated and can never be recovered. Returns
 * the raw new secret exactly once — show it, don't log it.
 */
export async function rerollApiKey(id: string): Promise<string> {
  if (!supabase) {
    throw new Error("Supabase is not configured")
  }
  const secret = `bias_${randomHex(32)}`
  const keyHash = await sha256Hex(secret)
  const keyPrefix = `bias_${secret.slice(5, 13)}`
  const { error } = await supabase.rpc("reroll_api_key", {
    key_id: id,
    new_key_hash: keyHash,
    new_key_prefix: keyPrefix,
  })
  if (error) {
    throw error
  }
  return secret
}
