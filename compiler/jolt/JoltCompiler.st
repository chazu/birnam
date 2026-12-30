" JoltCompiler.st -- from S-expressions to trees of instructions
  Copyright (c) 2006, 2007 Ian Piumarta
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

{ import: JoltNames }
{ import: JoltFunction }
{ import: JoltReader }
{ import: IdentityDictionary }
{ import: perform }

"A value in Jolt is a machine word.  There are no types: the operation says what the word means.

   12  -3  0xFF		an integer
   name			the value of a variable
   'text' (between double quotes)	the address of a C string
   (+ a b) - * / % & | ^ << >> ~		arithmetic.  >> keeps the sign, and >>> does not
   (< a b) <= == != >= > !		1 or 0
   (and a b) (or a b)	1 or 0.  The later forms run only if they are necessary
   (if test then else)	(while test forms...) (break) (continue) (label name) (goto name)
   (let ((name value) name2 ...) forms...)	(begin forms...)
   (set name value)	(return value)	(return)
   (char@ address index) short@ int@ long@		1, 2, 4 or 8 bytes.  The index is optional and counts units
   (set-char@ address index value) ...
   (extern name)	the address of a C function or a C variable
   (lambda (names...) forms...)		the address of a new function
   (send selector receiver arguments...)	a message.  The values are objects, not integers
   (f a b)		a call of the C function at the address f

 JoltDefinitions.st has the forms that define names for all Jolt code."

"The names of variables, from the inner scopes to the outer ones.  A variable answers its address,
 as an instruction."

JoltScope : Object ( variables outer )

JoltScope withOuter: aScope
[
    self := self new.
    outer := aScope.
    variables := IdentityDictionary new.
]

JoltScope outer				[ ^outer ]
JoltScope at: aSymbol put: aVariable	[ ^variables at: aSymbol put: aVariable ]

JoltScope at: aSymbol			"nil if there is none"
[
    ^variables at: aSymbol ifAbsent: [outer notNil ifTrue: [outer at: aSymbol]]
]


JoltCompiler : Object (
    function	"a JoltFunction"
    scope
    breaks	"the labels at the ends of the loops around the current form"
    continues
    labels	"Dictionary from names"
    package	"the text before the . in the names of its definitions, or nil"
)

JoltCompiler for: aFunction scope: aScope
[
    self := self new.
    function := aFunction.
    scope := JoltScope withOuter: aScope.
    breaks := OrderedCollection new.
    continues := OrderedCollection new.
    labels := IdentityDictionary new.
]

"Answer the JoltCode of (lambda (names...) forms...)."

JoltCompiler compile: aString	[ ^self compileForm: (JoltReader read: aString) ]

JoltCompiler compileForm: form	[ ^self compileForm: form package: nil ]

