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
- The kernel has the interpreter for the flat form (`kernel/flat.c`). It uses the same frame, home and locations as machine code. So machine code can call `bn_run()` with a position at any operation, and answer its result.
- Small integers from -128 to 1023 and all characters are always the same objects.
- New functions run in the interpreter. It counts the calls and the ends of loops of each function. After 1000 of them, it asks the live compiler for machine code (`bn.hot`). A program can change the limit: `LiveSystem machineCodeAfter: 100`. The compiler of birnam loads its own source 3 times faster with this rule than with machine code at once.
- The libraries keep the source text of their methods. `LiveSystem sourceOf: #do: in: OrderedCollection` answers it, as for a live method.
- A loop does not wait for the next call. It gets a function that continues at this position with the locations, the frame and the home of the interpreter.
- `birnam live -m N` sets the limit, `-m 0` makes machine code at once, and `-n` makes none. `-e` prints errors of the optimizer. `-l N` leaves the machine code of each method at its operation N. The tests use all of them.
- The data of each closure is a `_flat` object of the kernel. It keeps the `FlatCode`, the machine code and the literals in memory. When nothing refers to it, the collector frees the machine code. A method that runs refers to its closure, so its code stays.
- An `{ import: X }` in live source loads `X.so`. If there is no library with this name, it compiles `X.st`.
- A new definition of a prototype changes the existing one if the base is the same and no slot is missing. Then all clones get the new slots. Otherwise there is a new prototype, and the compiler writes a message.
- At the prompt, an assignment to an unknown name makes a global name. In a file, it is an error.
- At the prompt, `Name := [ ... ]` runs the statements, as in a file. To give a name to a block, write `name := ([ ... ])`.

## Jolt

- A value in Jolt is a machine word. Jolt does not check types, so an error in Jolt code can stop the program.
- In a method, the names of its variables and the global names are Jolt variables that hold objects. A slot is available only through messages.
- The value of a `{ ... }` statement is ignored, also if it is an `_error`. `(return x)` leaves the method.
- In live source, `{ ... }` between the methods holds definitions that all Jolt code can use (`compiler/jolt/JoltDefinitions.st`): `(define name value)`, `(form (name parameters...) form)` and `(method Family selector (self arguments...) forms...)`. `(package name)` puts the names of these braces into a package, and other code writes `package.name`.
- Code reads a defined name from a word in memory each time. So a new definition of a function changes all its callers at once. A `form` is a copy in the code that uses it, so a new `form` changes only code that is compiled later.
- The machine code of a definition never goes away, because it can still run.
- A local variable hides a function or a `form` with the same name.
- The assemblers are birnam code (`JoltARM64`, `JoltX86_64`). Only the memory for the code is in the kernel (`kernel/code.c`).

## Speed

- Each place in the code that sends a message has a site: a word that points to an entry of the method cache. An entry has the vtable, the closure and the address of the method. If the vtable of the receiver is that of the entry, the code calls the method directly.
- When a method changes, the kernel writes 0 into the vtable of each entry for its selector. Then no site can use the entry, so no list of the sites is necessary.
- A slot access has a site for the offset of the slot. It is valid while the family uses the standard methods for `_slotAt:` and `_slotAt:put:`. A family can replace these methods at any time, and the sites then send the messages.
- If a program replaces `bn.bind` or one of the sends, it must call `bn_flush(0)`. After that the sites remember nothing, and each send goes to the new function.
- A site calls the method without the check for a full stack. So each compiled function makes the check at its start (`bn_begin()`).
- Homes use `_setjmp()`, because `setjmp()` makes system calls on macOS.

## C libraries

- `compiler/alien` wraps a C library. The library stays a shared library that `dlopen()` loads. `Alien library: 'libz' declarations: '...'` answers a prototype, and the text has C declarations. The prototype makes the method for a C function when a program sends its message for the first time. A program can add methods to the prototype, or replace them.
- `birnam wrap -l libz -o Zlib.st zlib.h` writes a module with this text from a header. It uses the C preprocessor of the computer. The module itself needs neither the header nor a C compiler. The person who wraps the library adds the birnam methods to that file.
- The grammar for C declarations is a text with rules (`CGrammar` in `CParser.st`). A program can change a rule while it runs. The parser goes over a declaration that it does not know, and keeps a list of them.
- A pointer, a structure, an array and a variable are the same kind of object: `CData`, an address with a type. `at:` starts at 1, as in an `Array`. `+` counts elements, as in C. A null pointer is `nil`. The memory that a program makes with `new` belongs to the collector. The collector also looks into it.
- A field of a structure is a message to its memory. It hides a message of `CData` with the same name. The messages of `CData` that start with `_` always exist.
- The kernel changes objects to C values and back (`kernel/alien.c`). An object that is not a number, text or memory gets the message `asC:`, so a program can define how its objects go to C. A number that does not fit in its C type is an error.
- `CConvention` has the rules for registers and stack: arm64, arm64 of Apple, and x86_64 with System V. The arguments go through an image in the frame, so Jolt needs no registers for floating-point numbers.
- A block that goes to C becomes a C function. This function stays forever, because nobody knows how long C keeps its address. `aType callback: aBlock` answers a callback that the collector can free. If the block answers an error, C gets 0, and the call of the C function answers the error.
- birnam does not pass `long double` (except where it is a `double`), `__int128`, complex numbers, or structures with an alignment above 8. The error names the function.
- A callback must run on the thread that called C.

