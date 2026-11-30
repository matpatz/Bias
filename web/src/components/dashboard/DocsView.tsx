import { useEffect, useState } from "react"
import { BookOpen, ShieldCheck, TerminalSquare } from "lucide-react"

import { DEFAULT_VM_MODE, VM_MODES } from "@/lib/biasConfig"
import { cn } from "@/lib/utils"

type DocTab = "macros" | "api" | "legal"

type MacroCategory = { label: string; items: string[] }

const MACRO_CATEGORIES: MacroCategory[] = [
  {
    label: "Callable",
    items: ["ENCSTR", "ENC_STR", "ENCNUM", "COMPRESS", "CRASH", "INDEX_TO_NUM", "GET_RNG_SEED", "GET_RNG"],
  },
  {
    label: "Value",
    items: ["OBFUSCATED", "LINE"],
  },
  {
    label: "Function",
    items: ["OMIT", "OMIT_FUNCTION", "OMIT_CFF", "OMIT_VM", "NO_VIRTUALIZE", "OMIT_CONSTANTS", "NO_UPVALUES"],
  },
  {
    label: "Reserved",
    items: ["CFF", "VM", "JIT", "JIT_MAX", "INLINE", "ENCFUNC", "ENC_FUNC"],
  },
]

const MACRO_DESCRIPTIONS: Record<string, string> = {
  OBFUSCATED: "Value macro — `if OBFUSCATED then` is replaced with `true`, so the dead branch is eliminated.",
  LINE: "`LINE()` — replaced with the source line number the macro appears on.",
  ENCSTR: "`ENCSTR(\"...\")` — encrypts a string literal (Base85 + XOR, decoded at runtime).",
  ENC_STR: "Alias of `ENCSTR` — identical behavior.",
  ENCNUM: "`ENCNUM(123)` — encrypts a number literal into a bitwise expression.",
  COMPRESS: "`COMPRESS(\"...\")` — currently identical to `ENCSTR` (string encoded and decoded at runtime).",
  CRASH: "As an expression (`CRASH`) becomes `error(\"CRASH\")`; as a standalone statement (`CRASH()` on its own line) becomes an infinite loop.",
  INDEX_TO_NUM: "`INDEX_TO_NUM({...})` — converts string keys of a table literal to deterministic numeric hash keys.",
  GET_RNG_SEED: "`GET_RNG_SEED()` — replaced with `math.random(0, 2147483647)`.",
  GET_RNG: "Alias of `GET_RNG_SEED()`.",
  OMIT: "`OMIT(function() ... end)` — skips control-flow flattening and scrambling for that function.",
  OMIT_FUNCTION: "Alias of `OMIT`.",
  OMIT_CFF: "`OMIT_CFF(function() ... end)` — skips only control-flow flattening/scrambling.",
  OMIT_VM: "`OMIT_VM(function() ... end)` — keeps it out of the VM (emitted as native Lua).",
  NO_VIRTUALIZE: "Same as `OMIT_VM` — keeps the function native, not virtualized.",
  OMIT_CONSTANTS: "`OMIT_CONSTANTS(function() ... end)` — skips constant obfuscation (numbers, strings, booleans, arrays).",
  NO_UPVALUES: "Call form `NO_UPVALUES(fn)` — wraps `fn` in a zero-upvalue proxy (for callback compatibility).",
  CFF: "Accepted for compatibility, currently no effect (CFF is applied to eligible functions regardless).",
  VM: "Accepted for compatibility, currently no effect (functions are virtualized by default).",
  JIT: "Accepted for compatibility, currently no effect.",
  JIT_MAX: "Accepted for compatibility, currently no effect.",
  INLINE: "Accepted for compatibility, currently no effect (inlining is automatic).",
  ENCFUNC: "Accepted for compatibility, currently no effect.",
  ENC_FUNC: "Alias of `ENCFUNC` — no current effect.",
}

const TABS: { id: DocTab; label: string; icon: typeof BookOpen }[] = [
  { id: "macros", label: "Macros", icon: TerminalSquare },
  { id: "api", label: "API Reference", icon: BookOpen },
  { id: "legal", label: "Legal & Privacy", icon: ShieldCheck },
]

function CodeBlock({ children }: { children: string }) {
  return (
    <pre className="overflow-x-auto rounded-md border border-white/10 bg-background p-3 text-xs leading-relaxed text-white/80">
      <code>{children}</code>
    </pre>
  )
}

function Prose({ children }: { children: React.ReactNode }) {
  return <div className="space-y-3 text-sm leading-relaxed text-muted-foreground">{children}</div>
}

