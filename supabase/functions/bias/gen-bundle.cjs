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
