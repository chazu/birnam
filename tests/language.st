{ import: base }

"---- literals ----"
[
    42 putln.  -7 putln.  16rFF putln.  -9223372036854775808 putln.
    1.5 putln.  $x putln.  'it''s \\ text\x' putln.  #foo:bar: putln.  #+ putln.
    #(1 $a 'two' three (4 5)) size putln.
    ((#(1 $a 'two' three (4 5)) at: 4) at: 1) putln.
    #[1 2 255] putln.
    nil putln.  true putln.  false putln.
]

"---- prototypes, slots and clones ----"

Point : Object ( x y )

Point x: ax y: ay	[ self := self new.  x := ax.  y := ay ]
Point x			[ ^x ]
Point y			[ ^y ]
Point x: ax		[ x := ax ]
Point + p		[ ^self x: x + p x y: y + p y ]
Point printString	[ x put.  '@' put.  ^y printString ]

Point3 : Point ( z )

Point3 z: az		[ z := az ]
Point3 printString	[ super printString put.  '@' put.  ^z printString ]
Point3 x		[ ^super x * 10 ]
Point3 plain		[ ^this x ]

[
    | p q |
    p := Point x: 3 y: 4.
    (p + p) putln.
    q := p clone.
    q x: 100.
    p putln.  q putln.
    q := Point3 x: 1 y: 2.
    q z: 3.
    q putln.  q x putln.  q plain putln.
]

"---- one object, new slots, replaced storage ----"
[
    | p q |
    p := Point x: 1 y: 2.
    q := p clone.
    p _own _vtable methodAt: #printString put: ['only me'].
    p putln.  q putln.
    p x: 5.
    p x putln.
    Point _addSlot: #color.
    (q _slotAt: #color) putln.
    q _slotAt: #color put: 'red'.
    (q _slotAt: #color) putln.
    (p _slotAt: #color) putln.
]

"---- a slot is a message ----"

Loud : Object ( value )
Loud _slotAt: name		[ 'read ' put.  name putln.  ^super _slotAt: name ]
Loud value			[ ^value ]
Loud later			[ ^[value] ]
Loud value: v			[ [value := v] value.  [:w | value := w] value: v ]
[
    | a |
    a := Loud new.
    a value: 9.
    a value putln.
    a later value putln.
]

"---- blocks ----"

Object counter			[ | n | n := 0.  ^[n := n + 1.  n] ]
Object find: limit in: v	[ v do: [:each | [limit < each] value ifTrue: [^each]].  ^'none' ]
Object nest: a			[ | b | b := a + 1.  ^[:c | [:d | a + b + c + d]] ]
Object fib: n			[ ^n < 2 ifTrue: [n] ifFalse: [(self fib: n - 1) + (self fib: n - 2)] ]
Object change: a		[ [a := a + 1] value.  ^a ]
[
    | c d |
    c := Object counter.  d := Object counter.
    c value.  c value.
    c value putln.  d value putln.
    (Object find: 3 in: #(1 2 5 7)) putln.
    (Object find: 30 in: #(1 2 5 7)) putln.
    (((Object nest: 1) value: 10) value: 100) putln.
    (Object fib: 20) putln.
    (Object change: 1) putln.
]

"---- control ----"
[
    | i t |
    i := 0.
    [i < 3] whileTrue: [i put.  i := i + 1].
    '' putln.
    [i := i - 1.  0 < i] whileTrue.
    i putln.
    (nil ifTrue: ['yes'] ifFalse: ['no']) putln.
    (3 ifTrue: ['yes'] ifFalse: ['no']) putln.
    (false ifTrue: ['yes']) putln.
    (nil and: [3]) putln.  (4 and: [3]) putln.  (4 or: [3]) putln.  (false or: [3]) putln.
    t := ['block argument'].
    (true ifTrue: t) putln.
    ([1.  2] value) putln.
    1 put; put; putln.
]

"---- many arguments ----"

Object list: a ...		[ | b | a put.  [(b := ...) notNil] whileTrue: [' ' put.  b put].  '' putln ]
Object a: a b: b c: c d: d e: e f: f g: g h: h	[ ^h ]
[
    Object list: 1.
    Object list: 1 : 2 : 3.
    Object list: 1 : 2 : 3 : 4 : 5 : 6 : 7 : 8 : 9 : 10.
    (Object a: 1 b: 2 c: 3 d: 4 e: 5 f: 6 g: 7 h: 8) putln.
]

"---- names ----"

Current := [ 1 ]
Object current			[ ^Current ]
[ Object current putln.  Current := 2.  Object current putln.  Later new ]
Later : Object ()
