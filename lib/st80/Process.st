{ import: Coroutine }
{ import: OrderedCollection }

{ include <stdint.h> }
{ include <stdio.h> }
{ include <unistd.h> }

"[ ... ] fork starts a process.  All processes share the objects.  A process runs until it waits for
 something, or until its time slice ends.  A slice can end at each send and at the end of each loop.
 The program ends when its first process ends.

 One process runs at a time.  After  Processes threads: n , up to n processes run at the same time,
 and a process can go from one thread to another.  Processes that change the same object must use a
 Lock or a Channel, because others can see each step of a change.  A C function that waits keeps its
 thread."

"---- one process ----"

Process : Object (
    coroutine
    block
    value		"the answer of the block"
    isEnded
    waiting		"the Waiters that need the answer"
    waiter		"what this process waits for, or nil"
)

Process on: aBlock
[
    self := self new.
    block := aBlock.
    isEnded := false.
    waiting := OrderedCollection new.
    coroutine := Coroutine on: [self run]
]

"for the computation that already runs"

Process adopt
[
    self := self new.
    isEnded := false.
    waiting := OrderedCollection new.
    coroutine := Coroutine current
]

Process run
[
    Processes begin.
    value := block value.
    block := nil.
    Processes end: self
]

BlockClosure fork		"answers the new process"
[
    | process |
    process := Process on: self.
    Processes add: process.
    ^process
]

Process current			[ ^Processes current ]
Process yield			[ Processes yield ]
Process sleep: milliseconds	[ Processes sleep: milliseconds ]

Process isEnded			[ ^isEnded ]
Process coroutine		[ ^coroutine ]		"where it continues"
Process coroutine: aCoroutine	[ coroutine := aCoroutine ]

"Wait until the process has ended, and answer the value of its block.  This can be an _error."

Process wait
[
    | mine |
    Processes hold.
    isEnded
	ifTrue:  [Processes release]
	ifFalse:
	   [mine := Waiter new.
	    waiting add: mine.
	    mine wait].
    ^value
]

"The process has ended.  Nobody waits for it, so its error is a message."

Process end
[
    isEnded := true.
    waiting isEmpty ifTrue: [self report: value].
    waiting do: [:each | each wake].
    waiting := coroutine := nil
]

Process report: anObject
{
  if (bn_isError(v_anObject))
    {
      struct bn_error *error= (struct bn_error *)v_anObject;
      fflush(stdout);
      fprintf(stderr, "error in a process: ");
      if (error->method) fprintf(stderr, "%s:%d: ", error->method->file, error->line);
      fprintf(stderr, "%s: %s", bn_name(error->kind), bn_name(error->message));
      if (error->selector != bn_nil) fprintf(stderr, ": %s", bn_name(error->selector));
      fprintf(stderr, "\n");
    }
}

Process printOn: aStream	[ aStream nextPutAll: (isEnded == true ifTrue: ['an ended process'] ifFalse: ['a process']) ]

"---- a place to wait ----"

"A process that waits has a Waiter.  It can be in more than one queue, and only the first wake has an
 effect.  source and value are for the one that waits."

Waiter : Object ( process isAwake source value )

Waiter new
[
    self := super new.
    process := Processes current.
    isAwake := false
]

Waiter isAwake		[ ^isAwake ]
Waiter source		[ ^source ]
Waiter value		[ ^value ]
Waiter process		[ ^process ]

Waiter wake		[ self wake: nil value: nil ]

Waiter wake: anObject value: aValue
[
    isAwake ifTrue: [^self].
    isAwake := true.
    source := anObject.
    value := aValue.
    Processes add: process
]

"The current process stops here until something wakes me.  It holds the scheduler before this, and
 not after it."

Waiter wait
[
    | isDeadlock |
    isAwake ifFalse: [Processes switch].
    isDeadlock := isAwake not.
    isAwake := true.
    Processes release.
    isDeadlock ifTrue: [^Processes deadlock]
]

"---- a lock ----"

"One process at a time can be between acquire and release.  The others wait in the order of their
 arrival.  aLock do: aBlock  releases the lock also after a ^ out of the block.  A process that has
 the lock must not acquire it again."

Lock : Object ( isTaken waiting )

Lock new
[
    self := super new.
    isTaken := false.
    waiting := OrderedCollection new
]

Lock acquire
[
    | waiter |
    Processes hold.
    isTaken
	ifFalse: [isTaken := true.  Processes release]
	ifTrue:
	   [waiter := Waiter new.
	    waiting addLast: waiter.
	    waiter wait]
]

"The first process that waits gets the lock at once."

Lock release
[
    | next |
    Processes hold.
    [next isNil and: [waiting notEmpty]] whileTrue: [next := waiting removeFirst.  next isAwake ifTrue: [next := nil]].
    next isNil ifTrue: [isTaken := false] ifFalse: [next wake].
    Processes release
]

Lock do: aBlock
[
    self acquire.
    ^aBlock ensure: [self release]
]

"---- the scheduler ----"

"The object Processes has the state.  A program can give this name to a scheduler of its own."

Scheduler : Object (
    first		"the process of the program"
    ready		"the processes that can run"
    idle		"coroutines for a thread that has no process"
    sleeping		"pairs: a time and a Waiter, in the order of the times"
    slice		"in milliseconds, or nil before the first process starts"
    threads
)

