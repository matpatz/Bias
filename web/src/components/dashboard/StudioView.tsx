import { useEffect, useRef, useState } from "react"
import { Check, Copy, Download, Loader2, Play, RotateCcw, Share2, Square, TriangleAlert } from "lucide-react"
import { toast } from "sonner"

import { CodeEditor } from "@/components/CodeEditor"
import { Button } from "@/components/ui/button"
import { Input } from "@/components/ui/input"
import { Label } from "@/components/ui/label"
import { ScrollArea } from "@/components/ui/scroll-area"
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select"
import { Separator } from "@/components/ui/separator"
import { Switch } from "@/components/ui/switch"
import { Tooltip, TooltipContent, TooltipProvider, TooltipTrigger } from "@/components/ui/tooltip"
import {
  LUA_VERSIONS,
  PRESETS,
  type BiasLog,
  type BiasResult,
  type LuaVersion,
  type PresetName,
  type WorkerRequest,
  type WorkerResponse,
} from "@/lib/biasTypes"

const initialSource = `local message = "Hello, World!"
print(message)
`
const WORKER_TIMEOUT_MS = 90_000

type ActiveJob = "idle" | "obfuscate" | "run-input" | "run-output"
type SharePayload = {
  version: 1
  source: string
  preset: PresetName
  luaVersion: LuaVersion
  prettyPrint: boolean
  seed: number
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

function encodeBase64Url(input: string): string {
  const bytes = new TextEncoder().encode(input)
  let binary = ""
  for (const byte of bytes) {
    binary += String.fromCharCode(byte)
  }
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/g, "")
}

function decodeBase64Url(input: string): string {
  const normalized = input.replace(/-/g, "+").replace(/_/g, "/")
  const padding = "=".repeat((4 - (normalized.length % 4)) % 4)
  const binary = atob(normalized + padding)
  const bytes = Uint8Array.from(binary, (char) => char.charCodeAt(0))
  return new TextDecoder().decode(bytes)
}

function fallbackHash(input: string): string {
  // FNV-1a 32-bit fallback for environments where SubtleCrypto is unavailable.
  let hash = 0x811c9dc5
  for (let i = 0; i < input.length; i += 1) {
    hash ^= input.charCodeAt(i)
    hash = Math.imul(hash, 0x01000193)
  }
  return `fnv1a32:${(hash >>> 0).toString(16).padStart(8, "0")}`
}

async function sha256Hex(input: string): Promise<string> {
  if (!crypto.subtle) {
    return fallbackHash(input)
  }
  const bytes = new TextEncoder().encode(input)
  const digest = await crypto.subtle.digest("SHA-256", bytes)
  return Array.from(new Uint8Array(digest), (byte) => byte.toString(16).padStart(2, "0")).join("")
}

