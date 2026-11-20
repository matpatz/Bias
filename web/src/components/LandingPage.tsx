import { useEffect, useState } from "react"
import {
  ArrowRight,
  BookText,
  Check,
  ChevronDown,
  Cpu,
  GitBranch,
  HelpCircle,
  LayoutDashboard,
  Lock,
  LogOut,
  Menu,
  RefreshCw,
  ShieldCheck,
  SlidersHorizontal,
  Terminal,
  Webhook,
  X,
  Zap,
} from "lucide-react"

import { BrandMark } from "@/components/BrandMark"
import { Button } from "@/components/ui/button"
import PrivacySettingsLink from "@/components/PrivacySettingsLink"
import { useAuth } from "@/lib/auth"
import { cn } from "@/lib/utils"

const docsHref = "#/docs"

const NAV_LINKS = [
  { label: "Features", href: "#features" },
  { label: "Pricing", href: "#pricing" },
  { label: "FAQ", href: "#faq" },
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
    title: "VM Bytecode Virtualization",
    description: "Compiles your Luau script into a proprietary instruction set executed by a unique virtual machine generated per build.",
  },
  {
    icon: GitBranch,
    title: "Control Flow Flattening",
    description: "Dissolves branches, loops, and function bodies into an opaque state machine that destroys the logical structure of your code.",
  },
  {
    icon: Lock,
    title: "String & Constant Encryption",
    description: "Encrypts all string literals and constants at rest. Values are decrypted only in memory during execution.",
  },
  {
    icon: ShieldCheck,
    title: "Anti-Tamper & Environment Checks",
    description: "Hardened runtime checks detect debuggers, hook injectors, and environment inspection common in Roblox executor tools.",
    badge: "Paid",
  },
  {
    icon: Zap,
    title: "Built-in IR Optimizations",
    description: "An AST-level optimization toolchain folds constants and eliminates dead code before obfuscation begins.",
  },
  {
    icon: SlidersHorizontal,
    title: "Dual VM Modes & Macros",
    description: "Choose between Bastion (maximum security) and Fox (performance-first) VM engines with deep macro configuration.",
  },
  {
    icon: Webhook,
    title: "Web API for CI/CD",
    description: "A simple, powerful HTTP API to automate Luau script obfuscation directly in your game deployment pipeline.",
  },
  {
    icon: RefreshCw,
    title: "Drop-in Macro Aliases",
    description: "Macro aliases let Bias act as a drop-in replacement for Luraph and Ironbrew with zero changes to your scripts.",
  },
]

type FaqItem = {
  question: string
  answer: string
}

const FAQS: FaqItem[] = [
  {
    question: "What is Bias?",
    answer:
      "Bias is a next-generation Luau obfuscator built specifically for the Roblox platform. It protects your Roblox Studio game scripts and executor scripts by compiling source code into a uniquely-generated virtual machine with control-flow flattening, string encryption, and anti-tamper instrumentation.",
  },
  {
    question: "How do I obfuscate a Roblox script?",
    answer:
      "Create a free account at usebias.win, paste your Luau script into the online Studio editor, choose your desired protection settings (such as Bastion or Fox VM modes), and click Obfuscate. The protected output is fully self-contained and drops directly back into Roblox Studio.",
  },
  {
    question: "Does Bias work with both Roblox Studio and executor scripts?",
    answer:
      "Yes. Bias generates 100% valid, standalone Luau that runs anywhere standard Luau is supported — including Roblox Studio ServerScripts, LocalScripts, ModuleScripts, and modern Roblox executor environments.",
  },
  {
    question: "How does Luau VM bytecode virtualization work?",
    answer:
      "Instead of superficial identifier renaming, Bias compiles your Luau AST into a custom bytecode representation and generates a unique, one-off virtual machine to interpret it. The original code structure and logic are never present in the output, neutralizing static decompilers and pattern scanners.",
  },
  {
    question: "How is Bias different from Luraph or Ironbrew?",
    answer:
      "Bias generates a unique VM per build with grouped dispatch buckets, prototype-specific opcode keys, and variable-width field decoding. It also features dual VM modes (Bastion for maximum hardening, Fox for high performance), drop-in macro compatibility, and a dedicated Web API for CI/CD automation.",
  },
  {
    question: "Is Bias free to use?",
    answer:
      "Yes. Bias includes a generous free tier with 31 obfuscations per month and a 400,000-character script limit with no credit card required. Paid plans start at $7/month for higher limits and automated Web API access.",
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
    features: ["31 obfuscations / month", "400,000 character limit", "Top-ups from $0.80"],
    cta: "Get started",
  },
  {
    name: "Basic",
    price: 7,
    tagline: "Perfect for hobbyists and small teams",
    features: ["Web API", "62 obfuscations / month", "10,000,000 character limit", "Top-ups from $0.30"],
    cta: "Get Basic",
    highlight: true,
  },
  {
    name: "Plus",
    price: 14,
    tagline: "For high usage users and large teams",
    features: ["Web API", "80 obfuscations / month", "25,000,000 character limit", "Top-ups from $0.15"],
    cta: "Get Plus",
  },
]

