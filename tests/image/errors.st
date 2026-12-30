{ import: Image }

"Images that cannot be saved or loaded"

Test : Object ()
Test show: aBlock	[ (aBlock onError: [:e | ^e message asString putln]).  'no error' putln ]

[
    Test show: [LiveSystem load: 'build/image/shapes.so'].		"there is no Paint"
    Test show: [Image of: #('Nothing')].
]

"Another Point: objects that exist keep it, and the name gets the Point from the image."

Color : Object ( name )
Color name		[ ^name ]
Point : Object ( a b c )
Point sum		[ ^'sum of a, b and c' ]
Mine := [ Point new ]
Before := [ Point ]
Paint := [ nil ]
[ LiveSystem load: 'build/image/paint.so'.  Mine sum println.  (Before == Point) println.  Paint name println ]
[ (Point x: 1 y: 2) sum println.  (Point x: 1 y: 2) paint println ]

"An object of a family that does not describe its payload"

Raw := [ Array with: Object _vtable _delegate ]
[ Raw at: 1 put: _object _delegated.  Test show: [(Image of: #('Raw')) save: 'build/image/raw'] ]
