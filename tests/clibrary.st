{ import: Alien }

"A test of C libraries.  tests/alien/library.c is the library."

Test : Object ()

Test check: name is: aBoolean	[ aBoolean == true ifFalse: [('FAIL: ', name) putln] ]
Test show: anObject		[ anObject println ]

Lib := [ Alien library: 'build/alien/library' declarations: '
  typedef enum { RED, GREEN = 5, BLUE, LAST = BLUE * 2 } color;
  typedef struct { double x, y; } point;
  struct item { struct item *next; const char *name; color color; unsigned ready : 1, level : 5; signed int delta : 6;
		union { int whole; unsigned char bytes[4]; }; point corners[2]; int (*measure)(const struct item *item, int factor); };
  struct packed { char tag; int value; short tail; } __attribute__((packed));
  struct opened { char tag; int value __attribute__((aligned(8))); char end; };
  struct unknown;
  extern int library_count;
  #define VERSION 7
  #define MASK (~0u)
  #define LOW ((unsigned char)~0 >> 4)
  #define TEXT "a" "b"
  point add(point a, point b);
  struct item *make_item(const char *name, struct item *next);
  void free_items(struct item *item);
  int sum_items(const struct item *item, int (*visit)(struct item *item, void *data), void *data);
  int measure_item(struct item *item, int factor);
  int sum(int count, ...);
  double mean(int count, ...);
  unsigned long largest(void);
  _Bool flip(_Bool value);
  int fail(int error);
  int many(int a, int b, int c, int d, int e, int f, int g, int h, int i, int j);
  void fill(char *place, unsigned long size, char with);
  __int128 too_long(__int128 x);
  void sizes(unsigned long *sizes);
  int packed_value(const struct packed *p);
  char *echo(char *text);
  int not_there(void);
  void use(struct unknown x);
' ]

"---- constants, variables, numbers ----"

[
    (Array with: Lib RED with: Lib GREEN with: Lib BLUE with: Lib LAST) println.
    (Array with: Lib VERSION with: Lib MASK with: Lib LOW with: Lib TEXT) println.
    Lib library_count value println.
    Lib library_count value: 100.
    (Lib many: 1 : 2 : 3 : 4 : 5 : 6 : 7 : 8 : 9 : 10) println.
    (Lib sum: 4 : 1 : 2 : 3 : -10) println.
    (Lib mean: 3 : 1.5 : 2.5 : 5.0) println.
    Lib largest println.
    (Array with: (Lib flip: true) with: (Lib flip: false) with: (Lib flip: 7) with: (Lib flip: nil)) println.
    (Lib fail: 13) print.  ' ' put.  Lib errno println.
]

"---- structures ----"

[
    | a b item sizes types |
    a := Lib point new x: 1; y: 2.5; yourself.
    b := Lib point new x: 10; y: 20; yourself.
    b := Lib add: a : b.
    (Array with: b x with: b y with: a x) println.
    item := Lib make_item: 'second' : nil.
    item := Lib make_item: 'the first' : item.
    (Array with: item name with: item next name with: item next next) println.
    (Array with: item color with: item ready with: item level with: item delta) println.
    item level: 9; delta: -32; ready: 0.
    (Array with: item color with: item ready with: item level with: item delta) println.
    (Array with: item whole with: (item bytes at: 1) with: (item bytes at: 4) with: (item corners at: 2) y) println.
    item bytes at: 1 put: 255.
    item whole println.
    (item corners at: 1) x: 8.
    item corners x println.
    (Lib measure_item: item : 3) println.
    item measure: [:it :factor | it name size + (factor * 100)].
    (Lib measure_item: item : 3) println.
    (item measure asFunction value: item value: 4) println.
    (Lib sum_items: item : [:it :data | data isNil ifTrue: [it name size] ifFalse: [0]] : nil) println.
    Lib library_count value println.
    Lib free_items: item.
    sizes := (Lib typeNamed: 'unsigned long') new: 8.
    Lib sizes: sizes.
    1 to: 8 do: [:i | (sizes at: i) print.  ' ' put].  '' putln.
    types := #('struct item' 'struct packed' 'struct opened') collect: [:name | (Lib typeNamed: name) size].
    types println.
    item := (Lib typeNamed: 'struct packed') new tag: $a; value: -77; tail: 3; yourself.
    (Lib packed_value: item) println.
    (item printString endsWith: ' (tag: 97 value: -77 tail: 3)') println.
]

"---- text and memory ----"

[
    | memory |
    memory := (Lib typeNamed: 'char') new: 10.
    Lib fill: memory : 9 : $z.
    memory asString println.
    memory put: 'abc'.
    (memory + 1) asString println.
    ((memory + 4) - memory) println.
    (memory asByteArray: 4) println.
    (memory at: 3) println.
    (Lib echo: memory) asString println.
    (Lib echo: nil) println.
    ((Lib echo: memory) = memory) println.
    ((memory as: (Lib typeNamed: 'unsigned short')) at: 1) println.
    (Lib typeNamed: 'int (*[3])(const char *, ...)') asString putln.
    (Lib typeNamed: 'const char *const *') asString putln.
]

"---- errors ----"

Test failure: aBlock	[ | answer |  answer := aBlock value.  answer isError ifTrue: [answer kind print.  ' ' put.  answer message asString putln] ifFalse: ['no error' putln] ]

[
    | memory |
    memory := (Lib typeNamed: 'int') new: 2.
    Test failure: [Lib many: 1].
    Test failure: [Lib sum: 'x'].
    Test failure: [Lib flip: Lib].
    Test failure: [Lib add: 1 : 2].
    Test failure: [Lib fill: memory : 1 : 256].
    Test failure: [Lib fail: 4294967296].
    Test failure: [Lib too_long: 1].
    Test failure: [Lib not_there].
    Test failure: [Lib use: nil].
    Test failure: [Lib nothing].
    Test failure: [memory at: 3].
    Test failure: [memory at: 1 put: 'x'].
    Test failure: [(Lib typeNamed: 'struct unknown') new].
    Test failure: [Lib typeNamed: 'nothing *'].
    Test failure: [Lib declare: 'int f(int); struct { int a(; } x;'].
    Test failure: [Lib declare: 'struct z { struct unknown x; };'].
    ((Alien library: 'nolibrary') message asString beginsWith: 'cannot open the library nolibrary') println.
    Test failure: [Lib sum_items: ((Lib typeNamed: 'struct item') new) : [:it :data | it nothing] : nil].
    Test failure: [Lib sum_items: ((Lib typeNamed: 'struct item') new) : [:it | 1] : nil].
]

"---- a block that leaves through C ----"

Test leave		[ Lib sum_items: ((Lib typeNamed: 'struct item') new) : [:it :data | ^'left'] : nil.  ^'not left' ]
[ Test leave println.  (Lib flip: false) println ]

"---- methods that someone adds ----"

Lib total: aCollection	[ ^aCollection inject: 0 into: [:a :b | self sum: 2 : a : b] ]
[ (Lib total: #(1 2 3 4)) println ]

"---- a grammar can change ----"

[
    CGrammar define: 'attribute = `__attribute__` ~group -> nothing / `@` ~identifier -> nothing ;'.
    Lib declare: 'int abs(@strange int x);'.
    (Lib declarations functions at: 'abs') asString putln.
]

"---- callbacks and the collector ----"

Test keep: aFunctionType	"the machine code of the first one goes away, but not that of the second"
[
    | items |
    items := OrderedCollection new.
    1 to: 40 do: [:i |
	| item |
	aFunctionType callback: [:it :factor | 0].
	item := (Lib typeNamed: 'struct item') new.
	item measure: [:it :factor | factor * i].
	items add: item].
    ^items
]

[
    | items sum |
    items := Test keep: (Lib typeNamed: 'int (*)(const struct item *item, int factor)').
    1 to: 200000 do: [:i | i printString].
    sum := 0.
    items do: [:item | sum := sum + (Lib measure_item: item : 2)].
    sum println.
]
