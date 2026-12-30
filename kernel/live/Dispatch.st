{ import: JoltDefinitions }

"How a message finds its method.  These are the functions of kernel/bn.c, in Jolt.

 A new definition of one of the names here changes the running system.  For example, search could look
 into more than one parent.  The answer of find must depend on the vtable and the selector only, or
 compiled code must not remember it: see accept in Kernel.st.  In the same way, find itself can remember
 only what search answers.

 Some of these functions run while the thread has the lock of the kernel: search, findKey, insert,
 remember and others.  They must not send messages, and they must return."

"---- payloads ----"

{ (package kernel)
  (form (vtableOf object)	(long@ object -1))

  (form (tally vtable)		(long@ vtable 0))
  (form (bindings vtable)	(long@ vtable 1))
  (form (delegate vtable)	(long@ vtable 2))
  (form (data vtable)		(long@ vtable 3))
  (form (removed vtable)	(long@ vtable 4))

  (form (keyOf assoc)		(long@ assoc 0))
  (form (valueOf assoc)		(long@ assoc 1))
  (form (originOf assoc)	(long@ assoc 2))

  (form (code closure)		(long@ closure 0))
  (form (arity closure)		(int@ closure 4))

  (form (size vector)		(long@ vector 0))
  (form (placeIn vector index)	(+ vector 8 (* 8 index)))	; the index starts at 0
  (form (element vector index)	(long@ (placeIn vector index)))

  (define words		(extern bn_pointers))			; memory that the collector looks into
  (define allocate	(extern bn_alloc))			; vtable, size of the payload in bytes
  (define newVector	(extern bn_vector))			; size, address of the elements or 0
  (define copyWords	(lambda (to from count) ((extern memmove) to from (* 8 count))))
  (define store		(extern bn_store))			; for a word that another thread can read at any time
  (define lock		(extern bn_lock))
  (define unlock	(extern bn_unlock))
  (define answering	(extern bn_answering))			; a closure that answers this value
  (define internal	(extern bn_intern))

  (define selectorVtable (vtableOf _selector))
  (define assocVtable	(vtableOf _assoc))
  (define closureVtable	(vtableOf _closure))
  (define vectorVtable	(vtableOf _vector))
  (define vtableVtable	(vtableOf _vtable))
  (define errorVtable	(vtableOf _error))

  (define lookupName	(internal "lookup:for:"))
  (define unknownName	(internal "doesNotUnderstand:"))
}

"---- families ----"

{ (package kernel)
  (define isBelow (lambda (vtable family)
    (if (! vtable) (return 0))
    (while (and (!= vtable nil) (!= vtable family)) (set vtable (delegate vtable)))
    (== vtable family)))

  (define isKindOf (lambda (object family)
    (if object (isBelow (vtableOf object) family) 0)))

  (define fail)						; see Failures.st
  (define call2)
  (define send1)

  (define wrongType (lambda (message receiver) (fail "wrongType" message nil receiver)))
}

"---- tables ----"

"The bindings of a vtable are assocs in the order of their definition.  The last one is the first that a
 search finds."

{ (package kernel)
  (define findKey (lambda (table key)		; the address of the place of the assoc, or 0
    (let ((first (placeIn (bindings table) 0)) (place (+ first (* 8 (tally table)))))
      (while (> place first)
	(set place (- place 8))
	(if (== (keyOf (long@ place)) key) (return place)))
      0)))

  (define insert (lambda (table index item)
    (let ((old (bindings table)) (count (tally table)))
      (if (== count (size old))
	(let ((larger (newVector (* 2 count) 0)))
	  (copyWords (placeIn larger 0) (placeIn old 0) count)
	  (set-long@ table 1 larger)
	  (set old larger)))
      (copyWords (placeIn old (+ index 1)) (placeIn old index) (- count index))
      (set-long@ (placeIn old index) item)
      (set-long@ table 0 (+ count 1)))))

  (define removeAt (lambda (table place)
    (let ((last (placeIn (bindings table) (- (tally table) 1))))
      (copyWords place (+ place 8) (/ (- last place) 8))
      (set-long@ last nil)
      (set-long@ table 0 (- (tally table) 1)))))

  (define newAssoc (lambda (key value)
    (let ((assoc (allocate assocVtable 24)))
      (set-long@ assoc 0 key)
      (set-long@ assoc 1 value)
      assoc)))

  (define newVtable (lambda (vtable parent)
    (let ((object (allocate vtable 40)))
      (set-long@ object 1 (newVector 4 0))
      (set-long@ object 2 parent)
      (set-long@ object 3 nil)
      (set-long@ object 4 nil)
      object)))
}

"---- the search ----"

{ (package kernel)
  (define search (lambda (vtable selector)	; a closure or nil
    (let (place)
      (while (!= vtable nil)
	(set place (findKey vtable selector))
	(if place (return (valueOf (long@ place))))
	(set vtable (delegate vtable)))
      nil)))
}

"---- the cache ----"

