{ import: Alien }
{ import: StringIO }

"birnam wrap -l LIBRARY [-m NAME] [-o FILE] [-c OPTION]... HEADER...: write a module that wraps a
 C library.  Each -c gives an option to the C preprocessor.  The module has the declarations of the
 headers, so it needs neither the headers nor a C compiler later."

WrapCommand : Object ( library module output options headers )

WrapCommand run: arguments
[
    | text |
    self := self new.
    options := ''.
    headers := OrderedCollection new.
    GetOpt new
	at: $l put: [:option :name | library := name];
	at: $m put: [:option :name | module := name];
	at: $o put: [:option :path | output := path];
	at: $c put: [:option :one | options := options, ' ', one];
	at: $? put: [:option | self usage];
	default: [:name | headers add: name];
	parse: arguments.
    (library isNil or: [headers isEmpty]) ifTrue: [self usage].
    module isNil ifTrue: [module := output isNil ifTrue: ['Library'] ifFalse: [output baseName withoutSuffix: '.st']].
    text := [(CHeader names: headers options: options) module: module library: library] onError: [:error |
	error kind == #error ifTrue: [error message asString putError.  Smalltalk quit: 1].
	error].
    output isNil ifTrue: [text put] ifFalse: [text writeToFileNamed: output].
]

WrapCommand usage
[
    'usage: birnam wrap -l LIBRARY [-m NAME] [-o FILE] [-c OPTION]... HEADER...' putError.
    Smalltalk quit: 2
]

[ WrapCommand run: Smalltalk arguments ]
