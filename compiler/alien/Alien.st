{ import: st80 }
{ import: CParser }
{ import: CFunction }

{ include <dlfcn.h> }
{ include <stdio.h> }
{ include <stdlib.h> }
{ include <string.h> }
{ include <unistd.h> }

"A C library as a prototype.

   Zlib := [ Alien library: 'libz' declarations: 'unsigned long crc32(unsigned long, const void *, unsigned);' ]
   Zlib crc32: 0 : 'abc' : 3

 A function f of C is the message f, or f: a, or f: a : b, and so on.  An enumerator or a macro is a
 message that answers its value.  A typedef is a message that answers the type.  A variable is a
 message that answers its memory.  The library makes each method when a program sends the message for
 the first time.  Everyone can add other methods to the prototype, or replace these."

Alien : Object (
    libraryName		"or nil, for the functions that are in the program"
    handle		"from dlopen"
    parser		"a CParser with the declarations"
    made		"Dictionary from selectors to the methods that the library made"
)

Alien library: aString				[ ^self library: aString declarations: '' ]

"Each library is a family of its own, below the receiver."

Alien library: aString declarations: text
[
    self := self new _own.
    libraryName := aString.
    parser := CParser new.
    handle := self open: aString.
    handle isError ifTrue: [^handle].
    self declare: text
]

Alien libraryName				[ ^libraryName ]
Alien declarations				[ ^parser ]

Alien declare: text
[
    parser skipped reset.
    parser parse: text file: libraryName asString.
    parser skipped isEmpty ifFalse: [^self error: 'C that cannot be used: ', parser skipped first printString]
]

"The name can be a path, or a name without its suffix: libz is libz.dylib or libz.so.  Some systems
 have only a file with a version, for example libz.so.1."

Alien open: name
[
    | answer |
    name isNil ifTrue: [^self dlopen: nil].
    (#('' '.dylib' '.so'), #('.so.1' '.so.2' '.so.3' '.so.4' '.so.5' '.so.6')) do: [:suffix |
	answer := self dlopen: name, suffix.
	answer isNil ifFalse: [^answer]].
    ^self error: 'cannot open the library ', name, ': ', self openError
]

"An image contains the declarations.  The methods with addresses are made again when a program needs
 them."

Alien _writeOn: anImage
[
    parser isNil ifFalse: [self forgetMethods.  anImage atLoad: self].
    ^super _writeOn: anImage
]

Alien forgetMethods
[
    made isNil ifTrue: [^self].
    made keysAndValuesDo: [:selector :method | self remove: method for: selector].
    made := nil
]

Alien remove: method for: selector		"if no other method replaced it"
{
  oop vtable= bn_vtable(v_self);
  if (bn_lookup(vtable, v_selector) == v_method) return bn.send1(bn_intern("_removeMethod:"), vtable, v_selector);
}

Alien _loaded
[
    handle := self open: libraryName.
    ^handle
]

Alien openError					{ const char *text= dlerror();  return bn_text(text ? text : "", text ? strlen(text) : 0); }

Alien dlopen: name
{
  void *handle= dlopen(v_name == bn_nil ? 0 : ((struct bn_selector *)v_name)->elements, RTLD_LAZY | RTLD_LOCAL);
  return handle ? bn_integer((int64_t)(intptr_t)handle) : bn_nil;
}

Alien addressOf: name				[ ^self dlsym: name in: handle ]

Alien dlsym: name in: anInteger			"or nil"
{
  void *address= dlsym((void *)(intptr_t)bn_integerValue(v_anInteger), ((struct bn_selector *)v_name)->elements);
  return address ? bn_integer((int64_t)(intptr_t)address) : bn_nil;
}

"---- what is in the library ----"

Alien typeNamed: text				[ ^parser typeFrom: text ]

"The CFunction, also for a function that has no declaration in the header."

Alien function: name				[ ^self function: name type: (parser functions at: name ifAbsent: [^self error: 'no declaration of ', name]) ]

Alien function: name type: aType
[
    | address |
    address := self addressOf: name.
    address isNil ifTrue: [^self error: 'the library ', libraryName asString, ' has no function ', name].
    ^CFunction named: name type: (aType isString ifTrue: [self typeNamed: aType] ifFalse: [aType]) address: address
]

