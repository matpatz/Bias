import { useEffect, useState } from "react"

import AuthPage from "./components/AuthPage"
import Dashboard from "./components/dashboard/Dashboard"
import DocsPage from "./components/DocsPage"
import LandingPage from "./components/LandingPage"
import LegalPage from "./components/LegalPage"

type Route = "landing" | "dashboard" | "auth" | "legal" | "docs"

function resolveRoute(): Route {
  const { hash, search } = window.location
  if (hash.startsWith("#/dashboard") || hash.startsWith("#/playground")) {
    return "dashboard"
  }
  if (hash.startsWith("#/auth")) {
    return "auth"
  }
  if (hash.startsWith("#/legal")) {
    return "legal"
  }
  // Public docs — same DocsView as the dashboard, no session required.
  if (hash.startsWith("#/docs")) {
    return "docs"
  }
  // Shared playground links (?share=...) keep working from a cold load.
  if (new URLSearchParams(search).has("share")) {
    return "dashboard"
  }
  return "landing"
}

export default function Router() {
  const [route, setRoute] = useState<Route>(resolveRoute)

  useEffect(() => {
    const onHashChange = () => setRoute(resolveRoute())
    const onPopState = () => setRoute(resolveRoute())
    window.addEventListener("hashchange", onHashChange)
    window.addEventListener("popstate", onPopState)
    return () => {
      window.removeEventListener("hashchange", onHashChange)
      window.removeEventListener("popstate", onPopState)
    }
  }, [])

  if (route === "dashboard") {
    return <Dashboard />
  }
  if (route === "auth") {
    return <AuthPage />
  }
  if (route === "legal") {
    return <LegalPage />
  }
  if (route === "docs") {
    return <DocsPage />
  }
  return <LandingPage />
}
