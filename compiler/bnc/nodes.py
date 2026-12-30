"""The parse nodes.  Each node first encodes itself, then generates C.

encode() assigns stack locations and finds variables.  A top-level node then
answers three messages: declare, implement and initialise.

An _error that nothing looks at must not disappear.  So if the value of a
statement is an _error, and the statement is not an assignment, the sequence
that contains it stops and answers the _error.
"""

from .encoder import GlobalVariable
from .errors import CompileError


class Node:
    location = None  # the stack location that receives the value

    def __init__(self, position):
        self.position = position

    # Most top-level nodes generate nothing in most phases.

    def encode(self, encoder):
        pass

    def gen_declaration(self, gen):
        pass

    def gen_implementation(self, gen):
        pass

    def gen_initialisation(self, gen):
        pass


# ---- literals ----


class LiteralNode(Node):
    def __init__(self, value, position):
        super().__init__(position)
        self.value = value

    def key(self):
        """Literals with equal keys, in the same method, share one object."""
        return type(self), self.value

    def encode(self, encoder):
        self.tag = encoder.encode_literal(self)
        self.location = encoder.push()

    def generate(self, gen):
        gen.load_literal(self.tag, self.location)

    def gen_declaration(self, gen):
        gen.declare_literal(self.tag)

    def gen_initialisation(self, gen):
        gen.initialise_literal(self.tag, self.construct(gen))


class IntegerNode(LiteralNode):
    def encode(self, encoder):
        if not -(1 << 63) <= self.value < 1 << 63:
            raise CompileError(f"integer does not fit in 64 bits: {self.value}", self.position)
        super().encode(encoder)

    def construct(self, gen):
        if self.value == -(1 << 63):
            return "bn_integer(INT64_MIN)"
        return f"bn_integer({self.value}LL)"


class FloatNode(LiteralNode):
    def construct(self, gen):
        return f"bn_float({self.value})"


class CharacterNode(LiteralNode):
    def construct(self, gen):
        return f"bn_character({ord(self.value)})"


class StringNode(LiteralNode):
    constructor = "bn_text"

    def construct(self, gen):
        return f"{self.constructor}({gen.c_string(self.value)}, {len(self.value)})"


class SymbolNode(LiteralNode):
    def construct(self, gen):
        if "\0" in self.value:
            raise CompileError("a symbol cannot contain the character 0", self.position)
        return f"bn_intern({gen.c_string(self.value)})"


class ByteArrayNode(StringNode):
    constructor = "bn_byteArray"

    def construct(self, gen):
        return f"{self.constructor}({gen.c_string(map(chr, self.value))}, {len(self.value)})"


class WordArrayNode(LiteralNode):
    def encode(self, encoder):
        raise CompileError("#{ ... } is not supported", self.position)


class ArrayNode(LiteralNode):
    def key(self):
        return type(self), tuple(element.key() for element in self.value)

    def encode(self, encoder):
        for element in self.value:
            element.encode(encoder)
            encoder.pop()
        super().encode(encoder)

    def construct(self, gen):
        return gen.vector([f"l_{element.tag}" for element in self.value])


# ---- variables and assignment ----


class VariableNode(Node):
    def __init__(self, name, position):
        super().__init__(position)
        self.name = name

    def encode(self, encoder):
        self.encode_lvalue(encoder, encoder.push())

    def encode_lvalue(self, encoder, location):
        self.variable = encoder.find(self.name, self.position)
        self.level = encoder.level
        self.location = location

    def generate(self, gen):
        self.variable.load(gen, self.level, self.location)

    def generate_store(self, gen):
        self.variable.store(gen, self.level, self.location)


class VarargNode(Node):
    def encode(self, encoder):
        self.location = encoder.push()

    def generate(self, gen):
        gen.load_vararg(self.location)


class AssignmentNode(Node):
    def __init__(self, variable, value, position):
        super().__init__(position)
        self.variable = variable
        self.value = value

    def encode(self, encoder):
        self.value.encode(encoder)
        self.location = self.value.location
        self.variable.encode_lvalue(encoder, self.location)
        if self.variable.name in GlobalVariable.constants and isinstance(self.variable.variable, GlobalVariable):
            raise CompileError(f"cannot assign to '{self.variable.name}'", self.position)

    def generate(self, gen):
        self.value.generate(gen)
        self.variable.generate_store(gen)


