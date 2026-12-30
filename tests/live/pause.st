{ import: Process }

"The next files run while the processes change at each possible place, and another process works."

Worker : Object ( list )

Worker new		[ self := super new.  list := OrderedCollection new ]
Worker next: n		[ list add: n * n.  ^list inject: 0 into: [:a :b | a + b \\ 1000] ]
Worker run
[
    | n |
    n := 0.
    [true] whileTrue:
       [n := n + 1.
	(self next: n) isNil ifTrue: [^nil].
	list size > 5 ifTrue: [list removeFirst]]
]

[ [Worker new run] fork.  Processes pauseAlways ]
