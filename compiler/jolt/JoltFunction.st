" JoltFunction.st -- functions made of trees
  Copyright (c) 2006, 2007 Ian Piumarta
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

{ import: Object }
{ import: OrderedCollection }
{ import: JoltInstruction }
{ import: JoltARM64 }
{ import: JoltX86_64 }

{ include <dlfcn.h> }
{ include <stddef.h> }

"---- machine code in memory ----"

"The collector does not look into machine code, so I keep the objects alive that it mentions."

JoltCode : Object ( address size roots )

JoltCode withCode: aMachineCode roots: aCollection
[
    self := self new.
    size := aMachineCode size.
    roots := aCollection asArray.
    address := aMachineCode install.
    self whenFree: address.
]

"The memory for the code is free again when nothing refers to me."

{ static void release(void *code)	{ bn_codeFree(code); } }

JoltCode whenFree: place
{
  if (bn.whenFree) bn.whenFree(v_self, release, (void *)(intptr_t)bn_integerValue(v_place));
}

JoltCode _forImage	[ ^nil ]		"an image does not contain machine code.  The flat form is there"
JoltCode address	[ ^address ]
JoltCode size		[ ^size ]
JoltCode roots		[ ^roots ]

"Call the code with raw words.  The answer is an Integer."

{
  typedef int64_t word;
  #define CODE(TYPE)	((word (*)TYPE)(intptr_t)bn_integerValue(v_place))
  #define WORD(OBJECT)	(bn_integerValue(OBJECT))
}

JoltCode call				[ ^self call: address with: 0 with: 0 with: 0 ]
JoltCode callWith: a			[ ^self call: address with: a with: 0 with: 0 ]
JoltCode callWith: a with: b		[ ^self call: address with: a with: b with: 0 ]
JoltCode callWith: a with: b with: c	[ ^self call: address with: a with: b with: c ]

JoltCode call: place with: a with: b with: c
{
  if (!bn_isInteger(v_place) || !bn_isInteger(v_a) || !bn_isInteger(v_b) || !bn_isInteger(v_c))
    return bn_fail("wrongType", "machine code accepts integers", bn_nil, v_self);
  return bn_integer(CODE((word, word, word))(WORD(v_a), WORD(v_b), WORD(v_c)));
}

"---- a function in construction ----"

"A variable in the frame."

JoltLocal : Object ( words location )

JoltLocal words: anInteger
[
    self := self new.
    words := anInteger.
]

JoltLocal location		[ ^location ]
JoltLocal location: aTemporary	[  location := aTemporary ]
JoltLocal allocate: gen		[  location := gen allocateTemp: words ]
JoltLocal base			[ ^location base ]
JoltLocal offset		[ ^location offset ]
JoltLocal address		[ ^ADDRLP4 arg: self ]
JoltLocal value			[ ^INDIRI8 lhs: self address ]
JoltLocal set: insn		[ ^ASGNI8 lhs: insn rhs: self address ]


JoltMachine := [ | arm | { v_arm= bn_boolean(
#if defined(__aarch64__)
  1
#else
  0
#endif
); }. arm ifTrue: [JoltARM64] ifFalse: [JoltX86_64] ]


"I am the tree of one function, and the messages that make its parts."

JoltFunction : Object ( block roots )

JoltFunction initialize
[
    super initialize.
    roots := OrderedCollection new.
    block := JoltBlock new.
    block add: ENTER new.
]

JoltFunction block		[ ^block ]
JoltFunction roots		[ ^roots ]
JoltFunction keep: anObject	[ ^roots add: anObject ]
JoltFunction add: insn		[ ^block add: insn ]

JoltFunction parameter
[
    | local |
    local := JoltLocal words: 1.
    self add: (PARAMI4 arg: local).
    ^local
]

JoltFunction local		[ ^self localWords: 1 ]

JoltFunction localWords: anInteger
[
    | local |
    block addVariable: (local := JoltLocal words: anInteger).
    ^local
]

JoltFunction integer: anInteger	[ ^CNSTI4 arg: anInteger ]
JoltFunction object: anObject	[ ^CNSTI4 arg: (self addressOf: (self keep: anObject)) ]

JoltFunction addressOf: anObject	{ return bn_integer((int64_t)(intptr_t)v_anObject); }
JoltFunction textOf: aString		{ return bn_integer((int64_t)(intptr_t)((struct bn_selector *)v_aString)->elements); }

"The address of a C string"

JoltFunction string: aString	[ ^CNSTI4 arg: (self textOf: (self keep: aString)) ]

"The address of a function or a variable in C, or nil"

JoltFunction symbolNamed: aString
{
  void *address= dlsym(RTLD_DEFAULT, ((struct bn_selector *)v_aString)->elements);
  return address ? bn_integer((int64_t)(intptr_t)address) : bn_nil;
}

JoltFunction symbol: aString
[
    | address |
    address := self symbolNamed: aString.
    address isNil ifTrue: [^self error: 'there is no C function or variable ', aString].
    ^CNSTI4 arg: address
]

JoltFunction load: insn offset: bytes
[
    ^INDIRI8 lhs: (bytes = 0 ifTrue: [insn] ifFalse: [ADDI4 lhs: insn rhs: (CNSTI4 arg: bytes)])
]

JoltFunction call: insn with: arguments
[
    | call |
    call := CALLI4 function: insn.
    arguments do: [:argument | call addArgument: argument].
    ^call
]

"The members of the struct bn are pointers to functions."

JoltFunction kernel: offset	[ ^self load: (self symbol: 'bn') offset: offset ]
JoltFunction bindOffset		{ return bn_integer(offsetof(struct bn_kernel, bind)); }
JoltFunction bindInOffset	{ return bn_integer(offsetof(struct bn_kernel, bindIn)); }
JoltFunction sendOffset		{ return bn_integer(offsetof(struct bn_kernel, send0)); }

JoltFunction send: aSymbol to: receiver with: arguments		"0 to 8 arguments"
[
    | all |
    all := OrderedCollection new.
    all add: (self object: aSymbol); add: receiver.
    arguments do: [:argument | all add: argument].
    ^self call: (self kernel: arguments size * 8 + self sendOffset) with: all
]

JoltFunction assemble		[ ^JoltMachine new compile: block ]
JoltFunction assembleFor: aType	[ ^aType new compile: block ]		"to look at the code for another processor"
JoltFunction install		[ ^JoltCode withCode: self assemble roots: roots ]