Alien variable: name
[
    | address |
    address := self addressOf: name.
    address isNil ifTrue: [^self error: 'the library ', libraryName asString, ' has no variable ', name].
    ^(parser variables at: name) at: address
]

"---- methods ----"

"Answers the method for a message, or nil."

Alien methodFor: aSelector
[
    | name constant |
    name := aSelector asString.
    (name endsWith: ':')
	ifTrue:
	   [name := name copyFrom: 1 to: name size - 1.
	    ^(parser functions includesKey: name) ifTrue: [(self function: name) closure]].
    (parser functions includesKey: name) ifTrue: [^(self function: name) closure].
    constant := parser constantNamed: name.
    constant isNil ifFalse: [^self methodAnswering: constant].
    (parser types includesKey: name) ifTrue: [^self methodAnswering: (parser types at: name)].
    (parser variables includesKey: name) ifTrue: [^self methodAnswering: (self variable: name)].
    ^nil
]

{ static oop answerData(oop closure, oop self)	{ return ((struct bn_closure *)closure)->data; } }

Alien methodAnswering: anObject			{ return bn_closure0(answerData, v_anObject); }

Alien doesNotUnderstand: aSelector
[
    | method |
    parser isNil ifTrue: [^super doesNotUnderstand: aSelector].
    method := self methodFor: aSelector.
    method isNil ifTrue: [^super doesNotUnderstand: aSelector].
    method isError
	ifFalse:
	   [made isNil ifTrue: [made := IdentityDictionary new].
	    made at: aSelector put: method.
	    self _vtable methodAt: aSelector put: method].
    ^method
]

"The value of errno after the last call of a C function"

Alien errno					{ return bn_integer(bn_cError()); }

Alien printOn: aStream				[ aStream nextPutAll: 'the library '; nextPutAll: libraryName asString ]

"---- C headers ----"

"The declarations of the system's headers, from the C preprocessor."

CHeader : Object ( names options parser written text )

CHeader names: aCollection options: optionText		"for example #('zlib.h') and '-I/opt/include'"
[
    self := self new.
    names := aCollection.
    options := optionText.
    parser := CParser new.
    parser parse: self preprocess file: 'none'.
]

CHeader parser		[ ^parser ]

CHeader preprocess
[
    | source |
    source := names inject: '' into: [:all :name | all, '#include <', name, '>\n'].
    ^self run: 'cc ', self architecture, ' -E -dD -x c ', options, ' -' input: source
]

"Write the input to a file without a name, which the command reads."

"A Mac can run birnam for another processor than its own.  The headers must be those for birnam."

CHeader architecture
{
#if defined(__APPLE__) && defined(__x86_64__)
  return bn_text("-arch x86_64", 12);
#elif defined(__APPLE__) && defined(__aarch64__)
  return bn_text("-arch arm64", 11);
#else
  return bn_text("", 0);
#endif
}

CHeader run: command input: source
[
    { FILE *in= tmpfile(), *out= 0;
      char *text= 0, buffer[4096];
      size_t size= 0, count= 0;
      int saved= dup(0), status= -1;
      FILE *all= open_memstream(&text, &size);
      if (in && all && saved >= 0)
	{
	  fwrite(((struct bn_selector *)v_source)->elements, 1, ((struct bn_selector *)v_source)->size, in);
	  fflush(in);
	  rewind(in);
	  dup2(fileno(in), 0);
	  out= popen(((struct bn_selector *)v_command)->elements, "r");
	  dup2(saved, 0);
	  close(saved);
	  while (out && (count= fread(buffer, 1, sizeof(buffer), out)) > 0) fwrite(buffer, 1, count, all);
	  if (out) status= pclose(out);
	  fclose(all);
	  fclose(in);
	  if (!status)
	    {
	      oop answer= bn_text(text, size);
	      free(text);
	      return answer;
	    }
	}
    }.
    ^self error: 'the C preprocessor failed: ', command
]

"A file belongs to the library if its name is one of the headers."

CHeader isOwn: file
[
    names do: [:name | (file = name or: [file endsWith: '/', name]) ifTrue: [^true]].
    ^false
]

