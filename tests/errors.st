{ import: st80 }

Test : Object ( a )

Test fails		[ ^self missing: 1 ]
Test discards		[ self missing.  'not here' putln.  ^1 ]
Test inBlock		[ ^[self missing.  'not here' putln.  1] value ]
Test inLoop		[ [true] whileTrue: [self missing].  'not here' putln ]
Test inCascade		[ self missing; print.  'not here' putln ]
Test print		[ 'not here' putln ]
Test keeps		[ | e | e := self missing.  ^e isError ]
Test condition		[ ^self missing ifTrue: ['not here' putln] ifFalse: ['not here' putln] ]
Test opened		[ | e | e := true ifTrue: [self missing.  'not here' putln].  ^e ]
Test deep: n		[ ^(self deep: n + 1) + 1 ]
Test escape		[ [self missing] onError: [:e | ^'escaped'].  'not here' putln ]
Test dead		[ ^[^1] ]
Test handler		[ 'handler: ' put ]

"A method for _error itself"

_error describe		[ ^self kind asString, ' in line ', self line printString ]

[
    | t e |
    t := Test new.
    e := t fails.
    e isError putln.  e kind putln.  e selector putln.  e receiver == t putln.  e line putln.  e file putln.
    e := t discards.	e kind putln.
    e := t inBlock.	e kind putln.
    e := t inLoop.	e kind putln.
    e := t inCascade.	e kind putln.
    t keeps putln.
    e := t condition.	e kind putln.
    e := t opened.	e kind putln.
    e := t deep: 1.	e kind putln.
    e := t dead value.	e kind putln.
    e := 1 + nil.	e selector putln.
    e := 1 / 0.	e kind putln.	e file putln.
    e := #(1 2) at: 3.	e kind putln.
    e := OrderedCollection new removeFirst.	e kind putln.
    e := t error: 'my own'.	e putln.  e line putln.
    e := 5 _slotAt: #x.	e kind putln.
    e := t fails: 1.	e kind putln.
    e := [:x | x] value.	e kind putln.

    'handlers' putln.
    ([t fails] onError: [:x | x selector putln.  7]) putln.
    t escape putln.
    ([t fails + 1] onError: [:x | x receiver _vtable methodAt: #missing: put: [:n | n + 40].  retry]) putln.
    t fails putln.
    e := nil missing.	(e describe endsWith: e line printString) putln.
]
