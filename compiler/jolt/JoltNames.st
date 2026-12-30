{ import: JoltInstruction }
{ import: IdentityDictionary }

"The names that all Jolt code can use.  JoltDefinitions.st makes them."

"A cell is one word in memory.  Code reads it when it runs, so a new value changes all code that uses
 the name.  C variables that need the same value are links."

JoltCell : Object ( memory links )

JoltCell new
[
    self := super new.
    memory := self allocate.
    links := OrderedCollection new.
]

JoltCell allocate		{ return bn_memory(bn_import("_memory"), sizeof(int64_t)); }	"the collector looks into it"
JoltCell addressOf: aMemory	{ return bn_integer((int64_t)(intptr_t)((struct bn_memory *)v_aMemory)->address); }
JoltCell word			[ ^self addressOf: memory ]
JoltCell address		[ ^CNSTI4 arg: self word ]
JoltCell link: anInteger	[ links add: anInteger.  self at: anInteger put: self value ]

JoltCell value			[ ^self at: self word ]
JoltCell value: anInteger	[ self at: self word put: anInteger; changed ]
JoltCell changed		[ | value |  value := self value.  links do: [:each | self at: each put: value] ]

JoltCell at: address
{ return bn_integer(__atomic_load_n((int64_t *)(intptr_t)bn_integerValue(v_address), __ATOMIC_ACQUIRE)); }

JoltCell at: address put: anInteger
{ bn_change((void *)(intptr_t)bn_integerValue(v_address), (uintptr_t)bn_integerValue(v_anInteger)); }

"The value of a birnam name is in its _assoc."

JoltGlobal : Object ( place )

JoltGlobal named: aSymbol	"nil if there is none"
[
    | address |
    address := self placeOf: aSymbol.
    ^address isNil ifFalse: [self new place: address]
]

JoltGlobal place: anInteger	[ place := anInteger ]
JoltGlobal address		[ ^CNSTI4 arg: place ]
JoltGlobal placeOf: aSymbol
{
  oop assoc= bn.global(v_aSymbol, 0);
  return assoc ? bn_integer((int64_t)(intptr_t)&((struct bn_assoc *)assoc)->value) : bn_nil;
}

"A form that stands for another one.  (form (first list) (long@ list 1))"

JoltTemplate : Object ( name parameters body )

JoltTemplate name: aSymbol parameters: anArray body: aForm
[
    self := self new.
    name := aSymbol.
    parameters := anArray.
    body := aForm.
]

JoltTemplate expand: form
[
    | arguments |
    form size - 1 = parameters size ifFalse: [^self error: 'Jolt: wrong number of arguments: ', name asString].
    arguments := IdentityDictionary new.
    1 to: parameters size do: [:i | arguments at: (parameters at: i) put: (form at: i + 1)].
    ^self copy: body with: arguments
]

JoltTemplate copy: form with: arguments
[
    form isArray  ifTrue: [^form collect: [:each | self copy: each with: arguments]].
    form isSymbol ifTrue: [^arguments at: form ifAbsent: [form]].
    ^form
]

JoltNames	:= [ IdentityDictionary new ]	"Symbols and JoltCells"
JoltTemplates	:= [ IdentityDictionary new ]
