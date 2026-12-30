{ import: Kernel }

"The kernel in birnam, and changes of it while it runs."

"---- a second parent ----"

Animal : Object ( name )
Animal name: aString	[ self := self new.  name := aString ]
Animal name		[ ^name ]
Duck : Animal ()
Swimmer : Object ()
Swimmer swim		[ ^self name, ' swims' ]
Duck waddle		[ ^self name, ' waddles' ]

Donald := [ Duck name: 'Donald' ]

Object try: aBlock	[ ^aBlock onError: [:error | error selector] ]
Object repeat: aBlock	[ | last |  1 to: 200 do: [:i | last := aBlock value].  ^last ]

[ (nil repeat: [Donald waddle]) println.  (nil repeat: [nil try: [Donald swim]]) println ]

{ (package kernel)
  (define secondOf 0) (define secondParent 0)

  (define searchOne (lambda (vtable selector)
    (let (place)
      (while (!= vtable nil)
	(set place (findKey vtable selector))
	(if place (return (valueOf (long@ place))))
	(set vtable (delegate vtable)))
      nil)))

  (define search (lambda (vtable selector)
    (let ((found (searchOne vtable selector)))
      (if (and (== found nil) (== vtable secondOf)) (searchOne secondParent selector) found))))
}

Object beside: family	{ (set kernel.secondOf (long@ self -1))  (set kernel.secondParent (long@ family -1)) }

[ Duck beside: Swimmer ]
{ (run ((extern bn_flush) 0)) }

[ (nil repeat: [Donald waddle]) println.  (nil repeat: [Donald swim]) println.  (nil try: [3 swim]) println ]

"---- a count of the searches ----"

{ (package kernel)
  (define searches 0)
  (define search (lambda (vtable selector) (set searches (+ searches 1)) (searchOne vtable selector)))
}

Object searches		{ (return ((extern bn_integer) kernel.searches)) }

"The optimizer also searches, but the sends in the loop do not: compiled code remembers."

Object searchesFor: count
[
    | before |
    before := self searches.
    1 to: count do: [:i | Donald waddle].
    ^self searches - before
]

[ | before |
  before := nil searches.
  nil repeat: [Donald waddle].
  (nil searches > before) println.
  ((nil searchesFor: 100000) < 10000) println.
  (nil try: [Donald swim]) println ]

"---- a send that does more: compiled code must ask each time ----"

{ (package kernel)
  (define calls 0) (define watched 0)
  (define bind (lambda (selector receiver)
    (if (== selector watched) (set calls (+ calls 1)))
    (bindIn selector (if receiver (vtableOf receiver) 0) receiver)))
}

Object watch: selector	{ (set kernel.calls 0)  (set kernel.watched selector) }
Object calls		{ (return ((extern bn_integer) kernel.calls)) }

[ nil watch: #waddle.  nil repeat: [Donald waddle].  nil calls println ]

{ (run (kernel.accept 1)) }

[ nil watch: #waddle.  nil repeat: [Donald waddle].  (nil calls < 200) println ]

"---- slots ----"

"A read of a slot that has no value gives a symbol."

{ (package kernel)
  (method Animal _slotAt: (self name)
    (let ((place (slotPlace self name)) (value (long@ place)))
      (if (== value nil) (internal "unknown") value)))
}

[ (nil repeat: [Donald name]) println.  (nil repeat: [(Duck name: nil) name]) println ]

"---- failures ----"

Failures := [ OrderedCollection new ]
{ (package kernel)
  (define failures 0)
  (define oldFail fail)
  (define fail (lambda (kind message selector receiver)
    (set failures (+ failures 1))
    (oldFail kind message selector receiver)))
}

Object failures		{ (return ((extern bn_integer) kernel.failures)) }

[ (nil try: [3 nosuch]) println.  (nil try: [3 nosuch]) println.  nil failures println ]
