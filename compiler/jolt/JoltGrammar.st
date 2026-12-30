" JoltGrammar.st -- the rules that choose machine instructions
  Copyright (c) 2006, 2007 Ian Piumarta
  All rights reserved.

  Permission is hereby granted, free of charge, to any person obtaining a
  copy of this software and associated documentation files (the 'Software'),
  to deal in the Software without restriction, including without limitation
  the rights to use, copy, modify, merge, publish, distribute, and/or sell
  copies of the Software, and to permit persons to whom the Software is
  furnished to do so, provided that the above copyright notice(s) and this
  permission notice appear in all copies of the Software and that both the
  above copyright notice(s) and this permission notice appear in supporting
  documentation.

  THE SOFTWARE IS PROVIDED 'AS IS'.  USE ENTIRELY AT YOUR OWN RISK.

  Changed for birnam in 2026.
"

{ import: Object }
{ import: IdentityDictionary }
{ import: OrderedCollection }

"The rules that change instructions into machine instructions.  A rule replaces a pattern of
 instructions by a symbol: REG is a value in a register, and VOID is no value.  Later rules are
 tried first."

JoltRule : Object ( pattern condition action )

JoltRule pattern: aPattern if: aBlock do: anotherBlock
[
    self := self new.
    pattern := aPattern.
    condition := aBlock.
    action := anotherBlock.
]

JoltRule pattern	[ ^pattern ]
JoltRule action		[ ^action ]
JoltRule accepts: insn	[ ^condition isNil or: [condition value: insn] ]


JoltGrammar : Object ( rules )		"Dictionary from a symbol to a Dictionary from a name to its rules"

JoltGrammar initialize
[
    super initialize.
    rules := IdentityDictionary new.
]

JoltGrammar at: aSymbol add: aPattern do: action		[ self at: aSymbol add: aPattern if: nil do: action ]

JoltGrammar at: aSymbol add: aPattern if: condition do: action
[
    | set |
    set := rules at: aSymbol ifAbsent: [rules at: aSymbol put: IdentityDictionary new].
    (set at: aPattern first ifAbsent: [set at: aPattern first put: OrderedCollection new])
	addFirst: (JoltRule pattern: aPattern if: condition do: action).
]

JoltGrammar rulesAt: aSymbol at: name	[ ^(rules at: aSymbol) at: name ifAbsent: [#()] ]
