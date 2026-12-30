"""generate.py SEED: write a random program for the optimizer.

The program has three prototypes with some methods, and it calls them many
times.  The values of the slots change their type on the way.  The interpreter
and all modes of the optimizer must print the same.
"""

import random
import sys

choose = random.Random(int(sys.argv[1]))

FAMILIES = ["A", "B", "C"]
SLOTS = ["p", "q"]
METHODS = [("m0", 0), ("m1:", 1), ("m2:", 1), ("m3:and:", 2)]	# each calls only those before it
NUMBERS = ["0", "1", "1", "2", "2", "3", "3", "5", "7", "10", "-1", "-5", "100", "1023", "4096", "2147483648",
           "4611686018427387904", "1.5"]
ARITHMETIC = ["+", "-", "+", "-", "*", "//", "\\\\", "bitAnd:", "bitXor:", "bitOr:", "bitShift:"]
COMPARISONS = ["<", "<=", ">", ">=", "=", "~="]


def constant():
    return "nil" if choose.random() < 0.01 else choose.choice(NUMBERS)


def message(name, arguments):
    """The text of a send, or of the first line of a method."""
    if not arguments:
        return name
    return " ".join(f"{part}: {each}" for part, each in zip(name.split(":"), arguments))


class Names:
    count = 0

    @classmethod
    def new(cls):
        cls.count += 1
        return f"v{cls.count}"


class Function:
    """The statements of a method, or of a block in it."""

    def __init__(self, variables, constants, level, in_kept=False):
        self.variables = variables	# these can change
        self.constants = constants	# parameters
        self.level = level		# the number of methods that it can call
        self.in_kept = in_kept		# the block in the slot keep must not call itself

    def inner(self, variables=(), constants=(), in_kept=False):
        return Function(self.variables + list(variables), self.constants + list(constants), self.level, self.in_kept or in_kept)

    def name(self):
        return choose.choice(self.variables + self.constants)

    def value(self, depth):
        kind = choose.randrange(12)
        if depth <= 0 or kind < 3:
            return choose.choice([self.name(), self.name(), constant()])
        if kind < 8:
            operator = choose.choice(ARITHMETIC)
            if operator in "+-":
                right = self.value(depth - 1)
            else:
                right = str(choose.choice([1, -1, 3, -4, 10] if operator == "bitShift:" else [1, 2, 3, 7, -3, 15]))
            return f"({self.value(depth - 1)} {operator} {right})"
        if kind == 8:
            return f"({self.condition(depth - 1)} ifTrue: [{self.value(depth - 1)}] ifFalse: [{self.value(depth - 1)}])"
        if kind == 9 and self.level:
            name, count = choose.choice(METHODS[: self.level])
            receiver = choose.choice(["self", "self", "self", "other", "super"])
            return f"({receiver} {message(name, [self.value(depth - 1) for _ in range(count)])})"
        if kind == 10:
            return f"({self.value(depth - 1)} limit)"
        return choose.choice(SLOTS + [self.name()])

    def condition(self, depth):
        kind = choose.randrange(10)
        if kind < 7:
            return f"{self.value(depth - 1)} {choose.choice(COMPARISONS)} {self.value(depth - 1)}"
        if kind == 7:
            return f"({self.condition(depth - 1)}) and: [{self.condition(depth - 1)}]"
        if kind == 8:
            return f"{self.value(depth - 1)} isNil"
        return f"({self.condition(depth - 1)}) not"

    def statements(self, depth, count):
        return ".  ".join(self.statement(depth) for _ in range(count))

    def statement(self, depth):
        kind = choose.randrange(16)
        target = choose.choice(self.variables)
        if kind == 12 and self.in_kept:
            kind = 13
        if depth <= 0 or kind < 5:
            return f"{target} := {self.value(2)}"
        if kind < 7:
            return f"{choose.choice(SLOTS)} := {self.value(2)}"
        if kind == 7:
            return f"({self.condition(2)}) ifTrue: [{self.statements(depth - 1, 2)}]"
        if kind == 8:
            return f"({self.condition(2)}) ifTrue: [{self.statements(depth - 1, 1)}] ifFalse: [{self.statements(depth - 1, 2)}]"
        if kind in (9, 10):
            each = Names.new()
            collection = f"1 to: {choose.randrange(8)}" if kind == 9 else "items"
            return f"{collection} do: [:{each} | {self.inner(constants=[each]).statements(depth - 1, 2)}]"
        if kind == 11:
            own = Names.new()
            block = self.inner(variables=[own], in_kept=True)
            return f"keep := [| {own} | {own} := {self.value(1)}.  {block.statements(depth - 1, 1)}.  {own}]"
        if kind == 12:
            return f"{target} := keep value limit"
        if kind == 13:
            return f"{target} := items inject: {self.value(1)} into: [:a :b | (a + b) limit]"
        if kind == 14:
            return f"({self.condition(1)}) ifTrue: [^({self.value(1)})]"
        index = choose.choice(["n0", "n1"])
        return f"{index} := 0.  [{index} < {choose.randrange(9)}] whileTrue: [{index} := {index} + 1.  {self.statements(0, 2)}]"


def method(family, level):
    name, count = METHODS[level]
    parameters = ["x", "y"][:count]
    function = Function(["t", "u"], parameters, level)
    body = "".join(f"    {function.statement(3)}.\n" for _ in range(choose.randrange(2, 6)))
    return (f"{family} {message(name, parameters)}\n[\n    | t u n0 n1 |\n    t := {constant()}.  u := {constant()}.\n"
            f"{body}    ^({function.value(2)})\n]\n")


print("""{ import: st80 }

Object limit		[ ^self ]
SmallInteger limit	[ ^self bitAnd: 1048575 ]
Integer limit		[ ^self \\\\ 1000003 ]
Float limit		[ ^self > 1.0e6 ifTrue: [2.5] ifFalse: [self < -1.0e6 ifTrue: [-2.5] ifFalse: [self]] ]

A : Object ( p q other items keep )
B : A ()
C : A ( z )

A other: anObject
[
    other := anObject.
    p := 1.
    q := 2.
    items := OrderedCollection new add: 3; add: 4; add: 5; yourself.
    keep := [7]
]
""")
for family in FAMILIES:
    for level in range(len(METHODS)):
        if family == "A" or choose.random() < 0.5:
            print(method(family, level))

# After a full stack, the depth of the calls has an effect, and that is not the same in all modes.
print("""A round: k
[
    | answer |
    answer := [self m3: k and: k \\\\ 3] onError: [:e | e kind == #stackOverflow ifTrue: [e] ifFalse: [e kind asString]].
    k = 17 ifTrue: [items := #(1 2 3)].
    k = 23 ifTrue: [p := 1.5].
    k = 29 ifTrue: [q := nil].
    k = 31 ifTrue: [items add: 'text'].
    k = 37 ifTrue: [p := 9223372036854775800.  q := 1].
    k = 41 ifTrue: [A _vtable methodAt: #m0 put: [42]].
    answer println.
    p print.  ' ' put.  q println
]

[
    | a b c |
    a := A new.  b := B new.  c := C new.
    a other: b.  b other: c.  c other: a.
    1 to: 45 do: [:k | a round: k.  b round: k.  k \\\\ 3 = 0 ifTrue: [c round: k]]
]""")
