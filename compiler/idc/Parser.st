"							-*- Smalltalk -*-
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

{ import: Scanner }
{ import: OrderedCollection }
{ import: LiteralNode }
{ import: VariableNode }
{ import: SendNode }
{ import: BlockNode }
{ import: DeclarationNode }
{ import: tokenization }

"I am a (proper superset of a) Smalltalk-80 parser."

Parser : Scanner (
    client	"a Compiler, willing to field directives and error messages"
)

Parser on: aScannerContext notifying: aCompiler
[
    self := super on: aScannerContext.
    client := aCompiler.
    self scan
]

Parser error: message
[
    "decorate errors with input file:line and last token scanned"
    | detail |
    (detail := token contents) notEmpty ifTrue: [detail := ' near ''', detail, ''''].
    ^client error: message, detail at: self position
]

Parser integerNode
[
    ^[IntegerNode fromString: token contents position: self position] onError: [:error | self error: error message asString]
]

Parser parseByteArray
[
    | position elements value |
    position := self position.
    elements := String new writeStream.
    [type == #']']
	whileFalse:
	   [type == #integer ifFalse: [self error: 'ByteArrays can only contain integers'].
	    value := self integerNode value.
	    (value between: 0 and: 255) ifFalse: [self error: 'ByteArray element not between 0 and 255'].
	    elements nextPut: (Character value: value).
	    self scan].
    self scan.
    ^ByteArrayNode withValue: elements contents position: position
]

Parser parseWordArray
[
    | position elements |
    position := self position.
    elements := OrderedCollection new.
    [type == #'}']
	whileFalse:
	   [type == #integer ifFalse: [self error: 'WordArrays can only contain integers'].
	    elements add: self integerNode value.
	    self scan].
    self scan.
    ^WordArrayNode withValue: elements asArray position: position
]

Parser parseArrayLiteral
[
    | node |
    "first try normal literal, then try to make selector into a symbol"
    (node := self parseLiteralP) notNil ifTrue: [^node].
    ((#(identifier binary keyword) includes: type) or: [type == #':'])
	ifTrue:
	   [type == #keyword ifTrue: [self scanKeywords].
	    node := SymbolNode withValue: token contents position: self position.
	    self scan.
	    ^node].
    type == #'('    ifTrue: [^self scan; parseArray].
    ^nil
]

Parser parseArray
[
    | position elements element |
    position := self position.
    elements := OrderedCollection new.
    [(element := self parseArrayLiteral) notNil] whileTrue: [elements add: element].
    type == #')' ifFalse: [self error: ''')'' expected at end of literal Array'].
    self scan.
    ^ArrayNode withValue: elements asArray position: position
]

