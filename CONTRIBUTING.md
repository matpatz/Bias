# Contributing

Thanks for wanting to contribute! Before you write any code, read through this guide and match the existing conventions.

## Code Style

The most important rule: **analyze the codebase and copy its flow.** Read how existing modules are written, then mirror that style in your changes.

### Naming Conventions

- **Use PascalCase** for variables.
  - If there is more than one `Length`-style variable, specify the variety: `StringLength`, not just `Length`.
  - **No abbreviations.** `SrcLen` is not acceptable.
  - Write full names: `BoolToExpression`, never `BoolToExpr`.
- **Do not prefix variables with underscores** (`_Foo`, `_Bar`).
- **Never** use a one-letter variable.
- The output variables are renamed anyway, so keep the same variable style as the obfuscator — don't change it.

### Modules

```lua
local ModuleHandler = require("./ModuleHandler")
local ModuleName = ModuleHandler:AddModule("ModuleName") -- Name of the module

function ModuleName:Log(Info: string): string
    return ("DEBUG", Info)
end

return ModuleName
```

- Type annotations are **required** — at least for function signatures.

### For Loops

```lua
local person = {name = "Alex", age = 30}

for key, value in next, person do
    print(key, value)
end
```

## Hard Rules

- **Never** write banner comments like this:

  ```lua
  -- ============================================================================
  ```

