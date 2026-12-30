{ import: FlatCode }
{ import: JoltFunction }
{ import: JoltCompiler }

{ include <setjmp.h> }
{ include <stddef.h> }

"I translate the flat form into a tree of Jolt instructions.

 All locations of a function are one block of words in its stack frame.  Each operation reads its
 operands from there, and writes its result there.  So at the start of an operation, the state of
 the function is complete in this block, and other code can continue from it."

"One word of a JoltLocal.  It answers what the machine asks from a variable."

JoltWord : Object ( local index )

JoltWord in: aLocal at: anInteger	[ self := self new.  local := aLocal.  index := anInteger ]
JoltWord base				[ ^local base ]
JoltWord offset				[ ^index * 8 + local offset ]
JoltWord address			[ ^ADDRLP4 arg: self ]


FlatTranslator : Object (
    code		"a FlatCode"
    compiler		"gets the errors"
    function		"a JoltFunction"
    frame		"the JoltLocal with all locations"
    active home		"the struct bn_frame and the struct bn_home"
    scratch
    position		"of the next word in the code"
    labels		"Dictionary from positions"
)

FlatTranslator translate: aFlatCode for: aCompiler
[
    self := self new.
    code := aFlatCode.
    compiler := aCompiler.
    function := JoltFunction new.
    labels := Dictionary new.
    self findLabels; prologue; body.
    ^function
]

FlatTranslator findLabels
[
    code instructionsDo: [:start :operation |
	operation second doWithIndex: [:kind :index |
	    kind = $p ifTrue: [| target |
		target := code words at: start + index.
		labels at: target ifAbsent: [labels at: target put: JoltLabel new]]]]
]

"---- parts ----"

"The sizes and places in the structs of the kernel."

{
  #define WORDS(TYPE)		return bn_integer((sizeof(TYPE) + 7) / 8)
  #define OFFSET(TYPE, FIELD)	return bn_integer(offsetof(TYPE, FIELD))
}

FlatTranslator frameWords	{ WORDS(struct bn_frame); }
FlatTranslator homeWords	{ WORDS(struct bn_home); }
FlatTranslator lineOffset	{ OFFSET(struct bn_frame, line); }
FlatTranslator jumpOffset	{ OFFSET(struct bn_home, jump); }
FlatTranslator resultOffset	{ OFFSET(struct bn_home, result); }
FlatTranslator serialOffset	{ OFFSET(struct bn_home, serial); }
FlatTranslator valueOffset	{ OFFSET(struct bn_assoc, value); }
FlatTranslator delegateOffset	{ OFFSET(struct bn_vtable, delegate); }
FlatTranslator elementsOffset	{ OFFSET(struct bn_vector, elements); }
FlatTranslator dataOffset	{ OFFSET(struct bn_block, closure.data); }
FlatTranslator outerOffset	{ OFFSET(struct bn_block, outer); }
FlatTranslator stateOffset	{ OFFSET(struct bn_block, state); }
FlatTranslator homeOffset	{ OFFSET(struct bn_block, home); }
FlatTranslator blockSerialOffset { OFFSET(struct bn_block, serial); }

"In some systems setjmp is a macro, so this is the function that belongs to the longjmp in the kernel."

FlatTranslator setjmpAddress
{
#if defined(__APPLE__)
  return bn_integer((int64_t)(intptr_t)setjmp);
#else
  return bn_integer((int64_t)(intptr_t)_setjmp);
#endif
}

FlatTranslator integer: n		[ ^function integer: n ]
FlatTranslator object: o		[ ^function object: o ]
FlatTranslator add: insn		[ ^function add: insn ]
FlatTranslator addressAt: location	[ ^(JoltWord in: frame at: location) address ]
FlatTranslator at: location		[ ^INDIRI8 lhs: (self addressAt: location) ]
FlatTranslator at: location put: insn	[ ^self add: (ASGNI8 lhs: insn rhs: (self addressAt: location)) dropped ]
FlatTranslator storeWord: insn at: base offset: n	[ ^self add: (ASGNI8 lhs: insn rhs: (ADDI4 lhs: base rhs: (self integer: n))) dropped ]

FlatTranslator call: name with: arguments	"a function of the kernel"
[
    ^function call: (function symbol: name) with: arguments
]

FlatTranslator run: name with: insn		[ self add: (self call: name with: (Array with: insn)) dropped ]

FlatTranslator collect: count with: aBlock
[
    | all |
    all := OrderedCollection new.
    count timesRepeat: [all add: aBlock value].
    ^all
]

