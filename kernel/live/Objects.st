{ import: Failures }

"Ordinary objects: named slots, clones, and behavior for one object.  These are the functions of
 kernel/object.c, in Jolt.

 The data of a vtable is a _layout.  It has the names of the slots with a fixed place, and the names
 that were added later.  The first word of an object is nil, or a _vector with the names and values of
 added slots.  The fixed slots follow."

{ (package kernel)
  (form (extra object)		(long@ object 0))
  (form (slotIn object index)	(long@ object (+ 1 index)))	; the index starts at 0
  (form (ownerOf layout)	(long@ layout 0))
  (form (fixedIn layout)	(long@ layout 1))
  (form (addedIn layout)	(long@ layout 2))

  (define layoutVtable (vtableOf (data (vtableOf Object))))

  (define newLayout (lambda (owner fixed)
    (let ((layout (allocate layoutVtable 24)))
      (set-long@ layout 0 owner)
      (set-long@ layout 1 fixed)
      (set-long@ layout 2 (newVector 0 0))
      layout)))

  (define newFamily (lambda (parent owner fixed)
    (let ((vtable (newVtable (vtableOf parent) parent)))
      (set-long@ vtable 3 (newLayout owner fixed))
      vtable)))

  (define newObject (lambda (vtable fixed)
    (let ((count (size fixed)) (object (allocate vtable (* 8 (+ 1 count)))))
      (set-long@ object 0 nil)
      (while (> count 0)
	(set-long@ object count nil)
	(set count (- count 1)))
      object)))

  ; An integer can delegate to Object, but its payload does not have slots.  Then the layout is 0.

  (define layoutOf (lambda (object)
    (let ((layout (data (vtableOf object))))
      (if (isKindOf layout layoutVtable) layout 0))))

  (define notOrdinary (lambda (object) (fail "notOrdinary" "the payload of this object does not contain slots" nil object)))
  (define noSlot (lambda (object name) (fail "noSlot" "the object has no slot with this name" name object)))

  (define indexOf (lambda (vector item)	; or -1
    (let ((i (size vector)))
      (while (> i 0)
	(set i (- i 1))
	(if (== (element vector i) item) (return i)))
      -1)))

  ; A family that delegates to this one has the slots that are added here, too.

  (define isAdded (lambda (object name)
    (let ((vtable (vtableOf object)))
      (while (!= vtable nil)
	(if (and (isKindOf (data vtable) layoutVtable) (>= (indexOf (addedIn (data vtable)) name) 0)) (return 1))
	(set vtable (delegate vtable)))
      0)))

  (define larger (lambda (vector count)		; a copy with space for more
    (let ((new (newVector (+ (size vector) count) 0)))
      (copyWords (placeIn new 0) (placeIn vector 0) (size vector))
      new)))

  (define with (lambda (vector item)
    (let ((new (larger vector 1)))
      (set-long@ (placeIn new (size vector)) item)
      new)))

  ; The address of a slot, or 0.  An added slot has none before the first store.

  (define slotPlace (lambda (object name)
    (let ((index (indexOf (fixedIn (layoutOf object)) name)) (more (extra object)))
      (if (>= index 0) (return (+ object 8 (* 8 index))))
      (if (== more nil) (return 0))
      (set index 0)
      (while (< index (size more))
	(if (== (element more index) name) (return (placeIn more (+ index 1))))
	(set index (+ index 2)))
      0)))
}

"---- the messages ----"

