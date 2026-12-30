" JoltResource.st -- registers and places in the frame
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

{ import: OrderedCollection }

"Registers, and places in the stack frame.  The count says how many instructions use the resource."

JoltResource : Object ( refCount used )

JoltResource initialize
[
    super initialize.
    refCount := 0.
    used := false.
]

JoltResource allocate	[  refCount := refCount + 1.  used := true ]
JoltResource release	[  refCount = 0 ifTrue: [^self error: 'internal error: the resource is free'].  refCount := refCount - 1 ]
JoltResource live	[ ^refCount > 0 ]
JoltResource used	[ ^used ]


JoltRegister : JoltResource ( name encoding )

JoltRegister withName: aString encoding: anInteger
[
    self := self new.
    name := aString.
    encoding := anInteger.
]

JoltRegister encoding		[ ^encoding ]
JoltRegister printOn: aStream	[ aStream nextPutAll: name ]


JoltRegisterSet : OrderedCollection ()

JoltRegisterSet add: aRegister	[ (self includes: aRegister) ifFalse: [super add: aRegister].  ^aRegister ]

JoltRegisterSet freeFor: insn		"nil if there is none"
[
    self do: [:reg | (reg live or: [insn clobbers: reg]) ifFalse: [^reg]].
    ^nil
]


"A place in the frame: a number of words at base + offset."

JoltTemporary : JoltResource ( base offset words )

JoltTemporary withBase: aRegister words: anInteger
[
    self := self new.
    base := aRegister.
    offset := 0.
    words := anInteger.
]

JoltTemporary base		[ ^base ]
JoltTemporary base: aRegister	[  base := aRegister ]
JoltTemporary offset		[ ^offset ]
JoltTemporary offset: anInteger	[  offset := anInteger ]
JoltTemporary words		[ ^words ]
JoltTemporary printOn: aStream	[ aStream print: offset; nextPut: $@; print: base ]
