"""
Bias v2.2.0 Obfuscator decoder.
Implements: base85 (Jr), LZ decompression (cG), bytecode (Du),
  numeric constants (E4), string constants (Y/Pa).
"""
import argparse
import json
import re
import sys
from pathlib import Path

# ---------- bit32 (32-bit unsigned) ----------
MASK32 = 0xFFFFFFFF

def bxor(a, b): return (a ^ b) & MASK32
def band(a, b): return (a & b) & MASK32
def bnot(a):    return (~a) & MASK32
def lshift(a, n): return (a << n) & MASK32 if n < 32 else 0
def rshift(a, n): return (a & MASK32) >> n
def lrotate(a, n):
    n %= 32
    if n == 0: return a & MASK32
    return ((a << n) | ((a & MASK32) >> (32 - n))) & MASK32

# math.floor (Lua's math.floor returns integer; for non-negative a/b just use //)
def lf_floor(x):
    import math
    return math.floor(x)

# ---------- buffer emulation ----------
# Luau buffers are 0-indexed; bytes are unsigned 8-bit.
class Buf:
    __slots__ = ('data',)
    def __init__(self, data):
        self.data = bytearray(data)
    def readu8(self, i):  # 0-indexed
        return self.data[i]
    def writeu8(self, i, v):
        self.data[i] = v & 0xFF
    def tostring(self):
        return bytes(self.data)
    def __len__(self): return len(self.data)

def buf_fromstring(s):
    # s is a Python str (latin-1 chars)
    return Buf(s.encode('latin-1'))
def buf_create(n):
    return Buf(bytearray(n))

# ---------- string helpers (Lua 1-indexed) ----------
def s_byte(s, i, j=None):
    # Lua string.byte(s, i, j) -> multiple values; 1-indexed
    b = s.encode('latin-1') if isinstance(s, str) else s
    if j is None:
        return b[i-1]
    return list(b[i-1:j])  # inclusive

def s_char(*codes):
    return bytes(codes).decode('latin-1')

def s_sub(s, a, b=None):
    # Lua string.sub: 1-indexed, supports negatives
    n = len(s)
    if a < 0: a = max(n + a + 1, 1)
    elif a < 1: a = 1
    if b is None: b = n
    if b < 0: b = max(n + b + 1, 0)
    elif b > n: b = n
    if a > b: return ''
    return s[a-1:b]

def s_find(s, pat, init=1, plain=False):
    # minimal: only used with "," plain searches
    src = s.encode('latin-1') if isinstance(s, str) else s
    if init < 1: init = 1
    if init > len(src): return None
    # plain=True: literal substring search
    sub = pat.encode('latin-1') if isinstance(pat, str) else pat
    idx = src.find(sub, init-1)
    if idx == -1: return None
    return (idx + 1, idx + len(sub))  # 1-indexed, inclusive

# ---------- c4 alphabet ----------
C4 = "~QvD@duE8PHb_fxR;Oqnp>+Yci|r1t&92J%*$Mz^U{asXgVj]h[eAZLCK37l?-BI4w6ym#kFGNS.T5,o/0`W!"

def build_reverse():
    P = buf_fromstring(C4)
    Ia = [0]*256
    for uZ in range(85):
        Ia[P.readu8(uZ)] = uZ
    return Ia

IA = build_reverse()

# ---------- Jr: base85 decode ----------
def Jr(Kb, z=None):
    # Kb: base85 string (Python str)
    c = lf_floor(len(Kb) / 5) * 4
    W = buf_create(c)
    sx = 0
    b = Kb.encode('latin-1') if isinstance(Kb, str) else Kb
    for uZ in range(0, len(Kb) - 4, 5):
        vP, Lw, vR, mm, si = b[uZ], b[uZ+1], b[uZ+2], b[uZ+3], b[uZ+4]
        ml = (IA[vP]*52200625 + IA[Lw]*614125 + IA[vR]*7225 + IA[mm]*85 + IA[si])
        W.writeu8(sx,   lf_floor(ml/16777216) % 256)
        W.writeu8(sx+1, lf_floor(ml/65536)    % 256)
        W.writeu8(sx+2, lf_floor(ml/256)      % 256)
        W.writeu8(sx+3, ml                     % 256)
        sx += 4
    f5 = W.tostring().decode('latin-1')
    if z is not None:
        return s_sub(f5, 1, z)
    return f5

