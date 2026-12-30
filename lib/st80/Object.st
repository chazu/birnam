" Object.st -- behaviour common to all objects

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

{ include <stdio.h> }
{ include <string.h> }

"The whole hierarchy is here, because the literals of every program use most of it.

 Some prototypes are families of the kernel: the objects that the compiler makes for literals.
 The kernel gives them only a few methods and puts them below _object.  Here they get their place
 below Object.  Their payloads do not contain slots."

UndefinedObject := [ nil _vtable _delegate: Object _vtable.  nil ]

Boolean : Object ()
[
    true  _vtable _delegate: Boolean _vtable.
    false _vtable _delegate: Boolean _vtable.
    _vtable  _vtable _delegate: Object _vtable.
    _closure _vtable _delegate: Object _vtable.
    _assoc   _vtable _delegate: Object _vtable.
]

BlockClosure := [ _block ]

Magnitude : Object ()
  Character := [ _character _vtable _delegate: Magnitude _vtable.  _character ]
  Number : Magnitude ()
    Fraction : Number ( numerator denominator )
    Float := [ _float _vtable _delegate: Number _vtable.  _float ]
    Integer : Number ()
      SmallInteger := [ _integer _vtable _delegate: Integer _vtable.  _integer ]
      LargePositiveInteger : Integer ( bytes )
        LargeNegativeInteger : LargePositiveInteger ()

Collection : Object ()
  SequenceableCollection : Collection ()
    ArrayedCollection : SequenceableCollection ()
      Array := [ _vector _vtable _delegate: ArrayedCollection _vtable.  _vector ]
      WordArray : ArrayedCollection ( bytes )
      ByteArray := [ _byteArray _vtable _delegate: ArrayedCollection _vtable.  _byteArray ]
        String := [ _string _vtable _delegate: ByteArray _vtable.  _string ]
          Symbol := [ _selector _vtable _delegate: String _vtable.  _selector ]

"---- making objects ----"

"new answers an object of the same family with empty slots, and clone copies the slots."

Object new		[ ^self _new initialize ]
Object initialize	[]
Object copy		[ ^self clone ]
Object yourself		[]

nil   clone		[]
true  clone		[]
false clone		[]

"---- conditions ----"

"The compiler does not send most of these if the arguments are literal blocks."

Object ifTrue: aBlock			[ ^aBlock value ]
Object ifFalse: aBlock			[ ^nil ]
Object ifTrue: aBlock ifFalse: bBlock	[ ^aBlock value ]
Object ifFalse: aBlock ifTrue: bBlock	[ ^bBlock value ]
Object and: aBlock			[ ^aBlock value ]
Object or: aBlock			[]
Object not				[ ^false ]
Object eqv: anObject			[ ^anObject ]

false ifTrue: aBlock			[ ^nil ]
false ifFalse: aBlock			[ ^aBlock value ]
false ifTrue: aBlock ifFalse: bBlock	[ ^bBlock value ]
false ifFalse: aBlock ifTrue: bBlock	[ ^aBlock value ]
false and: aBlock			[]
false or: aBlock			[ ^aBlock value ]
false not				[ ^true ]
false eqv: anObject			[ ^anObject not ]

nil ifTrue: aBlock			[ ^nil ]
nil ifFalse: aBlock			[ ^aBlock value ]
nil ifTrue: aBlock ifFalse: bBlock	[ ^bBlock value ]
nil ifFalse: aBlock ifTrue: bBlock	[ ^aBlock value ]
nil and: aBlock				[]
nil or: aBlock				[ ^aBlock value ]
nil not					[ ^true ]
nil eqv: anObject			[ ^anObject not ]

Object ifNil: aBlock			[]
Object ifNotNil: aBlock			[ ^aBlock value: self ]
Object isNil				[ ^false ]
Object notNil				[ ^true ]

nil ifNil: aBlock			[ ^aBlock value ]
nil ifNotNil: aBlock			[]
nil isNil				[ ^true ]
nil notNil				[ ^false ]

"---- identity and families ----"

"Two equal numbers can be two objects.  So == is not for numbers and characters."

