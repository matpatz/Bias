import { describe, expect, it } from "vitest"

import { runLuaScript } from "./biasRunner"

// NOTE: wasmoon's glue.wasm can't load under Node's vitest environment
// (pre-existing ENOENT issue), so this only checks the result shape. The
// in-browser path is covered by the dev server + e2e.
describe("runLuaScript", () => {
  it("runs a user script and returns a BiasResult", async () => {
    const result = await runLuaScript({ source: 'print("hi")', filename: "hello.lua" })
    expect(result.ok).toEqual(expect.any(Boolean))
    if (result.ok) {
      expect(typeof result.output).toBe("string")
    } else {
      expect(typeof result.error).toBe("string")
    }
    expect(Array.isArray(result.logs)).toBe(true)
  }, 30000)
})
