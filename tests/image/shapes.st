{ import: Image }

"An image with some names.  Color and Paint are only references in it."

Color : Object ( name )
Color name		[ ^name ]
Color name: a		[ name := a ]
Paint := [ Color new name: 'paint of the image'; yourself ]

Point : Object ( x y )
Point x: a y: b		[ self := self new.  x := a.  y := b ]
Point sum		[ ^x + y ]
Point paint		[ ^Paint name ]
Line : Object ( from to )
Line from: a to: b	[ self := self new.  from := a.  to := b ]
Line sum		[ ^from sum + to sum ]
Unit := [ Line from: (Point x: 0 y: 0) to: (Point x: 1 y: 1) ]
String shout		[ ^self, '!' ]
String whisper		[ ^self, '...' ]

[
    (Image of: #('Point' 'Line' 'Unit')) add: 'String' method: #shout; save: 'build/image/shapes'.
    (Image of: #('Point' 'Paint')) save: 'build/image/paint'.
]
