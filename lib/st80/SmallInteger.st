" SmallInteger.st -- support for fixed integer arithmetic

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

{ import: Integer }
{ import: LargeInteger }
{ import: Fraction }

{ include <inttypes.h> }
{ include <stdio.h> }

"A SmallInteger has 64 bits.  If the C code of an operation cannot make the result, the method
 goes to Integer, which uses the digits of the numbers."

{
  static int64_t valueOf(oop integer)	{ return bn_integerValue(integer); }

  static uint64_t magnitude(oop integer)
  {
    int64_t value= valueOf(integer);
    return value < 0 ? -(uint64_t)value : (uint64_t)value;
  }

  /* the quotient, rounded down.  It fails for 0, and for the only quotient that does not fit */

  static int divide(oop left, oop right, int64_t *quotient, int64_t *remainder)
  {
    int64_t l= valueOf(left), r= 0;
    if (!bn_isInteger(right)) return 0;
    r= valueOf(right);
    if (!r || (r == -1 && l == INT64_MIN)) return 0;
    *quotient= l / r;
    *remainder= l % r;
    if (*remainder && (*remainder < 0) != (r < 0)) { *quotient -= 1;  *remainder += r; }
    return 1;
  }
}

SmallInteger clone		[]

SmallInteger isSmallInteger	[ ^true ]
Object isSmallInteger		[ ^false ]

SmallInteger hash		{ return bn_integer(valueOf(v_self) & 0x00FFFFFF); }
SmallInteger identityHash	[ ^self hash ]

SmallInteger maxVal	{ return bn_integer(INT64_MAX); }
SmallInteger minVal	{ return bn_integer(INT64_MIN); }

SmallInteger digitLength
{
    uint64_t n= magnitude(v_self);
    int length= 1;
    while (n >>= 8) ++length;
    return bn_integer(length);
}

SmallInteger digitAt: index
{
    int64_t i= valueOf(v_index);
    return bn_integer(i < 1 || i > 8 ? 0 : (int64_t)(magnitude(v_self) >> ((i - 1) * 8) & 255));
}

SmallInteger + aNumber
[
    { int64_t n;
      if (bn_isInteger(v_aNumber) && !__builtin_add_overflow(valueOf(v_self), valueOf(v_aNumber), &n)) return bn_integer(n); }.
    ^super + aNumber
]

SmallInteger - aNumber
[
    { int64_t n;
      if (bn_isInteger(v_aNumber) && !__builtin_sub_overflow(valueOf(v_self), valueOf(v_aNumber), &n)) return bn_integer(n); }.
    ^super - aNumber
]

SmallInteger * aNumber
[
    { int64_t n;
      if (bn_isInteger(v_aNumber) && !__builtin_mul_overflow(valueOf(v_self), valueOf(v_aNumber), &n)) return bn_integer(n); }.
    ^super * aNumber
]

SmallInteger / aNumber
[
    { int64_t quotient, remainder;
      if (divide(v_self, v_aNumber, &quotient, &remainder) && !remainder) return bn_integer(quotient); }.
    ^super / aNumber
]

SmallInteger // aNumber
[
    { int64_t quotient, remainder;
      if (divide(v_self, v_aNumber, &quotient, &remainder)) return bn_integer(quotient); }.
    ^super // aNumber
]

SmallInteger \\ aNumber
[
    { int64_t quotient, remainder;
      if (divide(v_self, v_aNumber, &quotient, &remainder)) return bn_integer(remainder); }.
    ^super \\ aNumber
]

"quo: rounds to 0."

SmallInteger quo: aNumber
[
    { int64_t quotient, remainder;
      if (divide(v_self, v_aNumber, &quotient, &remainder)) return bn_integer(valueOf(v_self) / valueOf(v_aNumber)); }.
    ^super quo: aNumber
]

SmallInteger bitAnd: anInteger
[
    { if (bn_isInteger(v_anInteger)) return bn_integer(valueOf(v_self) & valueOf(v_anInteger)); }.
    ^super bitAnd: anInteger
]

SmallInteger bitOr: anInteger
[
    { if (bn_isInteger(v_anInteger)) return bn_integer(valueOf(v_self) | valueOf(v_anInteger)); }.
    ^super bitOr: anInteger
]

SmallInteger bitXor: anInteger
[
    { if (bn_isInteger(v_anInteger)) return bn_integer(valueOf(v_self) ^ valueOf(v_anInteger)); }.
    ^super bitXor: anInteger
]

SmallInteger bitShift: displacement
[
    displacement isSmallInteger ifFalse: [^self error: 'non-Integer displacement'].
    { int64_t l= valueOf(v_self), r= valueOf(v_displacement), n;
      if (r < 0) return bn_integer(l >> (r < -63 ? 63 : -r));
      if (r <= 62 && !__builtin_mul_overflow(l, INT64_C(1) << r, &n)) return bn_integer(n);
    }.
    ^super bitShift: displacement
]

SmallInteger < aNumber
[
    { if (bn_isInteger(v_aNumber)) return bn_boolean(valueOf(v_self) < valueOf(v_aNumber)); }.
    ^super < aNumber
]

SmallInteger <= aNumber
[
    { if (bn_isInteger(v_aNumber)) return bn_boolean(valueOf(v_self) <= valueOf(v_aNumber)); }.
    ^super <= aNumber
]

SmallInteger = aNumber
[
    { if (bn_isInteger(v_aNumber)) return bn_boolean(valueOf(v_self) == valueOf(v_aNumber)); }.
    ^super = aNumber
]

SmallInteger ~= aNumber
[
    { if (bn_isInteger(v_aNumber)) return bn_boolean(valueOf(v_self) != valueOf(v_aNumber)); }.
    ^super ~= aNumber
]

SmallInteger >= aNumber
[
    { if (bn_isInteger(v_aNumber)) return bn_boolean(valueOf(v_self) >= valueOf(v_aNumber)); }.
    ^super >= aNumber
]

SmallInteger > aNumber
[
    { if (bn_isInteger(v_aNumber)) return bn_boolean(valueOf(v_self) > valueOf(v_aNumber)); }.
    ^super > aNumber
]

SmallInteger highBitOfMagnitude
{
    uint64_t n= magnitude(v_self);
    int bits= 0;
    for (;  n;  n >>= 1) ++bits;
    return bn_integer(bits);
}

SmallInteger highBitOfPositiveReceiver	[ ^self highBitOfMagnitude ]

SmallInteger gcd: anInteger
[
    | n m |
    n := self.
    m := anInteger.
    [n = 0] whileFalse: [n := m \\ (m := n)].
    ^m abs
]

SmallInteger printString
{
    char buffer[32];
    return bn_text(buffer, (size_t)snprintf(buffer, sizeof(buffer), "%" PRId64, valueOf(v_self)));
}

SmallInteger printOn: aStream	[ aStream nextPutAll: self printString ]
