{ import: shapes }

"own.st ran before this file."

[
    Mine sum println.  Mine x println.  (Before == Point) println.
    Unit sum println.  Mine paint println.
    'hey' shout println.
    (['hey' whisper] onError: [:e | e kind]) println.
    ((Point x: 1 y: 2) _vtable == Mine _vtable) println.
]
Line sum		[ ^0 ]
[ Unit sum println ]
