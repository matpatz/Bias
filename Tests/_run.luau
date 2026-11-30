-- Test entrypoint. Run with: lune run Tests/_run.luau
-- (from the project root, e.g. .\bin\lune.exe run Tests/_run.luau)

require("./obfuscation")()
require("./pipeline")()
require("./control_flow_scrambling")()
require("./control_flow_traps")()
require("./builtin_names")()
require("./anti_tamper")()
require("./prompt_injection")()
require("./vm_hardening")()
require("./vm_modes")()
require("./input_coverage")()

local console_reporter = require("@frktest/reporters/console_reporter")
console_reporter.init()

local frktest = require("@frktest/frktest")
frktest.run() --
