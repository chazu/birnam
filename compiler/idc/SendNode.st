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

{ import: ParseNode }
{ import: OrderedCollection }
{ import: Dictionary }
{ import: VariableNode }
{ import: perform }

SendNode : ParseNode (
    receiver		"nil if I am a cascaded send"
    selector		"String"
    arguments
    cascades		"the other sends to my receiver"
    superType		"the name of the method's type, if the receiver is 'super' or 'this'"
    isSuper		"true for 'super', which starts the lookup above that type"
    generator		"the selector of the method that generates the code, if I am not an ordinary send"
    scratch		"the location for the values of the other sends"
)

SendNode initialize
[
    super initialize.
    arguments := OrderedCollection new.
    cascades := OrderedCollection new.
    isSuper := false.
]

SendNode withReceiver: aNode selector: aString position: aPosition
[
    self := self withPosition: aPosition.
    receiver := aNode.
    selector := aString.
]

SendNode isSendNode		[ ^true ]
SendNode selector		[ ^selector ]
SendNode arguments		[ ^arguments ]
SendNode superType		[ ^superType ]
SendNode isSuper		[ ^isSuper ]
SendNode addArgument: aNode	[ arguments add: aNode ]
SendNode addKeyword: aString	[ selector := selector , aString ]
SendNode addCascade: aSendNode	[ cascades add: aSendNode ]

SendNode encode: encoder
[
    encoder addSelector: selector.
    (receiver notNil and: [receiver isVariableNode and: [receiver name = 'super' or: [receiver name = 'this']]])
	ifTrue: [self beSuperSend: encoder].
    (receiver notNil and: [superType isNil and: [cascades isEmpty]])
	ifTrue: [(generator := self encodeSpecial: encoder) notNil ifTrue: [^self]].
    receiver notNil
	ifTrue:
	   [receiver encode: encoder.
	    location := receiver location].
    arguments do: [:argument | argument encode: encoder].
    encoder pop: arguments size.	"the result replaces the receiver"
    cascades notEmpty
	ifTrue:
	   [scratch := encoder push.
	    cascades do: [:send | send encode: encoder].
	    encoder pop].
]

SendNode beSuperSend: encoder
[
    encoder methodType isNil
	ifTrue: [^encoder error: receiver name printString, ' is undefined outside a method' at: position].
    self superType: encoder methodType name isSuper: receiver name = 'super'.
    cascades do: [:send | send superType: superType isSuper: isSuper].
    receiver := VariableNode withName: 'self' position: receiver position.
]

SendNode superType: aString isSuper: aBoolean
[
    superType := aString.
    isSuper := aBoolean.
]

SendNode generate: gen
[
    | end last |
    generator notNil ifTrue: [^self perform: generator with: gen].
    receiver generate: gen.
    cascades isEmpty ifTrue: [^self generate: gen receiver: location result: location].
    end := gen newLabel.
    last := cascades last.
    self generateCascade: gen receiver: location result: scratch end: end.
    cascades do: [:send |
	send == last
	    ifTrue:  [send generate: gen receiver: location result: location]
	    ifFalse: [send generateCascade: gen receiver: location result: scratch end: end]].
    gen defineLabel: end.
]

SendNode generate: gen receiver: source result: target
[
    arguments do: [:argument | argument generate: gen].
    gen debugLine: position; send: self receiver: source result: target.
]

SendNode generateCascade: gen receiver: source result: target end: end
[
    self generate: gen receiver: source result: target.
    gen stopIfError: target with: [:place | gen move: place to: source; jump: end].
]

"---- sends that become other code ----"

"encodeSpecial: answers the selector of a generator, or nil for an ordinary send.  It must not
 encode anything before it answers nil."

