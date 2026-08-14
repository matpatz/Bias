import { useEffect, useState } from "react"

import App from "./App"
import AuthPage from "./components/AuthPage"
import LandingPage from "./components/LandingPage"

type Route = "landing" | "playground" | "auth"

function resolveRoute(): Route {
  const { hash, search } = window.location
  if (hash.startsWith("#/playground")) {
    return "playground"
  }
  if (hash.startsWith("#/auth")) {
    return "auth"
  }
  // Shared playground links (?share=...) keep working from a cold load.
  if (new URLSearchParams(search).has("share")) {
    return "playground"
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

  if (route === "playground") {
    return <App />
  }
  if (route === "auth") {
    return <AuthPage />
  }
  return <LandingPage />
}
