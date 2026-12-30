" ArrayedCollection.st -- support for vectorlike collections

  Copyright (c) 2005 Ian Piumarta
  All rights reserved.

  Permission is hereby granted, free of charge, to any person obtaining a
  copy of this software and associated documentation files (the 'Software'),
  to deal in the Software without restriction, including without limitation
  the rights to use, copy, modify, merge, publish, distribute, and/or sell
  copies of the Software, and to permit persons to whom the Software is
  furnished to do so, provided that the above copyright notice(s) and this
  permission notice appear in all copies of the Software and that both the
  above copyright notice(s) and this permission notice appear in supporting
  documentation.

  THE SOFTWARE IS PROVIDED 'AS IS'.  USE ENTIRELY AT YOUR OWN RISK.

  Changed for birnam in 2026.
"

{ import: SequenceableCollection }

"The size of one of these does not change.  Each family below this one has new:, size, at: and at:put:."

ArrayedCollection new				[ ^self new: 0 ]
ArrayedCollection new: anInteger		[ ^self subclassResponsibility: 'new:' ]
ArrayedCollection new: capacity withAll: value	[ ^(self new: capacity) atAllPut: value ]

ArrayedCollection with: anObject
[
    ^(self new: 1)
	at: 1 put: anObject;
	yourself
]

ArrayedCollection with: anObject with: anotherObject
[
    ^(self new: 2)
	at: 1 put: anObject;
	at: 2 put: anotherObject;
	yourself
]

ArrayedCollection with: a with: b with: c
[
    self := self new: 3.
    self at: 1 put: a; at: 2 put: b; at: 3 put: c.
]

ArrayedCollection with: a with: b with: c with: d
[
    self := self new: 4.
    self at: 1 put: a; at: 2 put: b; at: 3 put: c; at: 4 put: d.
]

ArrayedCollection with: a with: b with: c with: d with: e
[
    self := self new: 5.
    self at: 1 put: a; at: 2 put: b; at: 3 put: c; at: 4 put: d; at: 5 put: e.
]

ArrayedCollection withAll: aCollection
[
    | answer |
    answer := self new: aCollection size.
    aCollection doWithIndex: [:element :index | answer at: index put: element].
    ^answer
]

ArrayedCollection clone
[
    ^(self species new: self size) replaceFrom: 1 to: self size with: self startingAt: 1
]

ArrayedCollection collect: unaryBlock
[
    | answer |
    answer := self species new: self size.
    self doWithIndex: [:element :index | answer at: index put: (unaryBlock value: element)].
    ^answer
]
