{ import: st80 }

{ include <stdarg.h> }
{ include <string.h> }

"The types of C.  A type knows its size, how a value moves between an object and memory (its kind,
 see kernel/bn.h), and how to write itself as a C declaration."

CType : Object (
    prototype		"a CData: the memory for a value of this type is a clone of it"
    pointer		"the CPointer to this type"
)

"The memory of a C program: an address with a type.  A pointer is a CData for the type that it
 points to.  So a pointer and a variable are the same kind of object."

CData := [ _memory _vtable _delegate: Object _vtable.  _memory ]

"new is for the user: it answers memory.  So the types are made with make."

CType make			[ ^self _new initialize ]
CType new			[ ^self new: 1 ]
CType new: count		[ self assertComplete.  ^self prototype _newMemory: self size * count ]
CType at: address		[ ^self prototype _at: address ]

CType isCType			[ ^true ]
Object isCType			[ ^false ]

CType prototype			[ ^prototype isNil ifTrue: [prototype := self makePrototype] ifFalse: [prototype] ]
CType makePrototype		[ ^CData _prototypeFor: self ]
CType pointer			[ ^pointer isNil ifTrue: [pointer := CPointer to: self] ifFalse: [pointer] ]

CType resolved			[]		"without the names of typedefs, and without const"
CType isConst			[ ^false ]
CType isVoid			[ ^false ]
CType isPointer			[ ^false ]
CType isArray			[ ^false ]
CType isFunction		[ ^false ]
CType isStructure		[ ^false ]
CType isPlainChar		[ ^false ]

CType kind			[ ^self subclassResponsibility: 'kind' ]
CType size			[ ^self subclassResponsibility: 'size' ]
CType alignment			[ ^self size ]
CType isComplete		[ ^true ]	"the size is known"
CType isSupported		[ ^true ]	"a value can move between an object and memory"
CType assertComplete		[ self isComplete ifFalse: [^self error: 'the size of this type is not known: ', self asString] ]

"The prototypes for bn_cLoad and bn_cStore"

CType loadPrototype		[ ^self prototype ]

"The type of a parameter: an array or a function becomes a pointer."

CType asParameter		[]

"The numbers and pointers in a value, for the rules that choose the registers."

CType scalarsFrom: offset do: aBlock	[ aBlock value: self value: offset ]

"The bytes of memory with values of this type go to an image.  Pointers mean nothing there."

CType _clearPointersIn: aByteArray
[
    self size = 0 ifTrue: [^self].
    0 to: aByteArray size - self size by: self size do: [:start |
	self scalarsFrom: start do: [:type :offset |
	    type resolved isPointer ifTrue: [offset + 1 to: offset + type size do: [:index | aByteArray at: index put: 0]]]]
]

"The text of a C declaration.  The declarator is the text for the name and what is around it."

CType declare: declarator	[ ^self subclassResponsibility: 'declare:' ]
CType asString			[ ^self declare: '' ]
CType printOn: aStream		[ aStream nextPutAll: self asString ]
CType base: name declare: d	[ ^d isEmpty ifTrue: [name] ifFalse: [name, ' ', d] ]


{
  #define KIND(NAME)	v_kind= bn_integer(bn_c##NAME)
}

CVoidKind	:= [ | kind | { KIND(Void);	 }. kind ]
CBooleanKind	:= [ | kind | { KIND(Boolean);	 }. kind ]
CSignedKind	:= [ | kind | { KIND(Signed);	 }. kind ]
CUnsignedKind	:= [ | kind | { KIND(Unsigned);	 }. kind ]
CFloatKind	:= [ | kind | { KIND(Float);	 }. kind ]
CPointerKind	:= [ | kind | { KIND(Pointer);	 }. kind ]
CStringKind	:= [ | kind | { KIND(String);	 }. kind ]
CStructureKind	:= [ | kind | { KIND(Structure); }. kind ]
CArrayKind	:= [ | kind | { KIND(Array);	 }. kind ]


"---- void and numbers ----"

CVoid : CType ()

