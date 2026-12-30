{ import: second }

"An image that a process saved after it had loaded another image"

[
    (Counter value: 1) println.
    (LiveSystem sourceOf: #describe in: Old) putln.  (LiveSystem sourceOf: #color: in: Old) putln.
    Old println.  Old weight println.  Old color println.  Origin weight println.  Space describe println.
    (Keys at: Old) println.  (Same == Origin) println.  ((Ring at: 1) == Ring) println.
    (Lib sum: 5 : 6) println.  (Lib mean: 2 : 1.0 : 2.0) println.  Lib VERSION println.
    (Origin jolt: 1) println.  Corner x println.
    Smalltalk directoryDelimiter println.  Smalltalk note println.
]
