" JoltARM64.st -- machine code for arm64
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

{ import: JoltCodeGenerator }

"
  Values are in x9-x15 (a call destroys them) and x19-x28 (saved by the callee).  They are never in
  the argument registers x0-x7.  x16 is a scratch register.  x18 is not used: Apple reserves it.
"

JoltARM64 : JoltCodeGenerator ( x0 scratch )

JoltARM64 initialize
[
    super initialize.
     0 to:  7 do: [:i | argumentRegisters add: (self registerNumber: i)].
     9 to: 15 do: [:i | ccrs add: (self registerNumber: i)].
    19 to: 28 do: [:i | csrs add: (self registerNumber: i)].
    x0	    := argumentRegisters first.
    scratch := self registerNumber: 16.
    fp	    := self registerNumber: 29.
    sp	    := JoltRegister withName: 'sp' encoding: 31.
]

JoltARM64 registerNumber: i	[ ^JoltRegister withName: 'x', i printString encoding: i ]
JoltARM64 name			[ ^'arm64' ]

"---- the encoding of the instructions ----"

JoltARM64 insn: op d: d n: n m: m	[ code word: m encoding * 65536 + (n encoding * 32) + d encoding + op ]

JoltARM64 addR: d R: a R: b		[ self insn: 16r8B000000 d: d n: a m: b ]
JoltARM64 subR: d R: a R: b		[ self insn: 16rCB000000 d: d n: a m: b ]
JoltARM64 andR: d R: a R: b		[ self insn: 16r8A000000 d: d n: a m: b ]
JoltARM64 orrR: d R: a R: b		[ self insn: 16rAA000000 d: d n: a m: b ]
JoltARM64 eorR: d R: a R: b		[ self insn: 16rCA000000 d: d n: a m: b ]
JoltARM64 mulR: d R: a R: b		[ self insn: 16r9B007C00 d: d n: a m: b ]
JoltARM64 sdivR: d R: a R: b		[ self insn: 16r9AC00C00 d: d n: a m: b ]
JoltARM64 lslR: d R: a R: b		[ self insn: 16r9AC02000 d: d n: a m: b ]
JoltARM64 lsrR: d R: a R: b		[ self insn: 16r9AC02400 d: d n: a m: b ]
JoltARM64 asrR: d R: a R: b		[ self insn: 16r9AC02800 d: d n: a m: b ]
JoltARM64 msubR: d R: n R: m R: a	[ self insn: a encoding * 1024 + 16r9B008000 d: d n: n m: m ]	"a - (n * m)"

"Register 31 is the zero register in these, and the stack pointer in others."

JoltARM64 mvnR: d R: m			[ code word: m encoding * 65536 + d encoding + 16rAA2003E0 ]
JoltARM64 negR: d R: m			[ code word: m encoding * 65536 + d encoding + 16rCB0003E0 ]
JoltARM64 cmpR: n R: m			[ code word: m encoding * 65536 + (n encoding * 32) + 16rEB00001F ]
JoltARM64 cmpZeroR: n			[ code word: n encoding * 32 + 16rF100001F ]
JoltARM64 csetR: d if: condition	[ code word: (condition bitXor: 1) * 4096 + d encoding + 16r9A9F07E0 ]	"d := condition ? 1 : 0"
JoltARM64 move: d from: m		[ d == m ifFalse: [code word: m encoding * 65536 + d encoding + 16rAA0003E0] ]	"not for sp"
JoltARM64 blrR: n			[ code word: n encoding * 32 + 16rD63F0000 ]

"conditions"

JoltARM64 eq	[ ^0 ]
JoltARM64 ne	[ ^1 ]
JoltARM64 ge	[ ^10 ]
JoltARM64 lt	[ ^11 ]
JoltARM64 gt	[ ^12 ]
JoltARM64 le	[ ^13 ]

"A constant needs as few instructions as movz or movn, and movk, allow."

JoltARM64 moveWide: op d: d half: half value: value
[
    code word: half * 2097152 + (((value bitShift: half * -16) bitAnd: 65535) * 32) + d encoding + op
]

