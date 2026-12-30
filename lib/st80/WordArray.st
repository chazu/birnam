" WordArray.st -- arrayed collections of words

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

{ import: ArrayedCollection }
{ import: ByteArray }

"An element has 32 bits.  It can be any integer from -(1 << 31) to (1 << 32) - 1.  at: answers the
 element without a sign, and integerAt: answers it with a sign."

WordArray species	[ ^WordArray ]

WordArray new: anInteger
[
    self := self _new.
    bytes := ByteArray new: anInteger * 4.
]

Object     isWordArray	[ ^false ]
WordArray  isWordArray	[ ^true ]

WordArray bytes				[ ^bytes ]
WordArray size				[ ^bytes size // 4 ]
WordArray at: anInteger			[ ^bytes wordAt: anInteger ]
WordArray at: anInteger put: aWord	[ ^bytes wordAt: anInteger put: aWord ]

WordArray integerAt: anInteger
[
    | word |
    word := self at: anInteger.
    ^word < 0x80000000 ifTrue: [word] ifFalse: [word - 0x100000000]
]

WordArray printOn: aStream
[
    aStream nextPutAll: '#{'.
    self do: [:element | element printOn: aStream] separatedBy: [aStream space].
    aStream nextPut: $}
]
