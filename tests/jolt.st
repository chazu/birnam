{ import: st80 }
{ import: JoltCompiler }

"Machine code from S-expressions.  The random expressions run in machine code and in the evaluator
 below, and must have the same value."

JoltTest : Object ( failures checks )

JoltTest initialize	[ super initialize.  failures := checks := 0 ]

JoltTest check: text with: a with: b is: expected
[
    | code value |
    checks := checks + 1.
    code := [JoltCompiler compile: text] onError: [:error | text put.  ': ' put.  error message asString putln.  failures := failures + 1.  ^self].
    value := code callWith: a with: b.
    value = expected ifFalse: [failures := failures + 1.  text put.  ' -> ' put.  value println].
    code free.
]

JoltTest check: text is: expected	[ self check: text with: 0 with: 0 is: expected ]

JoltTest reject: text
[
    [JoltCompiler compile: text] onError: [:error | error message asString putln.  ^self].
    text put.  ' compiled' putln.
    failures := failures + 1.
]

JoltTest basics
[
    self check: '(lambda () 42)' is: 42;
	 check: '(lambda () -1)' is: -1;
	 check: '(lambda () 0xFFFFFFFFFFFFFFFF)' is: -1;
	 check: '(lambda () 0x123456789ABCDEF0)' is: 1311768467463790320;
	 check: '(lambda () -0x1234)' is: -4660;
	 check: '(lambda () -81985529216486896)' is: -81985529216486896;
	 check: '(lambda (a b) (- a b))' with: 10 with: 3 is: 7;
	 check: '(lambda (a) (- a))' with: 10 with: 0 is: -10;
	 check: '(lambda (a b) (/ a b))' with: -7 with: 2 is: -3;
	 check: '(lambda (a b) (% a b))' with: -7 with: 2 is: -1;
	 check: '(lambda (a b) (+ a b 1 2 3))' with: 1 with: 2 is: 9;
	 check: '(lambda (a) (>> a 1))' with: -4 with: 0 is: -2;
	 check: '(lambda (a) (>>> a 60))' with: -1 with: 0 is: 15;
	 check: '(lambda (a b) (and a b))' with: 3 with: 4 is: 1;
	 check: '(lambda (a b) (and a b))' with: 3 with: 0 is: 0;
	 check: '(lambda (a b) (or a b))' with: 0 with: 0 is: 0;
	 check: '(lambda (a b) (or a b))' with: 0 with: 4 is: 1;
	 check: '(lambda (a) (if a 1))' with: 0 with: 0 is: 0;
	 check: '(lambda (a) (if a (return 5)) 6)' with: 1 with: 0 is: 5;
	 check: '(lambda (a) (if a (return 5) 7))' with: 0 with: 0 is: 7;
	 check: '(lambda (n) (let ((r 1)) (while (> n 1) (set r (* r n)) (set n (- n 1))) r))' with: 10 with: 0 is: 3628800;
	 check: '(lambda (n) (let ((s 0) i) (while 1 (set i (+ i 1)) (if (> i n) (break)) (if (& i 1) (continue)) (set s (+ s i))) s))' with: 10 with: 0 is: 30;
	 check: '(lambda (n) (let ((s 0)) (label again) (set s (+ s n)) (set n (- n 1)) (if n (goto again)) s))' with: 4 with: 0 is: 10;
	 check: '(lambda () ((extern strlen) "hello\n"))		; a comment' is: 6;
	 check: '(lambda () (char@ "hello" 1))' is: 101;
	 check: '(lambda (a) (let ((p ((extern malloc) 64)) r)
		(set-long@ p -1) (set-long@ p 1 0) (set-char@ p 0) (set-short@ p 1 2) (set-int@ p 1 a)
		(set r (+ (int@ p) (int@ p 1) (short@ p 1) (long@ p 1)))
		((extern free) p) r))' with: -7 with: 0 is: 131072 - 256 + 65536 - 65536 - 7 + 2 - 131072 + 196608;
	 check: '(lambda (n) (let ((f (lambda (x) (* x x)))) (f (f n))))' with: 3 with: 0 is: 81;
	 check: '(lambda () ((lambda (a b c d e f g h i j) (- (+ a (* 10 b) (* 100 j)) (+ i h (* g f)) (* c d e))) 1 2 3 4 5 6 7 8 9 10))' is: 1021 - 59 - 60;
	 check: '(lambda (a) (~ a))' with: 5 with: 0 is: -6;
	 check: '(lambda (a) (! a))' with: 5 with: 0 is: 0
]

"random expressions"

RandomForm : Object ( seed )

