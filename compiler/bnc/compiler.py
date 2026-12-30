"""Finds files and collects declarations."""

import os
import sys

from .encoder import Encoder
from .errors import CompileError
from .generator import Generator
from .nodes import ImportNode, NameNode, PrototypeNode
from .parser import Parser

KERNEL_NAMES = """
    nil true false retry Object
    _object _vtable _selector _assoc _closure _vector _error
    _integer _character _float _string _byteArray _block _memory _coroutine _arguments
""".split()


class Compiler:
    def __init__(self, search_paths):
        self.search_paths = list(search_paths)
        self.parser = None
        self.including = False  # true: keep the types and ignore everything else
        self.saved_including = []
        self.types = {name: NameNode(name) for name in KERNEL_NAMES}
        self.program = [node for name, node in self.types.items() if name not in ("nil", "true", "false")]
        self.sources = set()
        self.imports = set()

    def compile(self, file_name):
        """Answer the C program for a source file."""
        self.input(file_name)
        return Generator(Encoder(self)).generate(self.program, os.path.basename(file_name))

    def warn(self, message, position):
        print(f"{position}: {message}", file=sys.stderr)

    # directives

    def input(self, name):
        self.read(name, self.including)

    def include(self, name):
        self.read(name, True)

    def import_(self, name):
        library = name.removesuffix(".st")
        if library not in self.imports:
            self.imports.add(library)
            self.program.append(ImportNode(library, self.including, self.parser.position))
        self.read(name, True)

    def external(self):
        self.saved_including.append(self.including)
        self.including = True

    def internal(self):
        if not self.saved_including:
            raise CompileError("not in external section", self.parser.position)
        self.including = self.saved_including.pop()

    # source files

    def find_file(self, name):
        directories = [""] if name.startswith("/") else [".", *self.search_paths]
        for directory in directories:
            for suffix in ("", ".st"):
                path = os.path.normpath(os.path.join(directory, name + suffix))
                if os.path.isfile(path):
                    return path
        raise CompileError(f"{name}: No such file or directory", self.parser and self.parser.position)

    def read(self, name, including):
        path = self.find_file(name)
        if os.path.realpath(path) in self.sources:
            return
        self.sources.add(os.path.realpath(path))
        with open(path, encoding="latin-1", newline="") as file:
            text = file.read()
        outer = self.parser, self.including
        self.search_paths.append(os.path.dirname(path))
        self.parser = Parser(text, path, self)
        self.including = including
        while (node := self.parser.parse()) is not None:
            node.add_to(self)
        self.search_paths.pop()
        self.parser, self.including = outer

    # declarations

    def add_node(self, node):
        if not self.including:
            self.program.append(node)

    def add_method(self, node):
        if node.type_name not in self.types:
            raise CompileError(f"'{node.type_name}' is undefined", node.position)
        self.add_node(node)

    def add_type(self, node):
        base = self.types.get(node.base)
        if base is None:
            raise CompileError(f"'{node.base}' is undefined", node.position)
        slots = list(base.slots)
        for slot in node.own_slots:
            if slot in slots:
                raise CompileError(f"'{slot}' is already used", node.position)
            slots.append(slot)
        node.slots = slots
        prior = self.types.get(node.name)
        if prior is None:
            self.add_name(node)
        elif not isinstance(prior, PrototypeNode) or prior.slots != slots:
            self.conflict(node, prior)

    def add_definition(self, node):
        prior = self.types.get(node.name)
        if prior is not None:
            self.conflict(node, prior)
        self.add_name(node)

    def add_name(self, node):
        self.types[node.name] = node
        self.program.append(node)
        node.external = self.including

    def conflict(self, node, prior):
        place = prior.position or "a name of the kernel"
        raise CompileError(f"declaration of '{node.name}' conflicts with {place}", node.position)