"An entry has a vtable, a selector, a closure, its code and its arity.  Sites in compiled code point to
 entries, so the struct bn_entry in bn.h must be the same.  An entry does not change, but its vtable
 becomes 0 when a method changes.  The cache has pairs of entries, and the newer one is the first."

{ (package kernel)
  (define pairs		2048)			; a power of 2
  (define pairShift	53)			; 64 - 11 bits
  (define cache		(words (* 16 pairs)))
  (define present	(words (* 8 256)))	; the number of entries for each hash of a selector

  (form (entryVtable entry)	(long@ entry 0))
  (form (entrySelector entry)	(long@ entry 1))
  (form (entryClosure entry)	(long@ entry 2))
  (form (matches entry vtable selector) (and entry (== (entryVtable entry) vtable) (== (entrySelector entry) selector)))

  (define hash (lambda (a b shift) (>>> (* (+ (>>> a 4) (* b 3)) 0x9E3779B97F4A7C15) shift)))
  (define pairFor (lambda (vtable selector) (+ cache (* 16 (hash vtable selector pairShift)))))
  (define presence (lambda (selector) (+ present (* 8 (& (>>> selector 4) 255)))))

  (define entry (lambda (vtable selector)	; or 0
    (let ((pair (pairFor vtable selector)) (each (long@ pair 0)))
      (if (matches each vtable selector) (return each))
      (set each (long@ pair 1))
      (if (matches each vtable selector) each 0))))

  (define discard (lambda (place)
    (let ((old (long@ place)) counter)
      (if (! old) (return 0))
      (store old 0)
      (set counter (presence (entrySelector old)))
      (set-long@ counter (- (long@ counter) 1))
      (store place 0))))

  (define remember (lambda (vtable selector closure)
    (let ((pair (pairFor vtable selector)) (new (words 40)) (counter (presence selector)))
      (set-long@ new 0 vtable)
      (set-long@ new 1 selector)
      (set-long@ new 2 closure)
      (set-long@ new 3 (code closure))
      (set-int@ new 8 (arity closure))
      (discard (+ pair 8))
      (store (+ pair 8) (long@ pair))
      (store pair new)
      (set-long@ counter (+ (long@ counter) 1)))))

  (define flushEntries (lambda (selector)	; 0: all
    (let ((place cache) (end (+ cache (* 16 pairs))) old)
      (lock)
      (if (or (! selector) (long@ (presence selector)))
	(while (< place end)
	  (set old (long@ place))
	  (if (and old (or (! selector) (== (entrySelector old) selector)))
	    (discard place))
	  (set place (+ place 8))))
      (unlock))))
}

"---- the method for a message ----"

"A family can have its own #lookup:for:.  Then its answers do not go to the cache, because they can
 depend on the receiver, or on anything else."

{ (package kernel)
  (form (defaultLookup) (long@ (extern bn_defaultLookup)))

  (define lookup (lambda (vtable selector)	; the method that every receiver gets, or nil if that is not certain
    (let ((found nil))
      (lock)
      (if (== (search (vtableOf vtable) lookupName) (defaultLookup))
	(set found (search vtable selector)))
      (unlock)
      found)))

  (define find (lambda (selector vtable receiver)	; a closure, nil or an _error
    (let ((found (entry vtable selector)) special)
      (if found (return (entryClosure found)))
      (lock)
      (set special (search (vtableOf vtable) lookupName))
      (if (== special (defaultLookup))
	(begin
	  (set found (search vtable selector))
	  (if (isKindOf found closureVtable) (remember vtable selector found))
	  (unlock)
	  (return found)))
      (unlock)
      (if (== special nil) (return nil))
      (set found (call2 special vtable selector receiver))
      (if (or (== found nil) (isKindOf found errorVtable) (isKindOf found closureVtable)) (return found))
      (wrongType "lookup:for: must answer a _closure or nil" vtable))))

  (define bindIn (lambda (selector vtable receiver)	; the closure to call
    (if (! (& ((extern bn_check)) 1)) (return (answering ((extern bn_fullStackIn) selector receiver))))
    (if (! receiver) (return (answering (fail "noObject" "the receiver is the word 0" selector nil))))
    (let (closure)
      (while 1
	(set closure (find selector vtable receiver))
	(if (== closure nil)
	  (begin
	    (if (== selector unknownName) ((extern bn_stop) "no method for doesNotUnderstand:" ""))
	    (set closure (send1 unknownName receiver selector))
	    (if (== closure retry) (continue))))
	(if (isKindOf closure closureVtable) (return closure))
	(if (isKindOf closure errorVtable) (return (answering closure)))
	(return (answering (wrongType "doesNotUnderstand: must answer a _closure" receiver)))))))

  (define bind (lambda (selector receiver) (bindIn selector (if receiver (vtableOf receiver) 0) receiver)))
}

"---- calls and sends ----"

"A closure with another arity can collect its arguments in a _vector.  The C function does that."