## Images

- An image is a C file that `cc` compiles to a shared library, and it is a module like others. The objects are data in the library. The live methods in it are C functions, made from their flat form.
- An object writes itself. It gets `_writeOn: anImage`, and answers with one message for each word of its payload. So a family can have its own form. `_forImage` answers an object to save in place of the receiver. After the load, an object can get `_loaded`.
- An image has only what the libraries do not have. It refers to a library by its name and to a method of a library by the name of its C function. `struct bn_assoc` remembers the value that a library gave a name or a selector, so the difference is known.
- The image keeps existing objects. A global name, its family and its layout are found by name. They get the new values, methods and slots, and their identity stays. All other objects are new. There is no general exchange of one object for another.
- The names that a program selects for an image get their contents from it. For each other name, the image has only a reference. The load does not change that object, and fails if it is not there.
- If the slots of a prototype in the running system are different, the name gets the prototype of the image. The objects that exist keep the old one. If a library has other slots than the image expects, the load fails. All these checks are before the first change.
- An image has the source text of the live methods. `LiveSystem sourceOf: #x in: Point` answers it.
- Calls that run are not in an image. A block in an image has no home, so `^` in it is the error `deadReturn`.
- A C pointer in the memory of an object is null in the image. A wrapped library opens again at the load. An image cannot contain machine code without a source: a Jolt function, or a callback that C knows. The save fails and names the object.
- An image of all names has the texts of the definitions for Jolt, and evaluates them again at the load. It does not have a value that a program stored in a defined name later. An image of some names cannot have a method from such a definition.
- `birnam save -o NAME FILE.st` makes a program. The definitions run at the save, and the statements of the last file run at the start.
- An image depends on the processor, the operating system, the version of the kernel (`bn_imageVersion`) and the slots of the libraries.

## Optimization

- The optimizer (`compiler/live/Optimizer.st`) makes the machine code for functions and loops that run often. The interpreter remembers at each send which family the receiver had (`struct bn_site`). From this the optimizer makes guesses.
- A guess is: this receiver has this family, this value is a small integer, this block is that literal. The code has a guard for each guess, if it does not know the answer already.
- A send with a known method becomes a copy of that method, and the value of a known block becomes a copy of the block. This is also true for the methods of the libraries that have no C code, because the libraries keep their source text. The libraries themselves do not change.
- Integers are numbers in the frame, and variables that blocks share are in the frame too. An object is made, and the shared variable is written, only when other code can see it.
- When a guard fails, the code leaves. A description in the code names the values and the calls that the interpreter would have at this position. `bn_exit()` makes this state, and the interpreter finishes all the calls. So the copies of methods are also in the trace of an error.
- After 4 failures at one operation, the code is replaced, and the next version does not make this guess (`refused` in `struct bn_flat`). A function has at most 6 versions for each start position. After that it gets simple machine code.
- An assumption that has no guard is that a selector still finds the same method. Each version of the code records its selectors in a table of the kernel (`bn_assume()`). When a method for one of them changes, `bn_flush()` makes the version invalid, and new calls go to the interpreter. The code itself looks at the word `valid` at its start and after each operation that can run other code, and leaves if it is 0. So a method can change at any time, also while a copy of it runs.
- An error in the optimizer has no effect on the program: the function gets simple machine code. `birnam live -e` prints such errors. The tests use it.
- C code of the libraries is not optimized, and it does not need to leave: it copies no methods. A block that a C function calls many times is optimized, but the C function is not. This changes only if the function that calls it runs often.
- For integers outside of -128 to 1023, `==` can answer `true` or `false` if the values are equal. In optimized code, a number has no identity. `=` is always correct.
- If one small integer gets its own family with `_own`, all uses of this number have it, because small integers are shared. Arithmetic in optimized code ignores it.
- The tests compare the interpreter with the optimizer on random programs (`tests/optimizer/compare.py`).

## Concurrency