JoltARM64 move: d integer: value
[
    | zeros ones skip first |
    zeros := ones := 0.
    0 to: 3 do: [:half |
	| bits |
	bits := (value bitShift: half * -16) bitAnd: 65535.
	bits = 0 ifTrue: [zeros := zeros + 1].
	bits = 65535 ifTrue: [ones := ones + 1]].
    skip := ones > zeros ifTrue: [65535] ifFalse: [0].
    first := true.
    0 to: 3 do: [:half |
	((value bitShift: half * -16) bitAnd: 65535) = skip
	    ifFalse:
	       [first
		    ifFalse: [self moveWide: 16rF2800000 d: d half: half value: value]		"movk"
		    ifTrue:
		       [skip = 0
			    ifTrue:  [self moveWide: 16rD2800000 d: d half: half value: value]	"movz"
			    ifFalse: [self moveWide: 16r92800000 d: d half: half value: -1 - value]].	"movn"
		first := false]].
    first ifTrue: [self moveWide: (skip = 0 ifTrue: [16rD2800000] ifFalse: [16r92800000]) d: d half: 0 value: 0].
]

JoltARM64 addR: d R: n integer: value	"also for sp"
[
    | op size rest |
    op := value < 0 ifTrue: [16rD1000000] ifFalse: [16r91000000].
    size := value abs.
    size < 4096 ifTrue: [^code word: size * 1024 + (n encoding * 32) + d encoding + op].
    size < 16777216 ifFalse: [^self error: 'the stack frame is too large'].
    code word: size // 4096 * 1024 + (n encoding * 32) + d encoding + op + 4194304.
    (rest := size \\ 4096) = 0 ifFalse: [code word: rest * 1024 + (d encoding * 32) + d encoding + op].
]

"op is the form with an unsigned offset, which is a multiple of the size"

