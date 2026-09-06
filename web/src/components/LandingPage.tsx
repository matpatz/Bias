import { useEffect, useState } from "react"
import {
  ArrowRight,
  BookText,
  Check,
  Cpu,
  FileCode2,
  GitBranch,
  LayoutDashboard,
  LogOut,
  Menu,
  RefreshCw,
  ShieldCheck,
  SlidersHorizontal,
  Sparkles,
  Webhook,
  X,
  Zap,
} from "lucide-react"

import { Button } from "@/components/ui/button"
import { useAuth } from "@/lib/auth"
import { cn } from "@/lib/utils"

const docsHref = "#/dashboard/docs"

const NAV_LINKS = [
  { label: "Features", href: "#features" },
  { label: "Pricing", href: "#pricing" },
  { label: "Docs", href: docsHref },
  { label: "Dashboard", href: "#/dashboard/overview" },
]

type Feature = {
  icon: typeof Cpu
  title: string
  description: string
  badge?: string
}

const FEATURES: Feature[] = [
  {
    icon: Cpu,
    title: "Virtualization",
    description: "Compile your script into a custom virtual machine bundle, unique to every build.",
  },
  {
    icon: GitBranch,
    title: "Control flow flattening",
    description: "Flatten branches and loops into an opaque state machine that dissolves the structure of your code.",
  },
  {
    icon: Zap,
    title: "Built-in optimizations",
    description: "An IR toolchain folds constants and eliminates dead code before obfuscation even begins.",
  },
  {
    icon: ShieldCheck,
    title: "Environment checks",
    description: "Lock your script behind instrumentation aimed at debuggers and environment logging tools.",
    badge: "Paid",
  },
  {
    icon: Sparkles,
    title: "Minify & Prettify",
    description: "Fold constants and strip dead code with Bias's value-folding toolchain, for free.",
  },
  {
    icon: SlidersHorizontal,
    title: "Fully customizable",
    description: "Fine-tune nearly every stage of the pipeline with a large collection of macros.",
  },
  {
    icon: Webhook,
    title: "Web API",
    description: "A simple, elegant HTTP API for automated pipelines and integrations.",
  },
  {
    icon: RefreshCw,
    title: "Drop-in replacement",
    description: "Macro aliases let Bias stand in for other obfuscators with no changes to your scripts.",
  },
]

type Plan = {
  name: string
  price: number
  tagline: string
  features: string[]
  cta: string
  highlight?: boolean
}

const PLANS: Plan[] = [
  {
    name: "Free",
    price: 0,
    tagline: "Make an account and get started",
    features: ["15 obfuscations / month", "200,000 character limit", "Top-ups from $0.60"],
    cta: "Get started",
  },
  {
    name: "Basic",
    price: 7,
    tagline: "Perfect for hobbyists and small teams",
    features: ["Web API", "30 obfuscations / month", "5,000,000 character limit", "Top-ups from $0.30"],
    cta: "Get Basic",
    highlight: true,
  },
  {
    name: "Plus",
    price: 14,
    tagline: "For high usage users and large teams",
    features: ["Web API", "80 obfuscations / month", "10,000,000 character limit", "Top-ups from $0.15"],
    cta: "Get Plus",
  },
]

function Brand({ onClick }: { onClick?: () => void }) {
  return (
    <a href="#/" onClick={onClick} className="flex items-center gap-2 text-white" aria-label="Bias home">
      <span className="flex size-7 items-center justify-center rounded-md bg-white text-neutral-900">
        <FileCode2 className="size-4" />
      </span>
      <span className="text-lg font-semibold tracking-tight">Bias</span>
    </a>
  )
}

function NavLinks({ onNavigate }: { onNavigate?: () => void }) {
  return (
    <>
      {NAV_LINKS.map((link) => (
        <a
          key={link.label}
          href={link.href}
          onClick={onNavigate}
          className={cn(
            "text-sm font-semibold text-white/80 transition-colors hover:text-white",
            link.label === "Dashboard" && "flex items-center gap-1.5",
          )}
        >
          {link.label === "Dashboard" ? (
            <>
              <LayoutDashboard className="size-4" />
              {link.label}
            </>
          ) : (
            link.label
          )}
        </a>
      ))}
    </>
  )
}

