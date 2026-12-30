{ import: Image }
{ import: Alien }

"Make objects of all kinds, and write the image build/image/state.so.  check.st looks at them in a
 new process."

"---- ordinary objects, families and methods ----"

Point : Object ( x y )
Point x: a y: b		[ self := self new.  x := a.  y := b ]
Point x			[ ^x ]
Point y			[ ^y ]
Point + p		[ ^self x: x + p x y: y + p y ]
Point printOn: s	[ s print: x; nextPut: $@; print: y ]
Point describe		[ ^'a point' ]

Point3 : Point ( z )
Point3 z: a		[ z := a ]
Point3 printOn: s	[ super printOn: s.  s nextPut: $@; print: z ]
Point3 describe		[ ^super describe, ' in space' ]

Old := [ Point x: 1 y: 2 ]
Point : Object ( x y color )
Point color		[ ^color ]
Point color: c		[ color := c ]
[ Old color: #red ]

Single := [ Point x: 7 y: 7 ]
[ Single _own ]
Single describe		[ ^'the only one' ]

Origin := [ Point x: 0 y: 0 ]
Same := [ Origin ]
Space := [ (Point3 x: 1 y: 2) z: 3 ]
Ring := [ | a | a := Array new: 2.  a at: 1 put: a.  a at: 2 put: Origin.  a ]

"---- changes of the library ----"

String shout		[ ^self, '!' ]
SmallInteger double	[ ^self + self ]
Object isPoint		[ ^false ]
Point isPoint		[ ^true ]
Smalltalk directoryDelimiter	[ ^'replaced' ]
[ Smalltalk _vtable _removeMethod: #osWarning: ]
Smalltalk : Object ( note )
Smalltalk note		[ ^note ]
Smalltalk note: text	[ note := text ]
[ Smalltalk note: 'kept' ]

"---- values ----"

Values := [
    (OrderedCollection new) add: 1; add: -1; add: 9223372036854775807; add: -9223372036854775807 - 1; add: 9223372036854775807 * 1000;
	add: 1.5; add: -0.25; add: $a; add: #symbol; add: 'text with \n and \\ and \"'; add: #(1 #two 'three' $4);
	add: (ByteArray new: 3); add: nil; add: true; add: 3/4; add: ''; yourself ]

Keys := [ | table | table := IdentityDictionary new.  table at: Old put: 'old'; at: Origin put: 'origin'; at: #name put: 'name'.
	 1 to: 50 do: [:i | table at: (Point x: i y: i) put: i].  table ]
Members := [ (Set new) add: Old; add: Space; add: 'three'; yourself ]
Failed := [ nil ]
[ Failed := 3 foo.  nil ]

"---- blocks ----"

Counter := [ | n | n := 5.  [:k | n := n + k.  n] ]
Nested := [ | a | a := 10.  [:b | [:c | a := a + b + c.  a]] ]
Point leave		[ ^[:v | ^v] ]
Dead := [ Origin leave ]
Object total: a :b ...	[ | rest next | rest := a + b.  [(next := ...) notNil] whileTrue: [rest := rest + next].  ^rest ]
Object find: item in: all	[ all do: [:each | each = item ifTrue: [^'found']].  ^'not found' ]
Object nine: a : b : c : d : e : f : g : h : i ...	[ ^a + b + c + d + e + f + g + h + i ]

"---- Jolt code and C libraries ----"

Point jolt: number	[ | answer |  { (set answer ((extern bn_integer) (+ ((extern bn_integerValue) number) 100))) }.  ^answer ]

Lib := [ Alien library: 'build/alien/library' declarations: '
  typedef struct { double x, y; } point;
  struct item { struct item *next; const char *name; int color; unsigned ready : 1, level : 5; signed int delta : 6;
		union { int whole; unsigned char bytes[4]; }; point corners[2]; int (*measure)(const struct item *item, int factor); };
  #define VERSION 7
  int many(int a, int b, int c, int d, int e, int f, int g, int h, int i, int j);
  point add(point a, point b);
  char *echo(char *text);
' ]
Lib sum: a : b		[ ^(self many: a : 0 : b : 0 : 0 : 0 : 0 : 0 : 0 : 0) ]
Item := [ (Lib typeNamed: 'struct item') new color: 5; level: 9; whole: 77; name: 'lost'; yourself ]
Corner := [ (Item corners at: 2) x: 2.5; yourself ]
[ (Lib sum: 3 : 4) println.  Lib VERSION println.  (Counter value: 1) println ]

[ Image save: 'build/image/state' ]
[ (Lib sum: 3 : 4) println.  (Counter value: 1) println ]
