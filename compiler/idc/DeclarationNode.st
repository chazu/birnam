" DeclarationNode.st -- the other nodes at the top level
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

{ import: ParseNode }
{ import: BlockNode }

"---- C code at the top level: declarations and functions ----"

ExternNode : ParseNode ( code )

ExternNode withCode: aString position: aPosition
[
    self := self withPosition: aPosition.
    code := aString.
]

ExternNode addTo: aCompiler	[ aCompiler addNode: self ]
ExternNode genDeclaration: gen	[ gen extern: code position: position ]


IncludeNode : ParseNode ( name )

IncludeNode withName: aString position: aPosition
[
    self := self withPosition: aPosition.
    name := aString.
]

IncludeNode addTo: aCompiler	[ aCompiler addNode: self ]
IncludeNode genDeclaration: gen	[ gen include: name ]


ImportNode : ParseNode (
    name
    included	"true if another import caused this one"
)

ImportNode withName: aString included: aBoolean position: aPosition
[
    self := self withPosition: aPosition.
    name := aString.
    included := aBoolean.
]

ImportNode genInitialisation: gen	[ included ifFalse: [gen require: name] ]


"---- global names ----"

NameNode : ParseNode (
    name
    slots	"the names that a method can use for slots of self"
    used
    external	"true if another module, or the kernel, defines the name"
)

NameNode withName: aString position: aPosition
[
    self := self withPosition: aPosition.
    name := aString.
    slots := #().
    used := false.
    external := true.
]

NameNode name			[ ^name ]
NameNode slots			[ ^slots ]
NameNode noteUsed		[  used := true ]
NameNode external: aBoolean	[  external := aBoolean ]
NameNode isDefinedHere		[ ^used and: [external not] ]

NameNode genDeclaration: gen	[ used ifTrue: [gen declareGlobal: name] ]
NameNode genInitialisation: gen	[ (used and: [external]) ifTrue: [gen findGlobal: name] ]


"Name : Base ( slots )"

PrototypeNode : NameNode (
    base	"the name of the prototype that I delegate to"
    ownSlots	"the slots that are not in the base"
)

PrototypeNode withName: aString base: baseName slots: names position: aPosition
[
    self := self withName: aString position: aPosition.
    base := baseName isNil ifTrue: ['Object'] ifFalse: [baseName].
    ownSlots := slots := names.
]

PrototypeNode isPrototypeNode		[ ^true ]
PrototypeNode base			[ ^base ]
PrototypeNode ownSlots			[ ^ownSlots ]
PrototypeNode slots: names		[  slots := names ]
PrototypeNode addTo: aCompiler		[ aCompiler addType: self ]

PrototypeNode encode: encoder
[
    encoder declaration: base at: position.
    external ifTrue: [^self].
    encoder find: base at: position.
    used := true.
    ownSlots do: [:slot | encoder addSelector: slot].
    encoder addSelector: '_slots:'.
]

PrototypeNode genInitialisation: gen
[
    super genInitialisation: gen.
    external ifFalse: [gen makePrototype: self].
]


"Name := [ statements ]"

DefinitionNode : NameNode ( exec )

DefinitionNode withName: aString exec: anExecNode position: aPosition
[
    self := self withName: aString position: aPosition.
    exec := anExecNode.
]

DefinitionNode addTo: aCompiler		[ aCompiler addDefinition: self ]

DefinitionNode encode: encoder
[
    external
	ifFalse:
	   [used := true.
	    exec encode: encoder].
]

DefinitionNode genDeclaration: gen
[
    super genDeclaration: gen.
    external ifFalse: [exec genDeclaration: gen].
]

DefinitionNode genImplementation: gen	[ external ifFalse: [exec genImplementation: gen] ]

DefinitionNode genInitialisation: gen
[
    super genInitialisation: gen.
    external
	ifFalse:
	   [exec genLiterals: gen.
	    gen runExec: exec tag into: name].
]
