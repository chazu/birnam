{ import: Object }
{ import: OrderedCollection }
{ import: Dictionary }
{ import: IdentityDictionary }

{ include <string.h> }

"The flat form of a method, a block or statements at the top level: a list of integers.  An
 instruction is the number of an operation and its operands.  It works on locations, which are
 words in one part of the stack frame:

   0		the closure that runs
   1		self (in a block: not used)
   2 ...	the parameters, or one _vector with all of them if the function is variadic
   ...		the temporaries, the state vector, and the values of the expressions

 A translator makes machine code from this form.  It is small, and does not depend on the
 processor, so the system can keep it for each method."

"The operations are in kernel/flat.c: an Array of Arrays with a name and a String.  The String has
 a letter for each operand: l is a location, k the index of a literal, p a position in the code, n
 an integer, and v a number of locations with these locations after it."

FlatOperations :=
[
    | table |
    table := OrderedCollection new.
    { for (int i= 0;  bn_operations[i];  i += 2)
	bn.send1(bn_intern("add:"), v_table,
		 bn_vector(2, (oop[]){ bn_intern(bn_operations[i]), bn_text(bn_operations[i + 1], strlen(bn_operations[i + 1])) })); }.
    table asArray
]

FlatNumbers :=
[
    | numbers |
    numbers := IdentityDictionary new.
    FlatOperations doWithIndex: [:operation :index | numbers at: operation first put: index].
    numbers
]

"The flags of a block"

