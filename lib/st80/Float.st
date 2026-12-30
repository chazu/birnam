" Float.st -- support for floating point arithmetic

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

{ include <math.h> }
{ include <stdio.h> }
{ include <stdlib.h> }
{ include <string.h> }

{ static double valueOf(oop number)	{ return bn_floatValue(number); } }

Float clone	[]

Float isFloat	[ ^true ]
Object isFloat	[ ^false ]

Float asFloat		[]
SmallInteger asFloat	{ return bn_float((double)bn_integerValue(v_self)); }
Float asInteger		[ ^self truncated ]

Float + aNumber
[
    { if (bn_isFloat(v_aNumber)) return bn_float(valueOf(v_self) + valueOf(v_aNumber)); }.
    ^aNumber adaptToFloat: self andSend: #+
]

Float - aNumber
[
    { if (bn_isFloat(v_aNumber)) return bn_float(valueOf(v_self) - valueOf(v_aNumber)); }.
    ^aNumber adaptToFloat: self andSend: #-
]

Float * aNumber
[
    { if (bn_isFloat(v_aNumber)) return bn_float(valueOf(v_self) * valueOf(v_aNumber)); }.
    ^aNumber adaptToFloat: self andSend: #*
]

Float / aNumber
[
    { if (bn_isFloat(v_aNumber)) return bn_float(valueOf(v_self) / valueOf(v_aNumber)); }.
    ^aNumber adaptToFloat: self andSend: #/
]

Float < aNumber
[
    { if (bn_isFloat(v_aNumber)) return bn_boolean(valueOf(v_self) < valueOf(v_aNumber)); }.
    ^aNumber adaptToFloat: self andSend: #<
]

Float <= aNumber
[
    { if (bn_isFloat(v_aNumber)) return bn_boolean(valueOf(v_self) <= valueOf(v_aNumber)); }.
    ^aNumber adaptToFloat: self andSend: #<=
]

Float = aNumber
[
    { if (bn_isFloat(v_aNumber)) return bn_boolean(valueOf(v_self) == valueOf(v_aNumber)); }.
    ^aNumber isNumber and: [aNumber adaptToFloat: self andSend: #=]
]

Float >= aNumber
[
    { if (bn_isFloat(v_aNumber)) return bn_boolean(valueOf(v_self) >= valueOf(v_aNumber)); }.
    ^aNumber adaptToFloat: self andSend: #>=
]

Float > aNumber
[
    { if (bn_isFloat(v_aNumber)) return bn_boolean(valueOf(v_self) > valueOf(v_aNumber)); }.
    ^aNumber adaptToFloat: self andSend: #>
]

"A Float has the same hash as an equal Integer."

Float hash
[
    { double d= valueOf(v_self);
      if (d != rint(d) || d - d != 0)
	{
	  uint64_t bits;
	  memcpy(&bits, &d, sizeof(bits));
	  return bn_integer((int64_t)((bits ^ bits >> 24 ^ bits >> 48) & 0x00FFFFFF));
	}
    }.
    ^self truncated hash
]

Float truncated
[
    | high low exponent |
    {
	double d= trunc(valueOf(v_self)), whole;
	int e;
	if (d >= -0x1p63 && d < 0x1p63) return bn_integer((int64_t)d);
	if (d - d == 0)			/* finite */
	  {
	    d= ldexp(frexp(d, &e), 27);	/* the 53 bits of the fraction, in two parts */
	    v_high=	bn_integer((int64_t)d);
	    v_low=	bn_integer((int64_t)ldexp(modf(d, &whole), 26));
	    v_exponent= bn_integer(e - 53);
	  }
    }.
    high isNil ifTrue: [^self primitiveFailed].
    ^high * 67108864 + low bitShift: exponent
]

Float fractionPart	{ double whole;  return bn_float(modf(valueOf(v_self), &whole)); }
Float exponent		{ int power;  frexp(valueOf(v_self), &power);  return bn_integer(power - 1); }
Float sin		{ return bn_float(sin(valueOf(v_self))); }
Float cos		{ return bn_float(cos(valueOf(v_self))); }
Float sqrt		{ return bn_float(sqrt(valueOf(v_self))); }
Float abs		{ return bn_float(fabs(valueOf(v_self))); }
Float negated		{ return bn_float(-valueOf(v_self)); }

Float timesTwoPower: anInteger
[
    { if (bn_isInteger(v_anInteger))
	{
	  int64_t power= bn_integerValue(v_anInteger);
	  return bn_float(ldexp(valueOf(v_self), power > 9999 ? 9999 : power < -9999 ? -9999 : (int)power));
	}
    }.
    ^self primitiveFailed
]

Float adaptToInteger: anInteger andSend: operator	[ ^anInteger asFloat perform: operator with: self ]
Float adaptToFraction: aFraction andSend: operator	[ ^aFraction asFloat perform: operator with: self ]

Float pi	[ ^3.14159265358979323846264338327950288419716939937510 ]

"The shortest text that gives the same number.  It always shows that the number is a Float."

Float printString
{
    double value= valueOf(v_self);
    char buffer[40];
    for (int digits= 15;  digits <= 17;  ++digits)
      {
	snprintf(buffer, sizeof(buffer), "%.*g", digits, value);
	if (strtod(buffer, 0) == value) break;
      }
    if (value - value == 0 && !strpbrk(buffer, ".e")) strcat(buffer, ".0");
    return bn_text(buffer, strlen(buffer));
}

Float printOn: aStream	[ aStream nextPutAll: self printString ]