CVoid isVoid			[ ^true ]
CVoid isComplete		[ ^false ]
CVoid kind			[ ^CVoidKind ]
CVoid size			[ ^0 ]
CVoid alignment			[ ^1 ]
CVoid declare: d		[ ^self base: 'void' declare: d ]


CNumber : CType ( name size kind alignment )

CNumber named: aString size: bytes kind: anInteger
[
    self := self make.
    name := aString.
    size := bytes.
    alignment := bytes.
    kind := anInteger.
]

CNumber size			[ ^size ]
CNumber alignment		[ ^alignment ]
CNumber kind			[ ^kind isNil ifTrue: [CVoidKind] ifFalse: [kind] ]
CNumber isSupported		[ ^kind notNil ]	"long double and __int128 have only a size"
CNumber isFloat			[ ^kind = CFloatKind ]
CNumber isPlainChar		[ ^name = 'char' ]
CNumber declare: d		[ ^self base: name declare: d ]
CNumber isNumber		[ ^true ]
CType	isNumber		[ ^false ]
CType	isFloat			[ ^false ]

{
  #define SIGN(TYPE)		((TYPE)-1 < (TYPE)0)
  #define INTEGER(NAME, TYPE)	bn.send3(bn_intern("at:size:signed:"), v_self, bn_text(NAME, strlen(NAME)), \
					 bn_integer(sizeof(TYPE)), bn_boolean(SIGN(TYPE)))
}

"The names of the numbers with their sizes on this computer.  The order of the words in the C source
 does not matter: CParser sorts them."

CNumbers := [ Dictionary new ]

CNumber at: aString size: bytes signed: aBoolean
[
    CNumbers at: aString put: (CNumber named: aString size: bytes kind: (aBoolean ifTrue: [CSignedKind] ifFalse: [CUnsignedKind]))
]

CNumber makeNumbers
[
    {
      INTEGER("char", char);			INTEGER("signed char", signed char);	INTEGER("unsigned char", unsigned char);
      INTEGER("short", short);			INTEGER("unsigned short", unsigned short);
      INTEGER("int", int);			INTEGER("unsigned int", unsigned int);
      INTEGER("long", long);			INTEGER("unsigned long", unsigned long);
      INTEGER("long long", long long);		INTEGER("unsigned long long", unsigned long long);
    }.
    CNumbers
	at: '_Bool'			put: (CNumber named: '_Bool' size: 1 kind: CBooleanKind);
	at: 'float'			put: (CNumber named: 'float' size: 4 kind: CFloatKind);
	at: 'double'			put: (CNumber named: 'double' size: 8 kind: CFloatKind);
	at: '__builtin_va_list'		put: (CNumber named: '__builtin_va_list' size: self listSize kind: nil);
	at: '_Float16'			put: (CNumber named: '_Float16' size: 2 kind: nil);
	at: '_Float32'			put: (CNumber named: '_Float32' size: 4 kind: CFloatKind);
	at: '_Float64'			put: (CNumber named: '_Float64' size: 8 kind: CFloatKind);
	at: '_Float32x'			put: (CNumber named: '_Float32x' size: 8 kind: CFloatKind);
	at: '_Float64x'			put: (CNumber named: '_Float64x' size: self longDoubleSize kind: nil);
	at: '_Float128'			put: (CNumber named: '_Float128' size: 16 kind: nil);
	at: '__int128'			put: (CNumber named: '__int128' size: 16 kind: nil);
	at: 'unsigned __int128'		put: (CNumber named: 'unsigned __int128' size: 16 kind: nil);
	at: 'long double'		put: (CNumber named: 'long double' size: self longDoubleSize
							 kind: (self longDoubleSize = 8 ifTrue: [CFloatKind] ifFalse: [nil]))
]

CNumber longDoubleSize		{ return bn_integer(sizeof(long double)); }
CNumber listSize		{ return bn_integer(sizeof(va_list)); }

[ CNumber makeNumbers ]

"---- pointers ----"

CPointer : CType ( target )

CPointer to: aType
[
    self := self make.
    target := aType.
]

