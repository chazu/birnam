{ import: st80 }

"A running system with its own Point loads the image: the Point stays the same object, and its
 clones get the new methods."

Color : Object ( name )
Color name		[ ^'the color ', name ]
Color name: a		[ name := a ]
Paint := [ Color new name: 'paint of this process'; yourself ]

Point : Object ( x y )
Point x			[ ^x ]
Point sum		[ ^'old sum' ]
Mine := [ | p |  p := Point new.  p _slotAt: #x put: 20; _slotAt: #y put: 22.  p ]
Before := [ Point ]
[ Mine sum println ]
