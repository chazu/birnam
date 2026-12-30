" JoltCodeGenerator.st -- from trees to machine code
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
{ import: JoltInstruction }
{ import: JoltGrammar }
{ import: MachineCode }

"I translate a tree of instructions into machine code.  Below me there is one generator for each
 kind of processor."

JoltCodeGenerator : Object (
    ccrs		"the registers that a call destroys"
    csrs		"the registers that a called function saves"
    argumentRegisters
    fp sp
    spills temps params	"JoltTemporaries"
    lastLive		"the newest instruction whose value is live"
    parametersSize	"bytes for arguments that go to the stack"
    localsSize		"bytes from the stack pointer to the saved registers"
    frameSize
    code		"a MachineCode"
)

JoltCodeGenerator initialize
[
    super initialize.
    ccrs := JoltRegisterSet new.
    csrs := JoltRegisterSet new.
    argumentRegisters := OrderedCollection new.
    spills := OrderedCollection new.
    temps := OrderedCollection new.
    params := OrderedCollection new.
    parametersSize := 0.
    code := MachineCode new.
]

JoltCodeGenerator compile: aBlock
[
    "Answer the MachineCode for a tree."
    (aBlock reduceTo: #VOID in: self grammar for: self) ifFalse: [^self error: 'internal error: no rule for an instruction'].
    aBlock findSources.
    aBlock clobberRegisters: self.
    lastLive notNil ifTrue: [^self error: 'internal error: a register is live at the end'].
    aBlock allocateRegisters: self.
    self finaliseFrame.
    aBlock generate: self.
    ^code
]

"---- live values ----"

JoltCodeGenerator lastLive		[ ^lastLive ]
JoltCodeGenerator noteLive: insn	[ insn nextLive: lastLive.  lastLive := insn ]
JoltCodeGenerator noteDead: insn	[ lastLive := lastLive nextLive ]

JoltCodeGenerator clobberRegister: aRegister
[
    | insn |
    insn := lastLive.
    [insn notNil]
	whileTrue:
	   [insn clobberRegister: aRegister.
	    insn := insn nextLive]
]

JoltInstruction clobbersAny	[ ^false ]
JoltCall clobbersAny		[ ^true ]

JoltCodeGenerator clobberRegisters: insn	[ insn clobbersAny ifTrue: [ccrs do: [:reg | self clobberRegister: reg]] ]

"---- registers and places in the frame ----"

JoltCodeGenerator allocateRegister: insn
[
    | reg |
    reg := insn output.
    reg isNil ifTrue: [reg := ccrs freeFor: insn].
    reg isNil ifTrue: [reg := csrs freeFor: insn].
    reg notNil ifTrue: [reg allocate.  ^reg].
    "another value moves to the frame, and its register stays allocated"
    reg := insn parent notNil ifTrue: [insn parent spillRegisterFor: insn in: self].
    reg isNil ifTrue: [^self error: 'internal error: no register is free'].
    ^reg
]

"finaliseFrame sets the offsets"

JoltCodeGenerator placeIn: places words: words
[
    | place |
    place := words = 1 ifTrue: [places detect: [:each | each live not and: [each words = 1]] ifNone: [nil]].
    place isNil ifTrue: [place := places add: (JoltTemporary withBase: sp words: words)].
    place allocate.
    ^place
]

JoltCodeGenerator allocateParam			[ | place | place := params add: (JoltTemporary withBase: sp words: 1).  place allocate.  ^place ]
JoltCodeGenerator allocateSpill			[ ^self placeIn: spills words: 1 ]
JoltCodeGenerator allocateTemp: words		[ ^self placeIn: temps words: words ]

JoltCodeGenerator noteCall: call
[
    parametersSize := parametersSize max: call arity - argumentRegisters size * 8.
]

"
  | other arguments	  |
  |-----------------------| <- fp + 16
  | saved fp, return addr | <- fp
  | saved registers	  |
  | arguments in registers|
  | temps, spills	  |
  | outgoing arguments	  | <- sp
"

JoltCodeGenerator finaliseFrame
[
    | offset |
    offset := parametersSize.
    spills do: [:place | place offset: offset.  offset := offset + 8].
    temps  do: [:place | place offset: offset.  offset := place words * 8 + offset].
    params doWithIndex: [:place :index |
	index <= argumentRegisters size
	    ifTrue:  [place offset: offset.  offset := offset + 8]
	    ifFalse: [place base: fp; offset: index - 1 - argumentRegisters size * 8 + 16]].
    localsSize := offset.
    csrs do: [:reg | reg used ifTrue: [offset := offset + 8]].
    frameSize := offset + 15 // 16 * 16.
]

JoltCodeGenerator savedRegistersDo: aBlock
[
    | offset |
    offset := localsSize.
    csrs do: [:reg | reg used ifTrue: [aBlock value: reg value: offset.  offset := offset + 8]].
]

JoltCodeGenerator emitPrologue
[
    self enter.
    self savedRegistersDo: [:reg :offset | self store: reg at: sp offset: offset].
    params doWithIndex: [:place :index |
	index <= argumentRegisters size ifTrue: [self store: (argumentRegisters at: index) at: place base offset: place offset]].
]

JoltCodeGenerator emitEpilogue
[
    self savedRegistersDo: [:reg :offset | self load: reg at: sp offset: offset].
    self leave.
]

"The values are never in argument registers, so these moves cannot destroy a value."

JoltCodeGenerator emitCall: call
[
    call arity downTo: 1 do: [:index |
	| insn |
	insn := call argumentAt: index.
	insn reload: self.
	index <= argumentRegisters size
	    ifTrue:  [self move: (argumentRegisters at: index) from: insn output]
	    ifFalse: [self store: insn output at: sp offset: index - 1 - argumentRegisters size * 8]].
    call function reload: self.
    self call: call function output result: call output.
]

JoltCodeGenerator spill: reg to: place		[ self store: reg at: place base offset: place offset ]
JoltCodeGenerator reload: reg from: place	[ self load:  reg at: place base offset: place offset ]
JoltCodeGenerator define: aLabel		[ aLabel position: code size ]
