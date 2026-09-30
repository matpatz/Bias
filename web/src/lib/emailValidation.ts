/**
 * Client-side signup email validation.
 *
 * Format-only checks. The authoritative disposable/temporary domain blocklist
 * is enforced server-side by the Supabase `before_user_created` auth hook
 * (backed by the `disposable-email-domains` package), so the list is never
 * shipped to the browser.
 */

/** Trim and lowercase an email so lookups and logins are case-insensitive. */
export function normalizeEmail(email: string): string {
  return email.trim().toLowerCase()
}

/**
 * Validate a signup email. Returns a human-readable error message, or `null`
 * when the address is acceptable.
 */
export function validateSignupEmail(email: string): string | null {
  const normalized = normalizeEmail(email)

  if (!normalized) {
    return "Please enter your email address."
  }
  if (normalized.length > 254) {
    return "That email address is too long."
  }

  const atIndex = normalized.indexOf("@")
  if (atIndex <= 0 || atIndex !== normalized.lastIndexOf("@")) {
    return "That email address isn't formatted correctly."
  }

  const local = normalized.slice(0, atIndex)
  const domain = normalized.slice(atIndex + 1)

  if (local.length === 0 || local.length > 64) {
    return "That email address isn't formatted correctly."
  }
  // Local part: letters, digits and a conservative set of allowed symbols.
  if (!/^[a-z0-9.!#$%&'*+/=?^_`{|}~-]+$/.test(local)) {
    return "That email address isn't formatted correctly."
  }
  if (local.startsWith(".") || local.endsWith(".") || local.includes("..")) {
    return "That email address isn't formatted correctly."
  }

  // Domain: requires at least one dot and a TLD of two or more letters.
  if (!/^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,}$/.test(domain)) {
    return "That email address isn't formatted correctly."
  }

  return null
}
