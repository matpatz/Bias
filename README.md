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
```

## Obfuscation Techniques

| Technique | Description |
|---|---|
| VM Virtualization | Compiles code to a custom register-based VM with randomized opcodes |
| Control Flow Flattening | Converts conditionals into state machine dispatch |
| String Encryption | Encrypts string literals with per-build keys |
| Arithmetic Transformation | Replaces operators with equivalent bit32 expressions |
| Number Obfuscation | Converts numeric literals to opaque bit expressions |
| Boolean Obfuscation | Replaces booleans with arithmetic expressions |
| Constant Array | Replaces global member accesses with a lookup table |
| Proxy Locals | Wraps local values in proxy tables |
| Anti-Tamper | Injects integrity checks |
| Macro System | Compile-time macros for controlling virtualization and encryption |
| String Splitting | Splits string literals into concatenated fragments |
| Compression | LZ77-style compression of the entire output |

## Macros

Use these macros in your source code to control obfuscation behavior:

| Macro | Description |
|---|---|
| `VTX_OBFUSCATED` | Replaced with `true` at compile time |
| `VTX_LINE` | Replaced with the current source line number |
| `VTX_ENCSTR(str)` | Encrypts a string literal |
| `VTX_ENC_STR(str)` | Alias of `VTX_ENCSTR` |
| `VTX_ENCNUM(num)` | Encrypts a number literal |
| `VTX_ENCFUNC(func)` | Encrypts a function with explicit keys |
| `VTX_ENC_FUNC(func)` | Alias of `VTX_ENCFUNC` |
| `VTX_COMPRESS(str)` | Compresses a string literal |
| `VTX_CRASH()` | Crashes execution with an error |
| `VTX_JIT` | Marks a function as non-virtualized |
| `VTX_JIT_MAX` | Non-virtualized with maximum JIT optimization |
| `VTX_NO_VIRTUALIZE` | Prevents virtualization of a function |
| `VTX_NO_UPVALUES` | Disables upvalue handling |
| `VTX_CFF` | Forces control flow flattening |
| `VTX_VM` | Forces VM virtualization |
| `VTX_INLINE` | Marks a function for inlining |
| `VTX_OMIT` | Omits all processing |
| `VTX_OMIT_FUNCTION` | Alias of `VTX_OMIT` |
| `VTX_OMIT_CFF` | Omits CFF processing only |
| `VTX_OMIT_VM` | Omits VM processing only |
| `VTX_INDEX_TO_NUM` | Converts named table keys to numeric indices |

## Configuration

Step toggles and developer settings are in `src/Data/Config.json`.

## Obfuscation Pipeline

Steps execute in order:

1. **Watermark** -- adds a `--[[ Bias --]]` comment
2. **Macros** -- expands `VTX_*` macros and eliminates dead code
3. **Add Vararg** -- adds vararg support
4. **Control Flow Flattening** -- state machine dispatch for `VTX_CFF`-marked functions
5. **Arithmetic to Expression** -- replaces operators with bit32 equivalents
6. **Anti-Tamper** -- injects integrity/tamper-check code
7. **Pad Payload** -- inserts dummy statements as noise
8. **Vmify** -- compiles AST into custom VM bytecode (the core step)
9. **Encrypt Strings** -- encrypts string literals with per-build keys (skipped when Vmify is active, handled internally by the VM)
10. **Numbers to Expressions** -- converts numeric literals to bit expressions
11. **Bool to Expression** -- converts boolean literals to opaque expressions
12. **Split Strings** -- splits string literals into concatenated fragments (disabled by default)
13. **Constant Array** -- replaces global accesses with a lookup table
14. **Add Proto** -- wraps code in an IIFE capturing globals as parameters
15. **Proxify Locals** -- wraps locals in proxy tables
16. **Compression** -- LZ77-style compression of the entire output (disabled by default, experimental)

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

> Full output (~22KB): [pastefy.app/8tan6r8W](https://pastefy.app/8tan6r8W)

## Tests

Run the test suite (frktest):

```bash
.\bin\lune.exe run Tests/_run.luau
```

Each case in `Tests/cases/` is obfuscated, executed, and its output is compared against the expected results in `Tests/expected/`. `Tests/pipeline.luau` adds parser round-trip and config unit tests.

## Project Structure

```
src/
├── Cycle.luau              # Entry point (lune run src/Cycle)
├── cli.luau                # CLI argument parsing & config overrides
├── Main.luau               # Core obfuscation pipeline
├── Input.luau              # Default test input
├── Modules/                # Runtime modules
│   ├── Ast/                # Luau parser + renderer
│   ├── VmCompiler/         # VM bytecode compiler
│   └── ...
├── Steps/                  # Obfuscation transforms (each is a step)
├── Data/                   # Config + runtime data (gitignored caches)
└── Temp/                   # Generated output (gitignored)

Tests/                      # Test suite (.\bin\lune.exe run Tests/_run.luau)
tools/                      # Standalone tooling
├── compile.luau            # Luau source → bytecode
├── disassemble.luau        # Bytecode → readable disassembly
├── bytecode-info.luau      # Bytecode metadata dump
├── Deobfuscator/           # Deobfuscator tool
└── EnvLogger/              # Env logger tooling

Programs/                   # First-party + vendored programs
├── bin/                    # Built .NET wrappers (gitignored; via build.ps1)
├── voltex/                 # .NET wrapper around src/cli.luau
├── envlogger/              # Env logger wrapper
├── renamer/                # Renamer wrapper
├── 25ms/                   # 25ms env logger wrapper
├── disassembler/           # Luau disassembler module (main.lua)
└── vendor/                 # Third-party tools (darklua, hercules, ironbrew-2, luna)

bin/                        # Bundled binaries (lune.exe, luaia.exe; gitignored)
```

## License

Bias is free to use, modify, and distribute.
