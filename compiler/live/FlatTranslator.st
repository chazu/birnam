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
    entry		"the bn_entry or the bn_place of the current operation"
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
FlatTranslator contextOffset	{ OFFSET(struct bn_frame, context); }
FlatTranslator callerOffset	{ OFFSET(struct bn_frame, caller); }
FlatTranslator activeOffset	{ OFFSET(struct bn_context, frame); }
FlatTranslator limitOffset	{ OFFSET(struct bn_context, limit); }
FlatTranslator closureOffset	{ OFFSET(struct bn_entry, closure); }
FlatTranslator methodOffset	{ OFFSET(struct bn_entry, method); }
FlatTranslator placeOffset	{ OFFSET(struct bn_place, offset); }
FlatTranslator outerOffset	{ OFFSET(struct bn_block, outer); }
FlatTranslator stateOffset	{ OFFSET(struct bn_block, state); }
FlatTranslator homeOffset	{ OFFSET(struct bn_block, home); }
FlatTranslator blockSerialOffset { OFFSET(struct bn_block, serial); }

"_setjmp does not save the signal mask, so it makes no system call."

FlatTranslator setjmpAddress	{ return bn_integer((int64_t)(intptr_t)_setjmp); }

FlatTranslator activeAddress		[ ^active address ]		"of the struct bn_frame"
FlatTranslator homeAddress		[ ^home address ]		"of the struct bn_home"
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
    | parameters info start |
    parameters := self collect: code firstTemporary with: [function parameter].
    frame   := function localWords: code size.
    active  := function localWords: self frameWords.
    scratch := function local.
    entry := function local.
    parameters doWithIndex: [:parameter :index | self at: index - 1 put: parameter value].
    code firstTemporary to: code size - 1 do: [:location | self at: location put: (self object: nil)].
    code nextLocation notNil ifTrue: [self at: code nextLocation put: (self integer: code arity)].
    info := self infoName: code name type: code typeName file: code file line: code line.
    function keep: code name; keep: code typeName; keep: code file.
    start := JoltLabel new.
    self add: (BRNZ if: (self truth: (self call: 'bn_begin' with: (Array with: self activeAddress with: (self object: info)))) to: start);
	 returnValue: (self call: 'bn_fullStack' with: #());
	 add: start.
    code hasHome ifTrue: [home := function localWords: self homeWords]
]

FlatTranslator truth: insn	"a C function that answers an int gives 32 bits"
[
    ^ANDI4 lhs: insn rhs: (self integer: 4294967295)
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
    home notNil ifTrue: [block add: (self call: 'bn_closeHome' with: (Array with: self homeAddress)) dropped].
    ^block
	add: (ASGNI8			"bn_leave()"
		lhs: (function load: self activeAddress offset: self callerOffset)
		rhs: (ADDI4 lhs: (function load: self activeAddress offset: self contextOffset) rhs: (self integer: self activeOffset))) dropped;
	add: (RETI4 lhs: scratch value);
	yourself
]

FlatTranslator returnValue: insn	[ self add: (self returnSequence: insn) ]

"The kernel's interpreter continues this call.  It uses the same locations, frame and home."

FlatTranslator continueInInterpreter
[
    self returnValue: (self call: 'bn_run' with:
	(OrderedCollection new
	    add: (function load: (self at: 0) offset: self dataOffset);
	    add: (self addressAt: 0);
	    add: self activeAddress;
	    add: (home isNil ifTrue: [self integer: 0] ifFalse: [self homeAddress]);
	    add: (self integer: position);
	    yourself))
]

"For tests: if this is a number n, each function leaves its machine code before the operation n.  A
 shorter function starts to count again.  A home must be open first."

FlatLeave := [ nil ]

