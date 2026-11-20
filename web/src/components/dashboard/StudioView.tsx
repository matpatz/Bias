import { useEffect, useRef, useState } from "react"
import {
  Check,
  ChevronDown,
  Copy,
  Download,
  Loader2,
  Lock,
  Play,
  RotateCcw,
  Share2,
  SlidersHorizontal,
  Square,
  TriangleAlert,
  X,
} from "lucide-react"
import { toast } from "sonner"

import { CodeEditor } from "@/components/CodeEditor"
import { Button } from "@/components/ui/button"
import { Input } from "@/components/ui/input"
import { Label } from "@/components/ui/label"
import { ScrollArea } from "@/components/ui/scroll-area"
import { Separator } from "@/components/ui/separator"
import { Switch } from "@/components/ui/switch"
import { Tooltip, TooltipContent, TooltipProvider, TooltipTrigger } from "@/components/ui/tooltip"
import {
  CONFIGURABLE_STEPS,
  STEP_DESCRIPTIONS,
  defaultStepOverrides,
  optionChoiceHelp,
  optionChoices,
  type ConfigValue,
} from "@/lib/biasConfig"
import { obfuscateViaApi } from "@/lib/biasApi"
import { supabase } from "@/lib/supabase"
import { cn } from "@/lib/utils"
import type {
  BiasLog,
  BiasResult,
  BiasCompilerOptions,
  BiasStepOverrides,
  WorkerRequest,
  WorkerResponse,
} from "@/lib/biasTypes"

const initialSource = `local message = "Hello, World!"
print(message)
`
const WORKER_TIMEOUT_MS = 90_000
const RUN_TIMEOUT_MS = 10_000
const NO_HIGHLIGHT_LIMIT = 200_000

// The edge function enforces this server-side; mirror it on the client so we
// never download/parse an unbounded shared-link payload.
const SERVER_MAX_SCRIPT_CHARS = 400_000
// Raw JSON overhead (wrapper fields + JSON escaping) on top of the script cap.
const SHARED_PAYLOAD_MAX_CHARS = 500_000

const PASTEFY_API_URL = "https://pastefy.app/api/v2"

type ActiveJob = "idle" | "obfuscate" | "run-input" | "run-output"

type StepOverridesState = Record<string, { enabled: boolean; [key: string]: ConfigValue }>

type SharePayload = {
  version: 2
  source: string
  seed: number
  minify: boolean
  stepOverrides: BiasStepOverrides
  compilerOptions?: BiasCompilerOptions
  outputHash: string | null
}
type LastObfuscation = Omit<SharePayload, "version">

function createSeed() {
  return Math.floor(crypto.getRandomValues(new Uint32Array(1))[0] % 2147483646) + 1
}

function downloadLua(output: string) {
  const blob = new Blob([output], { type: "text/x-lua;charset=utf-8" })
  const url = URL.createObjectURL(blob)
  const link = document.createElement("a")
  link.href = url
  link.download = "bias.obfuscated.lua"
  link.click()
  URL.revokeObjectURL(url)
}

function formatWorkerError(event: ErrorEvent): string {
  const location = event.filename && event.lineno ? ` (${event.filename}:${event.lineno}:${event.colno})` : ""
  const detail =
    event.error instanceof Error
      ? `${event.error.name}: ${event.error.message}${event.error.stack ? `\n${event.error.stack}` : ""}`
      : event.message || "Worker crashed while processing the request."
  return `${detail}${location}`
}

function decodeBase64Url(input: string): string {
  const normalized = input.replace(/-/g, "+").replace(/_/g, "/")
  const padding = "=".repeat((4 - (normalized.length % 4)) % 4)
  const binary = atob(normalized + padding)
  const bytes = Uint8Array.from(binary, (char) => char.charCodeAt(0))
  return new TextDecoder().decode(bytes)
}

