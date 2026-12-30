" Number.st -- support for arithmetic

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

{ import: Magnitude }

Object isNumber		[ ^false ]
Number isNumber		[ ^true ]

Number // aNumber	[ ^(self / aNumber) floor ]
Number \\ aNumber	[ ^self - (self // aNumber * aNumber) ]
Number quo: aNumber	[ ^(self / aNumber) truncated ]

Number negative		[ ^self < 0 ]
Number negated		[ ^0 - self ]
Number abs		[ ^self < 0 ifTrue: [self negated] ifFalse: [self] ]
Number squared		[ ^self * self ]

Number floor
[
    | truncation |
    truncation := self truncated.
    self >= 0 ifTrue: [^truncation].
    ^self = truncation
	ifTrue:  [truncation]
	ifFalse: [truncation - 1]
]

Number raisedToInteger: anInteger
[
    | result factor |
    anInteger < 0 ifTrue: [^1 / (self raisedToInteger: anInteger negated)].
    result := 1.
    factor := self.
    [anInteger > 0]
	whileTrue:
	   [(anInteger bitAnd: 1) = 0 ifFalse: [result := result * factor].
	    (anInteger := anInteger bitShift: -1) = 0 ifFalse: [factor := factor * factor]].
    ^result
]

"If an operation has numbers of two kinds, the argument converts them and repeats the operation."

Number adaptToFloat: aFloat andSend: operator
[
    ^aFloat perform: operator with: self asFloat
]

Number printOn: aStream	[ ^self printOn: aStream radix: 10 ]

"---- counting ----"

Number to: limit do: unaryBlock
[
    | index |
    index := self.
    [index <= limit]
	whileTrue:
	   [unaryBlock value: index.
	    index := index + 1].
]

Number downTo: limit do: unaryBlock
[
    | index |
    index := self.
    [index >= limit]
	whileTrue:
	   [unaryBlock value: index.
	    index := index - 1].
]

Number to: limit by: step do: unaryBlock
[
    | index |
    index := self.
    step < 0
	ifTrue:  [[index >= limit] whileTrue: [unaryBlock value: index.  index := index + step]]
	ifFalse: [[index <= limit] whileTrue: [unaryBlock value: index.  index := index + step]].
]

Number timesRepeat: aBlock
[
    | count |
    count := self.
    [(count := count - 1) < 0] whileFalse: [aBlock value].
]