CPointer target			[ ^target ]
CPointer isPointer		[ ^true ]
CPointer size			[ ^8 ]
CPointer loadPrototype		[ ^target prototype ]

"A function that answers a const char * answers text.  A char * can be a place for text."

CPointer kind
[
    ^(target isConst and: [target resolved isPlainChar]) ifTrue: [CStringKind] ifFalse: [CPointerKind]
]

CPointer declare: d		[ ^self declare: d with: '*' ]
CPointer declareConst: d	[ ^self declare: d with: (d isEmpty ifTrue: ['*const'] ifFalse: ['*const ']) ]

CPointer declare: d with: star
[
    | inner |
    inner := star, d.
    ^target declare: ((target isArray or: [target isFunction]) ifTrue: ['(', inner, ')'] ifFalse: [inner])
]


CConst : CType ( type )		"also for volatile"

CConst to: aType
[
    aType isConst ifTrue: [^aType].
    self := self make.
    type := aType.
]

CConst resolved			[ ^type resolved ]
CConst isConst			[ ^true ]
CConst makePrototype		[ ^type prototype ]
CConst loadPrototype		[ ^type loadPrototype ]
CConst kind			[ ^type kind ]
CConst size			[ ^type size ]
CConst alignment		[ ^type alignment ]
CConst isComplete		[ ^type isComplete ]
CConst isSupported		[ ^type isSupported ]
CConst isVoid			[ ^type isVoid ]
CConst scalarsFrom: o do: b	[ ^type scalarsFrom: o do: b ]
CConst declare: d		[ ^type declareConst: d ]
CType declareConst: d		[ ^'const ', (self declare: d) ]
CConst type			[ ^type ]


CNamed : CType ( name type )	"a typedef"

CNamed named: aString type: aType
[
    self := self make.
    name := aString.
    type := aType.
]

CNamed name			[ ^name ]
CNamed type			[ ^type ]
CNamed resolved			[ ^type resolved ]
CNamed makePrototype		[ ^type prototype ]
CNamed loadPrototype		[ ^type loadPrototype ]
CNamed isConst			[ ^type isConst ]
CNamed kind			[ ^type kind ]
CNamed size			[ ^type size ]
CNamed alignment		[ ^type alignment ]
CNamed isComplete		[ ^type isComplete ]
CNamed isSupported		[ ^type isSupported ]
CNamed isVoid			[ ^type isVoid ]
CNamed scalarsFrom: o do: b	[ ^type scalarsFrom: o do: b ]
CNamed declare: d		[ ^self base: name declare: d ]
CNamed asParameter		[ | p |  p := type asParameter.  ^p == type ifTrue: [self] ifFalse: [p] ]


CArray : CType ( element count )

CArray of: aType count: anInteger	"nil: not known"
[
    self := self make.
    element := aType.
    count := anInteger.
]

CArray element			[ ^element ]
CArray count			[ ^count ]
CArray isArray			[ ^true ]
CArray kind			[ ^CArrayKind ]
CArray isComplete		[ ^count notNil ]
CArray isSupported		[ ^element isSupported ]
CArray size			[ ^count isNil ifTrue: [0] ifFalse: [element size * count] ]
CArray alignment		[ ^element alignment ]
CArray asParameter		[ ^element pointer ]
CArray makePrototype		[ ^element prototype ]		"at: gets an element"
CArray declare: d		[ ^element declare: d, '[', (count isNil ifTrue: [''] ifFalse: [count printString]), ']' ]

CArray scalarsFrom: offset do: aBlock
[
    0 to: count - 1 do: [:i | element scalarsFrom: element size * i + offset do: aBlock]
]


"---- functions ----"

CParameter : Object ( name type )

CParameter named: aString type: aType
[
    self := self new.
    name := aString.
    type := aType.
]

CParameter name			[ ^name ]
CParameter type			[ ^type ]
CParameter asString		[ ^type declare: (name isNil ifTrue: [''] ifFalse: [name]) ]


CFunctionType : CType ( result parameters isVariadic )

