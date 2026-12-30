"Each form of the syntax, for a comparison of the two compilers.  Nothing runs this program."

{ import: st80 }
{ include <math.h> }
{ static int twice(int x) { return x * 2; } }
A : Object (a b)
B : A (c)
A foo: x bar: y [ | t | t := x. ^[:z | [t := z. a := t. ^self] value. b] value: y ]
A foo: x bar: y [ ^super printString ]
B foo: x bar: y [ ^super foo: x bar: y ]
B this [ ^this foo: 1 bar: 2 ]
B any: x ... [ | r | r := ... . [r isNil] whileFalse: [r := ...]. ^r ]
B many ... [ ^self any: 1 :2 :3 :4 :5 :6 :7 :8 :9 :10 ]
B empty []
B prim { return bn_integer(twice(3)); }
B nonpos: q [ :r :s | ^r ]
B casc [ ^OrderedCollection new add: 1; add: 2; yourself ]
B lits [ ^#(1 -2 3.5 $a $\n $\\ 'it''s' foo foo:bar: #baz #'a b' (1 2 #[1 2 255]) + nil true) ]
B str [ ^'a\tb\\c\001\377?"', '' ]
B nums [ ^Array with: 16rFF with: 0xff with: -9223372036854775808 with: 1.5e10 ]
B - x [ ^c - x ]
B <= x [ ^(x and: [c]) or: [x] ]
B w [ [a. b. c] whileTrue. [a] whileFalse: []. [a. b] value. a ifTrue: [b] ifFalse: []. ^a == b ifTrue: [1] ]
V := [ | q | q := 3. [:x | q := q + x] value: 4. q ]
E := [ ]
[ V printString putln. [:x | [:y | x + y]] value: 1 ]
[ ^3 ]
"done"
