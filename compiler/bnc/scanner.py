"""Text to tokens."""

from .errors import CompileError, Position

LETTERS = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ_"
DIGITS = "0123456789"
BINARY = "~!@%&*=\\?/><,|^"
SIGNS = "+-"
PUNCTUATORS = "#[];()}"
SPACES = " \t\n\r\v\f"
ESCAPES = {"a": "\a", "b": "\b", "e": "\x1b", "f": "\f", "n": "\n", "r": "\r", "t": "\t", "v": "\v"}


def is_in(char, characters):
    return char is not None and char in characters


class Scanner:
    """After scan(), "type" and "token" describe the last token, and "line" is
    the line on which it starts.  "type" is None at the end of the file.

    Types: identifier keyword binary integer float character string extern
    assign ellipsis, or the punctuation character itself.
    """

    def __init__(self, text, file):
        self.text = text
        self.file = file
        self.offset = 0
        self.input_line = 1
        self.line = 0
        self.start = 0  # the offset of the last token
        self.previous_end = 0  # the end of the token before it
        self.token = ""
        self.type = None
        self.previous_hash = False
        self.next()

    @property
    def position(self):
        return Position(self.file, self.line)

    @property
    def here(self):
        """The offset of c."""
        return len(self.text) if self.c is None else self.offset - 1

    def error(self, message):
        near = f" near '{self.token}'" if self.token else ""
        raise CompileError(message + near, self.position)

    def next(self):
        """Read one character of lookahead into c."""
        if self.offset < len(self.text):
            self.c = self.text[self.offset]
            self.offset += 1
            if self.c == "\n":
                self.input_line += 1
        else:
            self.c = None
        return self.c

    def peek(self):
        return self.text[self.offset] if self.offset < len(self.text) else None

    def take(self):
        self.token += self.c
        self.next()

    def scan(self):
        self.type = None
        self.previous_end = self.here
        while self.c is not None and self.type is None:
            self.token = ""
            while is_in(self.c, SPACES):
                self.next()
            self.line = self.input_line
            self.start = self.here
            if self.c is not None:
                self.scan_token()
        self.previous_hash = self.type == "#"
        return self.type

    def scan_token(self):
        c = self.c
        if c in LETTERS:
            self.scan_word()
        elif c in DIGITS:
            self.scan_number()
        elif c in SIGNS:
            if is_in(self.peek(), DIGITS):
                self.scan_number()
            else:
                self.scan_binary()
        elif c in BINARY:
            self.scan_binary()
        elif c in PUNCTUATORS:
            self.take()
            self.type = c
        elif c == ".":
            self.take()
            if self.c == "." and self.peek() == ".":
                self.next()
                self.next()
                self.type = "ellipsis"
            else:
                self.type = "."
        elif c == ":":
            self.take()
            if self.c == "=":
                self.take()
                self.type = "assign"
            else:
                self.type = ":"
        elif c == "$":
            self.next()
            if self.c is None:
                self.error("EOF in character literal")
            self.scan_character()
            self.type = "character"
        elif c == "'":
            self.scan_string()
        elif c == '"':
            while self.next() is not None and self.c != '"':
                pass
            self.next()
        elif c == "{":
            self.scan_brace()
        else:
            shown = c if " " <= c <= "~" else f"\\{ord(c):03o}"
            self.error(f"illegal character: ${shown}")

    def scan_word(self):
        self.type = "identifier"
        while is_in(self.c, LETTERS + DIGITS):
            self.take()
        if self.c == ":":
            self.take()
            self.type = "keyword"

    def scan_keywords(self):
        """Join the parts of a composite keyword in a literal symbol."""
        keywords = self.token
        while is_in(self.c, LETTERS):
            self.scan()
            if self.type != "keyword":
                self.error("composite keyword does not end in ':'")
            keywords += self.token
        self.token = keywords

    def scan_binary(self):
        self.take()
        while is_in(self.c, BINARY + SIGNS):
            self.take()
        self.type = "binary"

    def scan_number(self):
        self.type = "integer"
        self.take()
        while is_in(self.c, LETTERS + DIGITS):
            self.take()
        if self.c != "." or not is_in(self.peek(), DIGITS + "e"):
            return
        self.type = "float"
        self.take()
        while is_in(self.c, DIGITS):
            self.take()
        if not is_in(self.c, "eE"):
            return
        self.take()
        while is_in(self.c, SIGNS):
            self.take()
        if not is_in(self.c, DIGITS):
            self.error("missing exponent in floating constant")
        while is_in(self.c, DIGITS):
            self.take()

    def scan_string(self):
        while self.c == "'":
            self.next()
            while self.c is not None and self.c != "'":
                self.scan_character()
            if self.c is None:
                self.error("EOF in string literal")
            if self.next() == "'":
                self.token += "'"
        self.type = "string"

    def scan_character(self):
        c = self.c
        self.next()
        if c != "\\":
            self.token += c
            return
        if self.c is None:
            self.error("EOF while scanning escaped character")
        if self.c == "\n":  # an escaped end of line disappears
            self.next()
            return
        if self.c in ESCAPES:
            char = ESCAPES[self.c]
        elif self.c in "01234567":
            char = self.scan_octal()
        else:
            char = self.c
        self.next()
        self.token += char

    def scan_octal(self):
        value = int(self.c)
        for _ in range(2):
            self.next()
            if self.c is None:
                self.error("EOF while scanning octal character escape")
            if self.c not in "01234567":
                self.error("illegal digit in octal character escape")
            value = value * 8 + int(self.c)
        if value > 255:
            self.error("octal character escape is too large")
        return chr(value)

    def scan_brace(self):
        if self.previous_hash:
            self.next()
            self.type = "{"
            return
        nest = 1  # external code: everything up to the balancing brace
        while nest > 0:
            self.next()
            while self.c is not None and self.c != "}":
                self.token += self.c
                if self.c == "{":
                    nest += 1
                self.next()
            if self.c is None:
                self.error("EOF in external code")
            nest -= 1
            if nest > 0:
                self.token += self.c
        self.next()
        self.type = "extern"
