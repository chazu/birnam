{ import: st80 }

"Definitions for Jolt between the methods."

{
  (define limit 10)
  (form (squared n) (* n n))
  (form (twice n) (+ n n))
  (define double (lambda (n) (twice n)))
  (define sum (lambda (n) (if (> n limit) 0 (+ (squared n) (sum (+ n 1))))))	; it calls itself
  (define integer (extern bn_integer))
  (define valueOf (extern bn_integerValue))
}

Integer doubled		{ (return (integer (double (valueOf self)))) }
Object sum		{ (return (integer (sum 1))) }

[ 21 doubled println.  nil sum println ]

"A new definition changes the code that exists."

{ (define double (lambda (n) (* n 3)))  (define limit (+ 1 2)) }

[ 21 doubled println.  nil sum println ]

"a method without a frame, and birnam names"

Total := [ 100 ]

{ (method Integer plus:and: (self a b) (integer (+ (valueOf self) (valueOf a) (valueOf b) (valueOf Total)))) }

[ (1 plus: 2 and: 3) println.  Total := 0.  (1 plus: 2 and: 3) println ]

{ (method Integer describe (self) (if (== self nil) true false)) }

[ 3 describe println ]

"errors"

{ (define broken (lambda (n) (missing n))) }
