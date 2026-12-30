"							-*- Smalltalk -*-
  Copyright (c) 2005-2007 Ian Piumarta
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

{ import: Scope }
{ import: Variable }
{ import: Set }

"I assign a stack location to each value, a tag to each literal, and a variable to each name."

Encoder : Object (
    compiler		"knows the global names, and gets the errors"
    globals		"the outermost scope"
    scope		"the current scope"
    count		"the number of stack locations in use"
    maximum		"the largest value of count"
    outerCounts		"the counts of the outer scopes"
    selectors		"Dictionary from selectors to their names in C"
    selectorNames	"the selectors in the order of their first use"
    literals		"the literals of this method, in order"
    literalTags		"Dictionary from literals to tags"
    lastTag
    methodType		"the type of the current method, or nil"
    implementations	"Dictionary from a type and a selector to the number of their methods"
)

Encoder for: aCompiler
[
    self := self new.
    compiler := aCompiler.
    globals := scope := Scope withOuter: nil.
    count := maximum := lastTag := 0.
    outerCounts := OrderedCollection new.
    selectors := Dictionary new.
    selectorNames := OrderedCollection new.
    literals := OrderedCollection new.
    literalTags := Dictionary new.
    implementations := Dictionary new.
]

Encoder scope			[ ^scope ]
Encoder level			[ ^scope level ]
Encoder globals			[ ^globals ]
Encoder methodType		[ ^methodType ]
Encoder methodType: aNode	[  methodType := aNode ]

Encoder error: message at: aPosition	[ ^compiler error: message at: aPosition ]

"---- selectors ----"

"a-zA-Z0-9 -> same    ':' -> '_'    other -> '_' and two hexadecimal digits"

String mangled
[
    | out |
    out := (String new: self size * 2) writeStream.
    self do: [:char |
	(char isLetter or: [char isDigit])
	    ifTrue:  [out nextPut: char]
	    ifFalse:
	       [out nextPut: $_.
		char = $: ifFalse:
		   [out nextPut: (Character digitValue: char value // 16); nextPut: (Character digitValue: char value \\ 16)]]].
    ^out contents
]

Encoder addSelector: aString
[
    selectors at: aString ifAbsent:
       [selectorNames add: aString.
	selectors at: aString put: aString mangled]
]

Encoder selectorNames		[ ^selectorNames ]
Encoder mangled: aSelector	[ ^selectors at: aSelector ]

Encoder noteImplementation: selector in: typeName at: aPosition
[
    "Answer how many methods the type already has for the selector."
    | key number |
    key := typeName, ' ', selector.
    number := implementations at: key ifAbsent: [0].
    number > 0 ifTrue: [compiler warn: typeName, '.', selector, ' redefined' at: aPosition].
    implementations at: key put: number + 1.
    ^number
]

"---- scopes ----"

Encoder beginScope	[ ^scope := Scope withOuter: scope ]
Encoder endScope	[  scope := scope outer ]

Encoder beginBlock
[
    scope stackSize: maximum.
    outerCounts addLast: count.
    self beginScope.
    count := maximum := 0.
    scope increaseLevel.
    ^scope
]

Encoder endBlock
[
    scope stackSize: maximum.
    self endScope.
    maximum := scope stackSize.
    count := outerCounts removeLast.
]

"---- variables ----"

Encoder declare: aVariable at: aPosition
[
    (scope find: aVariable name) notNil ifTrue: [^self error: aVariable name printString, ' is already used' at: aPosition].
    ^scope at: aVariable name put: aVariable
]

Encoder declareVariable: name at: aPosition
[
    ^self declare: (Variable withName: name scope: scope) at: aPosition
]

Encoder declareVariables: names at: aPosition
[
    ^names collect: [:name | self declareVariable: name at: aPosition]
]

Encoder declareSlot: name receiver: aVariable at: aPosition
[
    ^self declare: (SlotVariable withName: name receiver: aVariable) at: aPosition
]

Encoder find: name at: aPosition
[
    | variable |
    variable := scope find: name.
    variable isNil
	ifTrue:
	   [(self declaration: name at: aPosition) noteUsed.
	    ^globals at: name put: (GlobalVariable withName: name scope: globals)].
    variable isSlot ifTrue: [self addSelector: name; addSelector: '_slotAt:'; addSelector: '_slotAt:put:'].
    ^variable
]

"These have other definitions in a compiler for a running system."

Encoder findTarget: name at: aPosition	[ ^self find: name at: aPosition ]	"the variable of an assignment"
Encoder variablesIn: code at: aPosition	[ ^nil ]				"the C compiler finds the variables"

Encoder declaration: name at: aPosition
[
    ^compiler typeAt: name ifAbsent: [self error: name printString, ' is undefined' at: aPosition]
]

"---- stack locations ----"

Encoder push
[
    count := count + 1.
    maximum := maximum max: count.
    ^count
]

Encoder pop: anInteger
[
    count < anInteger ifTrue: [^self error: 'internal error: the stack is empty'].
    count := count - anInteger.
]

Encoder pop	[ ^self pop: 1 ]

"---- literals ----"

Encoder nextTag		[ ^lastTag := lastTag + 1 ]

Encoder encodeLiteral: aNode
[
    ^literalTags at: aNode ifAbsent:
       [literals add: aNode.
	literalTags at: aNode put: self nextTag]
]

Encoder takeLiterals
[
    | all |
    all := literals.
    literals := OrderedCollection new.
    literalTags := Dictionary new.
    ^all
]