Scheduler new
[
    self := super new.
    self current: (first := Process adopt).
    threads := 1.
    idle := OrderedCollection new.
    ready := OrderedCollection new.
    sleeping := OrderedCollection new
]

"The process on this thread, or nil.  Each thread has its own."

Scheduler current		{ return bn_currentProcess(); }
Scheduler current: aProcess	{ bn_setProcess(v_aProcess); }
Scheduler first			[ ^first ]

"From hold until release, the current process keeps the scheduler: it does not pause, and no other
 thread starts or stops a process.  They can nest.  A process that stops gives this to the next one."

Scheduler hold		{ bn_lockProcesses(); }
Scheduler release	{ bn_unlockProcesses(); }

"---- threads ----"

"The number of threads can only grow."

Scheduler threads		[ ^threads ]

Scheduler threads: anInteger
[
    slice isNil ifTrue: [self timeSlice: 10].
    [threads < anInteger]
	whileTrue:
	   [self startThread: [self idle].
	    threads := threads + 1]
]

Scheduler startThread: aBlock	{ return bn_startThread(v_aBlock); }
Scheduler processors		{ return bn_integer(sysconf(_SC_NPROCESSORS_ONLN)); }
Scheduler signal		{ bn_signalProcess(); }

"The scheduler interrupts a process after this time, if another one is ready.  0: never."

Scheduler timeSlice: milliseconds
[
    slice := milliseconds.
    self microseconds: milliseconds * 1000
]

{
  static int isTest= 0;

  static void pauseHook(void)
  {
    bn.send0(bn_intern("yield"), bn_import("Processes"));
    if (isTest) bn_requestPause(bn_context());
  }
}

Scheduler microseconds: anInteger
{
  bn.pause= pauseHook;
  bn_timeSlice(bn_isInteger(v_anInteger) ? (unsigned)bn_integerValue(v_anInteger) : 0);
}

"For tests: the processes change at each place where that is possible."

Scheduler pauseAlways
{
  bn.pause= pauseHook;
  bn_timeSlice(0);
  isTest= 1;
  bn_requestPause(bn_context());
}

Scheduler begin		{ if (isTest) bn_requestPause(bn_context()); }

Scheduler add: aProcess
[
    slice isNil ifTrue: [self timeSlice: 10].
    self hold.
    ready addLast: aProcess.
    self signal.
    self release
]

Scheduler yield
[
    self current isNil ifTrue: [^self].
    self hold.
    (ready isEmpty and: [sleeping isEmpty])
	ifFalse:
	   [ready addLast: self current.
	    self switch].
    self release
]

"The current process stops, and another one continues on this thread.  It can also be the same one."

Scheduler switch
[
    | here next |
    self hold.
    here := self current.
    here coroutine: Coroutine current.
    next := self next.
    next == here ifFalse: [(self coroutineFor: next) transfer: nil].
    self release
]

"The process that can run now, or nil."

Scheduler next
[
    self wakeSleeping.
    ^ready isEmpty ifFalse: [ready removeFirst]
]

Scheduler coroutineFor: aProcess
[
    self current: aProcess.
    aProcess isNil ifFalse: [^aProcess coroutine].
    ^idle isEmpty ifTrue: [Coroutine on: [self idle]] ifFalse: [idle removeLast]
]

"A thread without a process runs this, and waits for one.  If all threads wait and none of the
 processes sleeps, nothing can happen any more, and the first process gets an error."

Scheduler idle
[
    | next |
    [true]
	whileTrue:
	   [self hold.
	    next := self next.
	    (next isNil and: [(self waitUntil: (sleeping isEmpty ifFalse: [sleeping first first])) not]) ifTrue: [next := first].
	    next isNil
		ifFalse:
		   [idle addLast: Coroutine current.
		    (self coroutineFor: next) transfer: nil].
	    self release]
]

Scheduler deadlock	{ return bn_fail("deadlock", "all processes wait", bn_nil, bn_nil); }

"The scheduler stays on hold until the coroutine of the process has ended."

Scheduler end: aProcess
[
    self hold.
    aProcess end.
    Coroutine current next: (self coroutineFor: self next)
]

"---- time ----"

"in microseconds, from any fixed start"

Scheduler time		{ return bn_integer(bn_time()); }

"Wait for a signal or until the time.  false: nothing can end this wait."

Scheduler waitUntil: aTime	{ return bn_boolean(bn_waitForProcess(bn_isInteger(v_aTime) ? bn_integerValue(v_aTime) : -1)); }

Scheduler sleep: milliseconds
[
    | waiter |
    self hold.
    waiter := Waiter new.
    self wake: waiter after: milliseconds.
    waiter wait
]

Scheduler wake: aWaiter after: milliseconds
[
    | time index |
    time := self time + (milliseconds * 1000) truncated.
    sleeping add: nil.
    index := sleeping size.
    [index > 1 and: [(sleeping at: index - 1) first > time]]
	whileTrue:
	   [sleeping at: index put: (sleeping at: index - 1).
	    index := index - 1].
    sleeping at: index put: (Array with: time with: aWaiter).
    index = 1 ifTrue: [self signal]		"a thread can already wait for a later time"
]

Scheduler wakeSleeping
[
    | now |
    sleeping isEmpty ifTrue: [^self].
    now := self time.
    [sleeping notEmpty and: [sleeping first first <= now]] whileTrue: [sleeping removeFirst second wake]
]

Processes := [ Scheduler new ]
