# birnam

A live, prototype-based language on a small object kernel.

    make -j4                    the kernel, the library and the birnam command, in build/
    make -j4 test               all tests
    make run FILE=program.st    compile and run one program

You need a C compiler, GNU make and Python 3 (tested with 3.14).

- `kernel/`: the seed kernel in C. Its rules are in `bn.h`.
- `compiler/bnc/`: the first compiler, from Pepsi source to C.
- `lib/base.st`: a small library for the tests.
- `tests/`: programs with their expected output.
- `docs/decisions.md` and `docs/plan.md`: the design and the next steps.