Parser parseLiteralP
[
    type == #integer	ifTrue: [| node | node := self integerNode.  self scan.  ^node].
    type == #float	ifTrue: [| node | node := FloatNode     withValue: token contents        position: self position.  self scan.  ^node].
    type == #string	ifTrue: [| node | node := StringNode    withValue: token contents        position: self position.  self scan.  ^node].
    type == #character	ifTrue: [| node | node := CharacterNode withValue:  token contents first  position: self position.  self scan.  ^node].
    type == #'#'
	ifFalse: [^nil].
    self scan.
    (#(identifier binary keyword string) includes: type)
	ifTrue:
	    [| node |
	     type == #keyword ifTrue: [self scanKeywords].
	     node := SymbolNode withValue: token contents position: self position.
	     self scan.
	     ^node].
    type == #'(' ifTrue: [^self scan; parseArray].
    type == #'{' ifTrue: [^self scan; parseWordArray].
    type == #'[' ifTrue: [^self scan; parseByteArray].
    ^self error: 'illegal literal following ''#'''
]

Parser parsePrimary
[
    | node |
    type == #identifier
	ifTrue:
	    [node := VariableNode withName: token contents position: self position.
	     self scan.
	     ^node].
    type == #'('
	ifTrue:
	    [node := self scan; parseExpression.
	     type == #')' ifFalse: [self error: ''')'' expected'].
	     self scan.
	     ^node].
    type == #'['
	ifTrue:
	    [^self scan; parseBlock].
    type == #ellipsis
	ifTrue:
	    [node := VarargNode withPosition: self position.
	     self scan.
	     ^node].
    node := self parseLiteralP.
    node notNil ifTrue: [^node].
    "not an identifier, primary, block or literal"
    ^self error: 'syntax error'
]

Parser parseUnary
[
    | node |
    node := self parsePrimary.
    [type == #identifier]
	whileTrue:
	   [node := SendNode withReceiver: node selector: token contents position: self position.
	    self scan.].
    ^node
]

Parser parseBinary
[
    | node |
    node := self parseUnary.
    [type == #binary]
	whileTrue:
	    [node := SendNode withReceiver: node selector: token contents position: self position.
	     node addArgument: (self scan; parseUnary)].
    ^node
]

Parser parseExpression
[
    | node |
    node := self parseBinary.
    type == #keyword
	ifTrue:
	    [node := SendNode withReceiver: node selector: token contents position: self position.
	     node addArgument: (self scan; parseBinary).
	     [type == #keyword]
		 whileTrue:
		     [node addKeyword: token contents; addArgument: (self scan; parseBinary)]].
    [type == #':' and: [node isSendNode]]
	whileTrue: [node addArgument: (self scan; parseBinary)].
    (type == #assign and: [node isVariableNode])
	ifTrue: [^AssignmentNode withVariable: node value: (self scan; parseExpression) position: node position].
    (type == #';' and: [node isSendNode not])
	ifTrue: [self error: 'cascade does not follow a message send'].
    [type == #';']
	whileTrue:
	    [| cascade |
	     cascade := SendNode withReceiver: nil selector: '' position: self position.
	     self scan.
	     type == #keyword
		 ifTrue:
		     [[type == #keyword]
			  whileTrue:
			      [cascade addKeyword: token contents; addArgument: (self scan; parseBinary)]]
		 ifFalse:
		     [type == #binary
			  ifTrue: [cascade addKeyword: token contents; addArgument: (self scan; parseUnary)]
			  ifFalse:
			      [type == #identifier
				   ifTrue:
				       [cascade addKeyword: token contents.
					self scan]
				   ifFalse: [self error: 'syntax error in cascade']]].
	     [type == #':'] whileTrue: [cascade addArgument: (self scan; parseBinary)].
	     node addCascade: cascade].
    ^node
]

Parser parseTemporaries: block
[
    [type == #identifier]
	whileTrue:
	  [block addTemporary: token contents.
	   self scan].
    (type == #binary and: [token contents = '|'])
	ifFalse: [self error: 'identifier or ''|'' expected in temporaries'].
    self scan.
    ^block
]

Parser parseSequence: block
[
    (type == #binary and: [token contents = '|'])
	ifTrue: [self scan; parseTemporaries: block].
    [type == #']']
	whileFalse:
	    [block addStatement: (type == #extern
				      ifTrue:  [self parsePrimitive]
				      ifFalse: [((type == #binary and: [token contents = '^'])
						     ifTrue:  [ReturnNode withValue: (self scan; parseExpression) position: self position]
						     ifFalse: [self parseExpression])]).
	     (type == #'.' or: [type == #']']) ifFalse: [self error: '''.'' or '']'' expected in block'].
	     [type == #'.'] whileTrue: [self scan].].
    self scan.
    ^block
]

Parser parseBlockParameters: block
[
    [type == #':']
	whileTrue:
	    [self scan.
	     type == #identifier ifFalse: [self error: 'parameter name expected'].
	     block addArgument: token contents.
	     self scan].
    (type == #binary and: [token contents = '||'])
	ifTrue: [token resetToStart; nextPut: $|]		"convert to temp delimiter"
	ifFalse:
	    [(type == #binary and: [token contents = '|'])
		 ifFalse: [self error: '''|'' expected at end of block parameters'].
	     self scan]
]

Parser parseBlock
[
    | block |
    block := BlockNode withPosition: self position.
    type == #':' ifTrue: [self parseBlockParameters: block].
    ^self parseSequence: block
]

Parser parseExec
[
    | position |
    position := self position.
    ^self scan; parseSequence: (ExecNode withPosition: position).
]

Parser fileName: text		"the second word of a directive"
[
    | words |
    words := text tokenized: ' \t\n\r'.
    words size < 2 ifTrue: [^self error: 'a file name is expected in the directive'].
    ^words second
]

Parser parseExtern
[
    | text node |
    text := token contents.
    node := nil.
    (text beginsWith: ' import:'  ) ifTrue: [client import:  (self fileName: text)] ifFalse:
   [(text beginsWith: ' include:' ) ifTrue: [client include: (self fileName: text)] ifFalse:
   [(text beginsWith: ' input:'   ) ifTrue: [client input:   (self fileName: text)] ifFalse:
   [(text beginsWith: ' external ') ifTrue: [client external] ifFalse:
   [(text beginsWith: ' internal ') ifTrue: [client internal] ifFalse:
   [((text beginsWith: ' include <') or: [text beginsWith: ' include "'])
	ifTrue:  [node := IncludeNode withName: (self fileName: text) position: self position]
	ifFalse: [node := ExternNode withCode: text position: self position]]]]]].
    self scan.
    ^node
]

Parser parsePrimitive
[
    | node |
    node := PrimitiveNode withCode: token contents position: self position.
    self scan.
    ^node
]

Parser parsePrototype: name
[
    | position base slots |
    position := self position.
    base := nil.
    slots := OrderedCollection new.
    type == #':'
	ifTrue:
	    [self scan.
	     type == #identifier ifFalse: [self error: 'base type name expected in declaration'].
	     base := token contents.
	     self scan].
    type == #'(' ifFalse: [self error: 'slot names expected in type declaration'].
    self scan.
    [type == #identifier]
	whileTrue:
	  [slots add: token contents.
	   self scan].
    type == #')' ifFalse: [self error: ''')'' expected after slot names in type declaration'].
    self scan.
    ^PrototypeNode withName: name base: base slots: slots position: position
]

Parser parseVarParams: params
[
    [type == #':']
	whileTrue:
	   [self scan.
	    type == #identifier ifFalse: [self error: 'parameter name expected'].
	    params add: token contents.
	    self scan]
]

Parser parseMethod: typeName
[
    | position selector arguments node |
    position := self position.
    selector := ''.
    arguments := OrderedCollection new.
    type == #keyword
	ifTrue:
	   [[type == #keyword]
	       whileTrue:
		   [selector := selector , token contents.
		    self scan.
		    type == #identifier ifFalse: [self error: 'missing parameter name'].
		    arguments add: token contents.
		    self scan].
	    self parseVarParams: arguments]
	ifFalse:
	    [type == #binary
		 ifTrue:
		     [selector := selector , token contents.
		      self scan.
		      type == #identifier ifFalse: [self error: 'missing parameter name'].
		      arguments add: token contents.
		      self scan]
		 ifFalse:
		     [type == #identifier
			  ifTrue:
			      [selector := token contents.
			       self scan; parseVarParams: arguments]
			  ifFalse:
			      [self error: 'method pattern expected']]].
    node := MethodNode withType: typeName selector: selector arguments: arguments position: position.
    type == #ellipsis
	ifTrue:
	    [node beVariadic.
	     self scan].
    type == #'['
	ifTrue:
	   [self scan.
	    "----v---- non-positional arguments ----v----"
	    type == #':'
		ifTrue:
		    [self parseVarParams: arguments.
		    (type == #binary and: [token contents = '|'])
			ifFalse: [self error: '''|'' expected after block arguments'].
		    self scan].
	    "----^---- non-positional arguments ----^----"
	    self parseSequence: node]
	ifFalse: [type == #extern
		      ifTrue:  [node addStatement: self parsePrimitive]
		      ifFalse: [self error: 'method body expected']].
    ^node
]

Parser parseDefinition: name
[
    | position node |
    position := self position.
    self scan.
    type == #'[' ifTrue: [^node := DefinitionNode withName: name exec: self parseExec position: position].
    ^self error: 'literal block expected'
]

Parser parseDeclaration
[
    type == #extern ifTrue: [^self parseExtern].
    type == #'[' ifTrue: [^self parseExec].
    type == #identifier
	ifTrue:
	   [| name first |
	    name := token contents.
	    first := start.
	    self scan.
	    ^(type == #':' or: [type == #'('])
		ifTrue:  [self parsePrototype: name]
		ifFalse:
		   [type == #assign
		        ifTrue:  [self parseDefinition: name]
			ifFalse: [(self parseMethod: name) source: (context textFrom: first to: previousEnd)]]].
    ^self error: 'syntax error'
]

Parser parse
[
    | node |
    "loop needed to avoid returning nil after { include } or { input }"
    node := nil.
    [node isNil and: [type notNil]] whileTrue: [node := self parseDeclaration].
    ^node
]