"---- the start and the end ----"

FlatTranslator prologue
[
    | parameters info |
    parameters := self collect: code firstTemporary with: [function parameter].
    frame   := function localWords: code size.
    active  := function localWords: self frameWords.
    scratch := function local.
    code hasHome ifTrue: [home := function localWords: self homeWords].
    parameters doWithIndex: [:parameter :index | self at: index - 1 put: parameter value].
    code firstTemporary to: code size - 1 do: [:location | self at: location put: (self object: nil)].
    code nextLocation notNil ifTrue: [self at: code nextLocation put: (self integer: code arity)].
    info := self infoName: code name type: code typeName file: code file line: code line.
    function keep: code name; keep: code typeName; keep: code file.
    self add: (self call: 'bn_enter' with: (Array with: active address with: (self object: info))) dropped
]

FlatTranslator infoName: name type: type file: file line: line
{
  oop answer= bn_alloc(bn_vtable(bn_import("_object")), sizeof(struct bn_methodinfo));
  struct bn_methodinfo *info= (struct bn_methodinfo *)answer;
  #define TEXT(OBJECT)	((struct bn_selector *)(OBJECT))->elements
  *info= (struct bn_methodinfo){ TEXT(v_name), TEXT(v_type), TEXT(v_file), (int)bn_integerValue(v_line) };
  return answer;
}

"Each return makes the frame and the home inactive."

FlatTranslator returnSequence: insn	"insn runs before the frame becomes inactive"
[
    | block |
    block := JoltBlock new.
    block add: (scratch set: insn) dropped.
    home notNil ifTrue: [block add: (self call: 'bn_closeHome' with: (Array with: home address)) dropped].
    ^block
	add: (self call: 'bn_leave' with: (Array with: active address)) dropped;
	add: (RETI4 lhs: scratch value);
	yourself
]

FlatTranslator returnValue: insn	[ self add: (self returnSequence: insn) ]

FlatTranslator body
[
    | words |
    words := code words.
    position := 1.
    [position <= words size]
	whileTrue:
	   [| label |
	    label := labels at: position ifAbsent: [nil].
	    label notNil ifTrue: [self add: label].
	    self perform: (FlatMessages at: self next)].
    (labels at: position ifAbsent: [nil]) ifNotNil: [:last | self add: last]
]

FlatTranslator next		[ position := position + 1.  ^code words at: position - 1 ]
FlatTranslator nextValue	[ ^self at: self next ]
FlatTranslator nextLiteral	[ ^code literals at: self next ]
FlatTranslator nextLabel	[ ^labels at: self next ]

"---- the operations ----"

FlatMessages := [ FlatOperations collect: [:operation | ('x_', operation first asString) asSymbol] ]

FlatTranslator x_move		[ | to | to := self next.  self at: to put: self nextValue ]
FlatTranslator x_literal	[ | to | to := self next.  self at: to put: (self object: self nextLiteral) ]
FlatTranslator x_global		[ | to | to := self next.  self at: to put: (function load: (self object: self nextLiteral) offset: self valueOffset) ]

FlatTranslator x_setGlobal
[
    | assoc |
    assoc := self object: self nextLiteral.
    self storeWord: self nextValue at: assoc offset: self valueOffset
]

"The state vector of this function, or of a function around it."

FlatTranslator stateAt: distance
[
    | block |
    distance = 0 ifTrue: [^self at: code stateLocation].
    block := self at: 0.
    distance - 1 timesRepeat: [block := function load: block offset: self outerOffset].
    ^function load: block offset: self stateOffset
]

FlatTranslator x_state
[
    | to vector |
    to := self next.
    vector := self stateAt: self next.
    self at: to put: (function load: vector offset: self next * 8 + self elementsOffset)
]

FlatTranslator x_setState
[
    | vector offset |
    vector := self stateAt: self next.
    offset := self next * 8 + self elementsOffset.
    self storeWord: self nextValue at: vector offset: offset
]

FlatTranslator x_makeState
[
    | to |
    to := self next.
    self at: to put: (self call: 'bn_vector' with: (Array with: (self integer: self next) with: (self integer: 0)))
]

