# birnam

A live, prototype-based language on a small object kernel.

    make -j4                    the kernel, the library and the birnam command, in build/
    make -j4 test               all tests
    make run FILE=program.st    compile and run one program
    make live                   the prompt
    make bench                  times of some small programs
    make help                   all targets

You need a C compiler, GNU make and Python 3 (tested with 3.14).

- `kernel/`: the seed kernel in C. Its rules are in `bn.h`.
- `kernel/live/`: the parts of the kernel that a running system can change, in Jolt.
- `compiler/bnc/`: the first compiler, from Pepsi source to C, in Python.
- `compiler/idc/`: the same compiler in birnam. It compiles itself.
- `compiler/jolt/`: Jolt: S-expressions, instruction trees and machine code for arm64 and x86_64.
- `compiler/live/`: the compiler for the running system, and the prompt.
- `compiler/alien/`: C libraries: the grammar of C declarations, C types, calls and callbacks.
- `compiler/image/`: images: objects of a running system in a shared library.
- `lib/st80/`: the library: numbers, strings, collections and streams.
- `tests/`: programs with their expected output.
- `docs/decisions.md` and `docs/plan.md`: the design and the next steps.

`build/kernel/birnam MODULE ARGUMENTS...` runs a module. `BIRNAM_PATH` lists the directories that hold the modules. For example, this compiles a program to C with the compiler in `compiler/idc`:

    BIRNAM_PATH=build/lib build/kernel/birnam compile -I lib/st80 -o program.c program.st

At the prompt, a declaration changes the running system, and other text is evaluated:

    > Point : Object ( x y )
    > Point x: ax y: ay [ self := self new.  x := ax.  y := ay ]
    > Point + p [ ^Point x: x + p x y: y + p y ]
    > Point x [ ^x ]
    > Point y [ ^y ]
    > p := Point x: 3 y: 4
    > (p + p) y
    8

An input ends at the end of a line outside of all brackets. `build/kernel/birnam live FILE.st` compiles and runs source files without C. New methods run in an interpreter. When a method has run often, an optimizer makes machine code for it from what the interpreter saw.

To use a C library, write a module from its header:

    BIRNAM_PATH=build/lib build/kernel/birnam wrap -l libz -o Zlib.st zlib.h

Then its functions, constants and types are messages. `tests/alien/zlib.st` is a longer example.

    > { import: Zlib }
    > Zlib crc32: 0 : '123456789' : 9
    3421780262
    > Zlib z_stream new
    struct z_stream_s at 0x... (next_in: nil avail_in: 0 ...)

Processes are cheap, and channels connect them:

    > c := Channel new
    > [ 1 to: 5 do: [:i | c send: i * i].  c close ] fork
    > c do: [:x | x println]

`Processes threads: 4` lets four of them run at the same time. Processes that change the same object use a `Lock`:

    > lock := Lock new
    > lock do: [ total := total + 1 ]

The kernel can change, too. `{ import: Kernel }` replaces the search for methods, the method cache, the sends, slots, failures and names by functions in Jolt. Then a new definition changes the system at once. This one counts the searches:

    > { import: Kernel }
    > { (package kernel) (define searches 0) (define first search) }
    > { (package kernel) (define search (lambda (vtable selector) (set searches (+ searches 1)) (first vtable selector))) }
    > Object searches { (return ((extern bn_integer) kernel.searches)) }
    > nil searches

An image keeps the state of the system in a shared library:

    > { import: Image }
    > Image save: 'build/lib/mine'
    > (Image of: #('Point')) save: 'build/lib/point'

The first image has all that the libraries do not have. The second has only `Point`, and can go into a system that has its own objects. Each is a module: `{ import: mine }`, `birnam live -i build/lib/mine.so`, or `birnam mine`. To save an image, you need a C compiler. This makes a program from source files:

    BIRNAM_PATH=build/lib build/kernel/birnam save -I lib/st80 -o build/lib/program program.st
    BIRNAM_PATH=build/lib build/kernel/birnam program

`BIRNAM_TRACE=1` prints each failure with its calls.
