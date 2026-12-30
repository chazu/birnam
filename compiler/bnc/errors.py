from dataclasses import dataclass


@dataclass(frozen=True)
class Position:
    """An input location: file name and line number."""

    file: str
    line: int

    def __str__(self):
        return f"{self.file}:{self.line}"


class CompileError(Exception):
    def __init__(self, message, position=None):
        super().__init__(f"{position}: {message}" if position else message)