JoltARM64 memory: op size: size t: t n: n offset: offset
[
    (offset < 0 or: [offset \\ size ~= 0 or: [offset // size > 4095]])
	ifTrue:
	   [self addR: scratch R: n integer: offset.
	    ^code word: scratch encoding * 32 + t encoding + op].
    code word: offset // size * 1024 + (n encoding * 32) + t encoding + op
]

JoltARM64 load:  t at: n offset: offset	[ self memory: 16rF9400000 size: 8 t: t n: n offset: offset ]
JoltARM64 load4: t at: n offset: offset	[ self memory: 16rB9800000 size: 4 t: t n: n offset: offset ]	"these extend the sign"
JoltARM64 load2: t at: n offset: offset	[ self memory: 16r79800000 size: 2 t: t n: n offset: offset ]
JoltARM64 load1: t at: n offset: offset	[ self memory: 16r39800000 size: 1 t: t n: n offset: offset ]
JoltARM64 store:  t at: n offset: offset	[ self memory: 16rF9000000 size: 8 t: t n: n offset: offset ]
JoltARM64 store4: t at: n offset: offset	[ self memory: 16rB9000000 size: 4 t: t n: n offset: offset ]
JoltARM64 store2: t at: n offset: offset	[ self memory: 16r79000000 size: 2 t: t n: n offset: offset ]
JoltARM64 store1: t at: n offset: offset	[ self memory: 16r39000000 size: 1 t: t n: n offset: offset ]

"The distance in a branch is a number of instructions, in a field of bits that starts at shift."

JoltARM64 branch: op to: aLabel bits: bits shift: shift
[
    | place |
    place := code size.
    code word: op.
    aLabel whenKnown: [:position |
	| distance limit |
	distance := position - place // 4.
	limit := 1 bitShift: bits - 1.
	(distance between: limit negated and: limit - 1) ifFalse: [self error: 'a branch is too long'].
	code bytes: 4 at: place put: op + (((distance bitAnd: limit * 2 - 1)) bitShift: shift)].
]

JoltARM64 jump: l			[ self branch: 16r14000000 to: l bits: 26 shift: 0 ]
JoltARM64 ifZero: t jump: l		[ self branch: 16rB4000000 + t encoding to: l bits: 19 shift: 5 ]
JoltARM64 ifNotZero: t jump: l		[ self branch: 16rB5000000 + t encoding to: l bits: 19 shift: 5 ]
JoltARM64 if: condition jump: l		[ self branch: 16r54000000 + condition to: l bits: 19 shift: 5 ]

JoltARM64 enter
[
    code word: 16rA9BF7BFD; word: 16r910003FD.			"stp x29,x30,[sp,#-16]!  mov x29,sp"
    frameSize = 0 ifFalse: [self addR: sp R: sp integer: frameSize negated].
]

JoltARM64 leave
[
    code word: 16r910003BF; word: 16rA8C17BFD; word: 16rD65F03C0	"mov sp,x29  ldp x29,x30,[sp],#16  ret"
]

JoltARM64 call: function result: d	[ self blrR: function; move: d from: x0 ]

"---- calls with other types ----"

JoltARM64 copyRegister					[ ^self registerNumber: 17 ]	"x16 can hold an address"
JoltARM64 address: d base: b offset: offset		[ self addR: d R: b integer: offset ]
JoltARM64 callC: function floats: n			[ self blrR: function ]

JoltARM64 loadFloat: number size: bytes at: b offset: offset
[
    self memory: (bytes = 8 ifTrue: [16rFD400000] ifFalse: [16rBD400000]) size: bytes t: (self registerNumber: number) n: b offset: offset
]

JoltARM64 storeFloat: number size: bytes at: b offset: offset
[
    self memory: (bytes = 8 ifTrue: [16rFD000000] ifFalse: [16rBD000000]) size: bytes t: (self registerNumber: number) n: b offset: offset
]

"---- the choice of instructions ----"

JoltARM64 return: reg			[ self move: x0 from: reg; emitEpilogue ]
JoltARM64 modR: d R: a R: b		[ self sdivR: scratch R: a R: b; msubR: d R: scratch R: b R: a ]
JoltARM64 not: d R: a			[ self cmpZeroR: a; csetR: d if: self eq ]
JoltARM64 set: d if: condition R: a R: b	[ self cmpR: a R: b; csetR: d if: condition ]

"offset is the integer in the second value of an ADDI4"

JoltARM64 fits: insn	"for the offset of a load or a store of 8 bytes"
[
    | offset |
    offset := insn rhs arg.
    ^(offset between: 0 and: 32760) and: [offset \\ 8 = 0]
]

JoltARM64Grammar := [
    JoltGrammar new
	at: #VOID add: #(label		)	do: [:op :gen | gen define: op];
	at: #VOID add: #(enter		)	do: [:op :gen | gen emitPrologue];
	at: #VOID add: #(retv		)	do: [:op :gen | gen emitEpilogue];
	at: #VOID add: #(reti4 	 REG	)	do: [:op :gen | gen return: op lhs output];
	at: #VOID add: #(drop  	 REG	)	do: nil;
	at: #VOID add: #(bra		)	do: [:op :gen | gen jump: op destination];
	at: #VOID add: #(brz   	 REG	)	do: [:op :gen | gen ifZero: op lhs output jump: op destination];
	at: #VOID add: #(brnz  	 REG	)	do: [:op :gen | gen ifNotZero: op lhs output jump: op destination];
	at: #VOID add: #(parami4 	)	do: nil;
	at: #VOID add: #(callc 	 REG	)	do: [:op :gen | gen emitTypedCall: op];
	at: #VOID add: #(accept 	)	do: [:op :gen | gen emitAccept: op];
	at: #VOID add: #(retc		)	do: [:op :gen | gen emitTypedReturn: op];
	at: #REG  add: #(cnsti4	 	)	do: [:op :gen | gen move: op output integer: op arg];
	at: #REG  add: #(addrlp4 	)	do: [:op :gen | gen addR: op output R: op arg base integer: op arg offset];
	at: #REG  add: #(indiri1 REG	)	do: [:op :gen | gen load1: op output at: op lhs output offset: 0];
	at: #REG  add: #(indiri2 REG	)	do: [:op :gen | gen load2: op output at: op lhs output offset: 0];
	at: #REG  add: #(indiri4 REG	)	do: [:op :gen | gen load4: op output at: op lhs output offset: 0];
	at: #REG  add: #(indiri8 REG	)	do: [:op :gen | gen load:  op output at: op lhs output offset: 0];
	at: #REG  add: #(asgni1  REG REG)	do: [:op :gen | gen store1: op lhs output at: op rhs output offset: 0];
	at: #REG  add: #(asgni2  REG REG)	do: [:op :gen | gen store2: op lhs output at: op rhs output offset: 0];
	at: #REG  add: #(asgni4  REG REG)	do: [:op :gen | gen store4: op lhs output at: op rhs output offset: 0];
	at: #REG  add: #(asgni8  REG REG)	do: [:op :gen | gen store:  op lhs output at: op rhs output offset: 0];
	at: #REG  add: #(noti4 	 REG	)	do: [:op :gen | gen not: op output R: op lhs output];
	at: #REG  add: #(comi4 	 REG	)	do: [:op :gen | gen mvnR: op output R: op lhs output];
	at: #REG  add: #(negi4 	 REG	)	do: [:op :gen | gen negR: op output R: op lhs output];
	at: #REG  add: #(calli4	 REG	)	do: [:op :gen | gen emitCall: op];
	at: #REG  add: #(andi4   REG REG)	do: [:op :gen | gen andR:  op output R: op lhs output R: op rhs output];
	at: #REG  add: #(ori4    REG REG)	do: [:op :gen | gen orrR:  op output R: op lhs output R: op rhs output];
	at: #REG  add: #(xori4 	 REG REG)	do: [:op :gen | gen eorR:  op output R: op lhs output R: op rhs output];
	at: #REG  add: #(addi4 	 REG REG)	do: [:op :gen | gen addR:  op output R: op lhs output R: op rhs output];
	at: #REG  add: #(subi4 	 REG REG)	do: [:op :gen | gen subR:  op output R: op lhs output R: op rhs output];
	at: #REG  add: #(muli4 	 REG REG)	do: [:op :gen | gen mulR:  op output R: op lhs output R: op rhs output];
	at: #REG  add: #(divi4 	 REG REG)	do: [:op :gen | gen sdivR: op output R: op lhs output R: op rhs output];
	at: #REG  add: #(modi4 	 REG REG)	do: [:op :gen | gen modR:  op output R: op lhs output R: op rhs output];
	at: #REG  add: #(shli4 	 REG REG)	do: [:op :gen | gen lslR:  op output R: op lhs output R: op rhs output];
	at: #REG  add: #(shri4 	 REG REG)	do: [:op :gen | gen asrR:  op output R: op lhs output R: op rhs output];
	at: #REG  add: #(shru4 	 REG REG)	do: [:op :gen | gen lsrR:  op output R: op lhs output R: op rhs output];
	at: #REG  add: #(lti4 	 REG REG)	do: [:op :gen | gen set: op output if: gen lt R: op lhs output R: op rhs output];
	at: #REG  add: #(lei4 	 REG REG)	do: [:op :gen | gen set: op output if: gen le R: op lhs output R: op rhs output];
	at: #REG  add: #(eqi4 	 REG REG)	do: [:op :gen | gen set: op output if: gen eq R: op lhs output R: op rhs output];
	at: #REG  add: #(nei4 	 REG REG)	do: [:op :gen | gen set: op output if: gen ne R: op lhs output R: op rhs output];
	at: #REG  add: #(gei4 	 REG REG)	do: [:op :gen | gen set: op output if: gen ge R: op lhs output R: op rhs output];
	at: #REG  add: #(gti4 	 REG REG)	do: [:op :gen | gen set: op output if: gen gt R: op lhs output R: op rhs output];

	"shorter code for common cases"

	at: #REG  add: #(addi4 REG (cnsti4))
		   if: [:op | op rhs arg between: 0 and: 4095]
						do: [:op :gen | gen addR: op output R: op lhs output integer: op rhs arg];
	at: #REG  add: #(indiri8 (addi4 REG (cnsti4)))
		   if: [:op | JoltARM64 fits: op lhs]
						do: [:op :gen | gen load: op output at: op lhs lhs output offset: op lhs rhs arg];
	at: #REG  add: #(indiri8 (addrlp4))	do: [:op :gen | gen load: op output at: op lhs arg base offset: op lhs arg offset];
	at: #REG  add: #(asgni8 REG (addrlp4))	do: [:op :gen | gen store: op lhs output at: op rhs arg base offset: op rhs arg offset];
	at: #VOID add: #(brnz (eqi4 REG REG))	do: [:op :gen | gen cmpR: op lhs lhs output R: op lhs rhs output; if: gen eq jump: op destination];
	at: #VOID add: #(brnz (nei4 REG REG))	do: [:op :gen | gen cmpR: op lhs lhs output R: op lhs rhs output; if: gen ne jump: op destination];
	yourself
]

JoltARM64 grammar	[ ^JoltARM64Grammar ]
