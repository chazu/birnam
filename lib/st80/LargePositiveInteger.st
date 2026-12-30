" LargePositiveInteger.st -- support for arbitrary-precision integers

  Copyright (c) 2006 Ian Piumarta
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

{ import: Integer }
{ import: Float }

{ include <math.h> }

LargePositiveInteger : Integer ( bytes )

Object isLargePositiveInteger			[ ^false ]
LargePositiveInteger isLargePositiveInteger	[ ^true ]

LargePositiveInteger bytes [ ^bytes ]

LargePositiveInteger new: length
[
    self := super new.
    bytes := ByteArray new: length.
    bytes atAllPut: 0.
]

LargePositiveInteger withBytes: aByteArray
[
    self := super new.
    bytes := aByteArray.
]

"The nearest Float.  57 to 64 high bits go into an integer.  If any of the other bits is 1 then
 the low bit of the integer is set to 1, and the conversion to double rounds correctly."

LargePositiveInteger asFloat
[
    | digits |
    digits := bytes.
    {
	struct bn_selector *text= (struct bn_selector *)v_digits;
	uint64_t high= 0;
	int exponent= 0, rest= 0;
	size_t i= text->size;
	while (i--)
	  {
	    int byte= ((unsigned char *)text->elements)[i];
	    if (high >> 56) { exponent += 8;  rest |= byte; }
	    else	    high= high << 8 | (uint64_t)byte;
	  }
	return bn_float(ldexp((double)(high | (rest != 0)), exponent));
    }.
]

LargePositiveInteger at: index put: aByte
[
    ^bytes at: index put: aByte
]

LargePositiveInteger digitLength
[
    ^bytes size
]

LargePositiveInteger digitAt: index
[
    ^bytes size < index ifTrue: [0] ifFalse: [bytes at: index]
]

LargePositiveInteger digitAt: index put: value 
[
    ^bytes at: index put: value
]

LargePositiveInteger replaceFrom: fromIndex to: toIndex with: anInteger startingAt: startIndex
[
    fromIndex to: toIndex do: [:index |
	bytes at: index put: (anInteger digitAt: startIndex).
	startIndex := startIndex + 1].
]

LargePositiveInteger highBitOfMagnitude
[
    | realLength lastDigit |
    realLength := self digitLength.
    [(lastDigit := self digitAt: realLength) = 0]
	whileTrue:
	   [(realLength := realLength - 1) = 0
		ifTrue: [^0]].
    ^lastDigit highBitOfPositiveReceiver + (8 * (realLength - 1))
]

LargePositiveInteger normalize
[
    "Check for leading zeroes and return shortened copy if so"
    | sLen val len oldLen |
    len := oldLen := self digitLength.
    [len = 0 ifTrue: [^0].
     (self digitAt: len) = 0]
	whileTrue: [len := len - 1].
    "Now check if in SmallInteger range"
    sLen := SmallInteger maxVal digitLength.
    (len <= sLen and: [(self digitAt: sLen) <= (SmallInteger maxVal digitAt: sLen)])
	ifTrue:
	   [val := 0.
	    len downTo: 1 do: [:i | val := (val * 256) + (self digitAt: i)].
	    ^val].
    "Return self, or a shortened copy"
    ^len < oldLen
	ifTrue:  [self growTo: len]
	ifFalse: [self]
]

"A LargeInteger is never equal to a SmallInteger, because the results of all operations are normal."

LargePositiveInteger = anInteger
[
    ^anInteger isInteger
	and: [self negative == anInteger negative
	and: [(self digitCompare: anInteger) = 0]]
]

LargePositiveInteger hash
[
    ^bytes inject: 0 into: [:hash :byte | hash * 31 + byte bitAnd: 0x00FFFFFF]
]

LargePositiveInteger abs	[ ^self ]

LargePositiveInteger negative	[ ^false ]
