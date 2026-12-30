{ import: st80 }
{ import: LiveCompiler }

"birnam live [-I DIRECTORY]... [-i] [-n] [-m N] [-e] [-l N] [FILE]...: compile the files into the running system,
 and run them.  A file with the suffix .so is a library or an image.  Without a file, or with -i, read
 declarations and statements from the terminal.  The kernel's interpreter runs new methods, and a method
 gets machine code when it has run often.  -m N: after N calls.  -m 0: at once.  -n: never.  With -l N,
 which is for tests, the interpreter continues each method before its operation N."

{ include <stdio.h> }
{ include <stdlib.h> }
{ include <string.h> }
{ include <unistd.h> }

"---- when is the text complete? ----"

"An input can have more than one line.  It ends at the end of a line outside of all brackets,
 strings and comments."

LiveText : Object ()

LiveText isComplete: text
[
    | depth index size |
    depth := 0.
    index := 1.
    size := text size.
    [index <= size]
	whileTrue:
	   [| char |
	    char := text at: index.
	    char = $$ ifTrue: [index := index + ((index < size and: [(text at: index + 1) = $\\]) ifTrue: [2] ifFalse: [1])].
	    ('''"' includes: char)
		ifTrue:
		   [| end |
		    end := self endOf: char in: text from: index + 1.
		    end = 0 ifTrue: [^false].
		    index := end].
	    char = ${ ifTrue: [index := self endOfCode: text from: index.  index = 0 ifTrue: [^false]].
	    ('([' includes: char) ifTrue: [depth := depth + 1].
	    (')]' includes: char) ifTrue: [depth := depth - 1].
	    index := index + 1].
    ^depth <= 0
]

LiveText endOf: quote in: text from: start		"0 if it is not there"
[
    start to: text size do: [:index |
	((text at: index) = quote and: [quote = $" or: [(text at: index - 1) ~= $\\ or: [index > 2 and: [(text at: index - 2) = $\\]]]])
	    ifTrue: [^index]].
    ^0
]

LiveText endOfCode: text from: start
[
    | nest |
    nest := 0.
    start to: text size do: [:index |
	(text at: index) = ${ ifTrue: [nest := nest + 1].
	(text at: index) = $} ifTrue: [(nest := nest - 1) = 0 ifTrue: [^index]]].
    ^0
]

"---- declaration or statements? ----"

"A declaration is a directive, 'Name : Base (', 'Name (', 'Name := [', or a name and a method
 pattern before a body.  All other text is statements."

LiveScanner : Scanner ( kinds isWrong )

LiveScanner on: text
[
    self := super on: (ScannerContext on: text named: 'prompt').
    kinds := OrderedCollection new.
    [self scan.  type notNil and: [kinds size < 64]] whileTrue: [kinds add: type].
]

LiveScanner at: index		[ ^index <= kinds size ifTrue: [kinds at: index] ]

LiveScanner isDeclaration
[
    | index |
    (self at: 1) == #extern ifTrue: [^true].
    (self at: 1) == #identifier ifFalse: [^false].
    (#(':' '(') includes: (self at: 2)) ifTrue: [^true].
    (self at: 2) == #assign ifTrue: [^(self at: 3) == #'[' and: [((self at: 4) == #':') not]].
    index := 2.
    (self at: 2) == #identifier ifTrue: [index := 3].
    (self at: 2) == #binary ifTrue: [index := 4].
    (self at: 2) == #keyword ifTrue: [[(self at: index) == #keyword and: [(self at: index + 1) == #identifier]] whileTrue: [index := index + 2]].
    [(self at: index) == #':' and: [(self at: index + 1) == #identifier]] whileTrue: [index := index + 2].
    ^index > 2 and: [#('[' extern ellipsis) includes: (self at: index)]
]

LiveScanner error: message	[ isWrong := true.  type := nil.  c := nil ]	"the parser reports it"
LiveScanner isCorrect		[ ^isWrong isNil ]

"---- the prompt ----"

Prompt : Object ( paths compiler isTerminal count )

Prompt withSearchPaths: aCollection
[
    self := self new.
    paths := aCollection.
    count := 0.
    isTerminal := self terminal.
]

Prompt terminal			{ return bn_boolean(isatty(0)); }

Prompt line			"the next line with its end, or nil at the end of the input"
{
  char *line= 0;
  size_t size= 0;
  ssize_t length= getline(&line, &size, stdin);
  oop answer= length > 0 ? bn_text(line, (size_t)length) : bn_nil;
  free(line);
  return answer;
}

Prompt ask: text		[ isTerminal ifTrue: [text put.  self flush] ]
Prompt flush			{ fflush(stdout); }

Prompt text			"the next complete input, or nil"
[
    | text line |
    self ask: '> '.
    (text := self line) isNil ifTrue: [^nil].
    [LiveText isComplete: text]
	whileFalse:
	   [self ask: '. '.
	    (line := self line) isNil ifTrue: [^text].
	    text := text, line].
    ^text
]

Prompt run
[
    | text |
    [(text := self text) notNil] whileTrue: [self evaluate: text].
    self ask: '\n'
]

Prompt evaluate: text
[
    | scanner name answer |
    scanner := LiveScanner on: text.
    ((scanner at: 1) isNil and: [scanner isCorrect]) ifTrue: [^self].	"only spaces or comments"
    count := count + 1.
    name := 'prompt ', count printString.
    compiler := LiveCompiler withSearchPaths: paths.
    compiler makesNames: true.
    answer := [scanner isDeclaration
	ifTrue:  [compiler declare: text named: name]
	ifFalse: [self print: (compiler evaluate: text named: name)]] onError: LiveTrace.
    answer isError ifTrue: [self report: answer]
]

"The object can be one without the messages of Object, or with a faulty method for printing."

Prompt print: anObject
[
    | text |
    (LiveSystem isError: anObject) ifTrue: [^anObject].
    text := anObject printString.
    text isError ifTrue: [^text].
    text isString ifTrue: [text putln] ifFalse: [('an object of the family of ', (LiveSystem familyNameOf: anObject)) putln].
    ^nil
]

Prompt report: error
[
    self flush.
    error kind == #compileError ifTrue: [^error message asString putError].
    (error kind asString, ': ', error message asString,
	(error selector isNil ifTrue: [''] ifFalse: [': ', error selector asString]),
	' (receiver: ', (LiveSystem familyNameOf: error receiver), ')\n', (LiveTrace callsOf: error)) putErrorText
]

String putErrorText	{ fprintf(stderr, "%s", ((struct bn_selector *)v_self)->elements); }

"---- the command ----"

LiveCommand : Object ( paths files interactive )

LiveCommand run: arguments
[
    | prompt |
    self := self new.
    paths := OrderedCollection new.
    files := OrderedCollection new.
    interactive := false.
    GetOpt new
	at: $I put: [:option :path | paths add: path];
	at: $i put: [:option | interactive := true];
	at: $n put: [:option | LiveSystem machineCodeAfter: nil];
	at: $m put: [:option :number | number asInteger isNil ifTrue: [self usage].  LiveSystem machineCodeAfter: number asInteger];
	at: $e put: [:option | OptTellsErrors := true];
	at: $l put: [:option :number | LiveSystem machineCodeAfter: 0.  (FlatLeave := number asInteger) isNil ifTrue: [self usage]];
	at: $? put: [:option | self usage];
	default: [:file | files add: file];
	parse: arguments.
    prompt := Prompt withSearchPaths: paths.
    files do: [:file |
	| answer |
	answer := [(file endsWith: '.so')
	    ifTrue:  [LiveSystem load: file]
	    ifFalse: [(LiveCompiler withSearchPaths: paths) load: file]] onError: LiveTrace.
	(LiveSystem isError: answer)
	    ifTrue:
	       [prompt report: answer.
		interactive ifFalse: [Smalltalk quit: 1]]].
    (files isEmpty or: [interactive]) ifTrue: [prompt run].
]

LiveCommand usage
[
    'usage: birnam live [-I DIRECTORY]... [-i] [-n] [-m N] [-e] [-l N] [FILE]...' putError.
    Smalltalk quit: 2
]