export default function StudioView({ planLabel, charLimit }: { planLabel: string; charLimit: number }) {
  const [source, setSource] = useState(initialSource)
  const [output, setOutput] = useState("")
  const [preset, setPreset] = useState<PresetName>("Medium")
  const [luaVersion, setLuaVersion] = useState<LuaVersion>("Lua51")
  const [prettyPrint, setPrettyPrint] = useState(false)
  const [seed, setSeed] = useState(createSeed)
  const [logs, setLogs] = useState<BiasLog[]>([])
  const [activeJob, setActiveJob] = useState<ActiveJob>("idle")
  const [copied, setCopied] = useState(false)
  const [lastObfuscation, setLastObfuscation] = useState<LastObfuscation | null>(null)
  const workerRef = useRef<Worker | null>(null)
  const requestIdRef = useRef(0)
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

  async function sendWorkerRequest(request: WorkerRequest): Promise<BiasResult> {
    try {
      let worker = workerRef.current
      if (window.location.protocol === "file:") {
        return {
          ok: false,
          error:
            "Worker cannot run from file://. Serve the app over http:// or https://.",
          logs: [],
        }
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
          rejectRequest(new Error("Worker timed out before returning a result."))
        }, WORKER_TIMEOUT_MS)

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
        return {
          ok: false,
          error: error instanceof Error ? error.message : String(error),
          logs: [],
        }
      })
    } catch (error) {
      return {
        ok: false,
        error: error instanceof Error ? error.message : String(error),
        logs: [],
      }
    }
  }

  async function obfuscate(override?: {
    sharedOutputHash?: string | null
    options?: {
      source: string
      preset: PresetName
      luaVersion: LuaVersion
      prettyPrint: boolean
      seed: number
    }
  }) {
    if (isBusy && !override) {
      return
    }
    setActiveJob("obfuscate")
    try {
      setLogs([])
      const id = ++requestIdRef.current
      const options = override?.options ?? { source, preset, luaVersion, prettyPrint, seed }
      const request: WorkerRequest = {
        id,
        action: "obfuscate",
        options: {
          source: options.source,
          filename: "browser-input.lua",
          preset: options.preset,
          luaVersion: options.luaVersion,
          prettyPrint: options.prettyPrint,
          seed: options.seed,
        },
      }
      const result = await sendWorkerRequest(request)
      setLogs(result.logs)
      if (result.ok) {
        const outputHash = await sha256Hex(result.output)
        setLastObfuscation({
          source: options.source,
          preset: options.preset,
          luaVersion: options.luaVersion,
          prettyPrint: options.prettyPrint,
          seed: options.seed,
          outputHash,
        })
        setOutput(result.output)
        setSeed(createSeed())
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
        preset: options.preset,
        luaVersion: options.luaVersion,
        prettyPrint: options.prettyPrint,
        seed: options.seed,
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
    }
  }

  async function shareLink() {
    if (!lastObfuscation) {
      return
    }
    const payload: SharePayload = {
      version: 1,
      source: lastObfuscation.source,
      preset: lastObfuscation.preset,
      luaVersion: lastObfuscation.luaVersion,
      prettyPrint: lastObfuscation.prettyPrint,
      seed: lastObfuscation.seed,
      outputHash: lastObfuscation.outputHash,
    }
    const encoded = encodeBase64Url(JSON.stringify(payload))
    const shareUrl = new URL(window.location.href)
    shareUrl.searchParams.set("share", encoded)
    window.history.replaceState({}, "", shareUrl)
    await navigator.clipboard.writeText(shareUrl.toString())
    toast.success("Share link copied")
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
    const result = await sendWorkerRequest(request)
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
    const encoded = new URL(window.location.href).searchParams.get("share")
    if (!encoded) {
      return
    }
    const timeout = window.setTimeout(() => {
      autoShareLoadedRef.current = true
      let payload: SharePayload | null = null
      try {
        payload = JSON.parse(decodeBase64Url(encoded)) as SharePayload
      } catch {
        setLogs([{ level: "error", message: "Invalid shared link payload." }])
        toast.error("Invalid shared link")
        return
      }
      if (
        payload.version !== 1 ||
        !PRESETS.includes(payload.preset) ||
        !LUA_VERSIONS.includes(payload.luaVersion) ||
        typeof payload.source !== "string" ||
        typeof payload.prettyPrint !== "boolean" ||
        typeof payload.seed !== "number" ||
        (typeof payload.outputHash !== "string" && payload.outputHash !== null)
      ) {
        setLogs([{ level: "error", message: "Invalid shared link payload." }])
        toast.error("Invalid shared link")
        return
      }
      setSource(payload.source)
      setPreset(payload.preset)
      setLuaVersion(payload.luaVersion)
      setPrettyPrint(payload.prettyPrint)
      setSeed(Math.max(1, Math.floor(payload.seed)))
      void obfuscate({
        sharedOutputHash: payload.outputHash,
        options: {
          source: payload.source,
          preset: payload.preset,
          luaVersion: payload.luaVersion,
          prettyPrint: payload.prettyPrint,
          seed: payload.seed,
        },
      })
    }, 0)
    return () => window.clearTimeout(timeout)
  }, [isBusy])

  return (
    <TooltipProvider>
      <div className="flex h-full min-h-0 flex-col gap-3 p-4">
        <section className="flex flex-wrap items-end gap-3 border-b border-white/10 pb-3">
          <div className="space-y-1.5">
            <Label>Preset</Label>
            <Select value={preset} onValueChange={(value) => setPreset(value as PresetName)}>
              <SelectTrigger disabled={isBusy} className="w-40">
                <SelectValue />
              </SelectTrigger>
              <SelectContent>
                {PRESETS.map((item) => (
                  <SelectItem key={item} value={item}>
                    {item}
                  </SelectItem>
                ))}
              </SelectContent>
            </Select>
          </div>
          <div className="space-y-1.5">
            <Label>Lua Version</Label>
            <Select value={luaVersion} onValueChange={(value) => setLuaVersion(value as LuaVersion)}>
              <SelectTrigger disabled={isBusy} className="w-40">
                <SelectValue />
              </SelectTrigger>
              <SelectContent>
                {LUA_VERSIONS.map((item) => (
                  <SelectItem key={item} value={item}>
                    {item}
                  </SelectItem>
                ))}
              </SelectContent>
            </Select>
          </div>
          <div className="flex h-10 items-center gap-2 rounded-md border bg-card px-3">
            <Switch checked={prettyPrint} onCheckedChange={setPrettyPrint} id="pretty-print" disabled={isBusy} />
            <Label htmlFor="pretty-print" className="text-sm">
              Pretty print
            </Label>
          </div>
          <div className="space-y-1.5">
            <Label htmlFor="seed">Seed</Label>
            <div className="flex gap-2">
              <Input
                id="seed"
                type="number"
                min={1}
                value={seed}
                disabled={isBusy}
                onChange={(event) => setSeed(Math.max(1, Number(event.target.value) || 1))}
                className="w-36"
              />
              <Tooltip>
                <TooltipTrigger asChild>
                  <Button variant="outline" size="icon" onClick={() => setSeed(createSeed())} disabled={isBusy} aria-label="Generate seed">
                    <RotateCcw />
                  </Button>
                </TooltipTrigger>
                <TooltipContent>Generate seed</TooltipContent>
              </Tooltip>
            </div>
          </div>
          <div className="ml-auto flex items-center gap-2">
            <Button onClick={isObfuscating ? stopCurrentJob : () => void obfuscate()} disabled={isBusy && !isObfuscating} className="min-w-32">
              {isObfuscating ? <Loader2 className="animate-spin" /> : <Play />}
              {isObfuscating ? "Stop" : "Obfuscate"}
            </Button>
          </div>
        </section>

        {isOverLimit ? (
          <div className="flex items-start gap-2 rounded-md border border-amber-300 bg-amber-50 px-3 py-2 text-xs leading-snug text-amber-900 dark:border-amber-500/40 dark:bg-amber-500/10 dark:text-amber-200">
            <TriangleAlert className="mt-0.5 size-3.5 shrink-0" aria-hidden="true" />
            <p>
              Your {planLabel} plan allows {charLimit.toLocaleString()} characters per script. This script is over the
              limit.
            </p>
          </div>
        ) : null}
        {preset === "Strong" ? (
          <div className="flex items-start gap-2 rounded-md border border-amber-300 bg-amber-50 px-3 py-2 text-xs leading-snug text-amber-900 dark:border-amber-500/40 dark:bg-amber-500/10 dark:text-amber-200">
            <TriangleAlert className="mt-0.5 size-3.5 shrink-0" aria-hidden="true" />
            <p>Strong is very strict and only supports Lua 5.1. It will fail in environments such as the web playground runtime (Lua 5.4).</p>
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
              className="min-h-[320px] flex-1"
              actionButton={{
                label: isRunningInput ? "Stop" : "Run",
                icon: isRunningInput ? <Square /> : <Play />,
                onClick: isRunningInput ? stopCurrentJob : () => runScript("input"),
                disabled: isBusy && !isRunningInput,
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
