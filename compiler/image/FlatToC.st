{ import: FlatCode }

"I write the flat form of a function as a C function, for an image.  A location is the C variable l_N,
 the place of an operation is the label p_N, and a literal is a word in the data of the image."

FlatToC : Object (
    code	"a FlatCode"
    name	"of the C function"
    table	"a String: the C expression for the elements of the literals"
    info	"a String: the C expression for the struct bn_flat"
    out position operands
)

FlatToC canTranslate: aFlatCode		"Jolt code has no form in C"
[
    aFlatCode instructionsDo: [:at :operation | operation first == #jolt ifTrue: [^false]].
    ^true
]

FlatToC write: aFlatCode named: aString literals: tableText flat: flatText on: aStream
[
    self := self new.
    code := aFlatCode.
    name := aString.
    table := tableText.
    info := flatText.
    out := aStream.
    self start; body; end
]

FlatToC l: location	[ ^'l_', location printString ]
FlatToC at: index	[ ^code words at: position + index ]		"an operand of the operation"
FlatToC local: index	[ ^self l: (self at: index) ]
FlatToC literal: index	[ ^table, '[', (index - 1) printString, ']' ]
FlatToC k: index	[ ^self literal: (self at: index) ]
FlatToC line: text	[ out nextPutAll: '  '; nextPutAll: text; nl ]
FlatToC set: text	[ self line: (self local: 1), '= ', text, ';' ]
FlatToC n: index	[ ^(self at: index) printString ]

"---- the start and the end ----"

FlatToC start
[
    out nextPutAll: '\noop '; nextPutAll: name; nextPutAll: '(oop l_0, oop l_1'.
    2 to: code firstTemporary - 1 do: [:location | out nextPutAll: ', oop '; nextPutAll: (self l: location)].
    out nextPutAll: ')\n{\n'.
    self line: 'struct bn_frame _frame __attribute__((cleanup(bn_leave)));';
	 line: 'if (!bn_begin(&_frame, &', info, '->info)) return bn_fullStack();'.
    code firstTemporary to: code size - 1 do: [:location |
	location = code nextLocation
	    ifTrue:  [self line: 'size_t ', (self l: location), '= ', code arity printString, ';']
	    ifFalse: [self line: 'oop ', (self l: location), '= bn_nil;']].
    code hasHome ifTrue: [self line: 'struct bn_home _home __attribute__((cleanup(bn_closeHome)));']
]

FlatToC end
[
    self line: 'return bn_fail("badCode", "the end of the flat code", bn_nil, bn_nil);'.
    out nextPutAll: '}\n'
]

FlatToC body
[
    | targets |
    targets := Set new.
    code instructionsDo: [:start :operation |
	operation second doWithIndex: [:kind :index | kind = $p ifTrue: [targets add: (code words at: start + index)]]].
    code instructionsDo: [:start :operation |
	position := start.
	(targets includes: start) ifTrue: [out nextPutAll: ' p_', start printString, ':;\n'].
	self perform: ('c_', operation first asString) asSymbol].
    (targets includes: code words size + 1) ifTrue: [out nextPutAll: ' p_', (code words size + 1) printString, ':;\n']
]

"---- the operations: see kernel/flat.c ----"

FlatToC c_move		[ self set: (self local: 2) ]
FlatToC c_literal	[ self set: (self k: 2) ]
FlatToC c_global	[ self set: '((struct bn_assoc *)', (self k: 2), ')->value' ]
FlatToC c_setGlobal	[ self line: '((struct bn_assoc *)', (self k: 1), ')->value= ', (self local: 2), ';' ]

FlatToC state: distance at: offset
[
    | vector |
    distance = 0
	ifTrue: [vector := self l: code stateLocation]
	ifFalse:
	   [vector := 'l_0'.
	    distance - 1 timesRepeat: [vector := '((struct bn_block *)', vector, ')->outer'].
	    vector := '((struct bn_block *)', vector, ')->state'].
    ^'((struct bn_vector *)', vector, ')->elements[', offset printString, ']'
]

FlatToC c_state		[ self set: (self state: (self at: 2) at: (self at: 3)) ]
FlatToC c_setState	[ self line: (self state: (self at: 1) at: (self at: 2)), '= ', (self local: 3), ';' ]
FlatToC c_makeState	[ self set: 'bn_vector(', (self n: 2), ', 0)' ]

FlatToC c_slot
[
    self line: '{ static struct bn_place *_site= &bn_noPlace;  ', (self local: 1), '= bn_slot(&_site, s_slotAt_, ', (self local: 2), ', ',
	(self k: 3), '); }'
]

FlatToC c_setSlot
[
    self line: '{ static struct bn_place *_site= &bn_noPlace;  ', (self local: 1), '= bn_setSlot(&_site, s_slotAt_put_, ', (self local: 2),
	', ', (self k: 3), ', ', (self local: 4), '); }'
]

"The arguments have their number before them.  The answer is ', a, b'."

FlatToC argumentsAt: index
[
    | text |
    text := ''.
    1 to: (self at: index) do: [:i | text := text, ', ', (self local: index + i)].
    ^text
]

FlatToC apply: closure to: receiver at: index
[
    | arguments |
    arguments := self argumentsAt: index.
    self set: 'bn_apply(', closure, ', ', receiver, ', bn_vector(', (self n: index), ', (oop[]){ ',
	(arguments copyFrom: 3 to: arguments size), ' }))'
]

FlatToC c_send
[
    | count rest |
    count := self at: 4.
    count > 8 ifTrue: [^self apply: 'bn.bind(', (self k: 2), ', ', (self local: 3), ')' to: (self local: 3) at: 4].
    rest := (self k: 2), ', ', (self local: 3), (self argumentsAt: 4), ')'.
    count > 3 ifTrue: [^self set: 'bn.send', count printString, '(', rest].
    self line: '{ static struct bn_entry *_site= &bn_noEntry;  ', (self local: 1), '= bn_site', count printString, '(&_site, ', rest, '; }'
]

FlatToC c_sendIn
[
    | vtable closure |
    vtable := self k: 3.
    (self at: 4) = 1 ifTrue: [vtable := '((struct bn_vtable *)', vtable, ')->delegate'].
    closure := 'bn.bindIn(', (self k: 2), ', ', vtable, ', ', (self local: 5), ')'.
    (self at: 6) > 8 ifTrue: [^self apply: closure to: (self local: 5) at: 6].
    self set: 'bn_call', (self n: 6), '(', closure, ', ', (self local: 5), (self argumentsAt: 6), ')'
]

FlatToC c_same		[ self set: 'bn_boolean(', (self local: 2), ' == ', (self local: 3), ')' ]
FlatToC c_different	[ self set: 'bn_boolean(', (self local: 2), ' != ', (self local: 3), ')' ]

FlatToC c_branch
[
    self line: '{ int _test= bn_test(', (self local: 1), ');  if (_test < 0) goto p_', (self n: 4), ';  if (_test == ', (self n: 2),
	') goto p_', (self n: 3), '; }'
]

FlatToC c_jump		[ self line: 'goto p_', (self n: 1), ';' ]
FlatToC c_skip		[ self line: 'if (!bn_isError(', (self local: 1), ')) goto p_', (self n: 2), ';' ]
FlatToC c_check		[ self line: 'bn_check();' ]
FlatToC c_line		[ self line: '_frame.line= ', (self n: 1), ';' ]
FlatToC c_return	[ self line: 'return ', (self local: 1), ';' ]

FlatToC c_returnHome
[
    self line: 'return bn_return(((struct bn_block *)l_0)->home, ((struct bn_block *)l_0)->serial, ', (self local: 1), ');'
]

FlatToC c_openHome
[
    self line: 'bn_openHome(&_home);'; line: 'if (_setjmp(_home.jump)) return _home.result;'
]

FlatToC c_block
[
    | inner flags place serial |
    inner := '((struct bn_flat *)', (self k: 2), ')'.
    flags := self at: 3.
    place := serial := '0'.
    (flags bitAnd: BlockHome) = 0 ifFalse: [place := '&_home'.  serial := '_home.serial'].
    (flags bitAnd: BlockHomes) = 0
	ifFalse: [place := '((struct bn_block *)l_0)->home'.  serial := '((struct bn_block *)l_0)->serial'].
    self set: 'bn_block(', inner, '->code, ', inner, '->arity, ',
	((flags bitAnd: BlockOuter) = 0 ifTrue: ['bn_nil'] ifFalse: ['l_0']), ', ',
	((flags bitAnd: BlockState) = 0 ifTrue: ['bn_nil'] ifFalse: [self l: code stateLocation]), ', ', place, ', ', serial, ')'.
    self line: '((struct bn_closure *)', (self local: 1), ')->data= ', (self k: 2), ';'
]

FlatToC elementOf: vector at: index
[
    vector := '((struct bn_vector *)', vector, ')'.
    ^index, ' < ', vector, '->size ? ', vector, '->elements[', index, '] : bn_nil'
]

FlatToC c_argument	[ self set: (self elementOf: (self local: 2) at: (self n: 3)) ]

FlatToC c_nextArgument
[
    self set: (self elementOf: (self local: 2) at: (self local: 3)); line: '++', (self local: 3), ';'
]
