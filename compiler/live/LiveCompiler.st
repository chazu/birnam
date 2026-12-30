{ import: Compiler }
{ import: FlatGenerator }
{ import: FlatTranslator }
{ import: Optimizer }
{ import: JoltDefinitions }
{ import: Smalltalk }

{ include <stdio.h> }
{ include <stdlib.h> }
{ include <string.h> }

"I compile source into the system that runs.  Names, slots and types are those of the live objects,
 so a change that something else made is visible here."

"---- the running system ----"

LiveSystem : Object ()

{ #define TEXT(OBJECT)	((struct bn_selector *)(OBJECT))->elements }

LiveSystem isDefined: name		"a global name"
{ return bn_boolean(bn_isDefined(TEXT(v_name))); }

LiveSystem declare: name		{ return bn_declare(TEXT(v_name)); }	"answers the _assoc"
LiveSystem at: name put: value		{ return bn_define(TEXT(v_name), v_value); }
LiveSystem at: name			{ return bn_import(TEXT(v_name)); }

LiveSystem isProvided: name		{ return bn_boolean(bn_isProvided(TEXT(v_name))); }
LiveSystem hasLibrary: name		{ return bn_boolean(bn_findModule(TEXT(v_name)) != 0); }
LiveSystem require: name		{ return bn_require(TEXT(v_name)); }
LiveSystem load: fileName		{ return bn_load(TEXT(v_fileName)); }	"a library"
LiveSystem provide: name		{ bn_provide(TEXT(v_name)); }
LiveSystem withdraw: name		{ bn_withdraw(TEXT(v_name)); }

"The slots of an object.  An object without slots is not an error here."

LiveSystem slotsOf: anObject		[ ^(self isError: anObject) ifTrue: [#()] ifFalse: [[anObject _slotNames] onError: [:error | ^#()]] ]

LiveSystem parentOf: anObject		"the vtable that the object's vtable delegates to"
{
  return ((struct bn_vtable *)bn_vtable(v_anObject))->delegate;
}

LiveSystem blockFor: aFlat
{
  struct bn_flat *flat= (struct bn_flat *)v_aFlat;
  oop block= bn_block(flat->code, flat->arity, bn_nil, bn_nil, 0, 0);
  ((struct bn_block *)block)->closure.data= v_aFlat;
  return block;
}

LiveSystem isError: anObject		{ return bn_boolean(bn_isError(v_anObject)); }	"also for an object without the messages of Object"
LiveSystem familyNameOf: anObject	{ const char *name= bn_familyName(v_anObject);  return bn_text(name, strlen(name)); }
LiveSystem run: aClosure		{ return bn_call0(v_aClosure, bn_nil); }

"The source text of a method, or nil if it is a C function of the kernel"

LiveSystem sourceOf: selector in: anObject
[
    | code |
    code := self codeOf: selector asSymbol in: anObject.
    ^code == nil ifTrue: [self librarySourceOf: selector asSymbol in: anObject] ifFalse: [code source]
]

LiveSystem librarySourceOf: selector in: anObject
{
  oop closure= bn_lookup(bn_vtable(v_anObject), v_selector);
  const struct bn_function *function= closure == bn_nil || bn_isError(closure) ? 0 : bn_functionFor(((struct bn_closure *)closure)->method);
  return function && function->source ? bn_text(function->source, strlen(function->source)) : bn_nil;
}

LiveSystem codeOf: selector in: anObject	"the FlatCode of a live method, or nil"
{
  oop closure= bn_lookup(bn_vtable(v_anObject), v_selector), data= 0;
  if (closure == bn_nil || bn_isError(closure)) return bn_nil;
  data= ((struct bn_closure *)closure)->data;
  return data && bn_isKindOf(data, bn_vtable(bn_import("_flat"))) ? ((struct bn_flat *)data)->owner : bn_nil;
}

"---- the calls that led to a failure ----"

"When a program gets an _error, the calls that led to it are gone.  So this keeps their names for
 the last _error."

LiveTrace : Object ( last calls )

LiveTrace note: error		[ last := error.  calls := self calls ]
LiveTrace handle: error		[ self note: error.  ^error ]
LiveTrace callsOf: error	[ ^last == error ifTrue: [calls] ifFalse: [''] ]

"The calls from the one that failed to the statements at the top level, without the compiler."

LiveTrace calls
{
  struct bn_frame *frame= bn_context()->frame, *each= 0;
  char *text= 0;
  size_t size= 0;
  oop answer= 0;
  int count= 0;
  FILE *out= open_memstream(&text, &size);
  if (!out) return bn_text(0, 0);
  for (each= frame;  each && strcmp(each->info->name, "handle:");  each= each->caller);
  if (each) for (frame= each;  frame && !strcmp(frame->info->name, "handle:");  frame= frame->caller);
  for (;  frame && count < 40;  frame= frame->caller, ++count)
    {
      if (!strcmp(frame->info->type, "LiveSystem") && !strcmp(frame->info->name, "run:")) break;
      fprintf(out, "  %s:%d %s %s\n", frame->info->file, frame->line, frame->info->type, frame->info->name);
    }
  fclose(out);
  answer= bn_text(text, size);
  free(text);
  return answer;
}

"---- names ----"

LiveEncoder : Encoder ()

"An assignment at the prompt can make a global name."

LiveEncoder findTarget: name at: aPosition
[
    (methodType isNil and: [(scope find: name) isNil and: [compiler makesNames]])
	ifTrue: [LiveSystem declare: name].
    ^super findTarget: name at: aPosition
]

"The names in Jolt code that are variables of the method, or global names.  Jolt has its own
 names, and those are errors later, if they are not defined."

LiveEncoder variablesIn: code at: aPosition
[
    | forms names |
    forms := [JoltReader readAll: code] onError: [:error | ^self error: error message asString at: aPosition].
    names := IdentityDictionary new.
    self findNames: forms in: names at: aPosition.
    ^LiveJoltNames forms: forms names: names level: self level position: aPosition
]

LiveEncoder findNames: form in: names at: aPosition
[
    form isArray ifTrue: [^form do: [:each | self findNames: each in: names at: aPosition]].
    (form isSymbol and: [(names includesKey: form) not and: [(scope find: form asString) notNil or: [LiveSystem isDefined: form asString]]])
	ifTrue: [names at: form put: (self find: form asString at: aPosition)]
]

LiveJoltNames : Object ( forms names level position )

LiveJoltNames forms: anArray names: aDictionary level: anInteger position: aPosition
[
    self := self new.
    forms := anArray.
    names := aDictionary.
    level := anInteger.
    position := aPosition.
]

LiveJoltNames placesIn: gen
[
    | places |
    places := IdentityDictionary new.
    names keysAndValuesDo: [:name :variable |
	variable isSlot ifFalse: [places at: name put: (variable value: gen level: level)]].
    ^LiveJolt forms: forms places: places position: position
]

"---- code ----"

LiveGenerator : FlatGenerator (
    compiler
    actions	"the blocks that change the system or run statements, in order"
)

LiveGenerator for: aCompiler
[
    self := self new.
    compiler := aCompiler.
    actions := OrderedCollection new.
]

LiveGenerator actions			[ ^actions ]
LiveGenerator error: message at: aPosition	[ ^compiler error: message at: aPosition ]
LiveGenerator globalNamed: name		[ ^LiveSystem declare: name ]
LiveGenerator valueOfGlobal: name	[ ^LiveSystem at: name ]

LiveGenerator blockFor: aCode	[ ^LiveSystem blockFor: aCode flat ]

"The functions of the inner blocks exist before the code that makes the blocks."

LiveGenerator closure
[
    functions do: [:each |
	each flat isNil
	    ifTrue:
	       [self finishLiterals: each.
		compiler makesMachineCode ifTrue: [each machineCode: (FlatTranslator translate: each for: compiler) install].
		each finish]].
    ^functions last closure
]

LiveGenerator install: aMethodNode
[
    | closure |
    functions last source: aMethodNode source.
    closure := self closure.
    actions add: [(self valueOfGlobal: aMethodNode typeName) _vtable methodAt: aMethodNode selector asSymbol put: closure]
]

LiveGenerator runExec: tag into: name
[
    | closure |
    closure := self closure.
    actions add: [compiler run: closure into: name]
]

LiveGenerator require: name		[ actions add: [compiler require: name] ]
LiveGenerator include: name		[]	"the names in a C header are for C code"

"The text in braces between the methods has definitions for Jolt."

LiveGenerator extern: text position: aPosition	[ actions add: [compiler define: text at: aPosition] ]

"A new definition of a prototype.  If only slots were added, the prototype and its clones get them."

LiveGenerator makePrototype: aNode	[ actions add: [self definePrototype: aNode] ]

LiveGenerator definePrototype: aNode
[
    | base old added |
    base := self valueOfGlobal: aNode base.
    old := self valueOfGlobal: aNode name.
    added := (aNode ownSlots collect: [:slot | slot asSymbol]) asArray.
    old isNil
	ifFalse:
	   [(self can: old become: added from: base)
		ifTrue:
		   [| names |
		    names := LiveSystem slotsOf: old.
		    added do: [:name | (names includes: name) ifFalse: [old _addSlot: name]].
		    ^self].
	    compiler warn: aNode name, ' is a new prototype.  Objects that exist keep the old one' at: aNode position].
    LiveSystem at: aNode name put: (base _slots: added)
]

LiveGenerator can: old become: added from: base
[
    | inherited |
    (LiveSystem parentOf: old) == base _vtable ifFalse: [^false].
    inherited := LiveSystem slotsOf: base.
    (LiveSystem slotsOf: old) do: [:name | ((added includes: name) or: [inherited includes: name]) ifFalse: [^false]].
    ^true
]

"---- when a function gets machine code ----"

LiveHeat := [ nil ]

"The interpreter runs new functions.  After this number of calls and ends of loops, a function gets
 machine code.  0: each function gets it at once.  nil: never."

LiveSystem machineCodeAfter: anInteger
[
    LiveHeat := anInteger.
    self heat: (anInteger ifNil: [0])
]

{
  /* The compiler can have slow functions of its own, so it does not start a second time.  An error
   * in it has no meaning for the program that runs: the interpreter continues. */

  static bn_code hot(oop flat, size_t position)
  {
    static char isBusy= 0;
    struct bn_context *context= bn_context();
    struct bn_handler *handlers= context->handlers;
    oop answer= 0;
    if (bn_stackLeft() < 1 << 18 || __atomic_test_and_set(&isBusy, __ATOMIC_ACQUIRE)) return 0;
    context->handlers= 0;
    bn_hold();
    answer= bn.send1(bn_intern("_codeAt:"), ((struct bn_flat *)flat)->owner, bn_integer((int64_t)position));
    bn_release();
    context->handlers= handlers;
    __atomic_clear(&isBusy, __ATOMIC_RELEASE);
    return bn_isInteger(answer) ? (bn_code)(intptr_t)bn_integerValue(answer) : 0;
  }
}

LiveSystem heat: anInteger
{
  bn.heat= (uint32_t)bn_integerValue(v_anInteger);
  bn.hot= bn.heat ? hot : 0;
}

[ LiveSystem machineCodeAfter: 1000 ]

"---- the compiler ----"

LiveCompiler : Compiler (
    makesNames		"true if an assignment can make a global name"
    value		"of the last statements"
    failure		"the first _error of the compiler, or nil.  An _error answers itself to isNil, so use == "
)

LiveCompiler withSearchPaths: aCollection
[
    self := super withSearchPaths: aCollection.
    program := OrderedCollection new.
    makesNames := false.
]

LiveCompiler makesMachineCode		[ ^LiveHeat = 0 ]	"at once"
LiveCompiler makesNames			[ ^makesNames ]
LiveCompiler makesNames: aBoolean	[  makesNames := aBoolean ]

LiveCompiler typeAt: name ifAbsent: aBlock
[
    | node |
    (LiveSystem isDefined: name) ifFalse: [^aBlock value].
    node := NameNode withName: name position: nil.
    ^node slots: ((LiveSystem slotsOf: (LiveSystem at: name)) collect: [:slot | slot asString]); yourself
]

NameNode slots: names			[  slots := names ]

LiveCompiler addMethod: aNode		[ self addNode: aNode ]
LiveCompiler addType: aNode		[ self addName: aNode ]
LiveCompiler addDefinition: aNode	[ self addName: aNode ]

"A method can use a name that the file defines later."

LiveCompiler addName: aNode
[
    including ifTrue: [^self].
    LiveSystem declare: aNode name.
    aNode external: false.
    program add: aNode
]

"An imported module runs at once: the source after the import needs its names."

LiveCompiler import: name		[ self require: (name withoutSuffix: '.st') ]
LiveCompiler include: name		[ self import: name ]

LiveCompiler require: name
[
    | loader |
    ((LiveSystem isProvided: name) or: [LiveSystem hasLibrary: name]) ifTrue: [^LiveSystem require: name].
    LiveSystem provide: name.
    loader := LiveCompiler withSearchPaths: searchPaths.
    value := loader load: (self findFile: name).
    value isError ifTrue: [LiveSystem withdraw: name].
    ^value
]

"These answer an _error if the source is not correct, or if its statements answer one.  A program
 can look at the errors of its own calls, so no handler is active while its statements run."

LiveCompiler load: fileName		"compile and run a source file"
[
    self compiling: [self input: fileName].
    ^self run
]

LiveCompiler compiling: aBlock		"stop at the first error"
[
    failure == nil ifFalse: [^self].
    aBlock onError: [:error | self fail: error.  ^self]
]

LiveCompiler fail: error
[
    LiveTrace note: error.
    failure := error.
    ^nil
]

LiveCompiler run
[
    | nodes |
    nodes := program.
    program := OrderedCollection new.
    value := nil.
    nodes do: [:node |
	| gen |
	gen := LiveGenerator for: self.
	self compiling:
	   [node encode: (LiveEncoder for: self).
	    node genDeclaration: gen.
	    node genImplementation: gen.
	    node genInitialisation: gen].
	failure == nil
	    ifTrue:
	       [gen actions do: [:action |
		    | answer |
		    answer := action value.
		    (LiveSystem isError: answer) ifTrue: [^answer]]]].
    ^failure == nil ifTrue: [value] ifFalse: [failure]
]

"The statements run, and their value can get a global name."

LiveCompiler run: aClosure into: name
[
    value := LiveSystem run: aClosure.
    (LiveSystem isError: value) ifTrue: [^value].
    name notNil ifTrue: [LiveSystem at: name put: value].
    ^value
]

LiveCompiler value		[ ^value ]
LiveCompiler value: anObject	[ ^value := anObject ]

LiveCompiler define: text at: aPosition
[
    self compiling: [[JoltDefinitions evaluate: text] onError: [:error | ^self error: error message asString at: aPosition]].
    ^failure == nil ifFalse: [failure]
]

"The text of one declaration, or of statements."

LiveCompiler declare: aString named: aName
[
    self compiling: [self parse: aString named: aName with: [parser parse]].
    ^self run
]

LiveCompiler evaluate: aString named: aName
[
    self compiling: [self parse: '[', aString, '\n]' named: aName with: [parser parseExec]].
    ^self run
]

LiveCompiler parse: aString named: aName with: aBlock
[
    | node |
    parser := Parser on: (ScannerContext on: aString named: aName) notifying: self.
    node := aBlock value.
    parser atEndOfSource ifFalse: [^parser error: 'syntax error'].
    parser := nil.
    node notNil ifTrue: [node addTo: self]
]

Parser atEndOfSource		[ ^type isNil ]

"---- library methods for the optimizer ----"

"I compile the source of a method that exists, and change nothing.  If I cannot do it, that has no
 meaning for the program that runs."

LibraryCompiler : LiveCompiler ()

LibraryCompiler fail: error			[ failure := error.  ^nil ]
LibraryCompiler warn: message at: aPosition	[]
LibraryCompiler makesMachineCode		[ ^false ]

"In a library, the code in braces is C code."

LibraryEncoder : LiveEncoder ()

LibraryEncoder variablesIn: code at: aPosition	[ ^self error: 'this method has C code' at: aPosition ]

LibraryGenerator : LiveGenerator ( made )

LibraryGenerator code				[ ^made ]
LibraryGenerator install: aMethodNode
[
    functions do: [:each | each beLibrary].
    made := functions last.
    made source: aMethodNode source.
    self closure
]

LibraryCompiler codeFor: aString file: fileName line: n		"a FlatCode or nil"
[
    | gen |
    gen := LibraryGenerator for: self.
    self compiling:
       [parser := Parser on: ((ScannerContext on: aString named: fileName) line: n; yourself) notifying: self.
	parser parse addTo: self.
	program do: [:node |
	    node encode: (LibraryEncoder for: self).
	    node genDeclaration: gen.
	    node genImplementation: gen.
	    node genInitialisation: gen]].
    ^failure == nil ifTrue: [gen code]
]

[ OptLibrary := FlatLibrary compiler: [:source :file :line | (LibraryCompiler withSearchPaths: #()) codeFor: source file: file line: line] ]
