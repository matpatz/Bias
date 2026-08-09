# Macros

Use these macros in your source code to control obfuscation behavior:

| Macro | Description |
|---|---|
| `OBFUSCATED` | Replaced with `true` at compile time |
| `LINE` | Replaced with the current source line number |
| `ENCSTR(str)` | Encrypts a string literal |
| `ENC_STR(str)` | Alias of `ENCSTR` |
| `ENCNUM(num)` | Encrypts a number literal |
| `ENCFUNC(func)` | Encrypts a function with explicit keys |
| `ENC_FUNC(func)` | Alias of `ENCFUNC` |
| `COMPRESS(str)` | Compresses a string literal |
| `CRASH()` | Crashes execution with an error |
| `JIT` | Marks a function as non-virtualized |
| `JIT_MAX` | Non-virtualized with maximum JIT optimization |
| `NO_VIRTUALIZE` | Prevents virtualization of a function |
| `NO_UPVALUES` | Disables upvalue handling |
| `CFF` | Forces control flow flattening |
| `VM` | Forces VM virtualization |
| `INLINE` | Marks a function for inlining |
| `OMIT` | Omits all processing |
| `OMIT_FUNCTION` | Alias of `OMIT` |
| `OMIT_CFF` | Omits CFF processing only |
| `OMIT_VM` | Omits VM processing only |
| `INDEX_TO_NUM` | Converts named table keys to numeric indices |
| `GET_RNG_SEED` | Returns `math.random(0, 2147483647)` — unique per-execution seed |
| `GET_RNG` | Alias of `GET_RNG_SEED` |
