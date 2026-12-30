{ import: st80 }
{ import: Grammar }
{ import: CScanner }
{ import: CType }

"The grammar of C declarations, and the types and names that it finds.  Statements and most of the
 extensions of compilers are not in it: the parser goes over a declaration that it does not know,
 and records it in skipped."

CGrammar := [ Grammar from: '

external	= `;` -> nothing
		/ `_Static_assert` ~group `;` -> nothing
		/ ~`__extension__`? specifiers declarators? ~ending -> declare:names: ;
ending		= `;` / body ;
body		= `{` ~inside* `}` ;
inside		= body / !`}` . ;
group		= `(` ~grouped* `)` ;
grouped		= group / !`)` . ;

declarators	= declared (`,` declared)* -> first:rest: ;
declared	= declarator ~assembly* attribute* ~initializer? -> declared:attributes: ;
initializer	= `=` ~(!`,` !`;` (body / group / .))+ ;
assembly	= (`__asm` / `__asm__` / `asm`) group ;

specifiers	= modifier* type modifier* -> before:type:after: ;
modifier	= ?isModifier identifier / attribute ;
attribute	= `__attribute__` `(` `(` attributeItem (`,` attributeItem)* `)` `)` -> first:rest:
		/ `_Alignas` `(` expression `)` -> aligned:
		/ `__declspec` ~group -> nothing ;
attributeItem	= ~(`packed` / `__packed__`) (`(` expression `)`)? -> packed:
		/ ~(`aligned` / `__aligned__`) `(` expression `)` -> aligned:
		/ ~(identifier group?)? -> nothing ;

type		= structure / enumeration / numberWord numberPart* -> number:rest: / ?isTypeName identifier -> typeNamed: ;
numberWord	= ?isNumberWord identifier ;
numberPart	= numberWord / modifier ;

structure	= structureWord attribute* tag? members? attribute* -> structure:attributes:tag:members:attributes: ;
structureWord	= `struct` / `union` ;
tag		= !`{` ?isName identifier ;
members		= `{` member* `}` ;
member		= `;` -> nothing
		/ `_Static_assert` ~group `;` -> nothing
		/ ~`__extension__`? specifiers (fields `;`) -> members:fields: ;
fields		= field (`,` field)* -> first:rest: ;
field		= declarator (`:` expression)? attribute* -> field:bits:attributes: ;

enumeration	= `enum` ~attribute* tag? ~(`:` specifiers)? enumerators? ~attribute* -> enumeration:members: ;
enumerators	= `{` enumerator (`,` enumerator)* ~`,`? `}` -> first:rest: ;
enumerator	= identifier ~attribute* (`=` expression)? -> enumerator:value: ;

declarator	= pointer* core? suffix* -> pointers:core:suffixes: ;
pointer		= ~(`*` / `^`) modifier* -> pointer: ;
core		= `(` !parameterStart ~attribute* declarator `)` / ?isName identifier ;
parameterStart	= `)` / `...` / modifier* type ;
suffix		= `[` ~(?isModifier identifier)* expression? `]` -> array:
		/ `(` parameters `)` ;
parameters	= `void` &`)` -> noParameters
		/ parameter (`,` parameter)* variadic? -> first:rest:variadic:
		/ `...` -> anyParameters
		/ &`)` -> noParameters ;
variadic	= `,` `...` -> yes ;
parameter	= specifiers declarator ~attribute* -> parameter:declarator: ;
typeName	= specifiers declarator -> typeName:declarator: ;

expression	= typed -> plain: ;
typed		= or (`?` typed `:` typed)? -> if:choose: ;
or		= and (orSign and)* -> operate:with: ;
and		= bitOr (andSign bitOr)* -> operate:with: ;
bitOr		= bitXor (bitOrSign bitXor)* -> operate:with: ;
bitXor		= bitAnd (bitXorSign bitAnd)* -> operate:with: ;
bitAnd		= equal (bitAndSign equal)* -> operate:with: ;
equal		= less (equalSign less)* -> operate:with: ;
less		= shift (lessSign shift)* -> operate:with: ;
shift		= sum (shiftSign sum)* -> operate:with: ;
sum		= product (sumSign product)* -> operate:with: ;
product		= unary (productSign unary)* -> operate:with: ;
orSign		= `||` ;
andSign		= `&&` ;
bitOrSign	= `|` ;
bitXorSign	= `^` ;
bitAndSign	= `&` ;
equalSign	= `==` / `!=` ;
lessSign	= `<=` / `>=` / `<` / `>` ;
shiftSign	= `<<` / `>>` ;
sumSign		= `+` / `-` ;
productSign	= `*` / `/` / `%` ;
unarySign	= `-` / `+` / `~` / `!` ;
unary		= unarySign unary -> apply:to:
		/ `sizeof` `(` typeName `)` -> sizeOf:
		/ `(` typeName `)` unary -> cast:value:
		/ primary ;
primary		= ?isUnsigned number -> unsigned: / number / character / string+ -> strings: / `(` typed `)` / ?isName identifier -> constantNamed: ;
macro		= expression !. ;
' ]


"---- parts of a declaration ----"

"The words around a type: typedef, const, and so on, and the attributes."

CSpecifiers : Object ( type words packing alignment )

CSpecifiers type: aType modifiers: aCollection
[
    self := self new.
    words := OrderedCollection new.
    aCollection do: [:each | self add: each].
    type := (words includes: 'const') ifTrue: [CConst to: aType] ifFalse: [aType].
]

CSpecifiers add: aModifier
[
    aModifier isNil ifTrue: [^self].
    aModifier isString ifTrue: [^words add: aModifier].
    aModifier isSequenceableCollection ifTrue: [^aModifier do: [:each | self add: each]].
    aModifier key == #packed ifTrue: [packing := aModifier value].
    aModifier key == #aligned ifTrue: [alignment := (alignment ifNil: [1]) max: aModifier value]
]

CSpecifiers type		[ ^type ]
CSpecifiers includes: aWord	[ ^words includes: aWord ]
CSpecifiers packing		[ ^packing ]
CSpecifiers alignment		[ ^alignment ]


"A name, and blocks that make its type from the type at the left."

CDeclarator : Object ( name makers )

CDeclarator pointers: pointers core: core suffixes: suffixes
[
    self := self new.
    makers := OrderedCollection withAll: pointers.
    suffixes size downTo: 1 do: [:i | makers add: (suffixes at: i)].
    core isNil ifTrue: [^self].
    core isString ifTrue: [name := core] ifFalse: [name := core name.  makers addAll: core makers].
]

CDeclarator name		[ ^name ]
CDeclarator makers		[ ^makers ]
CDeclarator typeFrom: aType	[ ^makers inject: aType into: [:type :maker | maker value: type] ]

"---- the parser ----"

"The value of an expression with an unsigned type, which wraps at a power of 2"

CUnsignedValue : Object ( value limit )

CUnsignedValue value: anInteger bytes: bytes
[
    self := self new.
    limit := 1 bitShift: bytes * 8.
    value := anInteger \\ limit.
]

CUnsignedValue limit		[ ^limit ]
CUnsignedValue value		[ ^value ]
CUnsignedValue bytes		[ ^limit > (1 bitShift: 32) ifTrue: [8] ifFalse: [4] ]
Object plainValue		[]
CUnsignedValue plainValue	[ ^value ]
Object unsignedBytes		[ ^0 ]
CUnsignedValue unsignedBytes	[ ^self bytes ]

CNumberWords	:= [ Set withAll: #('void' 'char' 'short' 'int' 'long' 'float' 'double' 'signed' 'unsigned' '__signed' '__signed__' '_Bool'
				    '__int128' '_Complex' '__complex__' '_Float16' '_Float32' '_Float64' '_Float128' '_Float32x' '_Float64x') ]
