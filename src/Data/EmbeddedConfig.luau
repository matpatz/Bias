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
        "Watermark": "--[[This file was processed using Bias v2.2.0 Obfuscator [https://discord.gg/bSPRYhBGtf] --]]",
        "VmSecurity": {
            "DispatcherBuckets": 4,
            "TimingCanaries": true,
            "InjectFakeInstructions": true,
            "EncryptBytecode": true,
            "FakeInstructionCount": 5,
            "OpcodeAliasCount": 2,
            "MicroOpcodeStream": true,
            "StringCompression": false
        },
        "Database": {
            "HashLogged": false,
            "LogInputs": false,
            "LogOutputs": false
        },
        "Macros": {
            "Enable": true,
            "MacroList": {
                "OBFUSCATED": "Replaced with true at compile time.",
                "LINE": "Replaced with the current source line number.",
                "ENCSTR": "Encrypts a string literal.",
                "ENC_STR": "Encrypts a string using explicit encryption/decryption keys.",
                "ENCNUM": "Encrypts a number literal.",
                "ENCFUNC": "Encrypts a function using explicit keys.",
                "ENC_FUNC": "Alias of ENCFUNC.",
                "COMPRESS": "Compresses a string literal.",
                "CRASH": "Crashes execution with an error.",
                "JIT": "Marks a function as non-virtualized.",
                "JIT_MAX": "Marks a function as non-virtualized with maximum JIT optimization.",
                "NO_VIRTUALIZE": "Prevents virtualization of a function.",
                "NO_UPVALUES": "Prevents virtualization and disables upvalue handling.",
                "CFF": "Forces the function through the CFF pipeline.",
                "VM": "Forces the function through the VM pipeline.",
                "INLINE": "Marks a function for inlining.",
                "OMIT": "Omits all processing for the function.",
                "OMIT_FUNCTION": "Alias of OMIT.",
                "OMIT_CFF": "Omits only CFF processing.",
                "OMIT_VM": "Omits only VM processing.",
                "OMIT_CONSTANTS": "Omits constant obfuscation (numbers, strings, bools, arrays) for the function.",
                "INDEX_TO_NUM": "Converts named table keys into numeric indices using a deterministic hash.",
                "GET_RNG_SEED": "Returns a unique, non-deterministic integer seed on every script execution.",
                "GET_RNG": "Alias of GET_RNG_SEED."
            }
        },
        "ExpectedFunctionHashes": {
            "Empty": "8df1c9267f6305762669d1522af3dabb48fcacaeca285c30f27b4ec71acce72854ce288c887a46472548f3aace07f277",
            "Note": "Check if a function doesnt do anything"
        }
    },
    "Compiler": {
        "OptimizationLevel": 2,
        "PerformanceMode": false,
        "Strict": true,
        "DebugLevel": 0,
        "TypeInfoLevel": 0,
        "FoldConstants": true,
        "FuseInstructions": true,
        "MaxRegisters": 16384,
        "MaxInstructions": 1000000
    },
    "Steps": {
        "Watermark": {
            "Configural": false,
            "Enabled": true
        },
        "Macros": {
            "Configural": true,
            "Enabled": true
        },
        "AddVararg": {
            "Configural": false,
            "Enabled": true
        },
        "FunctionInliner": {
            "Configural": true,
            "Enabled": true
        },
        "ControlFlowScrambling": {
            "Configural": true,
            "Enabled": true,
            "Strength": 100
        },
        "ControlFlowFlattening": {
            "Configural": true,
            "Enabled": true,

            "DeadCode": false,

            "Encrypt_jumps": true,
            "Strength": 20
        },
        "ArithmeticToExpression": {
            "Configural": true,
            "Enabled": true
        },
        "EncryptStrings": {
            "Configural": false,
            "Enabled": true
        },
        "AddProto": {
            "Alias": "WrapInFunction",
            "Configural": false,
            "Enabled": true
        },
        "SplitStrings": {
            "Configural": true,
            "Enabled": false
        },
        "ConstantArray": {
            "Configural": false,
            "Enabled": true
        },
        "NumbersToExpressions": {
            "Configural": true,
            "Enabled": true
        },
        "BoolToExpression": {
            "Configural": true,
            "Enabled": true
        },
        "ProxifyLocals": {
            "Configural": true,
            "Enabled": true
        },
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
        "PadPayload": {
            "Configural": false,
            "Enabled": true,
            "Count": 10
        },
        "Vmify": {
            "Configural": true,
            "Enabled": true
        },
        "Minify": {
            "Configural": false,
            "Enabled": true
        },

        "Compression": {
            "Configural": true,
            "Enabled": false
        }
    }
}

]=]
