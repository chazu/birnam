"base.st -- the smallest library that can test the compiler.  st80 replaces it."

{ include <stdio.h> }
{ include <string.h> }
{ include <inttypes.h> }

"---- objects ----"

_object isNil				[ ^false ]
_object notNil				[ ^true ]
_object _name				{ const char *name= bn_familyName(v_self);  return bn_text(name, strlen(name)); }
_object printString			[ ^self _name ]
_object put				[ self printString put ]
_object putln				[ self put.  '\n' put ]
_object = anObject			[ ^self == anObject ]
_object ~= anObject			[ ^(self = anObject) not ]

Object new				[ ^self clone ]

nil isNil				[ ^true ]
nil notNil				[ ^false ]
nil printString				[ ^'nil' ]
nil not					[ ^true ]
true printString			[ ^'true' ]
true not				[ ^false ]
false printString			[ ^'false' ]
false not				[ ^true ]

"The compiler inlines these if the arguments are literal blocks."

true ifTrue: a				[ ^a value ]
true ifFalse: a				[ ^nil ]
true ifTrue: a ifFalse: b		[ ^a value ]
false ifTrue: a				[ ^nil ]
false ifFalse: a			[ ^a value ]
false ifTrue: a ifFalse: b		[ ^b value ]
nil ifTrue: a				[ ^nil ]
nil ifFalse: a				[ ^a value ]
nil ifTrue: a ifFalse: b		[ ^b value ]

"---- blocks and errors ----"

_block whileTrue: aBlock		[ [self value] whileTrue: [aBlock value] ]
_block handle: anError			[ ^self value: anError ]

_block onError: handler
{
  struct bn_handler h;
  oop answer= 0;
  bn_pushHandler(&h, v_handler);
  answer= bn_call0(v_self, v_self);
  bn_popHandler(&h);
  return answer;
}

"---- numbers ----"

{
  static oop notInteger(oop object)	{ return bn_fail("wrongType", "expected an integer", bn_nil, object); }
  static oop overflow(oop object)	{ return bn_fail("overflow", "the result does not fit in 64 bits", bn_nil, object); }
}

Number : Object ()

Integer := [ _integer _vtable _delegate: Number _vtable.  _integer ]

Integer + n
{
  int64_t result= 0;
  if (!bn_isInteger(v_n)) return notInteger(v_n);
  if (__builtin_add_overflow(bn_integerValue(v_self), bn_integerValue(v_n), &result)) return overflow(v_self);
  return bn_integer(result);
}

Integer - n
{
  int64_t result= 0;
  if (!bn_isInteger(v_n)) return notInteger(v_n);
  if (__builtin_sub_overflow(bn_integerValue(v_self), bn_integerValue(v_n), &result)) return overflow(v_self);
  return bn_integer(result);
}

Integer * n
{
  int64_t result= 0;
  if (!bn_isInteger(v_n)) return notInteger(v_n);
  if (__builtin_mul_overflow(bn_integerValue(v_self), bn_integerValue(v_n), &result)) return overflow(v_self);
  return bn_integer(result);
}

Integer < n	{ return bn_isInteger(v_n) ? bn_boolean(bn_integerValue(v_self) < bn_integerValue(v_n)) : notInteger(v_n); }
Integer = n	{ return bn_boolean(bn_isInteger(v_n) && bn_integerValue(v_self) == bn_integerValue(v_n)); }
Integer <= n	[ ^(n < self) not ]

Integer printString
{
  char buffer[32];
  int size= snprintf(buffer, sizeof(buffer), "%" PRId64, bn_integerValue(v_self));
  return bn_text(buffer, (size_t)size);
}

Integer to: limit do: aBlock
[
    | i |
    i := self.
    [i <= limit] whileTrue: [aBlock value: i.  i := i + 1].
]

_float printString
{
  char buffer[32];
  int size= snprintf(buffer, sizeof(buffer), "%g", bn_floatValue(v_self));
  return bn_text(buffer, (size_t)size);
}

"---- text and vectors ----"

{ static struct bn_selector *text(oop object)	{ return (struct bn_selector *)object; } }

_string printString	[ ^self ]
_string put		{ fwrite(text(v_self)->elements, 1, text(v_self)->size, stdout); }
_string size		{ return bn_integer((int64_t)text(v_self)->size); }
_selector asString	{ return bn_text(text(v_self)->elements, text(v_self)->size); }
_selector printString	[ ^self asString ]
_character printString	{ char c= (char)bn_characterValue(v_self);  return bn_text(&c, 1); }

{ static struct bn_vector *vector(oop object)	{ return (struct bn_vector *)object; } }

_vector size		{ return bn_integer((int64_t)vector(v_self)->size); }

_vector at: index
{
  if (!bn_isInteger(v_index)) return notInteger(v_index);
  if ((uint64_t)bn_integerValue(v_index) >= vector(v_self)->size)
    return bn_fail("noElement", "the index is outside the vector", bn_nil, v_self);
  return vector(v_self)->elements[bn_integerValue(v_index)];
}

_vector do: aBlock	[ 0 to: self size - 1 do: [:i | aBlock value: (self at: i)] ]
