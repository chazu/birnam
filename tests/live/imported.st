{ import: OrderedCollection }

"There is no compiled module with this name, so the prompt compiles the source."

Imported : OrderedCollection ( first )

Imported second		[ ^Later new ]		"the file defines Later after this method"
Later : Object ()
Later printOn: aStream	[ aStream nextPutAll: 'later' ]

[ 'imported' putln ]