CModifiers	:= [ Set withAll: #('typedef' 'extern' 'static' 'inline' '__inline' '__inline__' 'register' 'auto' '_Noreturn' '_Thread_local'
				    '__thread' 'const' '__const' '__const__' 'volatile' '__volatile' '__volatile__' 'restrict' '__restrict'
				    '__restrict__' '_Nonnull' '_Nullable' '_Null_unspecified' '_Nullable_result' '__extension__' '__unsafe_indexable'
				    '__single' '_Atomic') ]
CKeywords	:= [ Set withAll: #('struct' 'union' 'enum' 'sizeof' '__attribute__' '__asm' '__asm__' 'asm' '_Static_assert' '_Alignas' 'typeof'
				    '__typeof__' '__typeof' '_Generic' '__declspec' 'return' 'if' 'else' 'for' 'while' 'do' 'switch' 'case') ]

CSkipped : Object ( token reason )

CSkipped token: aToken because: aString		[ self := self new.  token := aToken.  reason := aString ]
CSkipped printOn: aStream
[
    aStream nextPutAll: token file; nextPut: $:; print: token line; nextPutAll: ': '; nextPutAll: reason; nextPutAll: ', near '; nextPutAll: token text
]

"Something that the header declares"

CDeclaration : Object ( name type file kind )

