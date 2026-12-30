{ import: st80 }

"Coroutines, processes, channels and ensure:."

Test : Object ( log )

Test new		[ self := super new.  log := OrderedCollection new ]
Test note: anObject	[ log add: anObject ]
Test show
[
    log do: [:each | each print] separatedBy: [' ' put].
    '' putln.
    log := OrderedCollection new
]

"---- coroutines ----"

Test numbersBelow: n
[
    | main |
    main := Coroutine current.
    ^Coroutine on: [0 to: n - 1 do: [:i | main transfer: i].  nil]
]

Test coroutines
[
    | numbers each a |
    numbers := self numbersBelow: 5.
    [(each := numbers transfer: nil) isNil] whileFalse: [self note: each].
    self note: numbers isEnded.
    each := numbers transfer: nil.	self note: each kind.
    a := Coroutine on: [:x | x * (Coroutine current next transfer: x + 1)].
    self note: (a transfer: 5); note: (a transfer: 8).
    a := Coroutine on: [^3].
    each := a transfer: nil.		self note: each kind.
    self show
]

"---- processes ----"

Test turns
[
    | all |
    all := #(1 2 3) collect: [:n | [1 to: 3 do: [:i | self note: n * 10 + i.  Process yield].  n * n] fork].
    self note: 0.
    all do: [:each | self note: each wait].
    self note: all first isEnded; note: all first wait; note: Process current isEnded.
    self show
]

Test sleeps
[
    | all |
    all := #(300 100 200) collect: [:n | [Process sleep: n.  self note: n] fork].	"far apart, for slow computers"
    all do: [:each | each wait].
    self show
]

Test failures
[
    | p answer |
    p := [nil foo] fork.
    answer := p wait.			self note: answer kind; note: answer selector.
    answer := [self deep: 1] fork wait.	self note: answer kind.
    answer := [^3] fork wait.		self note: answer kind.
    answer := Channel new receive.	self note: answer kind.
    answer := Channel new send: 3.	self note: answer kind.
    self show
]

Test deep: n	[ ^1 + (self deep: n + 1) ]

"---- channels ----"

Test channels
[
    | a b done |
    a := Channel new.
    b := Channel new: 2.
    done := Channel new.
    [1 to: 6 do: [:i | a send: i].  a close] fork.
    [a do: [:i | b send: i * i].  b close] fork.
    [b do: [:i | self note: i].  done send: #done] fork.
    self note: done receive; note: b receive; note: (b receiveOr: [#closed]).
    done := a send: 1.
    self note: done kind.
    a := Channel new: 3.
    a send: 1; send: nil; send: 3; close.
    self note: a size; note: a receive; note: a receive; note: a receive; note: a receive.
    self show
]

Test primes: n
[
    | source |
    source := Channel new.
    self from: 2 to: n in: source.
    [| prime next |
     (prime := source receive) isNil ifTrue: [^self show].
     self note: prime.
     next := Channel new.
     self filter: prime from: source to: next.
     source := next] repeat
]

Test from: a to: b in: out		[ [a to: b do: [:i | out send: i].  out close] fork ]
Test filter: prime from: in to: out	[ [in do: [:i | i \\ prime = 0 ifFalse: [out send: i]].  out close] fork ]

Test choices
[
    | a b sum answer |
    a := Channel new.
    b := Channel new.
    sum := 0.
    [1 to: 20 do: [:i | a send: i].  a close] fork.
    [1 to: 20 do: [:i | b send: i * 100].  b close] fork.
    [a isNil and: [b isNil]]
	whileFalse:
	   [| select |
	    select := Select new.
	    a isNil ifFalse: [select from: a do: [:x | x isNil ifTrue: [a := nil] ifFalse: [sum := sum + x]]].
	    b isNil ifFalse: [select from: b do: [:x | x isNil ifTrue: [b := nil] ifFalse: [sum := sum + x]]].
	    select value].
    self note: sum.
    a := Channel new.
    self note: (Select new from: a do: [:x | x]; otherwise: [#nothing]; value).
    self note: (Select new from: a do: [:x | x]; to: a send: 3 do: [#sent]; after: 5 do: [#late]; value).
    [self note: a receive] fork.
    self note: (Select new to: a send: 7 do: [#sent]; value).
    Process yield.
    a close.
    answer := Select new to: a send: 3 do: [#sent]; value.
    self note: answer kind.
    self show
]

Test many: n
[
    | channel sum |
    channel := Channel new.
    1 to: n do: [:i | [channel send: i] fork].
    sum := 0.
    n timesRepeat: [sum := sum + channel receive].
    self note: sum; show
]

"No process gives up the processor, but all of them get their time."

Test slices
[
    | isFinished a b |
    isFinished := false.
    a := b := 0.		"one counter for each: a pause can come between the read and the write"
    Processes timeSlice: 1.
    [[isFinished] whileFalse: [a := a + 1]] fork.
    [[isFinished] whileFalse: [b := b + 1]] fork.
    [[a < 100 or: [b < 100]] whileTrue: [].  isFinished := true] fork wait.
    Processes timeSlice: 0.
    self note: (a min: b) >= 100; show
]

"---- ensure: ----"

Test ensures
[
    | answer |
    self note: ([1] ensure: [self note: 2]); note: self leaves; note: (self leaves: 3).
    answer := [nil foo] ensure: [self note: 4].
    self note: answer kind.
    answer := [5] ensure: [nil bar].
    self note: answer selector.
    self show
]

Test leaves		[ [^#left] ensure: [self note: #ensured].  self note: #wrong ]
Test leaves: n		[ [n = 0 ifTrue: [^#deep].  self inner: [^#outer] at: n] ensure: [self note: n] ]
Test inner: aBlock at: n	[ [[aBlock value] ensure: [self note: n * 10]] ensure: [self note: n * 100].  self note: #wrong ]

[
    | t |
    t := Test new.
    Processes timeSlice: 0.		"the order of the turns must not depend on the time"
    t coroutines; turns; sleeps; failures; channels; primes: 60; choices; many: 2000; slices; ensures.
    [nil foo] fork.
    Process yield.
    [Process sleep: 100000] fork.
    'end' putln
]
