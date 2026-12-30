" BlockNode.st -- sequences: blocks, methods and statements at the top level
  Copyright (c) 2005, 2008 Ian Piumarta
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
{ import: VariableNode }
{ import: OrderedCollection }

"---- return and primitive code ----"

"I represent ^.  From within a block it leaves the whole method."

ReturnNode : ParseNode ( value nonLocal )

ReturnNode withValue: aNode position: aPosition
[
    self := self withPosition: aPosition.
    value := aNode.
    nonLocal := false.
]

ReturnNode isReturnNode	[ ^true ]
ReturnNode keepsError	[ ^true ]

ReturnNode encode: encoder
[
    value encode: encoder.
    location := value location.
    nonLocal := encoder level > 1.
    nonLocal
	ifTrue:
	   [encoder methodType isNil ifTrue: [^encoder error: '''^'' in a block needs a method to return from' at: position].
	    encoder scope noteHome].
]

ReturnNode generate: gen
[
    value generate: gen.
    nonLocal ifTrue: [gen nonLocalReturn: value location] ifFalse: [gen localReturn: value location].
]


"I represent the implicit return of the last value of a block."

LocalReturnNode : ReturnNode ()

LocalReturnNode encode: encoder
[
    value encode: encoder.
    location := value location.
]


"I represent C code inside a method.  Its variables are v_self and v_NAME."

PrimitiveNode : ParseNode (
    code
    variables		"what the encoder finds in the code, or nil"
)

PrimitiveNode withCode: aString position: aPosition
[
    self := self withPosition: aPosition.
    code := aString.
]

PrimitiveNode code		[ ^code ]
PrimitiveNode variables		[ ^variables ]

PrimitiveNode encode: encoder
[
    location := encoder push.
    variables := encoder variablesIn: code at: position.
]

PrimitiveNode generate: gen
[
    gen debugLine: position; primitive: self; loadNil: location.
]


"---- sequences ----"

SequenceNode : ParseNode (
    temporaries		"names, and variables after encode:"
    statements
    scope
)

SequenceNode initialize
[
    super initialize.
    temporaries := OrderedCollection new.
    statements := OrderedCollection new.
]

SequenceNode addTemporary: aString	[ temporaries add: aString ]
SequenceNode addStatement: aNode	[ statements add: aNode ]
SequenceNode scope			[ ^scope ]

SequenceNode encodeStatements: encoder	[ statements do: [:statement | statement encode: encoder.  encoder pop] ]
SequenceNode encodeBlocks: encoder	[ scope blocks do: [:block | block encodeBody: encoder] ]

SequenceNode generateStatements: gen
[
    statements do: [:statement |
	statement generate: gen.
	statement keepsError ifFalse: [gen stopIfError: statement location with: [:place | gen localReturn: place]]]
]

SequenceNode genBody: gen tag: aTag
[
    gen enter: aTag;
	createState: scope;
	declareTemporaries: temporaries;
	declareStack: scope stackSize.
]


BlockNode : SequenceNode (
    arguments		"names, and variables after encode:"
    tag
)

BlockNode initialize
[
    super initialize.
    arguments := OrderedCollection new.
]

BlockNode arguments		[ ^arguments ]
BlockNode addArgument: aString	[ arguments add: aString ]
BlockNode tag			[ ^tag ]
BlockNode isOpenCodable		[ ^arguments isEmpty and: [temporaries isEmpty] ]

BlockNode lastOrNil
[
    statements isEmpty ifTrue: [statements add: (VariableNode withName: 'nil' position: position)].
    ^statements last
]

"in line, as part of a control structure"

BlockNode encodeOpen: encoder
[
    | last |
    scope := encoder beginScope.
    last := self lastOrNil.
    statements do: [:statement |
	statement encode: encoder.
	statement == last ifFalse: [encoder pop]].
    location := last location.
    scope blocks do: [:block | scope outer addBlock: block].
    encoder endScope.
]

BlockNode generateOpen: gen
[
    "The value of the last statement, which can be an _error, is the value of the block."
    | end last |
    end := gen newLabel.
    last := statements last.
    statements do: [:statement |
	statement generate: gen.
	(statement == last or: [statement keepsError])
	    ifFalse: [gen stopIfError: statement location with: [:place | gen move: place to: location; jump: end]]].
    gen defineLabel: end.
]

"out of line, as a function and a closure"

BlockNode encode: encoder
[
    tag := encoder nextTag.
    location := encoder push.
    encoder scope addBlock: self.	"encodeBody: runs when the method is complete"
]

BlockNode encodeBody: encoder
[
    | last |
    scope := encoder beginBlock.
    arguments := encoder declareVariables: arguments at: position.
    temporaries := encoder declareVariables: temporaries at: position.
    last := self lastOrNil.
    last isReturnNode
	ifFalse:
	   [statements removeLast.
	    statements add: (LocalReturnNode withValue: last position: last position)].
    self encodeStatements: encoder.
    self encodeBlocks: encoder.
    encoder endBlock.
]

BlockNode generate: gen
[
    scope needsOuterScope
	ifTrue:  [gen makeBlock: self]
	ifFalse: [gen loadLiteral: tag location: location].
]

BlockNode genDeclaration: gen
[
    scope needsOuterScope ifFalse: [gen declareLiteral: tag].
    scope blocks do: [:block | block genDeclaration: gen].
]

BlockNode genImplementation: gen in: aMethodNode
[
    scope blocks do: [:block | block genImplementation: gen in: aMethodNode].
    gen beginBlock: self in: aMethodNode.
    self genBody: gen tag: tag.
    gen saveArguments: arguments.
    self generateStatements: gen.
    gen endFunction.
]

BlockNode genInitialisation: gen
[
    scope needsOuterScope
	ifFalse: [gen initialiseBlock: self].
    scope blocks do: [:block | block genInitialisation: gen].
]


MethodNode : BlockNode (
    typeName		"the name of the type that gets the method"
    type		"its declaration"
    selector
    sequence		"the number of earlier methods for the same type and selector"
    isVariadic		"true if the method takes any number of arguments"
    source		"the text of the method"
    literals
)

MethodNode withType: aString selector: selectorString arguments: names position: aPosition
[
    self := self withPosition: aPosition.
    typeName := aString.
    selector := selectorString.
    arguments := names.
    isVariadic := false.
]

MethodNode source		[ ^source ]
MethodNode source: aString	[ source := aString ]
MethodNode typeName	[ ^typeName ]
MethodNode selector	[ ^selector ]
MethodNode sequence	[ ^sequence ]
MethodNode isVariadic	[ ^isVariadic ]
MethodNode beVariadic	[  isVariadic := true ]

MethodNode addTo: aCompiler	[ aCompiler addMethod: self ]

MethodNode parameters		"without self"
[
    ^arguments copyFrom: 2 to: arguments size
]

MethodNode encode: encoder
[
    (arguments size > 8 and: [isVariadic not])
	ifTrue: [^encoder error: 'a method cannot have more than 8 parameters' at: position].
    type := encoder declaration: typeName at: position.
    encoder find: typeName at: position.
    sequence := encoder noteImplementation: selector in: typeName at: position.
    tag := encoder nextTag.
    scope := encoder beginBlock.
    encoder addSelector: selector; methodType: type.
    arguments addFirst: 'self'.
    arguments := encoder declareVariables: arguments at: position.
    temporaries := encoder declareVariables: temporaries at: position.
    type slots do: [:slot | encoder declareSlot: slot receiver: arguments first at: position].
    (statements isEmpty or: [statements last isReturnNode not])
	ifTrue: [statements add: (ReturnNode withValue: (VariableNode withName: 'self' position: position) position: position)].
    self encodeStatements: encoder.
    self encodeBlocks: encoder.
    encoder methodType: nil; endBlock.
    literals := encoder takeLiterals.
]

MethodNode genDeclaration: gen
[
    literals do: [:literal | literal genDeclaration: gen].
    scope blocks do: [:block | block genDeclaration: gen].
]

MethodNode genImplementation: gen
[
    scope blocks do: [:block | block genImplementation: gen in: self].
    gen beginMethod: self.
    self genBody: gen tag: tag.
    isVariadic ifTrue: [gen declareVariadic: self parameters].
    gen saveArguments: arguments.
    scope hasHome ifTrue: [gen openHome].
    self generateStatements: gen.
    gen endFunction.
]

MethodNode genInitialisation: gen
[
    literals do: [:literal | literal genInitialisation: gen].
    scope blocks do: [:block | block genInitialisation: gen].
    gen install: self.
]


"I represent statements at the top level, which run when the module starts."

ExecNode : SequenceNode ( tag literals )

ExecNode tag			[ ^tag ]
ExecNode addTo: aCompiler	[ aCompiler addNode: self ]

ExecNode encode: encoder
[
    tag := encoder nextTag.
    scope := encoder beginBlock.
    temporaries := encoder declareVariables: temporaries at: position.
    self encodeStatements: encoder.
    self encodeBlocks: encoder.
    encoder endBlock.
    literals := encoder takeLiterals.
]

ExecNode genDeclaration: gen
[
    literals do: [:literal | literal genDeclaration: gen].
    scope blocks do: [:block | block genDeclaration: gen].
]

ExecNode genImplementation: gen
[
    scope blocks do: [:block | block genImplementation: gen in: nil].
    gen beginExec: self.
    self genBody: gen tag: tag.
    self generateStatements: gen.
    statements isEmpty
	ifTrue:  [gen execAnswer: nil]
	ifFalse: [statements last isReturnNode ifFalse: [gen execAnswer: statements last location]].
    gen endFunction.
]

ExecNode genLiterals: gen
[
    literals do: [:literal | literal genInitialisation: gen].
    scope blocks do: [:block | block genInitialisation: gen].
]

ExecNode genInitialisation: gen
[
    self genLiterals: gen.
    gen runExec: tag into: nil.
]
