{ import: Image }
{ import: GetOpt }
{ import: Prompt }

"birnam save [-I DIRECTORY]... -o NAME [FILE.st]...: compile a program, and write it to the image
 NAME.so.  The definitions run now.  The statements of the last file run when the image starts: birnam
 NAME, with NAME.so in BIRNAM_PATH."

Program : LiveCompiler ( statements )

Program withSearchPaths: aCollection
[
    self := super withSearchPaths: aCollection.
    statements := OrderedCollection new.
]

Program makesMachineCode	[ ^false ]
Program run: aClosure into: name
[
    name notNil ifTrue: [^super run: aClosure into: name].
    statements add: aClosure.
    ^nil
]

"An _error stops the program."

Program start			[ | all |  all := statements asArray.  ^[Program run: all] ]

Program run: closures
[
    closures do: [:closure |
	| answer |
	answer := LiveSystem run: closure.
	(LiveSystem isError: answer) ifTrue: [^answer]].
    ^nil
]


SaveCommand : Object ( paths files output )

SaveCommand run: arguments
[
    | program answer |
    self := self new.
    paths := OrderedCollection new.
    files := OrderedCollection new.
    GetOpt new
	at: $I put: [:option :path | paths add: path];
	at: $o put: [:option :path | output := path];
	at: $? put: [:option | self usage];
	default: [:file | files add: file];
	parse: arguments.
    (output isNil or: [files isEmpty]) ifTrue: [self usage].
    files doWithIndex: [:file :index |
	program := index = files size ifTrue: [Program] ifFalse: [LiveCompiler].
	program := program withSearchPaths: paths.
	answer := [program load: file] onError: LiveTrace.
	(LiveSystem isError: answer) ifTrue: [self stop: answer]].
    answer := [Image new start: program start; save: (output withoutSuffix: '.so')] onError: LiveTrace.
    (LiveSystem isError: answer) ifTrue: [self stop: answer]
]

SaveCommand stop: error		[ (Prompt withSearchPaths: paths) report: error.  Smalltalk quit: 1 ]
SaveCommand usage		[ 'usage: birnam save [-I DIRECTORY]... -o NAME FILE.st...' putError.  Smalltalk quit: 2 ]