export default function LandingPage() {
  const [scrolled, setScrolled] = useState(false)
  const [menuOpen, setMenuOpen] = useState(false)
  const { user, signOut } = useAuth()
  const getStartedHref = user ? "#/dashboard/studio" : "#/auth"

  useEffect(() => {
    const onScroll = () => setScrolled(window.scrollY > 8)
    onScroll()
    window.addEventListener("scroll", onScroll, { passive: true })
    return () => window.removeEventListener("scroll", onScroll)
  }, [])

  return (
    <div className="landing min-h-screen bg-background text-foreground">
      <header
        className={cn(
          "fixed inset-x-0 top-0 z-50 transition-colors",
          scrolled ? "border-b border-white/10 bg-background/80 backdrop-blur-md" : "border-b border-transparent",
        )}
      >
        <div className="mx-auto flex h-16 w-full max-w-6xl items-center justify-between px-6">
          <Brand
            onClick={() => {
              setMenuOpen(false)
              window.scrollTo({ top: 0, behavior: "smooth" })
            }}
          />

          <nav className="hidden items-center gap-8 md:flex">
            <NavLinks />
            {user ? (
              <Button
                variant="ghost"
                size="sm"
                className="h-8 rounded-md px-3 text-white/80 hover:bg-white/10 hover:text-white"
                onClick={() => void signOut()}
              >
                <LogOut />
                Sign out
              </Button>
            ) : null}
            <Button asChild size="sm" className="h-8 rounded-md px-4">
              <a href={getStartedHref}>Get started</a>
            </Button>
          </nav>

          <button
            type="button"
            onClick={() => setMenuOpen((open) => !open)}
            className="flex size-9 items-center justify-center rounded-md text-white/80 transition-colors hover:text-white md:hidden"
            aria-label={menuOpen ? "Close menu" : "Open menu"}
          >
            {menuOpen ? <X className="size-5" /> : <Menu className="size-5" />}
          </button>
        </div>

        {menuOpen ? (
          <nav className="flex flex-col gap-4 border-t border-white/10 bg-background px-6 py-4 md:hidden">
            <NavLinks
              onNavigate={() => {
                setMenuOpen(false)
              }}
            />
            {user ? (
              <Button
                variant="ghost"
                size="sm"
                className="text-white/80 hover:bg-white/10 hover:text-white"
                onClick={() => void signOut()}
              >
                <LogOut />
                Sign out
              </Button>
            ) : null}
            <Button asChild size="sm">
              <a href={getStartedHref}>Get started</a>
            </Button>
          </nav>
        ) : null}
      </header>

      <main>
        <section className="landing-hero-bg relative flex min-h-[85vh] items-center justify-center overflow-hidden px-6 pt-16">
          <div className="mx-auto max-w-3xl py-24 text-center">
            <span className="mb-6 inline-flex items-center gap-2 rounded-full border border-white/10 bg-white/5 px-3 py-1 text-xs font-medium text-white/70">
              <Zap className="size-3.5 text-white/60" />
              Next-generation Luau obfuscation
            </span>
            <h1 className="bg-gradient-to-br from-white via-[oklch(0.967_0.001_286.375)] to-[oklch(0.705_0.015_286.067)] bg-clip-text text-5xl font-semibold leading-[1.05] tracking-tight text-transparent sm:text-6xl">
              Next-generation
              <br />
              Luau obfuscation
            </h1>
            <p className="mx-auto mt-6 max-w-[576px] text-lg text-muted-foreground">
              Bias is a powerful, robust obfuscator for Luau. Lightweight and affordable, without compromise.
            </p>
            <div className="mt-8 flex items-center justify-center gap-3">
              <Button asChild size="lg" className="h-10 rounded-md px-6 text-sm">
                <a href={getStartedHref}>
                  Get started
                  <ArrowRight />
                </a>
              </Button>
              <Button asChild size="lg" variant="outline" className="h-10 rounded-md border-white/20 px-6 text-sm">
                <a href="#features">Explore features</a>
              </Button>
            </div>
          </div>
        </section>

        <section id="features" className="scroll-mt-20 px-6 py-24">
          <div className="mx-auto max-w-6xl">
            <div className="mb-12 max-w-2xl">
              <h2 className="text-4xl font-semibold tracking-tight text-white">Protection without compromise</h2>
              <p className="mt-4 text-lg text-muted-foreground">
                We offer a truly robust suite of features to bring you best-of-class protections while enabling you to
                fine-tune them to better fit your script.
              </p>
              <Button asChild variant="ghost" className="mt-6 px-0 text-white hover:bg-transparent hover:text-white/80">
                <a href={getStartedHref}>
                  Get started
                  <ArrowRight />
                </a>
              </Button>
            </div>

            <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
              {FEATURES.map((feature) => (
                <div
                  key={feature.title}
                  className="rounded-xl border border-white/10 bg-card p-5 transition-colors hover:border-white/20"
                >
                  <div className="flex items-center justify-between">
                    <feature.icon className="size-5 text-white/80" />
                    {feature.badge ? (
                      <span className="rounded-full border border-white/15 px-2 py-0.5 text-[10px] font-medium uppercase tracking-wide text-white/60">
                        {feature.badge}
                      </span>
                    ) : null}
                  </div>
                  <h3 className="mt-4 text-sm font-semibold text-white">{feature.title}</h3>
                  <p className="mt-1.5 text-sm leading-relaxed text-muted-foreground">{feature.description}</p>
                </div>
              ))}
            </div>
          </div>
        </section>

        <section id="pricing" className="scroll-mt-20 px-6 py-24">
          <div className="mx-auto max-w-6xl">
            <div className="mb-12 text-center">
              <h2 className="text-4xl font-semibold tracking-tight text-white">Simple, honest pricing</h2>
              <p className="mx-auto mt-4 max-w-[576px] text-lg text-muted-foreground">
                Start free. Upgrade when you need more.
              </p>
            </div>

            <div className="grid gap-4 md:grid-cols-3">
              {PLANS.map((plan) => (
                <div
                  key={plan.name}
                  className={cn(
                    "flex flex-col rounded-xl border bg-card p-6",
                    plan.highlight ? "border-white/25 ring-1 ring-white/10" : "border-white/10",
                  )}
                >
                  <div className="flex items-baseline gap-1">
                    <span className="text-4xl font-semibold text-white">${plan.price}</span>
                    {plan.price > 0 ? <span className="text-sm text-muted-foreground">/ month</span> : null}
                  </div>
                  <h3 className="mt-2 text-lg font-semibold text-white">{plan.name}</h3>
                  <p className="mt-1 text-sm text-muted-foreground">{plan.tagline}</p>

                  <ul className="mt-6 flex flex-col gap-2.5 text-sm text-white/80">
                    {plan.features.map((feature) => (
                      <li key={feature} className="flex items-start gap-2.5">
                        <Check className="mt-0.5 size-4 shrink-0 text-white/60" />
                        {feature}
                      </li>
                    ))}
                  </ul>

                  <Button
                    asChild
                    variant={plan.highlight ? "default" : "outline"}
                    className={cn("mt-8 w-full", !plan.highlight && "border-white/20")}
                  >
                    <a href={getStartedHref}>{plan.cta}</a>
                  </Button>
                </div>
              ))}
            </div>
          </div>
        </section>
      </main>

      <footer className="border-t border-white/10 px-6 py-12">
        <div className="mx-auto flex max-w-6xl flex-col justify-between gap-8 md:flex-row md:items-start">
          <div className="max-w-xs">
            <Brand />
            <p className="mt-3 text-sm text-muted-foreground">
              A powerful, robust obfuscator for Luau. Lightweight and affordable, without compromise.
            </p>
          </div>

          <div className="flex gap-12">
            <div>
              <h4 className="text-sm font-semibold text-white">Product</h4>
              <ul className="mt-3 flex flex-col gap-2 text-sm text-muted-foreground">
                <li>
                  <a href="#/" className="transition-colors hover:text-white">
                    Bias
                  </a>
                </li>
                <li>
                  <a href="#features" className="transition-colors hover:text-white">
                    Features
                  </a>
                </li>
                <li>
                  <a href="#pricing" className="transition-colors hover:text-white">
                    Pricing
                  </a>
                </li>
                <li>
                  <a href={docsHref} className="inline-flex items-center gap-1.5 transition-colors hover:text-white">
                    <BookText className="size-3.5" />
                    Docs
                  </a>
                </li>
                <li>
                  <a href="#/dashboard/overview" className="transition-colors hover:text-white">
                    Dashboard
                  </a>
                </li>
              </ul>
            </div>

            <div>
              <h4 className="text-sm font-semibold text-white">Legal</h4>
              <ul className="mt-3 flex flex-col gap-2 text-sm text-muted-foreground">
                <li>
                  <a href="#/dashboard/docs?tab=legal" className="transition-colors hover:text-white">
                    Terms of Service
                  </a>
                </li>
                <li>
                  <a href="#/dashboard/docs?tab=legal" className="transition-colors hover:text-white">
                    Privacy Policy
                  </a>
                </li>
                <li>
                  <a href="#/dashboard/docs?tab=legal" className="transition-colors hover:text-white">
                    Acceptable Use
                  </a>
                </li>
              </ul>
            </div>
          </div>
        </div>
        <div className="mx-auto mt-10 max-w-6xl border-t border-white/10 pt-6 text-sm text-muted-foreground">
          © 2026 Bias. All rights reserved.
        </div>
      </footer>
    </div>
  )
}
