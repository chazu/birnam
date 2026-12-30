" compile.st -- the command

  Copyright (c) 2005, 2006 Ian Piumarta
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

{ import: st80 }
{ import: Compiler }

"birnam compile [-I DIRECTORY]... [-o FILE] FILE.st: compile Pepsi source to C."

{ include <stdio.h> }

CommandLine : Object ( searchPaths output files )

CommandLine run: arguments
[
    | program |
    self := self new.
    searchPaths := OrderedCollection new.
    files := OrderedCollection new.
    GetOpt new
	at: $I put: [:option :path | searchPaths add: path];
	at: $o put: [:option :path | output := path];
	at: $? put: [:option | self usage];
	default: [:file | files add: file];
	parse: arguments.
    files size = 1 ifFalse: [self usage].
    program := [(Compiler withSearchPaths: searchPaths) compile: files first] onError: [:error | self report: error].
    output isNil ifTrue: [program put] ifFalse: [program writeToFileNamed: output].
]

CommandLine usage
[
    'usage: birnam compile [-I DIRECTORY]... [-o FILE] FILE.st' putError.
    Smalltalk quit: 2
]

CommandLine report: error
[
    error kind == #compileError
	ifTrue:  [error message asString putError]
	ifFalse:
	   [(error file asString, ':', error line asString, ': ', error message asString, ' ', error selector asString, ' ', error receiver debugName) putError.
	    { bn_printFrames(); }].
    Smalltalk quit: 1
]

[ CommandLine run: Smalltalk arguments ]
