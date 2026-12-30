{ import: st80 }
{ import: CType }
{ import: CConvention }
{ import: JoltFunction }

{ include <stddef.h> }

"Machine code between birnam and C.

 A CFunction is a C function with its type.  Its closure is a method with the arguments of the C
 function.  The method converts the arguments, calls the function, and converts the result."

CFunction : Object ( name type address closures )

CFunction named: aString type: aFunctionType address: anInteger
[
    self := self new.
    name := aString.
    type := aFunctionType resolved.
    address := anInteger.
    closures := Dictionary new.
]

CFunction name			[ ^name ]
CFunction type			[ ^type ]
CFunction address		[ ^address ]
CFunction printOn: aStream	[ aStream nextPutAll: (type declare: name) ]

"This also looks at the types that an incomplete structure or a long double makes impossible."

CFunction assertSupported
[
    (type result isVoid or: [type result isSupported]) ifFalse: [^self error: 'birnam cannot use the result of ', self printString].
    type types do: [:each | each isSupported ifFalse: [^self error: 'birnam cannot pass the arguments of ', self printString]].
]

CFunction accepts: count
[
    ^type isVariadic ifTrue: [count >= type parameters size] ifFalse: [count = type parameters size]
]

CFunction assertAccepts: count
[
    (self accepts: count) ifFalse: [^self error: self printString, ' got ', count printString, ' arguments']
]

"A method can have 8 parameters.  If there are more, or if their types are not known, the arguments
 come in an Array."

CFunction closure
[
    self assertSupported.
    ^(type isVariadic or: [type parameters size > 8])
	ifTrue:  [self collector]
	ifFalse: [closures at: 'method' ifAbsent: [closures at: 'method' put: (self code: type types collected: false) closure]]
]

{
  static oop callCollected(oop closure, oop self, oop arguments)
  {
    return bn.send1(bn_intern("valueWithArguments:"), ((struct bn_closure *)closure)->data, arguments);
  }
}

CFunction collector		{ return bn_collector(callCollected, v_self); }

CFunction code: types collected: aBoolean
[
    ^CCallCode for: self types: types collected: aBoolean
]

