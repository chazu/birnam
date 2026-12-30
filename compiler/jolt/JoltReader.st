{ import: Object }
{ import: ReadStream }
{ import: WriteStream }
{ import: OrderedCollection }
{ import: Integer }
{ import: Symbol }

"I read S-expressions.  A list becomes an Array, a name a Symbol, and text a String.  A comment
 starts with a semicolon, and goes to the end of the line."

JoltReader : Object ( stream )

JoltReader on: aString
[
    self := self new.
    stream := aString readStream.
]

JoltReader read: aString		"exactly one form"
[
    | forms |
    forms := self readAll: aString.
    forms size = 1 ifFalse: [^self error: 'Jolt: one form is expected'].
    ^forms first
]

JoltReader readAll: aString		"an Array of forms"
[
    self := self on: aString.
    ^self formsUntilEnd: true
]

JoltReader skipSpace
[
    [stream atEnd] whileFalse:
       [stream peek = $; ifTrue: [[stream atEnd or: [stream peek = $\n]] whileFalse: [stream next]].
	stream atEnd ifTrue: [^self].
	stream peek value > 32 ifTrue: [^self].
	stream next].
]

JoltReader formsUntilEnd: isTop
[
    | forms |
    forms := OrderedCollection new.
    [self skipSpace.  stream atEnd or: [stream peek = $)]] whileFalse: [forms add: self form].
    stream atEnd = isTop ifFalse: [^self error: (isTop ifTrue: ['Jolt: there is a ) without a ('] ifFalse: ['Jolt: a ) is missing'])].
    stream next.
    ^forms asArray
]

JoltReader form
[
    stream peek = $( ifTrue: [stream next.  ^self formsUntilEnd: false].
    stream peek = $" ifTrue: [stream next.  ^self text].
    ^self word
]

JoltReader text
[
    | out char |
    out := String new writeStream.
    [stream atEnd ifTrue: [^self error: 'Jolt: the end of a string is missing'].
     (char := stream next) = $"]
	whileFalse:
	   [char = $\\ ifTrue: [char := self escaped].
	    out nextPut: char].
    ^out contents
]

JoltReader escaped
[
    | char |
    char := stream next.
    char = $n ifTrue: [^$\n].
    char = $t ifTrue: [^$\t].
    char = $r ifTrue: [^$\r].
    char = $0 ifTrue: [^$\000].
    ^char
]

JoltReader word
[
    | out |
    out := String new writeStream.
    [stream atEnd or: [stream peek value <= 32 or: ['();"' includes: stream peek]]] whileFalse: [out nextPut: stream next].
    out := out contents.
    ^(self integer: out) ifNil: [out asSymbol]
]

JoltReader integer: word		"nil if the word is a name"
[
    | digits base value |
    digits := word first = $- ifTrue: [word copyFrom: 2] ifFalse: [word].
    (digits notEmpty and: [digits first isDigit]) ifFalse: [^nil].
    base := 10.
    (digits beginsWith: '0x') ifTrue: [base := 16.  digits := digits copyFrom: 3].
    value := digits isEmpty ifTrue: [nil] ifFalse: [0].
    digits do: [:char |
	((char isLetter or: [char isDigit]) and: [char digitValue < base]) ifFalse: [^self error: 'Jolt: illegal integer ', word].
	value := value * base + char digitValue].
    (value isNil or: [value >= (1 bitShift: 64)]) ifTrue: [^self error: 'Jolt: illegal integer ', word].
    value > SmallInteger maxVal ifTrue: [value := value - (1 bitShift: 64)].	"the same 64 bits"
    ^word first = $- ifTrue: [value negated] ifFalse: [value]
]