CDeclaration name: aString type: aType file: aName kind: aSymbol
[
    self := self new.
    name := aString.
    type := aType.
    file := aName.
    kind := aSymbol.
]

CDeclaration name		[ ^name ]
CDeclaration type		[ ^type ]
CDeclaration file		[ ^file ]
CDeclaration kind		[ ^kind ]	"#typedef #function #variable #tag"


CParser : Object (
    types		"typedefs by name"
    tags		"structures, unions and enumerations by name, for example struct x"
    functions variables	"types by name"
    constants		"the values of enumerators and macros"
    macros		"Dictionary of the CMacros without a value"
    declarations	"in the order of the source"
    skipped		"CSkipped for each declaration that is not usable"
    lastEnumerator
    input
)

CParser initialize
[
    super initialize.
    types := Dictionary new.
    types
	at: '__builtin_va_list'	put: (CNumbers at: '__builtin_va_list');
	at: '__int128_t'	put: (CNumbers at: '__int128');
	at: '__uint128_t'	put: (CNumbers at: 'unsigned __int128').
    tags := Dictionary new.
    functions := Dictionary new.
    variables := Dictionary new.
    constants := Dictionary new.
    macros := Dictionary new.
    declarations := OrderedCollection new.
    skipped := OrderedCollection new.
]

CParser types			[ ^types ]
CParser tags			[ ^tags ]
CParser functions		[ ^functions ]
CParser variables		[ ^variables ]
CParser constants		[ ^constants ]
CParser declarations		[ ^declarations ]
CParser skipped			[ ^skipped ]

CParser parse: aString file: aName
[
    | scanner |
    scanner := CScanner on: aString file: aName.
    scanner scan.
    input := CTokens on: scanner tokens for: self.
    [input atEnd] whileFalse: [self parseDeclaration].
    scanner macros do: [:each | macros at: each name put: each]
]

CParser parseDeclaration
[
    | first |
    first := input peek.
    lastEnumerator := -1.
    input clear.
    (CGrammar parse: 'external' from: input) == Failed
	ifFalse:
	   [input failure == nil ifFalse: [skipped add: (CSkipped token: first because: input failure message asString)].
	    ^self].
    skipped add: (CSkipped token: first because: 'the grammar does not know this').
    input skipDeclaration
]

"A type from text: 'unsigned long', 'struct stat', 'int (*)(const void *, const void *)'"

CParser typeFrom: aString	[ ^self parse: aString as: 'typeName' ]

CParser parse: aString as: aRule
[
    | scanner saved value |
    scanner := CScanner on: aString file: 'text'.
    scanner scan.
    saved := input.
    input := CTokens on: scanner tokens for: self.
    value := CGrammar parse: aRule from: input.
    (value == Failed or: [input atEnd not]) ifTrue: [input := saved.  ^self error: 'this is not C: ', aString].
    input := saved.
    ^value
]

"The value of a macro is known if it is an expression with constants."

CParser constantNamed: name
[
    | macro value saved |
    (constants includesKey: name) ifTrue: [^constants at: name].
    macro := macros at: name ifAbsent: [^nil].
    macros removeKey: name.				"so a macro that uses itself ends"
    saved := input.
    input := CTokens on: macro tokens for: self.
    value := CGrammar parse: 'macro' from: input.
    input := saved.
    (value == Failed or: [value isNil]) ifTrue: [macros at: name put: macro.  ^nil].
    ^constants at: name put: value
]

