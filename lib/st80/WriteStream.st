" WriteStream.st -- write-only positionable Streams 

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

{ import: PositionableStream }
{ import: OrderedCollection }

WriteStream : PositionableStream ( writeLimit )

WriteStream on: aCollection
[
    self := super on: aCollection.
    writeLimit := aCollection size.
    readLimit := 0.
]

WriteStream reset
[
    readLimit := readLimit max: position.
    super reset
]

WriteStream resetToStart
[
    readLimit := position := 0
]

WriteStream nextPut: anObject
[
    " Insert the argument at the next position in the Stream
      represented by the receiver.  Fail if the collection of this
      stream is not an Array or a String.  Fail if the stream is
      positioned at its end, or if the position is out of bounds in
      the collection.  Fail if the argument is not of the right type
      for the collection. "
    ^position >= writeLimit
        ifTrue:  [self pastEndPut: anObject]
        ifFalse: [collection at: (position := position + 1) put: anObject].
]

WriteStream pastEndPut: anObject
[
    self growBy: 1.
    ^collection at: (position := position + 1) put: anObject.
]

WriteStream growBy: count
[
    " Create a bigger collection with room for count more elements, and
      copy the contents of the old one.  The size doubles, so the time
      for each element does not depend on the size. "
    | oldSize grownCollection |
    oldSize := collection size.
    grownCollection := collection new: oldSize + ((oldSize max: 20) max: count).
    collection := grownCollection replaceFrom: 1 to: oldSize with: collection startingAt: 1.
    writeLimit := collection size.
]

WriteStream nextPutAll: aCollection
[
    | size |
    (collection isString and: [aCollection isString]) ifFalse: [^super nextPutAll: aCollection].
    (size := aCollection size) = 0 ifTrue: [^self].
    position + size > writeLimit ifTrue: [self growBy: size].
    collection replaceFrom: position + 1 to: position + size with: aCollection startingAt: 1.
    position := position + size
]

WriteStream size
[
    ^readLimit := readLimit max: position
]

WriteStream tab  	[ self nextPut: $\t ]
WriteStream nl   	[ self nextPut: $\n ]
WriteStream cr   	[ self nextPut: $\r ]
WriteStream space	[ self nextPut: $   ]

WriteStream tab:   n	[ n timesRepeat: [self tab  ] ]
WriteStream nl:    n	[ n timesRepeat: [self nl   ] ]
WriteStream cr:    n	[ n timesRepeat: [self cr   ] ]
WriteStream space: n	[ n timesRepeat: [self space] ]

WriteStream contents
[
    readLimit := readLimit max: position.
    ^super contents
]

WriteStream position: anInteger 
[
    readLimit := readLimit max: position.
    super position: anInteger
]

WriteStream writeStream []

"----------------------------------------------------------------"

SequenceableCollection writeStream
[
    "The copy protects a literal."
    ^WriteStream on: self copy
]

OrderedCollection writeStream
[
    ^WriteStream on: self asArray
]
