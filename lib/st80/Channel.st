{ import: Process }

"A channel gives objects from one process to another.  receive waits for an object.  send: waits until
 there is a receiver, or a free place in the buffer.  Channel new has no buffer, and Channel new: n
 has n places."

Channel : Object (
    capacity
    buffer
    senders		"triples: a Waiter, the key for its source, and the object"
    receivers		"pairs: a Waiter, and the key for its source"
    isClosed
)

Channel new		[ ^self new: 0 ]
Channel new: anInteger
[
    self := super new.
    capacity := anInteger.
    buffer := OrderedCollection new.
    senders := OrderedCollection new.
    receivers := OrderedCollection new.
    isClosed := false
]

Channel isClosed	[ ^isClosed ]
Channel size		[ ^buffer size ]	"the objects in the buffer"

"The first in the queue that still waits, or nil.  A Select can already have another choice."

Channel nextIn: queue
[
    | first |
    [queue isEmpty] whileFalse: [first := queue removeFirst.  first first isAwake ifFalse: [^first]].
    ^nil
]

"These do their work at once, and answer true, or answer false.  An _error is an object like others,
 so the object is always in an Array."

Channel offer: anArray
[
    | receiver |
    receiver := self nextIn: receivers.
    receiver isNil ifFalse: [receiver first wake: receiver second value: anArray.  ^true].
    buffer size < capacity ifTrue: [buffer addLast: anArray.  ^true].
    ^false
]

Channel take		"an Array, or nil"
[
    | array sender |
    sender := self nextIn: senders.
    sender isNil ifFalse: [sender first wake: sender second value: #sent].
    buffer isEmpty ifTrue: [^sender isNil ifFalse: [sender third]].
    array := buffer removeFirst.
    sender isNil ifFalse: [buffer addLast: sender third].
    ^array
]

Channel addSender: aWaiter key: key object: anArray	[ senders addLast: (Array with: aWaiter with: key with: anArray) ]
Channel addReceiver: aWaiter key: key			[ receivers addLast: (Array with: aWaiter with: key) ]

"---- messages for programs ----"

Channel errorClosed	{ return bn_fail("closed", "nobody can send to a closed channel", bn_nil, v_self); }

Channel send: anObject
[
    | waiter array |
    isClosed ifTrue: [^self errorClosed].
    array := Array with: anObject.
    Processes hold.
    (self offer: array)
	ifTrue:  [Processes release]
	ifFalse:
	   [waiter := Waiter new.
	    self addSender: waiter key: nil object: array.
	    waiter wait].
    (waiter notNil and: [waiter value == nil]) ifTrue: [^self errorClosed]
]

"The next object.  If the channel is closed and empty, the answer is nil, or the value of the block."

Channel receive		[ ^self receiveOr: [nil] ]

Channel receiveOr: aBlock
[
    | array waiter |
    Processes hold.
    array := self take.
    (array notNil or: [isClosed])
	ifTrue:  [Processes release]
	ifFalse:
	   [waiter := Waiter new.
	    self addReceiver: waiter key: nil.
	    waiter wait.
	    array := waiter value].
    ^array isNil ifTrue: [aBlock value] ifFalse: [array first]
]

"Give each object to the block, until the channel is closed."

Channel do: aBlock
[
    [true] whileTrue: [aBlock value: (self receiveOr: [^self])]
]

"Nobody can send any more.  Those that wait for an object get nil, and those that send get an error."

Channel close
[
    | each |
    Processes hold.
    isClosed := true.
    [(each := self nextIn: receivers) isNil] whileFalse: [each first wake: each second value: nil].
    [(each := self nextIn: senders) isNil] whileFalse: [each first wake: each second value: nil].
    Processes release
]

"---- choices ----"

"Wait for the first of several things:

    Select new
	from: a do: [:object | ...];
	to: b send: 3 do: [ ... ];
	after: 100 do: [ ... ];		(milliseconds)
	otherwise: [ ... ];		(if nothing is possible now)
	value

 The answer is the value of one of the blocks."

Select : Object ( choices otherwise time timeout )

Select new
[
    self := super new.
    choices := OrderedCollection new
]

Select from: aChannel do: aBlock		[ choices add: (Array with: aChannel with: nil with: aBlock) ]
Select to: aChannel send: anObject do: aBlock	[ choices add: (Array with: aChannel with: (Array with: anObject) with: aBlock) ]
Select after: milliseconds do: aBlock		[ time := milliseconds.  timeout := aBlock ]
Select otherwise: aBlock			[ otherwise := aBlock ]

Select value
[
    | waiter ready source |
    Processes hold.
    ready := self tryAll.
    (ready notNil or: [otherwise notNil])
	ifTrue:  [Processes release]
	ifFalse:
	   [waiter := Waiter new.
	    choices do: [:each |
		each second isNil
		    ifTrue:  [each first addReceiver: waiter key: each]
		    ifFalse: [each first addSender: waiter key: each object: each second]].
	    time isNil ifFalse: [Processes wake: waiter after: time].
	    waiter wait.
	    source := waiter source.
	    ready := source isNil ifFalse: [Array with: source with: waiter value]].
    ready isNil ifTrue: [^(otherwise isNil ifTrue: [timeout] ifFalse: [otherwise]) value].
    ^self finish: ready first with: ready second
]

"The first choice that is possible now, and its result, or nil.  The search starts at another choice
 each time, so that none waits forever."

Select tryAll
[
    | size start |
    size := choices size.
    size = 0 ifTrue: [^nil].
    start := Processes time \\ size.
    1 to: size do: [:i |
	| each channel array |
	each := choices at: start + i - 1 \\ size + 1.
	channel := each first.
	each second isNil
	    ifTrue:
	       [array := channel take.
		(array notNil or: [channel isClosed]) ifTrue: [^Array with: each with: array]]
	    ifFalse:
	       [channel isClosed ifTrue: [^Array with: each with: nil].
		(channel offer: each second) ifTrue: [^Array with: each with: #sent]]].
    ^nil
]

Select finish: choice with: result
[
    choice second isNil ifTrue: [^choice third value: (result isNil ifFalse: [result first])].
    result isNil ifTrue: [^choice first errorClosed].
    ^choice third value
]
