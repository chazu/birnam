# birnam

A live, prototype-based language on a small object kernel.

    make -j4                    the kernel, the library and the birnam command, in build/
    make -j4 test               all tests
    make run FILE=program.st    compile and run one program

You need a C compiler, GNU make and Python 3 (tested with 3.14).

- `kernel/`: the seed kernel in C. Its rules are in `bn.h`.
- `compiler/bnc/`: the first compiler, from Pepsi source to C, in Python.
- `compiler/idc/`: the same compiler in birnam. It compiles itself.
- `lib/st80/`: the library: numbers, strings, collections and streams.
- `tests/`: programs with their expected output.
- `docs/decisions.md` and `docs/plan.md`: the design and the next steps.

`build/kernel/birnam MODULE ARGUMENTS...` runs a module. `BIRNAM_PATH` lists the directories that hold the modules. For example, this compiles a program with `idc`:

    BIRNAM_PATH=build/lib build/kernel/birnam idc -I lib/st80 -o program.c program.st

`BIRNAM_TRACE=1` prints each failure with its calls.
