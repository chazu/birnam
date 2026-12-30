# birnam

A live, prototype-based language on a small object kernel.

    make -j4                    the kernel, the library and the birnam command, in build/
    make -j4 test               all tests
    make run FILE=program.st    compile and run one program
    make live                   the prompt
    make bench                  times of some small programs

You need a C compiler, GNU make and Python 3 (tested with 3.14).

- `kernel/`: the seed kernel in C. Its rules are in `bn.h`.
- `compiler/bnc/`: the first compiler, from Pepsi source to C, in Python.
- `compiler/idc/`: the same compiler in birnam. It compiles itself.
- `compiler/jolt/`: Jolt: S-expressions, instruction trees and machine code for arm64 and x86_64.
- `compiler/live/`: the compiler for the running system, and the prompt.
- `compiler/alien/`: C libraries: the grammar of C declarations, C types, calls and callbacks.
- `lib/st80/`: the library: numbers, strings, collections and streams.
- `tests/`: programs with their expected output.
- `docs/decisions.md` and `docs/plan.md`: the design and the next steps.

`build/kernel/birnam MODULE ARGUMENTS...` runs a module. `BIRNAM_PATH` lists the directories that hold the modules. For example, this compiles a program with `idc`:

    BIRNAM_PATH=build/lib build/kernel/birnam idc -I lib/st80 -o program.c program.st

At the prompt, a declaration changes the running system, and other text is evaluated:

    > Point : Object ( x y )
    > Point x: ax y: ay [ self := self new.  x := ax.  y := ay ]
    > Point + p [ ^Point x: x + p x y: y + p y ]
    > Point x [ ^x ]
    > Point y [ ^y ]
    > p := Point x: 3 y: 4
    > (p + p) y
    8

An input ends at the end of a line outside of all brackets. `build/kernel/birnam live FILE.st` compiles and runs source files without C. With `-n`, the interpreter in the kernel runs all methods, and there is no machine code.

To use a C library, write a module from its header:

    BIRNAM_PATH=build/lib build/kernel/birnam wrap -l libz -o Zlib.st zlib.h

Then its functions, constants and types are messages. `tests/alien/zlib.st` is a longer example.

    > { import: Zlib }
    > Zlib crc32: 0 : '123456789' : 9
    3421780262
    > Zlib z_stream new
    struct z_stream_s at 0x... (next_in: nil avail_in: 0 ...)

`BIRNAM_TRACE=1` prints each failure with its calls.