RandomForm seed: anInteger	[ self := self new.  seed := anInteger ]
RandomForm next: limit		[ seed := (seed * 1103515245 + 12345) bitAnd: 1073741823.  ^seed // 1024 \\ limit ]

RandomForm integer
[
    | kind |
    kind := self next: 8.
    kind < 5 ifTrue: [^(self next: 40) - 20].
    kind = 5 ifTrue: [^(self next: 100000) * 100000 - 3000000000].
    kind = 6 ifTrue: [^65536 * (self next: 65536) - 1].
    ^(self next: 65536) * 65536 * 65536 * 32767
]

RandomForm form: depth
[
    | kind |
    (depth = 0 or: [(self next: 10) = 0]) ifTrue: [^(self next: 2) = 0 ifTrue: [self integer] ifFalse: [#(a b) at: (self next: 2) + 1]].
    kind := self next: 24.
    kind < 15 ifTrue: [^Array with: (#(+ - * & | ^ < <= == '!=' >= > + - *) at: kind + 1) asSymbol with: (self form: depth - 1) with: (self form: depth - 1)].
    kind < 17 ifTrue: [^Array with: (#(/ %) at: kind - 14) with: (self form: depth - 1) with: (self next: 100) + 1].
    kind < 19 ifTrue: [^Array with: (#(>> >>) at: kind - 16) with: (self form: depth - 1) with: (self next: 64)].
    kind = 19 ifTrue: [^Array with: #if with: (self form: depth - 1) with: (self form: depth - 1) with: (self form: depth - 1)].
    kind = 20 ifTrue: [^Array with: (#(~ '!' -) at: (self next: 3) + 1) asSymbol with: (self form: depth - 1)].
    kind = 21 ifTrue: [^Array with: (#(and or) at: (self next: 2) + 1) with: (self form: depth - 1) with: (self form: depth - 1)].
    ^Array with: #six with: (self form: depth - 1) with: (self form: depth - 1) with: (self form: depth - 1) with: (self form: depth - 1)
]

"64 bits, with a sign"

Integer wrapped
[
    | low |
    low := self bitAnd: (1 bitShift: 64) - 1.
    ^low > SmallInteger maxVal ifTrue: [low - (1 bitShift: 64)] ifFalse: [low]
]

JoltTest value: form with: a with: b
[
    | op x y |
    form isInteger ifTrue: [^form].
    form == #a ifTrue: [^a].
    form == #b ifTrue: [^b].
    op := form first.
    x := self value: form second with: a with: b.
    op == #if  ifTrue: [^self value: (x ~= 0 ifTrue: [form third] ifFalse: [form fourth]) with: a with: b].
    op == #and ifTrue: [^self bit: (x ~= 0 and: [(self value: form third with: a with: b) ~= 0])].
    op == #or  ifTrue: [^self bit: (x ~= 0 or:  [(self value: form third with: a with: b) ~= 0])].
    op == #~   ifTrue: [^x negated - 1].
    op == #'!' ifTrue: [^self bit: x = 0].
    form size = 2 ifTrue: [^x negated wrapped].
    y := self value: form third with: a with: b.
    op == #six ifTrue: [^(x + (y * 2) + ((self value: form fourth with: a with: b) * 3) + ((self value: (form at: 5) with: a with: b) * 4)) wrapped].
    op == #+   ifTrue: [^(x + y) wrapped].
    op == #-   ifTrue: [^(x - y) wrapped].
    op == #*   ifTrue: [^(x * y) wrapped].
    op == #/   ifTrue: [^x quo: y].
    op == #%   ifTrue: [^x - ((x quo: y) * y)].
    op == #&   ifTrue: [^((x bitAnd: (1 bitShift: 64) - 1) bitAnd: (y bitAnd: (1 bitShift: 64) - 1)) wrapped].
    op == #|   ifTrue: [^((x bitAnd: (1 bitShift: 64) - 1) bitOr: (y bitAnd: (1 bitShift: 64) - 1)) wrapped].
    op == #^   ifTrue: [^((x bitAnd: (1 bitShift: 64) - 1) bitXor: (y bitAnd: (1 bitShift: 64) - 1)) wrapped].
    op == #>>  ifTrue: [^x bitShift: y negated].
    op == #<   ifTrue: [^self bit: x < y].
    op == #<=  ifTrue: [^self bit: x <= y].
    op == #==  ifTrue: [^self bit: x = y].
    op == #'!=' ifTrue: [^self bit: x ~= y].
    op == #>=  ifTrue: [^self bit: x >= y].
    ^self bit: x > y
]

JoltTest bit: aBoolean	[ ^aBoolean ifTrue: [1] ifFalse: [0] ]

JoltTest random: seed
[
    | random form code |
    random := RandomForm seed: seed.
    form := random form: 6.
    code := JoltCompiler compileForm: (Array with: #lambda with: #(a b) with: form).
    3 timesRepeat:
	[| a b expected value |
	 a := random integer.  b := random integer.
	 expected := self value: form with: a with: b.
	 value := code callWith: a with: b.
	 checks := checks + 1.
	 value = expected ifFalse:
	    [failures := failures + 1.
	     ('seed ', seed printString, ' a ', a printString, ' b ', b printString, ' expected ', expected printString, ' value ', value printString) putln.
	     failures < 3 ifTrue: [(JoltCompiler print: form) putln]]].
    code free.
]

"(six a b c d) is a call"

JoltCompiler six: form		[ ^function call: (function integer: JoltSix address) with: ((form copyFrom: 2) collect: [:each | self value: each]) ]
JoltSix := [ JoltCompiler compile: '(lambda (a b c d) (+ a (* 2 b) (* 3 c) (* 4 d)))' ]

JoltTest run: count
[
    JoltForms at: #six put: #six:.
    self basics.
    1 to: count do: [:seed | self random: seed].
    self reject: '(lambda (a) (goto nowhere))';
	 reject: '(lambda (a) (label x) (label x))';
	 reject: '(lambda (a) (break))';
	 reject: '(lambda (a) c)';
	 reject: '(lambda (a) (+ a))';
	 reject: '(lambda (a) (let (3) 4))';
	 reject: '(lambda (a) (extern no_such_function))';
	 reject: '(lambda (a) "x)';
	 reject: '(lambda (a) 12x)';
	 reject: '(lambda (a) (+ 1 2)';
	 reject: '(lambda (a) 3))'.
    checks print.  ' checks, ' put.  failures print.  ' failures' putln.
]

[ JoltTest new run: 300 ]
