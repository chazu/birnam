{ import: st80 }

"Grammars over tokens.  The text of a grammar is a list of rules, in the style of Ford's parsing
 expression grammars:

   sum	   = product (sign product)* -> add:to: ;
   sign	   = `+` / `-` ;

   `x`		the token with the text x
   name		another rule, or a kind of token: identifier, number, string, character
   .		any token
   a b		a and then b		a / b	a, or b if a fails
   a* a+ a?	repetitions		(a)	a group
   &a !a	succeed if a would succeed or fail, without reading
   ?name	succeeds if the builder answers true to the message name:, with the next token
   ~a		reads a and ignores its value
   -> name	sends the message to the builder, with the values of the sequence

 The values of a sequence are those of its elements, without the tokens in quotes and the tests.
 The token stream gets fail: if the answer is an _error.
 If there is no message, the value of a sequence is its only value, or the collection of them.
 The value of a rule that is only a token in quotes is the text of the token.

 A running program can change a rule: aGrammar define: 'sign = `+` / `-` / `~` ;'"

GrammarFailure : Object ()
Failed	:= [ GrammarFailure new ]

"---- expressions ----"

GrammarExpression : Object ()

GrammarExpression isSilent	[ ^false ]	"true if a sequence does not use the value"

GrammarToken : GrammarExpression ( text )

GrammarToken text: aString	[ self := self new.  text := aString ]
GrammarToken isSilent		[ ^true ]
GrammarToken parse: input	[ ^(input isAt: text) ifTrue: [input next.  text] ifFalse: [Failed] ]


GrammarName : GrammarExpression ( name rule grammar )

GrammarName name: aString in: aGrammar	[ self := self new.  name := aString.  grammar := aGrammar ]

GrammarName parse: input
[
    rule isNil ifTrue: [rule := grammar associationAt: name].
    ^rule value parse: input
]


GrammarKind : GrammarExpression ( kind )	"a kind of token.  nil: any token"

GrammarKind kind: aSymbol	[ self := self new.  kind := aSymbol ]

GrammarKind parse: input
[
    input atEnd ifTrue: [^Failed].
    kind isNil ifTrue: [^input next text].
    ^input peek kind == kind ifTrue: [input next value] ifFalse: [Failed]
]


GrammarSequence : GrammarExpression ( elements action count )

GrammarSequence elements: aCollection action: aSymbol
[
    self := self new.
    elements := aCollection asArray.
    action := aSymbol.
    count := elements inject: 0 into: [:n :each | each isSilent ifTrue: [n] ifFalse: [n + 1]].
]

GrammarSequence parse: input
[
    | start values value index |
    start := input position.
    values := Array new: count.
    index := 0.
    elements do: [:each |
	value := each parse: input.
	value == Failed ifTrue: [input position: start.  ^Failed].
	each isSilent ifFalse: [values at: (index := index + 1) put: value]].
    action notNil
	ifTrue:
	   [value := input builder perform: action withArguments: values.
	    value isError ifTrue: [input fail: value].
	    ^value].
    (elements size = 1 or: [values size = 1]) ifTrue: [^values isEmpty ifTrue: [value] ifFalse: [values first]].
    ^values isEmpty ifFalse: [values]
]


GrammarChoice : GrammarExpression ( choices )

GrammarChoice choices: aCollection	[ self := self new.  choices := aCollection asArray ]

GrammarChoice parse: input
[
    choices do: [:each | | value | (value := each parse: input) == Failed ifFalse: [^value]].
    ^Failed
]


GrammarRepeat : GrammarExpression ( element minimum maximum )

GrammarRepeat element: anExpression minimum: low maximum: high	"high is nil or 1"
[
    self := self new.
    element := anExpression.
    minimum := low.
    maximum := high.
]

GrammarRepeat isSilent		[ ^false ]

GrammarRepeat parse: input
[
    | values value start |
    maximum notNil ifTrue: [^(value := element parse: input) == Failed ifTrue: [nil] ifFalse: [value]].
    values := OrderedCollection new.
    [start := input position.  (value := element parse: input) == Failed or: [input position = start]]
	whileFalse: [values add: value].
    ^values size < minimum ifTrue: [Failed] ifFalse: [values]
]


GrammarTest : GrammarExpression ( element expected )

GrammarTest element: anExpression succeeds: aBoolean	[ self := self new.  element := anExpression.  expected := aBoolean ]
GrammarTest isSilent		[ ^true ]

GrammarTest parse: input
[
    | start failed |
    start := input position.
    failed := (element parse: input) == Failed.
    input position: start.
    ^failed == expected ifTrue: [Failed]
]


GrammarQuestion : GrammarExpression ( selector )

