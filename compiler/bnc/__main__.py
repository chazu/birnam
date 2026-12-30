"""python3 -m bnc [-I DIR]... [-o FILE] FILE.st: compile Pepsi source to C."""

import argparse
import sys

from .compiler import Compiler
from .errors import CompileError


def main():
    parser = argparse.ArgumentParser(prog="bnc", description="Compile Pepsi source to C for the birnam kernel.")
    parser.add_argument("file")
    parser.add_argument("-I", dest="paths", metavar="DIR", action="append", default=[], help="search DIR for source files")
    parser.add_argument("-o", dest="output", metavar="FILE", help="write to FILE, not to standard output")
    options = parser.parse_args()
    try:
        data = Compiler(options.paths).compile(options.file).encode("latin-1")
        if options.output is None:
            sys.stdout.buffer.write(data)
        else:
            with open(options.output, "wb") as stream:
                stream.write(data)
    except (CompileError, OSError) as error:
        sys.exit(str(error))


main()
