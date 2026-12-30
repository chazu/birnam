"""Write a C library and a birnam program with random function types.

generate.py DIRECTORY COUNT SEED: DIRECTORY/random.c, DIRECTORY/random.st

Each C function writes its arguments as text into a buffer, and answers a value.
Each callback gets values from C.  The program compares the text with what this
script expects.  This finds errors in the calling conventions.
"""

import random
import sys

directory, count, seed = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
random.seed(seed)

SCALARS = {
    "char": 1, "signed char": 1, "unsigned char": 1, "short": 2, "unsigned short": 2, "int": 4, "unsigned int": 4,
    "long": 8, "unsigned long": 8, "float": 0, "double": 0, "_Bool": 1, "void *": 8,
}


def value(name):
    size = SCALARS[name]
    if size == 0:
        return random.randint(-4000, 4000) / 4
    if name == "_Bool":
        return random.randint(0, 1)
    if name == "char":
        return random.randint(0, 127)
    if name == "void *":
        return random.randint(1, 1 << 40)
    bits = size * 8
    return random.randint(0, (1 << bits) - 1) if name.startswith("unsigned") else random.randint(-(1 << (bits - 1)), (1 << (bits - 1)) - 1)


class Struct:
    def __init__(self, index):
        self.name = f"struct s{index}"
        kind = random.random()
        if kind < 0.35:
            base = random.choice(["float", "double"])
            self.fields = [base] * random.randint(1, 5)
        elif kind < 0.55:
            self.fields = [random.choice(["float", "int", "short", "char"]) for _ in range(random.randint(1, 4))]
        else:
            self.fields = [random.choice(list(SCALARS)) for _ in range(random.randint(1, 6))]

    def define(self):
        return f"{self.name} {{ " + " ".join(f"{t} f{i};" for i, t in enumerate(self.fields)) + " };"


structs = [Struct(i) for i in range(24)]


def anyType(result=False):
    if random.random() < 0.35:
        return random.choice(structs)
    return random.choice(list(SCALARS))


def nameOf(t):
    return t.name if isinstance(t, Struct) else t


def show(t, expression):
    """statements in C that write the value"""
    if isinstance(t, Struct):
        return "".join(show(f, f"{expression}.f{i}") for i, f in enumerate(t.fields))
    if SCALARS[t] == 0:
        return f"put(\"%g \", (double){expression}); "
    if t == "unsigned long":
        return f"put(\"%lu \", {expression}); "
    return f"put(\"%ld \", (long){expression}); "


def makeValue(t):
    return [value(f) for f in t.fields] if isinstance(t, Struct) else value(t)


def textOf(t, v):
    if isinstance(t, Struct):
        return "".join(textOf(f, x) for f, x in zip(t.fields, v))
    return ("%g " % v) if SCALARS[t] == 0 else ("%d " % v)


def cValue(t, v):
    if isinstance(t, Struct):
        return f"({t.name}){{ {', '.join(cValue(f, x) for f, x in zip(t.fields, v))} }}"
    if SCALARS[t] == 0:
        return repr(float(v))
    if t == "long" and v == -(1 << 63):
        return "(-9223372036854775807L - 1)"
    return f"({t}){v}{'UL' if t == 'unsigned long' else 'L'}"


def stValue(t, v):
    if isinstance(t, Struct):
        fields = "; ".join(f"f{i}: {stValue(f, x)}" for i, (f, x) in enumerate(zip(t.fields, v)))
        return f"((C typeNamed: '{t.name}') new {fields}; yourself)"
    if SCALARS[t] == 0:
        return f"{float(v)}"
    if t == "_Bool":
        return "true" if v else "false"
    if v > (1 << 63) - 1:
        return f"({v // 2} * 2 + {v % 2})"
    if v == -(1 << 63):
        return "(-9223372036854775807 - 1)"
    return str(v)


def stShow(t, variable):
    """an expression that answers the same text as show()"""
    if isinstance(t, Struct):
        return ", ".join(f"({stShow(f, f'{variable} f{i}')})" for i, f in enumerate(t.fields))
    if SCALARS[t] == 0:
        return f"(T float: {variable})"
    if t == "_Bool":
        return f"({variable} ifTrue: ['1 '] ifFalse: ['0 '])"
    if t == "void *":
        return f"({variable} address printString), ' '"
    return f"({variable} printString), ' '"


