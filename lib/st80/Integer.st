" Integer.st -- support for integer arithmetic

  Copyright (c) 2005, 2006 Ian Piumarta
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

{ import: Number }

Object  isInteger	[ ^false ]
Integer isInteger	[ ^true ]

Integer asInteger	[]
Integer truncated	[]
Integer normalize	[]

Integer / aNumber
[
    aNumber isInteger ifFalse: [^aNumber adaptToInteger: self andSend: #/].
    aNumber = 0 ifTrue: [^self errorDivisionByZero].
    ^(Fraction numerator: self denominator: aNumber) reduced
]

Integer = aNumber
[
    aNumber isInteger ifTrue: [^false].		"SmallInteger and LargePositiveInteger compare their own values"
    aNumber isNumber ifFalse: [^false].
    ^aNumber adaptToInteger: self andSend: #=
]

Integer printOn: aStream radix: radix
[
    self < 0 ifTrue: [aStream nextPut: $-.  ^self negated printOn: aStream radix: radix].
    self >= radix ifTrue: [self // radix printOn: aStream radix: radix].
    aStream nextPut: (Character digitValue: self \\ radix).
]

Integer readFrom: aStream base: base
[
    | negative value |
    negative := false.
    value := 0.
    aStream peek = $+
	ifTrue: [aStream skip: 1]
	ifFalse:
	    [aStream peek = $-
                 ifTrue: [negative := negative not.
                          aStream skip: 1]].
    [aStream atEnd]
	whileFalse:
	    [| digit |
	     digit := aStream next.
	     digit = $r
		 ifTrue:
		     [value < 2 ifTrue: [self error: 'illegal radix in integer constant'].
		      base := value.
		      value := 0]
		 ifFalse:
		     [digit := digit digitValue.
		      (digit < 0 or: [digit >= base]) ifTrue: [self error: 'illegal digit in integer constant: ', aStream contents].
		      value := value * base + digit]].
    ^negative ifTrue: [value negated] ifFalse: [value]
]