function Brand({ onClick }: { onClick?: () => void }) {
  return (
    <a href="#/" onClick={onClick} className="flex items-center gap-2 text-white" aria-label="Bias home">
      <BrandMark />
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
              Luau Obfuscator for Roblox
            </span>
            <h1 className="bg-gradient-to-br from-white via-[oklch(0.967_0.001_286.375)] to-[oklch(0.705_0.015_286.067)] bg-clip-text text-5xl font-semibold leading-[1.05] tracking-tight text-transparent sm:text-6xl">
              The most powerful
              <br />
              Luau obfuscator
            </h1>
            <p className="mx-auto mt-6 max-w-[620px] text-lg text-muted-foreground">
              Protect Roblox Studio scripts and executor scripts with AST-level VM bytecode virtualization, control-flow flattening, and string encryption. Built natively in Luau.
            </p>
            <div className="mt-8 flex items-center justify-center gap-3">
              <Button asChild size="lg" className="h-10 rounded-md px-6 text-sm">
                <a href={getStartedHref}>
                  Get started free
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
                fine-tune them to better fit your Roblox scripts.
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

        <section className="border-t border-white/10 px-6 py-20">
          <div className="mx-auto max-w-6xl">
            <div className="grid gap-8 lg:grid-cols-2 lg:items-center">
              <div>
                <span className="mb-3 inline-flex items-center gap-1.5 rounded-full border border-white/10 bg-white/5 px-3 py-1 text-xs font-medium text-white/70">
                  <Terminal className="size-3.5 text-white/60" />
                  Roblox Ecosystem
                </span>
                <h2 className="text-3xl font-semibold tracking-tight text-white sm:text-4xl">
                  Built for Roblox Studio & Executor Scripts
                </h2>
                <p className="mt-4 text-base leading-relaxed text-muted-foreground">
                  Bias compiles source code into self-contained Luau runtimes that execute natively in any standard Luau environment. Whether you are publishing commercial game systems in Roblox Studio or distributing protected client-side scripts, Bias guarantees seamless compatibility.
                </p>
                <div className="mt-6 grid grid-cols-1 gap-4 sm:grid-cols-2">
                  <div className="rounded-lg border border-white/10 bg-card p-4">
                    <h3 className="text-sm font-semibold text-white">Roblox Studio Ready</h3>
                    <p className="mt-1 text-xs leading-relaxed text-muted-foreground">
                      Full support for ServerScripts, LocalScripts, and ModuleScripts. Directly droppable back into your project.
                    </p>
                  </div>
                  <div className="rounded-lg border border-white/10 bg-card p-4">
                    <h3 className="text-sm font-semibold text-white">Executor Compatible</h3>
                    <p className="mt-1 text-xs leading-relaxed text-muted-foreground">
                      Reliably runs in modern Luau executor environments with anti-tamper safeguards against hook injectors.
                    </p>
                  </div>
                </div>
              </div>
              <div className="rounded-xl border border-white/10 bg-card/60 p-6 backdrop-blur">
                <div className="flex items-center justify-between border-b border-white/10 pb-3">
                  <div className="flex items-center gap-2 text-xs font-mono text-muted-foreground">
                    <span className="size-2.5 rounded-full bg-emerald-500/80" />
                    Obfuscated Output Architecture
                  </div>
                  <span className="text-xs text-muted-foreground">Luau VM Runtime</span>
                </div>
                <div className="mt-4 space-y-2 text-xs font-mono text-white/80">
                  <p className="text-muted-foreground">-- 1. AST-level constant folding & dead-code pruning</p>
                  <p className="text-muted-foreground">-- 2. Control-flow flattening with state-machine dispatch</p>
                  <p className="text-muted-foreground">-- 3. VM bytecode virtualization with unique build VM</p>
                  <div className="mt-3 rounded bg-black/40 p-3 text-emerald-400">
                    <code>((function(...)local _VM=&#123;...&#125; return _VM.Run(...)end)(...))</code>
                  </div>
                </div>
              </div>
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

        <section id="faq" className="scroll-mt-20 border-t border-white/10 px-6 py-24">
          <div className="mx-auto max-w-4xl">
            <div className="mb-12 text-center">
              <span className="mb-3 inline-flex items-center gap-1.5 rounded-full border border-white/10 bg-white/5 px-3 py-1 text-xs font-medium text-white/70">
                <HelpCircle className="size-3.5 text-white/60" />
                Frequently Asked Questions
              </span>
              <h2 className="text-4xl font-semibold tracking-tight text-white">
                Frequently asked questions about Luau obfuscation
              </h2>
              <p className="mx-auto mt-4 max-w-xl text-lg text-muted-foreground">
                Everything you need to know about protecting your Roblox scripts, VM bytecode virtualization, and pricing.
              </p>
            </div>

            <div className="flex flex-col gap-3">
              {FAQS.map((faq, index) => (
                <details
                  key={faq.question}
                  className="group rounded-xl border border-white/10 bg-card transition-colors hover:border-white/20 open:border-white/25"
                  {...(index === 0 ? { open: true } : {})}
                >
                  <summary className="flex cursor-pointer list-none items-center justify-between gap-4 p-5 text-base font-semibold text-white transition-colors [&::-webkit-details-marker]:hidden">
                    <span>{faq.question}</span>
                    <ChevronDown className="size-5 shrink-0 text-white/60 transition-transform duration-200 group-open:rotate-180 group-open:text-white" />
                  </summary>
                  <div className="border-t border-white/5 px-5 pb-5 pt-3 text-sm leading-relaxed text-muted-foreground">
                    <p>{faq.answer}</p>
                  </div>
                </details>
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
              A powerful Luau obfuscator for Roblox. Protect Studio game scripts and executor scripts with AST-level VM bytecode virtualization.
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
                  <a href="#faq" className="transition-colors hover:text-white">
                    FAQ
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
                  <a href="#/legal" className="transition-colors hover:text-white">
                    Terms of Service
                  </a>
                </li>
                <li>
                  <a href="#/legal" className="transition-colors hover:text-white">
                    Privacy Policy
                  </a>
                </li>
                <li>
                  <a href="#/legal" className="transition-colors hover:text-white">
                    Acceptable Use
                  </a>
                </li>
                <li>
                  <PrivacySettingsLink />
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
