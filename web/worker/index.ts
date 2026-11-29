// Bias Cloudflare Worker — serves the static app (dist/) and proxies /api/*
// to the Supabase Edge Function (which runs the actual obfuscation, since a
// free-tier Worker's CPU limit is too small to run the Lua pipeline itself).

interface Env {
  ASSETS: Fetcher
}

const EDGE_FUNCTION_BASE = "https://dtfnhmehvzqcgwwdkmzh.supabase.co/functions/v1/bias"

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    const url = new URL(request.url)

    // Redirect HTTP and www requests on the production domain to canonical HTTPS
    // so crawlers see a 301/308 instead of a 200 OK alternate page.
    const isProductionHost = url.hostname === "usebias.win" || url.hostname === "www.usebias.win"
    if (isProductionHost && (url.protocol === "http:" || url.hostname === "www.usebias.win")) {
      url.protocol = "https:"
      url.hostname = "usebias.win"
      const status = request.method === "GET" || request.method === "HEAD" ? 301 : 308
      return Response.redirect(url.toString(), status)
    }

    // Proxy every /api/* request to the Edge Function, keeping the documented
    // base URL (usebias.win/api). The proxy is pure I/O so it
    // fits within the free-tier CPU budget.
    if (url.pathname.startsWith("/api/")) {
      const target = new URL(EDGE_FUNCTION_BASE + url.pathname.slice("/api".length) + url.search)
      const headers = new Headers(request.headers)
      headers.delete("host")
      const body = request.method === "GET" || request.method === "HEAD" ? undefined : request.body
      return fetch(target.toString(), { method: request.method, headers, body, redirect: "follow" })
    }

    // Everything else is the built app.
    return env.ASSETS.fetch(request)
  },
}
