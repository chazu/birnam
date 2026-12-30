" JoltX86_64.st -- machine code for x86_64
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
  Values are in r10, r11 (a call destroys them) and rbx, r12-r15 (saved by the callee).  They are
  never in the argument registers.  rax, rcx and rdx are scratch registers: division, shifts and
  comparisons need them.
"

JoltX86_64 : JoltCodeGenerator ( rax rcx rdx )

JoltX86_64 initialize
[
    super initialize.
    rax := JoltRegister withName: 'rax' encoding: 0.
    rcx := JoltRegister withName: 'rcx' encoding: 1.
    rdx := JoltRegister withName: 'rdx' encoding: 2.
    sp  := JoltRegister withName: 'rsp' encoding: 4.
    fp  := JoltRegister withName: 'rbp' encoding: 5.
    argumentRegisters
	add: (JoltRegister withName: 'rdi' encoding: 7);
	add: (JoltRegister withName: 'rsi' encoding: 6);
	add: rdx;
	add: rcx;
	add: (self registerNumber: 8);
	add: (self registerNumber: 9).
    10 to: 11 do: [:i | ccrs add: (self registerNumber: i)].
    csrs add: (JoltRegister withName: 'rbx' encoding: 3).
    12 to: 15 do: [:i | csrs add: (self registerNumber: i)].
]

JoltX86_64 registerNumber: i	[ ^JoltRegister withName: 'r', i printString encoding: i ]
JoltX86_64 name			[ ^'x86_64' ]

"---- the encoding of the instructions ----"

"wide is 8 for an operation on 64 bits, or 0.  The prefix is always there, because the low bytes of
 rsi and rdi need it.  reg and rm are the numbers of registers, and the names of the fields."

