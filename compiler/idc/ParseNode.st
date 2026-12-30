"							-*- Smalltalk -*-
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

"I am a part of a program.  Each node first encodes itself, and then generates C.

 encode: assigns stack locations and finds variables.  A node at the top level then answers three
 messages: genDeclaration:, genImplementation: and genInitialisation:.

 An _error that nothing looks at must not disappear.  So if the value of a statement is an _error,
 and the statement is not an assignment, the sequence that contains it stops and answers the _error."

ParseNode : Object (
    position	"the ScannerPosition of the source"
    location	"the stack location that receives the value"
)

ParseNode withPosition: aPosition
[
    self := self new.
    position := aPosition.
]

ParseNode position	[ ^position ]
ParseNode location	[ ^location ]

ParseNode isVariableNode	[ ^false ]
ParseNode isSendNode		[ ^false ]
ParseNode isReturnNode		[ ^false ]
ParseNode isNumeric		[ ^false ]	"a literal number or character"
ParseNode isPrototypeNode	[ ^false ]
ParseNode isOpenCodable		[ ^false ]	"a block that needs no function"
ParseNode keepsError		[ ^false ]	"a statement that can have an _error as its value"

"Most nodes at the top level generate nothing in most phases."

ParseNode encode: encoder		[]
ParseNode genDeclaration: gen		[]
ParseNode genImplementation: gen	[]
ParseNode genInitialisation: gen	[]

ParseNode typeName		[ ^nil ]	"the type that a method belongs to"
ParseNode isDefinedHere		[ ^false ]	"a global name that this program defines and uses"
