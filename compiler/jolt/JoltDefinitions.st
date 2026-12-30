{ import: JoltCompiler }

{ include <string.h> }

"Definitions for all Jolt code.  In live code, they stand in braces between the methods:

   (define name value)		a word.  If the value is a (lambda ...), the name is a function
   (define name)		the definition comes later
   (form (name parameters...) form)	the name stands for the form, with other parts in place of the parameters
   (method Family selector (self arguments...) forms...)		a method in machine code, without a frame
   (kernel name)		the kernel uses the value of the name: it is a member of the struct bn, see bn.h
   (run form)			evaluate the form now
   (package name)		at the start: the names in these braces belong to a package.  Inside, the package
				is not necessary.  Other code writes package.name

 Code can use a name that the same braces define later.  A second definition of a name changes all code
 that uses it.  Of a birnam name, Jolt code sees the value."

JoltDefinitions : Object ( package )

"The old code of a function can still run, for example on another thread.  So no code goes away."

JoltKept	:= [ OrderedCollection new ]

"An image of all names contains the texts, and evaluates them again when it is loaded.  It does not
 have the values that a program stored in the names later."

JoltTexts	:= [ OrderedCollection new ]

JoltTextsOfImage : Object ( texts )

JoltTextsOfImage new		[ self := super new.  texts := JoltTexts asArray ]
JoltTextsOfImage _loaded	[ texts do: [:text | JoltDefinitions evaluate: text] ]

"The data of the closure for a (method ...).  An image does not write the closure."

JoltMethod : Object ( code )

JoltMethod code: aJoltCode	[ self := self new.  code := aJoltCode ]
JoltMethod isDataOf: aClosure
{
  oop data= ((struct bn_closure *)v_aClosure)->data;
  return bn_boolean(data && bn_vtable(data) == bn_vtable(v_self));
}

JoltDefinitions evaluate: aString
[
    | forms |
    forms := JoltReader readAll: aString.
    self := self new.
    forms do: [:form | self declare: form].
    forms do: [:form | self evaluateForm: form].
    JoltTexts add: aString
]

JoltDefinitions syntaxError: form		[ ^self error: 'Jolt: this is not a definition: ', (JoltCompiler print: form) ]

JoltDefinitions declare: form
[
    (form isArray and: [form size >= 2]) ifFalse: [^self syntaxError: form].
    form first == #package ifTrue: [^package := form second asString].
    (#(kernel run) includes: form first) ifTrue: [^self].
    form first == #define ifTrue: [^self cellFor: form second in: form].
    form size >= 3 ifFalse: [^self syntaxError: form].
    form first == #form   ifTrue: [^self template: form].
    form first == #method ifFalse: [^self syntaxError: form]
]

JoltDefinitions cellFor: name in: form
[
    (name isSymbol and: [form size <= 3 and: [(JoltForms includesKey: name) not]]) ifFalse: [^self syntaxError: form].
    JoltTemplates removeKey: (self fullName: name) ifAbsent: [nil].
    ^JoltNames at: (self fullName: name) ifAbsent: [JoltNames at: (self fullName: name) put: JoltCell new]
]

JoltDefinitions fullName: name	[ ^package isNil ifTrue: [name] ifFalse: [(package, '.', name asString) asSymbol] ]

JoltDefinitions template: form
[
    | head |
    head := form second.
    (form size = 3 and: [head isArray and: [head notEmpty]]) ifFalse: [^self syntaxError: form].
    head do: [:each | each isSymbol ifFalse: [^self syntaxError: form]].
    JoltTemplates at: (self fullName: head first) put: (JoltTemplate name: head first parameters: (head copyFrom: 2) body: form third)
]

JoltDefinitions evaluateForm: form
[
    (form first == #define and: [form size = 3]) ifTrue: [self define: (JoltNames at: (self fullName: form second)) as: form third].
    form first == #method ifTrue: [self method: form].
    form first == #run    ifTrue: [self evaluateOne: form second].
    form first == #kernel ifTrue: [self kernel: form]
]

JoltDefinitions kernel: form
[
    | address cell |
    address := self kernelMember: form second.
    cell := JoltNames at: (self fullName: form second) ifAbsent: [nil].
    (address isNil or: [cell isNil]) ifTrue: [^self syntaxError: form].
    cell link: address
]

{ include <stddef.h> }

JoltDefinitions kernelMember: aSymbol		"its address, or nil"
{
#define MEMBER(NAME)	{ #NAME, offsetof(struct bn_kernel, NAME) }
  static const struct { const char *name;  size_t offset; } members[]=
    {
      MEMBER(bind), MEMBER(bindIn), MEMBER(send0), MEMBER(send1), MEMBER(send2), MEMBER(send3), MEMBER(send4), MEMBER(send5),
      MEMBER(send6), MEMBER(send7), MEMBER(send8), MEMBER(place), MEMBER(flushed), MEMBER(entry), MEMBER(flushEntries),
      MEMBER(lookup), MEMBER(offset), MEMBER(fail), MEMBER(intern), MEMBER(global)
    };
  for (size_t i= 0;  bn_isBytes(v_aSymbol) && i < sizeof(members) / sizeof(*members);  ++i)
    if (!strcmp(members[i].name, bn_name(v_aSymbol))) return bn_integer((int64_t)(intptr_t)((char *)&bn + members[i].offset));
  return bn_nil;
}

JoltDefinitions evaluateOne: form	[ ^(self compile: (Array with: #lambda with: #() with: form)) call ]

"The value can be the only pointer to some memory.  The collector does not look into a number, so the
 code stores the value in the cell."

JoltDefinitions define: cell as: form
[
    (form isArray and: [form notEmpty and: [form first == #lambda]]) ifTrue: [^cell value: (self compile: form) address].
    self evaluateOne: (Array with: #(extern bn_change) with: cell word with: form).
    cell changed
]

JoltDefinitions compile: form		[ ^JoltKept add: (JoltCompiler compileForm: form package: package) ]

"The kernel calls a method with its closure and the receiver, and then the arguments."

JoltDefinitions method: form
[
    | names code |
    (form size >= 5 and: [form second isSymbol and: [form third isSymbol and: [form fourth isArray and: [form fourth notEmpty]]]])
	ifFalse: [^self syntaxError: form].
    names := OrderedCollection new.
    names add: #closure; addAll: form fourth.
    names size > 10 ifTrue: [^self syntaxError: form].
    code := self compile: (OrderedCollection new add: #lambda; add: names asArray; addAll: (form copyFrom: 5); yourself) asArray.
    (self valueNamed: form second) _vtable methodAt: form third put: (self closure: code address arity: names size - 2 data: (JoltMethod code: code))
]

JoltDefinitions valueNamed: aSymbol	{ return bn_import(bn_name(v_aSymbol)); }
JoltDefinitions closure: address arity: anInteger data: aJoltMethod
{
  oop closure= bn_closure0(0, v_aJoltMethod);
  ((struct bn_closure *)closure)->method= (bn_code)(intptr_t)bn_integerValue(v_address);
  ((struct bn_closure *)closure)->arity= (int)bn_integerValue(v_anInteger);
  return closure;
}
