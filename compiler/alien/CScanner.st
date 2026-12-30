{ import: st80 }

{ include <stdlib.h> }

"The tokens of C source after the preprocessor.  Its line marks give the file of each token.  With
 the option -dD, the preprocessor also gives the definitions of the macros."

CToken : Object ( kind text value file line packing )

CToken kind: aSymbol text: aString value: anObject file: aName line: anInteger packing: bytes
[
    self := self new.
    kind := aSymbol.
    text := aString.
    value := anObject.
    file := aName.
    line := anInteger.
    packing := bytes.
]

CToken kind		[ ^kind ]	"#identifier #number #string #character #mark"
CToken text		[ ^text ]
CToken value		[ ^value ]
CToken file		[ ^file ]
CToken line		[ ^line ]
CToken packing		[ ^packing ]	"from #pragma pack, or nil"
CToken printOn: aStream	[ aStream nextPutAll: text ]


CMacro : Object ( name tokens file )

CMacro name: aString tokens: aCollection file: aName
[
    self := self new.
    name := aString.
    tokens := aCollection.
    file := aName.
]

CMacro name		[ ^name ]
CMacro tokens		[ ^tokens ]
CMacro file		[ ^file ]


"The input of a grammar"

CTokens : Object ( tokens position builder failure )

CTokens on: aCollection for: anObject
[
    self := self new.
    tokens := aCollection asArray.
    position := 1.
    builder := anObject.
]

CTokens builder			[ ^builder ]
CTokens fail: error		[ failure == nil ifTrue: [failure := error] ]	"the first _error of the builder"
CTokens failure			[ ^failure ]
CTokens clear			[ failure := nil ]
CTokens position		[ ^position ]
CTokens position: anInteger	[  position := anInteger ]
CTokens atEnd			[ ^position > tokens size ]
CTokens peek			[ ^tokens at: position ]
CTokens previous		[ ^tokens at: position - 1 ]
CTokens next			[ position := position + 1.  ^tokens at: position - 1 ]

