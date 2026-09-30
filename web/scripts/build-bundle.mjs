// Builds the Bias obfuscator (Luau) into a single Lua 5.4-compatible file that
// runs inside the browser (wasmoon). Uses darklua to strip Luau syntax (types,
// continue, compound assignments, const) and bundles all modules except @lune/*.
// Then post-processes the output to fix Luau-lenient string escapes that Lua 5.4
// rejects (e.g. `\`` -> "`").
//
// Regenerate after any obfuscator source change:
//   node web/scripts/build-bundle.mjs   (from the repo root)
import { execFileSync } from "node:child_process"
import { mkdirSync, readFileSync, writeFileSync } from "node:fs"
import path from "node:path"
import { fileURLToPath, pathToFileURL } from "node:url"

const here = path.dirname(fileURLToPath(import.meta.url))
const webRoot = path.resolve(here, "..")
const repoRoot = path.resolve(webRoot, "..")

const entry = path.join(here, "web-entry.luau")
const outFile = path.join(webRoot, "src", "worker", "biasBundle.lua")

// There is one darklua config in this repo, the `.darklua.bundle.json` at the
// root that describes the bundle the standalone CLI is built from. The web
// bundle is that same bundle plus the rules that take Luau down to Lua 5.4,
// which only the wasmoon target needs, so they are added here rather than in a
// second config file that would have to repeat the shared settings.
const sharedDarkluaConfig = path.join(repoRoot, ".darklua.bundle.json")
const webRules = [
  "remove_types",
  "remove_compound_assignment",
  "remove_continue",
  "remove_if_expression",
  "convert_luau_number",
  "make_assignment_local",
  "remove_attribute",
  "remove_comments",
  "remove_spaces",
]

function writeDarkluaConfig() {
  const shared = JSON.parse(readFileSync(sharedDarkluaConfig, "utf8"))
  const configPath = path.join(repoRoot, "node_modules", ".tmp-darklua-web.json")
  mkdirSync(path.dirname(configPath), { recursive: true })
  writeFileSync(configPath, JSON.stringify({ ...shared, rules: webRules }, null, 2) + "\n", "utf8")
  return configPath
}

function findDarklua() {
  const candidates = [
    path.join(os().homedir(), ".rokit", "bin", process.platform === "win32" ? "darklua.exe" : "darklua"),
    "darklua",
  ]
  for (const candidate of candidates) {
    try {
      execFileSync(candidate, ["--version"], { stdio: "pipe" })
      return candidate
    } catch {
      // try next
    }
  }
  throw new Error("darklua not found. Install via rokit: `rokit add seaofvoices/darklua`")
}

function os() {
  return { homedir: () => process.env.USERPROFILE || process.env.HOME || "." }
}

// Convert Luau-lenient escapes to Lua 5.4-valid ones. In Luau `\x` for any x is
// allowed and equals x; Lua 5.4 only allows the standard escapes, decimal \ddd,
// Convert Luau-lenient escapes to Lua 5.4-valid ones. Luau treats `\x` for any x
// as x; Lua 5.4 only allows the standard escapes, \ddd, \xHH, \u{...}, \z, and an
// escaped newline. Walk char-by-char so runs of backslashes can't be mis-split
// (e.g. `\\` stays escaped, `\`` becomes just `` ` ``).
function fixInvalidEscapes(source) {
  const valid = new Set(["a", "b", "f", "n", "r", "t", "v", "\\", "'", '"', "x", "z", "u", "\r", "\n"])
  let out = ""
  for (let i = 0; i < source.length; i++) {
    const c = source[i]
    if (c !== "\\") {
      out += c
      continue
    }
    const next = source[i + 1]
    if (next === undefined) {
      out += c
      break
    }
    if (/[0-9]/.test(next) || valid.has(next)) {
      out += c + next
      i++
    } else {
      out += next
      i++
    }
  }
  return out
}