# ---- return and primitive code ----


class ReturnNode(Node):
    """An explicit return.  From within a block it leaves the whole method."""

    def __init__(self, value, position):
        super().__init__(position)
        self.value = value
        self.non_local = False

    def encode(self, encoder):
        self.value.encode(encoder)
        self.location = self.value.location
        self.non_local = encoder.level > 1
        if self.non_local:
            if encoder.method_type is None:
                raise CompileError("'^' in a block needs a method to return from", self.position)
            encoder.scope.note_home()

    def generate(self, gen):
        self.value.generate(gen)
        if self.non_local:
            gen.non_local_return(self.value.location)
        else:
            gen.local_return(self.value.location)


class LocalReturnNode(ReturnNode):
    """The implicit return of the last value of a block."""

    def encode(self, encoder):
        self.value.encode(encoder)
        self.location = self.value.location


class PrimitiveNode(Node):
    """C code inside a method.  Its variables are v_self and v_NAME."""

    def __init__(self, code, position):
        super().__init__(position)
        self.code = code

    def encode(self, encoder):
        self.location = encoder.push()

    def generate(self, gen):
        gen.debug_line(self.position)
        gen.primitive(self.code)
        gen.load_nil(self.location)


# ---- sequences ----


class SequenceNode(Node):
    def __init__(self, position):
        super().__init__(position)
        self.temporaries = []
        self.statements = []
        self.scope = None

    def declare_all(self, encoder, names):
        return [encoder.declare_variable(name, self.position) for name in names]

    def encode_statements(self, encoder):
        for statement in self.statements:
            statement.encode(encoder)
            encoder.pop()

    def encode_blocks(self, encoder):
        for block in self.scope.blocks:
            block.encode_body(encoder)

    def generate_statements(self, gen, stop):
        """stop(location) generates the code that ends the sequence with an _error."""
        for statement in self.statements:
            statement.generate(gen)
            if not isinstance(statement, (AssignmentNode, ReturnNode)):
                gen.stop_if_error(statement.location, stop)

    def gen_body(self, gen, tag):
        gen.enter(tag)
        gen.create_state(self.scope)
        gen.declare_temporaries(self.temporaries)
        gen.declare_stack(self.scope.stack_size)


class BlockNode(SequenceNode):
    def __init__(self, position):
        super().__init__(position)
        self.arguments = []

    @property
    def is_open_codable(self):
        return not self.arguments and not self.temporaries

    def last_or_nil(self):
        if not self.statements:
            self.statements.append(VariableNode("nil", self.position))
        return self.statements[-1]

    # inline, as part of a control structure

    def encode_open(self, encoder):
        self.scope = encoder.begin_scope()
        last = self.last_or_nil()
        for statement in self.statements:
            statement.encode(encoder)
            if statement is not last:
                encoder.pop()
        self.location = last.location
        self.scope.outer.blocks.extend(self.scope.blocks)
        encoder.end_scope()

    def generate_open(self, gen):
        """The value of the last statement, which can be an _error, is the value of the block."""
        end = gen.new_label()

        def stop(location):
            gen.move(location, self.location)
            gen.jump(end)

        for statement in self.statements[:-1]:
            statement.generate(gen)
            if not isinstance(statement, (AssignmentNode, ReturnNode)):
                gen.stop_if_error(statement.location, stop)
        self.statements[-1].generate(gen)
        gen.define_label(end)

    # out of line, as a function and a closure

    def encode(self, encoder):
        self.tag = encoder.next_tag()
        self.location = encoder.push()
        encoder.scope.blocks.append(self)  # encode_body() runs when the method is complete

    def encode_body(self, encoder):
        self.scope = encoder.begin_block()
        self.arguments = self.declare_all(encoder, self.arguments)
        self.temporaries = self.declare_all(encoder, self.temporaries)
        last = self.last_or_nil()
        if not isinstance(last, ReturnNode):
            self.statements[-1] = LocalReturnNode(last, last.position)
        self.encode_statements(encoder)
        self.encode_blocks(encoder)
        encoder.end_block()

    def generate(self, gen):
        if self.scope.needs_outer_scope:
            gen.make_block(self)
        else:
            gen.load_literal(self.tag, self.location)

    def gen_declaration(self, gen):
        if not self.scope.needs_outer_scope:
            gen.declare_literal(self.tag)
        for block in self.scope.blocks:
            block.gen_declaration(gen)

    def gen_implementation_in(self, gen, method):
        for block in self.scope.blocks:
            block.gen_implementation_in(gen, method)
        gen.begin_block(self, method)
        self.gen_body(gen, self.tag)
        gen.save_arguments(self.arguments)
        self.generate_statements(gen, gen.local_return)
        gen.end_function()

    def gen_initialisation(self, gen):
        if not self.scope.needs_outer_scope:
            gen.initialise_literal(self.tag, gen.block_code(self, "bn_nil", "bn_nil", "0, 0"))
        for block in self.scope.blocks:
            block.gen_initialisation(gen)


