{ import: BlockClosure }

"A coroutine is a computation with its own stack.  The kernel has these messages:

    Coroutine on: aBlock	a new one.  It does not run yet
    Coroutine current		the one that runs
    aCoroutine transfer: value	the current one stops, and aCoroutine continues
    aCoroutine next: another	another continues when the block of aCoroutine ends.  At first, this is the one that started it
    aCoroutine isEnded, isStopped, next

 A coroutine that starts gives the value to its block, if that has a parameter.  A coroutine that
 continues gets the value as the answer of its last transfer:.  At the end, the value is the answer
 of the block.  ^ in the block cannot leave the coroutine: that is the error deadReturn.

 Processes are easier to use.  See Process.st."

Coroutine := [ _coroutine _vtable _delegate: Object _vtable.  _coroutine ]

Coroutine printOn: aStream
[
    aStream nextPutAll: (self isEnded ifTrue: ['an ended coroutine'] ifFalse: ['a coroutine'])
]
