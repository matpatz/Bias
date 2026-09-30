# Bias web app

Architecture, build and deploy notes for the playground at [usebias.win](https://usebias.win): a
React app served by a Cloudflare Worker, with obfuscation running in a Supabase Edge Function.

Vite's root is `web/`, but the package is not: `package.json`, the lockfile, the
vite/vitest/playwright/wrangler configs, the tsconfigs, `deno.lock`, `node_modules/` and `dist/` all
live at the repo root, so **every command below runs from the repo root**, not from `web/`.

| Where | What |
| :--- | :--- |
| `web/index.html`, `web/src`, `web/public`, `web/worker` | the app |
| `web/scripts` | `build-bundle.mjs`, `gen-blocked-domains.mjs`, darklua entrypoints |
| repo root | `package.json`, configs, `node_modules/`, `dist/` (the built site) |
| repo root `.env` | the only env file; Vite reads it through `envDir` |

## How obfuscation works

Obfuscation is server-side. The Studio calls the Supabase Edge Function (`/api/v2/obf`) with the
signed-in user's session token, so the engine is never shipped to the browser.

- `web/src/lib/biasApi.ts` — the API client, including the session-token request.
- `web/src/worker/biasRunner.ts` — runs user scripts in wasmoon. It does not contain the engine.
- `web/src/worker/biasBundle.lua` — the engine, darklua-bundled for the edge function. Generated.

## Building

After any change to `src/**` (the obfuscator), the web bundle has to be regenerated, because the
edge function gets the engine as base64:

```bash
node web/scripts/build-bundle.mjs                # darklua-bundles src -> web/src/worker/biasBundle.lua
node supabase/functions/bias/gen-bundle.cjs      # -> bundle-b64.ts + wasm-b64.ts
npm run build                                    # tsc + vite build -> dist/
```

`web/scripts/build-bundle.mjs` merges its web-only darklua rules on top of the shared
`.darklua.bundle.json` at the repo root.

## Deploying

```bash
npx wrangler deploy -c wrangler.worker.toml   # MUST follow a fresh `npm run build`
                                              # an empty dist/ = 1101 white screen on the site
supabase functions deploy bias --project-ref dtfnhmehvzqcgwwdkmzh
```

The Worker serves `dist/` and proxies `/api/*` to the edge function (`web/worker/index.ts`).

## Rules that apply only to the web bundle

Not to the obfuscator itself.

- The LuauParser module must stay at ≤199 module-scope locals (Lua 5.4's hard 200-local limit).
  If you add top-level locals there, reduce them elsewhere, or use one local table.
- `biasBundle.lua` is a generated artifact — never hand-edit it; run the script.
- `biasPolyfills.lua` shims Luau-only APIs for wasmoon (`buffer`, `bit32`, `vector`, `table.*`,
  `debug.info`, `@lune/*`). Add to it only if the bundle needs a new API.
- The edge function runs the engine in wasmoon (WASM, Lua 5.4) — **not** fengari — so Vmify works
  server-side. `wasmoon.js` is vendored in `supabase/functions/bias/` and Deno-patched: it forces
  the fetch path and is imported for side effects (`import "./wasmoon.js"`), with the module read
  off `globalThis.wasmoon`. Do not revert it to `npm:wasmoon` or the default import — in Deno it is
  ESM. `wasm-b64.ts` is the base64 of wasmoon's `glue.wasm`, loaded as a data URI.
- The real ceiling on the current edge tier is ~6–8KB of script (`546 WORKER_RESOURCE_LIMIT`);
  `SERVER_MAX_SCRIPT_CHARS` is 200k (matching the free plan) but the platform's CPU budget is hit
  first. The client shows a clear message on 546. Raise the ceiling by upgrading the Supabase plan
  or moving the API to a bigger Cloudflare Worker (paid, + wasmoon).
- Armed AntiTamper costs ~15% of the web budget. Measured on a 4.5KB script: 1.26s → 1.44s and
  101KB → 123KB of output, ~160ms of it Vmify compiling the probes into the VM. The practical
  ceiling is therefore ~1KB below the number above, and a Balanced 4.5KB request now sits right at
  the limit. Measure before optimizing: engine boot is 4ms and parsing the 500KB bundle is 33ms, so
  the cost is the pipeline, not the sandbox. The per-request escape hatch is the AntiTamper toggle
  in the Studio's Options (the step is on by default).

## Verifying

- After regenerating the bundle, check that it runs the way the edge function runs it:
  `deno run -A --no-check scratch/checkWebOutput.ts [script.luau]` uses the same vendored wasmoon
  and the same `bundle-b64.ts`, and prints step timings and output size. Running the dev server and
  clicking Obfuscate also works (the Studio hits the API).
- After changing `buildLua()` in `supabase/functions/bias/index.ts` you have been editing Lua inside
  a TypeScript template literal. A JS-style `//` comment there is a Lua syntax error (`//` is integer
  division in Lua 5.4) and it breaks **every** request with
  `[string "..."]:N: function arguments expected near '<word from the comment>'`. Nothing catches it
  locally, because the chunk only exists at request time — so run
  `deno run -A --no-check scratch/checkApiDriver.ts`, which extracts the template, loads it with
  `load()`, and obfuscates a probe script end to end.
