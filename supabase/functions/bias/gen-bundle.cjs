// Generates bundle-b64.ts from the web worker's biasBundle.lua + biasPolyfills.lua.
const fs = require("fs")
const path = require("path")

const root = path.join(__dirname, "..", "..", "..")
const bundle = fs.readFileSync(path.join(root, "web", "src", "worker", "biasBundle.lua"))
const polyfills = fs.readFileSync(path.join(root, "web", "src", "worker", "biasPolyfills.lua"))

const out = `// Generated — do not hand-edit. Base64 of web/src/worker/{biasBundle,biasPolyfills}.lua.
export const bundleBase64 = "${bundle.toString("base64")}"
export const polyfillsBase64 = "${polyfills.toString("base64")}"
`
fs.writeFileSync(path.join(__dirname, "bundle-b64.ts"), out)
console.log("wrote bundle-b64.ts:", fs.statSync(path.join(__dirname, "bundle-b64.ts")).size, "bytes")

// wasmoon's WASM Lua runtime (glue.wasm) — base64 so the edge function can load
// it via a data: URI without a runtime fetch dependency.
const wasmPath = path.join(root, "web", "node_modules", "wasmoon", "dist", "glue.wasm")
if (!fs.existsSync(wasmPath)) {
  console.warn("glue.wasm not found at", wasmPath, "- skipping wasm-b64.ts (run `npm install` in web/ first)")
} else {
  const wasm = fs.readFileSync(wasmPath)
  const wasmOut = `// Generated — do not hand-edit. Base64 of wasmoon's glue.wasm (WASM Lua runtime).
// Regenerate via supabase/functions/bias/gen-bundle.cjs.
export const glueWasmBase64 =
  "${wasm.toString("base64")}"
`
  fs.writeFileSync(path.join(__dirname, "wasm-b64.ts"), wasmOut)
  console.log("wrote wasm-b64.ts:", fs.statSync(path.join(__dirname, "wasm-b64.ts")).size, "bytes")
}

// The user selectable VM modes, read from the engine's own config so the API's
// validation can never drift from the modes the engine actually ships.
const config = JSON.parse(fs.readFileSync(path.join(root, "src", "Data", "Config.json"), "utf8"))
const availableModes = Object.keys(config.VmModes?.Available ?? {})
if (availableModes.length === 0) {
  throw new Error("src/Data/Config.json has no VmModes.Available entries")
}
const modesOut = `// Generated — do not hand-edit. VM modes from src/Data/Config.json.
export const VM_MODES = ${JSON.stringify(availableModes)} as const
export const DEFAULT_VM_MODE = ${JSON.stringify(config.VmModes.Default ?? availableModes[0])}
`
fs.writeFileSync(path.join(__dirname, "vm-modes.ts"), modesOut)
console.log("wrote vm-modes.ts:", availableModes.join(", "))
