{ import: FlatCode }
{ import: Encoder }
{ import: LiteralNode }
{ import: SendNode }
{ import: DeclarationNode }

"I have the same messages as CCodeGenerator, but I write the flat form.  I do not know how to run
 it: the messages in the last part are for a type below me."

"---- the places of variables ----"

"load:from: and store:from: write the instructions for a kind of place."

FlatPlace : Object ( index offset )

FlatPlace index: i			[ self := self new.  index := i ]
FlatPlace index: i offset: o		[ self := self new.  index := i.  offset := o ]
FlatPlace index				[ ^index ]
FlatPlace offset			[ ^offset ]

FlatPlace load: l in: gen		[ gen copy: index to: l ]
FlatPlace store: l in: gen		[ gen copy: l to: index ]
FlatPlace addressIn: aTranslator	[ ^aTranslator addressAt: index ]

FlatConstantPlace : FlatPlace ()
FlatConstantPlace load: l in: gen	[ gen write: #literal with: l with: index ]

FlatGlobalPlace : FlatPlace ()
FlatGlobalPlace load: l in: gen		[ gen write: #global with: l with: index ]
FlatGlobalPlace store: l in: gen	[ gen write: #setGlobal with: index with: l ]
FlatGlobalPlace addressIn: aTranslator	[ ^aTranslator addressOfGlobal: index ]

FlatStatePlace : FlatPlace ()		"index is the distance"
FlatStatePlace  load: l in: gen		[ gen write: #state with: l with: index with: offset ]
FlatStatePlace  store: l in: gen	[ gen write: #setState with: index with: offset with: l ]
FlatStatePlace  addressIn: aTranslator	[ ^aTranslator addressOfState: index offset: offset ]


FlatGenerator : Object (
    code		"the FlatCode in construction"
    functions		"the FlatCodes.  An inner block is before the function around it"
    blockCodes		"Dictionary from tags"
    literals		"Dictionary from tags to objects"
    places		"Dictionary from the names of variables in this function"
    stack		"the location before the first value"
    scratch
    values		"the location of the parameters of a variadic method"
    labels		"Dictionary from labels to positions"
    uses		"the indexes of the words that are labels"
    lastLabel
)

FlatGenerator initialize
[
    super initialize.
    functions := OrderedCollection new.
    blockCodes := Dictionary new.
    literals := Dictionary new.
    lastLabel := 0.
]

FlatGenerator code		[ ^code ]

FlatGenerator write: name
[
    code words add: (FlatNumbers at: name)
]

FlatGenerator write: name with: a			[ self write: name.  code words add: a ]
FlatGenerator write: name with: a with: b		[ self write: name.  code words add: a; add: b ]
FlatGenerator write: name with: a with: b with: c	[ self write: name.  code words add: a; add: b; add: c ]

FlatGenerator write: name with: a with: b with: c with: d
[
    self write: name.
    code words add: a; add: b; add: c; add: d
]

FlatGenerator literal: anObject		"its index"
[
    ^code indexOfLiteral: anObject
]

FlatGenerator place: location		[ ^stack + location ]

"---- functions ----"

FlatGenerator begin: aCode
[
    code := functions add: aCode.
    places := Dictionary new.
    labels := Dictionary new.
    uses := OrderedCollection new.
    values := stack := scratch := nil.
]

FlatGenerator parameters: variables
[
    code arity: variables size.
    variables do: [:variable | places at: variable name put: code newLocation].
]

FlatGenerator beginBlock: aBlockNode in: aMethodNode
[
    self begin: (aMethodNode isNil
	ifTrue:  [FlatCode named: '[] in module' type: '' position: aBlockNode position]
	ifFalse: [FlatCode named: '[] in ', aMethodNode selector type: aMethodNode typeName position: aBlockNode position]).
    self parameters: aBlockNode arguments.
    blockCodes at: aBlockNode tag put: code
]

FlatGenerator beginMethod: aMethodNode
[
    self begin: (FlatCode named: aMethodNode selector type: aMethodNode typeName position: aMethodNode position).
    places at: 'self' put: 1.
    aMethodNode isVariadic
	ifTrue:
	   [code beVariadic; arity: aMethodNode parameters size.
	    values := code newLocation]
	ifFalse: [self parameters: aMethodNode parameters].
]

FlatGenerator beginExec: anExecNode
[
    self begin: (FlatCode named: 'module' type: '' position: anExecNode position)
]

FlatGenerator enter: tag	[]

FlatGenerator createState: scope
[
    scope hasExports ifFalse: [^self].
    code stateLocation: code newLocation.
    self write: #makeState with: code stateLocation with: scope stateSize
]

FlatGenerator declareTemporaries: temporaries
[
    temporaries do: [:temporary | temporary isFree ifFalse: [places at: temporary name put: code newLocation]]
]

"The locations of the expressions count from 1."

FlatGenerator declareStack: size
[
    scratch := code newLocation.
    stack := scratch.
    size timesRepeat: [code newLocation]
]

FlatGenerator declareVariadic: arguments
[
    arguments doWithIndex: [:argument :i |
	| location |
	location := places at: argument name put: code newLocation.
	self write: #argument with: location with: values with: i - 1].
    code nextLocation: code newLocation
]

FlatGenerator loadVararg: location
[
    self write: #nextArgument with: (self place: location) with: values with: code nextLocation
]

FlatGenerator saveArguments: arguments
[
    arguments do: [:argument |
	argument isFree ifTrue: [self write: #setState with: 0 with: argument offset with: (places at: argument name)]]
]

FlatGenerator openHome		[ code beHome.  self write: #openHome ]

FlatGenerator endFunction
[
    uses do: [:index | code words at: index put: (labels at: (code words at: index))]
]

FlatGenerator execAnswer: location
[
    location isNil ifFalse: [^self localReturn: location].
    self loadNil: 0; localReturn: 0
]

FlatGenerator debugLine: aPosition	[ self write: #line with: aPosition line ]

"---- variables ----"

FlatGenerator local: name		[ ^FlatPlace index: (places at: name) ]
FlatGenerator constant: name		[ ^FlatConstantPlace index: (self literal: (self valueOfGlobal: name)) ]
FlatGenerator global: name		[ ^FlatGlobalPlace index: (self literal: (self globalNamed: name)) ]

FlatGenerator state: scope distance: distance offset: offset
[
    ^FlatStatePlace index: distance offset: offset
]

FlatGenerator load: aPlace location: location	[ aPlace load: (self place: location) in: self ]
FlatGenerator store: aPlace location: location	[ aPlace store: (self place: location) in: self ]

FlatGenerator loadSlot: name of: aPlace location: location
[
    aPlace load: scratch in: self.
    self write: #slot with: (self place: location) with: scratch with: (self literal: name asSymbol)
]

FlatGenerator storeSlot: name of: aPlace location: location
[
    aPlace load: scratch in: self.
    self write: #setSlot with: (self place: location) with: scratch with: (self literal: name asSymbol) with: (self place: location)
]

FlatGenerator copy: from to: to
[
    from = to ifFalse: [self write: #move with: to with: from]
]

FlatGenerator move: source to: target	[ self copy: (self place: source) to: (self place: target) ]

"---- literals ----"

"The functions exist before the literals, so finishLiterals: adds the values later."

FlatGenerator loadNil: location			[ self write: #literal with: (self place: location) with: (self literal: nil) ]
FlatGenerator loadLiteral: tag location: l	[ self write: #literal with: (self place: l) with: (code literalWithTag: tag) ]
FlatGenerator declareLiteral: tag		[]
FlatGenerator initialiseLiteral: aLiteralNode	[ literals at: aLiteralNode tag put: (aLiteralNode object: self) ]
FlatGenerator initialiseBlock: aBlockNode	[]	"literalAt: makes it"

FlatGenerator literalAt: tag
[
    ^literals at: tag ifAbsent: [literals at: tag put: (self blockFor: (blockCodes at: tag))]
]

FlatGenerator finishLiterals: aCode
[
    aCode tags do: [:pair | aCode literals at: pair first put: (self literalAt: pair second)].
    aCode instructionsDo: [:position :operation |
	operation first == #block ifTrue: [self finish: (aCode words at: position + 2) in: aCode with: [:inner | inner flat]].
	operation first == #jolt  ifTrue: [self finish: (aCode words at: position + 1) in: aCode with: [:jolt | jolt closureFor: aCode compiler: self]]]
]

FlatGenerator finish: index in: aCode with: aBlock
[
    aCode literals at: index put: (aBlock value: (aCode literals at: index))
]

LiteralNode   object: gen	[ ^value ]
FloatNode     object: gen	[ ^self floatFrom: value ]
SymbolNode    object: gen	[ ^value asSymbol ]
ByteArrayNode object: gen	[ ^value asByteArray ]
ArrayNode     object: gen	[ ^value collect: [:element | gen literalAt: element tag] ]

{ include <stdlib.h> }

FloatNode floatFrom: aString	{ return bn_float(strtod(((struct bn_selector *)v_aString)->elements, 0)); }

"---- blocks ----"

FlatGenerator makeBlock: aBlockNode
[
    | outer flags |
    outer := aBlockNode scope outer.
    flags := 0.
    outer level > 1 ifTrue: [flags := flags + BlockOuter].
    outer hasExports ifTrue: [flags := flags + BlockState].
    aBlockNode scope hasHome ifTrue: [flags := flags + (outer level = 1 ifTrue: [BlockHome] ifFalse: [BlockHomes])].
    self write: #block with: (self place: aBlockNode location) with: (code literal: (blockCodes at: aBlockNode tag)) with: flags
]

"---- sends and returns ----"

FlatGenerator localReturn: location	[ self write: #return with: (self place: location) ]
FlatGenerator nonLocalReturn: location	[ self write: #returnHome with: (self place: location) ]

FlatGenerator send: aSendNode receiver: source result: target
[
    aSendNode superType isNil
	ifTrue:  [self write: #send with: (self place: target) with: (self literal: aSendNode selector asSymbol)]
	ifFalse:
	   [self write: #sendIn
		 with: (self place: target)
		 with: (self literal: aSendNode selector asSymbol)
		 with: (self literal: (self valueOfGlobal: aSendNode superType) _vtable)
		 with: (aSendNode isSuper ifTrue: [1] ifFalse: [0])].
    code words add: (self place: source); add: aSendNode arguments size.
    aSendNode arguments do: [:argument | code words add: (self place: argument location)]
]

FlatGenerator compare: operator left: left right: right
[
    self write: (operator = '==' ifTrue: [#same] ifFalse: [#different]) with: (self place: left) with: (self place: left) with: (self place: right)
]

"The variables of Jolt code are places."

FlatGenerator primitive: aNode
[
    self write: #jolt with: (code literal: (aNode variables placesIn: self))
]

"---- control flow ----"

FlatGenerator newLabel			[ ^lastLabel := lastLabel + 1 ]
FlatGenerator defineLabel: label	[ labels at: label put: code words size + 1 ]
FlatGenerator label: label		[ code words add: label.  uses add: code words size ]
FlatGenerator jump: label		[ self write: #jump; label: label ]
FlatGenerator check			[ self write: #check ]

FlatGenerator branch: location if: condition to: label error: error
[
    self write: #branch with: (self place: location) with: (condition ifTrue: [1] ifFalse: [0]).
    self label: label; label: error
]

FlatGenerator stopIfError: location with: aBlock
[
    | skip |
    skip := self newLabel.
    self write: #skip with: (self place: location).
    self label: skip.
    aBlock value: location.
    self defineLabel: skip
]

"---- the module ----"

FlatGenerator declareGlobal: name	[]
FlatGenerator findGlobal: name		[]

"---- the system that runs the code ----"

FlatGenerator globalNamed: name		[ ^self subclassResponsibility: 'globalNamed:' ]	"its _assoc"
FlatGenerator valueOfGlobal: name	[ ^self subclassResponsibility: 'valueOfGlobal:' ]
FlatGenerator error: message at: aPosition	[ ^self subclassResponsibility: 'error:at:' ]
FlatGenerator blockFor: aCode		[ ^self subclassResponsibility: 'blockFor:' ]
