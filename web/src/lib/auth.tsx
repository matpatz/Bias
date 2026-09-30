import { createContext, useContext, useEffect, useMemo, useState, type ReactNode } from "react"
import type { User } from "@supabase/supabase-js"

import { normalizeEmail, validateSignupEmail } from "./emailValidation"
import { isSupabaseConfigured, supabase } from "./supabase"

type AuthResult = { error: string | null }

type SignUpResult = AuthResult & {
  needsConfirmation: boolean
  /**
   * The address already belongs to an account. When email confirmations are
   * enabled Supabase answers a duplicate signup with a synthetic user that has
   * no identities and no error, so signup has to flag it itself — otherwise
   * the page claims a brand new account was created for an email that already
   * has one and no confirmation email ever arrives.
   */
  alreadyRegistered: boolean
}

type AuthState = {
  user: User | null
  loading: boolean
  signIn: (email: string, password: string, captchaToken?: string) => Promise<AuthResult>
  signUp: (email: string, password: string, captchaToken?: string) => Promise<SignUpResult>
  signOut: () => Promise<void>
}

const AuthContext = createContext<AuthState | null>(null)

export function AuthProvider({ children }: { children: ReactNode }) {
  const [user, setUser] = useState<User | null>(null)
  const [loading, setLoading] = useState(true)

  useEffect(() => {
    if (!isSupabaseConfigured) {
      setLoading(false)
      return
    }

    let cancelled = false
    // True when we arrived via an auth redirect (e.g. email verification link)
    // that carries the session tokens in the URL fragment.
    const cameFromAuthRedirect = /#(?:access_token|refresh_token|error|code)=/.test(window.location.hash)

    void supabase!.auth.getSession().then(({ data }) => {
      if (cancelled) {
        return
      }
      const sessionUser = data.session?.user ?? null
      setUser(sessionUser)
      setLoading(false)
      if (cameFromAuthRedirect && sessionUser) {
        window.location.hash = "#/dashboard/studio"
      }
    })

    const { data: subscription } = supabase!.auth.onAuthStateChange((_event, session) => {
      setUser(session?.user ?? null)
    })

    return () => {
      cancelled = true
      subscription.subscription.unsubscribe()
    }
  }, [])

  const value = useMemo<AuthState>(
    () => ({
      user,
      loading,
      signIn: async (email, password, captchaToken) => {
        if (!isSupabaseConfigured) {
          return { error: "Authentication is not configured on this deployment." }
        }
        const { error } = await supabase!.auth.signInWithPassword({
          email: normalizeEmail(email),
          password,
          options: captchaToken ? { captchaToken } : undefined,
        })
        return { error: error?.message ?? null }
      },
      signUp: async (email, password, captchaToken) => {
        if (!isSupabaseConfigured) {
          return {
            error: "Authentication is not configured on this deployment.",
            needsConfirmation: false,
            alreadyRegistered: false,
          }
        }
        const validationError = validateSignupEmail(email)
        if (validationError) {
          return { error: validationError, needsConfirmation: false, alreadyRegistered: false }
        }
        const { data, error } = await supabase!.auth.signUp({
          email: normalizeEmail(email),
          password,
          options: captchaToken ? { captchaToken } : undefined,
        })

        // Supabase keeps duplicate signups indistinguishable from fresh ones
        // (a user object with an empty `identities` array, no session, no
        // error) so the endpoint can't be used to enumerate accounts. Catch it
        // here so a second signup for the same email is never reported as a
        // newly created account. Configurations without that obfuscation
        // return a plain "User already registered" error instead — treat both
        // the same way.
        const alreadyRegistered =
          (error !== null && /already\s+registered/i.test(error.message)) ||
          (error === null && data.user !== null && (data.user.identities ?? []).length === 0)

        if (alreadyRegistered) {
          return { error: null, needsConfirmation: false, alreadyRegistered: true }
        }

        return {
          error: error?.message ?? null,
          needsConfirmation: !data.session,
          alreadyRegistered: false,
        }
      },
      signOut: async () => {
        if (isSupabaseConfigured) {
          await supabase!.auth.signOut()
        }
      },
    }),
    [user, loading],
  )

  return <AuthContext.Provider value={value}>{children}</AuthContext.Provider>
}

export function useAuth(): AuthState {
  const context = useContext(AuthContext)
  if (!context) {
    throw new Error("useAuth must be used within an AuthProvider")
  }
  return context
}
