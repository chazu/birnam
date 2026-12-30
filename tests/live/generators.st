{ import: st80 }

"A process can pause in a coroutine that is not its own first one.  It must continue there."

Number fib		[ ^self < 2 ifTrue: [self] ifFalse: [(self - 1) fib + (self - 2) fib] ]

Object multiplesOf: n
[
    | home |
    home := Coroutine current.
    ^Coroutine on: [1 to: 30 do: [:i | home transfer: i * n + 5 fib].  0]
]

Object sumOf: aGenerator
[
    | sum |
    sum := 0.
    1 to: 30 do: [:i | sum := sum + (aGenerator transfer: nil).  Process yield].
    ^sum
]

[
    | processes |
    processes := #(1 2 3 4 5 6) collect: [:n | [nil sumOf: (nil multiplesOf: n)] fork].
    processes do: [:each | each wait println]
]
