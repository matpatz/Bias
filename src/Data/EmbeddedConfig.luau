-- Generated from Config.json for standalone / bundled builds. Do not edit by hand; regenerate via scripts/embed-config.luau or keep in sync.
return [=[
{
    "Comment": "Debug/DeveloperSettings are not configs a user can change",
    "Debug": {
        "ConsoleOutput": true,
        "LuneCompatibility": true,
        "TempFiles": false
    },
    "DeveloperSettings": {
        "Watermark": "--[[ Bias --]]",
        "VmSecurity": {
            "DispatcherBuckets": 4,
            "TimingCanaries": true,
            "InjectFakeInstructions": false,
            "EncryptBytecode": true,
            "FakeInstructionCount": 5,
            "GarbageCollection": true,
            "MicroOpcodeStream": true
        },
        "Database": {
            "HashLogged": false,
            "LogInputs": false,
            "LogOutputs": false
        },
        "Macros": {
            "Enable": true,
            "MacroList": {
                "VTX_OBFUSCATED": "Replaced with true at compile time.",
                "VTX_LINE": "Replaced with the current source line number.",
                "VTX_ENCSTR": "Encrypts a string literal.",
                "VTX_ENC_STR": "Encrypts a string using explicit encryption/decryption keys.",
                "VTX_ENCNUM": "Encrypts a number literal.",
                "VTX_ENCFUNC": "Encrypts a function using explicit keys.",
                "VTX_ENC_FUNC": "Alias of VTX_ENCFUNC.",
                "VTX_COMPRESS": "Compresses a string literal.",
                "VTX_CRASH": "Crashes execution with an error.",
                "VTX_JIT": "Marks a function as non-virtualized.",
                "VTX_JIT_MAX": "Marks a function as non-virtualized with maximum JIT optimization.",
                "VTX_NO_VIRTUALIZE": "Prevents virtualization of a function.",
                "VTX_NO_UPVALUES": "Prevents virtualization and disables upvalue handling.",
                "VTX_CFF": "Forces the function through the CFF pipeline.",
                "VTX_VM": "Forces the function through the VM pipeline.",
                "VTX_INLINE": "Marks a function for inlining.",
                "VTX_OMIT": "Omits all processing for the function.",
                "VTX_OMIT_FUNCTION": "Alias of VTX_OMIT.",
                "VTX_OMIT_CFF": "Omits only CFF processing.",
                "VTX_OMIT_VM": "Omits only VM processing.",
                "VTX_INDEX_TO_NUM": "Converts named table keys into numeric indices using a deterministic hash."
            }
        },
        "ExpectedFunctionHashes": {
            "Empty": "8df1c9267f6305762669d1522af3dabb48fcacaeca285c30f27b4ec71acce72854ce288c887a46472548f3aace07f277",
            "Note": "Check if a function doesnt do anything"
        }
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
        "ControlFlowFlattening": {
            "Configural": true,
            "Enabled": true,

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