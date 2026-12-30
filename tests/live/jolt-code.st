{ import: st80 }

"Jolt code in methods.  The variables are words that hold objects."

Point : Object ( x y )

Counter := [ 0 ]

Integer plus: other		{ (return ((extern bn_integer) (+ ((extern bn_integerValue) self) ((extern bn_integerValue) other)))) }

Integer factorial
[
    { (let ((n ((extern bn_integerValue) self)) (r 1))
	(while (> n 1)
	  (set r (* r n))
	  (set n (- n 1)))
	(return ((extern bn_integer) r))) }
]

Object falls		[ { (if 0 (return 1)) }.  ^'fell through' ]
Object nothing		{ }
Object returnsNil	{ (return) }
Object words: a		[ | b |  { (set b a) ; a comment
				    }.  ^b ]
Object captured: a	[ | b | [:c | { (set b (send + a c)) }] value: 5.  ^b ]
Object inBlock		[ ^[:v | { (return (send + v v)) }] value: 21 ]
Object inBlockReturn	[ [:v | { (return v) }.  7 putln] value: 21.  ^8 ]
Object globalNames	[ { (set Counter Point) }.  ^Counter ]
Object home		[ [ { (if 1 (return self)) }.  ^3 ] value.  ^4 ]
Object fails		[ { (send missing self) }.  ^4 ]
Object text		{ (let ((s "hello")) (return ((extern bn_text) s ((extern strlen) s)))) }

[
    (3 plus: 4) println.
    10 factorial println.
    Point new falls println.
    (3 nothing) println.
    3 returnsNil println.
    (3 words: 4) println.
    3 inBlock println.
    3 inBlockReturn println.
    3 globalNames println.
    3 home println.
    3 fails println.
    3 text println.
    (3 captured: 4) println.
]
