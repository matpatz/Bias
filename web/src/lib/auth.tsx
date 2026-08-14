import { createContext, useContext, useEffect, useMemo, useState, type ReactNode } from "react"
import type { User } from "@supabase/supabase-js"

import { isSupabaseConfigured, supabase } from "./supabase"

type AuthResult = { error: string | null }

type AuthState = {
  user: User | null
  loading: boolean
  signIn: (email: string, password: string) => Promise<AuthResult>
  signUp: (email: string, password: string) => Promise<AuthResult & { needsConfirmation: boolean }>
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
      signIn: async (email, password) => {
        if (!isSupabaseConfigured) {
          return { error: "Authentication is not configured on this deployment." }
        }
        const { error } = await supabase!.auth.signInWithPassword({ email, password })
        return { error: error?.message ?? null }
      },
      signUp: async (email, password) => {
        if (!isSupabaseConfigured) {
          return { error: "Authentication is not configured on this deployment.", needsConfirmation: false }
        }
        const { data, error } = await supabase!.auth.signUp({ email, password })
        return {
          error: error?.message ?? null,
          needsConfirmation: !data.session,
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
