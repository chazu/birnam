{ import: LiveCompiler }

"Machine code goes away when nothing uses the method.  It stays while the method runs."

Free : Object ( compiler )

Free codeSize		{ (return ((extern bn_integer) ((extern bn_codeSize)))) }
Free noop		[]

Free compile: text	[ ^compiler declare: text named: 'free' ]

"The method that runs replaces itself."

Free replace: n		[ self compile: 'Free replace: n [ ^n + 1000 ]'.  self churn: 100.  ^n + 1 ]

Free churn: n		[ 1 to: n do: [:i | self compile: 'Free work [ ^#(1 2 3) inject: ', i printString, ' into: [:a :b | a + b] ]'] ]

Free test
[
    | first second |
    compiler := LiveCompiler withSearchPaths: #('lib/st80').
    self churn: 300.
    first := self codeSize.
    self churn: 1500.
    second := self codeSize.
    self work print. ' ' put.
    (second < (first * 3)) ifTrue: ['the code of old methods is free' putln] ifFalse: [('not free: ', first printString, ' ', second printString) putln].
    (self replace: 1) println.
    (self replace: 1) println.
]

[ Free new test ]