CFunctionType result: aType parameters: aCollection variadic: aBoolean
[
    self := self make.
    result := aType.
    parameters := aCollection.
    isVariadic := aBoolean.
]

CFunctionType result		[ ^result ]
CFunctionType parameters	[ ^parameters ]
CFunctionType types		[ ^parameters collect: [:each | each type asParameter] ]
CFunctionType isVariadic	[ ^isVariadic ]
CFunctionType isFunction	[ ^true ]
CFunctionType isComplete	[ ^false ]
CFunctionType kind		[ ^CVoidKind ]
CFunctionType size		[ ^0 ]
CFunctionType alignment		[ ^1 ]
CFunctionType asParameter	[ ^self pointer ]

CFunctionType declare: d
[
    | text |
    text := (String new: 64) writeStream.
    text nextPutAll: d; nextPut: $(.
    parameters do: [:each | text nextPutAll: each asString] separatedBy: [text nextPutAll: ', '].
    isVariadic ifTrue: [text nextPutAll: (parameters isEmpty ifTrue: ['...'] ifFalse: [', ...'])].
    (parameters isEmpty and: [isVariadic not]) ifTrue: [text nextPutAll: 'void'].
    text nextPut: $).
    ^result declare: text contents
]


"---- structures, unions and enumerations ----"

CField : Object ( name type offset shift width alignment )

CField named: aString type: aType width: bits		"bits is nil if it is not a bit field"
[
    self := self new.
    name := aString.
    type := aType.
    width := bits.
    shift := 0.
]

CField name			[ ^name ]
CField alignment		[ ^alignment ]		"from an attribute, or nil"
CField alignment: bytes		[  alignment := bytes ]
CField type			[ ^type ]
CField offset			[ ^offset ]
CField offset: bytes		[  offset := bytes ]
CField shift			[ ^shift ]
CField shift: bits		[  shift := bits ]
CField width			[ ^width ]
CField isSupported		[ ^type isSupported and: [width isNil or: [shift + width <= (type size * 8)]] ]

CField asString
[
    | text |
    text := type declare: (name isNil ifTrue: [''] ifFalse: [name]).
    width isNil ifFalse: [text := text, ' : ', width printString].
    ^alignment isNil ifTrue: [text] ifFalse: [text, ' __attribute__((aligned(', alignment printString, ')))']
]

"The data for bn_cGetter and bn_cSetter"

CField description
[
    ^OrderedCollection new
	add: type kind;
	add: type size;
	add: offset;
	add: shift;
	add: (width isNil ifTrue: [0] ifFalse: [width]);
	add: type loadPrototype;
	add: type prototype;
	asArray
]

CField getter			[ ^self getter: self description ]
CField setter			[ ^self setter: self description ]
CField getter: aVector		{ return bn_cGetter(v_aVector); }
CField setter: aVector		{ return bn_cSetter(v_aVector); }


CStructure : CType (
    keyword	"struct or union"
    tag		"or nil"
    fields	"a collection of CFields, or nil if the declaration has no fields"
    size
    alignment
    packing	"the largest alignment of a field, or nil"
    minimum	"the alignment from an attribute, or nil"
)

CStructure keyword: aString tag: aName
[
    self := self make.
    keyword := aString.
    tag := aName.
]

CStructure keyword		[ ^keyword ]
CStructure tag			[ ^tag ]
CStructure fields		[ ^fields ]
CStructure isStructure		[ ^true ]
CStructure isUnion		[ ^keyword = 'union' ]
CStructure isPacked		[ ^packing notNil ]
CStructure isComplete		[ ^fields notNil ]
CStructure isSupported		[ ^fields notNil ]
CStructure kind			[ ^CStructureKind ]
CStructure size			[ ^size isNil ifTrue: [0] ifFalse: [size] ]
CStructure alignment		[ ^alignment isNil ifTrue: [1] ifFalse: [alignment] ]
CStructure name			[ ^tag isNil ifTrue: [keyword] ifFalse: [keyword, ' ', tag] ]

"Each structure is a family of its own, so its fields can have methods."

