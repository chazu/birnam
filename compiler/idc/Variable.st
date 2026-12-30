" Variable.st -- the places of variables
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

{ import: Object }

"I represent the place of a named variable.  A variable that a block uses after its scope has gone
 is free.  It lives in the state vector of its scope, at offset."

Variable : Object ( name scope offset )

Variable withName: aString scope: aScope
[
    self := self new.
    name := aString.
    scope := aScope.
]

Variable name		[ ^name ]
Variable scope		[ ^scope ]
Variable offset		[ ^offset ]
Variable isFree		[ ^offset notNil ]
Variable isGlobal	[ ^false ]
Variable isSlot		[ ^false ]

Variable makeFree
[
    offset isNil ifTrue: [offset := scope nextOffset].
    scope exportState.
]

Variable value: gen level: level
[
    "Answer the C expression for the variable.  It can be assigned."
    ^self isFree
	ifTrue:  [gen state: scope distance: level - scope level offset: offset]
	ifFalse: ['v_', name]
]

Variable load: gen level: level location: location
[
    gen line: '  _', location asString, '= ', (self value: gen level: level), ';'
]

Variable store: gen level: level location: location
[
    gen line: '  ', (self value: gen level: level), '= _', location asString, ';'
]


"The value of a global name is read each time, so a later change of the name is visible."

GlobalVariable : Variable ()

GlobalVariable isGlobal		[ ^true ]
GlobalVariable isConstant	[ ^#('nil' 'true' 'false') includes: name ]

GlobalVariable value: gen level: level
[
    ^self isConstant
	ifTrue:  ['bn_', name]
	ifFalse: ['((struct bn_assoc *)g_', name mangled, ')->value']
]


"A named slot of the receiver is a message to self."

SlotVariable : Object (
    name
    receiver	"the Variable self"
)

SlotVariable withName: aString receiver: aVariable
[
    self := self new.
    name := aString.
    receiver := aVariable.
]

SlotVariable name	[ ^name ]
SlotVariable scope	[ ^receiver scope ]
SlotVariable isFree	[ ^receiver isFree ]
SlotVariable isGlobal	[ ^false ]
SlotVariable isSlot	[ ^true ]
SlotVariable makeFree	[ ^receiver makeFree ]

SlotVariable load: gen level: level location: location
[
    gen line: '  _', location asString, '= ', (gen send: '_slotAt:' to: (receiver value: gen level: level) with: (Array with: (gen selector: name))), ';'
]

SlotVariable store: gen level: level location: location
[
    | value |
    value := '_', location asString.
    gen line: '  ', value, '= ', (gen send: '_slotAt:put:' to: (receiver value: gen level: level) with: (Array with: (gen selector: name) with: value)), ';'
]
