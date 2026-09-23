-- Test entrypoint. Run with: lune run Tests/_run.luau
-- (from the project root, e.g. .\bin\lune.exe run Tests/_run.luau)

require("./obfuscation")()
require("./pipeline")()
require("./control_flow_scrambling")()
require("./control_flow_traps")()
require("./vm_hardening")()

local console_reporter = require("@frktest/reporters/console_reporter")
console_reporter.init()

local frktest = require("@frktest/frktest")
frktest.run() --