class MethodNode(BlockNode):
    def __init__(self, type_name, selector, arguments, position):
        super().__init__(position)
        self.type_name = type_name
        self.selector = selector
        self.arguments = arguments
        self.variadic = False
        self.source_end = position.line

    def add_to(self, compiler):
        compiler.add_method(self)

    def encode(self, encoder):
        position = self.position
        if len(self.arguments) > 8 and not self.variadic:
            raise CompileError("a method cannot have more than 8 parameters", position)
        self.type = encoder.declaration(self.type_name, position)
        encoder.find(self.type_name, position)
        self.sequence = encoder.note_implementation(self.selector, self.type_name, position)
        self.tag = encoder.next_tag()
        self.scope = encoder.begin_block()
        encoder.add_selector(self.selector)
        encoder.method_type = self.type
        self.arguments = self.declare_all(encoder, ["self", *self.arguments])
        self.temporaries = self.declare_all(encoder, self.temporaries)
        for slot in self.type.slots:
            encoder.declare_slot(slot, position, self.arguments[0])
        if not self.statements or not isinstance(self.statements[-1], ReturnNode):
            self.statements.append(ReturnNode(VariableNode("self", position), position))
        self.encode_statements(encoder)
        self.encode_blocks(encoder)
        encoder.method_type = None
        encoder.end_block()
        self.literals = encoder.take_literals()

    def gen_declaration(self, gen):
        gen.declare_vtable(self.type_name)
        for node in self.literals + self.scope.blocks:
            node.gen_declaration(gen)

    def gen_implementation(self, gen):
        for block in self.scope.blocks:
            block.gen_implementation_in(gen, self)
        gen.begin_method(self)
        self.gen_body(gen, self.tag)
        if self.variadic:
            gen.declare_variadic(self.arguments[1:])
        gen.save_arguments(self.arguments)
        if self.scope.has_home:
            gen.open_home()
        self.generate_statements(gen, gen.local_return)
        gen.end_function()

    def gen_initialisation(self, gen):
        for node in self.literals + self.scope.blocks:
            node.gen_initialisation(gen)
        gen.install(self)


class ExecNode(SequenceNode):
    """Statements at the top level, which run when the module starts."""

    def add_to(self, compiler):
        compiler.add_node(self)

    def encode(self, encoder):
        self.tag = encoder.next_tag()
        self.scope = encoder.begin_block()
        self.temporaries = self.declare_all(encoder, self.temporaries)
        self.encode_statements(encoder)
        self.encode_blocks(encoder)
        encoder.end_block()
        self.literals = encoder.take_literals()

    def gen_declaration(self, gen):
        for node in self.literals + self.scope.blocks:
            node.gen_declaration(gen)

    def gen_implementation(self, gen):
        for block in self.scope.blocks:
            block.gen_implementation_in(gen, None)
        gen.begin_exec(self)
        self.gen_body(gen, self.tag)
        self.generate_statements(gen, gen.local_return)
        if not (self.statements and isinstance(self.statements[-1], ReturnNode)):
            gen.exec_answer(self.statements[-1].location if self.statements else None)
        gen.end_function()

    def gen_initialisation(self, gen):
        for node in self.literals + self.scope.blocks:
            node.gen_initialisation(gen)
        gen.run_exec(self.tag, None)


# ---- other top-level nodes ----


class ExternNode(Node):
    """C code at the top level: declarations and functions."""

    def __init__(self, code, position):
        super().__init__(position)
        self.code = code

    def add_to(self, compiler):
        compiler.add_node(self)

    def gen_declaration(self, gen):
        gen.line(self.code)


