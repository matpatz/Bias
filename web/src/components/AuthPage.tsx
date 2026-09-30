import { useState, type FormEvent } from "react"
import { Eye, EyeOff, Loader2, LogOut } from "lucide-react"

import { BrandMark } from "@/components/BrandMark"
import { Button } from "@/components/ui/button"
import { Input } from "@/components/ui/input"
import { Label } from "@/components/ui/label"
import TurnstileWidget from "@/components/TurnstileWidget"
import { useAuth } from "@/lib/auth"
import { isSupabaseConfigured } from "@/lib/supabase"
import { isTurnstileConfigured } from "@/lib/turnstile"
import { cn } from "@/lib/utils"

type Mode = "sign-in" | "sign-up"

export default function AuthPage() {
  const { user, loading, signIn, signUp, signOut } = useAuth()
  const [mode, setMode] = useState<Mode>("sign-in")
  const [email, setEmail] = useState("")
  const [password, setPassword] = useState("")
  const [showPassword, setShowPassword] = useState(false)
  const [submitting, setSubmitting] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const [notice, setNotice] = useState<string | null>(null)
  const [captchaToken, setCaptchaToken] = useState<string | null>(null)
  const [captchaKey, setCaptchaKey] = useState(0)

  async function handleSubmit(event: FormEvent) {
    event.preventDefault()
    setError(null)
    setNotice(null)

    if (isTurnstileConfigured && !captchaToken) {
      setError("Please complete the security check below.")
      return
    }

    setSubmitting(true)
    try {
      if (mode === "sign-in") {
        const result = await signIn(email, password, captchaToken ?? undefined)
        if (result.error) {
          setError(result.error)
          return
        }
        window.location.hash = "#/dashboard/studio"
        return
      }

      const result = await signUp(email, password, captchaToken ?? undefined)
      if (result.error) {
        setError(result.error)
        return
      }
      if (result.alreadyRegistered) {
        // Never tell someone a second account was created for an address that
        // already has one — send them to the sign-in tab instead.
        setMode("sign-in")
        setPassword("")
        setNotice("An account with that email already exists. Sign in instead.")
        return
      }
      if (result.needsConfirmation) {
        setNotice("Account created — check your email to confirm your account before signing in.")
        setMode("sign-in")
        return
      }
      window.location.hash = "#/dashboard/studio"
    } finally {
      setSubmitting(false)
      // Turnstile tokens are single-use; refresh the challenge for the next attempt.
      setCaptchaToken(null)
      setCaptchaKey((key) => key + 1)
    }
  }

  async function handleSignOut() {
    await signOut()
    setMode("sign-in")
    setEmail("")
    setPassword("")
  }

  const isBusy = submitting || loading

  return (
    <div className="landing min-h-screen bg-background text-foreground">
      <header className="flex h-16 items-center border-b border-white/10 px-6">
        <a href="#/" className="flex items-center gap-2 text-white" aria-label="Bias home">
          <BrandMark />
          <span className="text-lg font-semibold tracking-tight">Bias</span>
        </a>
      </header>

      <main className="flex min-h-[calc(100vh-4rem)] items-center justify-center px-6 py-16">
        <div className="w-full max-w-sm">
          <div className="mb-6 text-center">
            <h1 className="text-2xl font-semibold tracking-tight text-white">
              {mode === "sign-in" ? "Welcome back" : "Create your account"}
            </h1>
            <p className="mt-2 text-sm text-muted-foreground">
              {mode === "sign-in"
                ? "Sign in to continue to Bias."
                : "Sign up free and start obfuscating."}
            </p>
          </div>

          <div className="rounded-xl border border-white/10 bg-card p-6">
            {user ? (
              <div className="flex flex-col items-center gap-4 text-center">
                <p className="text-sm text-muted-foreground">
                  Signed in as <span className="font-medium text-white">{user.email}</span>
                </p>
                <Button variant="outline" className="w-full border-white/20" onClick={() => void handleSignOut()}>
                  <LogOut />
                  Sign out
                </Button>
              </div>
            ) : (
              <>
                <div className="mb-5 grid grid-cols-2 gap-1 rounded-md border border-white/10 bg-background p-1">
                  {(["sign-in", "sign-up"] as const).map((tab) => (
                    <button
                      key={tab}
                      type="button"
                      onClick={() => {
                        setMode(tab)
                        setError(null)
                        setNotice(null)
                      }}
                      className={cn(
                        "rounded-md px-3 py-1.5 text-sm font-medium transition-colors",
                        mode === tab ? "bg-white text-neutral-900" : "text-white/70 hover:text-white",
                      )}
                    >
                      {tab === "sign-in" ? "Sign in" : "Sign up"}
                    </button>
                  ))}
                </div>

                {!isSupabaseConfigured ? (
                  <div className="rounded-md border border-white/10 bg-background p-4 text-sm leading-relaxed text-muted-foreground">
                    Authentication isn't configured on this deployment yet. Add{" "}
                    <code className="text-white/80">VITE_SUPABASE_URL</code> and{" "}
                    <code className="text-white/80">VITE_SUPABASE_ANON_KEY</code> to the{" "}
                    <code className="text-white/80">.env</code> in the repo root and redeploy to
                    enable sign in.
                  </div>
                ) : (
                  <form onSubmit={(event) => void handleSubmit(event)} className="flex flex-col gap-4">
                    <div className="space-y-1.5">
                      <Label htmlFor="auth-email" className="text-white/80">
                        Email
                      </Label>
                      <Input
                        id="auth-email"
                        type="email"
                        autoComplete="email"
                        required
                        value={email}
                        onChange={(event) => setEmail(event.target.value)}
                        placeholder="you@example.com"
                      />
                    </div>
                    <div className="space-y-1.5">
                      <Label htmlFor="auth-password" className="text-white/80">
                        Password
                      </Label>
                      <div className="relative">
                        <Input
                          id="auth-password"
                          type={showPassword ? "text" : "password"}
                          autoComplete={mode === "sign-in" ? "current-password" : "new-password"}
                          required
                          minLength={6}
                          value={password}
                          onChange={(event) => setPassword(event.target.value)}
                          placeholder="••••••••"
                          className="pr-10"
                        />
                        <button
                          type="button"
                          onClick={() => setShowPassword((visible) => !visible)}
                          aria-label={showPassword ? "Hide password" : "Show password"}
                          className="absolute inset-y-0 right-0 flex w-10 items-center justify-center text-white/60 transition-colors hover:text-white"
                        >
                          {showPassword ? <EyeOff className="size-4" /> : <Eye className="size-4" />}
                        </button>
                      </div>
                    </div>

                    {isTurnstileConfigured ? (
                      <TurnstileWidget
                        key={captchaKey}
                        onToken={(token) => setCaptchaToken(token)}
                        onExpire={() => setCaptchaToken(null)}
                        onError={() => setCaptchaToken(null)}
                      />
                    ) : null}

                    {error ? (
                      <p className="rounded-md border border-red-400/30 bg-red-400/10 px-3 py-2 text-sm text-red-200">
                        {error}
                      </p>
                    ) : null}
                    {notice ? (
                      <p className="rounded-md border border-white/10 bg-background px-3 py-2 text-sm text-muted-foreground">
                        {notice}
                      </p>
                    ) : null}

                    <Button type="submit" disabled={isBusy} className="w-full">
                      {isBusy ? <Loader2 className="animate-spin" /> : null}
                      {mode === "sign-in" ? "Sign in" : "Create account"}
                    </Button>

                    <p className="mt-2 text-center text-xs leading-relaxed text-muted-foreground">
                      By {mode === "sign-in" ? "signing in" : "creating an account"}, you agree to our{" "}
                      <a href="#/legal" className="text-white/80 underline transition-colors hover:text-white">
                        Terms of Service
                      </a>{" "}
                      and{" "}
                      <a href="#/legal" className="text-white/80 underline transition-colors hover:text-white">
                        Privacy Policy
                      </a>
                      .
                    </p>
                  </form>
                )}
              </>
            )}
          </div>
        </div>
      </main>
    </div>
  )
}