# ---------- cG: LZ-like decompression ----------
def cG(px, z):
    ac = buf_fromstring(px)
    Z0 = buf_create(z)
    qj = 0
    f = 0
    while qj < len(px) and f < z:
        ui = ac.readu8(qj); qj += 1
        for oT in range(8):
            if f >= z or qj >= len(px): break
            if band(ui, lshift(1, oT)) != 0:
                v9 = ac.readu8(qj)
                s  = ac.readu8(qj+1)
                qj += 2
                X9 = v9 + lshift(band(s, 240), 4)
                lc = band(s, 15) + 3
                for qA in range(lc):
                    Z0.writeu8(f + qA, Z0.readu8(f - X9 + qA))
                f += lc
            else:
                Z0.writeu8(f, ac.readu8(qj)); qj += 1; f += 1
    return Z0.tostring().decode('latin-1')

# ---------- Pa: slice bytes from base85 string ----------
def Pa(Kb, A, qh):
    V2 = A - 1
    M1 = V2 + qh - 1
    W = ""
    start = V2 - (V2 % 4)
    end   = M1 - (M1 % 4)
    E = start
    b = Kb.encode('latin-1') if isinstance(Kb, str) else Kb
    while E <= end:
        Bp = (E // 4) * 5 + 1
        vP, Lw, vR, mm, si = b[Bp-1], b[Bp], b[Bp+1], b[Bp+2], b[Bp+3]
        ml = (IA[vP]*52200625 + IA[Lw]*614125 + IA[vR]*7225 + IA[mm]*85 + IA[si])
        C = s_char(lf_floor(ml/16777216) % 256, lf_floor(ml/65536) % 256,
                   lf_floor(ml/256) % 256, ml % 256)
        TG = max(V2 - E, 0) + 1
        Az = min(M1 - E + 1, 4)
        W = W + s_sub(C, TG, Az)
        E += 4
    return W

# ---------- UE / nv / DE helpers ----------
def UE(A4, mO):
    if A4 == 0: return 0
    h = bxor(A4, lshift(mO % 65536, 16))
    h = bxor(h, rshift(h, 13))
    h = bxor(h, lshift(h, 8))
    return h % 4294967296

def nv(X, iE):
    b3 = bxor(X, lshift(iE % 65536, 16))
    b3 = bxor(b3, rshift(b3, 9))
    b3 = bxor(b3, lshift(b3, 7))
    return b3

def DE(X):
    uO = bxor(X, rshift(X, 11)) % 6
    return [(1,2,3),(1,3,2),(2,1,3),(2,3,1),(3,1,2),(3,2,1)][uO]

# ---------- Du: bytecode decoder ----------
def varint_decode(dN, j):
    # Returns (value, new_j). j is 1-indexed.
    ml = 0
    n = 1
    while True:
        GC = s_byte(dN, j)
        j += 1
        ml = ml + (GC % 128) * n
        if GC < 128:
            return ml, j
        n = n * 128

def Du(Nt, PA, sd, t_, bk, ne):
    dN = Jr(Nt, bk)
    if ne > 0:
        dN = cG(dN, ne)
    X = bxor(t_, PA)
    ja, RW, cE = DE(X)
    # First pass: find instruction start offsets
    XU = [None] * (sd + 1)  # 1-indexed
    UB = 1
    for iE in range(1, sd + 1):
        XU[iE] = UB
        for _ in range(4):
            _, UB = varint_decode(dN, UB)
    # Second pass: decode each instruction
    instrs = []
    for iE in range(1, sd + 1):
        U7 = [0, 0, 0, 0, 0]  # 1-indexed
        j = XU[iE]
        for nr in range(1, 5):
            H = (iE - 1) * 4 + nr
            Oq, j = varint_decode(dN, j)
            Oq = bxor(Oq, UE(PA, H))
            if nr == 1:
                Oq = bxor(Oq, nv(X, iE))
            elif Oq > 2147483647:
                Oq = Oq - 4294967296
            Wa = nr
            if nr == 2: Wa = ja + 1
            elif nr == 3: Wa = RW + 1
            elif nr == 4: Wa = cE + 1
            U7[Wa] = Oq
        instrs.append((U7[1], U7[2], U7[3], U7[4]))
    return instrs

# ---------- E4: numeric constants ----------
def E4(Nt, F):
    # Split by ',' and tonumber each
    parts = [part for part in Nt.split(',') if part]
    return [int(p) for p in parts]

# ---------- Y: string constants ----------
def Y_decode(Nt, EI, qD):
    # EI: list of lengths; qD: xor key
    nM = qD % 256
    if nM == 0: nM = 1
    # build starting positions
    YH = []
    pP = 1
    for length in EI:
        YH.append(pP)
        pP += length
    out = []
    for i in range(len(EI)):
        U = YH[i]
        sU = EI[i]
        t = Pa(Nt, U, sU)
        if nM != 0:
            Q7_chars = []
            for p in range(1, len(t) + 1):
                gl = s_byte(t, p)
                Q7_chars.append(s_char(bxor(gl, nM)))
            t = ''.join(Q7_chars)
        out.append(t)
    return out

class DecodeError(ValueError):
    """Raised when an obfuscated output is not in the expected Bias format."""


def _read_lua_string(source, start):
    """Read a quoted Lua string and return its decoded value and end offset."""
    quote = source[start]
    if quote not in ('"', "'"):
        raise DecodeError(f"expected a quoted string at offset {start}")

    chars = []
    index = start + 1
    escapes = {
        'a': '\a', 'b': '\b', 'f': '\f', 'n': '\n',
        'r': '\r', 't': '\t', 'v': '\v',
        '\\': '\\', '"': '"', "'": "'",
    }
    while index < len(source):
        char = source[index]
        if char == quote:
            return ''.join(chars), index + 1
        if char != '\\':
            chars.append(char)
            index += 1
            continue

        index += 1
        if index >= len(source):
            break
        escaped = source[index]
        if escaped.isdigit():
            end = index
            while end < len(source) and end < index + 3 and source[end].isdigit():
                end += 1
            chars.append(chr(int(source[index:end]) & 0xFF))
            index = end
        elif escaped == 'z':
            index += 1
            while index < len(source) and source[index].isspace():
                index += 1
        elif escaped in escapes:
            chars.append(escapes[escaped])
            index += 1
        elif escaped in '\r\n':
            if escaped == '\r' and index + 1 < len(source) and source[index + 1] == '\n':
                index += 1
            chars.append('\n')
            index += 1
        else:
            chars.append(escaped)
            index += 1

    raise DecodeError(f"unterminated Lua string at offset {start}")


def _skip_comment(source, start):
    """Return the first offset after a line or long Lua comment."""
    if source.startswith('--[[', start):
        end = source.find(']]', start + 4)
        return len(source) if end < 0 else end + 2
    end = source.find('\n', start + 2)
    return len(source) if end < 0 else end + 1


def _find_matching(source, start, opening, closing):
    """Find a matching delimiter while ignoring strings and comments."""
    if source[start] != opening:
        raise DecodeError(f"expected {opening!r} at offset {start}")

    pairs = {'(': ')', '[': ']', '{': '}'}
    stack = [opening]
    index = start + 1
    while index < len(source):
        char = source[index]
        if char in ('"', "'"):
            _, index = _read_lua_string(source, index)
            continue
        if source.startswith('--', index):
            index = _skip_comment(source, index)
            continue
        if char in pairs:
            stack.append(char)
        elif char in (')', ']', '}'):
            if not stack or pairs[stack[-1]] != char:
                raise DecodeError(f"unmatched {char!r} at offset {index}")
            stack.pop()
            if not stack:
                return index
        index += 1

    raise DecodeError(f"unterminated {opening!r} expression at offset {start}")


def _split_top_level(expression):
    """Split an expression on commas outside nested Lua expressions."""
    parts = []
    start = 0
    stack = []
    index = 0
    while index < len(expression):
        char = expression[index]
        if char in ('"', "'"):
            _, index = _read_lua_string(expression, index)
            continue
        if expression.startswith('--', index):
            index = _skip_comment(expression, index)
            continue
        if char in '([{':
            stack.append(char)
        elif char in ')]}':
            if not stack:
                raise DecodeError(f"unmatched {char!r} in expression")
            stack.pop()
        elif char == ',' and not stack:
            parts.append(expression[start:index].strip())
            start = index + 1
        index += 1
    parts.append(expression[start:].strip())
    return [part for part in parts if part]


def _find_assignment_tables(source, name):
    """Return all table bodies assigned to a given local name."""
    tables = []
    pattern = re.compile(rf'\b{re.escape(name)}\s*=\s*\{{')
    for match in pattern.finditer(source):
        opening = source.find('{', match.start(), match.end())
        closing = _find_matching(source, opening, '{', '}')
        tables.append(source[opening + 1:closing])
    return tables


def _parse_lua_string(expression):
    expression = expression.strip()
    if not expression or expression[0] not in ('"', "'"):
        raise DecodeError(f"expected string expression, got {expression[:40]!r}")
    value, end = _read_lua_string(expression, 0)
    if expression[end:].strip():
        raise DecodeError(f"unexpected data after string expression: {expression[end:]!r}")
    return value


def _parse_integer(expression):
    try:
        return int(expression.strip(), 0)
    except ValueError as error:
        raise DecodeError(f"expected integer expression, got {expression!r}") from error


def _parse_integer_table(expression):
    expression = expression.strip()
    if not (expression.startswith('{') and expression.endswith('}')):
        raise DecodeError(f"expected integer table, got {expression[:40]!r}")
    contents = expression[1:-1].strip()
    if not contents:
        return []
    return [_parse_integer(part) for part in _split_top_level(contents)]


def _parse_code_blobs_for_name(source, name):
    blobs = {}
    for table in _find_assignment_tables(source, name):
        blobs = {}
        for entry in _split_top_level(table):
            match = re.match(r'^\s*\[\s*(-?\d+)\s*\]\s*=\s*', entry)
            if not match:
                continue
            try:
                blobs[int(match.group(1))] = _parse_lua_string(entry[match.end():])
            except DecodeError:
                blobs = {}
                break
        if blobs:
            return blobs
    if not blobs:
        raise DecodeError(f'code blob table {name!r} is empty or malformed')
    return blobs


def _find_all_calls(source):
    """Return (function name, argument text) pairs outside strings."""
    pattern = re.compile(r'(?<![\w])([A-Za-z_][A-Za-z0-9_]*)\s*\(')
    calls = []
    for match in pattern.finditer(source):
        opening = source.find('(', match.start(), match.end())
        closing = _find_matching(source, opening, '(', ')')
        calls.append((match.group(1), source[opening + 1:closing]))
    return calls


def _looks_like_integer(expression):
    return bool(re.fullmatch(r'-?(?:0[xX][0-9a-fA-F]+|\d+)', expression.strip()))


def _looks_like_table_reference(expression):
    return bool(re.fullmatch(r'[A-Za-z_][A-Za-z0-9_]*\s*\[\s*-?\d+\s*\]', expression.strip()))


def _classify_runtime_calls(source):
    """Classify generated runtime calls without depending on randomized names."""
    code_calls = []
    number_calls = []
    string_calls = []
    for _, call in _find_all_calls(source):
        try:
            arguments = _split_top_level(call)
        except DecodeError:
            continue
        if len(arguments) == 6 and _looks_like_table_reference(arguments[0]):
            if all(_looks_like_integer(argument) for argument in arguments[1:]):
                code_calls.append(call)
        elif len(arguments) == 2 and arguments[0].lstrip().startswith(('"', "'")):
            if _looks_like_integer(arguments[1]):
                number_calls.append(call)
        elif len(arguments) == 5 and arguments[0].lstrip().startswith(('"', "'")):
            if _looks_like_integer(arguments[1]) and arguments[2].strip().startswith('{'):
                if all(_looks_like_integer(argument) for argument in (arguments[3], arguments[4])):
                    string_calls.append(call)
    return code_calls, number_calls, string_calls


def _find_prototype_entries(source):
    """Find the indexed table whose entries contain VM decode calls."""
    pattern = re.compile(r'\b[A-Za-z_][A-Za-z0-9_]*\s*=\s*\{\s*\[\s*-?\d+\s*\]\s*=\s*\{')
    for match in pattern.finditer(source):
        opening = source.find('{', match.start(), match.end())
        closing = _find_matching(source, opening, '{', '}')
        entries = _split_top_level(source[opening + 1:closing])
        if any(_classify_runtime_calls(entry)[0] for entry in entries):
            return entries
    raise DecodeError('could not find VM prototype table')


def _parse_prototypes(source):
    entries = _find_prototype_entries(source)
    prototypes = {}
    for entry in entries:
        match = re.match(r'^\s*\[\s*(-?\d+)\s*\]\s*=\s*\{', entry)
        if not match:
            continue
        prototype_index = int(match.group(1))
        code_calls, number_calls, string_calls = _classify_runtime_calls(entry)
        if len(code_calls) != 1 or len(number_calls) != 1 or len(string_calls) > 1:
            raise DecodeError(f'malformed prototype {prototype_index}')

        code_args = _split_top_level(code_calls[0])
        if len(code_args) != 6:
            raise DecodeError(f'malformed DecodeCode call in prototype {prototype_index}')
        blob_match = re.fullmatch(r'([A-Za-z_][A-Za-z0-9_]*)\s*\[\s*(-?\d+)\s*\]', code_args[0])
        if not blob_match:
            raise DecodeError(f'unknown code blob reference in prototype {prototype_index}')

        number_args = _split_top_level(number_calls[0])
        if len(number_args) != 2:
            raise DecodeError(f'malformed DecodeNumbers call in prototype {prototype_index}')
        number_source = _parse_lua_string(number_args[0])
        number_count = _parse_integer(number_args[1])

        strings = []
        string_key = None
        string_length = 0
        if string_calls:
            string_args = _split_top_level(string_calls[0])
            if len(string_args) != 5:
                raise DecodeError(f'malformed DecodeStrings call in prototype {prototype_index}')
            string_source = _parse_lua_string(string_args[0])
            string_length = _parse_integer(string_args[1])
            string_lengths = _parse_integer_table(string_args[2])
            string_count = _parse_integer(string_args[3])
            string_key = _parse_integer(string_args[4])
            if string_count != len(string_lengths):
                raise DecodeError(f'string count mismatch in prototype {prototype_index}')
            strings = Y_decode(string_source, string_lengths, string_key)
            if string_length != sum(string_lengths):
                raise DecodeError(f'string length mismatch in prototype {prototype_index}')
        else:
            string_lengths = []

        numbers = E4(number_source, number_count)
        if len(numbers) != number_count:
            raise DecodeError(f'number count mismatch in prototype {prototype_index}')

        prototypes[prototype_index] = {
            'index': prototype_index,
            'blob_name': blob_match.group(1),
            'blob_index': int(blob_match.group(2)),
            'build_key': _parse_integer(code_args[1]),
            'instruction_count': _parse_integer(code_args[2]),
            'encoded_opcode_key': _parse_integer(code_args[3]),
            'byte_length': _parse_integer(code_args[4]),
            'uncompressed_length': _parse_integer(code_args[5]),
            'numbers': numbers,
            'strings': strings,
            'string_lengths': string_lengths,
            'string_key': string_key,
        }

    if not prototypes:
        raise DecodeError('Protos table is empty or malformed')
    return prototypes


def decode_source(source):
    """Extract and decode every VM prototype from generated Bias output."""
    prototypes = _parse_prototypes(source)
    blob_names = {prototype['blob_name'] for prototype in prototypes.values()}
    if len(blob_names) != 1:
        raise DecodeError('prototype table references multiple code blob tables')
    blobs = _parse_code_blobs_for_name(source, blob_names.pop())
    for prototype in prototypes.values():
        blob_index = prototype['blob_index']
        if blob_index not in blobs:
            raise DecodeError(f"prototype {prototype['index']} references missing blob {blob_index}")
        prototype['instructions'] = Du(
            blobs[blob_index],
            prototype['build_key'],
            prototype['instruction_count'],
            prototype['encoded_opcode_key'],
            prototype['byte_length'],
            prototype['uncompressed_length'],
        )
    return [prototypes[index] for index in sorted(prototypes)]


def _print_prototypes(prototypes):
    for prototype in prototypes:
        index = prototype['index']
        print(f'=== PROTOTYPE {index} ===')
        print('NUMERIC CONSTANTS')
        for constant_index, value in enumerate(prototype['numbers'], 1):
            print(f'  [{constant_index}] = {value}')
        print('STRING CONSTANTS')
        for constant_index, value in enumerate(prototype['strings'], 1):
            print(f'  [{constant_index}] = {value!r}')
        print(f"BYTECODE ({len(prototype['instructions'])} instructions)")
        for instruction_index, instruction in enumerate(prototype['instructions'], 1):
            op, operand_a, operand_b, operand_c = instruction
            print(
                f'  [{instruction_index:3d}] op={op:10d}  '
                f'A={operand_a}  B={operand_b}  C={operand_c}'
            )
        if prototype is not prototypes[-1]:
            print()


def main(argv=None):
    parser = argparse.ArgumentParser(description='Decode Bias VM data from an obfuscated Luau file.')
    parser.add_argument('input', type=Path, help='generated Bias output file')
    parser.add_argument('--proto', type=int, help='decode only one prototype')
    parser.add_argument('--json', action='store_true', help='emit decoded data as JSON')
    args = parser.parse_args(argv)

    try:
        source = args.input.read_text(encoding='utf-8')
        prototypes = decode_source(source)
    except (OSError, ValueError, IndexError) as error:
        parser.exit(1, f'decode.py: error: {error}\n')

    if args.proto is not None:
        prototypes = [prototype for prototype in prototypes if prototype['index'] == args.proto]
        if not prototypes:
            parser.exit(1, f'decode.py: error: prototype {args.proto} was not found\n')

    if args.json:
        print(json.dumps({'prototypes': prototypes}, ensure_ascii=True, indent=2))
    else:
        _print_prototypes(prototypes)
    return 0


if __name__ == '__main__':
    sys.exit(main())