GrammarQuestion selector: aSymbol	[ self := self new.  selector := aSymbol ]
GrammarQuestion isSilent	[ ^true ]
GrammarQuestion parse: input	[ ^(input atEnd not and: [input builder perform: selector with: input peek]) ifFalse: [Failed] ]


GrammarIgnore : GrammarExpression ( element )

GrammarIgnore element: anExpression	[ self := self new.  element := anExpression ]
GrammarIgnore isSilent		[ ^true ]
GrammarIgnore parse: input	[ ^element parse: input ]

"---- grammars ----"

Grammar : Object ( rules text position )

Grammar initialize
[
    super initialize.
    rules := Dictionary new.
    #(#identifier #number #string #character) do: [:kind | rules at: kind asString put: (GrammarKind kind: kind)].
]

Grammar from: aString		[ self := self new.  self define: aString ]
Grammar rules			[ ^rules ]

"The rule can come later in the text.  The association is the same if the rule changes."

Grammar associationAt: name
[
    ^rules associationAt: name ifAbsent: [self error: 'the grammar has no rule ', name]
]

Grammar parse: name from: aTokenStream		[ ^(self associationAt: name) value parse: aTokenStream ]

Grammar define: aString
[
    | name |
    text := aString.
    position := 1.
    [self skipSpace.  position > text size]
	whileFalse:
	   [name := self name.
	    self expect: '='.
	    rules at: name put: self choice.
	    self expect: ';']
]

Grammar skipSpace
[
    [position <= text size and: [(text at: position) <= $ ]] whileTrue: [position := position + 1]
]

Grammar isAt: aString
[
    self skipSpace.
    ^position + aString size - 1 <= text size and: [(text copyFrom: position to: position + aString size - 1) = aString]
]

Grammar match: aString		[ ^(self isAt: aString) and: [position := position + aString size.  true] ]
Grammar expect: aString		[ (self match: aString) ifFalse: [^self syntaxError: aString] ]

Grammar syntaxError: aString
[
    ^self error: 'in a grammar: ', aString, ' expected before: ', (text copyFrom: position to: (position + 30 min: text size))
]

Grammar atName			[ self skipSpace.  ^position <= text size and: [(text at: position) isLetter] ]

Grammar name
[
    | start |
    self atName ifFalse: [^self syntaxError: 'a name'].
    start := position.
    [position <= text size and: [(text at: position) isLetter or: [(text at: position) = $:]]] whileTrue: [position := position + 1].
    ^text copyFrom: start to: position - 1
]

Grammar choice
[
    | choices |
    choices := OrderedCollection with: self sequence.
    [self match: '/'] whileTrue: [choices add: self sequence].
    ^choices size = 1 ifTrue: [choices first] ifFalse: [GrammarChoice choices: choices]
]

Grammar sequence
[
    | elements action |
    elements := OrderedCollection new.
    [(self isAt: ';') or: [(self isAt: '/') or: [(self isAt: ')') or: [(self isAt: '->') or: [position > text size]]]]]
	whileFalse: [elements add: self element].
    (self match: '->') ifTrue: [action := self name asSymbol].
    ^(elements size = 1 and: [action isNil]) ifTrue: [elements first] ifFalse: [GrammarSequence elements: elements action: action]
]

Grammar element
[
    | element |
    (self match: '&') ifTrue: [^GrammarTest element: self element succeeds: true].
    (self match: '!') ifTrue: [^GrammarTest element: self element succeeds: false].
    (self match: '~') ifTrue: [^GrammarIgnore element: self element].
    (self match: '?') ifTrue: [^GrammarQuestion selector: (self name, ':') asSymbol].
    element := self primary.
    [true] whileTrue:
       [(self match: '*')
	    ifTrue:  [element := GrammarRepeat element: element minimum: 0 maximum: nil]
	    ifFalse:
	       [(self match: '+')
		    ifTrue:  [element := GrammarRepeat element: element minimum: 1 maximum: nil]
		    ifFalse:
		       [self atOption ifFalse: [^element].
			self match: '?'.
			element := GrammarRepeat element: element minimum: 0 maximum: 1]]]
]

"In  a ?b  the question mark belongs to b."

Grammar atOption
[
    ^(self isAt: '?') and: [position = text size or: [(text at: position + 1) isLetter not]]
]

Grammar primary
[
    | element start |
    (self match: '(') ifTrue: [element := self choice.  self expect: ')'.  ^element isSilent ifTrue: [GrammarSequence elements: (Array with: element) action: nil] ifFalse: [element]].
    (self match: '.') ifTrue: [^GrammarKind kind: nil].
    (self match: '`')
	ifTrue:
	   [start := position.
	    [(text at: position) = $`] whileFalse: [position := position + 1].
	    position := position + 1.
	    ^GrammarToken text: (text copyFrom: start to: position - 2)].
    ^GrammarName name: self name in: self
]
