# Macros

Macros are **purely function-based** — you call them like normal functions (or reference them as values) in your source, and they're replaced at compile time. There are no comment directives.

## Callable macros

Call these as functions. They're replaced at compile time.

| Macro | Usage | Description |
|---|---|---|
| `ENCSTR` | `ENCSTR("secret")` | Encrypts a string literal (Base85 + XOR, decoded at runtime). |
| `ENC_STR` | `ENC_STR("secret")` | Alias of `ENCSTR` — identical behavior. |
| `ENCNUM` | `ENCNUM(123)` | Encrypts a number literal into a bitwise expression. |
| `COMPRESS` | `COMPRESS("text")` | Currently identical to `ENCSTR` (string encoded and decoded at runtime). |
| `CRASH` | `CRASH` or `CRASH()` | As an expression (`CRASH`) becomes `error("CRASH")`; as a standalone statement (`CRASH()`) becomes an infinite loop. |
| `INDEX_TO_NUM` | `INDEX_TO_NUM({ foo = 1 })` | Converts string keys of a table literal to deterministic numeric hash keys. |
| `GET_RNG_SEED` | `GET_RNG_SEED()` | Replaced with `math.random(0, 2147483647)`. |
| `GET_RNG` | `GET_RNG()` | Alias of `GET_RNG_SEED`. |

## Value macros

Reference these as plain identifiers (not calls).

| Macro | Usage | Description |
|---|---|---|
| `OBFUSCATED` | `if OBFUSCATED then ... end` | Replaced with `true`, so the dead branch is eliminated. |
| `LINE` | `LINE()` or `LINE` | Replaced with the source line number the macro appears on. |

## Function macros

Wrap a function in the macro call to apply per-function obfuscation options.

| Macro | Usage | Description |
|---|---|---|
| `OMIT` | `OMIT(function() ... end)` | Skips control-flow flattening and scrambling for the function. |
| `OMIT_FUNCTION` | `OMIT_FUNCTION(function() ... end)` | Alias of `OMIT`. |
| `OMIT_CFF` | `OMIT_CFF(function() ... end)` | Skips only control-flow flattening/scrambling. |
| `OMIT_VM` | `OMIT_VM(function() ... end)` | Keeps the function out of the VM (emitted as native Lua). |
| `NO_VIRTUALIZE` | `NO_VIRTUALIZE(function() ... end)` | Same as `OMIT_VM` — keeps the function native, not virtualized. |
| `OMIT_CONSTANTS` | `OMIT_CONSTANTS(function() ... end)` | Skips constant obfuscation (numbers, strings, booleans, arrays) for the function. |
| `NO_UPVALUES` | `NO_UPVALUES(fn)` | Wraps `fn` in a zero-upvalue proxy (for callback compatibility). |

Example:

```lua
local verify = OMIT(function()
    return true
end)
```

## Reserved macros

These names are accepted for compatibility but currently have no effect: `CFF`, `VM`, `JIT`, `JIT_MAX`, `INLINE`, `ENCFUNC`, `ENC_FUNC`.

