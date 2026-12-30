{ import: st80 }
{ import: CType }
{ import: JoltInstruction }

"The rules of a processor and its system for the arguments and the result of a C function.

 I make the JoltParts for one type of function.  Each argument has a place in the image, which is a
 number of words in the frame.  In a call, the caller writes the arguments there.  If C is the
 caller, the function reads them from there."

CConvention : Object (
    incoming		"true if C calls the function"
    arguments		"the parts of the arguments"
    results		"the parts of the result"
    offsets		"the place of each argument in the image"
    indirect		"for each argument, true if its place holds the address of the value"
    resultOffset	"the place of the result in the image"
    resultAddress	"the place of the address for the result, or nil"
    imageSize stackSize
    integers floats	"the number of registers in use"
)

CConvention new
[
    self := super new.
    arguments := OrderedCollection new.
    results := OrderedCollection new.
    offsets := OrderedCollection new.
    indirect := OrderedCollection new.
    imageSize := stackSize := integers := floats := 0.
]

CConvention arguments		[ ^arguments ]
CConvention results		[ ^results ]
CConvention offsets		[ ^offsets ]
CConvention indirect		[ ^indirect ]
CConvention resultOffset	[ ^resultOffset ]
CConvention resultAddress	[ ^resultAddress ]
CConvention imageSize		[ ^imageSize ]
CConvention stackSize		[ ^stackSize ]

"types: the types of all arguments.  The arguments after the first fixed ones are for the ... of the
 function."

CConvention calling: types fixed: fixed result: aType
[
    ^self new plan: types fixed: fixed result: aType incoming: false
]

CConvention calledWith: types result: aType
[
    ^self new plan: types fixed: types size result: aType incoming: true
]

CConvention plan: types fixed: fixed result: aType incoming: aBoolean
[
    incoming := aBoolean.
    resultOffset := self reserve: aType size.
    aType isVoid ifFalse: [self planResult: aType].
    types doWithIndex: [:type :index |
	type alignment > 8 ifTrue: [^self error: 'no call can pass a value with this alignment: ', type asString].
	index > fixed ifTrue: [self beginVariadic].
	self planArgument: type]
]

