import { useState } from "react"
import { BookOpen, ShieldCheck, TerminalSquare } from "lucide-react"

import { cn } from "@/lib/utils"

type DocTab = "macros" | "api" | "legal"

type MacroCategory = { label: string; items: string[] }

const MACRO_CATEGORIES: MacroCategory[] = [
  {
    label: "Security",
    items: ["VM", "CFF", "NO_VIRTUALIZE", "NO_UPVALUES", "ENCSTR", "ENC_STR", "ENCNUM", "ENCFUNC", "ENC_FUNC", "COMPRESS", "CRASH", "OBFUSCATED"],
  },
  {
    label: "Optimization",
    items: ["OMIT", "OMIT_FUNCTION", "OMIT_CFF", "OMIT_VM", "OMIT_CONSTANTS", "INLINE", "JIT", "JIT_MAX", "INDEX_TO_NUM"],
  },
  {
    label: "Miscellaneous",
    items: ["LINE", "GET_RNG_SEED", "GET_RNG"],
  },
]

const MACRO_DESCRIPTIONS: Record<string, string> = {
  OBFUSCATED: "Replaced with true at compile time.",
  LINE: "Replaced with the current source line number.",
  ENCSTR: "Encrypts a string literal.",
  ENC_STR: "Encrypts a string using explicit encryption/decryption keys.",
  ENCNUM: "Encrypts a number literal.",
  ENCFUNC: "Encrypts a function using explicit keys.",
  ENC_FUNC: "Alias of ENCFUNC.",
  COMPRESS: "Compresses a string literal.",
  CRASH: "Crashes execution with an error.",
  JIT: "Marks a function as non-virtualized.",
  JIT_MAX: "Marks a function as non-virtualized with maximum JIT optimization.",
  NO_VIRTUALIZE: "Prevents virtualization of a function.",
  NO_UPVALUES: "Prevents virtualization and disables upvalue handling.",
  CFF: "Forces the function through the CFF pipeline.",
  VM: "Forces the function through the VM pipeline.",
  INLINE: "Marks a function for inlining.",
  OMIT: "Omits all processing for the function.",
  OMIT_FUNCTION: "Alias of OMIT.",
  OMIT_CFF: "Omits only CFF processing.",
  OMIT_VM: "Omits only VM processing.",
  OMIT_CONSTANTS: "Omits constant obfuscation (numbers, strings, bools, arrays) for the function.",
  INDEX_TO_NUM: "Converts named table keys into numeric indices using a deterministic hash.",
  GET_RNG_SEED: "Returns a unique, non-deterministic integer seed on every script execution.",
  GET_RNG: "Alias of GET_RNG_SEED.",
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
                  Macros are inline directives you drop into your Lua to control obfuscation function by function. Place
                  a comment directive directly above a function declaration to apply it:
                </p>
              </Prose>
              <CodeBlock>{`--! @OMIT
local function verify()
    return true -- 'secret'
end`}</CodeBlock>
              <Prose>
                <p>
                  Comment directives offer a seamless alternative to inline calls that fits better with modern Lua
                  language servers. This lets you obfuscate the exact script you debug against, without annoying type
                  checking warnings or SDK headers.
                </p>
              </Prose>
            </div>
          </section>

          <section id="docs-macros-performance" className="scroll-mt-20">
            <h2 className="text-lg font-semibold text-white">Performance</h2>
            <div className="mt-2">
              <Prose>
                <p>
                  Some macros are tailored specifically for you to optimize performance, such as{" "}
                  <code className="text-white/80">@JIT</code> and <code className="text-white/80">@NO_VIRTUALIZE</code>:
                </p>
              </Prose>
              <CodeBlock>{`--! @JIT
local function handleRenderer(deltaTime)
    local fps = math.round(1 / deltaTime)
    label.Text = "FPS: " .. fps
end`}</CodeBlock>
              <Prose>
                <p>
                  Code which is expected to run often (e.g. per game tick, render frame, or otherwise multiple times per
                  second) may cause application freezes, drop FPS, and increase latency even when obfuscated properly.
                  Most of the time heavy obfuscation is not necessary on these functions — keep them native with{" "}
                  <code className="text-white/80">@JIT</code> or <code className="text-white/80">@OMIT</code>.
                </p>
              </Prose>
            </div>
          </section>

          <section id="docs-macros-security" className="scroll-mt-20">
            <h2 className="text-lg font-semibold text-white">Security</h2>
            <div className="mt-2">
              <Prose>
                <p>
                  For sensitive logic, force the function through the virtual machine with{" "}
                  <code className="text-white/80">@VM</code> or the control flow flattener with{" "}
                  <code className="text-white/80">@CFF</code>, and encrypt string or number literals with{" "}
                  <code className="text-white/80">@ENCSTR</code> / <code className="text-white/80">@ENCNUM</code>:
                </p>
              </Prose>
              <CodeBlock>{`--! @VM
--! @ENCSTR
local function token()
    return "secret-token"
end`}</CodeBlock>
              <Prose>
                <p>
                  The <code className="text-white/80">@CRASH</code> macro can be used as a tripwire inside checks that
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
              <code className="rounded bg-white/5 px-1.5 py-0.5 text-xs text-white/80">https://bias.webingwme.workers.dev/api</code>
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
  const res = await fetch(\`https://bias.webingwme.workers.dev/api/v2/\${op}\`, {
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
              <span className="text-white/80">API Keys</span> section. Keys inherit the limits of your plan.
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
                <ApiRow k="plan" v={<>Active plan: name, maxScriptChars, monthlyQuota, tokenPriceCents, allowedOptions.</>} />
                <ApiRow k="tokens" v="Top-up tokens credited to this month's quota." />
                <ApiRow k="usage" v={<>This month's usage: used, quota, obfuscationCount, resetsAt.</>} />
              </tbody>
            </table>
          </div>
          <div className="mt-2">
            <CodeBlock>{`const res = await fetch("https://bias.webingwme.workers.dev/api/account", {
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
                  <td className="py-1.5 pr-4 align-top font-mono text-xs text-white/60">enabled</td>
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
                  <td className="py-1.5 pr-4 align-top font-mono text-xs text-white/80">Macros</td>
                  <td className="py-1.5 pr-4 align-top font-mono text-xs text-white/60">enabled</td>
                  <td className="py-1.5 text-sm text-muted-foreground">Applies comment-based macros (e.g. --! @VM).</td>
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
  options: { Vmify: { enabled: true }, ControlFlowFlattening: { enabled: true, Strength: 20 } },
});`}</CodeBlock>
          </div>
          <Prose>
            <p className="mt-2">
              Returns the obfuscated Luau as <code className="text-white/80">text/plain</code> (sent as an{" "}
              <code className="text-white/80">obfuscated.lua</code> attachment). Requesting an option your plan does not
              allow returns <code className="text-white/80">403</code>.
            </p>
            <p>
              Note: the <code className="text-white/80">Vmify</code> step is not currently served by the API (the VM
              compiler exceeds the free-tier server compute limit), so it is disabled by default and explicitly
              requesting <code className="text-white/80">{"{ \"enabled\": true }"}</code> for it returns{" "}
              <code className="text-white/80">403</code>.
            </p>
          </Prose>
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
              a <code className="text-white/80">Retry-After</code> header on the rate-limit case. Top-up tokens add
              extra obfuscations to the current month's quota, and each plan also caps the character limit per script.
            </p>
          </Prose>
          <div className="mt-2 overflow-hidden rounded-lg border border-white/10 bg-card">
            <table className="w-full text-left">
              <tbody>
                <ApiRow k="Free" v="15 obfuscations / month · 200,000 character limit" />
                <ApiRow k="Basic" v="30 obfuscations / month · 5,000,000 character limit" />
                <ApiRow k="Plus" v="80 obfuscations / month · 10,000,000 character limit" />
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
      <div className="mx-auto max-w-3xl space-y-8">
        <div>
          <h2 className="text-lg font-semibold text-white">Privacy Policy</h2>
          <p className="mt-1 text-sm text-muted-foreground">Last updated: August 14, 2026</p>
        </div>

        <Prose>
          <section>
            <h3 className="text-base font-semibold text-white">1. Introduction</h3>
            <p>
              This Privacy Policy explains how Bias ("we", "us", or "our") collects, uses, discloses, and safeguards
              your information when you use our website, dashboard, and obfuscation services (collectively, the
              "Service"). By accessing or using the Service, you agree to the practices described in this policy.
            </p>
          </section>

          <section>
            <h3 className="text-base font-semibold text-white">2. Information We Collect</h3>
            <ul className="list-disc space-y-1 pl-5">
              <li>
                <span className="text-white/90">Account information.</span> When you register, we collect your email
                address and a password (stored only as a securely hashed credential by our authentication provider).
              </li>
              <li>
                <span className="text-white/90">Obfuscation content.</span> The Lua source scripts you submit for
                obfuscation, along with the resulting output. We process this content solely to provide the Service.
              </li>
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
            <h3 className="text-base font-semibold text-white">3. How We Use Your Information</h3>
            <p>
              We use your information to: provide and maintain the Service; enforce usage limits and plans; secure your
              account; respond to your requests; and improve, analyze, and protect the Service.
            </p>
          </section>

          <section>
            <h3 className="text-base font-semibold text-white">4. Legal Bases for Processing</h3>
            <p>
              We process personal data on the basis of contract (to provide the Service you request), legitimate
              interests (security, fraud prevention, and service improvement), and consent (where required by law).
            </p>
          </section>

          <section>
            <h3 className="text-base font-semibold text-white">5. How We Share Information</h3>
            <p>
              We do not sell your personal information. We share data only with trusted service providers who help
              operate the Service — including our authentication and database provider (Supabase) and our hosting/CDN
              provider (Cloudflare) — under contractual obligations to protect your data. We may disclose information
              where required by law or to protect our rights and users.
            </p>
          </section>

          <section>
            <h3 className="text-base font-semibold text-white">6. Cookies and Local Storage</h3>
            <p>
              The Service uses browser local storage to persist your authentication session so you stay signed in. We do
              not use third-party advertising cookies.
            </p>
          </section>

          <section>
            <h3 className="text-base font-semibold text-white">7. Data Security</h3>
            <p>
              We implement appropriate technical and organizational measures to protect your data, including encryption
              in transit (TLS), restricted access, and password hashing. No method of transmission or storage is
              completely secure, and we cannot guarantee absolute security.
            </p>
          </section>

          <section>
            <h3 className="text-base font-semibold text-white">8. Data Retention</h3>
            <p>
              We retain account and usage data for as long as your account is active or as needed to provide the
              Service, comply with legal obligations, resolve disputes, and enforce agreements. You may request deletion
              of your data at any time.
            </p>
          </section>

          <section>
            <h3 className="text-base font-semibold text-white">9. Your Rights and Choices</h3>
            <p>
              Depending on your jurisdiction, you may have the right to access, correct, delete, or port your personal
              data, to object to or restrict certain processing, and to withdraw consent. To exercise these rights,
              contact us using the details below.
            </p>
          </section>

          <section>
            <h3 className="text-base font-semibold text-white">10. Children's Privacy</h3>
            <p>
              The Service is not directed to individuals under the age of 13 (or the applicable age of consent in your
              jurisdiction). We do not knowingly collect personal information from children. If you believe a child has
              provided us with personal information, please contact us and we will delete it.
            </p>
          </section>

          <section>
            <h3 className="text-base font-semibold text-white">11. International Data Transfers</h3>
            <p>
              Your information may be processed and stored in countries other than your own, including through our
              hosting and authentication providers. We take steps to ensure such transfers are lawful and your data
              remains protected.
            </p>
          </section>

          <section>
            <h3 className="text-base font-semibold text-white">12. Changes to This Policy</h3>
            <p>
              We may update this Privacy Policy from time to time. We will notify you of material changes by posting the
              updated policy on the Service with a new "Last updated" date. Continued use of the Service after changes
              constitutes acceptance.
            </p>
          </section>

          <section>
            <h3 className="text-base font-semibold text-white">13. Contact Us</h3>
            <p>
              If you have questions about this Privacy Policy or your data, please contact us at the email address
              associated with the Service.
            </p>
          </section>
        </Prose>

        <div className="border-t border-white/10 pt-8">
          <h2 className="text-lg font-semibold text-white">Terms of Service</h2>
          <Prose>
            <p>
              By using the Service you agree to obfuscate only content you have the right to process, to comply with
              applicable laws, and not to use the Service to harm others. The Service is provided "as is" without
              warranties of any kind. Your use of the Service is at your own risk, and you are solely responsible for
              the behavior of scripts you produce. We may suspend accounts that violate these terms or abuse the
              Service.
            </p>
          </Prose>
        </div>
      </div>
    </div>
  )
}

export default function DocsView() {
  const [tab, setTab] = useState<DocTab>("macros")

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
