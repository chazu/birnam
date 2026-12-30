{ import: Coroutine }
{ import: OrderedCollection }

{ include <stdint.h> }
{ include <stdio.h> }
{ include <time.h> }

"[ ... ] fork starts a process.  All processes share the objects.  One of them runs until it waits for
 something, or until its time slice ends.  A slice can end at each send and at the end of each loop.
 The program ends when its first process ends."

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
Process coroutine		[ ^coroutine ]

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

"The current process stops here until something wakes me.  It holds the processor before this, and
 not after it."

Waiter wait
[
    isAwake ifFalse: [Processes switch].
    Processes release.
    isAwake ifFalse: [isAwake := true.  ^Processes deadlock]
]

"---- the scheduler ----"

"The object Processes has the state.  A program can give this name to a scheduler of its own."

Scheduler : Object (
    first		"the process of the program"
    current
    ready		"the processes that can run"
    sleeping		"pairs: a time and a Waiter, in the order of the times"
    slice		"in milliseconds, or nil before the first process starts"
)

Scheduler new
[
    self := super new.
    first := current := Process adopt.
    ready := OrderedCollection new.
    sleeping := OrderedCollection new
]

Scheduler current	[ ^current ]
Scheduler first		[ ^first ]

"The current process keeps the processor from hold until release.  They can nest."

Scheduler hold		{ bn_hold(); }
Scheduler release	{ bn_release(); }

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
    self release
]

Scheduler yield
[
    (ready isEmpty and: [sleeping isEmpty]) ifTrue: [^self].
    self hold.
    ready addLast: current.
    self switch.
    self release
]

"Another process continues.  It can also be the same one."

Scheduler switch
[
    | next |
    self hold.
    next := self next.
    next == current
	ifFalse:
	   [current := next.
	    next coroutine transfer: nil].
    self release
]

"The process that can run now.  If there is none, the program waits for the first of those that
 sleep.  If none sleeps, nothing can happen any more, and the first process gets an error."

Scheduler next
[
    self wakeSleeping.
    [ready isEmpty]
	whileTrue:
	   [sleeping isEmpty ifTrue: [^first].
	    self pauseUntil: sleeping first first.
	    self wakeSleeping].
    ^ready removeFirst
]

Scheduler deadlock	{ return bn_fail("deadlock", "all processes wait", bn_nil, bn_nil); }

Scheduler end: aProcess
[
    | next |
    self hold.
    aProcess end.
    next := self next.
    current := next.
    Coroutine current next: next coroutine
]

"---- time ----"

"in microseconds, from any fixed start"

Scheduler time
{
  struct timespec now;
  clock_gettime(CLOCK_MONOTONIC, &now);
  return bn_integer((int64_t)now.tv_sec * 1000000 + now.tv_nsec / 1000);
}

Scheduler pauseUntil: microseconds
{
  struct timespec now;
  int64_t left= 0;
  fflush(stdout);
  clock_gettime(CLOCK_MONOTONIC, &now);
  left= bn_integerValue(v_microseconds) - ((int64_t)now.tv_sec * 1000000 + now.tv_nsec / 1000);
  if (left <= 0) return v_self;
  now.tv_sec= left / 1000000;
  now.tv_nsec= left % 1000000 * 1000;
  nanosleep(&now, 0);
}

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
    sleeping at: index put: (Array with: time with: aWaiter)
]

Scheduler wakeSleeping
[
    | now |
    sleeping isEmpty ifTrue: [^self].
    now := self time.
    [sleeping notEmpty and: [sleeping first first <= now]] whileTrue: [sleeping removeFirst second wake]
]

Processes := [ Scheduler new ]
