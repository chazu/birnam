{ import: st80 }

"Processes on four threads.  The output does not depend on their order."

Number fib		[ ^self < 2 ifTrue: [self] ifFalse: [(self - 1) fib + (self - 2) fib] ]

Test : Object ( )
Test label: aString value: anObject	[ aString put.  ': ' put.  anObject println ]

"Start a process for each number, and collect the answers."

Test each: numbers do: aBlock
[
    | processes |
    processes := numbers collect: [:n | [aBlock value: n] fork].
    ^processes collect: [:each | each wait]
]

[ Processes threads: 4.  Test label: 'threads' value: Processes threads ]

"---- computation ----"

[ Test label: 'fib' value: (Test each: #(15 16 17 18 19 20 21 22) do: [:n | n fib]) ]

[
    | lock count |
    lock := Lock new.
    count := 0.
    Test each: #(1 2 3 4 5 6 7 8) do: [:n | 1 to: 2000 do: [:i | lock do: [count := count + 1]]].
    Test label: 'lock' value: count
]

"---- channels ----"

[
    | numbers squares sum |
    numbers := Channel new.
    squares := Channel new: 10.
    1 to: 5 do: [:i | [numbers do: [:n | squares send: n * n]] fork].
    [1 to: 2000 do: [:n | numbers send: n].  numbers close] fork.
    sum := 0.
    1 to: 2000 do: [:i | sum := sum + squares receive].
    Test label: 'squares' value: sum
]

"a row of processes: each one adds one"

Test addOneAfter: aChannel
[
    | next |
    next := Channel new.
    [aChannel do: [:n | next send: n + 1].  next close] fork.
    ^next
]

[
    | first last sum |
    first := last := Channel new.
    1 to: 100 do: [:i | last := Test addOneAfter: last].
    [1 to: 50 do: [:n | first send: 0].  first close] fork.
    sum := 0.
    last do: [:n | sum := sum + n].
    Test label: 'row' value: sum
]

[
    | a b sum |
    a := Channel new.  b := Channel new: 3.
    [1 to: 300 do: [:i | a send: i]] fork.
    [1 to: 300 do: [:i | b send: i]] fork.
    sum := 0.
    1 to: 600 do: [:i | sum := sum + (Select new from: a do: [:n | n]; from: b do: [:n | n * 1000]; value)].
    Test label: 'select' value: sum
]

"---- objects ----"

"Each process makes many objects, so that the collector must stop all threads."

[
    Test label: 'objects' value: (Test each: #(1 2 3 4 5 6) do: [:n |
	| all sum |
	sum := 0.
	1 to: 40 do: [:i |
	    all := OrderedCollection new.
	    1 to: 500 do: [:j | all add: (Array with: j with: n printString)].
	    all do: [:each | sum := sum + each first + each second size]].
	sum])
]

"---- changes while others run ----"

Shape : Object ( )
Shape sides		[ ^3 ]
Shape twice		[ ^self sides * 2 ]

"Each answer must be from one of the two methods, and the last change is there for all."

[
    | isFinished wrong readers lock |
    lock := Lock new.
    isFinished := false.
    wrong := 0.
    readers := #(1 2 3) collect: [:n |
	[| each | [lock do: [isFinished]]
	      whileFalse: [1 to: 100 do: [:i | each := Shape twice.  (each = 6 or: [each = 8]) ifFalse: [lock do: [wrong := wrong + 1]]]].  Shape twice] fork].
    1 to: 200 do: [:i |
	Shape _vtable methodAt: #sides put: (i \\ 2 = 0 ifTrue: [[4]] ifFalse: [[3]]).
	i \\ 20 = 0 ifTrue: [Process sleep: 1]].
    lock do: [isFinished := true].
    Test label: 'changes' value: (readers collect: [:each | each wait]).
    Test label: 'wrong' value: wrong
]

"---- coroutines in processes ----"

"A generator can pause at any place, and its process continues there."

[
    Test label: 'generators' value: (Test each: #(1 2 3 4 5 6) do: [:n |
	| generator home sum |
	home := Coroutine current.
	generator := Coroutine on: [1 to: 200 do: [:i | home transfer: i * n].  0].
	sum := 0.
	1 to: 200 do: [:i | sum := sum + (generator transfer: nil).  12 fib].
	sum])
]

"---- time and errors ----"

[
    | order lock |
    order := OrderedCollection new.
    lock := Lock new.
    Test each: #(300 100 200) do: [:n | Process sleep: n.  lock do: [order add: n]].
    Test label: 'sleep' value: order
]

[ Test label: 'error' value: ([Process sleep: 100.  nil foo] fork wait) _isError ]
[ (Channel new receiveOr: [0]) println ]