JoltX86_64 rex: wide reg: reg rm: rm	[ code byte: 64 + wide + (reg // 8 * 4) + (rm // 8) ]
JoltX86_64 modReg: reg rm: rm		[ code byte: 192 + (reg \\ 8 * 8) + (rm \\ 8) ]

JoltX86_64 opcode: op
[
    op > 255 ifTrue: [code byte: op // 256].
    code byte: op \\ 256
]

JoltX86_64 insn: op reg: reg rm: rm
[
    self rex: 8 reg: reg rm: rm; opcode: op; modReg: reg rm: rm
]

JoltX86_64 insn: op reg: reg base: base offset: offset wide: wide
[
    | mod |
    self rex: wide reg: reg rm: base; opcode: op.
    mod := (offset = 0 and: [base \\ 8 ~= 5]) ifTrue: [0] ifFalse: [(offset between: -128 and: 127) ifTrue: [1] ifFalse: [2]].
    code byte: mod * 64 + (reg \\ 8 * 8) + (base \\ 8).
    base \\ 8 = 4 ifTrue: [code byte: 36].				"no index register"
    mod = 0 ifFalse: [code bytes: (mod = 1 ifTrue: [1] ifFalse: [4]) of: offset].
]

JoltX86_64 move: d from: s	[ d == s ifFalse: [self insn: 16r89 reg: s encoding rm: d encoding] ]
JoltX86_64 addR: d R: s		[ self insn: 16r01 reg: s encoding rm: d encoding ]		"d := d + s"
JoltX86_64 subR: d R: s		[ self insn: 16r29 reg: s encoding rm: d encoding ]
JoltX86_64 andR: d R: s		[ self insn: 16r21 reg: s encoding rm: d encoding ]
JoltX86_64 orR:  d R: s		[ self insn: 16r09 reg: s encoding rm: d encoding ]
JoltX86_64 xorR: d R: s		[ self insn: 16r31 reg: s encoding rm: d encoding ]
JoltX86_64 imulR: d R: s	[ self insn: 16r0FAF reg: d encoding rm: s encoding ]
JoltX86_64 cmpR: a R: b		[ self insn: 16r39 reg: b encoding rm: a encoding ]		"the flags of a - b"
JoltX86_64 testR: a		[ self insn: 16r85 reg: a encoding rm: a encoding ]
JoltX86_64 notR: d		[ self insn: 16rF7 reg: 2 rm: d encoding ]
JoltX86_64 negR: d		[ self insn: 16rF7 reg: 3 rm: d encoding ]
JoltX86_64 idivR: s		[ self insn: 16rF7 reg: 7 rm: s encoding ]			"rax := rdx:rax / s, rdx := remainder"
JoltX86_64 shlR: d		[ self insn: 16rD3 reg: 4 rm: d encoding ]			"by cl"
JoltX86_64 shrR: d		[ self insn: 16rD3 reg: 5 rm: d encoding ]
JoltX86_64 sarR: d		[ self insn: 16rD3 reg: 7 rm: d encoding ]
JoltX86_64 cqo			[ code byte: 16r48; byte: 16r99 ]				"the sign of rax to rdx"

JoltX86_64 lea:    d at: b offset: offset	[ self insn: 16r8D   reg: d encoding base: b encoding offset: offset wide: 8 ]
JoltX86_64 load:   d at: b offset: offset	[ self insn: 16r8B   reg: d encoding base: b encoding offset: offset wide: 8 ]
JoltX86_64 load4:  d at: b offset: offset	[ self insn: 16r63   reg: d encoding base: b encoding offset: offset wide: 8 ]
JoltX86_64 load2:  d at: b offset: offset	[ self insn: 16r0FBF reg: d encoding base: b encoding offset: offset wide: 8 ]
JoltX86_64 load1:  d at: b offset: offset	[ self insn: 16r0FBE reg: d encoding base: b encoding offset: offset wide: 8 ]
JoltX86_64 store:  s at: b offset: offset	[ self insn: 16r89 reg: s encoding base: b encoding offset: offset wide: 8 ]
JoltX86_64 store4: s at: b offset: offset	[ self insn: 16r89 reg: s encoding base: b encoding offset: offset wide: 0 ]
JoltX86_64 store2: s at: b offset: offset	[ code byte: 16r66.  self insn: 16r89 reg: s encoding base: b encoding offset: offset wide: 0 ]
JoltX86_64 store1: s at: b offset: offset	[ self insn: 16r88 reg: s encoding base: b encoding offset: offset wide: 0 ]

"conditions"

JoltX86_64 eq	[ ^4 ]
JoltX86_64 ne	[ ^5 ]
JoltX86_64 lt	[ ^12 ]
JoltX86_64 ge	[ ^13 ]
JoltX86_64 le	[ ^14 ]
JoltX86_64 gt	[ ^15 ]

JoltX86_64 setR: d if: condition		"d := condition ? 1 : 0, destroys rax"
[
    code byte: 16r0F; byte: 16r90 + condition; byte: 16rC0.
    self insn: 16r0FB6 reg: d encoding rm: 0
]

JoltX86_64 move: d integer: value
[
    (value between: 0 and: 4294967295) ifTrue: [self rex: 0 reg: 0 rm: d encoding.  code byte: 16rB8 + (d encoding \\ 8).  ^code word: value].
    (value between: -2147483648 and: -1) ifTrue: [self rex: 8 reg: 0 rm: d encoding.  code byte: 16rC7.  self modReg: 0 rm: d encoding.  ^code word: value].
    self rex: 8 reg: 0 rm: d encoding.
    code byte: 16rB8 + (d encoding \\ 8); bytes: 8 of: value
]

"The distance starts at the end of its four bytes."

JoltX86_64 distanceTo: aLabel
[
    | place |
    place := code size.
    code word: 0.
    aLabel whenKnown: [:position | code bytes: 4 at: place put: position - place - 4].
]

JoltX86_64 jump: l			[ code byte: 16rE9.  self distanceTo: l ]
JoltX86_64 if: condition jump: l	[ code byte: 16r0F; byte: 16r80 + condition.  self distanceTo: l ]
JoltX86_64 ifZero: r jump: l		[ self testR: r; if: self eq jump: l ]
JoltX86_64 ifNotZero: r jump: l		[ self testR: r; if: self ne jump: l ]

JoltX86_64 enter
[
    code byte: 16r55.							"push rbp"
    self move: fp from: sp.
    frameSize = 0 ifFalse: [self lea: sp at: sp offset: frameSize negated].
]

JoltX86_64 leave			[ code byte: 16rC9; byte: 16rC3 ]	"rsp := rbp, pop rbp, ret"

"A variadic function needs the number of its floating-point arguments in al."

JoltX86_64 call: function result: d
[
    self callC: function floats: 0; move: d from: rax
]

JoltX86_64 callC: function floats: n
[
    self move: rax integer: n; rex: 0 reg: 0 rm: function encoding.
    code byte: 16rFF.
    self modReg: 2 rm: function encoding
]

"---- calls with other types ----"

JoltX86_64 copyRegister					[ ^rax ]
JoltX86_64 address: d base: b offset: offset		[ self lea: d at: b offset: offset ]

"movsd or movss.  The prefix is before the rex byte."

JoltX86_64 loadFloat: number size: bytes at: b offset: offset
[
    code byte: (bytes = 8 ifTrue: [16rF2] ifFalse: [16rF3]).
    self insn: 16r0F10 reg: number base: b encoding offset: offset wide: 0
]

JoltX86_64 storeFloat: number size: bytes at: b offset: offset
[
    code byte: (bytes = 8 ifTrue: [16rF2] ifFalse: [16rF3]).
    self insn: 16r0F11 reg: number base: b encoding offset: offset wide: 0
]

"---- operations with three registers ----"

"An instruction has two operands, and the result replaces the first one.  If the result has the
 register of the second operand, the operation uses rax."

JoltX86_64 target: d operand: b		[ ^d == b ifTrue: [rax] ifFalse: [d] ]

JoltX86_64 operate: message d: d R: a R: b
[
    | t |
    t := self target: d operand: b.
    self move: t from: a; perform: message with: t with: b; move: d from: t
]

JoltX86_64 shift: message d: d R: a R: b		[ self move: rcx from: b; move: d from: a; perform: message with: d ]
JoltX86_64 set: d if: condition R: a R: b	[ self cmpR: a R: b; setR: d if: condition ]
JoltX86_64 divR: d R: a R: b			[ self move: rax from: a; cqo; idivR: b; move: d from: rax ]
JoltX86_64 modR: d R: a R: b			[ self move: rax from: a; cqo; idivR: b; move: d from: rdx ]
JoltX86_64 not: d R: a				[ self testR: a; setR: d if: self eq ]
JoltX86_64 return: reg				[ self move: rax from: reg; emitEpilogue ]

"---- the choice of instructions ----"

JoltX86_64 fits: insn	[ ^insn rhs arg between: -2147483648 and: 2147483647 ]

JoltX86_64Grammar := [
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
	at: #REG  add: #(addrlp4 	)	do: [:op :gen | gen lea: op output at: op arg base offset: op arg offset];
	at: #REG  add: #(indiri1 REG	)	do: [:op :gen | gen load1: op output at: op lhs output offset: 0];
	at: #REG  add: #(indiri2 REG	)	do: [:op :gen | gen load2: op output at: op lhs output offset: 0];
	at: #REG  add: #(indiri4 REG	)	do: [:op :gen | gen load4: op output at: op lhs output offset: 0];
	at: #REG  add: #(indiri8 REG	)	do: [:op :gen | gen load:  op output at: op lhs output offset: 0];
	at: #REG  add: #(asgni1  REG REG)	do: [:op :gen | gen store1: op lhs output at: op rhs output offset: 0];
	at: #REG  add: #(asgni2  REG REG)	do: [:op :gen | gen store2: op lhs output at: op rhs output offset: 0];
	at: #REG  add: #(asgni4  REG REG)	do: [:op :gen | gen store4: op lhs output at: op rhs output offset: 0];
	at: #REG  add: #(asgni8  REG REG)	do: [:op :gen | gen store:  op lhs output at: op rhs output offset: 0];
	at: #REG  add: #(noti4 	 REG	)	do: [:op :gen | gen not: op output R: op lhs output];
	at: #REG  add: #(comi4 	 REG	)	do: [:op :gen | gen move: op output from: op lhs output; notR: op output];
	at: #REG  add: #(negi4 	 REG	)	do: [:op :gen | gen move: op output from: op lhs output; negR: op output];
	at: #REG  add: #(calli4	 REG	)	do: [:op :gen | gen emitCall: op];
	at: #REG  add: #(andi4   REG REG)	do: [:op :gen | gen operate: #andR:R:  d: op output R: op lhs output R: op rhs output];
	at: #REG  add: #(ori4    REG REG)	do: [:op :gen | gen operate: #orR:R:   d: op output R: op lhs output R: op rhs output];
	at: #REG  add: #(xori4 	 REG REG)	do: [:op :gen | gen operate: #xorR:R:  d: op output R: op lhs output R: op rhs output];
	at: #REG  add: #(addi4 	 REG REG)	do: [:op :gen | gen operate: #addR:R:  d: op output R: op lhs output R: op rhs output];
	at: #REG  add: #(subi4 	 REG REG)	do: [:op :gen | gen operate: #subR:R:  d: op output R: op lhs output R: op rhs output];
	at: #REG  add: #(muli4 	 REG REG)	do: [:op :gen | gen operate: #imulR:R: d: op output R: op lhs output R: op rhs output];
	at: #REG  add: #(divi4 	 REG REG)	do: [:op :gen | gen divR: op output R: op lhs output R: op rhs output];
	at: #REG  add: #(modi4 	 REG REG)	do: [:op :gen | gen modR: op output R: op lhs output R: op rhs output];
	at: #REG  add: #(shli4 	 REG REG)	do: [:op :gen | gen shift: #shlR: d: op output R: op lhs output R: op rhs output];
	at: #REG  add: #(shri4 	 REG REG)	do: [:op :gen | gen shift: #sarR: d: op output R: op lhs output R: op rhs output];
	at: #REG  add: #(shru4 	 REG REG)	do: [:op :gen | gen shift: #shrR: d: op output R: op lhs output R: op rhs output];
	at: #REG  add: #(lti4 	 REG REG)	do: [:op :gen | gen set: op output if: gen lt R: op lhs output R: op rhs output];
	at: #REG  add: #(lei4 	 REG REG)	do: [:op :gen | gen set: op output if: gen le R: op lhs output R: op rhs output];
	at: #REG  add: #(eqi4 	 REG REG)	do: [:op :gen | gen set: op output if: gen eq R: op lhs output R: op rhs output];
	at: #REG  add: #(nei4 	 REG REG)	do: [:op :gen | gen set: op output if: gen ne R: op lhs output R: op rhs output];
	at: #REG  add: #(gei4 	 REG REG)	do: [:op :gen | gen set: op output if: gen ge R: op lhs output R: op rhs output];
	at: #REG  add: #(gti4 	 REG REG)	do: [:op :gen | gen set: op output if: gen gt R: op lhs output R: op rhs output];

	"shorter code for common cases"

	at: #REG  add: #(addi4 REG (cnsti4))
		   if: [:op | JoltX86_64 fits: op]
						do: [:op :gen | gen lea: op output at: op lhs output offset: op rhs arg];
	at: #REG  add: #(indiri8 (addi4 REG (cnsti4)))
		   if: [:op | JoltX86_64 fits: op lhs]
						do: [:op :gen | gen load: op output at: op lhs lhs output offset: op lhs rhs arg];
	at: #REG  add: #(indiri8 (addrlp4))	do: [:op :gen | gen load: op output at: op lhs arg base offset: op lhs arg offset];
	at: #REG  add: #(asgni8 REG (addrlp4))	do: [:op :gen | gen store: op lhs output at: op rhs arg base offset: op rhs arg offset];
	at: #VOID add: #(brnz (eqi4 REG REG))	do: [:op :gen | gen cmpR: op lhs lhs output R: op lhs rhs output; if: gen eq jump: op destination];
	at: #VOID add: #(brnz (nei4 REG REG))	do: [:op :gen | gen cmpR: op lhs lhs output R: op lhs rhs output; if: gen ne jump: op destination];
	yourself
]

JoltX86_64 grammar	[ ^JoltX86_64Grammar ]
