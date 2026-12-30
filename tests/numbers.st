{ import: st80 }

"---- the limits of a SmallInteger ----"
[
    | max min big |
    max := SmallInteger maxVal.  min := SmallInteger minVal.
    (max + 1) println.  (min - 1) println.  (max * max) println.  (min * min) println.
    min negated println.  min abs println.  (min // -1) println.  (min quo: -1) println.
    (min negated negated = min) println.  (max + 1 - 1) isSmallInteger println.
    (max + 1) isSmallInteger println.
    (min \\ -1) println.  (min gcd: min) println.  (min bitShift: 1) println.  (1 bitShift: 63) println.
    (min bitShift: -200) println.  (min - 1 bitShift: -63) println.
    big := 3 raisedToInteger: 100.
    big println.  (big // -7) println.  (big \\ -7) println.  (big quo: -7) println.
    (big bitAnd: -256) println.  (big negated bitXor: 255) println.
    (big gcd: (6 raisedToInteger: 50)) println.
    (big = (big + 0)) println.  (big hash = (big + 1 - 1) hash) println.
    ((big printStringRadix: 16) = '5a4653ca673768565b41f775d6947d55cf3813d1') println.
    ((Integer readFrom: '123456789012345678901234567890' readStream base: 10) * -1) println.
    (Integer readFrom: '-16rff' readStream base: 10) println.
]

"---- kinds of numbers together ----"
[
    (1 / 3) println.  (6 / 3) println.  (1 / 3 + 1) println.  (1 + (1 / 3)) println.  (1 / 3 * 3) println.
    (1 / 2 + 0.25) println.  (0.25 + (1 / 2)) println.  (3 + 0.5) println.  (0.5 + 3) println.
    (1 = 1.0) println.  (1.0 = 1) println.  (1 hash = 1.0 hash) println.  ((1 / 2) = 0.5) println.  ((1 / 2) hash = 0.5 hash) println.
    (1 = 'one') println.  (1.0 = 'one') println.  (1 = nil) println.  (1 < 1.5) println.
    (2 raisedToInteger: 100) asFloat println.  1.0e25 truncated println.  -2.5 floor println.  -2.5 truncated println.
    0.1 println.  100.0 println.  1.0e100 println.  (0.1 + 0.2) println.  2.0 sqrt println.
    ((2 raisedToInteger: 70) asFloat hash = (2 raisedToInteger: 70) hash) println.
    -7 // 2.  (-7 // 2) println.  (-7 \\ 2) println.  (-7 quo: 2) println.  (7.5 \\ 2) println.
]

"---- counting ----"
[
    1 to: 3 do: [:i | i put].  3 downTo: 1 do: [:i | i put].  1 to: 7 by: 3 do: [:i | i put].  7 to: 1 by: -3 do: [:i | i put].
    3 timesRepeat: ['.' put].  '' putln.
]