{ (package kernel)
  (define call0 (lambda (closure receiver)
    (if (== (arity closure) 0) ((code closure) closure receiver) ((extern bn_call0) closure receiver))))
  (define call1 (lambda (closure receiver a)
    (if (== (arity closure) 1) ((code closure) closure receiver a) ((extern bn_call1) closure receiver a))))
  (define call2 (lambda (closure receiver a b)
    (if (== (arity closure) 2) ((code closure) closure receiver a b) ((extern bn_call2) closure receiver a b))))
  (define call3 (lambda (closure receiver a b c)
    (if (== (arity closure) 3) ((code closure) closure receiver a b c) ((extern bn_call3) closure receiver a b c))))
  (define call4 (lambda (closure receiver a b c d)
    (if (== (arity closure) 4) ((code closure) closure receiver a b c d) ((extern bn_call4) closure receiver a b c d))))
  (define call5 (lambda (closure receiver a b c d e)
    (if (== (arity closure) 5) ((code closure) closure receiver a b c d e) ((extern bn_call5) closure receiver a b c d e))))
  (define call6 (lambda (closure receiver a b c d e f)
    (if (== (arity closure) 6) ((code closure) closure receiver a b c d e f) ((extern bn_call6) closure receiver a b c d e f))))
  (define call7 (lambda (closure receiver a b c d e f g)
    (if (== (arity closure) 7) ((code closure) closure receiver a b c d e f g) ((extern bn_call7) closure receiver a b c d e f g))))
  (define call8 (lambda (closure receiver a b c d e f g h)
    (if (== (arity closure) 8) ((code closure) closure receiver a b c d e f g h) ((extern bn_call8) closure receiver a b c d e f g h))))
  (define send0 (lambda (selector receiver) (call0 (bind selector receiver) receiver)))
  (define send1 (lambda (selector receiver a) (call1 (bind selector receiver) receiver a)))
  (define send2 (lambda (selector receiver a b) (call2 (bind selector receiver) receiver a b)))
  (define send3 (lambda (selector receiver a b c) (call3 (bind selector receiver) receiver a b c)))
  (define send4 (lambda (selector receiver a b c d) (call4 (bind selector receiver) receiver a b c d)))
  (define send5 (lambda (selector receiver a b c d e) (call5 (bind selector receiver) receiver a b c d e)))
  (define send6 (lambda (selector receiver a b c d e f) (call6 (bind selector receiver) receiver a b c d e f)))
  (define send7 (lambda (selector receiver a b c d e f g) (call7 (bind selector receiver) receiver a b c d e f g)))
  (define send8 (lambda (selector receiver a b c d e f g h) (call8 (bind selector receiver) receiver a b c d e f g h)))
}

"---- the messages of a vtable ----"

{ (package kernel)
  (method _vtable lookup:for: (self selector receiver)
    (let (found)
      (lock)
      (set found (search self selector))
      (unlock)
      found))

  (define changed (lambda (selector) ((extern bn_flush) (if (== selector lookupName) 0 selector))))

  (method _vtable methodAt:put: (self selector closure)
    (let (place)
      (if (! (isKindOf selector selectorVtable)) (return (wrongType "methodAt:put: expects a _selector" selector)))
      (if (! (isKindOf closure closureVtable)) (return (wrongType "methodAt:put: expects a _closure" closure)))
      (lock)
      (set place (findKey self selector))
      (if place
	(set-long@ (long@ place) 1 closure)
	(insert self (tally self) (newAssoc selector closure)))
      (changed selector)
      (unlock)
      closure))

  (method _vtable _removeMethod: (self selector)
    (let (place)
      (lock)
      (set place (findKey self selector))
      (if (! place)
	(begin
	  (unlock)
	  (return (fail "undefinedName" "this vtable has no method for the selector" selector self))))
      (if (originOf (long@ place)) (noteRemoved self selector))	; it came from a library
      (removeAt self place)
      (changed selector)
      (unlock)
      self))

  (define noteRemoved (lambda (vtable selector)
    (let ((old (removed vtable)) (count (if (== old nil) 0 (size old))) (all (newVector (+ count 1) 0)))
      (if count (copyWords (placeIn all 0) (placeIn old 0) count))
      (set-long@ (placeIn all count) selector)
      (set-long@ vtable 4 all))))

  (method _vtable _delegate (self) (delegate self))
  (method _vtable _delegated (self) (newVtable (vtableOf self) self))

  (method _vtable _delegate: (self parent)
    (let ((each parent))
      (if (and (!= parent nil) (! (isKindOf parent vtableVtable))) (return (wrongType "_delegate: expects a _vtable or nil" parent)))
      (while (!= each nil)
	(if (== each self) (return (fail "delegationCycle" "a vtable cannot delegate to itself" nil self)))
	(set each (delegate each)))
      (lock)
      (set-long@ self 2 parent)
      ((extern bn_flush) 0)
      (unlock)
      self))

  ; After this, a method for the vtable of this vtable is for this family only.

  (method _vtable _own (self)
    (let (vtable)
      (lock)
      (if (!= (data (vtableOf self)) self)
	(begin
	  (set vtable (newVtable (vtableOf (vtableOf self)) (vtableOf self)))
	  (set-long@ vtable 3 self)
	  (set-long@ self -1 vtable)))
      (unlock)
      self))
}
