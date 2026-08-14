import { useEffect, useState } from "react"

import App from "./App"
import LandingPage from "./components/LandingPage"

function resolveRoute(): "landing" | "playground" {
  if (window.location.hash.startsWith("#/playground")) {
    return "playground"
  }
  // Shared playground links (?share=...) keep working from a cold load.
  if (new URLSearchParams(window.location.search).has("share")) {
    return "playground"
  }
  return "landing"
}

export default function Router() {
  const [route, setRoute] = useState<"landing" | "playground">(resolveRoute)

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
  return <LandingPage />
}
