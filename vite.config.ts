import tailwindcss from "@tailwindcss/vite"
import react from "@vitejs/plugin-react"
import { fileURLToPath } from "node:url"
import { defineConfig } from "vite"

import { biasLuaPlugin } from "./web/src/vite/biasLuaPlugin.ts"

// The package, its config and node_modules live at the repo root; the app itself
// (index.html, src, public, worker) lives in web/. Everything below is absolute
// so the same config works no matter which directory a command runs from.
const repoRoot = fileURLToPath(new URL(".", import.meta.url))
const webRoot = fileURLToPath(new URL("./web", import.meta.url))

export default defineConfig(({ command }) => {
  const isDevServer = command === "serve"
  const docsPathRegex = /^\/(?:Bias\/)?docs\/?$/
  const rewriteDocsRequest = (url: string) => {
    const [pathname, search = ""] = url.split("?", 2)
    if (!pathname || !docsPathRegex.test(pathname)) {
      return url
    }
    return `/docs/index.html${search ? `?${search}` : ""}`
  }

  return {
    // Relative base for production so the built output can be opened directly
    // from disk (file://) or served from any subpath (e.g. GitHub Pages), while
    // keeping root paths for the dev server.
    base: isDevServer ? "/" : "./",
    // The app is a package inside the repo rather than the repo itself.
    root: webRoot,
    // Vite would cache into <root>/node_modules/.vite, which would put a
    // node_modules back inside web/; keep the cache next to the real one.
    cacheDir: fileURLToPath(new URL("./node_modules/.vite", import.meta.url)),
    // One env file for the whole repo: the .env at the repo root.
    envDir: repoRoot,
    // Build next to the package files at the root, where the wrangler configs
    // and `npm run preview` expect dist/. It is outside Vite's root, which is
    // why emptying it has to be asked for explicitly.
    build: {
      outDir: fileURLToPath(new URL("./dist", import.meta.url)),
      emptyOutDir: true,
    },
    plugins: [
      {
        name: "serve-docs-index-directly",
        configureServer(server) {
          server.middlewares.use((req, _res, next) => {
            if (req.url) {
              req.url = rewriteDocsRequest(req.url)
            }
            next()
          })
        },
        configurePreviewServer(server) {
          server.middlewares.use((req, _res, next) => {
            if (req.url) {
              req.url = rewriteDocsRequest(req.url)
            }
            next()
          })
        },
      },
      react(),
      tailwindcss(),
      biasLuaPlugin(),
    ],
    worker: {
      format: "es",
      plugins: () => [biasLuaPlugin()],
    },
    resolve: {
      alias: {
        "@": fileURLToPath(new URL("./web/src", import.meta.url)),
      },
    },
    optimizeDeps: {
      exclude: ["wasmoon"],
    },
    test: {
      environment: "node",
      setupFiles: fileURLToPath(new URL("./web/src/test/setup.ts", import.meta.url)),
      exclude: ["src/e2e/**", "**/node_modules/**", "**/dist/**"],
    },
  }
})
