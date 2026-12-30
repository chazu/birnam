{ import: Kernel }
{ import: Image }

"An image with the kernel in birnam and a change of it.  kernel-check.st looks at it in a new process."

{ (package kernel)
  (define searches 0)
  (define searchOne search)
  (define search (lambda (vtable selector) (set searches (+ searches 1)) (searchOne vtable selector)))
  (define triple (lambda (n) (* 3 n)))
}

Object searches		{ (return ((extern bn_integer) kernel.searches)) }

Point : Object ( x )
Point x: a		[ self := self new.  x := a ]
Point x			[ ^x ]
{ (package kernel) (method Point third (self) (send1 getName self (internal "x"))) }
Point triple		[ ^self triple: x ]
Point triple: n		{ (return ((extern bn_integer) (kernel.triple ((extern bn_integerValue) n)))) }

P := [ Point x: 14 ]

[ P x println.  P triple println.  P third println ]
[ [(Image of: #('Point')) save: 'build/image/part'] onError: [:error | error asString println] ]
[ Image save: 'build/image/changed' ]