CConvention reserve: bytes
[
    | offset |
    offset := imageSize.
    imageSize := offset + (bytes + 7 // 8 * 8).
    ^offset
]

CConvention beginVariadic	[]

"---- parts ----"

CConvention integer: number offset: offset	[ ^arguments add: (JoltPart place: #integer number: number size: 8 offset: offset) ]
CConvention float: number size: bytes offset: offset	[ ^arguments add: (JoltPart place: #float number: number size: bytes offset: offset) ]

"The stack holds copies of small numbers and of whole structures."

CConvention stack: bytes offset: offset	[ ^self stack: bytes offset: offset alignment: (bytes min: 8) ]

CConvention stack: bytes offset: offset alignment: align
[
    | first done |
    first := self stackPlaceFor: bytes alignment: align.
    done := 0.
    #(8 4 2 1) do: [:size |
	[bytes - done >= size]
	    whileTrue:
	       [arguments add: (JoltPart place: #stack number: first + done size: size offset: offset + done).
		done := done + size]].
    ^arguments last
]

CConvention stackPlaceFor: bytes alignment: align
[
    | place |
    place := stackSize.
    stackSize := place + (bytes + 7 // 8 * 8).
    ^place
]

"The value goes to C as an address: of the copy in the image, or that C gives."

CConvention place: type
[
    indirect add: false.
    ^offsets add: (self reserve: type size)
]

CConvention placeAddress: type
[
    indirect add: incoming.
    ^offsets add: (self reserve: (incoming ifTrue: [8] ifFalse: [type size]))
]

CConvention address: aPart	[ incoming ifFalse: [aPart beAddress] ]

"The function writes the result to an address from the caller."

CConvention resultPlace
[
    incoming ifFalse: [^resultOffset].
    ^resultAddress := self reserve: 8
]

CConvention result: place number: number size: bytes offset: offset
[
    results add: (JoltPart place: place number: number size: bytes offset: resultOffset + offset)
]


"---- arm64 ----"

ARM64Convention : CConvention ()

ARM64Convention planArgument: type
[
    | kind |
    kind := type resolved.
    kind isStructure ifTrue: [^self planStructure: type].
    (kind isFloat and: [floats < 8])
	ifTrue: [self float: floats size: type size offset: (self place: type).  ^floats := floats + 1].
    (kind isFloat not and: [integers < 8])
	ifTrue: [self integer: integers offset: (self place: type).  ^integers := integers + 1].
    self stack: type size offset: (self place: type)
]

ARM64Convention planStructure: type
[
    | parts words |
    parts := self floatsIn: type.
    parts notNil
	ifTrue:
	   [floats + parts size > 8 ifTrue: [floats := 8.  ^self stack: type size offset: (self place: type) alignment: type alignment].
	    words := self place: type.
	    ^parts do: [:each | self float: floats size: each key size offset: words + each value.  floats := floats + 1]].
    type size > 16
	ifTrue:
	   [words := self placeAddress: type.
	    integers = 8 ifTrue: [^self address: (self stack: 8 offset: words)].
	    self address: (self integer: integers offset: words).
	    ^integers := integers + 1].
    words := type size + 7 // 8.
    integers + words > 8 ifTrue: [integers := 8.  ^self stack: words * 8 offset: (self place: type)].
    parts := self place: type.
    0 to: words - 1 do: [:i | self integer: integers offset: i * 8 + parts.  integers := integers + 1]
]

"One to four floating-point numbers of the same size, or nil"

ARM64Convention floatsIn: type
[
    | parts |
    parts := OrderedCollection new.
    type scalarsFrom: 0 do: [:scalar :offset |
	(scalar isFloat and: [parts size < 4 and: [parts isEmpty or: [parts first key size = scalar size]]]) ifFalse: [^nil].
	parts add: (Association withKey: scalar value: offset)].
    ^parts isEmpty ifFalse: [parts]
]

ARM64Convention planResult: type
[
    | parts |
    type resolved isStructure
	ifFalse: [^self result: (type resolved isFloat ifTrue: [#float] ifFalse: [#integer]) number: 0 size: (type resolved isFloat ifTrue: [type size] ifFalse: [8]) offset: 0].
    parts := self floatsIn: type.
    parts notNil
	ifTrue: [^parts doWithIndex: [:each :i | self result: #float number: i - 1 size: each key size offset: each value]].
    type size > 16 ifTrue: [^self address: (self integer: 8 offset: self resultPlace)].
    0 to: type size - 1 // 8 do: [:i | self result: #integer number: i size: 8 offset: i * 8]
]


"On Apple systems, a small argument on the stack uses only its size.  Arguments for ... are always on
 the stack, in words."

AppleConvention : ARM64Convention ( variadic )

AppleConvention beginVariadic	[ variadic := true.  integers := floats := 8 ]

AppleConvention stackPlaceFor: bytes alignment: align
[
    | place |
    place := self round: stackSize to: (variadic notNil ifTrue: [8] ifFalse: [align]).
    stackSize := place + (variadic notNil ifTrue: [self round: bytes to: 8] ifFalse: [bytes]).
    ^place
]

CConvention round: n to: unit	[ ^n + unit - 1 // unit * unit ]


"---- x86_64: System V ----"

SystemVConvention : CConvention ()

SystemVConvention integerRegisters	[ ^#(7 6 2 1 8 9) ]		"rdi rsi rdx rcx r8 r9"

SystemVConvention nextInteger: offset
[
    integers := integers + 1.
    ^self integer: (self integerRegisters at: integers) offset: offset
]

SystemVConvention nextFloat: offset size: bytes
[
    floats := floats + 1.
    ^self float: floats - 1 size: bytes offset: offset
]

SystemVConvention planArgument: type
[
    | place words needed |
    place := self place: type.
    type resolved isStructure
	ifFalse:
	   [type resolved isFloat
		ifTrue:  [floats < 8 ifTrue: [^self nextFloat: place size: type size]]
		ifFalse: [integers < 6 ifTrue: [^self nextInteger: place]].
	    ^self stack: (type resolved isFloat ifTrue: [type size] ifFalse: [8]) offset: place].
    words := self classesOf: type.
    words isNil ifTrue: [^self stack: (self round: type size to: 8) offset: place].
    needed := words inject: 0 into: [:n :isFloat | isFloat ifTrue: [n + 1] ifFalse: [n]].
    (floats + needed > 8 or: [integers + words size - needed > 6]) ifTrue: [^self stack: words size * 8 offset: place].
    words doWithIndex: [:isFloat :i |
	isFloat ifTrue: [self nextFloat: i - 1 * 8 + place size: 8] ifFalse: [self nextInteger: i - 1 * 8 + place]]
]

"For each word of the structure: true if it contains only floating-point numbers.  nil if the
 structure goes through memory."

SystemVConvention classesOf: type
[
    | words |
    type size > 16 ifTrue: [^nil].
    words := OrderedCollection new.
    type size + 7 // 8 timesRepeat: [words add: true].
    type scalarsFrom: 0 do: [:scalar :offset |
	offset \\ scalar alignment = 0 ifFalse: [^nil].
	scalar isFloat ifFalse: [words at: offset // 8 + 1 put: false]].
    ^words
]

SystemVConvention planResult: type
[
    | words float integer |
    type resolved isStructure
	ifFalse: [^self result: (type resolved isFloat ifTrue: [#float] ifFalse: [#integer]) number: 0 size: (type resolved isFloat ifTrue: [type size] ifFalse: [8]) offset: 0].
    words := self classesOf: type.
    words isNil
	ifTrue:
	   [self address: (self nextInteger: self resultPlace).
	    ^incoming ifTrue: [results add: (JoltPart place: #integer number: 0 size: 8 offset: resultAddress)]].
    float := integer := 0.
    words doWithIndex: [:isFloat :i |
	isFloat
	    ifTrue:  [self result: #float number: float size: 8 offset: i - 1 * 8.  float := float + 1]
	    ifFalse: [self result: #integer number: integer size: 8 offset: i - 1 * 8.  integer := 2]]
]


"The rules for this computer"

HostConvention := [ | name | { v_name= bn_intern(
#if defined(__APPLE__) && defined(__aarch64__)
  "apple"
#elif defined(__aarch64__)
  "arm64"
#else
  "x86_64"
#endif
); }.
    name == #apple ifTrue: [AppleConvention] ifFalse: [name == #arm64 ifTrue: [ARM64Convention] ifFalse: [SystemVConvention]] ]
