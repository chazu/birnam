{ import: Object }
{ import: OrderedCollection }
{ import: Dictionary }
{ import: IdentityDictionary }

"The flat form of a method, a block or statements at the top level: a list of integers.  An
 instruction is the number of an operation and its operands.  It works on locations, which are
 words in one part of the stack frame:

   0		the closure that runs
   1		self (in a block: not used)
   2 ...	the parameters, or one _vector with all of them if the function is variadic
   ...		the temporaries, the state vector, and the values of the expressions

 A translator makes machine code from this form.  It is small, and does not depend on the
 processor, so the system can keep it for each method."

"The kinds of operands: l is a location, k the index of a literal, p a position in the code, n an
 integer, and v a number of locations with these locations after it."

FlatOperations :=
[
    #((move		'll')		"to from"
      (literal		'lk')
      (global		'lk')		"to assoc"
      (setGlobal	'kl')
      (state		'lnn')		"to distance offset"
      (setState		'nnl')
      (slot		'llk')		"to object name"
      (setSlot		'llkl')		"to object name from"
      (send		'lklv')		"to selector receiver arguments"
      (sendIn		'lkknlv')	"to selector vtable isSuper receiver arguments"
      (same		'lll')
      (different	'lll')
      (branch		'lnpp')		"value condition label error"
      (jump		'p')
      (skip		'lp')		"to the position if the value is not an _error"
      (check		'')
      (return		'l')
      (returnHome	'l')
      (block		'lkn')		"to code flags"
      (line		'n')
      (makeState	'ln')
      (openHome		'')
      (argument		'lln')		"to vector index"
      (nextArgument	'lll')		"to vector next"
      (jolt		'k')
     )
]

FlatNumbers :=
[
    | numbers |
    numbers := IdentityDictionary new.
    FlatOperations doWithIndex: [:operation :index | numbers at: operation first put: index].
    numbers
]

"The flags of a block: it needs the closure around it, the state vector, and the home of a return."

BlockOuter := [ 1 ]
BlockState := [ 2 ]
BlockHome  := [ 4 ]	"this function is the home"
BlockHomes := [ 8 ]	"the home of the block that runs"


FlatCode : Object (
    name typeName file line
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
    isVariadic := hasHome := false.
]

FlatCode name			[ ^name ]
FlatCode typeName		[ ^typeName ]
FlatCode file			[ ^file ]
FlatCode line			[ ^line ]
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

{ include <string.h> }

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
