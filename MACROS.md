# Macros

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
