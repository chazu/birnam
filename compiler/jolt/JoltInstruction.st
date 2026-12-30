" JoltInstruction.st -- trees of abstract instructions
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
{ import: JoltResource }

"Trees of abstract instructions.  The compiler of a tree has these steps:

   reduceTo:in:for:	choose a rule of the machine's grammar for each instruction
   findSources		find the instructions that need a register for their value
   clobberRegisters:	record the registers that a call destroys while a value is live
   allocateRegisters:	give a register to each value, and spill values if there are too few
   generate:		write the machine instructions

 A value is a machine word: an oop, or raw bits."

JoltInstruction : Object (
    parent	"the instruction that consumes my value, or that contains me"
    type	"#REG, #VOID or nil: the kind of place for my value"
    source	"the instruction that allocates the register of my value, or nil"
    output	"the register of my value"
    clobbered	"the registers that lose their contents while my value is live"
    nextLive	"the instruction before me whose value is still live"
    generator	"the block that writes my machine code"
)

JoltInstruction parent: anInsn		[  parent := anInsn ]
JoltInstruction parent			[ ^parent ]
JoltInstruction type			[ ^type ]
JoltInstruction source			[ ^source ]
JoltInstruction output: aRegister	[  output := aRegister ]
JoltInstruction output			[ ^output ]
JoltInstruction nextLive: anInsn	[  nextLive := anInsn ]
JoltInstruction nextLive		[ ^nextLive ]

