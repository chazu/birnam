{ import: Objects }

"I give the functions of the files Dispatch, Failures and Objects to the running system, in place of the
 functions of the C kernel.  After this, a new definition of one of these names changes the system at
 once.  The C kernel is still necessary to start, and it has the parts that talk to the operating system
 and the processor: memory, stacks, threads, libraries, and the interpreter."

{ (package kernel)
  ; When bind is not the function of the C kernel, compiled code remembers nothing.  So after the
  ; flush, nothing refers to the old cache.

  (kernel bind) (kernel bindIn)
  (kernel send0) (kernel send1) (kernel send2) (kernel send3) (kernel send4)
  (kernel send5) (kernel send6) (kernel send7) (kernel send8)
  (run ((extern bn_flush) 0))

  (kernel entry) (kernel flushEntries) (kernel lookup)
  (kernel place) (kernel offset) (kernel flushed)
  (kernel fail) (kernel intern) (kernel global)

  ; The new #lookup:for: is now the one whose answers go to the cache.

  (run (set-long@ (extern bn_defaultLookup) (search (vtableOf _vtable) lookupName)))
  (run ((extern bn_flush) 0))

  ; Compiled code can remember the answers of bind and the sends.  If a program changes one of them, that
  ; ends, until (run (kernel.accept 1)).  (run (kernel.accept 0)) also ends it.

  (define accept (extern bn_acceptSends))
  (run (accept 1))
}