c = ["#include <stdarg.h>", "#include <stdio.h>", "#include <string.h>", "static char buffer[8192];", "static int used;",
     "static void put(const char *format, ...) { va_list a; va_start(a, format); used += vsnprintf(buffer + used, sizeof(buffer) - used, format, a); va_end(a); }",
     "const char *seen(void) { return buffer; }", "void clear(void) { used = 0; buffer[0] = 0; }"]
declarations = ["const char *seen(void); void clear(void); int snprintf(char *, unsigned long, const char *, ...);"]
c += [s.define() for s in structs]
declarations += [s.define() for s in structs]
st = []
quotes = "''"

for n in range(count):
    types = [anyType() for _ in range(random.randint(0, 11))]
    values = [makeValue(t) for t in types]
    result = random.choice([None, anyType(), anyType()])
    answer = makeValue(result) if result else None
    prototype = f"{nameOf(result) if result else 'void'} f{n}(" + (", ".join(f"{nameOf(t)} a{i}" for i, t in enumerate(types)) or "void") + ")"
    c.append(prototype + " { clear(); " + "".join(show(t, f"a{i}") for i, t in enumerate(types)) + (f"return {cValue(result, answer)}; " if result else "") + "}")
    declarations.append(prototype + ";")
    expected = "".join(textOf(t, v) for t, v in zip(types, values))
    call = f"C f{n}" + (": " + " : ".join(stValue(t, v) for t, v in zip(types, values)) if types else "")
    st.append(f"T check: 'f{n}' with: [| r | r := ({call}). {stShow(result, 'r') if result else quotes}, '|', C seen] is: '{textOf(result, answer) if result else ''}|{expected}'.")

    # the same types for a function that C calls
    pointer = f"{nameOf(result) if result else 'void'} (*b)(" + (", ".join(nameOf(t) for t in types) or "void") + ")"
    prototype = f"void g{n}({pointer})"
    body = f"b({', '.join(cValue(t, v) for t, v in zip(types, values))})"
    if result:
        body = f"{nameOf(result)} r = {body}; clear(); " + show(result, "r")
    else:
        body += "; clear();"
    c.append(f"{prototype} {{ {body} }}")
    declarations.append(prototype + ";")
    many = len(types) > 8
    arguments = ":all | " if many else "".join(f":a{i} " for i in range(len(types))) + ("| " if types else "")
    text = ", ".join(stShow(t, f"(all at: {i + 1})" if many else f"a{i}") for i, t in enumerate(types)) or "''"
    st.append(f"T check: 'g{n}' with: [| s | C g{n}: [{arguments}s := {text}. {stValue(result, answer) if result else '0'}]. s, '|', C seen] is: '{expected}|{textOf(result, answer) if result else ''}'.")

with open(f"{directory}/random.c", "w") as out:
    out.write("\n".join(c) + "\n")

with open(f"{directory}/random.st", "w") as out:
    out.write("{ import: Alien }\n\nC := [ Alien library: 'build/alien/librandom' declarations: '" + "\n".join(declarations) + "' ]\n\n")
    out.write("""Test : Object ( count failures )
T := [ Test new ]
Test check: name with: aBlock is: text
[
    | seen |
    count isNil ifTrue: [count := failures := 0].
    count := count + 1.
    seen := aBlock value.
    seen = text ifTrue: [^self].
    failures := failures + 1.
    (name, ' expected ', text) putln.
    (name, ' has      ', seen asString) putln.
]
Test float: x
[
    | buffer |
    buffer := (C typeNamed: 'char') new: 40.
    C snprintf: buffer : 40 : '%g ' : x.
    ^buffer asString
]
Test report	[ (count printString, ' checks, ', failures printString, ' failures') putln.  failures = 0 ifFalse: [Smalltalk quit: 1] ]
""")
    for line in st:
        out.write("[ " + line + " ]\n")
    out.write("[ T report ]\n")