{ #define FLAG(NAME)	v_flag= bn_integer(bn_block##NAME) }

BlockOuter := [ | flag | { FLAG(Outer); }. flag ]	"it needs the closure around it"
BlockState := [ | flag | { FLAG(State); }. flag ]	"it needs the state vector"
BlockHome  := [ | flag | { FLAG(Home);  }. flag ]	"a return goes to this function"
BlockHomes := [ | flag | { FLAG(Homes); }. flag ]	"a return goes to the home of the block that runs"


FlatCode : Object (
    name typeName file line
    source		"the text, if this is a method"
    isLibrary		"the same function exists as C code in a library, and that is what runs"
    arity		"the number of parameters without self"
    isVariadic
    words
    literals
    tags		"for each literal without a value: its index, and the number that the encoder gave it"
    size		"the number of locations"
    stateLocation	"or nil"
    nextLocation	"the index of the next argument, in a function with ...  It starts with the value arity"
    hasHome
    machineCode		"a JoltCode, or nil"
    versions		"a FlatVersions, or nil"
    flat		"a _flat, which is the same function for the kernel"
)

FlatCode named: aString type: aType position: aPosition
[
    self := self new.
    name := aString.
    typeName := aType.
    file := aPosition file.
    line := aPosition line.
    words := OrderedCollection new.
    literals := OrderedCollection new.
    tags := OrderedCollection new.
    size := 2.
    arity := 0.
    isVariadic := hasHome := isLibrary := false.
]

FlatCode name			[ ^name ]
FlatCode typeName		[ ^typeName ]
FlatCode file			[ ^file ]
FlatCode line			[ ^line ]
FlatCode source			[ ^source ]
FlatCode source: aString	[ source := aString ]
FlatCode isLibrary		[ ^isLibrary ]
FlatCode beLibrary		[  isLibrary := true ]
FlatCode arity			[ ^arity ]
FlatCode arity: anInteger	[  arity := anInteger ]
FlatCode isVariadic		[ ^isVariadic ]
FlatCode beVariadic		[  isVariadic := true ]
FlatCode words			[ ^words ]
FlatCode literals		[ ^literals ]
FlatCode size			[ ^size ]
FlatCode stateLocation		[ ^stateLocation ]
FlatCode stateLocation: l	[  stateLocation := l ]
FlatCode nextLocation		[ ^nextLocation ]
FlatCode nextLocation: l	[  nextLocation := l ]
FlatCode machineCode		[ ^machineCode ]
FlatCode machineCode: aJoltCode	[  machineCode := aJoltCode ]
FlatCode hasHome		[ ^hasHome ]
FlatCode beHome			[  hasHome := true ]
FlatCode firstTemporary		[ ^isVariadic ifTrue: [3] ifFalse: [arity + 2] ]

FlatCode newLocation		[ size := size + 1.  ^size - 1 ]

"A literal can be any object, also one that does not delegate to Object."

FlatCode tags			[ ^tags ]
FlatCode literal: anObject	[ literals add: anObject.  ^literals size ]

FlatCode indexOfLiteral: anObject
[
    1 to: literals size do: [:index | (literals at: index) == anObject ifTrue: [^index]].
    ^self literal: anObject
]

FlatCode literalWithTag: tag
[
    tags do: [:pair | pair second = tag ifTrue: [^pair first]].
    tags add: (Array with: (self literal: tags) with: tag).	"this place is for one tag"
    ^literals size
]

"---- the function for the kernel ----"

"When all literals are there, and the machine code if there is any."

FlatCode finish
[
    | wordBytes |
    wordBytes := ByteArray new: words size * 4.
    words doWithIndex: [:word :index | wordBytes wordAt: index put: word].
    flat := self flatWords: wordBytes literals: literals asArray name: name type: typeName file: file
	integers: (OrderedCollection new
	    add: (machineCode isNil ifTrue: [0] ifFalse: [machineCode address]);
	    add: (isVariadic ifTrue: [-1] ifFalse: [arity]);
	    add: arity;
	    add: size;
	    add: (stateLocation ifNil: [0]);
	    add: (nextLocation ifNil: [0]);
	    add: (hasHome ifTrue: [1] ifFalse: [0]);
	    add: line;
	    asArray)
]

FlatCode flat			[ ^flat ]

{
  #define TEXT(OBJECT)	((struct bn_selector *)(OBJECT))
  #define N(INDEX)	((int)bn_integerValue(((struct bn_vector *)v_integers)->elements[INDEX]))
}

FlatCode flatWords: wordBytes literals: values name: aName type: aType file: aFile integers: integers
{
  return bn_flat(&(struct bn_flat){
      .code= (bn_code)(intptr_t)bn_integerValue(((struct bn_vector *)v_integers)->elements[0]),
      .owner= v_self,
      .literals= v_values,
      .words= (uint32_t *)TEXT(v_wordBytes)->elements,
      .size= TEXT(v_wordBytes)->size / 4,
      .arity= N(1), .parameters= N(2), .locations= N(3), .state= N(4), .next= N(5), .home= N(6),
      .info= { TEXT(v_aName)->elements, TEXT(v_aType)->elements, TEXT(v_aFile)->elements, N(7) } });
}

FlatCode closure		[ ^self closureFor: flat ]
FlatCode closureFor: aFlat	{ return bn_flatClosure(v_aFlat); }

"---- printing ----"

FlatCode instructionsDo: aBlock		"with the position and the description of each operation"
[
    | position |
    position := 1.
    [position <= words size]
	whileTrue:
	   [| operation |
	    operation := FlatOperations at: (words at: position).
	    aBlock value: position value: operation.
	    position := position + 1 + operation second size.
	    (operation second notEmpty and: [operation second last = $v]) ifTrue: [position := position + (words at: position - 1)]]
]

FlatCode familyNameOf: anObject	{ const char *text= bn_familyName(v_anObject);  return bn_text(text, strlen(text)); }

FlatCode printOn: aStream
[
    aStream nextPutAll: typeName; space; nextPutAll: name; nl.
    self instructionsDo: [:position :operation |
	| at |
	at := position.
	aStream print: position; tab; nextPutAll: operation first asString.
	operation second do: [:kind |
	    at := at + 1.
	    aStream space; nextPut: kind; print: (words at: at).
	    kind = $v ifTrue: [(words at: at) timesRepeat: [at := at + 1.  aStream space; nextPut: $l; print: (words at: at)]]].
	aStream nl].
    literals doWithIndex: [:literal :index | aStream nextPut: $k; print: index; tab; nextPutAll: (self familyNameOf: literal); nl].
]
