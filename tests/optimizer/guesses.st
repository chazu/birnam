{ import: st80 }

"What the optimizer guesses, and what happens if a guess becomes wrong while the code runs.  All modes
 must print the same."

Animal : Object ( weight count )

Animal weight		[ ^weight ]
Animal weight: w	[ weight := w ]
Animal noise		[ ^1 ]
Animal twice		[ ^self noise + self noise ]
Animal add: n		[ count := (count ifNil: [0]) + n.  ^count ]

Bird : Animal ()
Bird noise		[ ^10 ]

Trial : Object ( last )

"---- a method changes while the code runs that contains it ----"

Trial change: at
[
    | sum |
    sum := 0.
    1 to: 100 do: [:i | sum := sum + (self step: i at: at)].
    ^sum
]

Trial step: i at: at
[
    i = at ifTrue: [Animal _vtable methodAt: #noise put: [ 1000 ]].
    ^Animal twice
]

"---- numbers that do not fit, and other types ----"

Trial power: base to: n		[ | r | r := 1.  n timesRepeat: [r := r * base].  ^r ]
Trial sum: aCollection		[ | sum | sum := 0.  aCollection do: [:each | sum := sum + each].  ^sum ]
Trial down: n from: a		[ | r | r := a.  n timesRepeat: [r := r - 1].  ^r ]
Trial divide: a by: b		[ ^OrderedCollection new add: a // b; add: a \\ b; add: (a bitAnd: b); add: (a bitOr: b); add: (a bitXor: b); yourself ]
Trial shift: a by: n		[ ^OrderedCollection new add: (a bitShift: n); add: (a bitShift: 3); add: (a bitShift: -2); add: (a bitShift: 62); yourself ]
Trial compare: a with: b
[
    ^OrderedCollection new add: a < b; add: a <= b; add: a = b; add: a ~= b; add: a >= b; add: a > b; add: (a < b) == true; yourself
]

"---- blocks ----"

Trial find: x in: aCollection	[ aCollection do: [:each | each = x ifTrue: [^'found ', each printString]].  ^'missing' ]
Trial nested: n
[
    | total |
    total := 0.
    1 to: n do: [:i | 1 to: i do: [:j | j = 7 ifTrue: [^total].  total := total + (i * j)]].
    ^total
]
Trial makers
[
    | blocks shared |
    blocks := OrderedCollection new.
    shared := 0.
    1 to: 5 do: [:i | | own |  own := i * 10.  blocks add: [shared := shared + 1.  own := own + shared.  own]].
    shared := 100.
    blocks do: [:each | each value].
    shared := shared + 1000.
    ^(blocks collect: [:each | each value]) add: shared; yourself
]
Trial call: aBlock		[ last := aBlock.  ^aBlock value ]
Trial changes: n
[
    | x |
    x := 0.
    1 to: n do: [:i | x := x + 1.  self call: [x := x * 2].  x := x bitAnd: 65535].
    last value.
    ^x
]
Trial same: aBlock with: other	[ ^(1 to: 3) isNil ifFalse: [(aBlock value: 1) + (other value: 1)] ]
Trial make: n			[ | v |  v := n.  ^[:x | v := v + x] ]
Trial two
[
    | a b |
    a := self make: 10.  b := self make: 20.
    ^(a value: 1) + (b value: 1) + (a value: 1)
]
Trial recurse: n with: aBlock
[
    | local |
    local := n.
    n = 0 ifTrue: [^aBlock value].
    ^self recurse: n - 1 with: [local := local + 1.  local + aBlock value]
]

"---- slots ----"

Trial weights: animals		[ | w |  w := 0.  animals do: [:each | each add: 1.  w := w + each weight].  ^w ]

"---- errors ----"

Trial fail: n
[
    | sum |
    sum := 0.
    1 to: n do: [:i | sum := i = 40 ifTrue: [sum foo: i] ifFalse: [sum + i]].
    ^sum
]
Trial handled: n		[ ^[self fail: n] onError: [:e | e line printString, ' ', e selector asString] ]
Trial index: i			[ ^#(1 2 3) at: i ]
Trial noBoolean: x		[ ^(x > 3 ifTrue: ['more'] ifFalse: ['less']) ]
Trial discard: n		[ 1 to: n do: [:i | #(1 2 3) at: i].  ^'not here' ]

"---- each with enough calls ----"

Trial repeat: n do: aBlock	[ | r |  1 to: n do: [:i | r := aBlock value].  ^r ]

[
    | t bird animals r |
    t := Trial new.
    1 to: 30 do: [:i | t change: 0].
    (t change: 50) println.
    (t change: 0) println.
    Animal _vtable methodAt: #noise put: [ 1 ].
    (t change: 0) println.

    'numbers' putln.
    (t repeat: 30 do: [t power: 3 to: 20]) println.
    (t power: 3 to: 50) println.
    (t power: -7 to: 41) println.
    (t power: 2 to: 64) println.
    (t repeat: 30 do: [t sum: #(1 2 3)]) println.
    (t sum: #(1 2 3.5 4)) println.
    (t sum: (Array with: SmallInteger maxVal with: 1 with: -1)) println.
    (t repeat: 30 do: [t down: 5 from: 3]) println.
    (t down: 5 from: SmallInteger minVal + 2) println.
    #(7 -7) do: [:a | #(2 -2 5 8) do: [:b | (t repeat: 10 do: [t divide: a by: b]) println]].
    #(1 -1 1000 -1000) do: [:a | #(0 1 40 63 64 -1 -63 -64) do: [:n | (t repeat: 10 do: [t shift: a by: n]) println]].
    #(1 2 3) do: [:a | (t repeat: 10 do: [t compare: a with: 2]) println].
    (t compare: 2.5 with: 2) println.
    (t compare: 100000 with: 99999 + 1) println.

    'blocks' putln.
    (t repeat: 30 do: [t find: 3 in: #(1 2 3 4)]) putln.
    (t find: 9 in: #(1 2 3 4)) putln.
    (t find: 3 in: (OrderedCollection new add: 3; yourself)) putln.
    (t repeat: 30 do: [t nested: 5]) println.
    (t nested: 50) println.
    (t repeat: 10 do: [t makers]) println.
    (t repeat: 20 do: [t changes: 9]) println.
    (t repeat: 20 do: [t two]) println.
    (t repeat: 20 do: [t recurse: 6 with: [5]]) println.

    'families' putln.
    bird := Bird new.
    animals := OrderedCollection new add: (Animal new weight: 5); add: (bird weight: 7); add: (Animal new weight: 1); yourself.
    (t repeat: 30 do: [t weights: animals]) println.
    (t repeat: 30 do: [animals first twice]) println.
    (t repeat: 30 do: [bird twice]) println.
    bird _own.
    bird _vtable methodAt: #noise put: [ 7 ].
    (t repeat: 5 do: [bird twice]) println.
    Bird new twice println.
    Animal _addSlot: #colour.
    animals first _slotAt: #colour put: #red.
    (t weights: animals) println.
    Animal _vtable methodAt: #_slotAt: put: [:name | 3 ].
    (t weights: animals) println.
    Animal _vtable _removeMethod: #_slotAt:.
    (t weights: animals) println.

    'errors' putln.
    (t repeat: 30 do: [t fail: 9]) println.
    (t repeat: 5 do: [t handled: 60]) println.
    (t repeat: 30 do: [t index: 2]) println.
    (t index: 4) message putln.
    (t index: nil) kind putln.
    (t repeat: 20 do: [t noBoolean: 4]) putln.
    (t noBoolean: nil) selector putln.
    (t noBoolean: 3.5) putln.
    (t repeat: 5 do: [t discard: 3]) putln.
    (t discard: 4) message putln.
    t fail: 60
]
