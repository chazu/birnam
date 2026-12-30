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

{ import: Dictionary }
{ import: OrderedCollection }

"I represent a lexical scope (a block) and the variables that it defines."

Scope : Object (
    variables		"Dictionary from names to variables"
    outer		"my enclosing Scope"
    level		"the number of functions around me.  A block that is open-coded has the level of its scope"
    tag			"a number unique to me among the scopes that enclose each other"
    stackSize		"the number of stack locations that I use"
    stateSize		"the number of my variables that are free in blocks"
    blocks		"the BlockNodes within me"
    hasExports		"true if an enclosed block uses my variables"
    hasImports		"true if I use variables of an enclosing scope"
    hasHome		"true if a non-local return crosses me"
)

Scope withOuter: aScope
[
    self := self new.
    outer := aScope.
    variables := Dictionary new.
    blocks := OrderedCollection new.
    level := outer isNil ifTrue: [0] ifFalse: [outer level].
    tag := outer isNil ifTrue: [0] ifFalse: [outer tag + 1].
    stackSize := stateSize := 0.
    hasExports := hasImports := hasHome := false.
]

Scope outer			[ ^outer ]
Scope level			[ ^level ]
Scope increaseLevel		[  level := level + 1 ]
Scope tag			[ ^tag ]
Scope stackSize			[ ^stackSize ]
Scope stackSize: anInteger	[  stackSize := anInteger ]
Scope stateSize			[ ^stateSize ]
Scope blocks			[ ^blocks ]
Scope addBlock: aBlockNode	[  blocks add: aBlockNode ]

Scope exportState		[  hasExports := true ]
Scope hasExports		[ ^hasExports ]
Scope importState		[  hasImports := true ]
Scope hasHome			[ ^hasHome ]
Scope needsOuterScope		[ ^hasImports or: [hasHome] ]

Scope nextOffset
[
    stateSize := stateSize + 1.
    ^stateSize - 1
]

Scope noteHome
[
    hasHome := true.
    outer notNil ifTrue: [outer noteHome].
]

Scope at: aString			[ ^variables at: aString ifAbsent: [nil] ]
Scope at: aString put: aVariable	[ ^variables at: aString put: aVariable ]

Scope find: aString
[
    | scope variable |
    scope := self.
    [scope notNil and: [(variable := scope at: aString) isNil]] whileTrue: [scope := scope outer].
    (variable isNil or: [variable isGlobal]) ifTrue: [^variable].
    scope level = level ifFalse: [variable makeFree].
    variable isFree
	ifTrue:
	   [scope := self.
	    [scope == variable scope] whileFalse: [scope importState.  scope := scope outer]].
    ^variable
]