"---- the text of a wrapper module ----"

"This writes the functions, the variables and the constants of the headers, and before each of them
 the types that it uses."

CHeader module: moduleName library: libraryName
[
    | constants |
    written := Set new.
    text := (String new: 4096) writeStream.
    text nextPutAll: '"', moduleName, '.st: the C library ', libraryName, '.  birnam wrap wrote this from ', (self names: names),
	'.\n\n A function f(a, b) is the message ', moduleName, ' f: a : b.  Add your methods after the declarations."\n\n{ import: Alien }\n\n',
	moduleName, ' := [ Alien library: ', (self quote: libraryName), ' declarations: \''.
    parser declarations do: [:each | (self isOwn: each file) ifTrue: [self writeDeclaration: each]].
    constants := parser constantsIn: [:file | self isOwn: file].
    text nl.
    constants do: [:name | self writeConstant: name].
    text nextPutAll: '\' ]\n'.
    ^text contents
]

CHeader names: aCollection
[
    | all |
    all := (String new: 32) writeStream.
    aCollection do: [:each | all nextPutAll: each] separatedBy: [all nextPutAll: ', '].
    ^all contents
]

CHeader quote: aString			[ ^'\'', aString, '\'' ]

"The text is inside a birnam string."

CHeader write: aString
[
    aString do: [:c | (c = $' or: [c = $\\]) ifTrue: [text nextPut: $\\].  text nextPut: c]
]

CHeader writeLine: aString		[ self write: aString.  text nextPutAll: ';\n' ]

CHeader writeDeclaration: aDeclaration
[
    aDeclaration kind == #typedef ifTrue: [^self writeType: (parser types at: aDeclaration name)].
    self writeType: aDeclaration type.
    aDeclaration kind == #tag ifTrue: [^aDeclaration name isNil ifTrue: [self writeLine: aDeclaration type definition]].
    self writeLine: (aDeclaration kind == #variable ifTrue: ['extern '] ifFalse: ['']), (aDeclaration type declare: aDeclaration name)
]

CHeader writeType: aType		[ aType writeNamesOn: self ]
CHeader hasWritten: aType		[ ^(written includes: aType) or: [written add: aType.  false] ]

"A type writes the definitions that a declaration with this type needs."

CType writeNamesOn: aHeader		[]
CPointer writeNamesOn: aHeader		[ target writeNamesOn: aHeader ]
CConst writeNamesOn: aHeader		[ type writeNamesOn: aHeader ]
CArray writeNamesOn: aHeader		[ element writeNamesOn: aHeader ]

CFunctionType writeNamesOn: aHeader
[
    result writeNamesOn: aHeader.
    parameters do: [:each | each type writeNamesOn: aHeader]
]

CNamed writeNamesOn: aHeader
[
    (aHeader hasWritten: self) ifTrue: [^self].
    type writeNamesOn: aHeader.
    aHeader writeLine: 'typedef ', (type declare: name)
]

"A structure can contain a pointer to itself, so its name comes first."

CStructure writeNamesOn: aHeader
[
    (aHeader hasWritten: self) ifTrue: [^self].
    fields isNil ifTrue: [^self].
    fields do: [:field | field type writeNamesOn: aHeader].
    tag isNil ifFalse: [aHeader writeLine: self definition]
]

CEnumeration writeNamesOn: aHeader
[
    (aHeader hasWritten: self) ifTrue: [^self].
    (members isNil or: [tag isNil]) ifFalse: [aHeader writeLine: self definition]
]

CHeader writeConstant: name
[
    | value |
    value := parser constantNamed: name.
    value isString ifTrue: [self write: '#define ', name, ' "'.  value do: [:c | self writeCharacter: c].  self write: '"\n'.  ^self].
    self write: '#define ', name, ' ', (value < 0 ifTrue: ['(', value printString, ')'] ifFalse: [value printString]), '\n'
]

CHeader writeCharacter: c
[
    (c = $" or: [c = $\\]) ifTrue: [^self write: '\\', c asString].
    (c >= $  and: [c value < 127]) ifTrue: [^self write: c asString].
    self write: '\\', (c value // 64) printString, (c value // 8 \\ 8) printString, (c value \\ 8) printString
]