CParser constantsIn: aBlock		"the names of the macros with a value.  aBlock answers true for the correct files"
[
    | names |
    names := OrderedCollection new.
    macros values do: [:each |
	((aBlock value: each file) and: [(self constantNamed: each name) notNil]) ifTrue: [names add: each name]].
    ^names
]

"---- questions of the grammar ----"

CParser isNumberWord: aToken	[ ^CNumberWords includes: aToken text ]
CParser isModifier: aToken	[ ^CModifiers includes: aToken text ]
CParser isTypeName: aToken	[ ^aToken kind == #identifier and: [types includesKey: aToken text] ]

CParser isName: aToken
[
    ^aToken kind == #identifier
	and: [((CKeywords includes: aToken text) or: [(CNumberWords includes: aToken text) or: [CModifiers includes: aToken text]]) not]
]

"---- values for the grammar ----"

CParser nothing			[ ^nil ]
CParser yes			[ ^true ]
CParser first: a rest: others	[ ^(OrderedCollection with: a) addAll: others; yourself ]
CParser packed: bytes		[ ^Association withKey: #packed value: (bytes isNil ifTrue: [1] ifFalse: [bytes]) ]
CParser aligned: anInteger	[ ^Association withKey: #aligned value: anInteger ]

CParser before: some type: aType after: others
[
    | all |
    all := OrderedCollection withAll: some.
    aType isSequenceableCollection
	ifTrue:  [all addAll: aType second; addAll: others.  ^CSpecifiers type: aType first modifiers: all]
	ifFalse: [all addAll: others.  ^CSpecifiers type: aType modifiers: all]
]

"The order of the words is free: long unsigned int, unsigned const long."

CParser number: aWord rest: others
[
    | words modifiers |
    words := OrderedCollection with: aWord.
    modifiers := OrderedCollection new.
    others do: [:each |
	((each isString) and: [CNumberWords includes: each]) ifTrue: [words add: each] ifFalse: [modifiers add: each]].
    ^Array with: (self numberFrom: words) with: modifiers
]

CParser numberFrom: words
[
    | longs name |
    (words includes: 'void') ifTrue: [^CVoidType].
    longs := words inject: 0 into: [:n :each | each = 'long' ifTrue: [n + 1] ifFalse: [n]].
    (words includes: '_Complex') ifTrue: [^self complexFrom: words].
    #('float' '_Bool' '_Float16' '_Float128' '_Float32' '_Float64' '_Float32x' '_Float64x')
	do: [:each | (words includes: each) ifTrue: [^CNumbers at: each]].
    (words includes: 'double') ifTrue: [^CNumbers at: (longs > 0 ifTrue: ['long double'] ifFalse: ['double'])].
    name := (words includes: 'char') ifTrue: ['char'] ifFalse:
	   [(words includes: 'short') ifTrue: ['short'] ifFalse:
	   [(words includes: '__int128') ifTrue: ['__int128'] ifFalse:
	   [longs = 0 ifTrue: ['int'] ifFalse: [longs = 1 ifTrue: ['long'] ifFalse: ['long long']]]]].
    (words includes: 'unsigned') ifTrue: [^CNumbers at: 'unsigned ', name].
    (name = 'char' and: [words size > 1]) ifTrue: [^CNumbers at: 'signed char'].
    ^CNumbers at: name
]

CParser complexFrom: words
[
    | bytes |
    bytes := (words includes: 'float') ifTrue: [4] ifFalse: [(words includes: 'long') ifTrue: [(CNumbers at: 'long double') size] ifFalse: [8]].
    ^CNumber named: '_Complex' size: bytes * 2 kind: nil
]

CVoidType	:= [ CVoid make ]

CParser typeNamed: name		[ ^types at: name ]

CParser pointers: a core: b suffixes: c		[ ^CDeclarator pointers: a core: b suffixes: c ]
CParser array: count				[ ^[:type | CArray of: type count: count] ]
CParser noParameters				[ ^self parameters: #() variadic: false ]
CParser anyParameters				[ ^self parameters: #() variadic: true ]
CParser parameters: all variadic: aBoolean	[ ^[:type | CFunctionType result: type parameters: all variadic: aBoolean] ]

CParser pointer: modifiers
[
    ^(modifiers includes: 'const') ifTrue: [[:type | CConst to: type pointer]] ifFalse: [[:type | type pointer]]
]

CParser first: aParameter rest: others variadic: mark
[
    ^self parameters: (self first: aParameter rest: others) variadic: mark notNil
]

CParser parameter: specifiers declarator: aDeclarator
[
    ^CParameter named: aDeclarator name type: (aDeclarator typeFrom: specifiers type)
]

CParser typeName: specifiers declarator: aDeclarator	[ ^aDeclarator typeFrom: specifiers type ]

"---- structures and enumerations ----"

CParser tag: aString ifAbsent: aBlock	[ ^tags at: aString ifAbsent: [self note: aString type: (tags at: aString put: aBlock value) kind: #tag] ]

CParser note: name type: aType kind: aSymbol
[
    declarations add: (CDeclaration name: name type: aType file: input previous file kind: aSymbol).
    ^aType
]

CParser structure: keyword attributes: some tag: aName members: members attributes: others
[
    | type specifiers all |
    type := aName isNil
	ifTrue:  [CStructure keyword: keyword tag: nil]
	ifFalse: [self tag: keyword, ' ', aName ifAbsent: [CStructure keyword: keyword tag: aName]].
    (members isNil or: [type isComplete]) ifTrue: [^type].
    specifiers := CSpecifiers type: type modifiers: some.
    others do: [:each | specifiers add: each].
    all := OrderedCollection new.
    members do: [:each | each notNil ifTrue: [all addAll: each]].
    type fields: all packing: (specifiers packing ifNil: [self packing]) alignment: specifiers alignment.
    ^type
]

CParser packing		[ | bytes |  bytes := input previous packing.  ^(bytes notNil and: [bytes < 8]) ifTrue: [bytes] ]

CParser members: specifiers fields: aCollection
[
    | all |
    all := OrderedCollection new.
    aCollection do: [:each |
	| field attributes |
	field := CField named: each first name type: (each first typeFrom: specifiers type) width: each second.
	attributes := CSpecifiers type: nil modifiers: each third.
	field alignment: (attributes alignment ifNil: [specifiers alignment]).
	all add: field].
    ^all
]

CParser field: aDeclarator bits: width attributes: others	[ ^Array with: aDeclarator with: width with: others ]

CParser enumeration: aName members: members
[
    | type |
    type := aName isNil
	ifTrue:  [CEnumeration tag: nil]
	ifFalse: [self tag: 'enum ', aName ifAbsent: [CEnumeration tag: aName]].
    (members isNil or: [type isComplete]) ifTrue: [^type].
    type members: members.
    lastEnumerator := -1.
    aName isNil ifTrue: [self note: nil type: type kind: #tag].
    ^type
]

CParser enumerator: name value: anInteger
[
    lastEnumerator := anInteger isNil ifTrue: [lastEnumerator + 1] ifFalse: [anInteger].
    constants at: name put: lastEnumerator.		"the next enumerators can use it"
    ^Association withKey: name value: lastEnumerator
]

"---- declarations ----"

CParser declared: aDeclarator attributes: others	[ ^aDeclarator ]

CParser declare: specifiers names: declarators
[
    (declarators isNil or: [declarators first name isNil]) ifTrue: [^nil].
    (declarations notEmpty and: [declarations last name isNil and: [declarations last type == specifiers type resolved]])
	ifTrue: [declarations removeLast].		"the text of an enumeration without a name is in this declaration"
    declarators do: [:each | self declare: each name type: (each typeFrom: specifiers type) with: specifiers].
    ^nil
]

CParser declare: name type: aType with: specifiers
[
    (specifiers includes: 'typedef')
	ifTrue:
	   [(types includesKey: name) ifTrue: [^self].
	    types at: name put: (CNamed named: name type: aType).
	    ^self note: name type: aType kind: #typedef].
    ((specifiers includes: 'static') or: [specifiers includes: 'inline']) ifTrue: [^self].	"not in the library"
    aType isFunction
	ifTrue:  [(functions includesKey: name) ifFalse: [self note: name type: aType kind: #function].  ^functions at: name put: aType].
    (variables includesKey: name) ifFalse: [self note: name type: aType kind: #variable].
    ^variables at: name put: aType
]

"---- constant expressions: nil if the value is not known ----"

CParser plain: value			[ ^value plainValue ]
CParser unsigned: anInteger		[ ^CUnsignedValue value: anInteger bytes: (anInteger < (1 bitShift: 32) ifTrue: [4] ifFalse: [8]) ]
CParser isUnsigned: aToken		[ ^aToken kind == #number and: [aToken value isInteger and: [(aToken text includes: $u) or: [aToken text includes: $U]]] ]

CParser unsigned: value like: a and: b
[
    | bytes |
    bytes := a unsignedBytes max: b unsignedBytes.
    ^(bytes = 0 or: [value isInteger not]) ifTrue: [value] ifFalse: [CUnsignedValue value: value bytes: bytes]
]

CParser strings: aCollection		[ ^aCollection inject: '' into: [:all :each | all, each] ]
CParser sizeOf: aType			[ ^aType isComplete ifTrue: [aType size] ]

CParser if: value choose: others
[
    others isNil ifTrue: [^value].
    value isNil ifTrue: [^nil].
    ^value plainValue = 0 ifTrue: [others second] ifFalse: [others first]
]

CParser apply: sign to: value
[
    (value isNil or: [value isString]) ifTrue: [^nil].
    sign = '-' ifTrue: [^self unsigned: value plainValue negated like: value and: 0].
    sign = '~' ifTrue: [^self unsigned: value plainValue negated - 1 like: value and: 0].
    sign = '!' ifTrue: [^self flag: value plainValue = 0].
    ^value
]

CParser flag: aBoolean			[ ^aBoolean ifTrue: [1] ifFalse: [0] ]

CParser cast: aType value: typed
[
    | bits value |
    value := typed plainValue.
    (value isNil or: [value isString or: [aType resolved isNumber not]]) ifTrue: [^value].
    aType isSupported ifFalse: [^nil].
    aType resolved isFloat ifTrue: [^value asFloat].
    value isInteger ifFalse: [^value truncated].
    bits := aType size * 8.
    value := value \\ (1 bitShift: bits).
    (aType kind = CUnsignedKind and: [bits >= 32]) ifTrue: [^CUnsignedValue value: value bytes: bits // 8].
    ^(aType kind = CSignedKind and: [value >= (1 bitShift: bits - 1)]) ifTrue: [value - (1 bitShift: bits)] ifFalse: [value]
]

CParser operate: first with: others
[
    | value |
    value := first.
    others do: [:each |
	value := self unsigned: (self operate: each first a: value plainValue b: each second plainValue) like: value and: each second].
    ^value
]

CParser operate: sign a: a b: b
[
    (a isNil or: [b isNil or: [a isString or: [b isString]]]) ifTrue: [^nil].
    sign = '+'  ifTrue: [^a + b].
    sign = '-'  ifTrue: [^a - b].
    sign = '*'  ifTrue: [^a * b].
    sign = '<<' ifTrue: [^a bitShift: b].
    sign = '>>' ifTrue: [^a bitShift: b negated].
    sign = '|'  ifTrue: [^a bitOr: b].
    sign = '&'  ifTrue: [^a bitAnd: b].
    sign = '^'  ifTrue: [^a bitXor: b].
    sign = '==' ifTrue: [^self flag: a = b].
    sign = '!=' ifTrue: [^self flag: a ~= b].
    sign = '<'  ifTrue: [^self flag: a < b].
    sign = '>'  ifTrue: [^self flag: a > b].
    sign = '<=' ifTrue: [^self flag: a <= b].
    sign = '>=' ifTrue: [^self flag: a >= b].
    sign = '&&' ifTrue: [^self flag: ((a = 0) or: [b = 0]) not].
    sign = '||' ifTrue: [^self flag: ((a = 0) and: [b = 0]) not].
    b = 0 ifTrue: [^nil].
    sign = '/'  ifTrue: [^(a isInteger and: [b isInteger]) ifTrue: [self divide: a by: b] ifFalse: [a / b]].
    sign = '%'  ifTrue: [^a - ((self divide: a by: b) * b)].
    ^nil
]

CParser divide: a by: b			"C rounds to 0"
[
    ^a < 0 == (b < 0) ifTrue: [a abs // b abs] ifFalse: [(a abs // b abs) negated]
]
