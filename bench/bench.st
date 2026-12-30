{ import: st80 }

Bench : Object ( n left right )

Bench noop		[]
Bench n			[ ^n ]
Bench n: x		[ n := x ]
Bench fib: k		[ ^k < 2 ifTrue: [1] ifFalse: [(self fib: k - 1) + (self fib: k - 2) + 1] ]
Bench sends: k		[ | i | i := 0. [i < k] whileTrue: [self noop; noop; noop; noop; noop.  i := i + 1] ]
Bench slots: k		[ | i | i := 0. n := 1. [i < k] whileTrue: [left := n. right := left. n := right. left := n.  i := i + 1] ]
Bench blocks: k		[ | s | s := 0. 1 to: k do: [:i | s := s + i]. ^s ]
Bench lists: k		[ | c | c := OrderedCollection new. 1 to: k do: [:i | c add: i]. ^c inject: 0 into: [:a :b | a + b] ]
Bench sum: aCollection	[ | s | s := 0. aCollection do: [:each | s := s + each]. ^s ]
Bench tree: d		[ self := self new. d > 0 ifTrue: [left := Bench tree: d - 1. right := Bench tree: d - 1] ]
Bench count		[ ^left isNil ifTrue: [1] ifFalse: [left count + right count + 1] ]

Bench channel: k	[ | c s | c := Channel new. [1 to: k do: [:i | c send: i]. c close] fork. s := 0. c do: [:i | s := s + i]. ^s ]
Bench parallel: aBlock
[
    (#(1 2 3 4 5 6 7 8) collect: [:i | [aBlock value] fork]) do: [:each | each wait]
]

Bench forks: k		[ | c s | c := Channel new. 1 to: k do: [:i | [c send: i] fork]. s := 0. 1 to: k do: [:i | s := s + c receive]. ^s ]

Bench milliseconds	[ ^Processes time // 1000 ]

Bench time: name do: aBlock
[
    | t |
    t := self milliseconds.
    aBlock value.
    name put. '	' put. (self milliseconds - t) print. ' ms' putln.
]

[
    | b |
    b := Bench new.
    b time: 'fib 27' do: [b fib: 27].
    b time: 'sends 5x1M' do: [b sends: 1000000].
    b time: 'slots 8x1M' do: [b slots: 1000000].
    b time: 'blocks 1M' do: [b blocks: 1000000].
    b time: 'lists 300k' do: [b lists: 300000].
    b time: 'blocks 10k x 100' do: [| k | k := 0. [k < 10000] whileTrue: [b blocks: 100. k := k + 1]].
    b time: 'do: 10k x 100' do: [| k c | c := OrderedCollection new. 1 to: 100 do: [:i | c add: i]. k := 0. [k < 10000] whileTrue: [b sum: c. k := k + 1]].
    b time: 'tree 16' do: [(Bench tree: 16) count].
    b time: 'channel 100k' do: [b channel: 100000].
    b time: 'fork 10k' do: [b forks: 10000].
    b time: '8 x fib 27' do: [b parallel: [b fib: 27]].
    Processes threads: 4.
    b time: '4 threads' do: [b parallel: [b fib: 27]].
]