CTokens isAt: aString
[
    | token |
    position > tokens size ifTrue: [^false].
    token := tokens at: position.
    ^token text = aString and: [token kind ~~ #string]
]

"After a declaration that the grammar does not know: go to its end."

CTokens skipDeclaration
[
    | depth text |
    depth := 0.
    [self atEnd]
	whileFalse:
	   [text := self next text.
	    (text = '(' or: [text = '{' or: [text = '[']]) ifTrue: [depth := depth + 1].
	    (text = ')' or: [text = '}' or: [text = ']']]) ifTrue: [depth := depth - 1].
	    (depth <= 0 and: [text = ';' or: [text = '}' and: [self atEnd or: [(self isAt: ';') not]]]]) ifTrue: [^self]]
]


CScanner : Object ( source size position tokens macros file line packing packings )

CScanner on: aString file: aName
[
    self := self new.
    source := aString.
    size := source size.
    position := 1.
    tokens := OrderedCollection new.
    macros := OrderedCollection new.
    file := aName.
    line := 1.
    packings := OrderedCollection new.
]

CScanner macros		[ ^macros ]
CScanner tokens		[ ^tokens ]

CScanner scan
[
    [self skipSpace.  position <= size] whileTrue: [self scanToken]
]

CScanner peek		[ ^position <= size ifTrue: [source at: position] ifFalse: [$\n] ]
CScanner peekSecond	[ ^position < size ifTrue: [source at: position + 1] ifFalse: [$\n] ]

CScanner skipSpace
[
    | c |
    [position <= size and:
	[c := source at: position.
	 c <= $  or: [(c = $/ and: [self peekSecond = $* or: [self peekSecond = $/]]) or: [c = $\\ and: [self peekSecond = $\n]]]]]
	whileTrue:
	   [c = $/
		ifTrue:  [self skipComment]
		ifFalse: [c = $\n ifTrue: [line := line + 1].  position := position + 1]]
]

CScanner skipComment
[
    self peekSecond = $/ ifTrue: [^[position > size or: [self peek = $\n]] whileFalse: [position := position + 1]].
    position := position + 2.
    [position > size or: [self peek = $* and: [self peekSecond = $/]]]
	whileFalse: [self peek = $\n ifTrue: [line := line + 1].  position := position + 1].
    position := position + 2
]

CScanner kind: aSymbol from: start value: anObject
[
    | text |
    text := source copyFrom: start to: position - 1.
    tokens add: (CToken kind: aSymbol text: text value: (anObject isNil ifTrue: [text] ifFalse: [anObject]) file: file line: line packing: packing)
]

Character isLetterC	[ ^self isLetter or: [self = $_ or: [self = $$]] ]

CScanner scanToken
[
    | c start |
    c := self peek.
    start := position.
    c isLetterC
	ifTrue:
	   [(self peekSecond = $" or: [self peekSecond = $']) ifTrue: [position := position + 1.  ^self scanToken].		"L'x'"
	    self skipName.
	    ^self kind: #identifier from: start value: nil].
    (c isDigit or: [c = $. and: [self peekSecond isDigit]]) ifTrue: [^self scanNumber].
    c = $" ifTrue: [^self scanText: #string].
    c = $' ifTrue: [^self scanText: #character].
    c = $# ifTrue: [^self scanDirective].
    position := position + self markSize.
    self kind: #mark from: start value: nil
]

CScanner skipName	[ [position <= size and: [(source at: position) isLetterC or: [(source at: position) isDigit]]] whileTrue: [position := position + 1] ]

CScanner markSize
[
    #('...' '<<=' '>>=') do: [:mark | (self isAt: mark) ifTrue: [^3]].
    #('->' '++' '--' '<<' '>>' '<=' '>=' '==' '!=' '&&' '||' '##' '::') do: [:mark | (self isAt: mark) ifTrue: [^2]].
    ^1
]

CScanner isAt: aString
[
    aString doWithIndex: [:c :i |
	(position + i - 1 <= size and: [(source at: position + i - 1) = c]) ifFalse: [^false]].
    ^true
]

"---- numbers ----"

CScanner scanNumber
[
    | start isFloat previous |
    start := position.
    isFloat := false.
    [position <= size and:
	[| c |
	 c := source at: position.
	 c isLetterC or: [c isDigit or: [c = $. or: [(c = $+ or: [c = $-]) and: [previous = $e or: [previous = $p]]]]]]]
	whileTrue: [previous := (source at: position) asLowercase.  position := position + 1].
    self kind: #number from: start value: (self numberIn: (source copyFrom: start to: position - 1) asLowercase)
]

CScanner numberIn: text
[
    | digits base value |
    base := 10.
    digits := text.
    (text beginsWith: '0x') ifTrue: [base := 16.  digits := text copyFrom: 3].
    (text beginsWith: '0b') ifTrue: [base := 2.  digits := text copyFrom: 3].
    (digits includes: $.) ifTrue: [^self floatIn: text].
    (base = 10 and: [text includes: $e]) ifTrue: [^self floatIn: text].
    (base = 16 and: [text includes: $p]) ifTrue: [^self floatIn: text].
    (base = 10 and: [text size > 1 and: [text first = $0]]) ifTrue: [base := 8].
    value := 0.
    digits do: [:c |
	| digit |
	digit := self digit: c.
	digit < base ifFalse: [^value].				"the suffix"
	value := value * base + digit].
    ^value
]

CScanner digit: c
[
    c isDigit ifTrue: [^c digitValue].
    ^(c >= $a and: [c <= $f]) ifTrue: [c value - $a value + 10] ifFalse: [99]
]

CScanner floatIn: text		{ return bn_float(strtod(((struct bn_selector *)v_text)->elements, 0)); }

"---- text ----"

CScanner scanText: kind
[
    | start quote text |
    start := position.
    quote := self peek.
    position := position + 1.
    text := (String new: 32) writeStream.
    [position > size or: [self peek = quote]] whileFalse: [text nextPut: self scanCharacter].
    position := position + 1.
    text := text contents.
    self kind: kind from: start value: (kind == #string ifTrue: [text] ifFalse: [text isEmpty ifTrue: [0] ifFalse: [text first value]])
]

CScanner scanCharacter
[
    | c value count |
    c := self peek.
    position := position + 1.
    c = $\\ ifFalse: [^c].
    c := self peek.
    position := position + 1.
    c = $n ifTrue: [^$\n].
    c = $t ifTrue: [^$\t].
    c = $r ifTrue: [^$\r].
    c = $a ifTrue: [^Character value: 7].
    c = $b ifTrue: [^Character value: 8].
    c = $v ifTrue: [^Character value: 11].
    c = $f ifTrue: [^Character value: 12].
    c = $e ifTrue: [^Character value: 27].
    value := 0.
    c = $x
	ifTrue:
	   [[(self digit: self peek asLowercase) < 16] whileTrue: [value := value * 16 + (self digit: self peek asLowercase).  position := position + 1].
	    ^Character value: value \\ 256].
    (c between: $0 and: $7) ifFalse: [^c].
    value := c digitValue.
    count := 1.
    [count < 3 and: [self peek between: $0 and: $7]]
	whileTrue: [value := value * 8 + self peek digitValue.  position := position + 1.  count := count + 1].
    ^Character value: value \\ 256
]

"---- lines that start with # ----"

CScanner restOfLine
[
    | start |
    start := position.
    [position > size or: [self peek = $\n]]
	whileFalse:
	   [(self peek = $\\ and: [self peekSecond = $\n]) ifTrue: [position := position + 1.  line := line + 1].
	    position := position + 1].
    ^source copyFrom: start to: position - 1
]

CScanner scanDirective
[
    | words |
    position := position + 1.
    words := CScanner on: self restOfLine file: file.
    words scan.
    words := words tokens.
    words isEmpty ifTrue: [^self].
    (words first kind == #number and: [words size > 1]) ifTrue: [file := words second value.  ^line := words first value - 1].
    words := words asArray.
    words first text = 'define' ifTrue: [^self define: words].
    (words first text = 'pragma' and: [words size > 3 and: [words second text = 'pack']]) ifTrue: [^self pack: (words copyFrom: 4)]
]

"A macro with parameters has a ( right after its name.  The scan of the line loses that space, so
 such a macro looks like one that is an expression in parentheses.  Its evaluation then fails."

CScanner define: words
[
    words size < 3 ifTrue: [^self].
    macros add: (CMacro name: words second text tokens: (words copyFrom: 3) file: file)
]

"#pragma pack(4)  pack()  pack(push, 4)  pack(push)  pack(pop)"

CScanner pack: words
[
    words do: [:word |
	word text = 'push' ifTrue: [packings add: packing].
	word text = 'pop' ifTrue: [^packing := packings isEmpty ifFalse: [packings removeLast]].
	word kind == #number ifTrue: [^packing := word value = 0 ifFalse: [word value]].
	word text = ')' ifTrue: [^words size = 1 ifTrue: [packing := nil]]]
]
