" Symbol.st -- hashed Strings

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

{ import: String }

{ include <string.h> }

"A Symbol is a _selector of the kernel.  Two Symbols with the same characters are the same object,
 so a Symbol cannot change."

{ static struct bn_selector *text(oop object)	{ return (struct bn_selector *)object; } }

Symbol clone			[]
Symbol new: anInteger		[ ^String new: anInteger ]

Symbol intern: aString
[
    { if (bn_isKindOf(v_aString, bn_vtable(v_self))) return v_aString;
      if (bn_isBytes(v_aString) && !memchr(text(v_aString)->elements, 0, text(v_aString)->size)) return bn_intern(text(v_aString)->elements); }.
    ^self primitiveFailed
]

Object isSymbol			[ ^false ]
Symbol isSymbol			[ ^true ]

String asSymbol			[ ^Symbol intern: self ]
Symbol asString			{ return bn_text(text(v_self)->elements, text(v_self)->size); }

Symbol identityHash		[ ^self hash ]		"this gives the tables an order that does not depend on addresses"

Symbol , aString		[ ^self asString , aString ]

Symbol byteAt: anInteger put: aByte				[ ^self errorImmutable ]
Symbol wordAt: anInteger put: aWord				[ ^self errorImmutable ]
Symbol replaceFrom: first to: last with: aCollection startingAt: offset	[ ^self errorImmutable ]

Symbol printOn: aStream
[
    | plain |
    plain := self notEmpty and: [(self first isDigit) not].
    self do: [:char | (char isLetter or: [char isDigit or: [char = $_ or: [char = $:]]]) ifFalse: [plain := false]].
    plain
	ifTrue:  [aStream nextPut: $#; nextPutAll: self]
	ifFalse: [aStream nextPutAll: '#'''; nextPutAll: self; nextPut: $']
]
