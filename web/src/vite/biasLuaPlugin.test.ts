import { describe, expect, it } from "vitest"

import { luaPathToModuleName } from "./biasLuaPlugin"

describe("luaPathToModuleName", () => {
  it.each([
    ["src/bias.lua", "bias"],
    ["src/presets.lua", "presets"],
    ["src/bias/pipeline.lua", "bias.pipeline"],
    ["src/bias/compiler/expressions/string.lua", "bias.compiler.expressions.string"],
  ])("maps %s to %s", (filePath, moduleName) => {
    expect(luaPathToModuleName(filePath)).toBe(moduleName)
  })
})