function ApiRow({ k, v }: { k: React.ReactNode; v: React.ReactNode }) {
  return (
    <tr className="border-b border-white/5">
      <td className="py-1.5 pr-4 align-top font-mono text-xs text-white/80">{k}</td>
      <td className="py-1.5 text-sm text-muted-foreground">{v}</td>
    </tr>
  )
}

function scrollToId(id: string) {
  document.getElementById(id)?.scrollIntoView({ behavior: "smooth", block: "start" })
}

function MacrosTab() {
  return (
    <div className="flex min-h-0 flex-1">
      <aside className="w-52 shrink-0 overflow-y-auto border-r border-white/10 p-3">
        <nav className="flex flex-col gap-4">
          <div className="flex flex-col gap-1">
            <button
              type="button"
              onClick={() => scrollToId("docs-macros-overview")}
              className="rounded-md px-2 py-1 text-left text-sm font-medium text-white hover:bg-white/5"
            >
              Overview
            </button>
            <button
              type="button"
              onClick={() => scrollToId("docs-macros-performance")}
              className="rounded-md px-2 py-1 text-left text-sm font-medium text-white hover:bg-white/5"
            >
              Performance
            </button>
            <button
              type="button"
              onClick={() => scrollToId("docs-macros-security")}
              className="rounded-md px-2 py-1 text-left text-sm font-medium text-white hover:bg-white/5"
            >
              Security
            </button>
          </div>
          {MACRO_CATEGORIES.map((category) => (
            <div key={category.label}>
              <p className="px-2 pb-1 text-[10px] font-semibold uppercase tracking-widest text-white/40">{category.label}</p>
              <div className="flex flex-col gap-0.5">
                {category.items.map((name) => (
                  <button
                    key={name}
                    type="button"
                    onClick={() => scrollToId(`docs-macro-${name}`)}
                    className="rounded-md px-2 py-1 text-left font-mono text-xs text-white/60 transition-colors hover:bg-white/5 hover:text-white"
                  >
                    {name}
                  </button>
                ))}
              </div>
            </div>
          ))}
        </nav>
      </aside>

      <div className="min-w-0 flex-1 overflow-y-auto px-6 py-8">
        <div className="mx-auto max-w-3xl space-y-10">
          <section id="docs-macros-overview" className="scroll-mt-20">
            <h2 className="text-lg font-semibold text-white">Overview</h2>
            <div className="mt-2">
              <Prose>
                <p>
                  Macros are purely function-based — call them like normal functions (or reference them as values) in
                  your Lua, and they're replaced at compile time. <strong>Callable macros</strong> (e.g.{" "}
                  <code className="text-white/80">ENCSTR("secret")</code>, <code className="text-white/80">ENCNUM(123)</code>) and{" "}
                  <strong>value macros</strong> (e.g. <code className="text-white/80">OBFUSCATED</code>,{" "}
                  <code className="text-white/80">LINE()</code>) are used inline. <strong>Function macros</strong> wrap a
                  function to apply per-function obfuscation options:
                </p>
              </Prose>
              <CodeBlock>{`local verify = OMIT(function()
    return true
end)`}</CodeBlock>
              <Prose>
                <p>
                  Because they're just function calls, macros work with language servers and don't disturb your source
                  structure — you can debug the exact script you obfuscate.
                </p>
              </Prose>
            </div>
          </section>

          <section id="docs-macros-performance" className="scroll-mt-20">
            <h2 className="text-lg font-semibold text-white">Performance</h2>
            <div className="mt-2">
              <Prose>
                <p>
                  Hot functions that run often (e.g. per game tick or render frame) can stutter under heavy obfuscation.
                  Keep them out of the VM with <code className="text-white/80">NO_VIRTUALIZE</code> /{" "}
                  <code className="text-white/80">OMIT_VM</code>, or skip control-flow flattening with{" "}
                  <code className="text-white/80">OMIT</code>:
                </p>
              </Prose>
              <CodeBlock>{`local handleRenderer = NO_VIRTUALIZE(function(deltaTime)
    local fps = math.round(1 / deltaTime)
    label.Text = "FPS: " .. fps
end)`}</CodeBlock>
              <Prose>
                <p>
                  Most of the time heavy obfuscation isn't necessary on these functions — keep them native with{" "}
                  <code className="text-white/80">NO_VIRTUALIZE</code> or <code className="text-white/80">OMIT</code>.
                </p>
              </Prose>
            </div>
          </section>

          <section id="docs-macros-security" className="scroll-mt-20">
            <h2 className="text-lg font-semibold text-white">Security</h2>
            <div className="mt-2">
              <Prose>
                <p>
                  For sensitive literals, encrypt them inline with <code className="text-white/80">ENCSTR</code> or{" "}
                  <code className="text-white/80">ENCNUM</code>:
                </p>
              </Prose>
              <CodeBlock>{`local token = ENCSTR("secret-token")
local cooldown = ENCNUM(3000)`}</CodeBlock>
              <Prose>
                <p>
                  The <code className="text-white/80">CRASH</code> macro can be used as a tripwire inside checks that
                  should never execute in a normal environment.
                </p>
              </Prose>
            </div>
          </section>

          <section id="docs-macros-reference" className="scroll-mt-20">
            <h2 className="text-lg font-semibold text-white">Reference</h2>
            <div className="mt-2 space-y-6">
              {MACRO_CATEGORIES.map((category) => (
                <div key={category.label}>
                  <h3 className="text-sm font-semibold uppercase tracking-wide text-white/70">{category.label}</h3>
                  <div className="mt-2 divide-y divide-white/5 overflow-hidden rounded-lg border border-white/10 bg-card">
                    {category.items.map((name) => (
                      <div key={name} id={`docs-macro-${name}`} className="flex items-start gap-4 px-4 py-2.5">
                        <code className="w-40 shrink-0 font-mono text-xs text-white/90">{name}</code>
                        <p className="text-sm text-muted-foreground">{MACRO_DESCRIPTIONS[name]}</p>
                      </div>
                    ))}
                  </div>
                </div>
              ))}
            </div>
          </section>
        </div>
      </div>
    </div>
  )
}