CFunction value					[ ^self valueWithArguments: #() ]
CFunction value: a				[ ^self valueWithArguments: (Array with: a) ]
CFunction value: a value: b			[ ^self valueWithArguments: (Array with: a with: b) ]
CFunction value: a value: b value: c		[ ^self valueWithArguments: (Array with: a with: b with: c) ]
CFunction value: a value: b value: c value: d	[ ^self valueWithArguments: (Array with: a with: b with: c with: d) ]

"There is one piece of machine code for each combination of argument types."

CFunction valueWithArguments: values
[
    | types key code |
    self assertAccepts: values size.
    self assertSupported.
    types := OrderedCollection withAll: type types.
    key := (String new: 16) writeStream.
    values doWithIndex: [:value :i |
	i > types size
	    ifTrue:
	       [types add: value typeForC.
		key nextPutAll: types last asString; nextPut: $,]].
    key := key contents.
    code := closures at: key ifAbsent: [closures at: key put: (self code: types collected: true) closure].
    ^self apply: code to: values
]

CFunction apply: aClosure to: anArray		{ return bn_call1(v_aClosure, v_self, v_anArray); }

"How an object goes to a C function as an argument for its ..."

_error	typeForC	[]
Object	typeForC	[ ^self error: 'birnam cannot pass this object to a C function: ', self printString ]
Integer typeForC	[ ^CNumbers at: 'long' ]
Boolean typeForC	[ ^CNumbers at: 'long' ]
Character typeForC	[ ^CNumbers at: 'long' ]
Float	typeForC	[ ^CNumbers at: 'double' ]
nil	typeForC	[ ^CVoidPointer ]
ByteArray typeForC	[ ^CVoidPointer ]
CData	typeForC	[ ^CVoidPointer ]

CVoidPointer	:= [ CVoid make pointer ]


"---- code ----"

"What a call and a callback have in common"

CCode : Object (
    type types		"a CFunctionType, and the types of all arguments"
    convention		"a CConvention"
    function		"a JoltFunction"
    image		"a JoltLocal"
    installed		"a JoltCode"
)

CCode integer: n	[ ^function integer: n ]
CCode object: o		[ ^function object: o ]
CCode add: insn		[ ^function add: insn ]
CCode place: offset	[ ^ADDI4 lhs: image address rhs: (self integer: offset) ]

CCode call: name with: arguments
[
    ^function call: (function symbol: name) with: arguments
]

CCode ifError: insn goto: aLabel
[
    self add: (BRNZ if: (ANDI4 lhs: (self call: 'bn_isError' with: (Array with: insn)) rhs: (self integer: 4294967295)) to: aLabel)
]

CCode store: insn type: aType at: place wide: aBoolean
[
    ^self call: 'bn_cStore' with: (Array
	with: (self integer: aType kind + (aBoolean ifTrue: [CWide] ifFalse: [0]))
	with: (self integer: aType size)
	with: (self object: aType prototype)
	with: insn
	with: place)
]

CCode load: name type: aType at: place
[
    ^self call: name with: (Array
	with: (self integer: aType kind)
	with: (self integer: aType size)
	with: (self object: aType loadPrototype)
	with: place)
]

CWide := [ | flag | { v_flag= bn_integer(bn_cWide); }. flag ]


CCallCode : CCode ( info arity )

CCallCode for: aCFunction types: aCollection collected: isCollected
[
    self := self new.
    type := aCFunction type.
    types := aCollection.
    convention := HostConvention calling: types fixed: type parameters size result: type result.
    function := JoltFunction new.
    arity := isCollected ifTrue: [1] ifFalse: [types size].
    self translate: aCFunction collected: isCollected.
    installed := function install.
]

CCallCode translate: aCFunction collected: isCollected
[
    | frame values result fail start |
    function parameter; parameter.				"the closure and self"
    values := OrderedCollection new.
    isCollected
	ifFalse: [types do: [:each | values add: function parameter]]
	ifTrue:
	   [result := function parameter.
	    types doWithIndex: [:each :i |
		values add: function local.
		self add: (values last set: (function load: result value offset: i - 1 * 8 + self elementsOffset)) dropped]].
    image := function localWords: (convention imageSize // 8 max: 1).
    frame := function localWords: self frameWords.
    result := function local.
    start := JoltLabel new.
    fail := JoltLabel new.
    info := self infoName: aCFunction name.
    function keep: aCFunction name.
    self add: (BRNZ if: (ANDI4 lhs: (self call: 'bn_begin' with: (Array with: frame address with: (self object: info))) rhs: (self integer: 4294967295)) to: start);
	 add: (result set: (self call: 'bn_fullStack' with: #())) dropped;
	 add: (BRA to: fail);
	 add: start.
    types doWithIndex: [:each :i |
	"The new value of the variable stays alive during the call."
	self add: (result set: (self store: (values at: i) value type: each at: (self place: (convention offsets at: i)) wide: true)) dropped;
	     ifError: result value goto: fail;
	     add: ((values at: i) set: result value) dropped].
    self add: (self call: 'bn_cClear' with: #()) dropped;
	 add: (CALLC function: (self integer: aCFunction address) image: image arguments: convention arguments stackSize: convention stackSize results: convention results);
	 add: (result set: (self load: 'bn_cResult' type: type result at: (self place: convention resultOffset))) dropped;
	 add: fail;
	 add: (self call: 'bn_cLeave' with: (Array with: frame address)) dropped;
	 add: (RETI4 lhs: result value)
]

CCallCode elementsOffset	{ return bn_integer(offsetof(struct bn_vector, elements)); }
CCallCode frameWords		{ return bn_integer((sizeof(struct bn_frame) + 7) / 8); }

CCallCode infoName: name
{
  oop answer= bn_alloc(bn_vtable(bn_import("_object")), sizeof(struct bn_methodinfo));
  *(struct bn_methodinfo *)answer= (struct bn_methodinfo){ ((struct bn_selector *)v_name)->elements, "C", "C", 0 };
  return answer;
}

"The data of the closure keeps the code alive."

CCallCode closure		[ ^self closure: installed address arity: arity ]

CCallCode closure: address arity: count
{
  oop closure= bn_closure0(0, v_self);
  ((struct bn_closure *)closure)->method= (bn_code)(intptr_t)bn_integerValue(v_address);
  ((struct bn_closure *)closure)->arity= (int)bn_integerValue(v_count);
  return closure;
}


"A C function that runs a block.  If the block answers an _error, C gets 0, and the call of the C
 function that ran the callback answers the _error."

CCallback : CCode ( block )

CCallback for: aBlock type: aFunctionType
[
    self := self new.
    type := aFunctionType resolved.
    types := type types.
    block := aBlock.
    (type isVariadic or: [aBlock arity ~= (self hasManyArguments ifTrue: [1] ifFalse: [types size])])
	ifTrue: [^self error: 'the block has a different number of parameters: ', type asString].
    convention := HostConvention calledWith: types result: type result.
    function := JoltFunction new.
    self translate.
    installed := function install.
]

"A block has at most 8 parameters.  If there are more arguments, it gets one Array with them."

CCallback hasManyArguments	[ ^types size > 8 ]

CCallback translate
[
    | values all |
    image := function localWords: (convention imageSize // 8 max: 1).
    values := function localWords: (types size max: 1).
    self add: (ACCEPT image: image parts: convention arguments).
    types doWithIndex: [:each :i |
	| place |
	place := self place: (convention offsets at: i).
	(convention indirect at: i) ifTrue: [place := INDIRI8 lhs: place].
	self add: (ASGNI8 lhs: (self load: 'bn_cLoad' type: each at: place)
			  rhs: (ADDI4 lhs: values address rhs: (self integer: i - 1 * 8))) dropped].
    all := self vector: types size at: values address.
    self hasManyArguments ifTrue: [self add: (ASGNI8 lhs: all rhs: values address) dropped.  all := self vector: 1 at: values address].
    self answer: (function send: #valueWithArguments: to: (self object: block) with: (Array with: all));
	 add: (RETC image: image parts: convention results)
]

CCallback vector: count at: place	[ ^self call: 'bn_vector' with: (Array with: (self integer: count) with: place) ]

CCallback answer: insn
[
    | result place |
    result := type result.
    place := convention resultAddress isNil
	ifTrue:  [self place: convention resultOffset]
	ifFalse: [INDIRI8 lhs: (self place: convention resultAddress)].
    self add: (self call: 'bn_cAnswer' with: (Array
	with: (self integer: result kind + (convention resultAddress isNil ifTrue: [CWide] ifFalse: [0]))
	with: (self integer: result size)
	with: (self object: result prototype)
	with: insn
	with: place)) dropped
]

"The callback as memory with a function type.  The machine code exists as long as something refers
 to this memory, and C is not something that the collector sees."

CCallback data			[ ^type prototype _at: installed address size: 0 owner: self ]

CPointer callback: aBlock	[ ^(CCallback for: aBlock type: target) data ]
CFunctionType callback: aBlock	[ ^(CCallback for: aBlock type: self) data ]
CNamed callback: aBlock		[ ^type callback: aBlock ]
CConst callback: aBlock		[ ^type callback: aBlock ]

"---- the conversion of objects for C ----"

"bn_cStore sends asC: to an object that is not simple.  The answer must be a simple one."

Object asC: aPrototype		[]

"A program can give a block to C, or store it in a structure.  Nobody knows how long C keeps the
 address, so this callback stays forever.  If a program makes many of them, it must use callback:
 and keep the answer as long as C uses it:  compare := (Lib typeNamed: 'int (*)(int *, int *)') callback: [...]"

BlockClosure asC: aPrototype
[
    | type |
    type := aPrototype _type resolved.
    (type isPointer and: [type target resolved isFunction]) ifFalse: [^self].
    ^CCallbacks add: (type callback: self)
]

CCallbacks := [ OrderedCollection new ]

"An unsigned number with 64 bits.  The bits are the same as those of a negative number."

CWordLimit := [ 1 bitShift: 64 ]

LargePositiveInteger asC: aPrototype
[
    ^(self < CWordLimit and: [aPrototype _type kind = CUnsignedKind]) ifTrue: [self - CWordLimit] ifFalse: [self]
]

"A pointer to a function"

CData asFunction
[
    self _type resolved isFunction ifFalse: [^self error: 'this is not a function: ', self printString].
    ^CFunction named: 'function' type: self _type address: self _address
]