class IncludeNode(Node):
    def __init__(self, name, position):
        super().__init__(position)
        self.name = name

    def add_to(self, compiler):
        compiler.add_node(self)

    def gen_declaration(self, gen):
        gen.line(f"#include {self.name}")


class ImportNode(Node):
    def __init__(self, name, included, position):
        super().__init__(position)
        self.name = name
        self.included = included  # true if another import caused this one

    def gen_initialisation(self, gen):
        if not self.included:
            gen.require(self.name)


class NameNode(Node):
    """A global name.  This class is for the names that the kernel defines."""

    def __init__(self, name, slots=(), position=None):
        super().__init__(position)
        self.name = name
        self.slots = slots  # the names that a method can use for slots of self
        self.used = False
        self.external = True

    def gen_declaration(self, gen):
        if self.used:
            gen.declare_global(self.name)

    def gen_initialisation(self, gen):
        if self.used and self.external:
            gen.find_global(self.name)


class PrototypeNode(NameNode):
    """Name : Base ( slots )"""

    def __init__(self, name, base, slots, position):
        super().__init__(name, slots, position)
        self.base = base or "Object"
        self.own_slots = slots  # Compiler.add_type() adds the slots of the base to "slots"

    def add_to(self, compiler):
        compiler.add_type(self)

    def encode(self, encoder):
        encoder.declaration(self.base, self.position)
        if self.external:
            return
        encoder.find(self.base, self.position)
        self.used = True
        for selector in (*self.own_slots, "_slots:"):
            encoder.add_selector(selector)

    def gen_initialisation(self, gen):
        super().gen_initialisation(gen)
        if not self.external:
            gen.make_prototype(self)


class DefinitionNode(NameNode):
    """Name := [ statements ]"""

    def __init__(self, name, exec_node, position):
        super().__init__(name, (), position)
        self.exec = exec_node

    def add_to(self, compiler):
        compiler.add_definition(self)

    def encode(self, encoder):
        if not self.external:
            self.used = True
            self.exec.encode(encoder)

    def gen_declaration(self, gen):
        super().gen_declaration(gen)
        if not self.external:
            self.exec.gen_declaration(gen)

    def gen_implementation(self, gen):
        if not self.external:
            self.exec.gen_implementation(gen)

    def gen_initialisation(self, gen):
        super().gen_initialisation(gen)
        if not self.external:
            for node in self.exec.literals + self.exec.scope.blocks:
                node.gen_initialisation(gen)
            gen.run_exec(self.exec.tag, self.name)


# ---- message sends ----

COMPARISONS = {"==": "==", "~~": "!="}

# selector: (the value is nil if the block does not run, the condition that skips the block)
ONE_WAY = {
    "ifTrue:": (True, False),
    "ifFalse:": (True, True),
    "and:": (False, False),
    "or:": (False, True),
}
TWO_WAY = {"ifTrue:ifFalse:": False, "ifFalse:ifTrue:": True}
LOOPS = {"whileTrue": True, "whileFalse": False, "whileTrue:": True, "whileFalse:": False}


def is_open_codable(node):
    return isinstance(node, BlockNode) and node.is_open_codable