FlatTranslator leavePosition
[
    | positions |
    FlatLeave isNil ifTrue: [^0].
    positions := OrderedCollection new.
    code instructionsDo: [:start :operation |
	operation first == #openHome ifTrue: [positions := OrderedCollection new] ifFalse: [positions add: start]].
    positions isEmpty ifTrue: [^0].
    ^positions at: FlatLeave - 1 \\ positions size + 1
]

FlatTranslator body
[
    | words leave |
    words := code words.
    leave := self leavePosition.
    position := 1.
    [position <= words size]
	whileTrue:
	   [| label |
	    label := labels at: position ifAbsent: [nil].
	    label notNil ifTrue: [self add: label].
	    position = leave ifTrue: [self continueInInterpreter].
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

"---- sites ----"

"A site is a word that points to an entry of the kernel's cache.  If the first word of the entry is
 the vtable of the receiver, the entry is correct.  Then the code calls the method, or reads the
 slot, without a search."

FlatTranslator newSite: name
[
    ^function addressOf: (function keep: (self siteWith: (function symbolNamed: name)))
]

FlatTranslator siteWith: address
{
  oop site= bn_alloc(bn_vtable(bn_import("_object")), sizeof(oop));
  *(int64_t *)site= bn_integerValue(v_address);
  return site;
}

FlatTranslator site: address
[
    self add: (entry set: (function load: (self integer: address) offset: 0)) dropped
]

FlatTranslator ifNot: receiver hasEntryGoto: slow
[
    self add: (BRZ if: (self at: receiver) to: slow).
    self ifNotEntryOf: (function load: (self at: receiver) offset: -8) goto: slow
]

FlatTranslator ifNotEntryOf: vtable goto: slow
[
    self add: (BRNZ if: (NEI4 lhs: (function load: entry value offset: 0) rhs: vtable) to: slow)
]

FlatTranslator vtableOf: receiver	[ ^self call: 'bn_vtable' with: (Array with: (self at: receiver)) ]

FlatTranslator placeIn: receiver	"the address of the slot"
[
    ^ADDI4 lhs: (self at: receiver) rhs: (SHLI4 lhs: (function load: entry value offset: self placeOffset) rhs: (self integer: 3))
]

FlatTranslator slot: receiver name: name fast: aBlock slow: anotherBlock
[
    | site slow end |
    slow := JoltLabel new.
    end := JoltLabel new.
    site := self newSite: 'bn_noPlace'.
    self site: site; ifNot: receiver hasEntryGoto: slow.
    aBlock value.
    self add: (BRA to: end);
	 add: slow;
	 add: (self call: 'bn_fillPlace' with: (Array with: (self integer: site) with: (self at: receiver) with: (self object: name))) dropped.
    anotherBlock value.
    self add: end
]

FlatTranslator x_slot
[
    | to receiver name |
    to := self next.
    receiver := self next.
    name := self nextLiteral.
    self slot: receiver name: name
	 fast: [self at: to put: (INDIRI8 lhs: (self placeIn: receiver))]
	 slow: [self at: to put: (function send: #_slotAt: to: (self at: receiver) with: (Array with: (self object: name)))]
]

FlatTranslator x_setSlot
[
    | to receiver name from |
    to := self next.
    receiver := self next.
    name := self nextLiteral.
    from := self next.
    self slot: receiver name: name
	 fast: [self add: (ASGNI8 lhs: (self at: from) rhs: (self placeIn: receiver)) dropped;
		     at: to put: (self at: from)]
	 slow: [self at: to put: (function send: #_slotAt:put: to: (self at: receiver) with: (Array with: (self object: name) with: (self at: from)))]
]

FlatTranslator callEntryFor: receiver with: arguments
[
    ^function call: (function load: entry value offset: self methodOffset)
	      with: (OrderedCollection new
			add: (function load: entry value offset: self closureOffset);
			add: (self at: receiver);
			addAll: (arguments collect: [:location | self at: location]);
			yourself)
]

FlatTranslator fill: site selector: selector vtable: vtable count: count
[
    self add: (self call: 'bn_fill' with:
	(Array with: (self integer: site) with: (self object: selector) with: vtable with: (self integer: count))) dropped
]

FlatTranslator x_send
[
    | to selector receiver count arguments closure site slow end |
    to := self next.
    selector := self nextLiteral.
    receiver := self next.
    count := self next.
    arguments := self collect: count with: [self next].
    count > 8 ifTrue:
       [closure := function call: (function kernel: function bindOffset) with: (Array with: (self object: selector) with: (self at: receiver)).
	^self at: to put: (self apply: closure to: receiver with: arguments)].
    slow := JoltLabel new.
    end := JoltLabel new.
    site := self newSite: 'bn_noEntry'.
    self site: site;
	 ifNot: receiver hasEntryGoto: slow;
	 at: to put: (self callEntryFor: receiver with: arguments);
	 add: (BRA to: end);
	 add: slow;
	 fill: site selector: selector vtable: (self vtableOf: receiver) count: count;
	 at: to put: (function send: selector to: (self at: receiver) with: (arguments collect: [:l | self at: l]));
	 add: end
]

"The search starts at a vtable that does not depend on the receiver."

FlatTranslator x_sendIn
[
    | to selector type isSuper receiver count arguments closure site slow end vtable |
    to := self next.
    selector := self nextLiteral.
    type := self nextLiteral.
    isSuper := self next = 1.
    receiver := self next.
    count := self next.
    arguments := self collect: count with: [self next].
    vtable := [isSuper ifTrue: [function load: (self object: type) offset: self delegateOffset] ifFalse: [self object: type]].
    closure := [function call: (function kernel: function bindInOffset) with: (Array with: (self object: selector) with: vtable value with: (self at: receiver))].
    count > 8 ifTrue: [^self at: to put: (self apply: closure value to: receiver with: arguments)].
    slow := JoltLabel new.
    end := JoltLabel new.
    site := self newSite: 'bn_noEntry'.
    self site: site;
	 ifNotEntryOf: vtable value goto: slow;
	 at: to put: (self callEntryFor: receiver with: arguments);
	 add: (BRA to: end);
	 add: slow;
	 fill: site selector: selector vtable: vtable value count: count;
	 at: to put: (self call: 'bn_call', count printString with:
	    (OrderedCollection new add: closure value; add: (self at: receiver); addAll: (arguments collect: [:l | self at: l]); yourself));
	 add: end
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

FlatTranslator isError: location	[ ^self truth: (self call: 'bn_isError' with: (Array with: (self at: location))) ]

FlatTranslator x_jump	[ self add: (BRA to: self nextLabel) ]

FlatTranslator x_skip
[
    | location |
    location := self next.
    self add: (BRZ if: (self isError: location) to: self nextLabel)
]

"The limit is an address, or a word with all bits set.  The shift makes both positive."

FlatTranslator x_check
[
    | limit fast |
    fast := JoltLabel new.
    limit := function load: (function load: self activeAddress offset: self contextOffset) offset: self limitOffset.
    self add: (BRNZ if: (GEI4 lhs: self activeAddress rhs: (SHRU4 lhs: limit rhs: (self integer: 1))) to: fast);
	 add: (self call: 'bn_check' with: #()) dropped;
	 add: fast
]
FlatTranslator x_return	[ self returnValue: self nextValue ]

FlatTranslator x_returnHome
[
    self returnValue: (self call: 'bn_return' with: (Array
	with: (function load: (self at: 0) offset: self homeOffset)
	with: (function load: (self at: 0) offset: self blockSerialOffset)
	with: self nextValue))
]

"The block gets its _flat as its data, which keeps the machine code in memory."

FlatTranslator x_block
[
    | to block flags place serial |
    to := self next.
    block := self nextLiteral.		"a _flat"
    flags := self next.
    place := self integer: 0.
    serial := self integer: 0.
    (flags bitAnd: BlockHome) = 0 ifFalse: [place := self homeAddress.  serial := function load: self homeAddress offset: self serialOffset].
    (flags bitAnd: BlockHomes) = 0
	ifFalse:
	   [place := function load: (self at: 0) offset: self homeOffset.
	    serial := function load: (self at: 0) offset: self blockSerialOffset].
    self at: to put: (self call: 'bn_block' with:
       (OrderedCollection new
	    add: (function load: (self object: block) offset: 0);
	    add: (self integer: (self arityOf: block));
	    add: ((flags bitAnd: BlockOuter) = 0 ifTrue: [self object: nil] ifFalse: [self at: 0]);
	    add: ((flags bitAnd: BlockState) = 0 ifTrue: [self object: nil] ifFalse: [self at: code stateLocation]);
	    add: place;
	    add: serial;
	    yourself)).
    self storeWord: (self object: block) at: (self at: to) offset: self dataOffset
]

FlatTranslator arityOf: aFlat	{ return bn_integer(((struct bn_flat *)v_aFlat)->arity); }

FlatTranslator x_line
[
    self add: (ASGNI4 lhs: (self integer: self next) rhs: (ADDI4 lhs: self activeAddress rhs: (self integer: self lineOffset))) dropped
]

FlatTranslator x_openHome
[
    | first |
    first := JoltLabel new.
    self run: 'bn_openHome' with: self homeAddress;
	 add: (BRZ if: (self truth: (function
			    call: (self integer: self setjmpAddress)
			    with: (Array with: (ADDI4 lhs: self homeAddress rhs: (self integer: self jumpOffset)))))
		    to: first);
	 returnValue: (function load: self homeAddress offset: self resultOffset);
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

"The literal is a closure for the interpreter.  Its data is the LiveJolt."

FlatTranslator x_jolt			[ (self dataOf: self nextLiteral) translateIn: self ]
FlatTranslator dataOf: aClosure		{ return ((struct bn_closure *)v_aClosure)->data; }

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

LiveJolt : Object ( forms places position machineCode )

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

"The interpreter calls the same Jolt code as a function.  The arguments are the closure that runs and
 the address of the locations.  The answer is 0, or the object of a (return)."

LiveJolt closureFor: aCode compiler: aCompiler
[
    | code |
    code := (JoltFragment for: aCode compiler: aCompiler) translate: self.
    ^self closure: code address data: self keeping: code
]

"An image contains the forms, and the code is made again when it is loaded."

LiveJolt _writeCodeOf: aClosure on: anImage	[ ^anImage integer: 0 ]

FlatCode _writeOn: anImage
[
    literals notNil ifTrue: [self joltClosures isEmpty ifFalse: [anImage atLoad: self]].
    ^super _writeOn: anImage
]

FlatCode joltClosures
[
    | all |
    all := OrderedCollection new.
    self instructionsDo: [:position :operation |
	operation first == #jolt ifTrue: [all add: (literals at: (words at: position + 1))]].
    ^all
]

FlatCode _loaded
[
    self joltClosures do: [:closure | (self dataOf: closure) install: self in: closure]
]

FlatCode dataOf: aClosure			{ return ((struct bn_closure *)v_aClosure)->data; }

LiveJolt install: aCode in: aClosure
[
    machineCode := (JoltFragment for: aCode compiler: nil) translate: self.
    self setCode: machineCode address in: aClosure
]

LiveJolt setCode: address in: aClosure
{ ((struct bn_closure *)v_aClosure)->method= (bn_code)(intptr_t)bn_integerValue(v_address); }

LiveJolt closure: address data: anObject keeping: aJoltCode
[
    machineCode := aJoltCode.
    { oop closure= bn_closure0(0, v_anObject);
      ((struct bn_closure *)closure)->method= (bn_code)(intptr_t)bn_integerValue(v_address);
      return closure; }
]


JoltFragment : FlatTranslator ( locations )

JoltFragment for: aCode compiler: aCompiler
[
    self := self new.
    code := aCode.
    compiler := aCompiler.
    function := JoltFunction new.
]

JoltFragment translate: aLiveJolt
[
    function parameter.
    locations := function parameter.
    aLiveJolt translateIn: self.
    self add: (RETI4 lhs: (self integer: 0)).
    ^function install
]

JoltFragment addressAt: location	[ ^ADDI4 lhs: locations value rhs: (self integer: location * 8) ]
JoltFragment returnSequence: insn	[ ^RETI4 lhs: insn ]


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


"---- machine code for functions that run often ----"

"The kernel's interpreter asks for it.  Position 0 is the start of the function.  Another position is in
 a loop."

FlatCode _codeAt: position
[
    | code |
    position = 0
	ifTrue:
	   [code := (FlatTranslator translate: self for: nil) install.
	    code == nil ifTrue: [^nil].
	    machineCode := code.
	    ^self setCode: code address in: flat].
    loops == nil ifTrue: [loops := Dictionary new].
    code := loops at: position ifAbsent: [nil].
    code == nil ifTrue: [loops at: position put: (code := (LoopTranslator translate: self from: position) install)].
    ^code address
]

FlatCode setCode: address in: aFlat
{
  ((struct bn_flat *)v_aFlat)->code= (bn_code)(intptr_t)bn_integerValue(v_address);
  return v_address;
}


"I make a function that continues a call that began in the interpreter.  The locations, the frame and the
 home are those of the interpreter, and it also ends the call."

LoopTranslator : FlatTranslator ( locations activeParameter homeParameter )

LoopTranslator translate: aFlatCode from: aPosition
[
    self := self new.
    code := aFlatCode.
    function := JoltFunction new.
    labels := Dictionary new.
    labels at: aPosition put: JoltLabel new.
    self findLabels; prologue; add: (BRA to: (labels at: aPosition)); body.
    ^function
]

LoopTranslator prologue
[
    locations := function parameter.
    activeParameter := function parameter.
    homeParameter := function parameter.
    scratch := function local.
    entry := function local.
    code hasHome ifTrue: [home := homeParameter]
]

LoopTranslator addressAt: location	[ ^ADDI4 lhs: locations value rhs: (self integer: location * 8) ]
LoopTranslator activeAddress		[ ^activeParameter value ]
LoopTranslator homeAddress		[ ^homeParameter value ]
LoopTranslator returnSequence: insn	[ ^RETI4 lhs: insn ]
LoopTranslator leavePosition		[ ^0 ]
