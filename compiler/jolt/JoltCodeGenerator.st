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
JoltTypedCall clobbersAny	[ ^true ]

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
    self noteStack: call arity - argumentRegisters size * 8
]

JoltCodeGenerator noteStack: bytes	[ parametersSize := parametersSize max: bytes + 7 // 8 * 8 ]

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

"---- calls with other types ----"

"The machine has these messages: copyRegister, a register that no value and no argument uses.
 loadFloat:size:at:offset: and storeFloat:size:at:offset:, with the number of a register.
 callC:floats: with the address of the function."

JoltCodeGenerator size: bytes load: reg at: base offset: offset
[
    bytes = 8 ifTrue: [^self load:  reg at: base offset: offset].
    bytes = 4 ifTrue: [^self load4: reg at: base offset: offset].
    bytes = 2 ifTrue: [^self load2: reg at: base offset: offset].
    bytes = 1 ifTrue: [^self load1: reg at: base offset: offset].
    ^self error: 'internal error: the size of a part'
]

JoltCodeGenerator size: bytes store: reg at: base offset: offset
[
    bytes = 8 ifTrue: [^self store:  reg at: base offset: offset].
    bytes = 4 ifTrue: [^self store4: reg at: base offset: offset].
    bytes = 2 ifTrue: [^self store2: reg at: base offset: offset].
    bytes = 1 ifTrue: [^self store1: reg at: base offset: offset].
    ^self error: 'internal error: the size of a part'
]

JoltCodeGenerator send: part from: image	"to a register or to the stack"
[
    | reg offset |
    offset := image offset + part offset.
    part place == #float ifTrue: [^self loadFloat: part number size: part size at: image base offset: offset].
    reg := part place == #integer ifTrue: [self registerNumber: part number] ifFalse: [self copyRegister].
    part isAddress
	ifTrue:  [self address: reg base: image base offset: offset]
	ifFalse: [self size: part size load: reg at: image base offset: offset].
    part place == #stack ifTrue: [self size: part size store: reg at: sp offset: part number]
]

"The arguments on the stack are above the frame of this function."

JoltCodeGenerator receive: part in: image
[
    | reg offset |
    offset := image offset + part offset.
    part place == #float ifTrue: [^self storeFloat: part number size: part size at: image base offset: offset].
    part place == #integer
	ifTrue:  [reg := self registerNumber: part number]
	ifFalse: [reg := self copyRegister.  self size: part size load: reg at: fp offset: part number + 16].
    self size: part size store: reg at: image base offset: offset
]

"The stack goes first, because the copy of an address can be long.  No register of an argument
 changes after it has its value."

JoltCodeGenerator emitTypedCall: call
[
    | function |
    function := call lhs output.
    call arguments do: [:part | part place == #stack ifTrue:  [self send: part from: call image location]].
    call arguments do: [:part | part place == #stack ifFalse: [self send: part from: call image location]].
    self callC: function floats: (call arguments inject: 0 into: [:n :part | part place == #float ifTrue: [n + 1] ifFalse: [n]]).
    call results do: [:part | self receive: part in: call image location]
]

JoltCodeGenerator emitAccept: insn	[ insn parts do: [:part | self receive: part in: insn image location] ]

JoltCodeGenerator emitTypedReturn: insn
[
    insn parts do: [:part | self send: part from: insn image location].
    self emitEpilogue
]

JoltCodeGenerator spill: reg to: place		[ self store: reg at: place base offset: place offset ]
JoltCodeGenerator reload: reg from: place	[ self load:  reg at: place base offset: place offset ]
JoltCodeGenerator define: aLabel		[ aLabel position: code size ]
