" LiteralNode.st -- nodes for the literals
  Copyright (c) 2005 Ian Piumarta
  All rights reserved.

  Permission is hereby granted, free of charge, to any person obtaining a
  copy of this software and associated documentation files (the 'Software'),
  to deal in the Software without restriction, including without limitation
  the rights to use, copy, modify, merge, publish, distribute, and/or sell
  copies of the Software, and to permit persons to whom the Software is
  furnished to do so, provided that the above copyright notice(s) and this
  permission notice appear in all copies of the Software and that both the
  above copyright notice(s) and this permission notice appear in supporting
  documentation.

  THE SOFTWARE IS PROVIDED 'AS IS'.  USE ENTIRELY AT YOUR OWN RISK.

  Changed for birnam in 2026.
"

{ import: ParseNode }

"I represent a literal.  Literals with equal values, in the same method, share one object."

LiteralNode : ParseNode (
    value	"the value, or an Array of nodes"
    tag		"a number unique to me"
)

LiteralNode withValue: anObject position: aPosition
[
    self := self withPosition: aPosition.
    value := anObject.
]

LiteralNode value		[ ^value ]
LiteralNode tag			[ ^tag ]

LiteralNode hash		[ ^value hash ]
LiteralNode = aNode		[ ^self family == aNode family and: [value = aNode value] ]

LiteralNode encode: encoder
[
    tag := encoder encodeLiteral: self.
    location := encoder push.
]

LiteralNode generate: gen		[ gen loadLiteral: tag location: location ]
LiteralNode genDeclaration: gen		[ gen declareLiteral: tag ]
LiteralNode genInitialisation: gen	[ gen initialiseLiteral: tag with: (self construct: gen) ]


IntegerNode : LiteralNode ()

IntegerNode fromString: aString position: aPosition
[
    "Digits, with an optional sign and radix: -12 16rFF 0xFF."
    | digits base mark integer |
    digits := aString.
    base := 10.
    (digits first = $- or: [digits first = $+]) ifTrue: [digits := digits copyFrom: 2].
    (digits beginsWith: '0x')
	ifTrue:  [base := 16.  digits := digits copyFrom: 3]
	ifFalse:
	   [mark := digits indexOf: $r.
	    mark > 1
		ifTrue:
		   [base := self value: (digits copyFrom: 1 to: mark - 1) base: 10.
		    digits := digits copyFrom: mark + 1]].
    (base notNil and: [base between: 2 and: 36]) ifTrue: [integer := self value: digits base: base].
    integer isNil ifTrue: [^self error: 'illegal integer constant: ', aString].
    ^self withValue: (aString first = $- ifTrue: [integer negated] ifFalse: [integer]) position: aPosition
]

IntegerNode value: digits base: base		"nil if the digits are not correct"
[
    | integer |
    digits isEmpty ifTrue: [^nil].
    integer := 0.
    digits do: [:char |
	((char isLetter or: [char isDigit]) and: [char digitValue between: 0 and: base - 1]) ifFalse: [^nil].
	integer := integer * base + char digitValue].
    ^integer
]

IntegerNode isNumeric		[ ^true ]

IntegerNode encode: encoder
[
    value isSmallInteger ifFalse: [^encoder error: 'integer does not fit in 64 bits: ', value asString at: position].
    ^super encode: encoder
]

IntegerNode construct: gen
[
    ^value = SmallInteger minVal
	ifTrue:  ['bn_integer(INT64_MIN)']
	ifFalse: ['bn_integer(', value asString, 'LL)']
]


FloatNode : LiteralNode ()		"the value is the source text"

FloatNode isNumeric		[ ^true ]
FloatNode construct: gen	[ ^'bn_float(', value, ')' ]


CharacterNode : LiteralNode ()

CharacterNode isNumeric		[ ^true ]
CharacterNode construct: gen	[ ^'bn_character(', value value asString, ')' ]


StringNode : LiteralNode ()

StringNode construct: gen	[ ^'bn_text(', (gen cString: value), ', ', value size asString, ')' ]


SymbolNode : LiteralNode ()

SymbolNode encode: encoder
[
    (value includes: $\000) ifTrue: [^encoder error: 'a symbol cannot contain the character 0' at: position].
    ^super encode: encoder
]

SymbolNode construct: gen	[ ^'bn_intern(', (gen cString: value), ')' ]


ByteArrayNode : LiteralNode ()		"the value is a String"

ByteArrayNode construct: gen	[ ^'bn_byteArray(', (gen cString: value), ', ', value size asString, ')' ]


WordArrayNode : LiteralNode ()

WordArrayNode encode: encoder	[ ^encoder error: '#{ ... } is not supported' at: position ]


ArrayNode : LiteralNode ()

ArrayNode encode: encoder
[
    value do: [:element | element encode: encoder.  encoder pop].
    ^super encode: encoder
]

ArrayNode construct: gen	[ ^gen vector: (value collect: [:element | 'l_', element tag asString]) ]