- A coroutine has a stack and a `bn_context`: the stack limit, the frames, the handlers and the homes of non-local returns. `aCoroutine transfer: value` stops the current coroutine and continues another one (`kernel/coroutine.c`). It takes about 100 ns.
- Stacks do not move, because C code can hold addresses in them. A stack has 1 MB of address space (`bn_stackSize`), but a page uses memory only after its first use. Below the stack is a page that stops the program, for C code that uses too much.
- The payload of a `struct bn_stack` must not have 16, 32 or 64 bytes. For these sizes the collector uses a shortcut that does not call our function for stacks (`kernel/collector.c`).
- The collector looks into the stack of a coroutine only if something refers to the coroutine. So a process that waits for a thing that nobody else has becomes free. Its `ensure:` blocks do not run.
- What runs next is a decision of birnam code (`lib/st80/Process.st`). The object `Processes` is the scheduler, and a program can replace it. An image does not contain it.
- `[ ... ] fork` starts a process. `Channel` gives objects from one process to another, and `Select` waits for the first of several things. `aProcess wait` answers the value of the block.
- The program ends when its first process ends. If all processes wait, the first one gets the error `deadlock`.
- If a process ends with an error and nobody waits for it, birnam prints the error.
- `^` cannot leave a process. It answers the error `deadReturn` there.
- Each send, and the end of each loop, checks the stack limit. A request to pause raises the limit, so one check serves both. A timer makes a request after 10 ms (`Processes timeSlice: 10`). It starts with the first process. `0` switches it off, and then a process runs until it waits.
- So a process can stop at any send, for example between the read and the write in `n := n + 1`. If processes share an object that more than one of them changes, they must use a channel or a `Lock`.
- Optimized code leaves to the interpreter for a pause at the end of a loop. So it does not write its numbers into memory in each round.
- `aBlock ensure: another` runs the second block also when `^` leaves the first one.
- The tests run programs while the processes change at each possible place (`Processes pauseAlways`).

### Several threads

- `Processes threads: 4` lets four processes run at the same time. The start value is 1, because then a program can count on one process at a time. The number can only grow.
- A process can go from one thread to another at each pause. This is also true for the first process. A thread without a process runs a coroutine that waits for one (`Scheduler idle`).
- The scheduler has one lock (`Processes hold` and `release`). The process that stops has it, and the coroutine that continues releases it. So no other thread can continue a process before its registers are in memory.
- The tables of the kernel have one lock (`bn_lock()`): selectors, global names, methods, the method cache, places of slots, and the assumptions of optimized code. A send takes it only if neither its site nor the cache has the method. No birnam code runs while a thread has it.
- An entry of the cache never changes, except that a flush writes 0 into its vtable. So a site needs no lock.
- A change of a method is there for a call that begins after it. A loop on another thread can continue with the old optimized code until its next pause.
- The compiler runs on one thread at a time. The other threads interpret their functions until it has finished.
- Programs that change an object from two processes without a `Lock` or a `Channel` can lose a change. They do not damage memory in birnam code. C code in a method has no such protection.
- A C function that waits keeps its thread. A process that waits inside a callback can continue on another thread, and some C libraries do not permit that.
- Load modules and declare C functions from one process at a time.
- On 4 threads, 8 processes that only compute are 3.3 times faster than on one. Processes that only exchange objects through a channel without a buffer are 2.4 times slower, because each exchange wakes a thread.
- `make test-races` runs the test for threads with the thread sanitizer.

## The kernel in birnam

- The files in `kernel/live/` are the parts of the kernel that decide something, in Jolt: the search for a method, the method cache, the sends, the messages of a vtable, slots and layouts, failures, selectors and global names. `{ import: Kernel }` puts them in the place of the C functions while the system runs. The tests run on both, and expect the same output.
- The C kernel calls these functions through `struct bn_kernel`. `(kernel name)` connects a defined name to its member there. So a later definition of the name also changes what C code, compiled code and the interpreter use.
- After `{ import: Kernel }`, a program can change each of these functions. For example, a new `kernel.search` can look into two parents (`tests/live/kernel.st`). The kernel lock and a flush of the cache are around each change.
- Compiled code remembers answers only while `bind` and the sends are functions that a program accepted: `(run (kernel.accept 1))`. An accepted function must call the method that the cache has, and do nothing else. After a new definition of `bind` or a send, compiled code asks each time, and the optimizer makes no assumptions, until the program accepts the new function.
- The answer of `kernel.search` must depend only on the vtable and the selector, because the cache keeps it.
- Compiled programs have the same speed on both kernels, because the sites remember the answers. A send that goes through the functions is about 10 percent slower.
- An error in one of these functions can stop the program, as in all Jolt code.
- These parts stay C, because they talk to the operating system, the processor or the C compiler: memory and the collector, the stacks and their switch, threads, homes with `_setjmp()`, the memory for machine code, loading of libraries, the interpreter for the flat form, and `bn_call0()` to `bn_apply()` for closures that collect their arguments. The layout of the payloads is the same for both, so `bn.h` and `kernel/live/` must change together.

## Seed

- The seed kernel is C. With `compiler/bnc`, it is the way to start from nothing.
- C output is for the seed and for portable builds. A running system compiles to machine code in memory.
- A saved image, a log of changes and the seed are the ways back from a bad change. There is no log of changes yet.

## Limits

These parts cannot change in a running system: the processor and the operating system, the object header and the calling convention (a new image can change them), and a method call that already runs.