{ (package kernel)
  (method Object _slotAt: (self name)
    (let (place)
      (if (! (layoutOf self)) (return (notOrdinary self)))
      (set place (slotPlace self name))
      (if place (return (long@ place)))
      (if (isAdded self name) nil (noSlot self name))))

  (method Object _slotAt:put: (self name value)
    (let (place more)
      (if (! (layoutOf self)) (return (notOrdinary self)))
      (set place (slotPlace self name))
      (if place (begin (set-long@ place value) (return value)))
      (if (! (isAdded self name)) (return (noSlot self name)))
      (set more (extra self))
      (if (== more nil) (set more (newVector 0 0)))
      (store self (with (with more name) value))
      value))

  (method Object _slotNames (self)
    (let ((vtable (vtableOf self)) names added)
      (if (! (layoutOf self)) (return (notOrdinary self)))
      (set names (fixedIn (layoutOf self)))
      (while (!= vtable nil)
	(if (isKindOf (data vtable) layoutVtable)
	  (let ((count (size names)))
	    (set added (addedIn (data vtable)))
	    (set names (larger names (size added)))
	    (copyWords (placeIn names count) (placeIn added 0) (size added))))
	(set vtable (delegate vtable)))
      names))

  (method Object _addSlot: (self name)
    (let ((layout (layoutOf self)))
      (if (! layout) (return (notOrdinary self)))
      (if (! (isKindOf name selectorVtable)) (return (fail "wrongType" "a slot name must be a _selector" nil name)))
      (if (or (slotPlace self name) (isAdded self name)) (return (fail "slotExists" "the object has this slot" name self)))
      (lock)
      (set-long@ layout 2 (with (addedIn layout) name))
      (unlock)
      self))

  (define withSlots (lambda (self names)
    (let ((i 0) fixed name)
      (if (! (layoutOf self)) (return (notOrdinary self)))
      (set fixed (fixedIn (layoutOf self)))
      (if (! (isKindOf names vectorVtable)) (return (fail "wrongType" "the slot names must be a _vector" nil names)))
      (while (< i (size names))
	(set name (element names i))
	(if (! (isKindOf name selectorVtable)) (return (fail "wrongType" "a slot name must be a _selector" nil name)))
	(if (isAdded self name) (return (fail "slotExists" "the parent has this slot" name self)))
	(if (>= (indexOf fixed name) 0) (return (fail "slotExists" "the slot has two definitions" name self)))
	(set fixed (with fixed name))
	(set i (+ i 1)))
      (newObject (newFamily (vtableOf self) nil fixed) fixed))))

  (method Object _slots: (self names) (withSlots self names))
  (method Object _delegated (self) (withSlots self (newVector 0 0)))

  ; A clone shares the behavior.  If it belonged to one object, it now belongs to none, so a later
  ; #_own cannot change the clone.

  (define share (lambda (self layout) (if (== (ownerOf layout) self) (set-long@ layout 0 nil))))

  (method Object clone (self)
    (let ((layout (layoutOf self)) copy)
      (if (! layout) (return (notOrdinary self)))
      (set copy (newObject (vtableOf self) (fixedIn layout)))
      (copyWords (+ copy 8) (+ self 8) (size (fixedIn layout)))
      (if (!= (extra self) nil) (set-long@ copy 0 (larger (extra self) 0)))
      (share self layout)
      copy))

  (method Object _new (self)
    (let ((layout (layoutOf self)))
      (if (! layout) (return (notOrdinary self)))
      (share self layout)
      (newObject (vtableOf self) (fixedIn layout))))

  (method Object _own (self)
    (let ((layout (layoutOf self)))
      (if (! layout) (return (notOrdinary self)))
      (if (!= (ownerOf layout) self) (set-long@ self -1 (newFamily (vtableOf self) self (fixedIn layout))))
      self))
}

"---- places for compiled code ----"

"A fixed slot has the same place in all objects with the same vtable, until the family gets another
 method for one of the two messages.  Compiled code remembers a struct bn_place: a vtable, a name, and
 the number of the word in the payload.  A slot without a fixed place has -1."

{ (package kernel)
  (define getName	(internal "_slotAt:"))
  (define putName	(internal "_slotAt:put:"))
  (define standardGet	(search (vtableOf Object) getName))
  (define standardPut	(search (vtableOf Object) putName))
  (define places	(words (* 8 4096)))	; an entry with the hash n is at n or n ^ 1
  (define placeShift	52)			; 64 - 12 bits
  (define noPlace	(extern bn_noPlace))

  (define offset (lambda (vtable name)
    (let ((layout (data vtable)) index)
      (if (or (!= (lookup vtable getName) standardGet) (!= (lookup vtable putName) standardPut)) (return -1))
      (if (! (isKindOf layout layoutVtable)) (return -1))
      (set index (indexOf (fixedIn layout) name))
      (if (< index 0) -1 (+ index 1)))))

  (define newPlace (lambda (vtable name)
    (let ((new (words 24)))
      (set-long@ new 0 vtable)
      (set-long@ new 1 name)
      (set-long@ new 2 (offset vtable name))
      new)))

  (define place (lambda (object name)
    (let ((vtable (vtableOf object)) (index (hash vtable name placeShift)) (other (^ index 1)) (found 0) each)
      (lock)
      (set each (long@ places index))
      (if (matches each vtable name) (set found each))
      (set each (long@ places other))
      (if (matches each vtable name) (set found each))
      (if (! found)
	(begin
	  (set found (newPlace vtable name))
	  (if each (store each 0))
	  (store (+ places (* 8 other)) (long@ places index))
	  (store (+ places (* 8 index)) found)))
      (unlock)
      (if (== (long@ found 2) -1) noPlace found))))

  (define flushed (lambda (selector)		; the methods for this selector changed.  0: all
    (let ((i 0) each)
      (if (and selector (!= selector getName) (!= selector putName)) (return 0))
      (while (< i 4096)
	(set each (long@ places i))
	(if each
	  (begin
	    (store each 0)
	    (store (+ places (* 8 i)) 0)))
	(set i (+ i 1))))))
}
