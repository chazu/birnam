" VariableNode.st -- the use of a variable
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

{ import: ParseNode }

"I represent the use of a name."

VariableNode : ParseNode (
    name	"String"
    variable	"the variable that the name means"
    level	"the level of the scope that uses it"
)

VariableNode withName: aString position: aPosition
[
    self := self withPosition: aPosition.
    name := aString.
]

VariableNode name		[ ^name ]
VariableNode variable		[ ^variable ]
VariableNode isVariableNode	[ ^true ]

VariableNode encode: encoder	[ ^self encodeLvalue: encoder location: encoder push ]

VariableNode encodeLvalue: encoder location: aLocation
[
    variable isNil ifTrue: [variable := encoder find: name at: position].
    level := encoder level.
    location := aLocation.
]

VariableNode encodeTarget: encoder	[ variable := encoder findTarget: name at: position ]

VariableNode generate: gen		[ variable load:  gen level: level location: location ]
VariableNode generateStore: gen		[ variable store: gen level: level location: location ]


"I represent '...' in an expression: the next argument of a method that takes any number of them."

VarargNode : ParseNode ()

VarargNode encode: encoder	[ location := encoder push ]
VarargNode generate: gen	[ gen loadVararg: location ]


AssignmentNode : ParseNode ( variable value )

AssignmentNode withVariable: aVariableNode value: aNode position: aPosition
[
    self := self withPosition: aPosition.
    variable := aVariableNode.
    value := aNode.
]

AssignmentNode keepsError	[ ^true ]

AssignmentNode encode: encoder
[
    value encode: encoder.
    location := value location.
    variable encodeTarget: encoder; encodeLvalue: encoder location: location.
    (variable variable isGlobal and: [variable variable isConstant])
	ifTrue: [^encoder error: 'cannot assign to ', variable name printString at: position].
]

AssignmentNode generate: gen
[
    value generate: gen.
    variable generateStore: gen.
]
