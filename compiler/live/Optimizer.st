{ import: FlatTranslator }
{ import: IdentityDictionary }
{ import: ByteArray }

{ include <stddef.h> }
{ include <stdio.h> }
{ include <string.h> }

"I make better machine code for functions that run often.  The sites of the interpreter say which
 methods its sends found.  I guess that this does not change:

 - A send to a method that has a flat form becomes a copy of that method, and the same for a block
   that is in the list.  A guard compares the family of the receiver.
 - Arithmetic of small integers works with numbers in the frame.  A number becomes an object only when
   something needs an object.

 If a guard fails, the code leaves: the interpreter gets the state that it would have at this
 operation, and continues.  If a method changes, the version of the code is not valid any more: see
 kernel/bn.h.

 The steps: make one list of instructions, find the locations that are still necessary at each
 instruction, find the locations with numbers, and write the code.  The last two steps walk over the
 list in the same way (isEmitting is false or true)."

{
  static struct bn_selector *bytesOf(oop object)	{ return (struct bn_selector *)object; }
  static struct bn_flat *asFlat(oop object)		{ return (struct bn_flat *)object; }
}


"---- sets of locations ----"

ByteArray hasLocation: n	{ return bn_boolean(bytesOf(v_self)->elements[bn_integerValue(v_n)]); }
ByteArray addLocation: n	{ bytesOf(v_self)->elements[bn_integerValue(v_n)]= 1; }
ByteArray removeLocation: n	{ bytesOf(v_self)->elements[bn_integerValue(v_n)]= 0; }
ByteArray copyLocations		{ return bn_byteArray(bytesOf(v_self)->elements, bytesOf(v_self)->size); }

ByteArray addLocations: other	"answers true if there are new ones"
{
  char *to= bytesOf(v_self)->elements, *from= bytesOf(v_other)->elements;
  int isNew= 0;
  for (size_t i= 0;  i < bytesOf(v_self)->size;  ++i)
    if (from[i] && !to[i]) to[i]= 1, isNew= 1;
  return bn_boolean(isNew);
}


"---- what is known about the value of a location ----"

"An OptObject: the frame has the object, and all locations with the same OptObject have the same one.
 It can have a known family.  OptBoxed: the frame has the object.  OptNumber: only the number is there.  OptBoth: the two are there.  An
 OptConstant: the object is known, and it can be nowhere in the frame.  OptUnloaded: only for a variable
 that blocks share.  The state vector has the value, and its location in the frame does not."

OptBoxed	:= [ 0 ]
OptNumber	:= [ 1 ]
OptBoth	:= [ 2 ]
OptUnloaded	:= [ 3 ]

OptConstant : Object ( value isNumber )

OptConstant value: anObject	[ self := self new.  value := anObject.  isNumber := self isInteger: anObject ]
OptConstant isInteger: anObject	{ return bn_boolean(bn_vtable(v_anObject) == bn_vtable(bn_integer(0))); }
OptConstant value		[ ^value ]
OptConstant isConstant		[ ^true ]
OptConstant isKnownNumber	[ ^isNumber ]
OptConstant isBoxed		[ ^false ]
OptConstant family		[ ^nil ]
SmallInteger isConstant		[ ^false ]
SmallInteger isKnownNumber	[ ^self = 1 or: [self = 2] ]
SmallInteger isBoxed		[ ^self = 0 ]
SmallInteger family		[ ^nil ]

OptObject : Object (
    family		"a _vtable, or nil"
    maker		"the OptInstruction that made the object, or nil"
)

OptObject family: aVtable	[ self := self new.  family := aVtable ]
OptObject maker			[ ^maker ]
OptObject maker: anInstruction	[ maker := anInstruction ]
SmallInteger maker		[ ^nil ]
OptConstant maker		[ ^nil ]
OptObject family		[ ^family ]
OptObject isConstant		[ ^false ]
OptObject isKnownNumber		[ ^false ]
OptObject isBoxed		[ ^true ]


"---- functions in the list ----"

OptScope : Object (
    code		"a FlatCode"
    base		"its first location"
    parent		"the OptScope that calls it, or nil"
    creator		"for a block: the OptScope that made it"
    start resume	"the positions of the send and of the operation after it, in the parent"
    result		"the location for the answer"
    callLine		"the line of the send"
    line		"the current line"
    labels		"Dictionary from positions to OptLabels"
    end			"the OptLabel after the function"
    hasFrame		"an error or a call in it needs a struct bn_frame"
    depth
    variables		"guesses for the state vector: Dictionary from offsets"
    firstVariable	"the location of the first variable of the state vector, or nil"
)

"What I think that a location or a variable has.  It is only a guess, and guards test it."

OptGuess : Object (
    family		"a _vtable, or nil"
    block		"the Array of a _flat, the OptScope that makes the block, its flags, and the OptInstruction, or nil"
)

OptGuess family: aVtable	[ self := self new.  family := aVtable ]
OptGuess block: anArray		[ self := self new.  block := anArray ]
OptGuess family			[ ^family ]
OptGuess block			[ ^block ]

OptScope code: aCode base: aBase parent: aScope
[
    self := self new.
    code := aCode.
    base := aBase.
    parent := aScope.
    line := code line.
    labels := Dictionary new.
    variables := Dictionary new.
    hasFrame := false.
    depth := parent isNil ifTrue: [0] ifFalse: [parent depth + 1].
    result := 0
]

OptScope start: s resume: r result: l	[ start := s.  resume := r.  result := l.  callLine := parent line ]
OptScope code		[ ^code ]
OptScope base		[ ^base ]
OptScope parent		[ ^parent ]
OptScope creator	[ ^creator ]
OptScope creator: aScope	[ creator := aScope ]
OptScope resume		[ ^resume ]
OptScope result		[ ^result ]
OptScope callLine	[ ^callLine ]
OptScope line		[ ^line ]
OptScope line: n	[ line := n ]
OptScope labels		[ ^labels ]
OptScope variables	[ ^variables ]
OptScope firstVariable		[ ^firstVariable ]
OptScope firstVariable: l	[ firstVariable := l ]
OptScope stateLocation		[ ^base + code stateLocation ]
OptScope end		[ ^end ]
OptScope end: aLabel	[ end := aLabel ]
OptScope depth		[ ^depth ]
OptScope hasFrame	[ ^hasFrame ]

OptScope needFrame	[ parent notNil ifTrue: [hasFrame := true.  parent needFrame] ]

"The scope that has the home of my returns, or nil if it is not in the list."

OptScope homeScope	[ ^creator notNil ifTrue: [creator creator isNil ifTrue: [creator] ifFalse: [creator homeScope]] ]

"The scope that made the state vector at this distance, or nil"

OptScope scopeAt: distance
[
    distance = 0 ifTrue: [^self].
    ^creator notNil ifTrue: [creator scopeAt: distance - 1]
]

OptScope contains: aCode
[
    ^code == aCode or: [parent notNil and: [parent contains: aCode]]
]


"---- instructions ----"

OptInstruction : Object (
    scope position	"where the interpreter continues if this instruction leaves"
    next		"the position of the next operation"
    line
    live		"the locations that are necessary before it"
    objects		"the OptObjects that start here: Dictionary from locations to them, or nil"
)

OptInstruction in: aScope at: aPosition next: aNumber
[
    self := self new.
    scope := aScope.
    position := aPosition.
    next := aNumber.
    line := scope line
]