Object == anObject	{ return bn_boolean(v_self == v_anObject); }
Object ~~ anObject	{ return bn_boolean(v_self != v_anObject); }
Object  = anObject	[ ^self == anObject ]
Object ~= anObject	[ ^(self = anObject) not ]

Object hash		[ ^self identityHash ]
Object identityHash	{ return bn_integer(((uintptr_t)v_self >> 4) & 0x00FFFFFF); }

Object family			[ ^self _vtable ]
Object isKindOf: family		{ return bn_boolean(bn_isKindOf(v_self, bn_vtable(v_family))); }
Object isMemberOf: family	[ ^self _vtable == family _vtable ]

"---- errors ----"

{
  /* the error belongs to the caller of the method that reports it */

  static oop failed(struct bn_frame *frame, const char *kind, const char *message, oop self)
  {
    bn_leave(frame);
    return bn_fail(kind, message, bn_nil, self);
  }
}

Object error: reason
{
  if (!bn_isBytes(v_reason)) return bn_fail("wrongType", "error: expects a String", bn_nil, v_reason);
  return failed(&_frame, "error", ((struct bn_selector *)v_reason)->elements, v_self);
}

Object primitiveFailed		{ return failed(&_frame, "primitiveFailed", "a primitive has failed", v_self); }
Object errorImmutable		{ return failed(&_frame, "immutable", "this object is immutable", v_self); }
Object errorImproperStore	{ return failed(&_frame, "wrongType", "improper store into indexable object", v_self); }
Object errorNotFound		{ return failed(&_frame, "notFound", "object is not in the collection", v_self); }
Object errorNotFound: anObject	{ return failed(&_frame, "notFound", "object is not in the collection", v_self); }
Object errorEmptyCollection	{ return failed(&_frame, "emptyCollection", "this collection is empty", v_self); }
Object errorNoSuchElement	{ return failed(&_frame, "noElement", "attempt to index non-existent element", v_self); }
Object errorDivisionByZero	{ return failed(&_frame, "divisionByZero", "division by 0", v_self); }

Object subclassResponsibility: name	[ ^self error: self debugName, ' should override ', name ]
Object shouldNotImplement: name		[ ^self error: name, ' is not appropriate for ', self debugName ]

Object assert		[]
false  assert		{ return failed(&_frame, "assertion", "assertion failed", v_self); }
nil    assert		{ return failed(&_frame, "assertion", "assertion failed", v_self); }

"An _error answers itself to messages that it does not understand.  These are for looking at it.
 They must not answer self, because an _error that nothing uses stops the caller."

_error printString	[ ^'an error: ', self kind asString, ': ', self message asString ]
_error printOn: aStream	[ aStream nextPutAll: self printString ]
_error print		[ self printString put.  ^nil ]
_error println		[ self print.  '\n' put.  ^nil ]
_error putln		[ ^self println ]

"---- printing ----"

"printOn: is the method to override.  print writes the same text to the standard output.  put
 writes a String or a Character as it is, and every other object like print does."

Object debugName	{ const char *name= bn_familyName(v_self);  return bn_text(name, strlen(name)); }

Object printOn: aStream	[ aStream nextPutAll: self debugName ]
nil    printOn: aStream	[ aStream nextPutAll: 'nil' ]
true   printOn: aStream	[ aStream nextPutAll: 'true' ]
false  printOn: aStream	[ aStream nextPutAll: 'false' ]

Object printString
[
    | stream |
    stream := (String new: 32) writeStream.
    self printOn: stream.
    ^stream contents
]

Object printStringRadix: radix
[
    | stream |
    stream := (String new: 32) writeStream.
    self printOn: stream radix: radix.
    ^stream contents
]

Object asString		[ ^self printString ]
Object print		[ self printString put ]
Object println		[ self print.  '\n' put ]
Object put		[ self printString put ]
Object putln		[ self put.  '\n' put ]

String put
{
  struct bn_selector *text= (struct bn_selector *)v_self;
  fwrite(text->elements, 1, text->size, stdout);
}

"---- the families of the literals ----

 To print an object, a program also needs WriteStream.  st80 imports everything."

{ import: BlockClosure }
{ import: Character }
{ import: SmallInteger }
{ import: Array }
{ import: String }
{ import: Symbol }
