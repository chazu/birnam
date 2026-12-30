# Plan

The source of the reused code is the `learning-dec-26` branch of `idst-with-history`. Below, "idst" means that branch.

1. Kernel and first compiler
   - [x] C kernel in `kernel/`, with tests
   - [x] The Python compiler from idst writes C for this kernel
2. Library and compiler
   - [x] Move `st80`, and change it for `nil`, `false`, integers and slots
   - [x] Move `idc`, until it compiles itself and gives the same output
3. Live prompt
   - [x] Move Jolt and its machine code generators
   - [x] Compile Pepsi methods to Jolt in memory
4. Speed
   - [x] Flat form of a method
   - [x] An interpreter for the flat form that can start at any position
   - [x] Free the machine code of methods that nothing uses
   - [x] Sites: direct slot access and inline caches, in C and in machine code
5. C libraries
   - [x] Typed calls and callbacks in machine code: floating point, structures, `...`
   - [x] `alien`: a grammar for C declarations, and wrapper modules
6. Images
   - [x] Write the objects as a shared library, and load it into a running system
7. After the first version
   - [x] Optimizer with deoptimization, and a record of assumptions for it
   - [x] Run new methods in the interpreter, and make machine code only for those that run often
   - [x] Coroutines, processes and channels on one thread
   - [x] Processes on several threads
   - [x] A kernel in birnam: methods, cache, sends, slots, failures and names

## Use from the git history

The commit `f74761dd` has the earlier birnam. Its modules (`id`, `peg`, `lang`, `compiler-ir`, `compiler-c`) and its tests describe behavior that is still correct in many cases. Their syntax is different, so they are a reference and not a source.
