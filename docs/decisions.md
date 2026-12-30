# Decisions

These are the agreed design decisions for the new birnam. If an older document in the git history says something else, this file is correct.

## Goals

- The system is live. As much of it as possible can change while it runs.
- It is fast, with a method cache, and later an optimizer with deoptimization.
- It can open any C library, and the `alien` module can build a birnam module that wraps it.
- An image is a shared library.
- Coroutines with their own stacks come after the first version. The kernel must not prevent them.

## Language

- birnam is prototype-based.
- The syntax is Pepsi, with small changes.
- A definition such as `Point x [ ^x ]` is a message to `Point`. It works at a prompt and in a file. It changes the behavior that `Point` shares with its clones.
- To define a method for one object only, send `_own` to the object first.
- A global name is read each time, so code sees a later change of the name.
- `super` starts the lookup above the vtable that holds the method. If the delegation changes, `super` follows it.
- `clone` copies the slots. A clone shares the behavior of the original.
- In code that the running system compiles, `{ ... }` holds Jolt expressions. In a file that `bnc` or `idc` compiles to C, it holds C.

## Slots

- An object can get new slots while it exists. They are in extra storage, which one hidden word in the object refers to. The object keeps its identity.
- Only the object's family knows about the hidden word and about the place of each slot. Everything else uses messages: `_slotAt:`, `_slotAt:put:`, `_slotNames`, `_addSlot:`, `_slots:`, `clone` and `_own`. A family can replace each of them.
- In a method, a slot name means `self _slotAt: #name`. It does not mean the getter `self name`, because a getter such as `x [ ^x ]` would then call itself.
- Compiled code can read a slot directly only if it records the assumption that the family uses the standard storage. A change of the family removes that code from use.

## Objects

- An oop is the address of a payload. The word before the payload is the vtable.
- There are no tagged integers. Compiled code can use raw numbers for temporary values.
- `nil` is an object, and is not `false`. In `ifTrue:` and similar messages, `nil` behaves as false. New slots contain `nil`. The word 0 is an error.
- Every value that crosses a send is an oop. Raw C values stay inside methods.

## Sends

- All code calls `bind` and `send` through pointers that the running system can change.
- A family can supply its own `lookup:for:`. The search for `lookup:for:` itself is direct.
- The cache holds only the answers of the default lookup. The answers of another lookup go to the cache only if that lookup declares what they depend on.

## Errors

- An error is an object that a send answers. It records its kind, the selector, the receiver and the source position.
- A handler runs first, while the calls that led to the error are still active. It can give another answer, correct the program and try the send again, leave through a non-local return, or do nothing.
- An error answers itself to messages that it does not understand.
- If a statement gives an error and nothing uses the value, the block or method stops there and answers the error. At the top level, the module stops. An assignment keeps the error, so that the program can look at it: `e := x foo. e isError ifTrue: [...]`.
- In `ifTrue:`, `whileTrue:` and similar messages, an error as the condition is the answer, and no block runs.

## Library

- `lib/st80` is the library from idst. The types of literals are the kernel's families: `SmallInteger` is `_integer`, `String` is `_string`, `Symbol` is `_selector`, `Array` is `_vector`, and so on. A message to one of these names changes the behavior of the literals.
- `new` answers a clone with empty slots, and `clone` copies the slots. A number, a character, a symbol, a block and `nil` answer themselves.
- `==` compares identity. Two equal numbers can be different objects, so use `=` for numbers and characters. The compilers reject `==` and `~~` next to a literal number or character.
- An integer operation that does not fit in 64 bits answers a large integer.
- A literal string or array is one object for all runs of its method, and the program can change it. A symbol cannot change.
- The hash of a string, a symbol or a collection does not depend on an address.
- `_error` is not below `Object`. If it were, a new method on `Object` could hide an error.
- `BIRNAM_TRACE=1` prints each failure with its calls, also if a handler runs.

## Compilers

- `compiler/bnc` is a Python program. It builds the library and the second compiler. It stays, so that birnam can always start from nothing.
- `compiler/idc` is the compiler from idst, changed for this kernel. It is a birnam program. `make test` checks that both compilers write the same C for all source files, also for `compiler/idc`. So `compiler/idc` can compile itself. A change of the generated C must go into both.
- Both write control structures with literal blocks (`ifTrue:`, `whileTrue:`, `and:`) and `==` as C, not as sends. A later compiler must record an assumption for each of these. All other messages, also `+`, are sends.
- A method has at most 8 parameters, or `...` for any number. An integer literal must fit in 64 bits.

## Live compiler

- `birnam live` uses the parser and the nodes of `idc`. Another generator (`FlatGenerator`) gets the same messages as the C generator, and writes the flat form of each function: a list of integers.
- `FlatTranslator` makes Jolt instruction trees from the flat form, and Jolt makes machine code for arm64 or x86_64. The processor is chosen when the program runs.
- Each function keeps all its values in one block of its stack frame. So the state is complete between two operations, and an interpreter can continue there.
- The data of each closure is its `FlatCode`, which keeps the machine code and the literals in memory.
- An `{ import: X }` in live source loads `X.so`. If there is no library with this name, it compiles `X.st`.
- A new definition of a prototype changes the existing one if the base is the same and no slot is missing. Then all clones get the new slots. Otherwise there is a new prototype, and the compiler writes a message.
- At the prompt, an assignment to an unknown name makes a global name. In a file, it is an error.
- At the prompt, `Name := [ ... ]` runs the statements, as in a file. To give a name to a block, write `name := ([ ... ])`.

## Jolt

- A value in Jolt is a machine word. Jolt does not check types, so an error in Jolt code can stop the program.
- In a method, the names of its variables and the global names are Jolt variables that hold objects. A slot is available only through messages.
- The value of a `{ ... }` statement is ignored, also if it is an `_error`. `(return x)` leaves the method.
- The assemblers are birnam code (`JoltARM64`, `JoltX86_64`). Only the memory for the code is in the kernel (`kernel/code.c`).

## Optimization

- Each optimization records its assumption in a word in memory. Compiled code checks that word after each operation that can run unknown code.
- If the assumption is false, the code gives its values and its position to an interpreter, which continues in the middle of the method.
- The same method works for C code and for Jolt machine code.

## Concurrency

- The state of a computation is in a `bn_context`: the stack limit, the frames, the handlers and the homes of non-local returns.
- Each send, and the end of each loop, checks the stack limit. A request to pause raises the limit, so one check serves both.
- Stacks do not move, because C code can hold addresses in them.

## Seed

- The seed kernel is C. It is a start that birnam replaces later.
- C output is for the seed and for portable builds. A running system compiles to machine code in memory.
- A saved image, a log of changes and the seed are the ways back from a bad change.

## Limits

These parts cannot change in a running system: the processor and the operating system, the object header and the calling convention (a new image can change them), and a method call that already runs.
