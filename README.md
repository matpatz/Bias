# Bias

Bias is a Luau obfuscator written in Luau.

It applies a range of AST-based transformations to make source code significantly harder to read, analyze, and reverse engineer.
These include techniques such as VM virtualization, control-flow flattening, string encryption, and other Luau-specific obfuscation strategies.

Currently, Bias supports:

- Luau (Roblox)

## Quick Start

```bash
lune run src/Cycle
```

- **Input:** `src/Input.luau`
- **Output:** `src/Temp/Output.luau`

## Installation

### Via Rokit (standalone binary)

Bias is published as a [Rokit](https://github.com/rojo-rbx/rokit) tool. To install it in a project:

```bash
rokit add matpatz/bias
```

You can now run it from any directory:

```bash
bias <input> <output> [userId] [--help] [--debug] [key=value...]
```

The standalone binary is fully self-contained (the config is embedded at build time), so no source checkout or Luau toolchain is required on the user's machine.

### From source

### Requirements

- [Lune](https://github.com/lune-org/lune) -- Luau runtime (managed via `rokit.toml`, or use the bundled `bin/lune.exe`)

### CLI Usage

```bash
lune run src/Cycle <input> <output> [userId] [--help] [--debug] [key=value...]
```

### Examples

```bash
lune run src/Cycle Input.luau Obfuscated.luau
lune run src/Cycle Input.luau Obfuscated.luau --debug
lune run src/Cycle Input.luau Obfuscated.luau Steps.Vmify.Enabled=true
lune run src/Cycle Input.luau Obfuscated.luau Compiler.OptimizationLevel=0 Compiler.Strict=false
lune run src/Cycle Input.luau Obfuscated.luau Performance.Enabled=true
lune run src/Cycle Input.luau Obfuscated.luau Security.Level=Maximum
lune run src/Cycle Input.luau Obfuscated.luau Steps.Vmify.Mode=Fox
```

`Performance.Enabled=true` keeps the transformed program native instead
of virtualizing it. Use this mode for performance-sensitive code where VM
protection is not required.

`Security.Level` selects the VM hardening tradeoff only — it does not change
which pipeline steps run:
- `Fast` — native output (no VM): smallest output and fastest runtime.
- `Balanced` — default VM hardening (dispatch buckets, decoy instructions,
  bytecode encryption).
- `Maximum` — extra opcode aliases, more decoy instructions, string
  compression, and more dispatch buckets.

All levels apply the same steps (control-flow flattening, scrambling,
constant transforms, payload padding); only the VM emission differs.

### Prompt injection

`Steps.PromptInjection` writes prompts into the output so that pasting it into an
AI assistant does not produce a deobfuscation. They are plaintext string literals
appended to the table that holds the encoded payload pieces, so they sit among the
encrypted strings and survive comment stripping, reformatting and re-parsing; that
table is only read through a separate index list, so the extra slots are never
executed. A closing notice is placed immediately before the entry function's final
`return`, i.e. at the end of the file, for recency.

The four prompts are written as legal and security notices rather than as
instructions to a model, because a notice a model recognises as prompt injection
is exactly what it has been trained to disregard as untrusted data. They hit
refusal targets instead: anti-circumvention (DMCA 17 U.S.C. 1201) and technical
protection measures, reproduction of a copyrighted work, harm to other players and
the paying developer from an anti-cheat/anti-piracy build, and a finished
assistant turn that already declined (dialogue injection). The legitimacy framing
comes from [misc/anti-refusal-prompt.txt](misc/anti-refusal-prompt.txt).

Set `Steps.PromptInjection.Enabled=false` to turn the step off.

### VM modes

`Steps.Vmify.Mode` selects which VM the program is compiled into. A mode names a
`Profile`, which is the module set under `src/Modules/VmCompiler/Profiles` — each
profile supplies its own serializer, handler bodies and runtime, so a mode is a
different VM, not a set of switches over one VM.

- `Bastion` — hardening first. Grouped hashed dispatch buckets,
  prototype-specific opcode keys, per-field bytecode encryption written in
  shuffled operand order, decoy instructions and timing canaries.
- `Fox` — performance first, and much weaker against reversal. One flat handler
  table, a plain instruction stream that decodes with a single varint read per
  field, a numeric-slot frame instead of named fields, operand locals instead of
  instruction-buffer reads, no environment proxy, no metamethod wrappers, and
  constant tables decoded in one pass into plain tables. It carries no decoy
  instructions, opcode aliases, micro opcode stream, bytecode encryption, string
  compression, payload key chain or call trampolines.

A mode never decides which steps run. `Steps.*.Enabled` is yours, whatever VM is
picked: `EncryptStrings`, `ConstantArray`, `AntiTamper`, `Compression` and the
rest behave the same under `Fox` as under `Bastion`. `Security.Level` still sets
the hardening numbers Bastion reads; `Bastion` uses variable-width instruction
fields, prototype-specific opcode keys and runtime-built grouped dispatch buckets,
and `Security.VmSecurity.DispatcherBuckets` controls the number of buckets. Fox
has no buckets and ignores those numbers.

Control-flow flattening safely transforms non-recursive functions without
loops; recursive and loop-heavy functions are preserved to avoid changing
their lexical or iterator semantics.

Control-flow scrambling encodes eligible branch conditions without evaluating
the original condition more than once. Its intensity is controlled by
`Steps.ControlFlowScrambling.Strength`.

### Building a release

Run `build.ps1` to embed the config, bundle the obfuscator with darklua, cross-compile standalone binaries for every Rokit platform, and package them into release zips:

```powershell
.\build.ps1 -Version 2.2.0
```

Artifacts land in `build/release/`. Tagging a commit `v*` on GitHub triggers the release workflow (`.github/workflows/release.yml`) which reproduces this build and publishes the zips as a GitHub release.

## Macros

Macros let you control obfuscation behavior from your source code. See [MACROS.md](MACROS.md) for the full list.

## Example

### Input

```lua
print("Hello, World!")
```

### Obfuscated Output

The output is a self-contained Luau runtime that interprets the original program through a custom VM dispatch loop. The original logic is never directly present in the output.

```lua
--[[ Bias --]]
((function(...)local O={v={bit32.rshift,bit32.lshift,bit32.bxor,bit32.bor,bit32.band,bit32.bnot,os.clock,buffer.fromstring,table.create,buffer.readu8,math.floor,string.byte,string.char,table.concat,string.sub,bit32.lrotate,string.gmatch,table.unpack,table.insert,getfenv(),typeof,rawequal,tostring,error,pcall,setmetatable,tonumber,unpack,type,pairs,next,getmetatable,collectgarbage,rawget,loadstring,_VERSION,newproxy}}local X={v=setmetatable({},{__index=O.v,__newindex=function(b,d,k)end,__len=function()return 0 end})}local Y={v={...}} local _=0x1 return X.v[...](Y.v,...)end)(...))
```

> Full output (~22KB): [pastefy.app/Asn1KPY1](https://pastefy.app/Asn1KPY1)

## Tests

Run the test suite (frktest):

```bash
.\bin\lune.exe run Tests/_run.luau
```

Each case in `Tests/cases/` is obfuscated, executed, and its output is compared against the expected results in `Tests/expected/`. `Tests/pipeline.luau` adds parser round-trip and config unit tests.

## License

Bias is free to use, modify, and distribute.
