{ import: Dispatch }

"Failures, selectors and global names.  These are the functions of kernel/bn.c, in Jolt."

"---- failures ----"

"The state of a computation is a struct bn_context, and a call has a struct bn_frame.  A handler is an
 object that gets #handle:.  The first answer that is not an _error is the value of the operation that
 failed.  While a handler runs, only the outer ones are active."

{ (package kernel)
  (form (frameOf context)	(long@ context 3))
  (form (handlersOf context)	(long@ context 4))
  (form (outerHandler handler)	(long@ handler 0))
  (form (handlerObject handler)	(long@ handler 1))
  (form (methodOf frame)	(long@ frame 1))
  (form (lineOf frame)		(int@ frame 6))

  (define handleName (internal "handle:"))

  (define newError (lambda (kind message selector receiver frame)
    (let ((error (allocate errorVtable 48)))
      (set-long@ error 0 (internal kind))
      (set-long@ error 1 (internal message))
      (set-long@ error 2 (if selector selector nil))
      (set-long@ error 3 (if receiver receiver nil))
      (set-long@ error 4 (if frame (methodOf frame) 0))
      (set-int@ error 10 (if frame (lineOf frame) 0))
      error)))

  (define fail (lambda (kind message selector receiver)
    (let ((context ((extern bn_context))) (saved (handlersOf context)) (handler saved)
	  (error (newError kind message selector receiver (frameOf context))) (answer error))
      (while (and handler (== answer error))
	(set-long@ context 4 (outerHandler handler))
	(set answer (send1 handleName (handlerObject handler) error))
	(if (isKindOf answer errorVtable) (set answer error))	; a handler that fails has not handled anything
	(set handler (outerHandler handler)))
      (set-long@ context 4 saved)
      answer)))

  (method _object doesNotUnderstand: (self selector)
    (let ((answer (fail "doesNotUnderstand" "no method for this selector" selector self)))
      (if (== answer retry) answer (answering answer))))

  (method _object _vtable (self) (vtableOf self))
  (method _object _delegated (self) (allocate (newVtable (vtableOf (vtableOf self)) (vtableOf self)) 0))
  (method _object isError (self) false)

  (method _error doesNotUnderstand: (self selector) (answering self))
  (method _error isError (self) true)
  (method _error kind (self) (long@ self 0))
  (method _error message (self) (long@ self 1))
  (method _error selector (self) (long@ self 2))
  (method _error receiver (self) (long@ self 3))
}

"---- names ----"

"The table of selectors is in the order of the names."

{ (package kernel)
  (define intern (lambda (text)
    (let ((table (long@ (extern bn_selectorTable))) (low 0) high middle order selector)
      (lock)
      (set high (tally table))
      (while (< low high)
	(set middle (/ (+ low high) 2))
	(set selector (element (bindings table) middle))
	(set order (compare (long@ selector 1) text))
	(if (! order) (begin (unlock) (return selector)))
	(if (< order 0) (set low (+ middle 1)) (set high middle)))
      (set selector (newSelector text))
      (insert table low selector)
      (unlock)
      selector)))

  (define compare (lambda (a b)		; C answers an int, which has 32 bits
    (>> (<< ((extern strcmp) a b) 32) 32)))

  (define newSelector (lambda (text)
    (let ((selector (allocate selectorVtable 16)) (size ((extern strlen) text)) (copy ((extern bn_bytes) (+ size 1))))
      ((extern memcpy) copy text size)
      (set-long@ selector 0 size)
      (set-long@ selector 1 copy)
      selector)))

  (define global (lambda (name make)	; the _assoc, or 0
    (let ((table (long@ (extern bn_globalTable))) place assoc)
      (lock)
      (set place (findKey table name))
      (if place (set assoc (long@ place)))
      (if (and (! place) make)
	(begin
	  (set assoc (newAssoc name nil))
	  (insert table (tally table) assoc)))
      (unlock)
      assoc)))
}