class SendNode(Node):
    def __init__(self, receiver, selector, position):
        super().__init__(position)
        self.receiver = receiver  # None in a cascaded send
        self.selector = selector
        self.arguments = []
        self.cascades = []
        self.super_type = None  # the type of the method, if the receiver is "super" or "this"
        self.is_super = False
        self.special = None  # generates the code if the send is inlined

    def encode(self, encoder):
        encoder.add_selector(self.selector)
        if isinstance(self.receiver, VariableNode) and self.receiver.name in ("super", "this"):
            self.be_super_send(encoder)
        if self.receiver is not None and self.super_type is None and not self.cascades:
            self.special = self.encode_special(encoder)
            if self.special:
                return
        if self.receiver is not None:
            self.receiver.encode(encoder)
            self.location = self.receiver.location
        for argument in self.arguments:
            argument.encode(encoder)
        encoder.pop(len(self.arguments))  # the result replaces the receiver
        if self.cascades:
            self.scratch = encoder.push()  # the values of the other sends
            for cascade in self.cascades:
                cascade.encode(encoder)
            encoder.pop()

    def be_super_send(self, encoder):
        """super starts the lookup above the type of the method, and this starts it there."""
        if encoder.method_type is None:
            raise CompileError(f"'{self.receiver.name}' is undefined outside a method", self.position)
        for send in [self, *self.cascades]:
            send.super_type = encoder.method_type.name
            send.is_super = self.receiver.name == "super"
        self.receiver = VariableNode("self", self.receiver.position)

    def generate(self, gen):
        if self.special:
            self.special(gen)
            return
        self.receiver.generate(gen)
        if not self.cascades:
            self.gen_send(gen, self.location, self.location)
            return
        end = gen.new_label()

        def stop(location):
            gen.move(location, self.location)
            gen.jump(end)

        for send in [self, *self.cascades[:-1]]:
            send.gen_send(gen, self.location, self.scratch)
            gen.stop_if_error(self.scratch, stop)
        self.cascades[-1].gen_send(gen, self.location, self.location)
        gen.define_label(end)

    def gen_send(self, gen, receiver, result):
        for argument in self.arguments:
            argument.generate(gen)
        gen.debug_line(self.position)
        gen.send(self, receiver, result)

    # Inlined sends.  encode_special() answers a generator, or None for an
    # ordinary send.  It must not encode anything before it answers None.

    def encode_special(self, encoder):
        selector = self.selector
        if selector in ONE_WAY or selector in TWO_WAY:
            return self.encode_conditional(encoder)
        if selector in LOOPS or selector == "value":
            return self.encode_loop(encoder)
        if selector in COMPARISONS:
            for node in (self.receiver, self.arguments[0]):
                if isinstance(node, (IntegerNode, FloatNode, CharacterNode)):
                    raise CompileError(f"'{selector}' compares identity, so use '=' for a number or a character", self.position)
            self.receiver.encode(encoder)
            self.location = self.receiver.location
            self.arguments[0].encode(encoder)
            encoder.pop()
            return self.gen_comparison
        return None

    def encode_conditional(self, encoder):
        count = 2 if self.selector in TWO_WAY else 1
        if not all(map(is_open_codable, self.arguments)):
            return None
        self.receiver.encode(encoder)
        self.location = self.receiver.location
        for block in self.arguments:
            encoder.pop()
            block.encode_open(encoder)
            assert block.location == self.location
        return self.gen_two_way if count == 2 else self.gen_one_way

    def gen_one_way(self, gen):
        is_nil, skip = ONE_WAY[self.selector]
        end, otherwise = gen.new_label(), gen.new_label()
        self.receiver.generate(gen)
        gen.branch(self.location, skip, otherwise, end)
        self.arguments[0].generate_open(gen)
        if is_nil:
            gen.jump(end)
        gen.define_label(otherwise)
        if is_nil:
            gen.load_nil(self.location)
        gen.define_label(end)

    def gen_two_way(self, gen):
        alternate, end = gen.new_label(), gen.new_label()
        self.receiver.generate(gen)
        gen.branch(self.location, TWO_WAY[self.selector], alternate, end)
        self.arguments[0].generate_open(gen)
        gen.jump(end)
        gen.define_label(alternate)
        self.arguments[1].generate_open(gen)
        gen.define_label(end)

    def encode_loop(self, encoder):
        blocks = [self.receiver, *self.arguments]
        if not all(map(is_open_codable, blocks)):
            return None
        self.receiver.encode_open(encoder)
        if self.arguments:
            encoder.pop()
            self.arguments[0].encode_open(encoder)
        self.location = blocks[-1].location
        assert self.location == self.receiver.location
        return self.gen_value if self.selector == "value" else self.gen_while

    def gen_value(self, gen):
        self.receiver.generate_open(gen)

    def gen_while(self, gen):
        loop, done, end = gen.new_label(), gen.new_label(), gen.new_label()
        gen.define_label(loop)
        self.receiver.generate_open(gen)
        gen.branch(self.location, not LOOPS[self.selector], done, end)
        if self.arguments:
            self.arguments[0].generate_open(gen)
            gen.stop_if_error(self.location, lambda location: gen.jump(end))
        gen.check()
        gen.jump(loop)
        gen.define_label(done)
        gen.load_nil(self.location)
        gen.define_label(end)

    def gen_comparison(self, gen):
        self.receiver.generate(gen)
        self.arguments[0].generate(gen)
        gen.compare(COMPARISONS[self.selector], self.location, self.arguments[0].location)