CStructure makePrototype
[
    prototype := super makePrototype _newFamily.
    self makeMethods.
    ^prototype
]

"The messages for the fields: point x, point x: 3"

CStructure makeMethods
[
    self fieldNames do: [:name |
	| field |
	field := self fieldNamed: name.
	field isSupported
	    ifTrue:
	       [prototype _vtable methodAt: name asSymbol put: field getter; methodAt: (name, ':') asSymbol put: field setter]]
]

"The place of each field, with the rules of the C compilers for these processors."

CStructure fields: aCollection packing: maximum alignment: bytes
[
    | bits end |
    packing := maximum.
    minimum := bytes.
    alignment := minimum isNil ifTrue: [1] ifFalse: [minimum].
    bits := end := 0.
    aCollection do: [:field |
	| align unit |
	field type isComplete ifFalse: [field type isArray ifFalse: [^self error: 'the size of a field is not known: ', field asString]].
	align := field type alignment.
	maximum notNil ifTrue: [align := align min: maximum].
	field alignment notNil ifTrue: [align := align max: field alignment].
	unit := field type size * 8.
	self isUnion ifTrue: [bits := 0].
	field width isNil
	    ifTrue:  [bits := self round: bits to: align * 8.  field offset: bits // 8.  bits := bits + unit]
	    ifFalse: [bits := self bitField: field at: bits unit: unit align: align * 8].
	(field width isNil or: [field name notNil]) ifTrue: [alignment := alignment max: align].
	end := end max: bits].
    size := (self round: end to: alignment * 8) // 8.
    fields := aCollection asArray.
    prototype notNil ifTrue: [self makeMethods]
]

CStructure round: n to: unit	[ ^n + unit - 1 // unit * unit ]

CStructure bitField: field at: start unit: unit align: align
[
    | bits |
    bits := start.
    field width = 0
	ifTrue:  [bits := self round: bits to: unit.  field offset: bits // 8]
	ifFalse:
	   [(packing isNil and: [bits \\ unit + field width > unit]) ifTrue: [bits := self round: bits to: align].
	    field offset: bits // unit * (unit // 8); shift: bits \\ unit].
    ^bits + field width
]

"The fields of a structure without a name belong to the outer structure."

CStructure fieldsFrom: start do: aBlock
[
    fields do: [:field |
	field name notNil
	    ifTrue: [aBlock value: field value: field offset + start]
	    ifFalse:
	       [(field width isNil and: [field type resolved isStructure])
		    ifTrue: [field type resolved fieldsFrom: field offset + start do: aBlock]]]
]

CStructure fieldNamed: aString		"with its offset in this structure, or nil"
[
    fields isNil ifTrue: [^nil].
    self fieldsFrom: 0 do: [:field :offset |
	field name = aString ifTrue: [^offset = field offset ifTrue: [field] ifFalse: [field copy offset: offset; yourself]]].
    ^nil
]

CStructure fieldNames
[
    | names |
    names := OrderedCollection new.
    fields notNil ifTrue: [self fieldsFrom: 0 do: [:field :offset | names add: field name]].
    ^names
]

CStructure scalarsFrom: offset do: aBlock
[
    fields do: [:field |
	(field width isNil or: [field name notNil and: [field width > 0]])
	    ifTrue: [field type isComplete ifTrue: [field type scalarsFrom: offset + field offset do: aBlock]]]
]

CStructure declare: d
[
    ^self base: (tag isNil ifTrue: [self definition] ifFalse: [self name]) declare: d
]

"packed(4) is not C.  It is #pragma pack(4) for one structure, and only the parser here knows it."

CStructure definition
[
    | text |
    fields isNil ifTrue: [^self name].
    text := (String new: 64) writeStream.
    text nextPutAll: keyword.
    packing notNil ifTrue: [text nextPutAll: (packing = 1 ifTrue: [' __attribute__((packed))'] ifFalse: [' __attribute__((packed(', packing printString, ')))'])].
    minimum notNil ifTrue: [text nextPutAll: ' __attribute__((aligned('; print: minimum; nextPutAll: ')))'].
    tag notNil ifTrue: [text space; nextPutAll: tag].
    text nextPutAll: ' {'.
    fields do: [:field | text space; nextPutAll: field asString; nextPut: $;].
    text nextPutAll: ' }'.
    ^text contents
]


CEnumeration : CType ( tag members isSigned )

CEnumeration tag: aName		[ self := self make.  tag := aName ]

CEnumeration members: aCollection	"Associations from names to numbers"
[
    members := aCollection.
    isSigned := false.
    members do: [:each | each value < 0 ifTrue: [isSigned := true]].
]

CEnumeration tag		[ ^tag ]
CEnumeration members		[ ^members ]
CEnumeration isComplete		[ ^members notNil ]
CEnumeration kind		[ ^(isSigned isNil or: [isSigned]) ifTrue: [CSignedKind] ifFalse: [CUnsignedKind] ]
CEnumeration size		[ ^4 ]
CEnumeration name		[ ^tag isNil ifTrue: ['enum'] ifFalse: ['enum ', tag] ]
CEnumeration declare: d		[ ^self base: (tag isNil ifTrue: [self definition] ifFalse: [self name]) declare: d ]

CEnumeration definition
[
    | text |
    members isNil ifTrue: [^self name].
    text := (String new: 64) writeStream.
    text nextPutAll: self name; nextPutAll: ' { '.
    members do: [:each | text nextPutAll: each key; nextPutAll: ' = '; print: each value] separatedBy: [text nextPutAll: ', '].
    text nextPutAll: ' }'.
    ^text contents
]

"---- memory ----"

{
  static struct bn_memory *asMemory(oop object)	{ return (struct bn_memory *)object; }
}

CData _prototypeFor: aType
{
  oop memory= bn_memoryAt(v_self, 0, 0, bn_nil);
  if (!bn_isError(memory)) asMemory(memory)->type= v_aType;
  return memory;
}

CData _newFamily		"below the family of the receiver"
{
  ((oop *)v_self)[-1]= bn_delegated(bn_vtable(v_self));
  return v_self;
}

CData _newMemory: bytes		{ return bn_memory(v_self, (size_t)bn_integerValue(v_bytes)); }
CData _at: address		[ ^self _at: address size: 0 owner: nil ]

CData _at: address size: bytes owner: anObject
{
  if (!bn_isInteger(v_address)) return bn_fail("wrongType", "an address is an integer", bn_nil, v_address);
  return bn_memoryAt(v_self, (void *)(intptr_t)bn_integerValue(v_address), (size_t)bn_integerValue(v_bytes), v_anObject);
}

CData _type			{ return asMemory(v_self)->type ? asMemory(v_self)->type : bn_nil; }
CData _address			{ return bn_integer((int64_t)(intptr_t)asMemory(v_self)->address); }
CData _owner			{ return asMemory(v_self)->owner ? asMemory(v_self)->owner : bn_nil; }
CData _size			{ return bn_integer((int64_t)asMemory(v_self)->size); }	"in bytes, 0 if it is not known"
"The names without _ are for programs.  A field of a structure with such a name hides the message."

CData type			[ ^self _type ]
CData address			[ ^self _address ]
CData size			[ ^self _size ]
CData clone			[]
CData isCData			[ ^true ]
Object isCData			[ ^false ]

CData = other			[ ^other isCData and: [self _address = other _address] ]
CData hash			[ ^self _address hash ]

CData as: aType			[ ^self as: aType prototype size: self _size ]
CData as: aPrototype size: bytes
[
    ^aPrototype _at: self _address size: bytes owner: self
]

"Pointer arithmetic counts elements, as in C.  The first element is at: 1, as in an Array."

CData + n
[
    | bytes |
    bytes := self _elementSize * n.
    ^self _type prototype _at: self _address + bytes
	size: (self _size = 0 ifTrue: [0] ifFalse: [self _size - bytes max: 0])
	owner: (self _owner isNil ifTrue: [self] ifFalse: [self _owner])
]

CData - other			[ ^other isCData ifTrue: [self _address - other _address // self _elementSize] ifFalse: [self + other negated] ]

CData _elementSize		[ self _type assertComplete.  ^self _type size ]

CData at: index			[ ^(self checked: index) _value ]
CData at: index put: value	[ ^(self checked: index) _value: value ]
CData value			[ ^self _value ]
CData value: anObject		[ ^self _value: anObject ]

CData checked: index
[
    | bytes size |
    bytes := (size := self _elementSize) * index.
    (self _size > 0 and: [index < 1 or: [bytes > self _size]]) ifTrue: [^self errorNoSuchElement].
    ^self + (index - 1)
]

"The value of a structure or an array is this memory, not a copy."

CData _value
[
    | type |
    type := self _type.
    type assertComplete.
    (type resolved isStructure or: [type resolved isArray]) ifTrue: [^self].
    ^self _load: type kind size: type size prototype: type loadPrototype
]

CData _value: anObject
[
    | type |
    type := self _type.
    type assertComplete.
    ^self _store: type kind size: type size prototype: type prototype value: anObject
]

CData _load: kind size: size prototype: aPrototype
{
  if (!asMemory(v_self)->address) return bn_fail("wrongType", "this is not memory", bn_nil, v_self);
  return bn_cLoad((int)bn_integerValue(v_kind), (size_t)bn_integerValue(v_size), v_aPrototype, asMemory(v_self)->address);
}

CData _store: kind size: size prototype: aPrototype value: anObject
{
  if (!asMemory(v_self)->address) return bn_fail("wrongType", "this is not memory", bn_nil, v_self);
  return bn_cStore((int)bn_integerValue(v_kind), (size_t)bn_integerValue(v_size), v_aPrototype, v_anObject, asMemory(v_self)->address);
}

"Copies of the bytes"

CData asString			{ return bn_text(asMemory(v_self)->address, strlen(asMemory(v_self)->address)); }	"up to the byte 0"
CData asString: bytes		{ return bn_text(asMemory(v_self)->address, (size_t)bn_integerValue(v_bytes)); }
CData asByteArray		[ ^self asByteArray: self _size ]
CData asByteArray: bytes	{ return bn_byteArray(asMemory(v_self)->address, (size_t)bn_integerValue(v_bytes)); }

CData put: aByteArray		"a ByteArray or a String"
[
    (self _size > 0 and: [aByteArray size > self _size]) ifTrue: [^self errorNoSuchElement].
    { if (bn_isBytes(v_aByteArray))
	{
	  memcpy(asMemory(v_self)->address, ((struct bn_selector *)v_aByteArray)->elements, ((struct bn_selector *)v_aByteArray)->size);
	  return v_self;
	} }.
    ^self errorImproperStore
]

CData printOn: aStream
[
    | type |
    type := self _type.
    type isCType ifFalse: [^super printOn: aStream].
    aStream nextPutAll: type asString; nextPutAll: ' at 0x'; nextPutAll: (self _address printStringRadix: 16).
    (self _address ~= 0 and: [type resolved isStructure and: [type isComplete]]) ifTrue: [self printFieldsOn: aStream]
]

CData printFieldsOn: aStream
[
    aStream nextPutAll: ' ('.
    self _type resolved fieldNames
	do: [:name |
	    | field |
	    field := self _type resolved fieldNamed: name.
	    aStream nextPutAll: name; nextPutAll: ': '.
	    field isSupported
		ifFalse: [aStream nextPut: $?]
		ifTrue:
		   [field type resolved isPointer		"the memory at the address can be free"
			ifTrue:  [self printPointer: field on: aStream]
			ifFalse: [aStream print: (self perform: name asSymbol)]]]
	separatedBy: [aStream space].
    aStream nextPut: $)
]

CData printPointer: aField on: aStream
[
    | address |
    address := ((CNumbers at: 'unsigned long') at: self _address + aField offset) _value.
    address = 0 ifTrue: [aStream print: nil] ifFalse: [aStream nextPutAll: '0x'; nextPutAll: (address printStringRadix: 16)]
]
