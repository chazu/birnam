"""Names to run-time places."""

from .errors import CompileError


def mangle(selector):
    """a-zA-Z0-9 -> same    ':' -> '_'    other -> '_' and two hex digits"""
    mangled = ""
    for char in selector:
        if char.isascii() and char.isalnum():
            mangled += char
        elif char == ":":
            mangled += "_"
        else:
            mangled += f"_{ord(char):02x}"
    return mangled


# ---- variables ----


class Variable:
    """A variable that a block uses after its scope has gone is "free".  It
    lives in the state vector of its scope, at "offset"."""

    def __init__(self, name, scope):
        self.name = name
        self.scope = scope
        self.offset = None

    @property
    def is_free(self):
        return self.offset is not None

    def make_free(self):
        if self.offset is None:
            self.offset = self.scope.next_offset()
        self.scope.has_exports = True

    def value(self, gen, level):
        """The C expression for the variable.  It can be assigned."""
        if self.is_free:
            return gen.state(self.scope, level - self.scope.level, self.offset)
        return f"v_{self.name}"

    def load(self, gen, level, location):
        gen.line(f"  _{location}= {self.value(gen, level)};")

    def store(self, gen, level, location):
        gen.line(f"  {self.value(gen, level)}= _{location};")


class GlobalVariable(Variable):
    """The value is read each time, so a later change of the name is visible."""

    constants = {"nil": "bn_nil", "true": "bn_true", "false": "bn_false"}

    def value(self, gen, level):
        return self.constants.get(self.name) or f"((struct bn_assoc *)g_{mangle(self.name)})->value"


class SlotVariable:
    """A named slot of the receiver: a message to self."""

    def __init__(self, name, receiver):
        self.name = name
        self.receiver = receiver

    @property
    def scope(self):
        return self.receiver.scope

    @property
    def is_free(self):
        return self.receiver.is_free

    def make_free(self):
        self.receiver.make_free()

    def load(self, gen, level, location):
        arguments = [gen.selector("_slotAt:"), self.receiver.value(gen, level), gen.selector(self.name)]
        gen.site("place", location, "bn_slot", arguments)

    def store(self, gen, level, location):
        receiver = self.receiver.value(gen, level)
        arguments = [gen.selector("_slotAt:put:"), receiver, gen.selector(self.name), f"_{location}"]
        gen.site("place", location, "bn_setSlot", arguments)


# ---- scopes ----


class Scope:
    def __init__(self, outer=None):
        self.variables = {}
        self.outer = outer
        self.level = outer.level if outer else 0  # an open-coded block has the level of its scope
        self.tag = outer.tag + 1 if outer else 0
        self.stack_size = 0
        self.state_size = 0
        self.blocks = []
        self.has_exports = False  # an enclosed block uses my variables
        self.has_imports = False  # I use variables of an enclosing scope
        self.has_home = False  # a non-local return crosses me

    @property
    def needs_outer_scope(self):
        return self.has_imports or self.has_home

    def next_offset(self):
        self.state_size += 1
        return self.state_size - 1

    def note_home(self):
        scope = self
        while scope:
            scope.has_home = True
            scope = scope.outer

    def find(self, name):
        scope = self
        while scope and name not in scope.variables:
            scope = scope.outer
        if scope is None:
            return None
        variable = scope.variables[name]
        if isinstance(variable, GlobalVariable):
            return variable
        if scope.level != self.level:
            variable.make_free()
        if variable.is_free:
            importer = self
            while importer is not variable.scope:
                importer.has_imports = True
                importer = importer.outer
        return variable


# ---- encoder ----


class Encoder:
    """Assigns a stack location to each value, a tag to each literal, and a
    variable to each name."""

    def __init__(self, compiler):
        self.compiler = compiler
        self.globals = self.scope = Scope()
        self.temp_count = 0
        self.temp_max = 0
        self.outer_counts = []
        self.selectors = {}
        self.literals = []
        self.literal_tags = {}
        self.last_tag = 0
        self.method_type = None
        self.implementations = {}

    @property
    def level(self):
        return self.scope.level

    # selectors

    def add_selector(self, selector):
        self.selectors[selector] = mangle(selector)

    def note_implementation(self, selector, type_name, position):
        """Answer how many times the type already implements the selector."""
        key = (type_name, selector)
        count = self.implementations.get(key, 0)
        if count:
            self.compiler.warn(f"{type_name}.{selector} redefined", position)
        self.implementations[key] = count + 1
        return count

    # scopes

    def begin_scope(self):
        self.scope = Scope(self.scope)
        return self.scope

    def end_scope(self):
        self.scope = self.scope.outer

    def begin_block(self):
        self.scope.stack_size = self.temp_max
        self.outer_counts.append(self.temp_count)
        self.begin_scope()
        self.temp_count = self.temp_max = 0
        self.scope.level += 1
        return self.scope

    def end_block(self):
        self.scope.stack_size = self.temp_max
        self.end_scope()
        self.temp_max = self.scope.stack_size
        self.temp_count = self.outer_counts.pop()

    # variables

    def declare(self, variable, position):
        if self.scope.find(variable.name) is not None:
            raise CompileError(f"'{variable.name}' is already used", position)
        self.scope.variables[variable.name] = variable
        return variable

    def declare_variable(self, name, position):
        return self.declare(Variable(name, self.scope), position)

    def declare_slot(self, name, position, receiver):
        return self.declare(SlotVariable(name, receiver), position)

    def find(self, name, position):
        variable = self.scope.find(name)
        if variable is None:
            self.declaration(name, position).used = True
            variable = GlobalVariable(name, self.globals)
            self.globals.variables[name] = variable
        elif isinstance(variable, SlotVariable):
            for selector in (name, "_slotAt:", "_slotAt:put:"):
                self.add_selector(selector)
        return variable

    def declaration(self, name, position):
        node = self.compiler.types.get(name)
        if node is None:
            raise CompileError(f"'{name}' is undefined", position)
        return node

    # stack locations

    def push(self):
        self.temp_count += 1
        self.temp_max = max(self.temp_max, self.temp_count)
        return self.temp_count

    def pop(self, count=1):
        assert self.temp_count >= count, "stack underflow"
        self.temp_count -= count

    # literals

    def next_tag(self):
        self.last_tag += 1
        return self.last_tag

    def encode_literal(self, node):
        """Equal literals in one method share a tag."""
        key = node.key()
        if key not in self.literal_tags:
            self.literals.append(node)
            self.literal_tags[key] = self.next_tag()
        return self.literal_tags[key]

    def take_literals(self):
        literals, self.literals, self.literal_tags = self.literals, [], {}
        return literals
