"""Tokens to parse nodes."""

import re

from . import nodes
from .scanner import Scanner


def read_integer(text):
    """Digits, with an optional sign and radix: -12 16rFF 0xFF."""
    match = re.fullmatch(r"([+-]?)(?:(0x)|([0-9]+)r)?([0-9A-Za-z]+)", text)
    if match:
        sign, hexadecimal, radix, digits = match.groups()
        base = 16 if hexadecimal else int(radix or 10)
        if 2 <= base <= 36 and all(int(digit, 36) < base for digit in digits):
            return int(sign + digits, base)
    raise ValueError(f"illegal integer constant: {text}")


class Parser(Scanner):
    def __init__(self, text, file, client):
        super().__init__(text, file)
        self.client = client  # a Compiler, which obeys directives
        self.scan()

    def is_binary(self, text):
        return self.type == "binary" and self.token == text

    def take_identifier(self, message):
        if self.type != "identifier":
            self.error(message)
        name = self.token
        self.scan()
        return name

    # literals

    def integer(self):
        try:
            return nodes.IntegerNode(read_integer(self.token), self.position)
        except ValueError as error:
            self.error(str(error))

    def parse_byte_array(self):
        position, elements = self.position, []
        while self.type != "]":
            if self.type != "integer":
                self.error("ByteArrays can only contain integers")
            value = self.integer().value
            if not 0 <= value <= 255:
                self.error("ByteArray element not between 0 and 255")
            elements.append(value)
            self.scan()
        self.scan()
        return nodes.ByteArrayNode(tuple(elements), position)

    def parse_word_array(self):
        position, elements = self.position, []
        while self.type != "}":
            if self.type != "integer":
                self.error("WordArrays can only contain integers")
            elements.append(self.integer().value)
            self.scan()
        self.scan()
        return nodes.WordArrayNode(tuple(elements), position)

    def parse_symbol(self):
        if self.type == "keyword":
            self.scan_keywords()
        node = nodes.SymbolNode(self.token, self.position)
        self.scan()
        return node

    def parse_array_literal(self):
        node = self.parse_literal()
        if node is not None:
            return node
        if self.type in ("identifier", "binary", "keyword", ":"):
            return self.parse_symbol()
        if self.type == "(":
            self.scan()
            return self.parse_array()
        return None

    def parse_array(self):
        position, elements = self.position, []
        while (element := self.parse_array_literal()) is not None:
            elements.append(element)
        if self.type != ")":
            self.error("')' expected at end of literal Array")
        self.scan()
        return nodes.ArrayNode(tuple(elements), position)

    def parse_literal(self):
        """Answer None, and consume nothing, if there is no literal here."""
        node = None
        if self.type == "integer":
            node = self.integer()
        elif self.type == "float":
            node = nodes.FloatNode(self.token, self.position)
        elif self.type == "string":
            node = nodes.StringNode(self.token, self.position)
        elif self.type == "character":
            node = nodes.CharacterNode(self.token[0], self.position)
        if node is not None:
            self.scan()
            return node
        if self.type != "#":
            return None
        self.scan()
        if self.type in ("identifier", "binary", "keyword", "string"):
            return self.parse_symbol()
        for opening, parse in (
            ("(", self.parse_array),
            ("{", self.parse_word_array),
            ("[", self.parse_byte_array),
        ):
            if self.type == opening:
                self.scan()
                return parse()
        self.error("illegal literal following '#'")

    # expressions

    def parse_primary(self):
        if self.type == "identifier":
            node = nodes.VariableNode(self.token, self.position)
            self.scan()
            return node
        if self.type == "(":
            self.scan()
            node = self.parse_expression()
            if self.type != ")":
                self.error("')' expected")
            self.scan()
            return node
        if self.type == "[":
            self.scan()
            return self.parse_block()
        if self.type == "ellipsis":
            node = nodes.VarargNode(self.position)
            self.scan()
            return node
        node = self.parse_literal()
        if node is None:
            self.error("syntax error")
        return node

    def parse_unary(self):
        node = self.parse_primary()
        while self.type == "identifier":
            node = nodes.SendNode(node, self.token, self.position)
            self.scan()
        return node

    def parse_binary(self):
        node = self.parse_unary()
        while self.type == "binary":
            node = nodes.SendNode(node, self.token, self.position)
            self.parse_argument(node, self.parse_unary)
        return node

    def parse_argument(self, send, parse):
        self.scan()
        send.arguments.append(parse())

    def parse_expression(self):
        node = self.parse_binary()
        if self.type == "keyword":
            node = nodes.SendNode(node, "", self.position)
            while self.type == "keyword":
                node.selector += self.token
                self.parse_argument(node, self.parse_binary)
        is_send = isinstance(node, nodes.SendNode)
        while self.type == ":" and is_send:
            self.parse_argument(node, self.parse_binary)
        if self.type == "assign" and isinstance(node, nodes.VariableNode):
            self.scan()
            return nodes.AssignmentNode(node, self.parse_expression(), node.position)
        if self.type == ";" and not is_send:
            self.error("cascade does not follow a message send")
        while self.type == ";":
            node.cascades.append(self.parse_cascade())
        return node

    def parse_cascade(self):
        cascade = nodes.SendNode(None, "", self.position)
        self.scan()
        if self.type == "keyword":
            while self.type == "keyword":
                cascade.selector += self.token
                self.parse_argument(cascade, self.parse_binary)
        elif self.type == "binary":
            cascade.selector = self.token
            self.parse_argument(cascade, self.parse_unary)
        elif self.type == "identifier":
            cascade.selector = self.token
            self.scan()
        else:
            self.error("syntax error in cascade")
        while self.type == ":":
            self.parse_argument(cascade, self.parse_binary)
        return cascade

    # sequences

    def parse_sequence(self, block):
        if self.is_binary("|"):
            self.scan()
            while self.type == "identifier":
                block.temporaries.append(self.token)
                self.scan()
            if not self.is_binary("|"):
                self.error("identifier or '|' expected in temporaries")
            self.scan()
        while self.type != "]":
            block.statements.append(self.parse_statement())
            if self.type not in (".", "]"):
                self.error("'.' or ']' expected in block")
            while self.type == ".":
                self.scan()
        self.scan()
        return block

    def parse_statement(self):
        if self.type == "extern":
            return self.parse_primitive()
        if self.is_binary("^"):
            self.scan()
            value = self.parse_expression()
            return nodes.ReturnNode(value, self.position)  # position AFTER the expression
        return self.parse_expression()

    def parse_block(self):
        block = nodes.BlockNode(self.position)
        if self.type == ":":
            self.parse_parameters(block.arguments)
            if self.is_binary("||"):
                self.token = "|"  # the second bar begins the temporaries
            elif self.is_binary("|"):
                self.scan()
            else:
                self.error("'|' expected at end of block parameters")
        return self.parse_sequence(block)

    def parse_parameters(self, names):
        while self.type == ":":
            self.scan()
            names.append(self.take_identifier("parameter name expected"))

    def parse_primitive(self):
        node = nodes.PrimitiveNode(self.token, self.position)
        self.scan()
        return node

    # declarations

    def parse_exec(self):
        node = nodes.ExecNode(self.position)
        self.scan()
        return self.parse_sequence(node)

    def file_name(self, text):
        """The second word of a directive."""
        words = re.split(r"[ \t\n\r]+", text.strip(" \t\n\r"))
        if len(words) < 2:
            self.error("a file name is expected in the directive")
        return words[1]

    def parse_extern(self):
        text, node, client = self.token, None, self.client
        if text.startswith(" import:"):
            client.import_(self.file_name(text))
        elif text.startswith(" include:"):
            client.include(self.file_name(text))
        elif text.startswith(" input:"):
            client.input(self.file_name(text))
        elif text.startswith(" include <"):
            node = nodes.IncludeNode(self.file_name(text), self.position)
        elif text.startswith(' include "'):
            node = nodes.IncludeNode(self.file_name(text), self.position)
        elif text.startswith(" external "):
            client.external()
        elif text.startswith(" internal "):
            client.internal()
        else:
            node = nodes.ExternNode(text, self.position)
        self.scan()
        return node

    def parse_prototype(self, name):
        position, base, slots = self.position, None, []
        if self.type == ":":
            self.scan()
            base = self.take_identifier("base type name expected in declaration")
        if self.type != "(":
            self.error("slot names expected in type declaration")
        self.scan()
        while self.type == "identifier":
            slots.append(self.token)
            self.scan()
        if self.type != ")":
            self.error("')' expected after slot names in type declaration")
        self.scan()
        return nodes.PrototypeNode(name, base, slots, position)

    def parse_method(self, type_name):
        position, selector, arguments = self.position, "", []
        if self.type == "keyword":
            while self.type == "keyword":
                selector += self.token
                self.scan()
                arguments.append(self.take_identifier("missing parameter name"))
            self.parse_parameters(arguments)
        elif self.type == "binary":
            selector = self.token
            self.scan()
            arguments.append(self.take_identifier("missing parameter name"))
        else:
            selector = self.take_identifier("method pattern expected")
            self.parse_parameters(arguments)
        node = nodes.MethodNode(type_name, selector, arguments, position)
        if self.type == "ellipsis":
            node.variadic = True
            self.scan()
        if self.type == "[":
            self.scan()
            if self.type == ":":
                self.parse_parameters(node.arguments)
                if not self.is_binary("|"):
                    self.error("'|' expected after block arguments")
                self.scan()
            self.parse_sequence(node)
        elif self.type == "extern":
            node.statements.append(self.parse_primitive())
        else:
            self.error("method body expected")
        node.source_end = self.line
        return node

    def parse_definition(self, name):
        position = self.position
        self.scan()
        if self.type != "[":
            self.error("literal block expected")
        return nodes.DefinitionNode(name, self.parse_exec(), position)

    def parse_declaration(self):
        if self.type == "extern":
            return self.parse_extern()
        if self.type == "[":
            return self.parse_exec()
        start = self.start
        name = self.take_identifier("syntax error")
        if self.type in (":", "("):
            return self.parse_prototype(name)
        if self.type == "assign":
            return self.parse_definition(name)
        node = self.parse_method(name)
        node.source = self.text[start : self.previous_end]
        return node

    def parse(self):
        """Answer the next declaration, or None at the end of the file."""
        while self.type is not None:
            node = self.parse_declaration()
            if node is not None:  # a directive produces no node
                return node
        return None
