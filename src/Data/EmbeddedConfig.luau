-- Generated from Config.json for standalone / bundled builds. Do not edit by hand; regenerate via scripts/embed-config.luau or keep in sync.
return [=[
{
  "Comment": "Debug/DeveloperSettings are not configs a user can change",
  "Debug": {
    "ConsoleOutput": true,
    "LuneCompatibility": true,
    "TempFiles": true
  },
  "DeveloperSettings": {
    "Watermark": "--[[This file was processed using Bias v2.2.0 Obfuscator [https://usebias.win] --]]",
    "VmSecurity": {
      "DispatcherBuckets": 4,
      "TimingCanaries": true,
      "InjectFakeInstructions": true,
      "EncryptBytecode": true,
      "FakeInstructionCount": 5,
      "OpcodeAliasCount": 2,
      "MicroOpcodeStream": true,
      "StringCompression": false,
      "ScaleTemplate": 2,
      "CallJumpRounds": 2
    },
    "Database": {
      "HashLogged": false,
      "LogInputs": false,
      "LogOutputs": false
    },
    "Macros": {
      "Enable": true,
      "MacroList": {
        "OBFUSCATED": "Value macro - if OBFUSCATED then is replaced with true.",
        "LINE": "LINE() - replaced with the current source line number.",
        "ENCSTR": "ENCSTR(\"str\") - encrypts a string literal.",
        "ENC_STR": "Alias of ENCSTR - identical behavior.",
        "ENCNUM": "ENCNUM(num) - encrypts a number literal.",
        "ENCFUNC": "Accepted for compatibility; currently no effect.",
        "ENC_FUNC": "Alias of ENCFUNC; currently no effect.",
        "COMPRESS": "COMPRESS(\"str\") - currently identical to ENCSTR.",
        "CRASH": "As an expression becomes error(\"CRASH\"); as a statement becomes an infinite loop.",
        "JIT": "Accepted for compatibility; currently no effect.",
        "JIT_MAX": "Accepted for compatibility; currently no effect.",
        "NO_VIRTUALIZE": "NO_VIRTUALIZE(fn) - keeps the function native (out of the VM).",
        "NO_UPVALUES": "NO_UPVALUES(fn) - wraps fn in a zero-upvalue proxy.",
        "CFF": "Accepted for compatibility; currently no effect.",
        "VM": "Accepted for compatibility; currently no effect.",
        "INLINE": "Accepted for compatibility; currently no effect.",
        "OMIT": "OMIT(fn) - skips control-flow flattening and scrambling for the function.",
        "OMIT_FUNCTION": "Alias of OMIT.",
        "OMIT_CFF": "OMIT_CFF(fn) - skips only control-flow flattening/scrambling.",
        "OMIT_VM": "OMIT_VM(fn) - keeps the function out of the VM (native Lua).",
        "OMIT_CONSTANTS": "OMIT_CONSTANTS(fn) - skips constant obfuscation (numbers, strings, bools, arrays) for the function.",
        "INDEX_TO_NUM": "INDEX_TO_NUM({...}) - converts string keys to numeric hash keys.",
        "GET_RNG_SEED": "GET_RNG_SEED() - replaced with math.random(0, 2147483647).",
        "GET_RNG": "Alias of GET_RNG_SEED."
      }
    },
    "ExpectedFunctionHashes": {
      "Empty": "8df1c9267f6305762669d1522af3dabb48fcacaeca285c30f27b4ec71acce72854ce288c887a46472548f3aace07f277",
      "Note": "Check if a function doesnt do anything"
    }
  },
  "VmModes": {
    "Comment": "User selectable VMs. Steps.Vmify.Mode picks one; Default is used when the picked name is unknown.",
    "Default": "Bastion",
    "Available": {
      "Bastion": {
        "Description": "Default hardening-first VM.",
        "PerformanceMode": false,
        "Overrides": {}
      },
      "Fox": {
        "Description": "Performance-first VM. Weaker against reversal.",
        "PerformanceMode": true,
        "Overrides": {
          "DispatcherBuckets": 1,
          "TimingCanaries": false,
          "InjectFakeInstructions": false,
          "EncryptBytecode": false,
          "FakeInstructionCount": 0,
          "OpcodeAliasCount": 0,
          "MicroOpcodeStream": false,
          "StringCompression": false,
          "ScaleTemplate": 0,
          "CallJumpRounds": 0
        }
      }
    }
  },
  "Compiler": {
    "OptimizationLevel": 2,
    "Strict": true,
    "DebugLevel": 0,
    "TypeInfoLevel": 0,
    "FoldConstants": true,
    "FuseInstructions": true,
    "MaxRegisters": 16384,
    "MaxInstructions": 1000000
  },
  "Security": {
    "Configural": true,
    "Level": "Balanced",
    "Options": {
      "Fast": "",
      "Balanced": "",
      "Maximum": ""
    }
  },
  "Steps": {
    "AntiTamper": {
      "Configural": true,
      "Enabled": true,
      "InjectionMethod": "Vm",
      "CompatibleFunctions": {
        "getfunctionhash": false,
        "newlclosure": false,
        "getcallstack": false,
        "getconstant": false,
        "getgenv": false,
        "getrawmetatable": false,
        "getsenv": false,
        "getrunningscripts": false
      }
    },
    "ArithmeticToExpression": {
      "Configural": true,
      "Enabled": true
    },
    "BoolToExpression": {
      "Configural": true,
      "Enabled": true
    },
    "Compression": {
      "Configural": true,
      "Enabled": false
    },
    "ControlFlowFlattening": {
      "Configural": true,
      "Enabled": true,
      "DeadCode": false,
      "Encrypt_jumps": true,
      "Strength": 20
    },
    "ControlFlowScrambling": {
      "Configural": true,
      "Enabled": true,
      "Strength": 100
    },
    "ControlFlowTraps": {
      "Configural": true,
      "Enabled": true,
      "Strength": 100
    },
    "FunctionInliner": {
      "Configural": true,
      "Enabled": true
    },
    "Macros": {
      "Configural": true,
      "Enabled": true
    },
    "NumbersToExpressions": {
      "Configural": true,
      "Enabled": true
    },
    "ProxifyLocals": {
      "Configural": true,
      "Enabled": true
    },
    "SplitStrings": {
      "Configural": true,
      "Enabled": false
    },
    "Vmify": {
      "Configural": true,
      "Enabled": true,
      "Mode": "Bastion"
    },
    "AddProto": {
      "Alias": "WrapInFunction",
      "Configural": false,
      "Enabled": true
    },
    "AddVararg": {
      "Configural": false,
      "Enabled": true
    },
    "ConstantArray": {
      "Configural": false,
      "Enabled": true
    },
    "EncryptStrings": {
      "Configural": false,
      "Enabled": false
    },
    "Minify": {
      "Configural": false,
      "Enabled": true
    },
    "PadPayload": {
      "Configural": false,
      "Enabled": true,
      "Count": 10
    },
    "Watermark": {
      "Configural": false,
      "Enabled": true
    }
  }
}

]=]