JoltInstruction isVoid			[ ^false ]
JoltInstruction isSpill			[ ^false ]
JoltInstruction needsRegister		[ ^type == #REG ]

JoltInstruction clobberRegister: aRegister
[
    clobbered isNil ifTrue: [clobbered := JoltRegisterSet new].
    clobbered add: aRegister.
]

JoltInstruction clobberAllRegistersIn: insn
[
    clobbered notNil ifTrue: [clobbered do: [:reg | insn clobberRegister: reg]]
]

JoltInstruction clobbers: aRegister	[ ^clobbered notNil and: [clobbered includes: aRegister] ]

JoltInstruction releaseSpill		[]
JoltInstruction releaseRegister		[ output notNil ifTrue: [output release] ]
JoltInstruction reload: gen		[]
JoltInstruction dropped			[ ^DROP lhs: self ]

JoltInstruction assertType: aSymbol
[
    type == aSymbol ifFalse: [^self error: 'internal error: ', self debugName, ' has the wrong type']
]

"---- the shapes of instructions ----"

"neither generates nor consumes a value"

JoltStatement : JoltInstruction ()

JoltStatement isVoid			[ ^true ]
JoltStatement findSources		[ ^nil ]
JoltStatement clobberRegisters: gen	[ gen clobberRegisters: self ]
JoltStatement allocateRegisters: gen	[ self assertType: #VOID.  ^nil ]
JoltStatement dropped			[]


"generates a value"

JoltLeaf : JoltInstruction ( arg )

JoltLeaf arg: anObject
[
    self := self new.
    arg := anObject.
]

JoltLeaf arg				[ ^arg ]
JoltLeaf findSources			[ ^self needsRegister ifTrue: [source := self] ]

JoltLeaf clobberRegisters: gen
[
    source notNil ifTrue: [gen noteLive: self].
    gen clobberRegisters: self.
]

JoltLeaf allocateRegisters: gen		[ ^source == self ifTrue: [output := gen allocateRegister: self] ]


"the next parameter of the function goes to a JoltLocal"

JoltParam : JoltStatement ( arg )

JoltParam arg: aLocal
[
    self := self new.
    arg := aLocal.
]

JoltParam allocateRegisters: gen
[
    arg location: gen allocateParam.
    ^super allocateRegisters: gen
]


"generates a value, consumes a value"

JoltUnary : JoltInstruction ( lhs )

JoltUnary lhs: anInsn
[
    self := self new.
    lhs := anInsn.
    anInsn parent: self.
]

JoltUnary lhs				[ ^lhs ]

JoltUnary findSources
[
    source := lhs findSources.
    source isNil ifTrue: [self needsRegister ifTrue: [source := self]].
    ^source
]

JoltUnary clobberRegisters: gen
[
    lhs clobberRegisters: gen.
    source == self ifTrue: [gen noteLive: self].
    gen clobberRegisters: self.
]

JoltUnary allocateRegisters: gen
[
    lhs allocateRegisters: gen.
    ^output := source == self ifTrue: [gen allocateRegister: self] ifFalse: [lhs output]
]


"generates a value, consumes two values"

JoltBinary : JoltUnary ( rhs )

JoltBinary lhs: left rhs: right
[
    self := self lhs: left.
    rhs := right.
    right parent: self.
]

JoltBinary rhs				[ ^rhs ]

JoltBinary findSources
[
    super findSources.
    rhs findSources.
    ^source
]

JoltBinary clobberRegisters: gen
[
    lhs clobberRegisters: gen.
    rhs clobberRegisters: gen.
    gen clobberRegisters: self.
    rhs source notNil ifTrue: [gen noteDead: rhs].
    source == self ifTrue: [gen noteLive: self].
]

JoltBinary allocateRegisters: gen
[
    lhs allocateRegisters: gen.
    rhs allocateRegisters: gen.
    (lhs isSpill and: [lhs output == rhs output]) ifTrue: [rhs := rhs movedIn: gen].
    rhs releaseSpill; releaseRegister.
    lhs releaseSpill.
    ^output := source == self ifTrue: [gen allocateRegister: self] ifFalse: [lhs output]
]

JoltBinary spillRegisterFor: insn in: gen
[
    | reg |
    reg := super spillRegisterFor: insn in: gen.
    reg notNil ifTrue: [^reg].
    (reg := lhs spilledRegisterFor: insn) isNil ifTrue: [^nil].
    lhs := lhs spilledIn: gen.
    ^reg
]


"consumes a value"

JoltSink : JoltUnary ()

JoltSink isVoid				[ ^true ]
JoltSink dropped			[]
JoltSink findSources			[ lhs findSources.  ^nil ]

JoltSink clobberRegisters: gen
[
    lhs clobberRegisters: gen.
    gen clobberRegisters: self.
    lhs source notNil ifTrue: [gen noteDead: lhs].
]

JoltSink allocateRegisters: gen
[
    self assertType: #VOID.
    lhs allocateRegisters: gen; releaseRegister.
    ^nil
]


"A sequence.  Its value is the value of the instructions in it that generate one: more than one of
 them has a value if there are branches."

JoltBlock : JoltInstruction (
    variables		"the JoltLocals that live as long as the block"
    instructions
    inputs		"the instructions that can give the value, or nil"
)

JoltBlock initialize
[
    super initialize.
    instructions := OrderedCollection new.
    variables := OrderedCollection new.
]

JoltBlock addVariable: aLocal		[  variables add: aLocal ]
JoltBlock instructions			[ ^instructions ]

JoltBlock add: insn
[
    insn isVoid ifFalse: [inputs := OrderedCollection new].
    insn parent: self.
    ^instructions add: insn
]

JoltBlock name				[ ^#block ]
JoltBlock isVoid			[ ^inputs isNil ]
JoltBlock dropped			[ ^self isVoid ifFalse: [super dropped] ifTrue: [self] ]

JoltBlock findSources
[
    instructions do: [:insn | insn findSources notNil ifTrue: [source := self]].
    ^source
]

JoltBlock clobberRegisters: gen
[
    instructions do: [:insn |
	insn clobberRegisters: gen.
	insn isVoid
	    ifFalse:
	       [inputs add: gen lastLive.
		gen lastLive clobberAllRegistersIn: self.
		gen noteDead: insn.
		type isNil ifTrue: [type := insn type].
		self assertType: insn type]].
    source isNil == inputs isNil ifFalse: [^self error: 'internal error: a block has a value and no register'].
    inputs notNil ifTrue: [gen noteLive: self] ifFalse: [type := #VOID]
]

JoltBlock allocateRegisters: gen
[
    | reg |
    self assertType: (source notNil ifTrue: [#REG] ifFalse: [#VOID]).
    variables do: [:var | var allocate: gen].
    inputs notNil
	ifTrue:
	   [reg := gen allocateRegister: self.
	    inputs do: [:insn | insn output: reg].
	    reg release].
    output := nil.	"no spill of this register before the block is complete"
    instructions do: [:insn | insn allocateRegisters: gen; releaseSpill; releaseRegister].
    reg notNil ifTrue: [reg allocate.  output := reg].
    variables do: [:var | var location release].
    ^output
]


"The first argument is the address of the function."

JoltCall : JoltInstruction ( arguments )

JoltCall function: anInsn
[
    self := self new.
    arguments := OrderedCollection new.
    self addArgument: anInsn.
]

JoltCall addArgument: anInsn		[ anInsn parent: self.  arguments add: anInsn ]
JoltCall function			[ ^arguments first ]
JoltCall argumentAt: index		[ ^arguments at: index + 1 ]
JoltCall arity				[ ^arguments size - 1 ]

JoltCall findSources
[
    arguments do: [:arg | arg findSources].
    ^self needsRegister ifTrue: [source := self]
]

JoltCall clobberRegisters: gen
[
    arguments do: [:arg | arg clobberRegisters: gen].
    arguments size downTo: 1 do: [:i | gen noteDead: (arguments at: i)].
    gen clobberRegisters: self.
    source notNil ifTrue: [gen noteLive: self].
]

JoltCall allocateRegisters: gen
[
    | reg |
    reg := output.
    output := nil.	"no spill of this register before the call is complete"
    arguments do: [:arg | arg allocateRegisters: gen].
    arguments do: [:arg | arg releaseSpill; releaseRegister].
    output := reg.
    ^source notNil ifTrue: [output := gen allocateRegister: self]
]

JoltCall spillRegisterFor: insn in: gen
[
    | reg |
    reg := super spillRegisterFor: insn in: gen.
    reg notNil ifTrue: [^reg].
    arguments doWithIndex: [:arg :index |
	(reg := arg spilledRegisterFor: insn) notNil
	    ifTrue:
	       [arguments at: index put: (arg spilledIn: gen).
		^reg]].
    ^nil
]

"---- values that move to the frame ----"

JoltSpill : JoltUnary ( location )

JoltSpill isSpill			[ ^true ]
JoltSpill location: aTemporary		[  location := aTemporary ]
JoltSpill releaseSpill			[ location release.  output allocate ]
JoltSpill reload: gen			[ gen reload: output from: location ]
JoltSpill clobbers: aRegister		[ ^lhs source clobbers: aRegister ]	"the source has the record"

"The outer instructions give their registers first."

JoltInstruction spillRegisterFor: insn in: gen
[
    ^parent notNil ifTrue: [parent spillRegisterFor: insn in: gen]
]

JoltInstruction spilledRegisterFor: insn
[
    (output isNil or: [output live not]) ifTrue: [^nil].
    (self == insn or: [insn clobbers: output]) ifTrue: [^nil].
    ^output
]

JoltSpill spilledRegisterFor: insn	[ ^nil ]

JoltInstruction spilledIn: gen
[
    | spill consumer |
    consumer := parent.
    spill := JoltSpill lhs: self.
    spill output: output; parent: consumer; location: gen allocateSpill.
    ^spill
]

"The reload of a spilled lhs needs the register that my value is in.  Spill my value too, and
 reload it to a different register."

JoltInstruction movedIn: gen
[
    | spill |
    spill := self spilledIn: gen.
    spill output: nil.
    spill output: (gen allocateRegister: spill).	"my register is still live, so this is a different one"
    spill releaseRegister.
    self releaseRegister.
    ^spill
]

"---- branches ----"

JoltBranch : JoltStatement ( destination )

JoltBranch to: aLabel
[
    self := self new.
    destination := aLabel.
]

JoltBranch destination			[ ^destination ]

JoltConditionalBranch : JoltSink ( destination )

JoltConditionalBranch if: anInsn to: aLabel
[
    self := self lhs: anInsn.
    destination := aLabel.
]

JoltConditionalBranch destination	[ ^destination ]


JoltLabel : JoltStatement (
    position	"in the machine code, or nil if it is not known"
    uses	"blocks that write the position into the instructions that need it"
)

JoltLabel initialize			[ super initialize.  uses := OrderedCollection new ]
JoltLabel name				[ ^#label ]

JoltLabel whenKnown: aBlock		[ position isNil ifTrue: [uses add: aBlock] ifFalse: [aBlock value: position] ]

JoltLabel position: anInteger
[
    position := anInteger.
    uses do: [:block | block value: position].
]

JoltLabel assertKnown			[ position isNil ifTrue: [^self error: 'a goto has no label'] ]

"---- calls with other types ----"

"The arguments and the results of a C function can be floating-point numbers and structures.  Then
 they are not values of instructions.  They are in a JoltLocal, the image, and each JoltPart says
 how one piece of the image moves to or from a register or the stack."

JoltPart : Object (
    place	"#integer or #float: a register.  #stack"
    number	"of the register, or the offset in the arguments on the stack"
    size	"in bytes"
    offset	"in the image"
    isAddress	"true if the address of this place in the image moves, and not its contents"
)

JoltPart place: aSymbol number: anInteger size: bytes offset: inImage
[
    self := self new.
    place := aSymbol.
    number := anInteger.
    size := bytes.
    offset := inImage.
    isAddress := false.
]

JoltPart beAddress	[  isAddress := true ]
JoltPart isAddress	[ ^isAddress ]
JoltPart place		[ ^place ]
JoltPart number		[ ^number ]
JoltPart size		[ ^size ]
JoltPart offset		[ ^offset ]
JoltPart printOn: aStream
[
    aStream nextPutAll: place; space; print: number; nextPut: $/; print: size; nextPut: $@; print: offset.
    isAddress ifTrue: [aStream nextPutAll: ' address']
]


"The parts of the arguments go out, the function at the address lhs runs, and the results come in."

JoltTypedCall : JoltSink ( image arguments results stackSize )

JoltTypedCall function: anInsn image: aLocal arguments: parts stackSize: bytes results: others
[
    self := self lhs: anInsn.
    image := aLocal.
    arguments := parts.
    stackSize := bytes.
    results := others.
]

JoltTypedCall image			[ ^image ]
JoltTypedCall arguments			[ ^arguments ]
JoltTypedCall results			[ ^results ]
JoltTypedCall stackSize			[ ^stackSize ]

"In a function that C calls: the arguments come in, right after ENTER.  Or the results go out, and
 the function returns."

JoltTransfer : JoltStatement ( image parts )

JoltTransfer image: aLocal parts: aCollection
[
    self := self new.
    image := aLocal.
    parts := aCollection.
]

JoltTransfer image			[ ^image ]
JoltTransfer parts			[ ^parts ]

"---- the instructions ----"

"The names are from machines with 32 bits, but a value has 64 bits.  Only the instructions that use
 memory have a size: INDIRI4 and ASGNI4 use 4 bytes, INDIRI8 and ASGNI8 use a word.  The value of
 lhs goes to the address rhs."

CNSTI4  : JoltLeaf ()	CNSTI4  name [ ^#cnsti4	 ]	"an integer"
ADDRLP4 : JoltLeaf ()	ADDRLP4 name [ ^#addrlp4 ]	"the address of a JoltLocal"
PARAMI4	: JoltParam ()	PARAMI4	name [ ^#parami4 ]

INDIRI1	: JoltUnary ()	INDIRI1	name [ ^#indiri1 ]
INDIRI2	: JoltUnary ()	INDIRI2	name [ ^#indiri2 ]
INDIRI4	: JoltUnary ()	INDIRI4	name [ ^#indiri4 ]
INDIRI8	: JoltUnary ()	INDIRI8	name [ ^#indiri8 ]
NEGI4   : JoltUnary ()	NEGI4   name [ ^#negi4	 ]
NOTI4   : JoltUnary ()	NOTI4   name [ ^#noti4	 ]	"1 if the value is 0"
COMI4   : JoltUnary ()	COMI4   name [ ^#comi4	 ]	"all bits change"

ASGNI1  : JoltBinary ()	ASGNI1  name [ ^#asgni1	 ]
ASGNI2  : JoltBinary ()	ASGNI2  name [ ^#asgni2	 ]
ASGNI4  : JoltBinary ()	ASGNI4  name [ ^#asgni4	 ]
ASGNI8  : JoltBinary ()	ASGNI8  name [ ^#asgni8	 ]
ADDI4   : JoltBinary ()	ADDI4   name [ ^#addi4	 ]
SUBI4   : JoltBinary ()	SUBI4   name [ ^#subi4	 ]
MULI4   : JoltBinary ()	MULI4   name [ ^#muli4	 ]
DIVI4   : JoltBinary ()	DIVI4   name [ ^#divi4	 ]
MODI4   : JoltBinary ()	MODI4   name [ ^#modi4	 ]
ANDI4   : JoltBinary ()	ANDI4   name [ ^#andi4	 ]
ORI4    : JoltBinary ()	ORI4    name [ ^#ori4	 ]
XORI4   : JoltBinary ()	XORI4   name [ ^#xori4	 ]
SHLI4   : JoltBinary ()	SHLI4   name [ ^#shli4	 ]
SHRI4   : JoltBinary ()	SHRI4   name [ ^#shri4	 ]	"keeps the sign"
SHRU4   : JoltBinary ()	SHRU4   name [ ^#shru4	 ]
LTI4    : JoltBinary ()	LTI4    name [ ^#lti4	 ]
LEI4    : JoltBinary ()	LEI4    name [ ^#lei4	 ]
EQI4    : JoltBinary ()	EQI4    name [ ^#eqi4	 ]
NEI4    : JoltBinary ()	NEI4    name [ ^#nei4	 ]
GEI4    : JoltBinary ()	GEI4    name [ ^#gei4	 ]
GTI4    : JoltBinary ()	GTI4    name [ ^#gti4	 ]

CALLI4	: JoltCall ()	CALLI4	name [ ^#calli4	 ]

CALLC	: JoltTypedCall ()	CALLC	name [ ^#callc	 ]
ACCEPT	: JoltTransfer ()	ACCEPT	name [ ^#accept	 ]
RETC	: JoltTransfer ()	RETC	name [ ^#retc	 ]

ENTER   : JoltStatement ()		ENTER   name [ ^#enter	 ]
RETV    : JoltStatement ()		RETV    name [ ^#retv	 ]
RETI4   : JoltSink ()			RETI4   name [ ^#reti4	 ]
DROP    : JoltSink ()			DROP    name [ ^#drop	 ]
BRA	: JoltBranch ()			BRA	name [ ^#bra	 ]
BRNZ	: JoltConditionalBranch ()	BRNZ	name [ ^#brnz	 ]
BRZ	: JoltConditionalBranch ()	BRZ	name [ ^#brz 	 ]

"---- the choice of machine instructions ----"

JoltInstruction reduceTo: aSymbol in: aGrammar for: gen
[
    (aGrammar rulesAt: aSymbol at: self name) do: [:rule |
	((self matchPattern: rule pattern in: aGrammar for: gen) and: [rule accepts: self])
	    ifTrue:
	       [generator := rule action.
		type := aSymbol.
		^true]].
    ^false
]

JoltBlock reduceTo: aSymbol in: aGrammar for: gen
[
    instructions do: [:insn |
	(insn reduceTo: (insn isVoid ifTrue: [#VOID] ifFalse: [aSymbol]) in: aGrammar for: gen) ifFalse: [^false]].
    type := aSymbol.
    ^true
]

JoltCall reduceTo: aSymbol in: aGrammar for: gen
[
    (super reduceTo: aSymbol in: aGrammar for: gen) ifFalse: [^false].
    2 to: arguments size do: [:i | ((arguments at: i) reduceTo: #REG in: aGrammar for: gen) ifFalse: [^false]].
    gen noteCall: self.
    ^true
]

JoltTypedCall reduceTo: aSymbol in: aGrammar for: gen
[
    gen noteStack: stackSize.
    ^super reduceTo: aSymbol in: aGrammar for: gen
]

"A pattern is the symbol REG, or an Array with the name of an instruction and patterns for its values."

JoltInstruction matchPattern: aPattern in: aGrammar for: gen
[
    ^aPattern isSymbol
	ifTrue:  [type == aPattern or: [self reduceTo: aPattern in: aGrammar for: gen]]
	ifFalse: [aPattern first == self name and: [self matchArguments: aPattern in: aGrammar for: gen]]
]

JoltInstruction matchArguments: p in: g for: gen	[ ^true ]
JoltUnary  matchArguments: p in: g for: gen	[ ^lhs matchPattern: p second in: g for: gen ]
JoltBinary matchArguments: p in: g for: gen	[ ^(lhs matchPattern: p second in: g for: gen) and: [rhs matchPattern: p third in: g for: gen] ]
JoltCall   matchArguments: p in: g for: gen	[ ^self function matchPattern: p second in: g for: gen ]

JoltInstruction generate: gen	[ generator notNil ifTrue: [generator value: self value: gen] ]
JoltUnary  generate: gen	[ lhs generate: gen.  super generate: gen ]
JoltBinary generate: gen	[ lhs generate: gen.  rhs generate: gen.  lhs reload: gen.  rhs reload: gen.  generator notNil ifTrue: [generator value: self value: gen] ]
JoltBlock  generate: gen	[ instructions do: [:insn | insn generate: gen] ]
JoltCall   generate: gen	[ arguments do: [:insn | insn generate: gen].  super generate: gen ]
JoltSpill  generate: gen	[ lhs generate: gen.  gen spill: lhs output to: location ]

"---- printing, to look at a tree ----"

JoltInstruction printTreeOn: aStream indent: n
[
    n timesRepeat: [aStream nextPutAll: '| '].
    aStream nextPutAll: self debugName.
    self printArgumentOn: aStream.
    type notNil ifTrue: [aStream nextPutAll: ' '; nextPutAll: type].
    output notNil ifTrue: [aStream nextPutAll: ' -> '; print: output].
    aStream nl.
    self inner do: [:insn | insn printTreeOn: aStream indent: n + 1].
]

JoltInstruction printArgumentOn: aStream	[]
JoltLeaf   printArgumentOn: aStream		[ aStream space; print: arg ]
JoltInstruction inner				[ ^#() ]
JoltUnary  inner				[ ^Array with: lhs ]
JoltBinary inner				[ ^Array with: lhs with: rhs ]
JoltBlock  inner				[ ^instructions ]
JoltCall   inner				[ ^arguments ]