// Fetches a URL but aborts (cancels the stream) once the decoded body exceeds
// maxChars, so a malicious paste can never make us buffer a multi-megabyte
// payload before we get a chance to validate it.
async function fetchTextLimited(url: string, maxChars: number): Promise<string> {
  const response = await fetch(url)
  if (!response.ok) {
    throw new Error(`Pastefy returned ${response.status}`)
  }
  if (!response.body) {
    const text = await response.text()
    if (text.length > maxChars) {
      throw new Error("Shared paste payload is too large.")
    }
    return text
  }
  const reader = response.body.getReader()
  const decoder = new TextDecoder()
  let result = ""
  for (;;) {
    const { done, value } = await reader.read()
    if (done) {
      break
    }
    result += decoder.decode(value, { stream: true })
    if (result.length > maxChars) {
      await reader.cancel()
      throw new Error("Shared paste payload is too large.")
    }
  }
  result += decoder.decode()
  if (result.length > maxChars) {
    throw new Error("Shared paste payload is too large.")
  }
  return result
}

async function sha256Hex(input: string): Promise<string> {
  if (!crypto.subtle) {
    throw new Error("Web Cryptography API (crypto.subtle) is not available in this environment.")
  }
  const bytes = new TextEncoder().encode(input)
  const digest = await crypto.subtle.digest("SHA-256", bytes)
  return Array.from(new Uint8Array(digest), (byte) => byte.toString(16).padStart(2, "0")).join("")
}

function SubOptionControl({
  label,
  value,
  choices,
  help,
  onChange,
}: {
  label: string
  value: ConfigValue
  choices?: ConfigValue[]
  help?: string
  onChange: (value: ConfigValue) => void
}) {
  if (choices) {
    return (
      <div className="flex flex-col gap-1">
        <div className="flex items-center justify-between gap-2">
          <Label className="text-xs text-white/60">{label}</Label>
          <select
            value={String(value)}
            onChange={(event) => onChange(event.target.value)}
            className="h-8 shrink-0 rounded-md border border-white/20 bg-background px-2 text-sm text-white"
          >
            {choices.map((choice) => (
              <option key={String(choice)} value={String(choice)}>
                {String(choice)}
              </option>
            ))}
          </select>
        </div>
        {help ? <p className="text-xs leading-relaxed text-muted-foreground">{help}</p> : null}
      </div>
    )
  }
  if (typeof value === "boolean") {
    return (
      <div className="flex items-center justify-between">
        <Label className="text-xs text-white/60">{label}</Label>
        <Switch checked={value} onCheckedChange={onChange} />
      </div>
    )
  }
  if (typeof value === "number") {
    return (
      <div className="flex items-center justify-between gap-2">
        <Label className="text-xs text-white/60">{label}</Label>
        <Input type="number" value={value} onChange={(event) => onChange(Number(event.target.value))} className="h-7 w-24" />
      </div>
    )
  }
  return (
    <div className="flex items-center justify-between gap-2">
      <Label className="text-xs text-white/60">{label}</Label>
      <Input value={value} onChange={(event) => onChange(event.target.value)} className="h-7 w-32" />
    </div>
  )
}

