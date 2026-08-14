function Section({ id, title, children }: { id: string; title: string; children: React.ReactNode }) {
  return (
    <section id={id} className="scroll-mt-20">
      <h2 className="text-lg font-semibold text-white">{title}</h2>
      <div className="mt-2 space-y-3 text-sm leading-relaxed text-muted-foreground">{children}</div>
    </section>
  )
}

function CodeBlock({ children }: { children: string }) {
  return (
    <pre className="overflow-x-auto rounded-md border border-white/10 bg-background p-3 text-xs text-white/80">
      <code>{children}</code>
    </pre>
  )
}

export default function DocsView() {
  return (
    <div className="mx-auto max-w-3xl space-y-10 px-6 py-10">
      <div>
        <h1 className="text-xl font-semibold text-white">Documentation</h1>
        <p className="mt-1 text-sm text-muted-foreground">
          Everything you need to obfuscate with Bias, from the Studio to the Web API.
        </p>
      </div>

      <Section id="intro" title="Introduction">
        <p>
          Bias is a robust obfuscator for Luau. It compiles your script through an IR toolchain, then applies a stack
          of protections — control flow flattening, virtualization, string encryption, and more — to produce output
          that is far harder to read, diff, or reverse-engineer.
        </p>
      </Section>

      <Section id="quickstart" title="Quick start">
        <p>1. Sign in and open the Studio.</p>
        <p>2. Paste your Luau script into the editor.</p>
        <p>3. Pick a preset and hit Obfuscate.</p>
        <p>4. Copy the output, or share a link to reproduce it.</p>
      </Section>

      <Section id="presets" title="Presets">
        <p>Bias ships with several presets that trade strength against size and runtime requirements:</p>
        <ul className="list-disc space-y-1 pl-5">
          <li>
            <span className="text-white/90">Minify</span> — fold constants and strip dead code, no runtime overhead.
          </li>
          <li>
            <span className="text-white/90">Weak</span> — light transformations for compatibility-sensitive scripts.
          </li>
          <li>
            <span className="text-white/90">Medium</span> — the recommended default; strong protection with modest size.
          </li>
          <li>
            <span className="text-white/90">Strong</span> — maximum protection. Strict, Lua 5.1 only.
          </li>
        </ul>
      </Section>

      <Section id="api" title="Web API">
        <p>Automate obfuscation with the Bias HTTP API. All requests are authenticated with an API key.</p>
        <CodeBlock>{`POST /v1/obfuscate
Authorization: Bearer <api_key>
Content-Type: application/json

{
  "source": "print('hello')",
  "preset": "Medium",
  "luaVersion": "Lua51"
}`}</CodeBlock>
        <p>Responses return the obfuscated script plus any logs from the pipeline.</p>
      </Section>

      <Section id="macros" title="Macros">
        <p>
          Fine-tune the pipeline with comment-based macros placed directly above a function declaration, e.g.{" "}
          <code className="text-white/80">--! @OMIT_CFF</code> to skip control flow flattening for a hot function, or{" "}
          <code className="text-white/80">--! @NO_VIRTUALIZE</code> to keep a function native. See the full macro
          reference in the repository.
        </p>
      </Section>

      <Section id="limits" title="Rate limits">
        <p>
          Usage is counted per day and resets at midnight. Your plan determines how many requests and how many
          characters per script you can use. Upgrade on the Billing page when you need more.
        </p>
      </Section>
    </div>
  )
}
