import { describe, expect, it } from "vitest"

import { DEFAULT_VM_MODE, VM_MODES, optionChoiceHelp, optionChoices } from "./biasConfig"

describe("VM modes", () => {
  it("reads the modes the engine ships", () => {
    expect(VM_MODES.map((mode) => mode.name)).toEqual(["Bastion", "Fox"])
    // The default is data: whatever Config.json names has to be one of the modes.
    expect(VM_MODES.map((mode) => mode.name)).toContain(DEFAULT_VM_MODE)
    // Each mode names the VM module set the engine resolves, so the two stay in step.
    expect(VM_MODES.find((mode) => mode.name === "Fox")?.profile).toBe("Fox")
    expect(VM_MODES.find((mode) => mode.name === "Bastion")?.profile).toBe("Bastion")
    for (const mode of VM_MODES) {
      // The Studio shows the description under the dropdown, so every mode
      // needs one or the control explains nothing.
      expect(mode.description.length).toBeGreaterThan(0)
    }
  })

  it("offers exactly the modes it documents", () => {
    const choices = optionChoices("Vmify", "Mode")
    expect(choices).toEqual(VM_MODES.map((mode) => mode.name))
    expect(optionChoiceHelp("Vmify", "Mode", "Fox")).toBe(VM_MODES[1].description)
  })

  it("leaves free-form options alone", () => {
    expect(optionChoices("ControlFlowFlattening", "Strength")).toBeUndefined()
    expect(optionChoiceHelp("ControlFlowFlattening", "Strength", 20)).toBeUndefined()
    // A value that is not a mode has nothing to explain.
    expect(optionChoiceHelp("Vmify", "Mode", "NotAMode")).toBeUndefined()
  })
})