export default function StudioView({
  planLabel,
  charLimit,
  onChanged,
}: {
  planLabel: string
  charLimit: number
  onChanged?: () => void
}) {
  const [source, setSource] = useState(initialSource)
  const [output, setOutput] = useState("")
  const [stepOverrides, setStepOverrides] = useState<StepOverridesState>(defaultStepOverrides)
  const [compilerOptions, setCompilerOptions] = useState<BiasCompilerOptions>({ securityLevel: "Balanced" })
  const [showOptions, setShowOptions] = useState(false)
  const [logs, setLogs] = useState<BiasLog[]>([])
  const [activeJob, setActiveJob] = useState<ActiveJob>("idle")
  const [copied, setCopied] = useState(false)
  const [lastObfuscation, setLastObfuscation] = useState<LastObfuscation | null>(null)
  const workerRef = useRef<Worker | null>(null)
  const requestIdRef = useRef(0)
  const abortRef = useRef<AbortController | null>(null)
  const autoShareLoadedRef = useRef(false)
  const pendingWorkerRejectsRef = useRef(new Set<(error: Error) => void>())

  function rejectPendingWorkerRequests(message: string) {
    for (const reject of pendingWorkerRejectsRef.current) {
      reject(new Error(message))
    }
    pendingWorkerRejectsRef.current.clear()
  }

  function setupWorker(worker: Worker) {
    worker.addEventListener("error", (event: Event) => {
      const errorEvent = event as ErrorEvent
      const detail = formatWorkerError(errorEvent)
      console.error("Bias worker error event:", event)
      console.error("Bias worker detail:", detail)
      rejectPendingWorkerRequests(detail)
      setActiveJob("idle")
      setLogs((current) => [...current, { level: "error", message: detail }])
      toast.error("Worker error")
      workerRef.current?.terminate()
      workerRef.current = null
    })

    worker.addEventListener("messageerror", (event) => {
      console.error("Bias worker message error:", event)
      rejectPendingWorkerRequests("Worker message decode failed.")
      setActiveJob("idle")
      setLogs((current) => [...current, { level: "error", message: "Worker message decode failed." }])
      toast.error("Worker message error")
      workerRef.current?.terminate()
      workerRef.current = null
    })
  }

  function createWorker() {
    if (window.location.protocol === "file:") {
      return null
    }
    const worker = new Worker(new URL("../../worker/bias.worker.ts", import.meta.url), {
      type: "module",
    })
    workerRef.current = worker
    setupWorker(worker)
    return worker
  }

  function stopCurrentJob() {
    if (activeJob === "idle") {
      return
    }
    abortRef.current?.abort()
    abortRef.current = null
    rejectPendingWorkerRequests("Execution stopped by user.")
    workerRef.current?.terminate()
    workerRef.current = null
    createWorker()
    setActiveJob("idle")
    setLogs((current) => [...current, { level: "warn", message: "Execution stopped by user." }])
    toast("Execution stopped")
  }

  useEffect(() => {
    createWorker()
    return () => {
      workerRef.current?.terminate()
      workerRef.current = null
    }
  }, [])

  const canExport = output.trim().length > 0
  const isBusy = activeJob !== "idle"
  const isObfuscating = activeJob === "obfuscate"
  const isRunningInput = activeJob === "run-input"
  const isRunningOutput = activeJob === "run-output"
  const isOverLimit = source.length > charLimit

  function setStepEnabled(name: string, enabled: boolean) {
    setStepOverrides((prev) => ({ ...prev, [name]: { ...prev[name], enabled } }))
  }

  function setStepOption(name: string, key: string, value: ConfigValue) {
    setStepOverrides((prev) => ({ ...prev, [name]: { ...prev[name], [key]: value } }))
  }

  async function sendWorkerRequest(request: WorkerRequest, timeoutMs = WORKER_TIMEOUT_MS): Promise<BiasResult> {
    try {
      let worker = workerRef.current
      if (window.location.protocol === "file:") {
        return { ok: false, error: "Worker cannot run from file://. Serve the app over http:// or https://.", logs: [] }
      }
      if (!worker) {
        worker = createWorker()
      }
      return new Promise<BiasResult>((resolve, reject) => {
        let settled = false
        const settle = (callback: () => void) => {
          if (settled) {
            return
          }
          settled = true
          window.clearTimeout(timeout)
          worker?.removeEventListener("message", listener)
          pendingWorkerRejectsRef.current.delete(rejectRequest)
          callback()
        }
        const rejectRequest = (error: Error) => settle(() => reject(error))
        const timeout = window.setTimeout(() => {
          rejectRequest(new Error(`Worker timed out after ${timeoutMs / 1000}s before returning a result.`))
        }, timeoutMs)

        const listener = (event: MessageEvent<WorkerResponse>) => {
          const response = event.data
          if (response.id !== request.id) {
            return
          }
          if (response.type === "log") {
            setLogs((current) => [...current, response.log])
            return
          }
          if (response.type !== "result") {
            return
          }
          settle(() => resolve(response.result))
        }
        pendingWorkerRejectsRef.current.add(rejectRequest)
        worker?.addEventListener("message", listener)
        worker?.postMessage(request)
      }).catch((error): BiasResult => {
        return { ok: false, error: error instanceof Error ? error.message : String(error), logs: [] }
      })
    } catch (error) {
      return { ok: false, error: error instanceof Error ? error.message : String(error), logs: [] }
    }
  }

  async function obfuscate(override?: {
    sharedOutputHash?: string | null
    options?: { source: string; seed: number; minify: boolean; stepOverrides: BiasStepOverrides; compilerOptions: BiasCompilerOptions }
  }) {
    if (isBusy && !override) {
      return
    }
    if (isOverLimit) {
      setLogs([
        { level: "error", message: `Script exceeds the ${charLimit.toLocaleString()} character limit for your ${planLabel} plan.` },
      ])
      toast.error("Script is over the character limit")
      return
    }
    setActiveJob("obfuscate")
    try {
      setLogs([])
      const options = override?.options ?? {
        source,
        seed: createSeed(),
        minify: true,
        stepOverrides,
        compilerOptions,
      }
      if (!supabase) {
        setOutput("")
        setLogs([{ level: "error", message: "Supabase is not configured on this deployment." }])
        toast.error("Obfuscation failed")
        return
      }
      const { data: sessionData } = await supabase.auth.getSession()
      const accessToken = sessionData.session?.access_token
      if (!accessToken) {
        setOutput("")
        setLogs([{ level: "error", message: "Your session expired. Please log in again and retry." }])
        toast.error("Obfuscation failed")
        return
      }
      const abortController = new AbortController()
      abortRef.current = abortController
      const result = await obfuscateViaApi({
        source: options.source,
        seed: options.seed,
        minify: options.minify,
        stepOverrides: options.stepOverrides,
        compilerOptions: options.compilerOptions,
        accessToken,
        signal: abortController.signal,
      })
      abortRef.current = null
      if (abortController.signal.aborted) {
        // stopCurrentJob already handled the UI.
        return
      }
      setLogs(result.logs)
      if (result.ok) {
        const outputHash = await sha256Hex(result.output)
        setLastObfuscation({
          source: options.source,
          seed: options.seed,
          minify: options.minify,
          stepOverrides: options.stepOverrides,
          compilerOptions: options.compilerOptions,
          outputHash,
        })
        setOutput(result.output)
        if (typeof override?.sharedOutputHash === "string") {
          if (outputHash !== override.sharedOutputHash) {
            setOutput("")
            setLogs((current) => [
              ...current,
              {
                level: "error",
                message:
                  "This shared link was generated using an older version of Bias and no longer produces the intended obfuscated result.",
              },
            ])
            toast.error("Shared link hash mismatch")
            return
          }
          toast.success("Shared link loaded")
          return
        }
        toast.success("Obfuscation complete")
        return
      }
      setLastObfuscation({
        source: options.source,
        seed: options.seed,
        minify: options.minify,
        stepOverrides: options.stepOverrides,
        compilerOptions: options.compilerOptions,
        outputHash: null,
      })
      setOutput("")
      setLogs([...result.logs, { level: "error", message: result.error }])
      toast.error("Obfuscation failed")
    } catch (error) {
      const message = error instanceof Error ? error.message : String(error)
      setOutput("")
      setLogs((current) => [...current, { level: "error", message }])
      toast.error("Obfuscation failed")
    } finally {
      setActiveJob("idle")
      // The server records usage for every attempt that reaches the API, so
      // refresh the dashboard counts (header + Overview) after each one.
      onChanged?.()
    }
  }

  async function shareLink() {
    if (!lastObfuscation) {
      return
    }
    const payload: SharePayload = {
      version: 2,
      source: lastObfuscation.source,
      seed: lastObfuscation.seed,
      minify: lastObfuscation.minify,
      stepOverrides: lastObfuscation.stepOverrides,
      compilerOptions: lastObfuscation.compilerOptions,
      // The obfuscator reseeds with os.clock() (EncryptStrings), so output is
      // intentionally non-reproducible — don't embed an output hash to verify.
      outputHash: null,
    }
    try {
      const response = await fetch(`${PASTEFY_API_URL}/paste`, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
        },
        body: JSON.stringify({
          title: "Bias obfuscation share",
          content: JSON.stringify(payload),
          visibility: "UNLISTED",
          encrypted: false,
        }),
      })
      if (!response.ok) {
        throw new Error(`Pastefy returned ${response.status}`)
      }
      const data = (await response.json()) as { paste?: { id?: string } }
      const id = data.paste?.id
      if (!id) {
        throw new Error("Pastefy did not return a paste id")
      }
      const shareUrl = new URL(window.location.href)
      shareUrl.searchParams.delete("share")
      shareUrl.searchParams.set("paste", id)
      await navigator.clipboard.writeText(shareUrl.toString())
      toast.success("Share link copied")
    } catch (error) {
      const message = error instanceof Error ? error.message : String(error)
      toast.error(`Sharing failed: ${message}`)
    }
  }

  async function runScript(kind: "input" | "output") {
    if (isBusy) {
      return
    }
    const script = kind === "input" ? source : output
    if (!script.trim()) {
      setLogs([{ level: "warn", message: `No ${kind} script to run.` }])
      return
    }
    setActiveJob(kind === "input" ? "run-input" : "run-output")
    setLogs([])
    const id = ++requestIdRef.current
    const request: WorkerRequest = {
      id,
      action: "runScript",
      source: script,
      filename: kind === "input" ? "browser-input.lua" : "browser-output.lua",
    }
    const result = await sendWorkerRequest(request, RUN_TIMEOUT_MS)
    setActiveJob("idle")
    if (result.ok) {
      setLogs((current) => {
        if (current.length > 0) {
          return current
        }
        if (result.logs.length > 0) {
          return result.logs
        }
        return [{ level: "info", message: "Script finished without output." }]
      })
      toast.success("Script execution complete")
      return
    }
    setLogs([...result.logs, { level: "error", message: result.error }])
    toast.error("Script execution failed")
  }

  async function copyOutput() {
    if (!canExport) {
      return
    }
    await navigator.clipboard.writeText(output)
    setCopied(true)
    window.setTimeout(() => setCopied(false), 1200)
  }

  useEffect(() => {
    if (autoShareLoadedRef.current || isBusy) {
      return
    }
    const params = new URL(window.location.href).searchParams
    const encoded = params.get("share")
    const pasteId = params.get("paste")
    if (!encoded && !pasteId) {
      return
    }
    const timeout = window.setTimeout(() => {
      void (async () => {
        autoShareLoadedRef.current = true
        let payload: SharePayload | null = null
        try {
          if (pasteId) {
            // Pastefy's public raw_url (/paste/{id}/raw is not served by the API).
            // Cap the body while streaming so a malicious paste can't make us
            // download/parse a multi-megabyte payload.
            payload = JSON.parse(
              await fetchTextLimited(
                `https://pastefy.app/${encodeURIComponent(pasteId)}/raw`,
                SHARED_PAYLOAD_MAX_CHARS,
              ),
            ) as SharePayload
          } else {
            payload = JSON.parse(decodeBase64Url(encoded!)) as SharePayload
          }
        } catch {
          setLogs([{ level: "error", message: "Invalid shared link payload." }])
          toast.error("Invalid shared link")
          return
        }
        if (
          payload.version !== 2 ||
          typeof payload.source !== "string" ||
          typeof payload.seed !== "number" ||
          typeof payload.minify !== "boolean" ||
          typeof payload.stepOverrides !== "object" ||
          (payload.compilerOptions !== undefined && typeof payload.compilerOptions !== "object") ||
          (typeof payload.outputHash !== "string" && payload.outputHash !== null) ||
          // The server hard-caps scripts at SERVER_MAX_SCRIPT_CHARS; reject
          // anything bigger client-side so we never hand it to the API.
          payload.source.length > SERVER_MAX_SCRIPT_CHARS
        ) {
          setLogs([{ level: "error", message: "Invalid shared link payload." }])
          toast.error("Invalid shared link")
          return
        }
        setSource(payload.source)
        setStepOverrides(payload.stepOverrides as StepOverridesState)
        const sharedCompilerOptions: BiasCompilerOptions = {
          securityLevel: payload.compilerOptions?.securityLevel === "Fast" || payload.compilerOptions?.securityLevel === "Maximum"
            ? payload.compilerOptions.securityLevel
            : "Balanced",
        }
        setCompilerOptions(sharedCompilerOptions)
        void obfuscate({
          sharedOutputHash: payload.outputHash,
          options: {
            source: payload.source,
            seed: payload.seed,
            minify: payload.minify,
            stepOverrides: payload.stepOverrides,
            compilerOptions: sharedCompilerOptions,
          },
        })
      })()
    }, 0)
    return () => window.clearTimeout(timeout)
  }, [isBusy])

  return (
    <TooltipProvider>
      <div className="flex h-full min-h-0 flex-col gap-3 p-4">
        <section className="flex flex-wrap items-center gap-3 border-b border-white/10 pb-3">
          <Button
            variant="outline"
            size="sm"
            onClick={() => setShowOptions((value) => !value)}
            aria-expanded={showOptions}
            className={cn("border-white/20", showOptions && "bg-white/10 text-white")}
          >
            <SlidersHorizontal className="size-4" />
            Options
            <ChevronDown className={cn("size-4 transition-transform", showOptions && "rotate-180")} />
          </Button>
          {showOptions ? (
            <Button
              variant="ghost"
              size="sm"
              className="text-white/60 hover:text-white"
              onClick={() => {
                setStepOverrides(defaultStepOverrides())
                setCompilerOptions({ securityLevel: "Balanced" })
              }}
            >
              <RotateCcw />
              Reset
            </Button>
          ) : null}
          <div className="ml-auto" />
          <Button
            onClick={isObfuscating ? stopCurrentJob : () => void obfuscate()}
            disabled={(isBusy && !isObfuscating) || isOverLimit}
            className="min-w-32"
          >
            {isObfuscating ? <Loader2 className="animate-spin" /> : <Play />}
            {isObfuscating ? "Stop" : "Obfuscate"}
          </Button>
        </section>

        {showOptions ? (
          <div
            className="fixed inset-0 z-50 flex items-center justify-center bg-black/70 p-4 backdrop-blur-sm"
            role="dialog"
            aria-modal="true"
            aria-label="Obfuscation options"
            onMouseDown={(event) => {
              if (event.target === event.currentTarget) setShowOptions(false)
            }}
          >
          <section className="w-full max-w-md overflow-hidden rounded-md border border-white/10 bg-card shadow-2xl shadow-black/60">
            <div className="flex items-center justify-between border-b border-white/10 bg-background px-4 py-2">
              <div className="flex items-center gap-2 text-sm font-medium text-white/90">
                <Lock className="size-4" />
                Obfuscation Options
              </div>
              <Button variant="ghost" size="icon-xs" onClick={() => setShowOptions(false)} aria-label="Close options">
                <X />
              </Button>
            </div>
            <div className="max-h-[420px] divide-y divide-white/5 overflow-y-auto">
              <div className="flex items-start justify-between gap-4 px-4 py-3">
                <div className="min-w-0">
                  <Label htmlFor="security-level" className="text-sm font-medium text-white/90">
                    Security Level
                  </Label>
                  <p className="mt-0.5 text-xs leading-relaxed text-muted-foreground">
                    Fast minimizes overhead, Balanced is the default, and Maximum increases VM hardening and output size.
                  </p>
                </div>
                <select
                  id="security-level"
                  value={compilerOptions.securityLevel}
                  onChange={(event) => setCompilerOptions((current) => ({ ...current, securityLevel: event.target.value as BiasCompilerOptions["securityLevel"] }))}
                  className="h-8 shrink-0 rounded-md border border-white/20 bg-background px-2 text-sm text-white"
                >
                  <option value="Fast">Fast</option>
                  <option value="Balanced">Balanced</option>
                  <option value="Maximum">Maximum</option>
                </select>
              </div>
              {CONFIGURABLE_STEPS.map((step) => {
                const state = stepOverrides[step.name]
                const enabled = state?.enabled ?? step.enabled
                return (
                  <div
                    key={step.name}
                    className="flex flex-col gap-3 px-4 py-3 sm:flex-row sm:items-start sm:justify-between"
                  >
                    <div className="min-w-0 sm:pr-4">
                      <Label htmlFor={`step-${step.name}`} className="text-sm font-medium text-white/90">
                        {step.name}
                      </Label>
                      {STEP_DESCRIPTIONS[step.name] ? (
                        <p className="mt-0.5 max-w-md text-xs leading-relaxed text-muted-foreground">
                          {STEP_DESCRIPTIONS[step.name]}
                        </p>
                      ) : null}
                      {enabled && step.options.length > 0 ? (
                        <div className="mt-3 space-y-2.5">
                          {step.options.map((option) => (
                            <SubOptionControl
                              key={option.key}
                              label={option.key}
                              value={state?.[option.key] ?? option.value}
                              choices={optionChoices(step.name, option.key)}
                              help={optionChoiceHelp(step.name, option.key, state?.[option.key] ?? option.value)}
                              onChange={(value) => setStepOption(step.name, option.key, value)}
                            />
                          ))}
                        </div>
                      ) : null}
                    </div>
                    <Switch
                      id={`step-${step.name}`}
                      checked={enabled}
                      onCheckedChange={(value) => setStepEnabled(step.name, value)}
                      className="shrink-0"
                    />
                  </div>
                )
              })}
            </div>
          </section>
          </div>
        ) : null}

        {isOverLimit ? (
          <div className="flex items-start gap-2 rounded-md border border-amber-300 bg-amber-50 px-3 py-2 text-xs leading-snug text-amber-900 dark:border-amber-500/40 dark:bg-amber-500/10 dark:text-amber-200">
            <TriangleAlert className="mt-0.5 size-3.5 shrink-0" aria-hidden="true" />
            <p>
              Your {planLabel} plan allows {charLimit.toLocaleString()} characters per script. This script is over the
              limit.
            </p>
          </div>
        ) : null}

        <div className="grid min-h-0 flex-1 gap-3 xl:grid-cols-[minmax(0,1fr)_minmax(0,1fr)_300px]">
          <div className="flex min-h-0 min-w-0 flex-col overflow-hidden rounded-md border bg-card">
            <div className="flex items-center justify-between border-b px-3 py-2 text-xs text-muted-foreground">
              <span className="font-medium text-white/70">Script</span>
              <span>
                {source.length.toLocaleString()} / {charLimit.toLocaleString()}
              </span>
            </div>
            <CodeEditor
              label="Lua input"
              value={source}
              onChange={setSource}
              highlight={source.length <= NO_HIGHLIGHT_LIMIT}
              className="min-h-[320px] flex-1"
              actionButton={{
                label: isRunningInput ? "Stop" : "Run",
                icon: isRunningInput ? <Square /> : <Play />,
                onClick: isRunningInput ? stopCurrentJob : () => runScript("input"),
                disabled: (isBusy && !isRunningInput) || isOverLimit,
              }}
            />
          </div>
          <div className="flex min-h-0 min-w-0 flex-col overflow-hidden rounded-md border bg-card">
            <div className="flex items-center justify-between border-b px-3 py-2 text-xs text-muted-foreground">
              <span className="font-medium text-white/70">Output</span>
              <div className="flex items-center gap-1">
                <Tooltip>
                  <TooltipTrigger asChild>
                    <Button variant="outline" size="icon-xs" onClick={copyOutput} disabled={!canExport} aria-label="Copy output">
                      {copied ? <Check /> : <Copy />}
                    </Button>
                  </TooltipTrigger>
                  <TooltipContent>Copy output</TooltipContent>
                </Tooltip>
                <Tooltip>
                  <TooltipTrigger asChild>
                    <Button variant="outline" size="icon-xs" onClick={() => downloadLua(output)} disabled={!canExport} aria-label="Download output">
                      <Download />
                    </Button>
                  </TooltipTrigger>
                  <TooltipContent>Download output</TooltipContent>
                </Tooltip>
                <Tooltip>
                  <TooltipTrigger asChild>
                    <Button variant="outline" size="icon-xs" onClick={shareLink} disabled={!lastObfuscation} aria-label="Share link">
                      <Share2 />
                    </Button>
                  </TooltipTrigger>
                  <TooltipContent>Share link</TooltipContent>
                </Tooltip>
              </div>
            </div>
            <CodeEditor
              label="Obfuscated output"
              value={output}
              readOnly
              className="min-h-[320px] flex-1"
              actionButton={{
                label: isRunningOutput ? "Stop" : "Run",
                icon: isRunningOutput ? <Square /> : <Play />,
                onClick: isRunningOutput ? stopCurrentJob : () => runScript("output"),
                disabled: isBusy && !isRunningOutput,
              }}
            />
          </div>
          <aside className="flex min-h-0 min-w-0 flex-col overflow-hidden rounded-md border bg-card">
            <div className="px-3 py-2 text-xs font-medium text-muted-foreground">Logs</div>
            <Separator />
            <ScrollArea className="min-h-0 flex-1">
              <div className="space-y-2 p-3 text-xs">
                {logs.length === 0 ? (
                  <p className="text-muted-foreground">No logs yet.</p>
                ) : (
                  logs.map((log, index) => (
                    <div key={`${log.level}-${index}`} className="rounded-md border bg-background px-2 py-1.5">
                      <span className="font-medium uppercase text-muted-foreground">{log.level}</span>{" "}
                      <span className={log.level === "error" ? "text-destructive" : ""}>{log.message}</span>
                    </div>
                  ))
                )}
              </div>
            </ScrollArea>
          </aside>
        </div>
      </div>
    </TooltipProvider>
  )
}