function ApiTab() {
  return (
    <div className="min-w-0 flex-1 overflow-y-auto px-6 py-8">
      <div className="mx-auto max-w-3xl space-y-8">
        {/* Overview */}
        <section id="docs-api-overview" className="scroll-mt-20">
          <h2 className="text-lg font-semibold text-white">Overview</h2>
          <Prose>
            <p>
              The Bias API obfuscates and minifies Luau over HTTP. The base URL is{" "}
              <code className="rounded bg-white/5 px-1.5 py-0.5 text-xs text-white/80">https://usebias.win/api</code>
              , and every endpoint is versioned under <code className="rounded bg-white/5 px-1.5 py-0.5 text-xs text-white/80">/v2</code>.
            </p>
            <p>
              A successful response returns the transformed script as <code className="text-white/80">text/plain</code>.
              Errors return JSON shaped like <code className="text-white/80">{"{ \"error\": \"...\" }"}</code>.
            </p>
          </Prose>
        </section>

        {/* Authentication */}
        <section id="docs-api-auth" className="scroll-mt-20">
          <h2 className="text-lg font-semibold text-white">Authentication</h2>
          <Prose>
            <p>
              Send your API key as a bearer token on every request. The endpoint examples below reuse this client:
            </p>
          </Prose>
          <div className="mt-2">
            <CodeBlock>{`const KEY = process.env.BIAS_KEY!;

async function bias(op: string, body: object) {
  const res = await fetch(\`https://usebias.win/api/v2/\${op}\`, {
    method: "POST",
    headers: {
      Authorization: \`Bearer \${KEY}\`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify(body),
  });
  if (!res.ok) throw new Error((await res.json()).error);
  return res.text();
}`}</CodeBlock>
          </div>
          <Prose>
            <p className="mt-3">
              Browser sessions authenticate with the <code className="text-white/80">token</code> cookie instead, which
              the dashboard handles automatically. API keys can be generated in the Dashboard in the{" "}
              <span className="text-white/80">API Keys</span> section. Keys inherit the limits of your plan, and each
              key tracks its own request count — the dashboard shows it next to the key's last-used time.
            </p>
          </Prose>
        </section>

        {/* Account */}
        <section id="docs-api-account" className="scroll-mt-20">
          <h2 className="text-lg font-semibold text-white">Account</h2>
          <div className="mt-1 flex items-center gap-2 font-mono text-xs text-white/70">
            <span className="rounded bg-white/5 px-1.5 py-0.5">GET</span>
            <span>/api/account</span>
          </div>
          <Prose>
            <p className="mt-2">
              Returns the authenticated account, its plan and limits, and today's usage.
            </p>
          </Prose>
          <div className="mt-2 overflow-hidden rounded-lg border border-white/10 bg-card">
            <table className="w-full text-left">
              <tbody>
                <ApiRow k="id" v="Unique account id." />
                <ApiRow k="email" v="Account email." />
                <ApiRow k="plan" v={<>Active plan: name, maxScriptChars, monthlyQuota, allowedOptions.</>} />
                {/* Purchasing is disabled while Bias is free.
                <ApiRow k="tokens" v="Top-up tokens credited to this month's quota." />
                */}
                <ApiRow k="usage" v={<>This month's usage: used, quota, obfuscationCount, resetsAt.</>} />
              </tbody>
            </table>
          </div>
          <div className="mt-2">
            <CodeBlock>{`const res = await fetch("https://usebias.win/api/account", {
  headers: { Authorization: \`Bearer \${KEY}\` },
});

const account = await res.json();`}</CodeBlock>
          </div>
        </section>

        {/* Obfuscate */}
        <section id="docs-api-obfuscate" className="scroll-mt-20">
          <h2 className="text-lg font-semibold text-white">Obfuscate</h2>
          <div className="mt-1 flex items-center gap-2 font-mono text-xs text-white/70">
            <span className="rounded bg-white/5 px-1.5 py-0.5">POST</span>
            <span>/api/v2/obf</span>
          </div>
          <Prose>
            <p className="mt-2">
              Runs the full obfuscation pipeline over a script. The body takes the script and an optional{" "}
              <code className="text-white/80">options</code> object; any step you omit falls back to its default. The{" "}
              <code className="text-white/80">options</code> object mirrors the configurable steps from the Studio.
            </p>
          </Prose>
          <div className="mt-2 overflow-hidden rounded-lg border border-white/10 bg-card">
            <table className="w-full text-left">
              <tbody>
                <ApiRow
                  k="script"
                  v={
                    <>
                      <span className="text-white/80">string</span> — the Luau source to obfuscate.
                    </>
                  }
                />
                <ApiRow
                  k="options"
                  v={<>object — per-step overrides; any step you omit uses its default. See the table below.</>}
                />
              </tbody>
            </table>
          </div>
          <div className="mt-2 overflow-hidden rounded-lg border border-white/10 bg-card">
            <table className="w-full text-left">
              <thead>
                <tr className="border-b border-white/10 text-xs text-white/70">
                  <th className="py-2 pr-4 text-left font-medium">Step</th>
                  <th className="py-2 pr-4 text-left font-medium">Options</th>
                  <th className="py-2 text-left font-medium">Description</th>
                </tr>
              </thead>
              <tbody>
                <tr className="border-b border-white/5">
                  <td className="py-1.5 pr-4 align-top font-mono text-xs text-white/80">Vmify</td>
                  <td className="py-1.5 pr-4 align-top font-mono text-xs text-white/60">enabled, Mode</td>
                  <td className="py-1.5 text-sm text-muted-foreground">Compiles the script into a custom virtual machine.</td>
                </tr>
                <tr className="border-b border-white/5">
                  <td className="py-1.5 pr-4 align-top font-mono text-xs text-white/80">ControlFlowFlattening</td>
                  <td className="py-1.5 pr-4 align-top font-mono text-xs text-white/60">enabled, Strength, DeadCode, Encrypt_jumps</td>
                  <td className="py-1.5 text-sm text-muted-foreground">Flattens branches and loops into an opaque state machine.</td>
                </tr>
                <tr className="border-b border-white/5">
                  <td className="py-1.5 pr-4 align-top font-mono text-xs text-white/80">ControlFlowScrambling</td>
                  <td className="py-1.5 pr-4 align-top font-mono text-xs text-white/60">enabled, Strength</td>
                  <td className="py-1.5 text-sm text-muted-foreground">Scrambles branch evaluation order.</td>
                </tr>
                <tr className="border-b border-white/5">
                  <td className="py-1.5 pr-4 align-top font-mono text-xs text-white/80">ControlFlowTraps</td>
                  <td className="py-1.5 pr-4 align-top font-mono text-xs text-white/60">enabled, Strength</td>
                  <td className="py-1.5 text-sm text-muted-foreground">Plants inert junk loops and breaks to derail Lua decompilers.</td>
                </tr>
                <tr className="border-b border-white/5">
                  <td className="py-1.5 pr-4 align-top font-mono text-xs text-white/80">Macros</td>
                  <td className="py-1.5 pr-4 align-top font-mono text-xs text-white/60">enabled</td>
                  <td className="py-1.5 text-sm text-muted-foreground">Applies function-based macros (e.g. ENCSTR, OMIT(fn)).</td>
                </tr>
                <tr className="border-b border-white/5">
                  <td className="py-1.5 pr-4 align-top font-mono text-xs text-white/80">FunctionInliner</td>
                  <td className="py-1.5 pr-4 align-top font-mono text-xs text-white/60">enabled</td>
                  <td className="py-1.5 text-sm text-muted-foreground">Inlines small non-recursive functions.</td>
                </tr>
                <tr className="border-b border-white/5">
                  <td className="py-1.5 pr-4 align-top font-mono text-xs text-white/80">AntiTamper</td>
                  <td className="py-1.5 pr-4 align-top font-mono text-xs text-white/60">enabled</td>
                  <td className="py-1.5 text-sm text-muted-foreground">Instruments the script to detect debuggers and tampering.</td>
                </tr>
                <tr className="border-b border-white/5">
                  <td className="py-1.5 pr-4 align-top font-mono text-xs text-white/80">Compression</td>
                  <td className="py-1.5 pr-4 align-top font-mono text-xs text-white/60">enabled</td>
                  <td className="py-1.5 text-sm text-muted-foreground">Compresses the final output with a runtime decoder.</td>
                </tr>
              </tbody>
            </table>
          </div>
          <div className="mt-2">
            <CodeBlock>{`const obfuscated = await bias("obf", {
  script: 'print("hello")',
  options: { Vmify: { enabled: true, Mode: "${DEFAULT_VM_MODE}" }, ControlFlowFlattening: { enabled: true, Strength: 20 } },
});`}</CodeBlock>
          </div>
          <Prose>
            <p className="mt-2">
              Returns the obfuscated Luau as <code className="text-white/80">text/plain</code> (sent as an{" "}
              <code className="text-white/80">obfuscated.lua</code> attachment). Requesting an option your plan does not
              allow returns <code className="text-white/80">403</code>.
            </p>
          </Prose>
        </section>

        {/* VM modes */}
        <section id="docs-api-vm-modes" className="scroll-mt-20">
          <h2 className="text-lg font-semibold text-white">VM modes</h2>
          <Prose>
            <p className="mt-2">
              <code className="text-white/80">{"Vmify.Mode"}</code> picks which virtual machine the script is compiled
              for. Every mode runs your program identically; they trade hardening against runtime speed. The mode is
              applied on top of <code className="text-white/80">{"options.Security.Level"}</code>, and a mode that
              cannot pay for a hardening feature turns it off. An unrecognised name returns{" "}
              <code className="text-white/80">400</code>; the default is{" "}
              <code className="text-white/80">{DEFAULT_VM_MODE}</code>.
            </p>
          </Prose>
          <div className="mt-2 divide-y divide-white/5 overflow-hidden rounded-lg border border-white/10 bg-card">
            {VM_MODES.map((mode) => (
              <div key={mode.name} className="flex items-start gap-4 px-4 py-2.5">
                <code className="w-40 shrink-0 font-mono text-xs text-white/90">
                  {mode.name}
                  {mode.name === DEFAULT_VM_MODE ? <span className="text-white/40"> (default)</span> : null}
                </code>
                <p className="text-sm text-muted-foreground">{mode.description}</p>
              </div>
            ))}
          </div>
          <div className="mt-2">
            <CodeBlock>{`const obfuscated = await bias("obf", {
  script: 'print("hello")',
  options: { Vmify: { enabled: true, Mode: "Fox" } },
});`}</CodeBlock>
          </div>
        </section>

        {/* Minify */}
        <section id="docs-api-minify" className="scroll-mt-20">
          <h2 className="text-lg font-semibold text-white">Minify</h2>
          <div className="mt-1 flex items-center gap-2 font-mono text-xs text-white/70">
            <span className="rounded bg-white/5 px-1.5 py-0.5">POST</span>
            <span>/api/v2/minify</span>
          </div>
          <Prose>
            <p className="mt-2">
              Folds constants, strips dead code, and shrinks a script. It runs the pipeline optimizer, not just
              whitespace removal. Body <code className="text-white/80">{"{ \"script\": \"...\" }"}</code>, returns{" "}
              <code className="text-white/80">text/plain</code>.
            </p>
          </Prose>
          <div className="mt-2">
            <CodeBlock>{`const minified = await bias("minify", { script });`}</CodeBlock>
          </div>
        </section>

        {/* Errors */}
        <section id="docs-api-errors" className="scroll-mt-20">
          <h2 className="text-lg font-semibold text-white">Errors</h2>
          <Prose>
            <p>
              Errors return a JSON envelope with a single <code className="text-white/80">error</code> message and a
              matching status code.
            </p>
          </Prose>
          <div className="mt-2 overflow-hidden rounded-lg border border-white/10 bg-card">
            <table className="w-full text-left">
              <tbody>
                <ApiRow k="400" v="Malformed JSON, an unknown field, or the script exceeds your character limit." />
                <ApiRow k="401" v="Missing or invalid API key / session." />
                <ApiRow k="403" v="A requested option is not allowed on your plan." />
                <ApiRow k="429" v="Daily quota reached, or you are being rate limited." />
                <ApiRow k="500" v="Something failed on our side." />
              </tbody>
            </table>
          </div>
        </section>

        {/* Rate limits */}
        <section id="docs-api-rate-limits" className="scroll-mt-20">
          <h2 className="text-lg font-semibold text-white">Rate limits</h2>
          <Prose>
            <p>
              Each plan sets a monthly obfuscation quota and a short-window rate limit. Obfuscation counts against both;
              minify is only rate limited. When you hit a limit you get <code className="text-white/80">429</code>, with
              a <code className="text-white/80">Retry-After</code> header on the rate-limit case. Each plan also caps the
              character limit per script.
            </p>
          </Prose>
          <div className="mt-2 overflow-hidden rounded-lg border border-white/10 bg-card">
            <table className="w-full text-left">
              <tbody>
                {/* Pricing is disabled while Bias is free; every account is on Basic.
                <ApiRow k="Free" v="31 obfuscations / month · 400,000 character limit" />
                <ApiRow k="Plus" v="80 obfuscations / month · 25,000,000 character limit" />
                */}
                <ApiRow k="Basic" v="62 obfuscations / month · 10,000,000 character limit" />
              </tbody>
            </table>
          </div>
        </section>
      </div>
    </div>
  )
}

function LegalTab() {
  return (
    <div className="min-w-0 flex-1 overflow-y-auto px-6 py-8">
      <div className="mx-auto max-w-3xl space-y-12">
        <div>
          <h2 className="text-2xl font-bold tracking-tight text-white">Privacy Policy & Terms of Service</h2>
          <p className="mt-1 text-sm text-muted-foreground">Last updated: August 30, 2026</p>
        </div>

        {/* Privacy Policy */}
        <div className="space-y-6 border-b border-white/10 pb-10">
          <h3 className="text-xl font-semibold text-white">Privacy Policy</h3>
          <Prose>
            <section>
              <h4 className="text-base font-semibold text-white">1. Introduction</h4>
              <p>
                This Privacy Policy explains how Bias ("we", "us", or "our") collects, uses, discloses, and safeguards
                your information when you use our website, dashboard, and obfuscation services (collectively, the
                "Service"). By accessing or using the Service, you agree to the practices described in this policy.
              </p>
            </section>

            <section>
              <h4 className="text-base font-semibold text-white">2. Information We Collect</h4>
              <ul className="list-disc space-y-1 pl-5">
                <li>
                  <span className="text-white/90">Account information.</span> When you register, we collect your email
                  address and a password (stored only as a securely hashed credential by our authentication provider).
                </li>
                <li>
                  <span className="text-white/90">Obfuscation content.</span> The Lua source scripts you submit for
                  obfuscation, along with the resulting output. We process this content solely to provide the Service.
                </li>
                {/* Purchasing is disabled while Bias is free.
                <li>
                  <span className="text-white/90">Transaction & Billing data.</span> Purchase history for plans and top-up
                  tokens, including token counts, purchase amounts, and timestamps.
                </li>
                */}
                <li>
                  <span className="text-white/90">Usage data.</span> We track obfuscation request counts and character
                  usage to enforce plan limits and display your usage.
                </li>
                <li>
                  <span className="text-white/90">Technical data.</span> We may collect IP addresses, browser type, and
                  device information to operate, secure, and improve the Service.
                </li>
              </ul>
            </section>

            <section>
              <h4 className="text-base font-semibold text-white">3. How We Use Your Information</h4>
              <p>
                We use your information to: provide and maintain the Service; manage your account; enforce usage
                limits and plans; secure your account; respond to your requests; and improve, analyze, and protect the Service.
              </p>
            </section>

            <section>
              <h4 className="text-base font-semibold text-white">4. Legal Bases for Processing</h4>
              <p>
                We process personal data on the basis of contract (to provide the Service you request), legitimate
                interests (security, fraud prevention, and service improvement), and consent (where required by law).
              </p>
            </section>

            <section>
              <h4 className="text-base font-semibold text-white">5. How We Share Information</h4>
              <p>
                We do not sell your personal information. We share data only with trusted service providers who help
                operate the Service — including our authentication and database provider (Supabase) and our hosting/CDN
                provider (Cloudflare) — under contractual obligations to protect your data. We may disclose information
                where required by law or to protect our rights and users.
              </p>
            </section>

            <section>
              <h4 className="text-base font-semibold text-white">6. Cookies and Local Storage</h4>
              <p>
                The Service uses browser local storage to persist your authentication session so you stay signed in. We do
                not use third-party advertising cookies.
              </p>
            </section>

            <section>
              <h4 className="text-base font-semibold text-white">7. Data Security</h4>
              <p>
                We implement appropriate technical and organizational measures to protect your data, including encryption
                in transit (TLS), restricted access, and password hashing. No method of transmission or storage is
                completely secure, and we cannot guarantee absolute security.
              </p>
            </section>

            <section>
              <h4 className="text-base font-semibold text-white">8. Data Retention</h4>
              <p>
                We retain account and usage data for as long as your account is active or as needed to provide the
                Service, comply with legal obligations, resolve disputes, and enforce agreements. You may request deletion
                of your data at any time.
              </p>
            </section>

            <section>
              <h4 className="text-base font-semibold text-white">9. Your Rights and Choices</h4>
              <p>
                Depending on your jurisdiction, you may have the right to access, correct, delete, or port your personal
                data, to object to or restrict certain processing, and to withdraw consent. To exercise these rights,
                contact us using the details below.
              </p>
            </section>

            <section>
              <h4 className="text-base font-semibold text-white">10. Children's Privacy</h4>
              <p>
                The Service is not directed to individuals under the age of 13 (or the applicable age of consent in your
                jurisdiction). We do not knowingly collect personal information from children. If you believe a child has
                provided us with personal information, please contact us and we will delete it.
              </p>
            </section>

            <section>
              <h4 className="text-base font-semibold text-white">11. International Data Transfers</h4>
              <p>
                Your information may be processed and stored in countries other than your own, including through our
                hosting and authentication providers. We take steps to ensure such transfers are lawful and your data
                remains protected.
              </p>
            </section>

            <section>
              <h4 className="text-base font-semibold text-white">12. Changes to This Policy</h4>
              <p>
                We may update this Privacy Policy from time to time. We will notify you of material changes by posting the
                updated policy on the Service with a new "Last updated" date. Continued use of the Service after changes
                constitutes acceptance.
              </p>
            </section>

            <section>
              <h4 className="text-base font-semibold text-white">13. Contact Us</h4>
              <p>
                If you have questions about this Privacy Policy or your data, please contact us at the support email address
                associated with the Service.
              </p>
            </section>
          </Prose>
        </div>

        {/* Terms of Service */}
        <div className="space-y-6">
          <h3 className="text-xl font-semibold text-white">Terms of Service</h3>
          <Prose>
            <section>
              <h4 className="text-base font-semibold text-white">1. Agreement to Terms</h4>
              <p>
                By creating an account, accessing, or using the Service, you agree to be bound by these Terms of Service.
                If you do not agree to all of these terms, you may not access or use the Service.
              </p>
            </section>

            <section>
              <h4 className="text-base font-semibold text-white">2. Account Registration and Security</h4>
              <p>
                You must be at least 13 years old (or the minimum legal age in your jurisdiction) to create an account. You are
                responsible for maintaining the confidentiality of your account credentials and for all activities that occur
                under your account. You agree to notify us immediately of any unauthorized access to or use of your account.
              </p>
            </section>

            <section>
              <h4 className="text-base font-semibold text-white">3. Acceptable Use Policy (AUP)</h4>
              <p>You agree not to use the Service to:</p>
              <ul className="list-disc space-y-1 pl-5">
                <li>Obfuscate malicious code, malware, viruses, trojans, ransomware, or keyloggers;</li>
                <li>Generate unauthorized exploit loaders or cheat software designed to violate third-party terms of service (including Roblox Terms of Service);</li>
                <li>Reverse engineer, decompile, or attempt to extract source code or proprietary algorithms from the Bias engine or compiler;</li>
                <li>Resell, sublicense, or redistribute the Service or API access without prior written permission;</li>
                <li>Attempt to bypass rate limits, quota controls, character limits, or authorization checks.</li>
              </ul>
            </section>

            {/* Purchasing is disabled while Bias is free.
            <section>
              <h4 className="text-base font-semibold text-white">4. Subscriptions, Payments & Refunds</h4>
              <p>
                Certain features, obfuscation quotas, and API access require a paid subscription or purchase of top-up tokens.
                All prices are displayed in USD. Subscriptions recur monthly until cancelled. All sales of subscription plans
                and top-up tokens are final and non-refundable, except where required by mandatory applicable consumer protection law.
              </p>
            </section>
            */}

            <section>
              <h4 className="text-base font-semibold text-white">5. Intellectual Property Rights</h4>
              <p>
                You retain all rights, title, and ownership in and to the original source code scripts you submit to the Service
                and the resulting obfuscated output scripts generated for you. Bias retains all rights, title, and interest in
                and to the Bias obfuscation engine, VM design, compiler pipeline, web interface, and trademarks.
              </p>
            </section>

            <section>
              <h4 className="text-base font-semibold text-white">6. Disclaimer of Warranties</h4>
              <p>
                THE SERVICE IS PROVIDED ON AN "AS IS" AND "AS AVAILABLE" BASIS WITHOUT WARRANTIES OF ANY KIND, EITHER EXPRESS OR
                IMPLIED, INCLUDING BUT NOT LIMITED TO WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE, OR
                NON-INFRINGEMENT. WE DO NOT WARRANT THAT THE SERVICE WILL BE UNINTERRUPTED, ERROR-FREE, OR SECURE.
              </p>
            </section>

            <section>
              <h4 className="text-base font-semibold text-white">7. Limitation of Liability</h4>
              <p>
                TO THE MAXIMUM EXTENT PERMITTED BY APPLICABLE LAW, IN NO EVENT SHALL BIAS, ITS OPERATORS, OR SUPPLIERS BE LIABLE
                FOR ANY INDIRECT, INCIDENTAL, SPECIAL, CONSEQUENTIAL, OR PUNATIVE DAMAGES, OR ANY LOSS OF PROFITS OR REVENUE.
                OUR TOTAL AGGREGATE LIABILITY SHALL NOT EXCEED THE AMOUNT PAID BY YOU TO BIAS IN THE TWELVE (12) MONTHS
                PRECEDING THE CLAIM OR $100 USD, WHICHEVER IS GREATER.
              </p>
            </section>

            <section>
              <h4 className="text-base font-semibold text-white">8. Termination</h4>
              <p>
                We reserve the right to suspend or terminate your access to the Service at any time, with or without notice,
                for violations of these Terms of Service or for conduct that we determine to be harmful to the Service or other users.
              </p>
            </section>

            <section>
              <h4 className="text-base font-semibold text-white">9. Governing Law</h4>
              <p>
                These Terms shall be governed by and construed in accordance with applicable laws, without regard to its conflict
                of law provisions.
              </p>
            </section>

            <section>
              <h4 className="text-base font-semibold text-white">10. Contact</h4>
              <p>
                For questions regarding these Terms of Service, please contact support via the official service channels.
              </p>
            </section>
          </Prose>
        </div>
      </div>
    </div>
  )
}

function resolveInitialTab(): DocTab {
  const hash = window.location.hash.toLowerCase()
  const search = window.location.search.toLowerCase()
  if (
    hash.includes("legal") ||
    hash.includes("privacy") ||
    hash.includes("tos") ||
    hash.includes("terms") ||
    search.includes("tab=legal")
  ) {
    return "legal"
  }
  if (hash.includes("api") || search.includes("tab=api")) {
    return "api"
  }
  return "macros"
}

export default function DocsView() {
  const [tab, setTab] = useState<DocTab>(resolveInitialTab)

  useEffect(() => {
    const handleLocationChange = () => {
      setTab(resolveInitialTab())
    }
    window.addEventListener("hashchange", handleLocationChange)
    window.addEventListener("popstate", handleLocationChange)
    return () => {
      window.removeEventListener("hashchange", handleLocationChange)
      window.removeEventListener("popstate", handleLocationChange)
    }
  }, [])

  return (
    <div className="flex h-full min-h-0 flex-col">
      <div className="flex h-14 shrink-0 items-end gap-1 border-b border-white/10 px-6">
        <h1 className="mr-6 text-base font-semibold text-white">Documentation</h1>
        <div className="flex gap-1">
          {TABS.map((item) => {
            const Icon = item.icon
            return (
              <button
                key={item.id}
                type="button"
                onClick={() => setTab(item.id)}
                className={cn(
                  "flex items-center gap-1.5 rounded-t-md px-3 py-2 text-sm font-medium transition-colors",
                  tab === item.id ? "bg-white/10 text-white" : "text-white/60 hover:text-white",
                )}
              >
                <Icon className="size-4" />
                {item.label}
              </button>
            )
          })}
        </div>
      </div>

      <div className="flex min-h-0 flex-1">
        {tab === "macros" ? <MacrosTab /> : null}
        {tab === "api" ? <ApiTab /> : null}
        {tab === "legal" ? <LegalTab /> : null}
      </div>
    </div>
  )
}