OptInstruction scope		[ ^scope ]
OptInstruction position		[ ^position ]
OptInstruction next		[ ^next ]
OptInstruction line		[ ^line ]
OptInstruction live		[ ^live ]
OptInstruction reads		[ ^#() ]
OptInstruction writes		[ ^#() ]
OptInstruction isLabel		[ ^false ]
OptInstruction isBranchOn: l	[ ^false ]
OptInstruction isReturn		[ ^false ]
OptInstruction needsFrame	[ ^false ]

"There is one for each location and family, so that the states come to an end."

OptInstruction objectAt: l family: aVtable
[
    | object |
    objects isNil ifTrue: [objects := Dictionary new].
    object := objects at: l ifAbsent: [nil].
    (object notNil and: [object family == aVtable]) ifFalse: [objects at: l put: (object := (OptObject family: aVtable) maker: self; yourself)].
    ^object
]

OptInstruction flow: aSet	[ ^aSet ]		"the locations that are necessary after it"

"The set is that after the instruction.  Answers the one before it."

OptInstruction findLive: aSet
[
    | set |
    set := self flow: aSet.
    self writes do: [:l | set removeLocation: l].
    self reads do: [:l | set addLocation: l].
    live := set copyLocations.
    ^set
]


"A place that jumps go to"

OptLabel : OptInstruction (
    label		"a JoltLabel"
    states		"what is known about each location"
    wanted		"in a loop: the locations that must be numbers at the start"
    pinned		"and the ones that cannot be"
    loaded unloaded	"the same for variables that must be in the frame"
    dirty		"the variables whose value in the state vector can be old"
    isPassed		"the walk was here, so a jump to this place is the end of a loop"
)

OptLabel initialize		[ super initialize.  label := JoltLabel new ]
OptLabel isLabel		[ ^true ]
OptLabel label			[ ^label ]
OptLabel states			[ ^states ]
OptLabel states: anArray	[ states := anArray ]
OptLabel dirty			[ ^dirty ]
OptLabel dirty: aSet		[ dirty := aSet ]
OptLabel loaded			[ ^loaded ]
OptLabel unloaded		[ ^unloaded ]
OptLabel isPassed		[ ^isPassed ]
OptLabel isPassed: aBoolean	[ isPassed := aBoolean ]
OptLabel live			[ ^live ]
OptLabel live: aSet		[ live := aSet ]
OptLabel wanted			[ ^wanted ]
OptLabel pinned			[ ^pinned ]
OptLabel count: n
[
    live := ByteArray new: n.
    wanted := ByteArray new: n.
    pinned := ByteArray new: n.
    loaded := ByteArray new: n.
    unloaded := ByteArray new: n
]

OptLabel findLive: aSet in: anOptimizer
[
    (live addLocations: aSet) ifTrue: [anOptimizer beChanged].
    ^live copyLocations
]

OptInstruction findLive: aSet in: anOptimizer	[ ^self findLive: aSet ]
OptLabel run: opt		[ opt arriveAt: self ]


"An operation of the flat code that has no better form"

OptFlat : OptInstruction ( name reads writes )

OptFlat name: aSymbol reads: r writes: w	[ name := aSymbol.  reads := r.  writes := w ]
OptFlat reads			[ ^reads ]
OptFlat writes			[ ^writes ]
OptFlat isReturn		[ ^name == #returnHome ]
OptFlat canRunOtherCode		[ ^#(send sendIn slot setSlot jolt returnHome) includes: name ]
OptFlat needsFrame		[ ^self canRunOtherCode ]
OptFlat flow: aSet		[ ^name == #returnHome ifTrue: [ByteArray new: aSet size] ifFalse: [aSet] ]

OptFlat run: opt
[
    name == #check ifTrue: [^opt checkRequest: self].
    name == #jolt
	ifTrue:  [reads do: [:l | opt store: l]]
	ifFalse: [reads do: [:l | opt box: l]].
    self canRunOtherCode ifTrue: [opt writeBack].
    writes do: [:l |				"the code can read what it wrote"
	(reads includes: l) ifTrue: [opt store: l].
	opt state: l put: OptBoxed].
    opt isEmitting ifTrue: [opt flat: self name: name].
    self canRunOtherCode ifTrue: [opt forget].
    writes do: [:l | opt newObject: l].
    name == #returnHome ifTrue: [^opt beUnreachable].
    (name == #openHome) ifTrue: [^opt checkStart: self].
    self canRunOtherCode ifTrue: [opt checkVersion: self]
]


OptLine : OptInstruction ()

OptLine run: opt		[ (opt isEmitting and: [scope parent isNil or: [scope hasFrame]]) ifTrue: [opt flat: self name: #line] ]


OptLiteral : OptInstruction ( to value )

OptLiteral to: l value: anObject	[ to := l.  value := OptConstant value: anObject ]
OptLiteral writes		[ ^Array with: to ]
OptLiteral run: opt		[ opt state: to put: value ]


OptMove : OptInstruction ( to from )

OptMove to: a from: b		[ to := a.  from := b ]
OptMove reads			[ ^Array with: from ]
OptMove writes			[ ^Array with: to ]
OptMove run: opt		[ opt move: from to: to ]


"The locations of a function that starts"

OptEnter : OptInstruction ( inner )

OptEnter inner: aScope		[ inner := aScope ]

OptEnter writes
[
    | all |
    all := OrderedCollection new.
    inner code size timesRepeat: [all add: inner base + all size].
    ^all
]

OptEnter run: opt
[
    | constant |
    constant := OptConstant value: nil.
    self writes do: [:l | opt state: l put: constant].
    (opt isEmitting and: [inner hasFrame]) ifTrue: [opt openFrame: inner]
]


OptLeave : OptInstruction ( inner )

OptLeave inner: aScope		[ inner := aScope ]
OptLeave run: opt		[ inner firstVariable notNil ifTrue: [opt endVariablesOf: inner].  (opt isEmitting and: [inner hasFrame]) ifTrue: [opt closeFrame: inner] ]


"The variables of a new state vector"

OptVariables : OptInstruction ( first size )

OptVariables first: l size: n	[ first := l.  size := n ]
OptVariables run: opt
[
    | constant |
    constant := OptConstant value: nil.
    0 to: size - 1 do: [:i | opt state: first + i put: constant; dirty: first + i is: false]
]


OptVariable : OptInstruction ( location variable reads )

OptVariable location: l variable: v reads: r	[ location := l.  variable := v.  reads := r ]
OptVariable reads		[ ^reads ]


OptGetVariable : OptVariable ()

OptGetVariable writes		[ ^Array with: location ]
OptGetVariable run: opt		[ opt load: variable; move: variable to: location ]


OptSetVariable : OptVariable ()

OptSetVariable run: opt		[ opt move: location to: variable; dirty: variable is: true ]


OptJump : OptInstruction ( target )

OptJump target: aLabel		[ target := aLabel ]
OptJump flow: aSet		[ ^target live copyLocations ]
OptJump run: opt		[ opt jumpTo: target ]


OptReturn : OptInstruction ( from )

OptReturn from: l		[ from := l ]
OptReturn isReturn		[ ^true ]
OptReturn reads			[ ^Array with: from ]
OptReturn flow: aSet		[ ^ByteArray new: aSet size ]
OptReturn run: opt		[ opt return: from ]


"A return from a block in the list, whose home is not in the list"

OptReturnHome : OptInstruction ( from )

OptReturnHome from: l		[ from := l ]
OptReturnHome needsFrame	[ ^true ]
OptReturnHome reads		[ ^Array with: from with: scope base ]
OptReturnHome writes		[ ^Array with: scope result ]
OptReturnHome run: opt		[ opt box: from; writeBack.  opt returnHome: from in: scope ]


OptSkip : OptInstruction ( location target )

OptSkip location: l target: aLabel	[ location := l.  target := aLabel ]
OptSkip reads			[ ^Array with: location ]
OptSkip flow: aSet		[ aSet addLocations: target live.  ^aSet ]
OptSkip run: opt		[ opt skipIfNoError: location to: target ]


OptBranch : OptInstruction ( location condition target error )

OptBranch location: l condition: c target: t error: e	[ location := l.  condition := c.  target := t.  error := e ]
OptBranch reads			[ ^Array with: location ]
OptBranch condition		[ ^condition ]
OptBranch target		[ ^target ]
OptBranch flow: aSet		[ aSet addLocations: target live.  aSet addLocations: error live.  ^aSet ]
OptBranch isBranchOn: l		[ ^location = l ]
OptBranch run: opt		[ opt branch: location if: condition to: target error: error ]


"The receiver of the send at position must have this family."

OptGuard : OptInstruction ( location vtable )

OptGuard location: l vtable: aVtable	[ location := l.  vtable := aVtable ]
OptGuard reads			[ ^Array with: location ]
OptGuard run: opt		[ opt guard: location vtable: vtable for: self ]


"The location must have the block that the scope made."

OptBlockGuard : OptInstruction ( location block )

OptBlockGuard location: l block: anArray	[ location := l.  block := anArray ]
OptBlockGuard reads
[
    | all flags |
    all := OrderedCollection new.
    all add: location.
    flags := block third.
    (flags bitAnd: BlockState) = 0 ifFalse: [all add: block second stateLocation].
    (flags bitAnd: BlockOuter) = 0 ifFalse: [all add: block second base].
    ^all
]
OptBlockGuard run: opt		[ opt guard: location block: block for: self ]


"Slots with a known place"

OptSlot : OptInstruction ( to object offset )

OptSlot to: t object: o offset: n	[ to := t.  object := o.  offset := n ]
OptSlot reads			[ ^Array with: object ]
OptSlot writes			[ ^Array with: to ]
OptSlot run: opt		[ opt slot: object offset: offset to: to ]


OptSetSlot : OptSlot ( from )

OptSetSlot from: l		[ from := l ]
OptSetSlot reads		[ ^Array with: object with: from ]
OptSetSlot run: opt		[ opt setSlot: object offset: offset from: from to: to ]


"Arithmetic"

OptInteger : OptInstruction ( operator to left right )

OptInteger operator: aSymbol to: t left: l right: r	[ operator := aSymbol.  to := t.  left := l.  right := r ]
OptInteger reads		[ ^Array with: left with: right ]
OptInteger writes		[ ^Array with: to ]
OptInteger run: opt		[ opt integer: operator left: left right: right to: to for: self ]


"A comparison.  Its answer can go directly to a branch."

OptTest : OptInteger ()

OptTest run: opt		[ opt test: operator left: left right: right to: to for: self ]


"Elements of an Array"

OptSize : OptInstruction ( to vector )

OptSize to: t vector: v		[ to := t.  vector := v ]
OptSize reads			[ ^Array with: vector ]
OptSize writes			[ ^Array with: to ]
OptSize run: opt		[ opt sizeOf: vector to: to ]


OptElement : OptSize ( subscript )

OptElement subscript: l		[ subscript := l ]
OptElement reads		[ ^Array with: vector with: subscript ]
OptElement run: opt		[ opt element: subscript of: vector to: to for: self ]


OptSetElement : OptElement ( from )

OptSetElement from: l		[ from := l ]
OptSetElement reads		[ ^Array with: vector with: subscript with: from ]
OptSetElement run: opt		[ opt setElement: subscript of: vector from: from to: to for: self ]


"---- the optimizer ----"

"The names of the methods of the library that I know"

OptOperators :=
[
    | table |
    table := Dictionary new.
    #('+' '-' '*' '//' '\\\\' 'bitAnd:' 'bitOr:' 'bitXor:' 'bitShift:') do: [:name | table at: 'SmallInteger ', name put: OptInteger].
    #('<' '<=' '=' '~=' '>=' '>') do: [:name | table at: 'SmallInteger ', name put: OptTest].
    table
]

OptSelectors := [ #(+ - * // \\ < <= = ~= >= > bitAnd: bitOr: bitXor: bitShift:) ]

"The flat form of the methods in the libraries that have no C code.  The compiler is a block, because it
 needs this file."

OptLibrary := [ nil ]

FlatLibrary : Object (
    codes		"Dictionary from the address of the C function to a FlatCode, or false"
    compiler		"answers a FlatCode for a source text, a file and a line"
)

FlatLibrary compiler: aBlock	[ self := self new.  codes := Dictionary new.  compiler := aBlock ]
FlatLibrary _forImage		[ codes := Dictionary new ]

FlatLibrary codeFor: aClosure		"or nil"
[
    | description code |
    description := self describe: aClosure.
    description == nil ifTrue: [^nil].
    code := codes at: description first ifAbsent: [nil].
    code isNil
	ifTrue:
	   [code := compiler value: description second value: description third value: description fourth.
	    code == nil ifTrue: [code := false].
	    codes at: description first put: code].
    ^code == false ifFalse: [code]
]

"the address of the function, its source, and the file and the line where that begins"

FlatLibrary describe: aClosure
{
  const struct bn_function *function= bn_functionFor(((struct bn_closure *)v_aClosure)->method);
  if (!function || !function->source || strlen(function->source) > 1000) return bn_nil;
  return bn_vector(4, (oop[]){ bn_integer((int64_t)(intptr_t)function->code), bn_text(function->source, strlen(function->source)),
			       bn_text(function->info->file, strlen(function->info->file)), bn_integer(function->info->line) });
}

"The limits for copies of other functions, in words of flat code"

OptMaximumCopy	:= [ 80 ]
OptMaximumBlock	:= [ 200 ]
OptMaximumSum	:= [ 600 ]
OptMaximumDepth	:= [ 6 ]

FlatOptimizer : FlatTranslator (
    root		"the OptScope of the function"
    first		"the position of the loop, or 0 for the complete function"
    scope		"the current one"
    instructions
    count		"the number of locations"
    sum			"of the words"
    guesses		"Dictionary from locations to OptGuesses"
    selectors		"the ones that must not change"
    version		"a struct bn_version"
    states		"of the locations at the current instruction, or nil if nothing leads here"
    dirty		"the variables whose value in the state vector is old"
    places		"for each variable: the Array of its location, the OptScope and the offset"
    isVariable		"the set of their locations"
    index		"of the current instruction"
    isEmitting isChanged isAgain
    edges		"moves between states for some jumps, which are at the end of the code"
    exits		"the code that leaves, which is behind them"
    outerWords innerWords numbers frames activeParameter homeParameter
)

FlatOptimizer translate: aFlatCode from: aPosition
[
    self := self new.
    code := aFlatCode.
    first := aPosition.
    selectors := OrderedCollection new.
    instructions := OrderedCollection new.
    guesses := Dictionary new.
    places := OrderedCollection new.
    root := OptScope code: code base: 0 parent: nil.
    count := code size.
    sum := code words size.
    self expand: root.
    isVariable := ByteArray new: count.
    places do: [:each | isVariable addLocation: each first].
    self findFrames; findLive; findNumbers; emit.
    ^self
]

FlatOptimizer version		[ ^version ]
FlatOptimizer selectors		[ ^selectors ]
FlatOptimizer isEmitting	[ ^isEmitting ]
FlatOptimizer beChanged		[ isChanged := true ]
FlatOptimizer beUnreachable	[ states := nil ]


"---- step 1: the list ----"

FlatOptimizer expand: aScope
[
    | words base |
    words := aScope code words.
    base := aScope base.
    (aScope == root and: [first ~= 0]) ifTrue: [aScope labels at: first put: (OptLabel in: aScope at: first next: first)].
    aScope code instructionsDo: [:start :operation |
	operation second doWithIndex: [:kind :i |
	    kind = $p ifTrue:
	       [| at |
		at := words at: start + i.
		aScope labels at: at ifAbsent: [aScope labels at: at put: (OptLabel in: aScope at: at next: at)]]]].
    aScope code instructionsDo: [:start :operation |
	| kinds end |
	self mark: start in: aScope.
	kinds := operation second.
	end := start + kinds size + 1.
	(kinds notEmpty and: [kinds last = $v]) ifTrue: [end := end + (words at: end - 1)].
	scope := aScope.
	code := scope code.
	position := start + 1.
	self perform: (OptMessages at: (words at: start)) with: start with: end].
    self mark: words size + 1 in: aScope
]

FlatOptimizer mark: place in: aScope		"the start of the function, or a place that jumps go to"
[
    | label |
    label := aScope labels at: place ifAbsent: [nil].
    label notNil ifTrue: [instructions add: label]
]

FlatOptimizer make: aType at: start next: end	[ ^instructions add: (aType in: scope at: start next: end) ]

FlatOptimizer nextLocation	[ ^self next + scope base ]
FlatOptimizer nextTarget	[ ^scope labels at: self next ]
FlatOptimizer closureLocation	[ ^scope base ]
FlatOptimizer stateLocation	[ ^scope base + code stateLocation ]

FlatOptimizer guessAt: l	[ ^guesses at: l ifAbsent: [nil] ]
FlatOptimizer guess: l is: aGuess
[
    aGuess isNil ifTrue: [guesses removeKey: l ifAbsent: [nil]] ifFalse: [guesses at: l put: aGuess]
]

FlatOptimizer integerGuess	[ ^OptGuess family: self integerVtable ]

FlatOptimizer isRefused: start	[ ^self isRefused: start in: scope code flat ]
FlatOptimizer isRefused: start in: aFlat	{ return bn_boolean(asFlat(v_aFlat)->refused && asFlat(v_aFlat)->refused[bn_integerValue(v_start) - 1]); }

OptMessages := [ FlatOperations collect: [:operation | ('e_', operation first asString, ':with:') asSymbol] ]

FlatOptimizer make: name at: start next: end reads: reads writes: writes
[
    writes do: [:l | self guess: l is: nil].
    ^(self make: OptFlat at: start next: end) name: name reads: reads writes: writes; yourself
]

FlatOptimizer e_literal: start with: end
[
    | to value |
    to := self nextLocation.
    value := self nextLiteral.
    self guess: to is: ((self isInteger: value) ifTrue: [self integerGuess]).
    (self make: OptLiteral at: start next: end) to: to value: value
]

FlatOptimizer e_move: start with: end
[
    | to |
    to := self nextLocation.
    self moveTo: to from: self nextLocation at: start next: end
]

FlatOptimizer moveTo: to from: from at: start next: end
[
    self guess: to is: (self guessAt: from).
    (self make: OptMove at: start next: end) to: to from: from
]

FlatOptimizer e_line: start with: end
[
    scope line: self next.
    self make: OptLine at: start next: end
]

FlatOptimizer e_global: start with: end		[ self make: #global at: start next: end reads: #() writes: (Array with: self nextLocation) ]
FlatOptimizer e_setGlobal: start with: end	[ self next.  self make: #setGlobal at: start next: end reads: (Array with: self nextLocation) writes: #() ]
FlatOptimizer e_makeState: start with: end
[
    | size |
    self make: #makeState at: start next: end reads: #() writes: (Array with: self nextLocation).
    size := self next.
    (self make: OptVariables at: end next: end) first: count size: size.
    scope firstVariable: count.
    0 to: size - 1 do: [:i | places add: (Array with: count + i with: scope with: i)].
    count := count + size
]
FlatOptimizer e_openHome: start with: end	[ self make: #openHome at: start next: end reads: #() writes: #() ]
FlatOptimizer e_check: start with: end		[ self make: #check at: start next: end reads: #() writes: #() ]

FlatOptimizer placeOfState: distance		[ ^distance = 0 ifTrue: [self stateLocation] ifFalse: [self closureLocation] ]

FlatOptimizer e_state: start with: end
[
    | to distance place from |
    to := self nextLocation.
    distance := self next.
    place := self next.
    from := scope scopeAt: distance.
    from isNil ifTrue: [^self make: #state at: start next: end reads: (Array with: (self placeOfState: distance)) writes: (Array with: to)].
    (self make: OptGetVariable at: start next: end)
	location: to variable: from firstVariable + place reads: (Array with: (self placeOfState: distance) with: from stateLocation).
    [self guess: to is: (from variables at: place ifAbsent: [nil])] value
]

FlatOptimizer e_setState: start with: end
[
    | distance place from into guess |
    distance := self next.
    place := self next.
    from := self nextLocation.
    into := scope scopeAt: distance.
    into isNil ifTrue: [^self make: #setState at: start next: end reads: (Array with: (self placeOfState: distance) with: from) writes: #()].
    (self make: OptSetVariable at: start next: end)
	location: from variable: into firstVariable + place reads: ((Array with: (self placeOfState: distance) with: into stateLocation), (Array with: from)).
    guess := self guessAt: from.
    guess isNil ifTrue: [into variables removeKey: place ifAbsent: [nil]] ifFalse: [into variables at: place put: guess]
]

FlatOptimizer e_argument: start with: end
[
    | to |
    to := self nextLocation.
    self make: #argument at: start next: end reads: (Array with: self nextLocation) writes: (Array with: to)
]

FlatOptimizer e_nextArgument: start with: end
[
    | to vector next |
    to := self nextLocation.
    vector := self nextLocation.
    next := self nextLocation.
    self make: #nextArgument at: start next: end reads: (Array with: vector with: next) writes: (Array with: to with: next)
]

FlatOptimizer e_jolt: start with: end
[
    | all |
    all := OrderedCollection new.
    scope code size timesRepeat: [all add: scope base + all size].
    self make: #jolt at: start next: end reads: all writes: all
]

FlatOptimizer e_block: start with: end
[
    | to block flags reads |
    to := self nextLocation.
    block := self nextLiteral.
    flags := self next.
    reads := OrderedCollection new.
    (flags bitAnd: BlockOuter + BlockHomes) = 0 ifFalse: [reads add: self closureLocation].
    (flags bitAnd: BlockState) = 0 ifFalse: [reads add: self stateLocation].
    reads := self make: #block at: start next: end reads: reads writes: (Array with: to).
    self guess: to is: (OptGuess block: (Array with: block with: scope with: flags with: reads))
]

FlatOptimizer e_jump: start with: end		[ (self make: OptJump at: start next: end) target: self nextTarget ]

FlatOptimizer e_skip: start with: end
[
    | location |
    location := self nextLocation.
    (self make: OptSkip at: start next: end) location: location target: self nextTarget
]

FlatOptimizer e_branch: start with: end
[
    | location condition target |
    location := self nextLocation.
    condition := self next = 1.
    target := self nextTarget.
    (self make: OptBranch at: start next: end) location: location condition: condition target: target error: self nextTarget
]

FlatOptimizer e_return: start with: end
[
    | from |
    from := self nextLocation.
    scope parent isNil ifTrue: [^(self make: OptReturn at: start next: end) from: from].
    self moveTo: scope result from: from at: start next: end.
    (self make: OptJump at: start next: end) target: scope end
]

"If the home of a block is the complete function, its return is a normal return."

FlatOptimizer e_returnHome: start with: end
[
    | from |
    from := self nextLocation.
    scope parent isNil ifTrue: [^self make: #returnHome at: start next: end reads: (Array with: from with: scope base) writes: #()].
    (scope homeScope == root and: [root code hasHome]) ifTrue: [^(self make: OptReturn at: start next: end) from: from].
    (self make: OptReturnHome at: start next: end) from: from.
    (self make: OptJump at: start next: end) target: scope end
]

FlatOptimizer e_same: start with: end		[ self compare: #same at: start next: end ]
FlatOptimizer e_different: start with: end	[ self compare: #different at: start next: end ]

FlatOptimizer compare: name at: start next: end
[
    | to left |
    to := self nextLocation.
    left := self nextLocation.
    self guess: to is: nil.
    (self make: OptTest at: start next: end) operator: name to: to left: left right: self nextLocation
]

"---- what the interpreter found ----"

"The family of the receiver if there was only one or two, or nil"

FlatOptimizer siteFamilyAt: start in: aFlat
{
  struct bn_site *site= asFlat(v_aFlat)->sites ? asFlat(v_aFlat)->sites + bn_integerValue(v_start) : 0;
  if (!site || !site->entry || !site->entry->vtable || site->changes > 1) return bn_nil;
  return site->entry->vtable;
}

"The family that had the slot, or nil"

FlatOptimizer placeFamilyAt: start in: aFlat
{
  struct bn_site *site= asFlat(v_aFlat)->sites ? asFlat(v_aFlat)->sites + bn_integerValue(v_start) : 0;
  struct bn_place *place= site ? (struct bn_place *)site->entry : 0;
  return place && place->vtable ? place->vtable : bn_nil;
}

FlatOptimizer nameOf: aClosure			"for a function of a library: its name, or else nil"
{
  const struct bn_function *function= bn_functionFor(((struct bn_closure *)v_aClosure)->method);
  return function ? bn_text(function->name, strlen(function->name)) : bn_nil;
}

FlatOptimizer codeOf: aClosure			"the FlatCode, or nil"
{
  oop data= ((struct bn_closure *)v_aClosure)->data;
  return data && bn_isKindOf(data, bn_vtable(bn_import("_flat"))) ? asFlat(data)->owner : bn_nil;
}

FlatOptimizer ownerOf: aFlat			{ return asFlat(v_aFlat)->owner; }
FlatOptimizer isInteger: anObject		{ return bn_boolean(bn_isInteger(v_anObject)); }
FlatOptimizer integerVtable			{ return bn_vtable(bn_integer(0)); }

FlatOptimizer assume: selector			[ (selectors includes: selector) ifFalse: [selectors add: selector] ]

"The family of the object at a location for the operation at start, or nil"

FlatOptimizer familyAt: l for: start site: aFamily
[
    | guess |
    (self isRefused: start) ifTrue: [^nil].
    guess := self guessAt: l.
    ^(guess notNil and: [(guess family == nil) not]) ifTrue: [guess family] ifFalse: [aFamily]
]

"---- slots ----"

FlatOptimizer e_slot: start with: end
[
    | to object name family offset |
    to := self nextLocation.
    object := self nextLocation.
    name := self nextLiteral.
    family := self familyAt: object for: start site: (self placeFamilyAt: start in: code flat).
    offset := self offsetOf: name in: family.
    offset isNil
	ifTrue:  [self make: #slot at: start next: end reads: (Array with: object) writes: (Array with: to)]
	ifFalse:
	   [self guard: object has: family at: start next: end.
	    (self make: OptSlot at: start next: end) to: to object: object offset: offset].
    self guess: to is: nil
]

FlatOptimizer e_setSlot: start with: end
[
    | to object name from family offset |
    to := self nextLocation.
    object := self nextLocation.
    name := self nextLiteral.
    from := self nextLocation.
    family := self familyAt: object for: start site: (self placeFamilyAt: start in: code flat).
    offset := self offsetOf: name in: family.
    offset isNil
	ifTrue:  [self make: #setSlot at: start next: end reads: (Array with: object with: from) writes: (Array with: to)]
	ifFalse:
	   [self guard: object has: family at: start next: end.
	    (self make: OptSetSlot at: start next: end) to: to object: object offset: offset; from: from].
    self guess: to is: (self guessAt: from)
]

FlatOptimizer offsetOf: name in: aVtable
[
    | offset |
    aVtable == nil ifTrue: [^nil].
    offset := self slotOffset: name in: aVtable.
    offset < 0 ifTrue: [^nil].
    self assume: #_slotAt:; assume: #_slotAt:put:.
    ^offset
]

FlatOptimizer slotOffset: name in: aVtable	{ return bn_integer(bn_slotOffset(v_aVtable, v_name)); }

FlatOptimizer guard: l has: family at: start next: end
[
    (self make: OptGuard at: start next: end) location: l vtable: family.
    self guess: l is: (OptGuess family: family)
]

"---- sends ----"

FlatOptimizer e_sendIn: start with: end
[
    | to receiver reads |
    to := self nextLocation.
    self next; next; next.
    receiver := self nextLocation.
    reads := self collect: self next with: [self nextLocation].
    reads addFirst: receiver.
    self make: #sendIn at: start next: end reads: reads writes: (Array with: to)
]

FlatOptimizer e_send: start with: end
[
    | to selector receiver arguments reads |
    to := self nextLocation.
    selector := self nextLiteral.
    receiver := self nextLocation.
    arguments := self collect: self next with: [self nextLocation].
    (arguments size > 8 or: [self isRefused: start])
	ifFalse:
	   [(self copyBlock: (self guessAt: receiver) at: start next: end selector: selector receiver: receiver arguments: arguments to: to) ifTrue: [^self].
	    (self improve: start next: end selector: selector receiver: receiver arguments: arguments to: to) ifTrue: [^self]].
    reads := OrderedCollection new.
    reads add: receiver; addAll: arguments.
    self make: #send at: start next: end reads: reads writes: (Array with: to)
]

"Answers false if the send stays."

FlatOptimizer improve: start next: end selector: selector receiver: receiver arguments: arguments to: to
[
    | family closure type inner |
    family := self familyAt: receiver for: start site: (self siteFamilyAt: start in: code flat).
    (family == nil and: [code isLibrary]) ifTrue: [family := self usualFamilyFor: selector].
    family == nil ifTrue: [^false].
    closure := self find: selector in: family arity: arguments size.
    closure == nil ifTrue: [^false].
    (family == self integerVtable and: [arguments size = 1])
	ifTrue:
	   [type := OptOperators at: (self nameOf: closure) ifAbsent: [nil].
	    type notNil
		ifTrue:
		   [self assume: selector.
		    (self make: type at: start next: end) operator: selector to: to left: receiver right: arguments first.
		    self guess: to is: (type == OptInteger ifTrue: [self integerGuess]).
		    ^true]].
    (self makeElement: (self nameOf: closure) at: start next: end receiver: receiver family: family arguments: arguments to: to)
	ifTrue: [self assume: selector.  ^true].
    inner := self codeOf: closure.
    (inner == nil and: [OptLibrary notNil]) ifTrue: [inner := OptLibrary codeFor: closure].
    (inner ~~ nil and: [self canCopy: inner maximum: (self maximumFor: arguments) arguments: arguments size]) ifFalse: [^false].
    inner hasHome ifTrue: [^false].
    self assume: selector.
    self guard: receiver has: family at: start next: end.
    self copy: (self scopeFor: inner at: start next: end to: to) closure: closure receiver: receiver arguments: arguments.
    ^true
]

"The interpreter does not run the methods of a library, so there are no sites.  Then this is the guess."

FlatOptimizer usualFamilyFor: selector
[
    (OptSelectors includes: selector) ifTrue: [^self integerVtable].
    (selector == #at: or: [selector == #at:put:]) ifTrue: [^self arrayVtable].
    ^nil
]

FlatOptimizer arrayVtable	{ return bn_vtable(bn_vector(0, 0)); }

FlatOptimizer makeElement: name at: start next: end receiver: receiver family: family arguments: arguments to: to
[
    | type new |
    name == nil ifTrue: [^false].
    type := name = 'Array at:' ifTrue: [OptElement] ifFalse:
	   [name = 'Array at:put:' ifTrue: [OptSetElement] ifFalse:
	   [name = 'Array size' ifTrue: [OptSize]]].
    type isNil ifTrue: [^false].
    self guard: receiver has: family at: start next: end.
    new := self make: type at: start next: end.
    new to: to vector: receiver.
    arguments isEmpty ifFalse: [new subscript: arguments first].
    arguments size = 2 ifTrue: [new from: arguments second].
    self guess: to is: (arguments isEmpty ifTrue: [self integerGuess]).
    ^true
]

FlatOptimizer find: selector in: aVtable arity: n	"a _closure or nil"
{
  oop closure= bn_lookup(v_aVtable, v_selector);
  if (closure == bn_nil || bn_isError(closure) || ((struct bn_closure *)closure)->arity != bn_integerValue(v_n)) return bn_nil;
  return closure;
}

"A copy of a method that gets a block is more useful: the block can go into it."

FlatOptimizer maximumFor: arguments
[
    arguments do: [:l | | guess | guess := self guessAt: l.  (guess notNil and: [guess block notNil]) ifTrue: [^OptMaximumBlock]].
    ^OptMaximumCopy
]

FlatOptimizer canCopy: aCode maximum: size arguments: n
[
    (aCode isVariadic or: [aCode arity ~= n or: [aCode words size > size or: [aCode words size + sum > OptMaximumSum]]]) ifTrue: [^false].
    (scope depth >= OptMaximumDepth or: [scope contains: aCode]) ifTrue: [^false].
    aCode instructionsDo: [:start :operation | operation first == #jolt ifTrue: [^false]].
    ^true
]

FlatOptimizer scopeFor: aCode at: start next: end to: to
[
    | new |
    new := OptScope code: aCode base: count parent: scope.
    new start: start resume: end result: to.
    new end: (OptLabel in: scope at: end next: end).
    count := count + aCode size.
    sum := sum + aCode words size.
    ^new
]

"closure is an object, or a location if this is a block."

FlatOptimizer copy: new closure: closure receiver: receiver arguments: arguments
[
    | caller start |
    caller := scope.
    start := new resume.
    (self make: OptEnter at: start next: start) inner: new.
    closure == nil
	ifTrue:  [self moveTo: new base from: receiver at: start next: start]
	ifFalse: [(self make: OptLiteral at: start next: start) to: new base value: closure].
    self moveTo: new base + 1 from: receiver at: start next: start.
    arguments doWithIndex: [:l :i | self moveTo: new base + 1 + i from: l at: start next: start].
    self expand: new.
    scope := caller.
    code := scope code.
    self guess: new result is: nil.
    instructions add: new end.
    (self make: OptLeave at: start next: start) inner: new
]

OptValueSelectors := [ #(value value: value:value: value:value:value: value:value:value:value:) ]

FlatOptimizer copyBlock: guess at: start next: end selector: selector receiver: receiver arguments: arguments to: to
[
    | block inner new |
    (guess isNil or: [guess block isNil]) ifTrue: [^false].
    block := guess block.
    (arguments size < 5 and: [(OptValueSelectors at: arguments size + 1) == selector and: [self isStandardValue: selector count: arguments size]])
	ifFalse: [^false].
    inner := self ownerOf: block first.
    (self canCopy: inner maximum: OptMaximumBlock arguments: arguments size) ifFalse: [^false].
    self assume: selector.
    (self make: OptBlockGuard at: start next: end) location: receiver block: block.
    new := self scopeFor: inner at: start next: end to: to.
    new creator: block second.
    self copy: new closure: nil receiver: receiver arguments: arguments.
    ^true
]

FlatOptimizer isStandardValue: selector count: n	"the kernel's method is still there"
{
  oop closure= bn_lookup(bn_vtable(bn_import("_block")), v_selector);
  const char *name= closure == bn_nil || bn_isError(closure) ? 0 : bn_functionName(((struct bn_closure *)closure)->method, 0);
  char expected[32];
  snprintf(expected, sizeof(expected), "values.value%d", (int)bn_integerValue(v_n));
  return bn_boolean(name && !strcmp(name, expected));
}

FlatOptimizer findFrames	[ instructions do: [:each | each needsFrame ifTrue: [each scope needFrame]] ]


"---- step 2: the locations that are still necessary ----"

FlatOptimizer findLive
[
    instructions do: [:each | each isLabel ifTrue: [each count: count]].
    isChanged := true.
    [isChanged]
	whileTrue:
	   [| set |
	    isChanged := false.
	    set := ByteArray new: count.
	    instructions size to: 1 by: -1 do: [:i | set := (instructions at: i) findLive: set in: self]]
]


"---- step 3: the locations with numbers ----"

FlatOptimizer findNumbers
[
    | rounds |
    isEmitting := false.
    isAgain := isChanged := true.
    rounds := 0.
    [isChanged]
	whileTrue:
	   [(rounds := rounds + 1) > 300 ifTrue: [^self error: 'the optimizer does not come to an end'].
	    isAgain ifTrue: [instructions do: [:each | each isLabel ifTrue: [each states: nil]]].
	    isAgain := isChanged := false.
	    self walk]
]

FlatOptimizer walk
[
    instructions do: [:each | each isLabel ifTrue: [each isPassed: false]].
    index := 1.
    self startStates.
    [index <= instructions size]
	whileTrue:
	   [| each |
	    each := instructions at: index.
	    (each isLabel or: [states notNil]) ifTrue: [each run: self].
	    index := index + 1]
]

"At the start of a function, the temporaries are nil.  A loop starts with the locations of the
 interpreter."

FlatOptimizer startStates
[
    | constant |
    states := Array new: count.
    states atAllPut: OptBoxed.
    places do: [:place | states at: place first + 1 put: OptUnloaded].
    dirty := ByteArray new: count.
    first = 0
	ifTrue:
	   [constant := OptConstant value: nil.
	    code := root code.
	    code firstTemporary to: code size - 1 do: [:l | l = code nextLocation ifFalse: [states at: l + 1 put: constant]].
	    code hasHome ifFalse: [self checkStart: instructions first]]
	ifFalse: [self jumpTo: (root labels at: first)]
]

FlatOptimizer isLive: l in: aSet	[ ^(isVariable hasLocation: l) or: [aSet hasLocation: l] ]

"---- variables of state vectors ----"

FlatOptimizer dirty: l is: aBoolean	[ aBoolean ifTrue: [dirty addLocation: l] ifFalse: [dirty removeLocation: l] ]

FlatOptimizer load: l
[
    | place |
    (self stateOf: l) == OptUnloaded ifFalse: [^self].
    place := places detect: [:each | each first = l].
    isEmitting ifTrue: [self at: l put: (function load: (self vectorOf: place) offset: place third * 8 + self elementsOffset)].
    self state: l put: OptBoxed
]

"All variables get their value from the vector when they are necessary again: see forget."

FlatOptimizer writeBack		[ places do: [:place | self writeBack: place] ]

FlatOptimizer endVariablesOf: aScope		"blocks that are still in use find the values in the vector"
[
    places do: [:place |
	place second == aScope ifTrue: [self writeBack: place; state: place first put: OptUnloaded]]
]

FlatOptimizer writeBack: place
[
    | l |
    l := place first.
    (dirty hasLocation: l) ifFalse: [^self].
    self box: l.
    isEmitting ifTrue: [self storeWord: (self at: l) at: (self vectorOf: place) offset: place third * 8 + self elementsOffset].
    self dirty: l is: false
]

FlatOptimizer vectorOf: place	[ ^super at: place second stateLocation ]

FlatOptimizer stateOf: l		[ ^states at: l + 1 ]
FlatOptimizer state: l put: aState	[ states at: l + 1 put: aState ]
FlatOptimizer newObject: l		[ self state: l put: ((instructions at: index) objectAt: l family: nil) ]

"The object at a location has this family.  Then this is also true for the locations with the same object."

FlatOptimizer learn: l family: aVtable
[
    | old new |
    old := self stateOf: l.
    new := (instructions at: index) objectAt: l family: aVtable.
    old maker isNil ifFalse: [new maker: old maker].
    self state: l put: new.
    old == OptBoxed ifTrue: [^self].
    states doWithIndex: [:state :i | state == old ifTrue: [states at: i put: new]]
]

"Code that I do not know can give an object another family."

FlatOptimizer forget
[
    states doWithIndex: [:state :i | state family == nil ifFalse: [states at: i put: OptBoxed]].
    places do: [:place | states at: place first + 1 put: OptUnloaded]
]

"A jump or the walk goes to a label with the current states."

FlatOptimizer goTo: aLabel
[
    isEmitting ifTrue: [^self convertFor: aLabel].
    aLabel states isNil
	ifTrue:
	   [| all |
	    all := Array new: count.
	    all atAllPut: OptBoxed.
	    0 to: count - 1 do: [:l | (self isLive: l in: aLabel live) ifTrue: [all at: l + 1 put: (self wish: (self stateOf: l) at: l for: aLabel)]].
	    aLabel states: all; dirty: dirty copyLocations.
	    isChanged := true]
	ifFalse:
	   [0 to: count - 1 do: [:l |
		(self isLive: l in: aLabel live)
		    ifTrue:
		       [| old new |
			old := aLabel states at: l + 1.
			new := self join: old with: (self wish: (self stateOf: l) at: l for: aLabel) at: l for: aLabel.
			new == old ifFalse: [aLabel states at: l + 1 put: new.  isChanged := true]]]].
    places do: [:place |
	| l isDirty |
	l := place first.
	isDirty := (dirty hasLocation: l) and: [((aLabel states at: l + 1) == OptUnloaded) not].
	isDirty == (aLabel dirty hasLocation: l)
	    ifFalse:
	       [isDirty ifTrue: [aLabel dirty addLocation: l.  isChanged := true].
		(aLabel states at: l + 1) == OptUnloaded ifTrue: [aLabel dirty removeLocation: l]]]
]

FlatOptimizer wish: state at: l for: aLabel
[
    (state == OptUnloaded and: [aLabel loaded hasLocation: l]) ifTrue: [state := OptBoxed].
    ^(state isBoxed and: [aLabel wanted hasLocation: l]) ifTrue: [OptBoth] ifFalse: [state]
]

FlatOptimizer join: old with: new at: l for: aLabel
[
    old == new ifTrue: [^old].
    (old isConstant and: [new isConstant and: [old value == new value]]) ifTrue: [^old].
    (old isKnownNumber and: [new isKnownNumber])
	ifTrue: [^(old == OptNumber or: [new == OptNumber or: [old isConstant and: [new isConstant]]]) ifTrue: [OptNumber] ifFalse: [OptBoth]].
    (old == OptUnloaded or: [new == OptUnloaded]) ifTrue: [^self joinUnloaded: new at: l for: aLabel].
    (aLabel isPassed or: [first ~= 0 and: [aLabel == (root labels at: first)]])		"a jump back, or the entry from the interpreter"
	ifTrue:
	   [(aLabel wanted hasLocation: l)
		ifTrue:  [aLabel wanted removeLocation: l.  aLabel pinned addLocation: l.  isAgain := isChanged := true]
		ifFalse:
		   [(old isBoxed and: [new isKnownNumber and: [(aLabel pinned hasLocation: l) not and: [(self isRefused: aLabel position in: aLabel scope code flat) not]]])
			ifTrue: [aLabel wanted addLocation: l.  isAgain := isChanged := true]]].
    (old isBoxed and: [new isBoxed and: [(old family == nil) not and: [old family == new family]]])
	ifTrue: [^aLabel objectAt: l family: old family].
    ^OptBoxed
]

"A jump back decides if a variable is in the frame at the start of a loop."

FlatOptimizer joinUnloaded: new at: l for: aLabel
[
    (aLabel isPassed or: [first ~= 0 and: [aLabel == (root labels at: first)]])
	ifTrue:
	   [(new == OptUnloaded)
		ifTrue:
		   [aLabel unloaded addLocation: l.
		    (aLabel loaded hasLocation: l) ifTrue: [aLabel loaded removeLocation: l.  isAgain := isChanged := true]]
		ifFalse:
		   [((aLabel loaded hasLocation: l) or: [aLabel unloaded hasLocation: l])
			ifFalse: [aLabel loaded addLocation: l.  isAgain := isChanged := true]]].
    ^OptUnloaded
]

FlatOptimizer arriveAt: aLabel
[
    states notNil ifTrue: [self goTo: aLabel].
    aLabel isPassed: true.
    states := aLabel states isNil ifFalse: [aLabel states copy].
    states notNil ifTrue: [dirty := aLabel dirty copyLocations].
    (isEmitting and: [states notNil]) ifTrue: [self add: aLabel label]
]

FlatOptimizer jumpTo: aLabel
[
    self goTo: aLabel.
    states := nil.
    isEmitting ifTrue: [self add: (BRA to: aLabel label)]
]

"For a conditional jump: the JoltLabel to use.  If states must change on the way, that is at the end of
 the code."

FlatOptimizer edgeTo: aLabel
[
    | edge |
    isEmitting ifFalse: [self goTo: aLabel.  ^nil].
    (self mustConvertFor: aLabel) ifFalse: [^aLabel label].
    edge := JoltLabel new.
    edges add: (Array with: edge with: states copy with: aLabel with: dirty copyLocations).
    ^edge
]


"---- step 4: the code ----"

FlatOptimizer emit
[
    isEmitting := true.
    code := root code.
    scope := root.
    version := self versionFor: code flat.
    function := JoltFunction new.
    function keep: version.
    edges := OrderedCollection new.
    exits := OrderedCollection new.
    self prologue; walk.
    [edges isEmpty]
	whileFalse:
	   [| edge |
	    edge := edges removeFirst.
	    self add: edge first.
	    states := edge second.
	    dirty := edge fourth.
	    self jumpTo: edge third].
    exits do: [:exit | self add: exit first; leave: exit second]
]

FlatOptimizer versionFor: aFlat		{ return bn_version(v_aFlat); }

FlatOptimizer prologue
[
    | parameters info start |
    first = 0 ifFalse: [^self loopPrologue].
    parameters := self collect: code firstTemporary with: [function parameter].
    self makeLocals.
    outerWords := function localWords: code size.
    active := function localWords: self frameWords.
    parameters doWithIndex: [:parameter :i | self at: i - 1 put: parameter value].
    code nextLocation notNil ifTrue: [self at: code nextLocation put: (self integer: code arity)].
    info := self infoAddress: code flat.
    start := JoltLabel new.
    self add: (BRNZ if: (self truth: (self call: 'bn_begin' with: (Array with: self activeAddress with: (self integer: info)))) to: start);
	 returnValue: (self call: 'bn_fullStack' with: #());
	 add: start.
    code hasHome ifTrue: [home := function localWords: self homeWords]
]

FlatOptimizer loopPrologue
[
    outerWords := function parameter.
    activeParameter := function parameter.
    homeParameter := function parameter.
    self makeLocals.
    code hasHome ifTrue: [home := homeParameter]
]

FlatOptimizer makeLocals
[
    | depth |
    scratch := function local.
    entry := function local.
    numbers := function localWords: count.
    innerWords := function localWords: (count - root code size max: 1).
    depth := instructions inject: 0 into: [:n :each | n max: each scope depth].
    frames := function localWords: (depth max: 1) * self frameWords
]

FlatOptimizer infoAddress: aFlat	{ return bn_integer((int64_t)(intptr_t)&asFlat(v_aFlat)->info); }
FlatOptimizer infoOffset		{ return bn_integer(offsetof(struct bn_frame, info)); }

FlatOptimizer addressAt: l
[
    | size |
    size := root code size.
    l < size ifFalse: [^(JoltWord in: innerWords at: l - size) address].
    ^first = 0
	ifTrue:  [(JoltWord in: outerWords at: l) address]
	ifFalse: [ADDI4 lhs: outerWords value rhs: (self integer: l * 8)]
]

FlatOptimizer frameAddress: aScope	"of the scope, or of the nearest one around it that has a frame"
[
    aScope parent isNil ifTrue: [^first = 0 ifTrue: [active address] ifFalse: [activeParameter value]].
    aScope hasFrame ifFalse: [^self frameAddress: aScope parent].
    ^(JoltWord in: frames at: aScope depth - 1 * self frameWords) address
]

FlatOptimizer activeAddress		[ ^self frameAddress: scope ]
FlatOptimizer homeAddress		[ ^first = 0 ifTrue: [home address] ifFalse: [homeParameter value] ]

FlatOptimizer returnSequence: insn
[
    scope := root.
    ^first = 0 ifTrue: [super returnSequence: insn] ifFalse: [RETI4 lhs: insn]
]

FlatOptimizer openFrame: aScope
[
    | caller place |
    caller := self frameAddress: aScope parent.
    place := [self frameAddress: aScope].
    self storeWord: caller at: place value offset: self callerOffset;
	 storeWord: (self integer: (self infoAddress: aScope code flat)) at: place value offset: self infoOffset;
	 storeWord: (function load: (self frameAddress: aScope parent) offset: self contextOffset) at: place value offset: self contextOffset;
	 storeWord: place value at: (function load: place value offset: self contextOffset) offset: self activeOffset
]

FlatOptimizer closeFrame: aScope
[
    self storeWord: (self frameAddress: aScope parent)
	 at: (function load: (self frameAddress: aScope parent) offset: self contextOffset)
	 offset: self activeOffset
]

"---- values ----"

FlatOptimizer at: l			"the object"
[
    | state |
    state := self stateOf: l.
    state isConstant ifTrue: [^self object: state value].
    state == OptNumber ifTrue: [^self error: 'the optimizer needs an object, but there is only a number'].
    ^super at: l
]

FlatOptimizer numberAddress: l		[ ^(JoltWord in: numbers at: l) address ]

FlatOptimizer numberAt: l
[
    | state |
    state := self stateOf: l.
    ^state isConstant ifTrue: [self integer: state value] ifFalse: [INDIRI8 lhs: (self numberAddress: l)]
]

FlatOptimizer numberAt: l put: insn
[
    isEmitting ifTrue: [self add: (ASGNI8 lhs: insn rhs: (self numberAddress: l)) dropped]
]

FlatOptimizer box: l			"make the object, if there is only a number"
[
    (self stateOf: l) == OptNumber ifFalse: [^self].
    isEmitting ifTrue: [self at: l put: (self call: 'bn_integer' with: (Array with: (self numberAt: l)))].
    self state: l put: OptBoth
]

FlatOptimizer store: l			"the frame must have the object"
[
    | state |
    self box: l.
    state := self stateOf: l.
    (isEmitting and: [state isConstant]) ifTrue: [self at: l put: (self object: state value)]
]

FlatOptimizer instructionAt: i		[ ^i <= instructions size ifTrue: [instructions at: i] ]

"The guess is that the location has an integer."

FlatOptimizer unbox: l else: aBlock
[
    | state |
    state := self stateOf: l.
    state isKnownNumber ifTrue: [^self].
    isEmitting
	ifTrue:
	   [state family == self integerVtable ifFalse: [self guard: l vtable: self integerVtable else: aBlock value].
	    self numberAt: l put: (INDIRI8 lhs: (self at: l))].
    self state: l put: OptBoth.
    state == OptBoxed ifTrue: [^self].
    0 to: count - 1 do: [:other |
	((self stateOf: other) == state and: [self isNecessary: other])
	    ifTrue:
	       [self numberAt: other put: (self numberAt: l).
		self state: other put: OptBoth]]
]

"after the current instruction"

FlatOptimizer isNecessary: l
[
    | after |
    after := self instructionAt: index + 1.
    ^after isNil or: [self isLive: l in: after live]
]

FlatOptimizer guard: l vtable: aVtable else: aLabel
[
    self add: (BRZ if: (self at: l) to: aLabel);
	 add: (BRNZ if: (NEI4 lhs: (function load: (self at: l) offset: -8) rhs: (self object: aVtable)) to: aLabel)
]

FlatOptimizer move: from to: to
[
    | state |
    from = to ifTrue: [^self].
    (self stateOf: from) == OptBoxed ifTrue: [self newObject: from].
    state := self stateOf: from.
    isEmitting
	ifTrue:
	   [state == OptNumber ifFalse: [state isConstant ifFalse: [self at: to put: (self at: from)]].
	    (state == OptNumber or: [state == OptBoth]) ifTrue: [self numberAt: to put: (self numberAt: from)]].
    self state: to put: state
]

"---- from the current states to those at a label ----"

FlatOptimizer mustConvertFor: aLabel
[
    0 to: count - 1 do: [:l |
	(self isLive: l in: aLabel live)
	    ifTrue:
	       [| new old |
		new := aLabel states at: l + 1.
		old := self stateOf: l.
		(old == new or: [(new isBoxed and: [old isBoxed or: [old == OptBoth]]) or: [(new == OptNumber and: [old == OptBoth]) or: [old isConstant and: [new isConstant]]]])
		    ifFalse: [^true]]].
    ^false
]

FlatOptimizer convertFor: aLabel
[
    0 to: count - 1 do: [:l |
	(self isLive: l in: aLabel live) ifTrue: [self convert: l to: (aLabel states at: l + 1) for: aLabel]]
]

FlatOptimizer convert: l to: new for: aLabel
[
    | old |
    new == OptUnloaded ifTrue:
       [(dirty hasLocation: l) ifTrue: [self writeBack: (places detect: [:each | each first = l])].
	^self state: l put: OptUnloaded].
    self load: l.
    old := self stateOf: l.
    (old == new or: [new isConstant]) ifTrue: [^self].
    new isBoxed ifFalse:
       [old isConstant ifTrue: [self numberAt: l put: (self numberAt: l)].
	self unbox: l else: [self exitAt: aLabel position in: aLabel scope live: aLabel live line: aLabel line guess: true]].
    new == OptNumber ifFalse: [self store: l].
    self state: l put: new
]

"---- leaving ----"

FlatOptimizer exitFor: anInstruction
[
    ^self exitAt: anInstruction position in: anInstruction scope live: anInstruction live line: anInstruction line guess: true
]

FlatOptimizer exitAt: place in: aScope live: aSet line: aLine guess: isGuess
[
    | label |
    label := JoltLabel new.
    exits add: (Array with: label with: (self descriptionOf: place in: aScope live: aSet line: aLine guess: isGuess)).
    ^label
]

FlatOptimizer descriptionOf: place in: aScope live: aSet line: aLine guess: isGuess	"see bn_exit() in kernel/bn.h"
[
    | integers constants old all chain |
    integers := OrderedCollection new.
    constants := OrderedCollection new.
    0 to: count - 1 do: [:l |
	(self isLive: l in: aSet)
	    ifTrue:
	       [| state |
		state := self stateOf: l.
		state == OptNumber ifTrue: [integers add: l].
		state isConstant ifTrue: [constants add: l; add: state value]]].
    old := OrderedCollection new.
    places do: [:each | (dirty hasLocation: each first) ifTrue: [old add: each second stateLocation; add: each third; add: each first]].
    chain := OrderedCollection new.
    [aScope notNil]
	whileTrue:
	   [chain addFirst: (Array with: aScope code flat with: aScope base with: place with: aScope result), (Array with: aLine).
	    place := aScope resume.
	    aLine := aScope callLine.
	    aScope := aScope parent].
    all := OrderedCollection new.
    all add: version;
	add: (isGuess == true ifTrue: [0]);
	add: integers asArray;
	add: constants asArray;
	add: old asArray.
    chain do: [:level | all addAll: level].
    ^all asArray
]

FlatOptimizer leave: description
[
    scope := root.
    self returnValue: (self call: 'bn_exit' with:
	(OrderedCollection new
	    add: (self object: description);
	    add: (first = 0 ifTrue: [outerWords address] ifFalse: [outerWords value]);
	    add: innerWords address;
	    add: numbers address;
	    add: (self frameAddress: root);
	    add: frames address;
	    add: (home isNil ifTrue: [self integer: 0] ifFalse: [self homeAddress]);
	    yourself))
]

"After an operation that can run other code"

FlatOptimizer checkVersion: anInstruction
[
    | after |
    isEmitting ifFalse: [^self].
    after := self instructionAt: index + 1.
    (after isNil or: [after isReturn]) ifTrue: [^self].
    self exitIfOld: (self exitAt: anInstruction next in: anInstruction scope live: after live line: anInstruction line guess: nil)
]

"A pause can run other code, so the interpreter makes it."

FlatOptimizer checkRequest: anInstruction
[
    | go |
    isEmitting ifFalse: [^self].
    go := JoltLabel new.
    self ifNoRequest: go;
	 add: (BRA to: (self exitAt: anInstruction position in: anInstruction scope live: anInstruction live line: anInstruction line guess: nil));
	 add: go
]

"At the start of the function.  The home is open."

FlatOptimizer checkStart: anInstruction
[
    (isEmitting and: [first = 0]) ifFalse: [^self].
    self exitIfOld: (anInstruction isStart
	ifTrue:  [self exitAt: anInstruction next in: root live: (instructions at: index + 1) live line: root code line guess: nil]
	ifFalse: [self exitAt: 1 in: root live: anInstruction live line: root code line guess: nil])
]

OptInstruction isStart		[ ^false ]
OptFlat isStart			[ ^name == #openHome ]

FlatOptimizer exitIfOld: aLabel
[
    self add: (BRZ if: (function load: (self object: version) offset: 0) to: aLabel)
]

"---- the instructions ----"

FlatOptimizer flat: anInstruction name: name
[
    scope := anInstruction scope.
    code := scope code.
    position := anInstruction position + 1.
    self perform: ('x_', name asString) asSymbol
]

"If there is a request, the interpreter does the check, and it comes back at the next end of a loop."

FlatOptimizer x_check
[
    | limit instruction |
    instruction := instructions at: index.
    limit := function load: (function load: self activeAddress offset: self contextOffset) offset: self limitOffset.
    self add: (BRZ if: (GEI4 lhs: self activeAddress rhs: (SHRU4 lhs: limit rhs: (self integer: 1)))
		  to: (self exitAt: instruction position in: instruction scope live: instruction live line: instruction line guess: nil))
]

FlatOptimizer return: from
[
    self box: from; writeBack.
    isEmitting ifTrue: [self returnValue: (self at: from)].
    states := nil
]

FlatOptimizer returnHome: from in: aScope
[
    isEmitting
	ifTrue:
	   [self at: aScope result put: (self call: 'bn_return' with: (Array
		with: (function load: (self at: aScope base) offset: self homeOffset)
		with: (function load: (self at: aScope base) offset: self blockSerialOffset)
		with: (self at: from)))].
    self forget; newObject: aScope result
]

FlatOptimizer isErrorObject: anObject	{ return bn_boolean(bn_isError(v_anObject)); }

FlatOptimizer isErrorFamily: aVtable	{ return bn_boolean(bn_isErrorFamily(v_aVtable)); }

FlatOptimizer isNoError: state
[
    state isKnownNumber ifTrue: [^true].
    state isConstant ifTrue: [^(self isErrorObject: state value) not].
    ^(state family == nil) not and: [(self isErrorFamily: state family) not]
]

FlatOptimizer skipIfNoError: l to: aLabel
[
    | state target |
    state := self stateOf: l.
    (self isNoError: state) ifTrue: [^self jumpTo: aLabel].
    target := self edgeTo: aLabel.
    isEmitting ifTrue: [self add: (BRZ if: (self isError: l) to: target)]
]

FlatOptimizer branch: l if: condition to: aLabel error: errorLabel
[
    | state value target error other |
    state := self stateOf: l.
    (state isKnownNumber or: [state isConstant and: [(self isErrorObject: state value) not]])
	ifTrue:
	   [value := state isConstant not or: [(state value == nil or: [state value == false]) not].
	    value == condition ifTrue: [self jumpTo: aLabel].
	    ^self].
    target := self edgeTo: aLabel.
    error := self edgeTo: errorLabel.
    isEmitting ifFalse: [^self].
    other := JoltLabel new.
    self if: l is: true  goto: (condition ifTrue: [target] ifFalse: [other]);
	 if: l is: false goto: (condition ifTrue: [other] ifFalse: [target]);
	 if: l is: nil	 goto: (condition ifTrue: [other] ifFalse: [target]);
	 add: (BRNZ if: (self isError: l) to: error).
    condition ifTrue: [self add: (BRA to: target)].
    self add: other
]

FlatOptimizer guard: l vtable: aVtable for: anInstruction
[
    | state |
    state := self stateOf: l.
    state isKnownNumber
	ifTrue:
	   [(isEmitting and: [(aVtable == self integerVtable) not]) ifTrue: [self add: (BRA to: (self exitFor: anInstruction))].
	    ^self].
    (state family == aVtable) ifTrue: [^self].
    isEmitting ifTrue: [self guard: l vtable: aVtable else: (self exitFor: anInstruction)].
    state isConstant ifFalse: [self learn: l family: aVtable]
]

FlatOptimizer blockVtable		{ return bn_vtable(bn_import("_block")); }

"Another block with the same code can have other variables."

FlatOptimizer guard: l block: block for: anInstruction
[
    | exit creator flags |
    (block fourth notNil and: [(self stateOf: l) maker == block fourth]) ifTrue: [^self].
    self store: l.
    isEmitting ifFalse: [^self].
    exit := self exitFor: anInstruction.
    creator := block second.
    flags := block third.
    self guard: l vtable: self blockVtable else: exit;
	 field: self dataOffset of: l is: (self object: block first) else: exit.
    (flags bitAnd: BlockState) = 0 ifFalse: [self field: self stateOffset of: l is: (super at: creator stateLocation) else: exit].
    (flags bitAnd: BlockOuter) = 0 ifFalse: [self store: creator base.  self field: self outerOffset of: l is: (self at: creator base) else: exit].
    ((flags bitAnd: BlockHome + BlockHomes) ~= 0 and: [root code hasHome])
	ifTrue:
	   [self field: self homeOffset of: l is: self homeAddress else: exit;
		 field: self blockSerialOffset of: l is: (function load: self homeAddress offset: self serialOffset) else: exit]
]

FlatOptimizer field: offset of: l is: insn else: aLabel
[
    self add: (BRNZ if: (NEI4 lhs: (function load: (super at: l) offset: offset) rhs: insn) to: aLabel)
]

"---- slots ----"

FlatOptimizer slot: object offset: offset to: to
[
    self box: object.
    isEmitting ifTrue: [self at: to put: (function load: (self at: object) offset: offset * 8)].
    self newObject: to
]

FlatOptimizer setSlot: object offset: offset from: from to: to
[
    self box: object; box: from.
    isEmitting ifTrue: [self storeWord: (self at: from) at: (self at: object) offset: offset * 8].
    self move: from to: to
]

"---- elements ----"

FlatOptimizer sizeOf: vector to: to
[
    self box: vector.
    isEmitting ifTrue: [self numberAt: to put: (function load: (self at: vector) offset: 0)].
    self state: to put: OptNumber
]

"The guess is that there is such an element."

FlatOptimizer check: subscript in: vector for: anInstruction
[
    | exit exitBlock |
    exitBlock := [exit isNil ifTrue: [exit := self exitFor: anInstruction].  exit].
    self box: vector; unbox: subscript else: exitBlock.
    isEmitting
	ifTrue:
	   [self add: (BRNZ if: (LEI4 lhs: (self numberAt: subscript) rhs: (self integer: 0)) to: exitBlock value);
		 add: (BRNZ if: (GTI4 lhs: (self numberAt: subscript) rhs: (function load: (self at: vector) offset: 0)) to: exitBlock value)]
]

FlatOptimizer addressOf: subscript in: vector
[
    ^ADDI4 lhs: (self at: vector) rhs: (MULI4 lhs: (self numberAt: subscript) rhs: (self integer: 8))
]

FlatOptimizer element: subscript of: vector to: to for: anInstruction
[
    self check: subscript in: vector for: anInstruction.
    isEmitting ifTrue: [self at: to put: (function load: (self addressOf: subscript in: vector) offset: self elementsOffset - 8)].
    self newObject: to
]

FlatOptimizer setElement: subscript of: vector from: from to: to for: anInstruction
[
    self check: subscript in: vector for: anInstruction; box: from.
    isEmitting ifTrue: [self storeWord: (self at: from) at: (self addressOf: subscript in: vector) offset: self elementsOffset - 8].
    self move: from to: to
]

"---- integers ----"

FlatOptimizer integer: operator left: left right: right to: to for: anInstruction
[
    | exit exitBlock constant |
    exitBlock := [exit isNil ifTrue: [exit := self exitFor: anInstruction].  exit].
    self unbox: left else: exitBlock; unbox: right else: exitBlock.
    constant := (self stateOf: right) isConstant ifTrue: [(self stateOf: right) value].
    (constant notNil and: [constant isNumberObject not]) ifTrue: [constant := nil].
    isEmitting
	ifTrue:
	   [operator == #+	 ifTrue: [self add: left to: right constant: constant into: to else: exitBlock].
	    operator == #-	 ifTrue: [self subtract: right from: left constant: constant into: to else: exitBlock].
	    operator == #*	 ifTrue: [self multiply: left with: right into: to else: exitBlock].
	    operator == #//	 ifTrue: [self divide: left by: right constant: constant into: to else: exitBlock].
	    operator == #\\	 ifTrue: [self modulo: left by: right constant: constant into: to else: exitBlock].
	    operator == #bitAnd: ifTrue: [self numberAt: to put: (ANDI4 lhs: (self numberAt: left) rhs: (self numberAt: right))].
	    operator == #bitOr:	 ifTrue: [self numberAt: to put: (ORI4 lhs: (self numberAt: left) rhs: (self numberAt: right))].
	    operator == #bitXor: ifTrue: [self numberAt: to put: (XORI4 lhs: (self numberAt: left) rhs: (self numberAt: right))].
	    operator == #bitShift: ifTrue: [self shift: left by: right constant: constant into: to else: exitBlock]].
    self state: to put: OptNumber
]

Object isNumberObject		[ ^false ]
SmallInteger isNumberObject	[ ^true ]

FlatOptimizer isNegative: insn		[ ^LTI4 lhs: insn rhs: (self integer: 0) ]
FlatOptimizer xor: a with: b		[ ^XORI4 lhs: a rhs: b ]

"The result can be too large.  The operands must be there until that is known."

FlatOptimizer add: left to: right constant: constant into: to else: exitBlock
[
    | total |
    self add: (scratch set: (ADDI4 lhs: (self numberAt: left) rhs: (self numberAt: right))) dropped.
    total := [scratch value].
    constant isNil
	ifTrue:
	   [self add: (BRNZ if: (self isNegative: (ANDI4 lhs: (self xor: (self numberAt: left) with: total value)
							 rhs: (self xor: (self numberAt: right) with: total value))) to: exitBlock value)]
	ifFalse:
	   [constant > 0 ifTrue: [self add: (BRNZ if: (LTI4 lhs: total value rhs: (self numberAt: left)) to: exitBlock value)].
	    constant < 0 ifTrue: [self add: (BRNZ if: (GTI4 lhs: total value rhs: (self numberAt: left)) to: exitBlock value)]].
    self numberAt: to put: total value
]

FlatOptimizer subtract: right from: left constant: constant into: to else: exitBlock
[
    | difference |
    self add: (scratch set: (SUBI4 lhs: (self numberAt: left) rhs: (self numberAt: right))) dropped.
    difference := [scratch value].
    constant isNil
	ifTrue:
	   [self add: (BRNZ if: (self isNegative: (ANDI4 lhs: (self xor: (self numberAt: left) with: (self numberAt: right))
							 rhs: (self xor: (self numberAt: left) with: difference value))) to: exitBlock value)]
	ifFalse:
	   [constant > 0 ifTrue: [self add: (BRNZ if: (GTI4 lhs: difference value rhs: (self numberAt: left)) to: exitBlock value)].
	    constant < 0 ifTrue: [self add: (BRNZ if: (LTI4 lhs: difference value rhs: (self numberAt: left)) to: exitBlock value)]].
    self numberAt: to put: difference value
]

"If both have 32 bits, the product fits."

FlatOptimizer multiply: left with: right into: to else: exitBlock
[
    | moved |
    moved := [:l | ADDI4 lhs: (self numberAt: l) rhs: (self integer: 2147483648)].
    self add: (BRNZ if: (SHRU4 lhs: (ORI4 lhs: (moved value: left) rhs: (moved value: right)) rhs: (self integer: 32)) to: exitBlock value);
	 numberAt: to put: (MULI4 lhs: (self numberAt: left) rhs: (self numberAt: right))
]

"The quotient is rounded down.  The guess is that the divisor is positive."

FlatOptimizer needPositive: l constant: constant else: exitBlock
[
    constant isNil ifTrue: [^self add: (BRNZ if: (LEI4 lhs: (self numberAt: l) rhs: (self integer: 0)) to: exitBlock value)].
    constant > 0 ifFalse: [self add: (BRA to: exitBlock value)]
]

FlatOptimizer remainder: left by: right
[
    self add: (scratch set: (MODI4 lhs: (self numberAt: left) rhs: (self numberAt: right))) dropped
]

FlatOptimizer divide: left by: right constant: constant into: to else: exitBlock
[
    | end quotient |
    self needPositive: right constant: constant else: exitBlock.
    end := JoltLabel new.
    quotient := entry.
    self remainder: left by: right;
	 add: (quotient set: (DIVI4 lhs: (self numberAt: left) rhs: (self numberAt: right))) dropped;
	 add: (BRZ if: (self isNegative: scratch value) to: end);
	 add: (quotient set: (SUBI4 lhs: quotient value rhs: (self integer: 1))) dropped;
	 add: end;
	 numberAt: to put: quotient value
]

FlatOptimizer modulo: left by: right constant: constant into: to else: exitBlock
[
    | end |
    self needPositive: right constant: constant else: exitBlock.
    (constant notNil and: [constant > 0 and: [(constant bitAnd: constant - 1) = 0]])
	ifTrue: [^self numberAt: to put: (ANDI4 lhs: (self numberAt: left) rhs: (self integer: constant - 1))].
    end := JoltLabel new.
    self remainder: left by: right;
	 add: (BRZ if: (self isNegative: scratch value) to: end);
	 add: (scratch set: (ADDI4 lhs: scratch value rhs: (self numberAt: right))) dropped;
	 add: end;
	 numberAt: to put: scratch value
]

FlatOptimizer shift: left by: right constant: constant into: to else: exitBlock
[
    (constant isNil or: [constant > 62 or: [constant < -63]]) ifTrue: [^self add: (BRA to: exitBlock value)].
    constant <= 0 ifTrue: [^self numberAt: to put: (SHRI4 lhs: (self numberAt: left) rhs: (self integer: constant negated))].
    self add: (scratch set: (SHLI4 lhs: (self numberAt: left) rhs: (self integer: constant))) dropped;
	 add: (BRNZ if: (NEI4 lhs: (SHRI4 lhs: scratch value rhs: (self integer: constant)) rhs: (self numberAt: left)) to: exitBlock value);
	 numberAt: to put: scratch value
]

"---- comparisons ----"

FlatOptimizer test: operator left: left right: right to: to for: anInstruction
[
    | exit exitBlock branch after target |
    exitBlock := [exit isNil ifTrue: [exit := self exitFor: anInstruction].  exit].
    (operator == #same or: [operator == #different])
	ifTrue:  [((self stateOf: left) isKnownNumber and: [(self stateOf: right) isKnownNumber]) ifFalse: [self box: left; box: right]]
	ifFalse: [self unbox: left else: exitBlock; unbox: right else: exitBlock].
    branch := self instructionAt: index + 1.
    after := self instructionAt: index + 2.
    (branch notNil and: [after notNil and: [(branch isBranchOn: to) and: [((after live hasLocation: to) or: [branch target live hasLocation: to]) not]]])
	ifTrue:
	   [| test |
	    isEmitting ifTrue: [test := self test: operator left: left right: right].
	    index := index + 1.
	    self state: to put: OptBoxed.
	    target := self edgeTo: branch target.
	    isEmitting
		ifTrue:
		   [self add: (branch condition ifTrue: [BRNZ if: test to: target] ifFalse: [BRZ if: test to: target])].
	    ^self].
    isEmitting
	ifTrue:
	   [| no end |
	    no := JoltLabel new.
	    end := JoltLabel new.
	    self add: (BRZ if: (self test: operator left: left right: right) to: no);
		 at: to put: (self object: true);
		 add: (BRA to: end);
		 add: no;
		 at: to put: (self object: false);
		 add: end].
    self state: to put: OptBoxed
]

FlatOptimizer test: operator left: left right: right	"an instruction that answers 0 or 1"
[
    | a b |
    ((self stateOf: left) isKnownNumber and: [(self stateOf: right) isKnownNumber])
	ifTrue:  [a := self numberAt: left.  b := self numberAt: right]
	ifFalse: [a := self at: left.  b := self at: right].
    ^(OptTests at: operator) lhs: a rhs: b
]

OptTests :=
[
    IdentityDictionary new
	at: #<  put: LTI4;  at: #<= put: LEI4;  at: #=  put: EQI4;  at: #~= put: NEI4;  at: #>= put: GEI4;  at: #> put: GTI4;
	at: #same put: EQI4;  at: #different put: NEI4;
	yourself
]


"---- the request of the interpreter ----"

"All the machine code of a function.  Closures and sites have the address of the code for calls, so all
 versions of it stay.  An image does not contain it."

FlatVersions : Object (
    all			"the JoltCode"
    counts		"Dictionary from positions to the number of versions"
    loops		"Dictionary from positions to pairs: the JoltCode that continues there, and its version or nil"
)

FlatVersions initialize
[
    super initialize.
    all := OrderedCollection new.
    counts := Dictionary new.
    loops := Dictionary new
]

FlatVersions _forImage		[ ^nil ]
FlatVersions countAt: position	[ ^counts at: position ifAbsent: [0] ]

FlatVersions add: aJoltCode at: position version: version
[
    all add: aJoltCode.
    counts at: position put: (self countAt: position) + 1.
    position = 0 ifFalse: [loops at: position put: (Array with: aJoltCode with: version)]
]

"The code for a loop, or nil"

FlatVersions loopAt: position
[
    | pair |
    pair := loops at: position ifAbsent: [nil].
    ^(pair notNil and: [self isValid: pair second]) ifTrue: [pair first]
]

FlatVersions isValid: version	{ return bn_boolean(v_version == bn_nil || ((struct bn_version *)v_version)->valid); }

"The kernel's interpreter asks for the code of a function that runs often.  Position 0 is the start of
 the function.  Another position is in a loop.  After some versions, the last one makes no guess."

OptMaximumVersions := [ 6 ]

FlatCode _codeAt: position
[
    | made version |
    versions == nil ifTrue: [versions := FlatVersions new].
    made := versions loopAt: position.
    made == nil ifFalse: [^made address].
    (versions countAt: position) < OptMaximumVersions
	ifTrue:
	   [| optimizer |
	    optimizer := FlatOptimizer translate: self from: position.
	    made := (self isFailure: optimizer) ifTrue: [optimizer] ifFalse: [optimizer install].
	    (self isFailure: made)
		ifTrue:  [self note: made]
		ifFalse:
		   [version := optimizer version.
		    optimizer selectors do: [:selector | self assume: selector for: version]]].
    (self isFailure: made)
	ifTrue: [made := (position = 0 ifTrue: [FlatTranslator translate: self for: nil] ifFalse: [LoopTranslator translate: self from: position]) install].
    (self isFailure: made) ifTrue: [^nil].
    versions add: made at: position version: version.
    position = 0 ifTrue: [machineCode := made.  self setCode: made address in: flat version: version].
    ^made address
]

FlatOptimizer install		[ ^function install ]

FlatCode isFailure: anObject		{ return bn_boolean(v_anObject == bn_nil || bn_isError(v_anObject)); }
FlatCode assume: selector for: version	{ bn_assume(v_version, v_selector); }

FlatCode setCode: address in: aFlat version: version
{
  bn_code code= (bn_code)(intptr_t)bn_integerValue(v_address);
  bn_lock();
  if (v_version == bn_nil || ((struct bn_version *)v_version)->valid)
    {
      if (v_version != bn_nil) ((struct bn_version *)v_version)->code= code;
      __atomic_store_n(&asFlat(v_aFlat)->code, code, __ATOMIC_RELEASE);
    }
  bn_unlock();
  return v_address;
}

"A fault in the optimizer is not a fault of the program: the function gets simple code.  The tests want
 to see it (birnam live -e)."

OptTellsErrors := [ false ]

FlatCode note: anError		[ OptTellsErrors ifTrue: [self printError: anError] ]

FlatCode printError: anError
{
  struct bn_error *error= (struct bn_error *)v_anError;
  if (v_anError == bn_nil) return v_self;
  fprintf(stderr, "optimizer: %s: %s: %s\n", bn_name(error->kind), bn_name(error->message), error->selector == bn_nil ? "" : bn_name(error->selector));
  if (error->method) fprintf(stderr, "  %s:%d %s %s\n", error->method->file, error->line, error->method->type, error->method->name);
}

"---- the list, for people ----"

FlatOptimizer printOn: aStream
[
    root code printOn: aStream.
    instructions doWithIndex: [:each :i | aStream print: i; tab.  each printOn: aStream.  aStream nl]
]

OptInstruction printOn: aStream
[
    super printOn: aStream.
    aStream space; print: position; nextPutAll: '  '; print: self writes asArray; nextPutAll: ' := '; print: self reads asArray
]

OptFlat printOn: aStream	[ super printOn: aStream.  aStream space; nextPutAll: name asString ]
OptInteger printOn: aStream	[ super printOn: aStream.  aStream space; nextPutAll: operator asString ]
OptLabel printOn: aStream	[ super printOn: aStream.  states isNil ifFalse: [aStream space; print: states] ]
OptConstant printOn: aStream	[ aStream nextPutAll: 'constant' ]
OptObject printOn: aStream	[ aStream nextPutAll: (family == nil ifTrue: ['object'] ifFalse: ['known']) ]