SpecialSelectors :=
[
    Dictionary new
	at: 'ifTrue:'		put: #encodeConditional:;
	at: 'ifFalse:'		put: #encodeConditional:;
	at: 'and:'		put: #encodeConditional:;
	at: 'or:'		put: #encodeConditional:;
	at: 'ifTrue:ifFalse:'	put: #encodeConditional:;
	at: 'ifFalse:ifTrue:'	put: #encodeConditional:;
	at: 'value'		put: #encodeLoop:;
	at: 'whileTrue'		put: #encodeLoop:;
	at: 'whileFalse'	put: #encodeLoop:;
	at: 'whileTrue:'	put: #encodeLoop:;
	at: 'whileFalse:'	put: #encodeLoop:;
	at: '=='		put: #encodeComparison:;
	at: '~~'		put: #encodeComparison:;
	yourself
]

SendNode encodeSpecial: encoder
[
    | message |
    message := SpecialSelectors at: selector ifAbsent: [nil].
    ^message notNil ifTrue: [self perform: message with: encoder]
]

SendNode argumentsAreOpenCodable
[
    arguments do: [:argument | argument isOpenCodable ifFalse: [^false]].
    ^true
]

SendNode encodeConditional: encoder
[
    self argumentsAreOpenCodable ifFalse: [^nil].
    receiver encode: encoder.
    location := receiver location.
    arguments do: [:block | encoder pop.  block encodeOpen: encoder].
    ^arguments size = 2 ifTrue: [#genTwoWay:] ifFalse: [#genOneWay:]
]

SendNode genOneWay: gen
[
    "The value of ifTrue: and ifFalse: is nil if the block does not run.  The value of and: and or:
     is then the receiver."
    | isNil end otherwise |
    isNil := selector = 'ifTrue:' or: [selector = 'ifFalse:'].
    end := gen newLabel.
    otherwise := gen newLabel.
    receiver generate: gen.
    gen branch: location if: (selector = 'ifFalse:' or: [selector = 'or:']) to: otherwise error: end.
    arguments first generateOpen: gen.
    isNil ifTrue: [gen jump: end].
    gen defineLabel: otherwise.
    isNil ifTrue: [gen loadNil: location].
    gen defineLabel: end.
]

SendNode genTwoWay: gen
[
    | alternate end |
    alternate := gen newLabel.
    end := gen newLabel.
    receiver generate: gen.
    gen branch: location if: selector = 'ifFalse:ifTrue:' to: alternate error: end.
    arguments first generateOpen: gen.
    gen jump: end; defineLabel: alternate.
    arguments second generateOpen: gen.
    gen defineLabel: end.
]

SendNode encodeLoop: encoder
[
    (receiver isOpenCodable and: [self argumentsAreOpenCodable]) ifFalse: [^nil].
    receiver encodeOpen: encoder.
    arguments notEmpty
	ifTrue:
	   [encoder pop.
	    arguments first encodeOpen: encoder].
    location := receiver location.
    ^selector = 'value' ifTrue: [#genValue:] ifFalse: [#genWhile:]
]

SendNode genValue: gen	[ receiver generateOpen: gen ]

SendNode genWhile: gen
[
    | loop done end |
    loop := gen newLabel.
    done := gen newLabel.
    end := gen newLabel.
    gen defineLabel: loop.
    receiver generateOpen: gen.
    gen branch: location if: (selector beginsWith: 'whileFalse') to: done error: end.
    arguments notEmpty
	ifTrue:
	   [arguments first generateOpen: gen.
	    gen stopIfError: location with: [:place | gen jump: end]].
    gen check; jump: loop; defineLabel: done; loadNil: location; defineLabel: end.
]

SendNode encodeComparison: encoder
[
    (receiver isNumeric or: [arguments first isNumeric])
	ifTrue: [^encoder error: selector printString, ' compares identity, so use ''='' for a number or a character' at: position].
    receiver encode: encoder.
    location := receiver location.
    arguments first encode: encoder.
    encoder pop.
    ^#genComparison:
]

SendNode genComparison: gen
[
    receiver generate: gen.
    arguments first generate: gen.
    gen compare: (selector = '==' ifTrue: ['=='] ifFalse: ['!=']) left: location right: arguments first location.
]