JoltCompiler compileForm: form package: aString
[
    (form isArray and: [form size > 2 and: [form first == #lambda]]) ifFalse: [^self syntaxError: form].
    self := self for: JoltFunction new scope: nil.
    package := aString.
    ^self lambda: form
]

JoltCompiler lambda: form
[
    (form size > 2 and: [form second isArray]) ifFalse: [^self syntaxError: form].
    form second do: [:name | self define: name in: form as: function parameter].
    function add: (RETI4 lhs: (self valueOf: (self sequence: form from: 3))).
    self finish.
    ^function install
]

JoltCompiler finish	[ labels do: [:label | label assertPlaced] ]

"---- forms ----"

JoltCompiler syntaxError: form		[ ^self error: 'Jolt syntax error: ', (self print: form) ]
JoltCompiler print: form		[ ^form isArray ifTrue: ['(', (form injectAll: [:each | self print: each]), ')'] ifFalse: [form isString ifTrue: [form asString] ifFalse: [form printString]] ]

SequenceableCollection injectAll: aBlock	"the texts, with spaces between them"
[
    | out |
    out := String new writeStream.
    self do: [:each | out nextPutAll: (aBlock value: each)] separatedBy: [out space].
    ^out contents
]

JoltCompiler define: name in: form as: aVariable
[
    name isSymbol ifFalse: [^self syntaxError: form].
    ^scope at: name put: aVariable
]

JoltCompiler check: form size: low to: high
[
    (form size - 1 between: low and: high) ifFalse: [^self error: 'Jolt: wrong number of arguments: ', (self print: form)]
]

"An instruction.  It can be one without a value."

JoltCompiler translate: form
[
    | message template |
    form isInteger	ifTrue: [^function integer: form].
    form isSymbol	ifTrue: [^INDIRI8 lhs: (self addressOf: form)].
    form isString	ifTrue: [^function string: form].
    form isEmpty	ifTrue: [^self syntaxError: form].
    form first isSymbol
	ifTrue:
	   [message := JoltForms at: form first ifAbsent: [nil].
	    message notNil ifTrue: [^self perform: message with: form].
	    template := self find: form first in: JoltTemplates.
	    (template notNil and: [(scope at: form first) isNil]) ifTrue: [^self translate: (template expand: form)]].
    ^self translateCall: form
]

JoltCompiler translateCall: form
[
    ^function call: (self value: form first) with: ((form copyFrom: 2) collect: [:argument | self value: argument])
]

JoltCompiler value: form	[ ^self valueOf: (self translate: form) ]
JoltCompiler valueOf: insn	[ ^insn isVoid ifTrue: [JoltBlock new add: insn; add: (function integer: 0); yourself] ifFalse: [insn] ]

"A name of the package hides the same name of others.  All code can write package.name ."

JoltCompiler find: name in: aDictionary
[
    ^aDictionary at: (self fullName: name) ifAbsent: [aDictionary at: name ifAbsent: [nil]]
]

JoltCompiler fullName: name	[ ^package isNil ifTrue: [name] ifFalse: [(package, '.', name asString) asSymbol] ]

JoltCompiler addressOf: name
[
    | variable |
    variable := scope at: name.
    variable isNil ifTrue: [variable := self find: name in: JoltNames].
    variable isNil ifTrue: [variable := JoltGlobal named: name].
    variable isNil ifTrue: [^self error: 'Jolt: undefined: ', name asString].
    ^variable address
]

"The value is the value of the last form."

JoltCompiler sequence: form from: start
[
    | block |
    block := JoltBlock new.
    start to: form size do: [:i |
	i = form size
	    ifTrue:  [block add: (self translate: form last)]
	    ifFalse: [block add: (self translate: (form at: i)) dropped]].
    ^block
]

JoltForms :=
[
    | table |
    table := IdentityDictionary new.
    #(+ - * / % & | ^ << >> >>> < <= == '!=' >= >) do: [:name | table at: name asSymbol put: #binary:].
    #('char@' 'short@' 'int@' 'long@') do: [:name |
	table at: name asSymbol put: #fetch:; at: ('set-', name) asSymbol put: #store:].
    table
	at: #~		put: #complement:;
	at: #'!'	put: #not:;
	at: #not	put: #not:;
	at: #and	put: #and:;
	at: #or		put: #or:;
	at: #if		put: #if:;
	at: #while	put: #while:;
	at: #break	put: #break:;
	at: #continue	put: #continue:;
	at: #label	put: #label:;
	at: #goto	put: #goto:;
	at: #let	put: #let:;
	at: #begin	put: #begin:;
	at: #set	put: #set:;
	at: #return	put: #return:;
	at: #extern	put: #extern:;
	at: #lambda	put: #function:;
	at: #send	put: #send:;
	yourself
]

JoltOperators :=
[
    IdentityDictionary new
	at: #+	  put: ADDI4;
	at: #-	  put: SUBI4;
	at: #*	  put: MULI4;
	at: #/	  put: DIVI4;
	at: #%	  put: MODI4;
	at: #&	  put: ANDI4;
	at: #|	  put: ORI4;
	at: #^	  put: XORI4;
	at: #<<	  put: SHLI4;
	at: #>>	  put: SHRI4;
	at: #>>>  put: SHRU4;
	at: #<	  put: LTI4;
	at: #<=	  put: LEI4;
	at: #==	  put: EQI4;
	at: #'!=' put: NEI4;
	at: #>=	  put: GEI4;
	at: #>	  put: GTI4;
	yourself
]

JoltCompiler binary: form
[
    | type result |
    (form first == #- and: [form size = 2]) ifTrue: [^NEGI4 lhs: (self value: form second)].
    self check: form size: 2 to: ((#(+ - * / % & | ^) includes: form first) ifTrue: [form size] ifFalse: [2]).
    type := JoltOperators at: form first.
    result := self value: form second.
    3 to: form size do: [:i | result := type lhs: result rhs: (self value: (form at: i))].
    ^result
]

JoltCompiler complement: form	[ self check: form size: 1 to: 1.  ^COMI4 lhs: (self value: form second) ]
JoltCompiler not: form		[ self check: form size: 1 to: 1.  ^NOTI4 lhs: (self value: form second) ]

"---- memory ----"

JoltUnits :=
[
    IdentityDictionary new
	at: #'char@'	  put: (Array with: 1 with: INDIRI1);
	at: #'short@'	  put: (Array with: 2 with: INDIRI2);
	at: #'int@'	  put: (Array with: 4 with: INDIRI4);
	at: #'long@'	  put: (Array with: 8 with: INDIRI8);
	at: #'set-char@'  put: (Array with: 1 with: ASGNI1);
	at: #'set-short@' put: (Array with: 2 with: ASGNI2);
	at: #'set-int@'	  put: (Array with: 4 with: ASGNI4);
	at: #'set-long@'  put: (Array with: 8 with: ASGNI8);
	yourself
]

JoltCompiler address: base index: index unit: size
[
    index isInteger
	ifTrue: [^index = 0 ifTrue: [self value: base] ifFalse: [ADDI4 lhs: (self value: base) rhs: (function integer: index * size)]].
    ^ADDI4 lhs: (self value: base) rhs: (size = 1 ifTrue: [self value: index] ifFalse: [MULI4 lhs: (self value: index) rhs: (function integer: size)])
]

JoltCompiler fetch: form
[
    | unit |
    self check: form size: 1 to: 2.
    unit := JoltUnits at: form first.
    ^unit second lhs: (self address: form second index: (form size = 3 ifTrue: [form third] ifFalse: [0]) unit: unit first)
]

JoltCompiler store: form
[
    | unit |
    self check: form size: 2 to: 3.
    unit := JoltUnits at: form first.
    ^unit second lhs: (self value: form last)
		 rhs: (self address: form second index: (form size = 4 ifTrue: [form third] ifFalse: [0]) unit: unit first)
]

JoltCompiler set: form
[
    self check: form size: 2 to: 2.
    form second isSymbol ifFalse: [^self syntaxError: form].
    ^ASGNI8 lhs: (self value: form third) rhs: (self addressOf: form second)
]

"---- control flow ----"

JoltCompiler and: form	[ ^self conditions: form with: BRZ value: 0 ]
JoltCompiler or: form	[ ^self conditions: form with: BRNZ value: 1 ]

JoltCompiler conditions: form with: aBranch value: early
[
    | block out end |
    out := JoltLabel new.
    end := JoltLabel new.
    block := JoltBlock new.
    2 to: form size do: [:i | block add: (aBranch if: (self value: (form at: i)) to: out)].
    ^block add: (function integer: 1 - early); add: (BRA to: end); add: out; add: (function integer: early); add: end; yourself
]

JoltCompiler if: form
[
    | otherwise end |
    self check: form size: 2 to: 3.
    otherwise := JoltLabel new.
    end := JoltLabel new.
    ^JoltBlock new
	add: (BRZ if: (self value: form second) to: otherwise);
	add: (self value: form third);
	add: (BRA to: end);
	add: otherwise;
	add: (form size = 4 ifTrue: [self value: form fourth] ifFalse: [function integer: 0]);
	add: end;
	yourself
]

JoltCompiler while: form
[
    | block body |
    form size > 1 ifFalse: [^self syntaxError: form].
    body := JoltLabel new.
    breaks addFirst: JoltLabel new.
    continues addFirst: JoltLabel new.
    block := JoltBlock new.
    block add: (BRA to: continues first); add: body.
    3 to: form size do: [:i | block add: (self translate: (form at: i)) dropped].
    ^block
	add: continues removeFirst;
	add: (BRNZ if: (self value: form second) to: body);
	add: breaks removeFirst;
	yourself
]

JoltCompiler break: form	[ ^self leave: form to: breaks ]
JoltCompiler continue: form	[ ^self leave: form to: continues ]

JoltCompiler leave: form to: targets
[
    (form size = 1 and: [targets notEmpty]) ifFalse: [^self syntaxError: form].
    ^BRA to: targets first
]

JoltCompiler labelIn: form
[
    (form size = 2 and: [form second isSymbol]) ifFalse: [^self syntaxError: form].
    ^labels at: form second ifAbsent: [labels at: form second put: (JoltNamedLabel named: form second)]
]

JoltCompiler goto: form		[ ^BRA to: (self labelIn: form) ]
JoltCompiler label: form	[ ^(self labelIn: form) place ]

JoltNamedLabel : JoltLabel ( title placed )

JoltNamedLabel named: aSymbol	[ self := self new.  title := aSymbol.  placed := false ]

JoltNamedLabel place
[
    placed ifTrue: [^self error: 'Jolt: two labels have the name ', title asString].
    placed := true.
]

JoltNamedLabel assertPlaced	[ placed ifFalse: [^self error: 'Jolt: there is no label ', title asString] ]

JoltCompiler return: form
[
    self check: form size: 0 to: 1.
    ^form size = 1 ifTrue: [RETV new] ifFalse: [RETI4 lhs: (self value: form second)]
]

JoltCompiler begin: form	[ form size > 1 ifFalse: [^self syntaxError: form].  ^self sequence: form from: 2 ]

JoltCompiler let: form
[
    | block |
    (form size > 2 and: [form second isArray]) ifFalse: [^self syntaxError: form].
    scope := JoltScope withOuter: scope.
    block := JoltBlock new.
    form second do: [:binding |
	| local value |
	value := function integer: 0.
	binding isSymbol
	    ifFalse:
	       [(binding isArray and: [binding size = 2]) ifFalse: [^self syntaxError: form].
		value := self value: binding second.
		binding := binding first].
	self define: binding in: form as: (local := function local).
	block add: (local set: value) dropped].
    block add: (self sequence: form from: 3).
    scope := scope outer.
    ^block
]

"---- functions and messages ----"

JoltCompiler extern: form
[
    (form size = 2 and: [form second isSymbol]) ifFalse: [^self syntaxError: form].
    ^function symbol: form second asString
]

"The variables of the outer function are not visible, because its frame can be gone."

JoltCompiler function: form
[
    | code |
    code := JoltCompiler compileForm: form package: package.
    function keep: code.
    ^function integer: code address
]

JoltCompiler send: form
[
    (form size between: 3 and: 11) ifFalse: [^self syntaxError: form].
    form second isSymbol ifFalse: [^self syntaxError: form].
    ^function send: form second to: (self value: form third) with: ((form copyFrom: 4) collect: [:argument | self value: argument])
]
