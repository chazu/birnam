" Character.st -- 8-bit ASCII characters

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

{ include <stdio.h> }

Character clone		[]

Character isCharacter	[ ^true ]
Object isCharacter	[ ^false ]

Character value: anInteger
[
    { int64_t value= bn_isInteger(v_anInteger) ? bn_integerValue(v_anInteger) : -1;
      if (value >= 0 && value <= 0x10FFFF) return bn_character(value); }.
    ^self primitiveFailed
]

Character value			{ return bn_integer(bn_characterValue(v_self)); }
Character asciiValue		[ ^self value ]
Character asInteger		[ ^self value ]

Character identityHash		[ ^self hash ]
Character hash			{ return bn_integer(bn_characterValue(v_self) * 6653); }
Character = aCharacter		{ return bn_boolean(bn_isCharacter(v_aCharacter) && bn_characterValue(v_self) == bn_characterValue(v_aCharacter)); }
Character < aCharacter		{ return bn_boolean(bn_isCharacter(v_aCharacter) && bn_characterValue(v_self) <  bn_characterValue(v_aCharacter)); }
Character > aCharacter		{ return bn_boolean(bn_isCharacter(v_aCharacter) && bn_characterValue(v_self) >  bn_characterValue(v_aCharacter)); }

Character asUppercase		[ ^(self between: $a and: $z) ifTrue: [Character value: self value - 32] ifFalse: [self] ]
Character asLowercase		[ ^(self between: $A and: $Z) ifTrue: [Character value: self value + 32] ifFalse: [self] ]
Character asString		[ ^String with: self ]

Character isLetter		[ ^(self between: $a and: $z) or: [self between: $A and: $Z] ]
Character isDigit		[ ^self between: $0 and: $9 ]

Character digitValue: anInteger
[
    ^self value: (anInteger < 10 ifTrue: [48] ifFalse: [87]) + anInteger
]

Character digitValue
{
    /* Answer 0-9 if the receiver is $0-$9, 10-35 if it is $A-$Z or $a-$z, and -1 otherwise.
       This is used to parse literal numbers of radix 2-36. */
    int64_t value= bn_characterValue(v_self);
    if (value >= '0' && value <= '9') return bn_integer(value - '0');
    if (value >= 'A' && value <= 'Z') return bn_integer(value - 'A' + 10);
    if (value >= 'a' && value <= 'z') return bn_integer(value - 'a' + 10);
    return bn_integer(-1);
}

Character put		{ fputc((int)bn_characterValue(v_self), stdout); }

Character printOn: aStream
[
    aStream nextPut: $$.
    (self between: $\040 and: $\176)
        ifTrue:  [aStream nextPut: self]
        ifFalse: [aStream nextPut: $\\.  self printOctalOn: aStream]
]

Character printOctalOn: aStream
[
    aStream
        nextPut: (Character digitValue: self asciiValue // 64 \\ 8);
        nextPut: (Character digitValue: self asciiValue //  8 \\ 8);
        nextPut: (Character digitValue: self asciiValue //  1 \\ 8).
]
