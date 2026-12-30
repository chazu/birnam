"							-*- Smalltalk -*-
  Copyright (c) 2005, 2006 Ian Piumarta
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
{ import: Dictionary }
{ import: Set }
{ import: Parser }
{ import: ScannerContext }
{ import: Encoder }
{ import: CCodeGenerator }
{ import: StringIO }

"I represent an (offline) compiler: I find the source files, and collect their declarations."

Compiler : Object (
    searchPaths		"the directories to search for source files"
    parser		"for the current source file"
    including		"true: keep the types and ignore everything else"
    savedIncluding	"the earlier values of including"
    program		"the nodes at the top level"
    types		"Dictionary from all global names to their declarations"
    sources		"the paths of the files that I have read"
    imports		"the names of the modules that the program imports"
)

"The names that exist before any library is there."

KernelNames :=
[
    #('nil' 'true' 'false' 'retry' 'Object'
      '_object' '_vtable' '_selector' '_assoc' '_closure' '_vector' '_error'
      '_integer' '_character' '_float' '_string' '_byteArray' '_block' '_memory' '_coroutine' '_arguments')
]

Compiler withSearchPaths: aCollection
[
    self := self new.
    searchPaths := OrderedCollection new.
    aCollection do: [:path | searchPaths add: path].
    including := false.
    savedIncluding := OrderedCollection new.
    program := OrderedCollection new.
    types := Dictionary new.
    sources := Set new.
    imports := Set new.
    KernelNames do: [:name |
	| node |
	node := NameNode withName: name position: nil.
	types at: name put: node.
	(#('nil' 'true' 'false') includes: name) ifFalse: [program add: node]].
]

Compiler compile: fileName
[
    "Answer the C program for a source file."
    self input: fileName.
    ^(CCodeGenerator for: (Encoder for: self)) generate: program from: fileName baseName
]

"---- errors ----"

"A compile error is an _error of its own kind.  The caller of compile: must handle it."

Compiler error: message at: aPosition
[
    | text |
    text := aPosition isNil ifTrue: [message] ifFalse: [aPosition printString, ': ', message].
    { return bn_fail("compileError", ((struct bn_selector *)v_text)->elements, bn_nil, v_self); }.
]

Compiler warn: message at: aPosition	[ (aPosition printString, ': ', message) putError ]
Compiler position			[ ^parser notNil ifTrue: [parser position] ]

"---- directives ----"

Compiler input: name	[ self read: name including: including ]
Compiler include: name	[ self read: name including: true ]

Compiler import: name
[
    | library |
    library := name withoutSuffix: '.st'.
    (imports includes: library)
	ifFalse:
	   [imports add: library.
	    program add: (ImportNode withName: library included: including position: self position)].
    self read: name including: true
]

Compiler external
[
    savedIncluding addLast: including.
    including := true
]

Compiler internal
[
    savedIncluding isEmpty ifTrue: [^self error: 'not in external section' at: self position].
    including := savedIncluding removeLast
]

"---- source files ----"

Compiler findFile: name
[
    | directories |
    directories := OrderedCollection new.
    (name beginsWith: '/')
	ifTrue:  [directories add: '']
	ifFalse: [directories add: './'.
		  searchPaths do: [:path | directories add: (path isEmpty ifTrue: [''] ifFalse: [path, '/'])]].
    directories do: [:directory |
	#('' '.st') do: [:suffix |
	    | path |
	    path := (directory, name, suffix) normalizedPath.
	    path isFile ifTrue: [^path]]].
    ^self error: name, ': No such file or directory' at: self position
]

Compiler read: name including: aBoolean
[
    | path outer outerIncluding node |
    path := self findFile: name.
    (sources includes: path realPath) ifTrue: [^self].
    sources add: path realPath.
    outer := parser.
    outerIncluding := including.
    searchPaths addLast: path directoryName.
    parser := Parser on: (ScannerContext onFileNamed: path) notifying: self.
    including := aBoolean.
    [(node := parser parse) notNil] whileTrue: [node addTo: self].
    searchPaths removeLast.
    parser := outer.
    including := outerIncluding
]

"---- declarations ----"

Compiler typeAt: name ifAbsent: aBlock	[ ^types at: name ifAbsent: aBlock ]

Compiler addNode: aNode			[ including ifFalse: [program add: aNode] ]

Compiler addMethod: aNode
[
    types at: aNode typeName ifAbsent: [^self error: aNode typeName printString, ' is undefined' at: aNode position].
    self addNode: aNode
]

Compiler addType: aNode
[
    | base slots prior |
    base := types at: aNode base ifAbsent: [^self error: aNode base printString, ' is undefined' at: aNode position].
    slots := OrderedCollection new.
    base slots do: [:slot | slots add: slot].
    aNode ownSlots do: [:slot |
	(slots includes: slot) ifTrue: [^self error: slot printString, ' is already used' at: aNode position].
	slots add: slot].
    aNode slots: slots.
    prior := types at: aNode name ifAbsent: [^self addName: aNode].
    (prior isPrototypeNode and: [prior slots = slots]) ifFalse: [^self conflict: aNode with: prior]
]

Compiler addDefinition: aNode
[
    | prior |
    prior := types at: aNode name ifAbsent: [^self addName: aNode].
    ^self conflict: aNode with: prior
]

Compiler addName: aNode
[
    types at: aNode name put: aNode.
    program add: aNode.
    aNode external: including
]

Compiler conflict: aNode with: prior
[
    | place |
    place := prior position isNil ifTrue: ['a name of the kernel'] ifFalse: [prior position printString].
    ^self error: 'declaration of ', aNode name printString, ' conflicts with ', place at: aNode position
]