// Luau supports `for k, v in tbl` (generalized iteration, defaulting to pairs
// semantics for plain tables). Lua 5.4 does not, so convert those loops to use
// `pairs()` explicitly. Matches a simple table value (bare identifier, field
// access, or index) directly before `do`, so `in next, t`, `in pairs(t)`,
// `in ipairs(t)`, `in string.gmatch(t, ...)` and function-call iterators are
// left untouched.
function convertGeneralizedIteration(source) {
  return source.replace(
    /for\s+([A-Za-z_][\w\s,]*?)\s+in\s+([A-Za-z_][\w_.\[\]'" ]*?)\s+do/g,
    "for $1 in pairs($2) do",
  )
}

// Converts Luau template strings (backtick interpolation) into Lua concatenation.
// Luau: `a${x}b` == "a" .. tostring(x) .. "b". Darklua has no rule for these, so
// we transpile them ourselves. A real lexer skips strings/comments so backticks
// inside string literals (which Lua 5.4 treats as ordinary text) are left alone.
function convertTemplateStrings(source) {
  const n = source.length
  const out = []
  let i = 0

  function scanShortString(start) {
    const q = source[start]
    let j = start + 1
    while (j < n) {
      const c = source[j]
      if (c === "\\") {
        j += 2
        continue
      }
      if (c === q) return j + 1
      if (c === "\n") return j + 1
      j++
    }
    return n
  }

  function scanLongString(start) {
    let eq = 0
    let j = start + 1
    while (source[j] === "=") {
      eq++
      j++
    }
    if (source[j] !== "[") return start + 1
    const closeSeq = "]" + "=".repeat(eq) + "]"
    const k = source.indexOf(closeSeq, j + 1)
    return k === -1 ? n : k + closeSeq.length
  }

  function scanLineComment(start) {
    const j = source.indexOf("\n", start)
    return j === -1 ? n : j + 1
  }

  function scanBlockComment(start) {
    // start points at '[' after '--'
    let eq = 0
    let j = start + 1
    while (source[j] === "=") {
      eq++
      j++
    }
    if (source[j] !== "[") return start + 1
    const closeSeq = "]" + "=".repeat(eq) + "]"
    const k = source.indexOf(closeSeq, j + 1)
    return k === -1 ? n : k + closeSeq.length
  }

  // Scan a template string body starting after the opening backtick. Returns the
  // index just past the closing backtick.
  function scanTemplate(start) {
    let j = start
    while (j < n) {
      const c = source[j]
      if (c === "\\") {
        j += 2
        continue
      }
      if (c === "`") return j + 1
      if (c === "$" && source[j + 1] === "{") {
        // skip the interpolation expression, tracking braces + strings
        let depth = 1
        j += 2
        while (j < n && depth > 0) {
          const d = source[j]
          if (d === '"' || d === "'") {
            j = scanShortString(j)
            continue
          }
          if (d === "[") {
            const next = source[j + 1]
            if (next === "[" || next === "=") {
              j = scanLongString(j)
              continue
            }
          }
          if (d === "{") depth++
          else if (d === "}") depth--
          j++
        }
        continue
      }
      j++
    }
    return n
  }

  function convertTemplateBody(start, end) {
    // content from start..end-1 is the raw template body (without backticks)
    const body = source.slice(start, end)
    const parts = []
    let literal = ""
    let k = 0
    const pushLiteral = () => {
      if (literal.length > 0) {
        parts.push({ type: "lit", value: literal })
        literal = ""
      }
    }
    while (k < body.length) {
      const c = body[k]
      if (c === "\\") {
        // Interpret Luau template escapes into Lua string content.
        const e = body[k + 1]
        if (e === "`" || e === "{" || e === "}") {
          literal += e // template-only escapes: just the char
        } else if (e && /[abfnrtv\\'"xzu0-9]/.test(e)) {
          literal += e // keep valid Lua escape (backslash + e)
        } else if (e !== undefined) {
          literal += e // luau-lenient: drop the backslash
        }
        k += 2
        continue
      }
      if (c === "$" && body[k + 1] === "{") {
        // find matching close brace in the raw body
        let depth = 1
        let m = k + 2
        while (m < body.length && depth > 0) {
          const d = body[m]
          if (d === '"' || d === "'") {
            const q = d
            m++
            while (m < body.length) {
              if (body[m] === "\\") {
                m += 2
                continue
              }
              if (body[m] === q) {
                m++
                break
              }
              m++
            }
            continue
          }
          if (d === "{") depth++
          else if (d === "}") depth--
          m++
        }
        const expr = body.slice(k + 2, m - 1)
        pushLiteral()
        parts.push({ type: "expr", value: expr })
        k = m
        continue
      }
      literal += c
      k++
    }
    pushLiteral()
    return parts
  }

  function escapeLiteral(text) {
    return text.replace(/"/g, '\\"')
  }

  while (i < n) {
    const c = source[i]
    if (c === '"' || c === "'") {
      out.push(source.slice(i, scanShortString(i)))
      i = scanShortString(i)
      continue
    }
    if (c === "[") {
      const next = source[i + 1]
      if (next === "[" || next === "=") {
        out.push(source.slice(i, scanLongString(i)))
        i = scanLongString(i)
        continue
      }
    }
    if (c === "-" && source[i + 1] === "-") {
      const after = source[i + 2]
      if (after === "[") {
        out.push(source.slice(i, scanBlockComment(i + 2)))
        i = scanBlockComment(i + 2)
      } else {
        out.push(source.slice(i, scanLineComment(i)))
        i = scanLineComment(i)
      }
      continue
    }
    if (c === "`") {
      const end = scanTemplate(i + 1)
      const parts = convertTemplateBody(i + 1, end - 1)
      let built = ""
      let first = true
      for (const part of parts) {
        if (part.type === "lit") {
          const lit = '"' + escapeLiteral(part.value) + '"'
          if (first) {
            built = lit
            first = false
          } else {
            built += " .. " + lit
          }
        } else {
          const piece = "(tostring(" + part.value + "))"
          if (first) {
            built = piece
            first = false
          } else {
            built += " .. " + piece
          }
        }
      }
      if (built === "") built = '""'
      out.push(built)
      i = end
      continue
    }
    out.push(c)
    i++
  }
  return out.join("")
}

function main() {
  const darklua = findDarklua()
  const darkluaConfig = writeDarkluaConfig()
  // node_modules lives at the repo root, next to the package that owns it.
  const tmp = path.join(repoRoot, "node_modules", ".tmp-bundle.lua")
  mkdirSync(path.dirname(tmp), { recursive: true })

  console.log(`Bundling ${path.relative(repoRoot, entry)} -> ${path.relative(webRoot, outFile)}`)
  execFileSync(darklua, ["process", "-c", darkluaConfig, entry, tmp], { stdio: "inherit" })

  const bundle = readFileSync(tmp, "utf8")
  // Template strings first (they use Luau-only escapes like \` and \{ that the
  // escape fixer would otherwise mangle), then generalized iteration, then fix
  // remaining invalid escapes.
  const fixed = fixInvalidEscapes(convertTemplateStrings(convertGeneralizedIteration(bundle)))
  mkdirSync(path.dirname(outFile), { recursive: true })
  writeFileSync(outFile, fixed, "utf8")

  const sizeKb = (Buffer.byteLength(fixed, "utf8") / 1024).toFixed(1)
  console.log(`Wrote ${outFile} (${sizeKb} KB)`)
}

export { convertTemplateStrings, fixInvalidEscapes, convertGeneralizedIteration }

if (process.argv[1] && pathToFileURL(process.argv[1]).href === import.meta.url) {
  main()
}
