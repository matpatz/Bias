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
```

### Building a release

Run `build.ps1` to embed the config, bundle the obfuscator with darklua, cross-compile standalone binaries for every Rokit platform, and package them into release zips:

```powershell
.\build.ps1 -Version 0.1.0
```

Artifacts land in `build/release/`. Tagging a commit `v*` on GitHub triggers the release workflow (`.github/workflows/release.yml`) which reproduces this build and publishes the zips as a GitHub release.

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

## License

Bias is free to use, modify, and distribute.
