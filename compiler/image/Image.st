{ import: FlatToC }
{ import: LiveCompiler }
{ import: StringIO }

{ include <stdio.h> }
{ include <stdlib.h> }
{ include <string.h> }
{ include <unistd.h> }

"An image: objects of the running system in a shared library.

   Image save: 'mine'				all that the libraries do not have
   (Image of: #('Point' 'Line')) save: 'shapes'	two prototypes, and the objects in them
   (Image new start: [Game run]) save: 'game'	birnam game runs the block

 The library mine.so is a module: { import: mine }, birnam live -i mine.so, or birnam mine.

 I follow the references from the objects with a global name.  Each object writes its own payload:
 it gets _writeOn: with me as the argument, and sends me one message for each word.  A family that
 has something in its payload that is not valid in another process must have its own _writeOn:.
   _forImage		the object that the image gets in place of the receiver
   _loaded		sent after the load, if the object asked for that with atLoad:

 An object with a global name, its family and its layout can exist already where the image is
 loaded.  Then the existing object gets the new contents, and keeps its identity.  The kernel does
 that: see kernel/image.c.  An image of some names refers to all other names, and does not change
 them."

Image : Object (
    names	"the selected global names, or nil for all"
    methods	"for each vtable of which only some methods are selected: these selectors"
    start	"a block, or nil"
    entries	"ImageTable from an object to its ImageEntry"
    copies	"the ImageEntries with contents, in the order of the data"
    targets	"the ImageEntries with paths"
    isCertain	"the current name comes from a library, which the image needs"
    current	"the ImageEntry of the object that writes itself"
    data dataSize constants	"the bytes that payloads point to"
    loaded	"the objects that get _loaded"
    out
)

"These names belong to one process.  An image never has their values."

ImageSkips := [ (Set new) add: '_arguments'; add: 'LiveHeat'; add: 'FlatLeave'; add: 'LiveTrace'; add: 'CCallbacks'; add: 'Processes';
	add: 'JoltNames'; add: 'JoltTemplates'; add: 'JoltKept'; add: 'JoltTexts'; yourself ]

Image initialize
[
    super initialize.
    methods := ImageTable new.
]

Image of: aCollection		[ self := self new.  names := Set new.  aCollection do: [:name | self add: name] ]
Image isComplete		[ ^names isNil ]
Image start: aBlock		[ start := aBlock ]

Image add: aName
[
    (LiveSystem isDefined: aName asString) ifFalse: [^self error: 'no value has the name ', aName asString].
    names isNil ifTrue: [names := Set new].
    names add: aName asString
]

"One method of a family that is not selected"

Image add: aName method: aSelector
[
    | vtable |
    names isNil ifTrue: [names := Set new].
    vtable := (LiveSystem at: aName asString) _vtable.
    (methods at: vtable ifAbsent: [methods at: vtable put: IdentitySet new]) add: aSelector asSymbol
]

"---- the kernel ----"

{
  #define TEXT(OBJECT)	((struct bn_selector *)(OBJECT))->elements
  static oop textOf(const char *text)	{ return bn_text(text, strlen(text)); }
}

Image globals			{ return bn_names(); }
Image kernelNames		{ return bn_integer((int64_t)bn_kernelNames()); }
Image libraries			{ return bn_modules(1); }
Image sources			{ return bn_modules(0); }
Image originOf: anAssoc		{ oop origin= ((struct bn_assoc *)v_anAssoc)->origin;  return origin ? origin : bn_nil; }
Image isDeclaration: anAssoc	{ return bn_boolean(((struct bn_assoc *)v_anAssoc)->origin == bn_nil); }	"a library uses the name, and gave it no value"
Image valueOf: anAssoc		{ return ((struct bn_assoc *)v_anAssoc)->value; }
Image nameOf: anAssoc		{ return textOf(bn_name(((struct bn_assoc *)v_anAssoc)->key)); }
Image vtableOf: anObject	{ return bn_vtable(v_anObject); }
Image layoutOf: anObject	{ oop layout= bn_layout(v_anObject);  return layout ? layout : bn_nil; }
Image shapeOf: anObject		{ return textOf(bn_shape(v_anObject)); }

Image pathOfShared: anObject	"for a selector, a small integer or a character that is always the same object, or else nil"
{
  char text[32];
  if (bn_isKindOf(v_anObject, bn_vtable(bn_intern(""))))
    {
      size_t size= strlen(bn_name(v_anObject));
      char *path= bn_bytes(size + 2);
      *path= 'S';
      memcpy(path + 1, bn_name(v_anObject), size);
      return textOf(path);
    }
  if (bn_isInteger(v_anObject) && bn_integer(bn_integerValue(v_anObject)) == v_anObject)
    snprintf(text, sizeof(text), "I%lld", (long long)bn_integerValue(v_anObject));
  else if (bn_isCharacter(v_anObject) && bn_character(bn_characterValue(v_anObject)) == v_anObject)
    snprintf(text, sizeof(text), "H%lld", (long long)bn_characterValue(v_anObject));
  else
    return bn_nil;
  return textOf(text);
}

Image literalsOf: aFlat		{ return ((struct bn_flat *)v_aFlat)->literals; }
Image ownerOf: aFlat		{ return ((struct bn_flat *)v_aFlat)->owner; }
Image interpreterFor: aFlat	{ return textOf(bn_functionName(bn_interpreter(((struct bn_flat *)v_aFlat)->arity), 0)); }
Image header			{ return textOf(bn_header); }

"---- the objects with a name ----"

Image findNames
[
    | kernelNames |
    kernelNames := self kernelNames.
    self globals doWithIndex: [:assoc :index | self findName: assoc isKernel: index <= kernelNames]
]

Image isSelected: name	[ ^names isNil ifTrue: [(ImageSkips includes: name) not] ifFalse: [names includes: name] ]

"If a program gave a new value to a name of a library, the new value is a different object from the
 one with this name in the library."

Image findName: assoc isKernel: isKernel
[
    | name value origin selected isLibrary canUpdate shape vtable layout |
    name := self nameOf: assoc.
    value := self valueOf: assoc.
    isCertain := false.
    value == nil ifTrue:
       [name = 'nil' ifFalse: [^self path: 'A', name to: assoc copy: ((self isSelected: name) and: [(self isDeclaration: assoc) not])].
	self path: 'Vnil\t-' to: nil copy: false;  path: 'Anil' to: assoc copy: false].
    origin := self originOf: assoc.
    selected := self isSelected: name.
    isLibrary := origin == value and: [value == nil or: [origin ~~ nil]].
    isCertain := isLibrary.
    layout := self layoutOf: value.
    canUpdate := layout ~~ nil.			"only objects with slots get new contents"
    value == nil ifFalse:
       [(selected and: [(isLibrary and: [isKernel or: [canUpdate]]) not])
	    ifTrue:  [self path: 'A', name to: assoc copy: true]
	    ifFalse: [self path: 'R', name to: assoc copy: false]].
    (origin == nil or: [isLibrary]) ifFalse: [^self].
    shape := name, '\t', (self shapeOf: value).
    (canUpdate or: [isKernel]) ifTrue: [self path: 'V', shape to: value copy: (selected and: [canUpdate])].
    vtable := self vtableOf: value.
    self pathOfVtable: 'T', shape to: vtable copy: selected isKernel: isKernel.
    self pathOfVtable: 'M', shape to: (self vtableOf: vtable) copy: (selected and: [isKernel]) isKernel: isKernel.
    canUpdate
	ifTrue:
	   [self path: 'L', shape to: layout copy: selected.
	    self pathOfVtable: 'Y', shape to: (self vtableOf: layout) copy: (selected and: [isKernel]) isKernel: isKernel]
]

Image path: text to: object copy: isCopied
[
    | entry |
    entry := entries at: object ifAbsent: [entries at: object put: (targets add: (ImageEntry for: object))].
    entry addPath: text copy: isCopied.
    isCertain ifTrue: [entry beCertain].
    ^entry
]

"If a clone has a name of its own, that name does not select the family."

Image pathOfVtable: text to: vtable copy: isCopied isKernel: isKernel
[
    | entry |
    entry := entries at: vtable ifAbsent: [nil].
    (entry notNil and: [entry isOfKernel not]) ifTrue: [isCopied := false].
    entry := self path: text to: vtable copy: isCopied.
    isKernel ifTrue: [entry beOfKernel]
]

Image selectMethods
[
    methods keysAndValuesDo: [:vtable :selectors |
	(entries at: vtable) isCopied ifFalse: [(entries at: vtable) copyOnly: selectors]]
]

"---- the messages from _writeOn: ----"

Image object: anObject		[ current add: (self entryFor: anObject _forImage) ]
Image integer: anInteger	[ current add: anInteger ]

Image bytes: aByteArray			"a pointer to a copy of these bytes"
[
    current add: (ImageBytes at: dataSize).
    self addData: aByteArray
]

Image constant: aByteArray		"the same, but no program can change them"
[
    | text |
    text := aByteArray asString.
    current add: (constants at: text ifAbsent: [| place | place := ImageBytes at: dataSize.  self addData: aByteArray.  constants at: text put: place])
]

Image addData: aByteArray
[
    data add: aByteArray.
    dataSize := dataSize + (aByteArray size + 7 // 8 * 8)
]

Image pointerInto: anObject offset: bytes	"a pointer into the bytes of another object"
[
    current add: (ImagePointer into: (self entryFor: anObject) offset: bytes)
]

Image function: name module: moduleName		"a C function of a library"
[
    current add: (self functionEntry: 'C', moduleName, '\t', name)
]

Image functionEntry: path
[
    ^constants at: path ifAbsent:
       [| entry |
	entry := ImageEntry for: nil.
	entry beUsed; addPath: path copy: false.
	targets add: entry.
	constants at: path put: entry]
]

Image codeOf: aFlat
[
    | code |
    code := self ownerOf: aFlat.
    (code _vtable == FlatCode _vtable and: [FlatToC canTranslate: code])
	ifTrue:  [current add: (ImageCode of: (self entryFor: aFlat))]
	ifFalse: [self function: (self interpreterFor: aFlat) module: 'kernel']
]

Image isNamed: anObject		[ ^(entries at: anObject) isTarget ]

"Does the image have the method for this selector?  nil means the complete family."

Image includes: aSelector of: aVtable
[
    | only |
    only := (entries at: aVtable) only.
    ^only isNil or: [aSelector notNil and: [only includes: aSelector]]
]

"A method in machine code comes from the texts of JoltDefinitions."

Image includesMethod: aClosure
[
    (JoltMethod isDataOf: aClosure) ifFalse: [^true].
    ^self isComplete ifTrue: [false] ifFalse: [self error: 'only an image of all names can have the definitions for Jolt']
]

Image atLoad: anObject		[ loaded add: anObject ]

"---- the graph ----"

Image entryFor: anObject		[ ^(self findEntryFor: anObject) beUsed ]

Image findEntryFor: anObject
[
    ^entries at: anObject ifAbsent:
       [| entry path |
	entry := ImageEntry for: anObject.
	path := self pathOfShared: anObject.
	path == nil
	    ifTrue:  [entry from: current.  copies add: entry]
	    ifFalse: [entry addPath: path copy: false.  targets add: entry].
	entries at: anObject put: entry]
]

Image follow
[
    | index |
    entries := ImageTable new.
    copies := OrderedCollection new.
    targets := OrderedCollection new.
    data := OrderedCollection new.
    dataSize := 0.
    constants := Dictionary new.
    loaded := OrderedCollection new.
    (self isComplete and: [JoltTexts notEmpty]) ifTrue: [self atLoad: JoltTextsOfImage new].
    self findNames; selectMethods.
    self addCopiesWithSlots: true; addCopiesWithSlots: false.
    index := self followFrom: 1.
    loaded := self entryFor: loaded asArray.
    start := self entryFor: (start isNil ifTrue: [#()] ifFalse: [Array with: start]).
    self followFrom: index; dropTargets
]

"The image needs only the names that something in it refers to."

Image dropTargets
[
    | all |
    all := targets.
    targets := OrderedCollection new.
    all do: [:entry | (entry isUsed or: [entry isCopied]) ifTrue: [targets add: entry]]
]

"An object can change its family when it writes itself, so the objects with slots are first."

Image addCopiesWithSlots: hasSlots
[
    targets do: [:entry |
	(entry isCopied and: [((self layoutOf: entry object) == nil) ~= hasSlots]) ifTrue: [copies add: entry]]
]

Image followFrom: index			"answers the next index"
[
    [index <= copies size]
	whileTrue:
	   [| answer |
	    current := copies at: index.
	    current add: (self entryFor: (self vtableOf: current object)).
	    answer := current object _writeOn: self.
	    (LiveSystem isError: answer) ifTrue: [^self cannotSave: answer].
	    index := index + 1].
    ^index
]

Image cannotSave: error
[
    ^self error: 'cannot save this object: ', error message asString, ': ', current description
]

"---- the C files ----"

"A path or a name without the suffix.  The functions and the data are in two files.  They refer to
 each other so often that the optimizer of a C compiler needs a long time for both in one file."

Image save: path
[
    | functions words library answer |
    self isImagePrototype ifTrue: [^self new save: path].
    self follow; place.
    functions := path, '.functions.c'.
    words := path, '.words.c'.
    library := path, '.new.so'.
    answer := self functionSource writeToFileNamed: functions.
    answer isError ifTrue: [^answer].
    answer := self wordSource writeToFileNamed: words.
    answer isError ifTrue: [^answer].
    (self system: 'cc -std=gnu11 -O1 -w ', self options, ' -o ''', library, ''' ''', functions, ''' ''', words, '''') = 0
	ifFalse: [^self error: 'the C compiler cannot compile ', functions, ' and ', words].
    self remove: functions; remove: words; rename: library to: path, '.so'
]

Image isImagePrototype		[ ^methods isNil ]
Image system: command		{ fflush(stdout);  return bn_integer(system(TEXT(v_command))); }
Image remove: path		{ remove(TEXT(v_path)); }

"A process can have the old library in memory, so the new one must be a new file."

Image rename: old to: new
{
  if (rename(TEXT(v_old), TEXT(v_new))) return bn_fail("error", "cannot write the library of the image", bn_nil, v_new);
}

Image options
{
  #if defined(__APPLE__) && defined(__x86_64__)
    return textOf("-arch x86_64 -bundle -undefined dynamic_lookup");
  #elif defined(__APPLE__)
    return textOf("-bundle -undefined dynamic_lookup");
  #else
    return textOf("-shared -fPIC");
  #endif
}

Image place			"each object gets its place in the data"
[
    | position |
    position := 1.
    copies do: [:entry | position := entry place: position].
    targets doWithIndex: [:entry :index | entry number: index - 1].
]

Image startSource
[
    out := (String new: 1000000) writeStream.
    out nextPutAll: self header.
    out nextPutAll: '
#pragma GCC visibility push(hidden)
extern union bn_word w[];
extern oop s_slotAt_, s_slotAt_put_;
'
]

Image functionSource
[
    self startSource; writeFunctions.
    ^out contents
]

Image wordSource
[
    self startSource.
    out nextPutAll: 'oop s_slotAt_, s_slotAt_put_;\n'.
    copies do: [:entry |
	entry functionName isNil ifFalse: [out nextPutAll: 'oop '; nextPutAll: entry functionName; nextPutAll: '();\n']].
    self writeData; writeWords; writeTables.
    ^out contents
]

Image writeFunctions
[
    copies do: [:entry |
	entry functionName isNil
	    ifFalse:
	       [| flat |
		flat := entry object.
		FlatToC write: (self ownerOf: flat) named: entry functionName
		    literals: '((struct bn_vector *)(w + ', (entries at: (self literalsOf: flat)) word printString, '))->elements'
		    flat: '((struct bn_flat *)(w + ', entry word printString, '))'
		    on: out]]
]

Image writeData
[
    out nextPutAll: '\nstatic union bn_word b[]=\n{\n'.
    data do: [:bytes | self writeBytes: bytes].
    out nextPutAll: '  { 0 }\n};\n'
]

Image writeBytes: aByteArray		"as words"
[
    { struct bn_selector *bytes= (struct bn_selector *)v_aByteArray;
      char *text= malloc(bytes->size * 4 + 96), *end= text;
      oop answer= 0;
      for (size_t i= 0;  i < bytes->size;  i += 8)
	{
	  uint64_t word= 0;
	  memcpy(&word, bytes->elements + i, bytes->size - i < 8 ? bytes->size - i : 8);
	  end += snprintf(end, 32, "{%#llx},", (unsigned long long)word);
	}
      *end++= '\n';
      answer= bn_text(text, (size_t)(end - text));
      free(text);
      v_aByteArray= answer;
    }.
    out nextPutAll: aByteArray
]

Image writeWords
[
    out nextPutAll: '\nunion bn_word w[]=\n{\n{ 0 },\n'.
    copies do: [:entry |
	entry fields do: [:field | field writeOn: out].
	out nl].
    out nextPutAll: '};\n'
]

Image writeTables
[
    | fixups main |
    main := (Smalltalk argumentVector at: 1) asString.
    out nextPutAll: '\nstatic const struct bn_target targets[]=\n{\n'.
    targets do: [:entry | entry writeTargetOn: out].
    out nextPutAll: '  { 0, 0 }\n};\n\nstatic const struct bn_fixup fixups[]=\n{\n'.
    fixups := 0.
    copies do: [:entry |
	entry fields doWithIndex: [:field :index |
	    field isTarget
		ifTrue:
		   [fixups := fixups + 1.
		    out nextPutAll: '{'; print: entry word + index - 2; nextPut: $,; print: field number; nextPutAll: '},'.
		    fixups \\ 12 = 0 ifTrue: [out nl]]]].
    out nextPutAll: '  { 0, 0 }\n};\n'.
    self writeNames: (self librariesWithout: main) as: 'modules'; writeNames: self sources as: 'contents'.
    out nextPutAll: '
static const struct bn_image image=
{
  bn_imageVersion, w, modules, contents, targets, '; print: targets size; nextPutAll: ', fixups, '; print: fixups; nextPutAll: ', ';
	print: loaded word; nextPutAll: ', '; print: start word; nextPutAll: '
};

__attribute__((visibility("default"))) oop bn_module(void)
{
  s_slotAt_= bn_intern("_slotAt:");
  s_slotAt_put_= bn_intern("_slotAt:put:");
  return bn_loadImage(&image);
}
'
]

Image librariesWithout: aName
[
    | all |
    all := OrderedCollection new.
    self libraries do: [:name | name asString = aName ifFalse: [all add: name]].
    ^all
]

Image writeNames: aCollection as: name
[
    out nextPutAll: '\nstatic const char *const '; nextPutAll: name; nextPutAll: '[]= { '.
    aCollection do: [:each | out nextPutAll: each asString printCString; nextPutAll: ', '].
    out nextPutAll: '0 };\n'
]

String printCString
[
    | out |
    out := (String new: self size + 8) writeStream.
    out nextPut: $".
    self do: [:char |
	((char between: $  and: $~) and: [('"\\?' includes: char) not])
	    ifTrue:  [out nextPut: char]
	    ifFalse: [out nextPut: $\\.  char printOctalOn: out]].
    ^out nextPut: $"; contents
]

"---- the words ----"

Object isTarget			[ ^false ]
SmallInteger writeOn: aStream	[ aStream nextPutAll: self asUnsignedText ]

SmallInteger asUnsignedText
{
  char text[40];
  snprintf(text, sizeof(text), "{%#llx},", (unsigned long long)bn_integerValue(v_self));
  return textOf(text);
}


"A table with an address as the key.  It sends no messages to its keys, because some objects of the
 kernel understand only a few."

ImageTable : Object ( keys values size )

ImageTable initialize
[
    keys := self vector: 1024.
    values := self vector: 1024.
    size := 0
]

{
  static struct bn_vector *asVector(oop object)	{ return (struct bn_vector *)object; }

  static size_t placeOf(oop keys, oop key)	/* the place of the key, or a free place, which contains 0 */
  {
    size_t mask= asVector(keys)->size - 1, i= bn_hash(key, key, 32) & mask;
    while (asVector(keys)->elements[i] && asVector(keys)->elements[i] != key) i= (i + 1) & mask;
    return i;
  }
}

ImageTable vector: count	"with the word 0 as each element"
{
  oop vector= bn_vector((size_t)bn_integerValue(v_count), 0);
  memset(asVector(vector)->elements, 0, asVector(vector)->size * sizeof(oop));
  return vector;
}

ImageTable at: key		[ ^self at: key ifAbsent: [self error: 'the table does not have this object'] ]

ImageTable at: key ifAbsent: aBlock
[
    | answer |
    answer := self find: key in: keys values: values.
    ^answer == nil ifTrue: [aBlock value] ifFalse: [answer]
]

ImageTable find: key in: keyVector values: valueVector
{
  size_t i= placeOf(v_keyVector, v_key);
  return asVector(v_keyVector)->elements[i] ? asVector(v_valueVector)->elements[i] : bn_nil;
}

ImageTable at: key put: value
[
    size * 2 > keys size ifTrue: [self grow].
    (self store: key value: value in: keys values: values) == true ifTrue: [size := size + 1].
    ^value
]

ImageTable store: key value: value in: keyVector values: valueVector	"answers true if the key is new"
{
  size_t i= placeOf(v_keyVector, v_key);
  int isNew= !asVector(v_keyVector)->elements[i];
  asVector(v_keyVector)->elements[i]= v_key;
  asVector(v_valueVector)->elements[i]= v_value;
  return bn_boolean(isNew);
}

ImageTable grow
[
    | oldKeys oldValues |
    oldKeys := keys.
    oldValues := values.
    keys := self vector: oldKeys size * 2.
    values := self vector: oldKeys size * 2.
    self move: oldKeys values: oldValues to: keys values: values
]

ImageTable move: oldKeys values: oldValues to: newKeys values: newValues
{
  for (size_t i= 0;  i < asVector(v_oldKeys)->size;  ++i)
    if (asVector(v_oldKeys)->elements[i])
      {
	size_t to= placeOf(v_newKeys, asVector(v_oldKeys)->elements[i]);
	asVector(v_newKeys)->elements[to]= asVector(v_oldKeys)->elements[i];
	asVector(v_newValues)->elements[to]= asVector(v_oldValues)->elements[i];
      }
}

ImageTable keysAndValuesDo: aBlock
[
    1 to: keys size do: [:index |
	| value |
	value := self pairAt: index in: keys values: values.
	value == nil ifFalse: [aBlock value: value first value: value second]]
]

ImageTable pairAt: index in: keyVector values: valueVector
{
  size_t i= (size_t)bn_integerValue(v_index) - 1;
  if (!asVector(v_keyVector)->elements[i]) return bn_nil;
  return bn_vector(2, (oop[]){ asVector(v_keyVector)->elements[i], asVector(v_valueVector)->elements[i] });
}


"An object in the image, or one that must exist when the image is loaded."

ImageEntry : Object (
    object
    paths		"the ways to an object that exists already.  See kernel/bn.h"
    isCopied		"the image has the contents"
    only		"for a vtable: nil, or the selectors of the methods in the image"
    isOfKernel
    isCertain		"one of the paths leads to an object of a library, so others are not necessary"
    isUsed		"something in the image refers to it"
    from		"the ImageEntry that led to this one"
    fields		"the words: the vtable, and then the payload"
    word		"the place of the payload in the data"
    number		"of the target"
    functionName	"for a _flat: the C function"
)

ImageEntry for: anObject
[
    self := self new.
    object := anObject.
    fields := OrderedCollection new.
    isCopied := isOfKernel := isCertain := isUsed := false.
]

ImageEntry object		[ ^object ]
ImageEntry fields		[ ^fields ]
ImageEntry add: aField		[ fields add: aField ]
ImageEntry from: anEntry	[ from := anEntry ]
ImageEntry isCopied		[ ^isCopied ]
ImageEntry isTarget		[ ^paths notNil ]
ImageEntry isOfKernel		[ ^isOfKernel ]
ImageEntry beCertain		[ isCertain := true ]
ImageEntry isUsed		[ ^isUsed ]
ImageEntry beUsed		[ isUsed := true ]
ImageEntry beOfKernel		[ isOfKernel := true ]
ImageEntry only			[ ^only ]
ImageEntry copyOnly: selectors	[ isCopied := true.  only := selectors ]
ImageEntry word			[ ^word ]
ImageEntry number		[ ^number ]
ImageEntry number: anInteger	[ number := anInteger ]
ImageEntry functionName		[ ^functionName ]
ImageEntry nameFunction		[ functionName := 'f_', word printString.  ^functionName ]

ImageEntry addPath: text copy: aBoolean
[
    isCertain ifFalse: [paths := paths isNil ifTrue: [text] ifFalse: [paths, '\n', text]].
    aBoolean ifTrue: [isCopied := true]
]

"Answers the next free position.  The word before the payload is the vtable."

ImageEntry place: position
[
    word := position + 1.
    fields do: [:field | field isCode ifTrue: [field entry == self ifTrue: [self nameFunction]]].
    ^position + fields size
]

ImageEntry dataPlace		"the first pointer to bytes, or nil"
[
    fields do: [:field | field isBytes ifTrue: [^field place]].
    ^nil
]

ImageEntry writeOn: aStream
[
    paths isNil
	ifTrue:  [aStream nextPutAll: '{.p=w+'; print: word; nextPutAll: '},']
	ifFalse: [aStream nextPutAll: '{0},']
]

ImageEntry writeTargetOn: aStream
[
    aStream nextPutAll: '  { '; nextPutAll: paths printCString; nextPutAll: ', '; print: (isCopied ifTrue: [word] ifFalse: [0]); nextPutAll: ' },\n'
]

"For an error: the way to this object from an object with a name"

ImageEntry description
[
    | text entry |
    text := LiveSystem familyNameOf: object.
    entry := from.
    [entry notNil]
	whileTrue:
	   [text := text, ' in ', entry shortName.
	    entry := entry from].
    ^text
]

ImageEntry from			[ ^paths isNil ifTrue: [from] ]

ImageEntry shortName
[
    paths isNil ifTrue: [^self nameOfKey: object].
    ^((paths copyFrom: 2 to: paths size) tokenized: '\t\n') first
]

ImageEntry nameOfKey: anObject		"the name of a method, or else of a family"
{
  if (bn_vtable(v_anObject) == bn_vtable(bn_import("_assoc")))
    {
      oop key= ((struct bn_assoc *)v_anObject)->key;
      if (bn_isKindOf(key, bn_vtable(bn_intern("")))) return key;
    }
  return textOf(bn_familyName(v_anObject));
}

Object isCode			[ ^false ]
Object isBytes			[ ^false ]


"A pointer to bytes in the data of the image"

ImageBytes : Object ( place )

ImageBytes at: anInteger	[ self := self new.  place := anInteger ]
ImageBytes place		[ ^place ]
ImageBytes isBytes		[ ^true ]
ImageBytes writeOn: aStream	[ aStream nextPutAll: '{.p=b+'; print: place // 8; nextPutAll: '},' ]


ImagePointer : Object ( entry offset )

ImagePointer into: anEntry offset: anInteger	[ self := self new.  entry := anEntry.  offset := anInteger ]

ImagePointer writeOn: aStream
[
    | place |
    place := entry dataPlace.
    place isNil ifTrue: [^aStream nextPutAll: '{0},'].
    aStream nextPutAll: '{.p=(char *)b+'; print: place + offset; nextPutAll: '},'
]


"The C function for a _flat"

ImageCode : Object ( entry )

ImageCode of: anEntry		[ self := self new.  entry := anEntry ]
ImageCode entry			[ ^entry ]
ImageCode isCode		[ ^true ]
ImageCode writeOn: aStream	[ aStream nextPutAll: '{.code=(bn_code)'; nextPutAll: entry functionName; nextPutAll: '},' ]