FlatTranslator x_slot
[
    | to receiver |
    to := self next.
    receiver := self nextValue.
    self at: to put: (function send: #_slotAt: to: receiver with: (Array with: (self object: self nextLiteral)))
]

FlatTranslator x_setSlot
[
    | to receiver name |
    to := self next.
    receiver := self nextValue.
    name := self object: self nextLiteral.
    self at: to put: (function send: #_slotAt:put: to: receiver with: (Array with: name with: self nextValue))
]

FlatTranslator x_send
[
    | to selector receiver count arguments closure |
    to := self next.
    selector := self nextLiteral.
    receiver := self next.
    count := self next.
    arguments := self collect: count with: [self next].
    count <= 8 ifTrue:
       [^self at: to put: (function send: selector to: (self at: receiver) with: (arguments collect: [:l | self at: l]))].
    closure := function call: (function kernel: function bindOffset) with: (Array with: (self object: selector) with: (self at: receiver)).
    self at: to put: (self apply: closure to: receiver with: arguments)
]

FlatTranslator x_sendIn
[
    | to selector vtable receiver count arguments closure |
    to := self next.
    selector := self object: self nextLiteral.
    vtable := self object: self nextLiteral.
    self next = 1 ifTrue: [vtable := function load: vtable offset: self delegateOffset].
    receiver := self next.
    count := self next.
    arguments := self collect: count with: [self next].
    closure := function call: (function kernel: function bindInOffset) with: (Array with: selector with: vtable with: (self at: receiver)).
    self at: to put: (count > 8
	ifTrue:  [self apply: closure to: receiver with: arguments]
	ifFalse: [self call: 'bn_call', count printString with:
			(OrderedCollection new add: closure; add: (self at: receiver); addAll: (arguments collect: [:l | self at: l]); yourself)])
]

FlatTranslator apply: closure to: receiver with: arguments
[
    | vector |
    vector := function localWords: arguments size.
    arguments doWithIndex: [:location :index |
	self add: (ASGNI8 lhs: (self at: location) rhs: (JoltWord in: vector at: index - 1) address) dropped].
    ^self call: 'bn_apply' with: (Array
	with: closure
	with: (self at: receiver)
	with: (self call: 'bn_vector' with: (Array with: (self integer: arguments size) with: vector address)))
]

FlatTranslator x_same		[ self choose: EQI4 ]
FlatTranslator x_different	[ self choose: NEI4 ]

FlatTranslator choose: aType
[
    | to left no end |
    to := self next.
    left := self nextValue.
    no := JoltLabel new.
    end := JoltLabel new.
    self add: (BRZ if: (aType lhs: left rhs: self nextValue) to: no);
	 at: to put: (self object: true);
	 add: (BRA to: end);
	 add: no;
	 at: to put: (self object: false);
	 add: end
]

"The same test as bn_test() in bn.h"

FlatTranslator x_branch
[
    | location condition label error other |
    location := self next.
    condition := self next = 1.
    label := self nextLabel.
    error := self nextLabel.
    other := JoltLabel new.
    self if: location is: true  goto: (condition ifTrue: [label] ifFalse: [other]);
	 if: location is: false goto: (condition ifTrue: [other] ifFalse: [label]);
	 if: location is: nil	goto: (condition ifTrue: [other] ifFalse: [label]);
	 add: (BRNZ if: (self isError: location) to: error).
    condition ifTrue: [self add: (BRA to: label)].
    self add: other
]

FlatTranslator if: location is: anObject goto: label
[
    self add: (BRNZ if: (EQI4 lhs: (self at: location) rhs: (self object: anObject)) to: label)
]

"A C function that answers an int gives 32 bits."

FlatTranslator isError: location
[
    ^ANDI4 lhs: (self call: 'bn_isError' with: (Array with: (self at: location))) rhs: (self integer: 4294967295)
]

FlatTranslator x_jump	[ self add: (BRA to: self nextLabel) ]

FlatTranslator x_skip
[
    | location |
    location := self next.
    self add: (BRZ if: (self isError: location) to: self nextLabel)
]

FlatTranslator x_check	[ self add: (self call: 'bn_check' with: #()) dropped ]
FlatTranslator x_return	[ self returnValue: self nextValue ]

FlatTranslator x_returnHome
[
    self returnValue: (self call: 'bn_return' with: (Array
	with: (function load: (self at: 0) offset: self homeOffset)
	with: (function load: (self at: 0) offset: self blockSerialOffset)
	with: self nextValue))
]

"The block gets its FlatCode as its data, which keeps the machine code in memory."

FlatTranslator x_block
[
    | to block flags place serial |
    to := self next.
    block := self nextLiteral.
    flags := self next.
    place := self integer: 0.
    serial := self integer: 0.
    (flags bitAnd: BlockHome) = 0 ifFalse: [place := home address.  serial := function load: home address offset: self serialOffset].
    (flags bitAnd: BlockHomes) = 0
	ifFalse:
	   [place := function load: (self at: 0) offset: self homeOffset.
	    serial := function load: (self at: 0) offset: self blockSerialOffset].
    self at: to put: (self call: 'bn_block' with:
       (OrderedCollection new
	    add: (self integer: block machineCode address);
	    add: (self integer: block arity);
	    add: ((flags bitAnd: BlockOuter) = 0 ifTrue: [self object: nil] ifFalse: [self at: 0]);
	    add: ((flags bitAnd: BlockState) = 0 ifTrue: [self object: nil] ifFalse: [self at: code stateLocation]);
	    add: place;
	    add: serial;
	    yourself)).
    self storeWord: (self object: block) at: (self at: to) offset: self dataOffset
]

FlatTranslator x_line
[
    self add: (ASGNI4 lhs: (self integer: self next) rhs: (ADDI4 lhs: active address rhs: (self integer: self lineOffset))) dropped
]

FlatTranslator x_openHome
[
    | first |
    first := JoltLabel new.
    self run: 'bn_openHome' with: home address;
	 add: (BRZ if: (ANDI4
			    lhs: (function call: (self integer: self setjmpAddress) with: (Array with: (ADDI4 lhs: home address rhs: (self integer: self jumpOffset))))
			    rhs: (self integer: 4294967295))
		    to: first);
	 returnValue: (function load: home address offset: self resultOffset);
	 add: first
]

"A missing argument is nil."

FlatTranslator x_argument
[
    | to vector index |
    to := self next.
    vector := self next.
    index := self next.
    self at: to putElementOf: vector index: [self integer: index]
]

FlatTranslator x_nextArgument
[
    | to vector next |
    to := self next.
    vector := self next.
    next := self next.
    self at: to putElementOf: vector index: [self at: next].
    self at: next put: (ADDI4 lhs: (self at: next) rhs: (self integer: 1))
]

FlatTranslator at: to putElementOf: vector index: aBlock
[
    | none end |
    none := JoltLabel new.
    end := JoltLabel new.
    self add: (BRZ if: (LTI4 lhs: aBlock value rhs: (function load: (self at: vector) offset: 0)) to: none);
	 at: to put: (function
			load: (ADDI4 lhs: (self at: vector) rhs: (MULI4 lhs: aBlock value rhs: (self integer: 8)))
			offset: self elementsOffset);
	 add: (BRA to: end);
	 add: none;
	 at: to put: (self object: nil);
	 add: end
]

"---- Jolt code in a method ----"

FlatTranslator x_jolt	[ self nextLiteral translateIn: self ]

FlatTranslator function		[ ^function ]
FlatTranslator error: message at: aPosition	[ ^compiler error: message at: aPosition ]

FlatTranslator addressOfGlobal: index
[
    ^ADDI4 lhs: (self object: (code literals at: index)) rhs: (self integer: self valueOffset)
]

FlatTranslator addressOfState: distance offset: offset
[
    ^ADDI4 lhs: (self stateAt: distance) rhs: (self integer: offset * 8 + self elementsOffset)
]


"The forms between { and }, with the places of the variables."

LiveJolt : Object ( forms places position )

LiveJolt forms: anArray places: aDictionary position: aPosition
[
    self := self new.
    forms := anArray.
    places := aDictionary.
    position := aPosition.
]

LiveJolt translateIn: aTranslator
[
    | scope |
    scope := JoltScope withOuter: nil.
    places keysAndValuesDo: [:name :place | scope at: name put: (LiveJoltVariable place: place in: aTranslator)].
    [(LiveJoltCompiler for: aTranslator scope: scope) translateForms: forms]
	onError: [:error | ^aTranslator error: error message asString at: position]
]

LiveJoltVariable : Object ( place translator )

LiveJoltVariable place: aPlace in: aTranslator	[ self := self new.  place := aPlace.  translator := aTranslator ]
LiveJoltVariable address			[ ^place addressIn: translator ]


"A return must make the frame of the method inactive."

LiveJoltCompiler : JoltCompiler ( translator )

LiveJoltCompiler for: aTranslator scope: aScope
[
    self := super for: aTranslator function scope: aScope.
    translator := aTranslator.
]

LiveJoltCompiler translateForms: forms
[
    forms do: [:form | function add: (self translate: form) dropped].
    self finish
]

LiveJoltCompiler return: form
[
    self check: form size: 0 to: 1.
    ^translator returnSequence: (form size = 1 ifTrue: [function object: nil] ifFalse: [self value: form second])
]
