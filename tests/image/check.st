{ import: state }


[
    Old println.  Old color println.  Old describe println.  Old isPoint println.
    Single println.  Single describe println.  (Single clone) describe println.  Origin describe println.
    (Same == Origin) println.
    Space println.  Space describe println.
    ((Ring at: 1) == Ring) println.  ((Ring at: 2) == Origin) println.
    (Origin + Old) println.
    ((Old + Space) == Old) println.
]
[
    'hey' shout println.  21 double println.  3 isPoint println.
    Smalltalk directoryDelimiter println.
    ([Smalltalk osWarning: 'x'] onError: [:e | e kind]) println.
    Smalltalk note println.
]
[
    Values do: [:each | each print.  ' ' put].  '' putln.
    ((Values at: 9) == #symbol) println.
    ((Values at: 5) - (Values at: 3)) println.
    (Keys at: Old) println.  (Keys at: Origin) println.  (Keys at: #name) println.  Keys size println.
    (Keys at: (Point x: 1 y: 1) ifAbsent: ['absent']) println.
    (Array with: (Members includes: Old) with: (Members includes: Space) with: (Members includes: 'three') with: (Members includes: Origin)) println.
    Failed isError println.  Failed kind println.  Failed selector println.  Failed receiver println.
]
[
    | block |
    (Counter value: 1) println.  (Counter value: 1) println.
    block := Nested value: 1.
    (block value: 1) println.  (block value: 1) println.
    ([Dead value: 5] onError: [:e | e kind]) println.
    (3 total: 1 : 2) println.  (3 total: 1 : 2 : 3 : 4) println.
    (3 find: 2 in: #(1 2 3)) println.  (3 find: 4 in: #(1 2 3)) println.
    (3 nine: 1 : 2 : 3 : 4 : 5 : 6 : 7 : 8 : 9) println.
]
[
    (Origin jolt: 11) println.
    (Lib sum: 5 : 6) println.  Lib VERSION println.
    (Lib echo: 'echo') asString println.
    (Array with: Item color with: Item level with: Item whole with: Item name) println.
    Corner x println.  Corner x: 3.5.  (Item corners at: 2) x println.
    Lib declare: 'double mean(int, ...);'.
    (Lib mean: 2 : 40.0 : 2.0) println.
]

"The data of the image keeps new objects in memory."

[
    Old color: ('new ', 'color').
    Values at: 1 put: ('new ', 'element').
    1 to: 300000 do: [:i | Array new: 20].
    Old color println.  (Values at: 1) println.
    Old color: #red.
]

"The image has the source of its methods."

[
    (LiveSystem sourceOf: #describe in: Space) putln.
    (LiveSystem sourceOf: #find:in: in: 3) putln.
    (LiveSystem sourceOf: #sum: in: Lib) putln.
    (LiveSystem sourceOf: #println in: 3) println.
]

"The loaded objects are as live as others."

Point describe	[ ^'a new point' ]
[ Old describe println.  Space describe println.  Single describe println ]
Point : Object ( x y color weight )
Point weight	[ ^weight ]
Point weight: w	[ weight := w ]
[ Old weight println.  Old weight: 3.  Old weight println.  Origin weight println ]

[ Image save: 'build/image/second' ]
