" String.st -- support for strings of bytes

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

{ import: ByteArray }
{ import: Character }

{ include <string.h> }

"The elements of a String are Characters from 0 to 255.  A literal String is not protected: if a
 program stores into it, the literal changes."

{
  static struct bn_selector *text(oop object)	{ return (struct bn_selector *)object; }

  static int compare(oop a, oop b)
  {
    size_t size= text(a)->size < text(b)->size ? text(a)->size : text(b)->size;
    int order= memcmp(text(a)->elements, text(b)->elements, size);
    return order ? order : (text(a)->size > text(b)->size) - (text(a)->size < text(b)->size);
  }
}

String species	[ ^String ]

Object isString	[ ^false ]
String isString	[ ^true ]

String isByteArray	[ ^false ]

String new: anInteger
[
    { if (bn_isInteger(v_anInteger) && bn_integerValue(v_anInteger) >= 0) return bn_text(0, (size_t)bn_integerValue(v_anInteger)); }.
    ^self primitiveFailed
]

String at: anInteger
[
    { uint64_t offset= bn_isInteger(v_anInteger) ? (uint64_t)bn_integerValue(v_anInteger) - 1 : UINT64_MAX;
      if (offset < text(v_self)->size) return bn_character((unsigned char)text(v_self)->elements[offset]); }.
    ^self errorNoSuchElement
]

String asInteger	"decimal, or nil if I am not a number"
[
    | n negative |
    negative := self size > 1 and: [self first = $-].
    n := 0.
    self isEmpty ifTrue: [^nil].
    self doWithIndex: [:c :i |
	(i = 1 and: [negative]) ifFalse:
	   [c isDigit ifFalse: [^nil].
	    n := n * 10 + c digitValue]].
    ^negative ifTrue: [n negated] ifFalse: [n]
]

String at: anInteger put: aCharacter
[
    aCharacter isCharacter ifFalse: [^self errorImproperStore].
    self byteAt: anInteger put: aCharacter value.
    ^aCharacter
]

String asString		[]
String asUppercase	[ ^self collect: [:char | char asUppercase] ]
String asLowercase	[ ^self collect: [:char | char asLowercase] ]

String =  aString	{ return bn_boolean(v_self == v_aString || (bn_isKindOf(v_aString, t_String) && !compare(v_self, v_aString))); }
String <  aString	{ return bn_boolean(bn_isKindOf(v_aString, t_String) && compare(v_self, v_aString) <  0); }
String <= aString	{ return bn_boolean(bn_isKindOf(v_aString, t_String) && compare(v_self, v_aString) <= 0); }
String >  aString	{ return bn_boolean(bn_isKindOf(v_aString, t_String) && compare(v_self, v_aString) >  0); }
String >= aString	{ return bn_boolean(bn_isKindOf(v_aString, t_String) && compare(v_self, v_aString) >= 0); }

String asByteArray	{ return bn_byteArray(text(v_self)->elements, text(v_self)->size); }

String printOn: aStream
[
    aStream nextPut: $'; nextPutAll: self; nextPut: $'
]
