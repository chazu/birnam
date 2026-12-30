#include "bn.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

static int checks, failures;

static void check(int ok, const char *what)
{
  ++checks;
  if (!ok) { ++failures;  printf("FAIL: %s\n", what); }
}

static oop s(const char *name)				{ return bn_intern(name); }
static oop send(const char *name, oop receiver)		{ return bn.send0(s(name), receiver); }
static oop send1(const char *name, oop receiver, oop a)	{ return bn.send1(s(name), receiver, a); }
static oop send2(const char *name, oop receiver, oop a, oop b)	{ return bn.send2(s(name), receiver, a, b); }
static int isKind(oop error, const char *kind)		{ return bn_isError(error) && send("kind", error) == s(kind); }
static size_t sizeOf(oop vector)			{ return ((struct bn_vector *)vector)->size; }

static oop answerSelf(oop closure, oop self)		{ return self; }
static oop answerData(oop closure, oop self)		{ return ((struct bn_closure *)closure)->data; }
static oop second(oop closure, oop self, oop a, oop b)	{ return b; }
static oop last8(oop closure, oop self, oop a, oop b, oop c, oop d, oop e, oop f, oop g, oop h)	{ return h; }
static oop all(oop closure, oop self, oop arguments)	{ return arguments; }

static void define(oop object, const char *name, oop closure)	{ bn_method(send("_vtable", object), name, closure); }
static oop data(const char *value)			{ return bn_closure0(answerData, s(value)); }

static oop slots(oop base, const char *a, const char *b)
{
  oop names[]= { s(a), b ? s(b) : 0 };
  return send1("_slots:", base, bn_vector(b ? 2 : 1, names));
}

static void testKernel(void)
{
  oop Object= bn_import("Object"), a= send("_delegated", Object), b= send("_delegated", a);
  oop v[8];
  check(s("x") == s("x") && s("x") != s("y"), "a name has one selector");
  define(a, "x", data("a"));
  check(send("x", b) == s("a"), "an object uses the methods of its parent");
  define(b, "x", data("b"));
  check(send("x", b) == s("b") && send("x", a) == s("a"), "a child can replace a method");
  bn.send1(s("_removeMethod:"), bn_vtable(b), s("x"));
  check(send("x", b) == s("a"), "the parent's method is back after a removal");
  define(a, "x", data("new"));
  check(send("x", b) == s("new"), "a cached method is not used after a change");
  define(a, "p:q:", bn_closure2(second, 0));
  check(send2("p:q:", a, bn_true, bn_false) == bn_false, "two arguments");
  define(a, "eight", bn_closure8(last8, 0));
  for (int i= 0;  i < 8;  ++i) v[i]= bn_true;
  v[7]= bn_retry;
  check(bn.send8(s("eight"), a, v[0], v[1], v[2], v[3], v[4], v[5], v[6], v[7]) == bn_retry, "eight arguments");
  check(bn_apply(bn.bind(s("eight"), a), a, bn_vector(8, v)) == bn_retry, "arguments from a vector");
  define(a, "all", bn_collector(all, 0));
  check(sizeOf(send2("all", a, bn_nil, bn_nil)) == 2, "a collector gets a vector");
  check(isKind(send1("x", a, bn_nil), "wrongArgumentCount"), "a wrong number of arguments is an error");
  check(isKind(send1("_delegate:", bn_vtable(a), bn_vtable(b)), "delegationCycle"), "a delegation cycle is an error");
  define(bn_nil, "isNil", bn_closure0(answerData, bn_true));
  define(bn_import("_object"), "isNil", bn_closure0(answerData, bn_false));
  check(send("isNil", bn_nil) == bn_true && send("isNil", bn_false) == bn_false, "nil is an object, and is not false");
  check(isKind(bn_import("none"), "undefinedName"), "an undefined name is an error");
  check(sizeOf(bn_vector(3, 0)) == 3 && ((struct bn_vector *)bn_vector(3, 0))->elements[2] == bn_nil, "new slots are nil");
}

/* ---- lookup that a family supplies ---- */

static int lookups;

static oop selectorAsMethod(oop closure, oop self, oop selector, oop receiver)
{
  ++lookups;
  return bn_answering(selector);
}

static void testLookup(void)
{
  oop a= send("_delegated", bn_import("Object")), other= send("_delegated", bn_import("Object")), child;
  oop vtable= bn_vtable(a);
  define(a, "foo", data("ordinary"));
  check(send("foo", a) == s("ordinary"), "the default lookup");
  send("_own", vtable);
  define(vtable, "lookup:for:", bn_closure2(selectorAsMethod, 0));
  check(send("foo", a) == s("foo") && send("bar", a) == s("bar"), "a family can replace lookup:for:");
  lookups= 0;
  send("bar", a);
  send("bar", a);
  check(lookups == 2, "the answers of a replaced lookup are not cached");
  check(isKind(send("bar", other), "doesNotUnderstand"), "other families keep the default lookup");
  child= bn_alloc(bn_delegated(vtable), 0);
  check(send("bar", child) == s("bar"), "a child inherits the lookup");
  bn.send1(s("_removeMethod:"), bn_vtable(vtable), s("lookup:for:"));
  check(send("foo", a) == s("ordinary"), "the default lookup is back after a removal");
}

static oop (*oldBind)(oop, oop);
static int binds;
static oop countingBind(oop selector, oop receiver)	{ ++binds;  return oldBind(selector, receiver); }

static void testReplaceSend(void)
{
  oop a= send("_delegated", bn_import("Object"));
  define(a, "x", data("x"));
  oldBind= bn.bind;
  bn.bind= countingBind;
  check(send("x", a) == s("x") && binds == 1, "a running system can replace bind");
  bn.bind= oldBind;
  send("x", a);
  check(binds == 1, "and put it back");
}

/* ---- sites ---- */

static long sends;
static oop countingSend0(oop selector, oop receiver)	{ ++sends;  return bn_call0(bn.bind(selector, receiver), receiver); }
static oop allArguments(oop closure, oop self, oop arguments)	{ return arguments; }
static oop otherSlot(oop closure, oop self, oop name)	{ return s("computed"); }

static void testSites(void)
{
  struct bn_entry *site= &bn_noEntry;
  struct bn_place *get= &bn_noPlace, *set= &bn_noPlace, *missing= &bn_noPlace;
  oop base= send("_delegated", bn_import("Object")), a= send("_delegated", base), b= send("_delegated", base);
  oop x= s("x"), slotAt= s("_slotAt:"), slotAtPut= s("_slotAt:put:"), point= 0, other= 0;
  oop (*oldSend0)(oop selector, oop receiver)= bn.send0;
  define(base, "x", data("base"));
  bn_site0(&site, x, a);
  bn_site0(&site, x, a);
  check(bn_site0(&site, x, a) == s("base") && site->vtable == bn_vtable(a), "a site remembers a method");
  check(bn_site0(&site, x, b) == s("base"), "a site serves another family");
  bn_site0(&site, x, a);
  bn_site0(&site, x, a);
  define(a, "x", data("a"));
  check(site->vtable == 0 && bn_site0(&site, x, a) == s("a"), "a new method reaches the sites");
  bn_site0(&site, x, a);
  define(base, "x", data("changed"));
  check(bn_site0(&site, x, a) == s("a") && bn_site0(&site, x, b) == s("changed"), "also one in the parent");
  bn_site0(&site, x, a);
  bn.send0= countingSend0;
  bn_flush(0);
  bn_site0(&site, x, a);
  bn_site0(&site, x, a);
  check(sends == 2, "a site does not hide a replaced send");
  bn.send0= oldSend0;
  bn_flush(0);
  define(a, "y:", bn_collector(allArguments, 0));
  site= &bn_noEntry;
  bn_site1(&site, s("y:"), a, x);
  check(sizeOf(bn_site1(&site, s("y:"), a, x)) == 1 && site == &bn_noEntry, "a site does not call a method with collected arguments");
  check(bn_isError(bn_site0(&site, x, 0)), "a site gives an error for the word 0");

  point= slots(bn_import("Object"), "x", "y");
  bn_setSlot(&set, slotAtPut, point, x, s("one"));
  bn_setSlot(&set, slotAtPut, point, x, s("two"));
  bn_slot(&get, slotAt, point, x);
  check(bn_slot(&get, slotAt, point, x) == s("two") && get->vtable == bn_vtable(point), "a site remembers a place");
  other= send("clone", point);
  bn_setSlot(&set, slotAtPut, other, x, s("three"));
  check(bn_slot(&get, slotAt, other, x) == s("three") && bn_slot(&get, slotAt, point, x) == s("two"), "the place is in each object");
  send1("_addSlot:", point, s("z"));
  bn_setSlot(&missing, slotAtPut, point, s("z"), x);
  check(bn_slot(&missing, slotAt, point, s("z")) == x && missing == &bn_noPlace, "an added slot has no place");
  define(point, "_slotAt:", bn_closure1(otherSlot, 0));
  check(bn_slot(&get, slotAt, point, x) == s("computed") && bn_slot(&get, slotAt, point, x) == s("computed"),
	"a new method for slots reaches the sites");
}

/* ---- errors ---- */

static struct bn_methodinfo failingInfo= { "failing", "Test", "test.c", 10 };

static oop failing(oop closure, oop self)
{
  struct bn_frame frame;
  oop answer= 0;
  bn_enter(&frame, &failingInfo);
  frame.line= 12;
  answer= send("missing", self);
  bn_leave(&frame);
  return answer;
}

static oop seen;
static int depthSeen;

static oop note(oop closure, oop self, oop error)
{
  seen= error;
  depthSeen= 0;
  for (struct bn_frame *f= bn_context()->frame;  f;  f= f->caller) ++depthSeen;
  return error;
}

static oop repair(oop closure, oop self, oop error)
{
  bn_method(bn_vtable(send("receiver", error)), "missing", data("repaired"));
  return bn_retry;
}

static oop replaceAnswer(oop closure, oop self, oop error)	{ return s("instead"); }
static oop failAgain(oop closure, oop self, oop error)		{ return send("alsoMissing", self); }

static oop handler(bn_method1 method)
{
  oop object= send("_delegated", bn_import("Object"));
  define(object, "handle:", bn_closure1(method, 0));
  return object;
}

static void testErrors(void)
{
  oop a= send("_delegated", bn_import("Object")), error;
  struct bn_handler outer, inner;
  define(a, "failing", bn_closure0(failing, 0));
  error= send("failing", a);
  check(isKind(error, "doesNotUnderstand"), "a missing method gives an error value");
  check(send("selector", error) == s("missing") && send("receiver", error) == a, "the error knows the send");
  check(((struct bn_error *)error)->line == 12 && ((struct bn_error *)error)->method == &failingInfo, "the error knows its origin");
  check(send1("later:", send("foo", error), a) == error, "an error goes through later sends");
  check(isKind(bn.send0(s("x"), 0), "noObject"), "a send to the word 0 is an error");

  bn_pushHandler(&outer, handler(note));
  error= send("failing", a);
  check(seen == error && depthSeen == 1, "a handler runs while the calls are active");
  seen= 0;
  bn_pushHandler(&inner, handler(note));
  send("failing", a);
  check(seen != 0, "an error goes to the outer handler if the inner one does not act");
  bn_popHandler(&inner);
  seen= 0;
  bn_pushHandler(&inner, handler(replaceAnswer));
  check(send("failing", a) == s("instead") && !seen, "a handler can give another answer");
  bn_popHandler(&inner);
  bn_pushHandler(&inner, handler(failAgain));
  error= send("failing", a);
  check(send("selector", error) == s("missing") && send("selector", seen) == s("missing"), "a handler that fails does not hide the error");
  bn_popHandler(&inner);
  bn_pushHandler(&inner, handler(repair));
  check(send("failing", a) == s("repaired"), "a handler can define the method, and the send continues");
  bn_popHandler(&inner);
  bn_popHandler(&outer);
  check(bn_context()->handlers == 0 && bn_context()->frame == 0, "no handler and no frame is left");
}

static long depth;

static oop forever(oop closure, oop self)
{
  oop answer= 0;
  ++depth;
  answer= send("forever", self);
  return depth ? answer : self;		/* not a tail call */
}

static oop leaveHome(oop closure, oop self, oop error)
{
  struct bn_home *home= *(struct bn_home **)((struct bn_closure *)closure)->data;
  return bn_return(home, home->serial, s("left"));
}

static oop escape(oop handlerObject)
{
  struct bn_home home;
  struct bn_handler handler;
  oop cell= bn_alloc(bn_vtable(bn_nil), sizeof(struct bn_home *));
  bn_openHome(&home);
  if (_setjmp(home.jump)) return home.result;
  *(struct bn_home **)cell= &home;
  define(handlerObject, "handle:", bn_closure1(leaveHome, cell));
  bn_pushHandler(&handler, handlerObject);
  send("forever", handlerObject);
  bn_popHandler(&handler);
  bn_closeHome(&home);
  return bn_nil;
}

static void testStack(void)
{
  oop a= send("_delegated", bn_import("Object"));
  define(a, "forever", bn_closure0(forever, 0));
  check(isKind(send("forever", a), "stackOverflow") && depth > 1000, "a full stack is an error");
  check(isKind(send("forever", a), "stackOverflow"), "and the program can continue");
  check(escape(a) == s("left"), "a handler can leave through a non-local return");
  check(!bn_context()->homes && !bn_context()->handlers, "which removes the homes and the handlers");
  check(isKind(send("forever", a), "stackOverflow"), "and restores the stack limit");
}

static struct bn_home *deadHome;
static uintptr_t deadSerial;
static void die(void)	{ struct bn_home home;  bn_openHome(&home);  deadHome= &home;  deadSerial= home.serial;  bn_closeHome(&home); }

static int pauses;
static void pauseHook(void)	{ ++pauses; }

static void testControl(void)
{
  oop a= send("_delegated", bn_import("Object"));
  die();
  check(isKind(bn_return(deadHome, deadSerial, bn_nil), "deadReturn"), "a return to a finished method is an error");
  define(a, "x", bn_closure0(answerSelf, 0));
  bn.pause= pauseHook;
  bn_requestPause(bn_context());
  check(send("x", a) == a && pauses == 1, "a send stops for a request");
  send("x", a);
  check(pauses == 1, "one time");
  bn.pause= 0;
}

/* ---- ordinary objects ---- */

static void testObjects(void)
{
  oop Object= bn_import("Object"), point= slots(Object, "x", "y"), p, q, r, point3;
  check(send1("_slotAt:", point, s("x")) == bn_nil, "a new slot is nil");
  send2("_slotAt:put:", point, s("x"), s("one"));
  p= send("clone", point);
  check(p != point && send1("_slotAt:", p, s("x")) == s("one"), "a clone copies the slots");
  send2("_slotAt:put:", p, s("x"), s("two"));
  check(send1("_slotAt:", point, s("x")) == s("one"), "a clone has its own storage");
  define(point, "name", data("shared"));
  check(send("name", p) == s("shared"), "clones share behavior");

  q= send("clone", p);
  send("_own", p);
  define(p, "name", data("p only"));
  check(send("name", p) == s("p only") && send("name", q) == s("shared") && send("name", point) == s("shared"), "a method for one object");
  check(send1("_slotAt:", p, s("x")) == s("two"), "the object keeps its slots");
  r= send("clone", p);
  check(send("name", r) == s("p only"), "a clone of that object has the method");
  send("_own", p);
  define(p, "name", data("p again"));
  check(send("name", p) == s("p again") && send("name", r) == s("p only"), "a later change does not reach the clone");
  define(point, "other", data("late"));
  check(send("other", p) == s("late"), "a change to the shared behavior reaches the object");

  point3= slots(point, "z", 0);
  check(isKind(send1("_slotAt:", p, s("color")), "noSlot"), "a missing slot is an error");
  send1("_addSlot:", point, s("color"));
  check(send1("_slotAt:", p, s("color")) == bn_nil, "a new slot appears in existing objects");
  send2("_slotAt:put:", p, s("color"), s("red"));
  check(send1("_slotAt:", p, s("color")) == s("red") && send1("_slotAt:", q, s("color")) == bn_nil, "each object has its own value");
  check(send1("_slotAt:", p, s("x")) == s("two"), "the other slots do not change");
  send2("_slotAt:put:", point3, s("color"), s("blue"));
  check(send1("_slotAt:", point3, s("color")) == s("blue") && send1("_slotAt:", point3, s("z")) == bn_nil, "a child family gets the new slot");
  r= send("clone", p);
  send2("_slotAt:put:", r, s("color"), s("green"));
  check(send1("_slotAt:", p, s("color")) == s("red"), "a clone has its own storage for added slots");
  check(sizeOf(send("_slotNames", point3)) == 4 && sizeOf(send("_slotNames", p)) == 3, "the names of the slots");
  check(isKind(send1("_addSlot:", point3, s("x")), "slotExists"), "a slot cannot be added two times");

  define(point, "_slotAt:", bn_closure1(replaceAnswer, 0));
  check(send1("_slotAt:", q, s("x")) == s("instead"), "a family can replace its storage");
  bn.send1(s("_removeMethod:"), bn_vtable(point), s("_slotAt:"));
  r= bn_integer(5);
  send1("_delegate:", bn_vtable(r), bn_vtable(point));
  check(send("other", r) == s("late") && isKind(send("clone", r), "notOrdinary") && isKind(send1("_slotAt:", r, s("x")), "notOrdinary"),
	"an integer can inherit methods, but not slots");
}

static void collect(void);

static void testMemory(void)
{
  oop Object= bn_import("Object"), list= bn_nil, proto= slots(Object, "next", "name");
  int ok= 1;
  send1("_addSlot:", proto, s("extra"));
  for (int i= 0;  i < 20000;  ++i)
    {
      char name[16];
      oop cell= send("clone", proto);
      snprintf(name, sizeof(name), "n%d", i % 100);
      send2("_slotAt:put:", cell, s("next"), list);
      send2("_slotAt:put:", cell, s("name"), s(name));
      send2("_slotAt:put:", cell, s("extra"), s(name));
      list= cell;
    }
  collect();
  for (int i= 0;  i < 1000000;  ++i) send("clone", proto);	/* reuses any memory that was freed too early */
  for (int i= 20000;  i--;  list= send1("_slotAt:", list, s("next")))
    {
      char name[16];
      snprintf(name, sizeof(name), "n%d", i % 100);
      ok&= send1("_slotAt:", list, s("name")) == s(name) && send1("_slotAt:", list, s("extra")) == s(name);
    }
  check(ok && list == bn_nil, "objects survive collection");
}

static oop add(oop block, oop self, oop a)
{
  return bn_integer(bn_integerValue(((struct bn_vector *)((struct bn_block *)block)->state)->elements[0]) + bn_integerValue(a));
}

static void testValues(void)
{
  oop five= bn_integer(5), block= bn_block((bn_code)add, 1, bn_nil, bn_vector(1, &five), 0, 0), a= send("_delegated", bn_import("Object"));
  check(bn_integerValue(bn_integer(INT64_MIN)) == INT64_MIN && bn_isInteger(five) && !bn_isInteger(a), "integers");
  check(bn_floatValue(bn_float(0.5)) == 0.5 && bn_characterValue(bn_character(65)) == 65, "floats and characters");
  check(bn_integerValue(send1("value:", block, bn_integer(2))) == 7, "a block uses its state");
  check(isKind(send("value", block), "wrongArgumentCount"), "a block checks the number of arguments");
  bn_method(bn_vtable(a), "plus5:", block);
  check(bn_integerValue(send1("plus5:", a, bn_integer(1))) == 6, "a block can be a method");
  check(!strcmp(bn_familyName(five), "_integer") && !strcmp(bn_familyName(a), "Object"), "the name of a family");
  check(((struct bn_assoc *)bn_declare("New"))->value == bn_nil, "a declared name is nil");
  bn_export("New", five);
  check(((struct bn_assoc *)bn_declare("New"))->value == five && bn_global("New") == bn_declare("New"), "a name keeps its place and its value");
}

static void measure(void)
{
  oop a= send("_delegated", bn_import("Object")), x= s("x"), point= slots(bn_import("Object"), "x", "y"), at= s("_slotAt:");
  long n= 50000000;
  clock_t start;
  define(a, "x", bn_closure0(answerSelf, 0));
  start= clock();
  for (long i= 0;  i < n;  ++i) a= bn.send0(x, a);
  printf("one send: %.1f ns\n", (double)(clock() - start) / CLOCKS_PER_SEC / (double)n * 1e9);
  start= clock();
  for (long i= 0;  i < n;  ++i) bn.send1(at, point, x);
  printf("one slot by message: %.1f ns\n", (double)(clock() - start) / CLOCKS_PER_SEC / (double)n * 1e9);
}

#ifndef NO_COLLECTOR
extern void GC_gcollect(void);
extern int GC_invoke_finalizers(void);
extern size_t GC_get_gc_no(void), GC_get_heap_size(void);
#else
static void GC_gcollect(void)		{ }
#endif

static void collect(void)		{ GC_gcollect(); }

/* ---- coroutines ---- */

static oop transfer(oop to, oop value)		{ return send1("transfer:", to, value); }
static oop onStack(bn_method1 method)		{ return send1("on:", bn_import("_coroutine"), bn_closure1(method, 0)); }
static oop back(oop value)			{ return transfer(send("next", bn_currentCoroutine()), value); }

static oop adds(oop closure, oop self, oop a)	/* answers the sum of all numbers that it got */
{
  int64_t sum= bn_integerValue(a);
  while ((a= back(bn_integer(sum))) != bn_nil) sum += bn_integerValue(a);
  return bn_integer(sum * 1000);
}

static oop ends(oop closure, oop self, oop a)	{ return bn_integer(5); }
static oop fails(oop closure, oop self, oop a)	{ return send("noSuchMethod", back(a)); }
static oop fills(oop closure, oop self, oop a)	{ back(a);  return send("forever", bn_import("Filled")); }

static oop keeps(oop closure, oop self, oop a)	/* only this stack has the address of a new object */
{
  oop kept= bn_text("only the stack knows this", 25);
  double x= 1.5, y= 2.5;
  while (back(kept) != bn_nil) { x += y;  y += x; }
  return x > y ? kept : bn_integer(*((struct bn_selector *)kept)->elements);
}

static int leaves;
static oop leaving(oop closure, oop self, oop a)
{
  struct bn_home home;
  bn_openHome(&home);
  if (_setjmp(home.jump)) { ++leaves;  return home.result; }
  back(a);
  return bn_return(&home, home.serial, s("left"));
}

static int freed;
static void countFree(void *data)		{ ++freed; }

static void testCoroutines(void)
{
  oop first= bn_currentCoroutine(), a= onStack(adds), b= onStack(adds), kept= 0, filled= send("_delegated", bn_import("Object"));
  check(bn_integerValue(transfer(a, bn_integer(3))) == 3 && bn_integerValue(transfer(b, bn_integer(10))) == 10, "two coroutines start");
  check(bn_integerValue(transfer(a, bn_integer(4))) == 7 && bn_integerValue(transfer(b, bn_integer(1))) == 11, "each has its variables");
  check(send("current", a) == first && send("isStopped", a) == bn_true && send("isEnded", a) == bn_false, "and stops at its transfer");
  check(bn_integerValue(transfer(a, bn_nil)) == 7000 && send("isEnded", a) == bn_true, "the answer of the block goes to the next one");
  check(isKind(transfer(a, bn_nil), "ended"), "an ended coroutine cannot continue");
  check(transfer(first, bn_true) == bn_true, "a transfer to the current coroutine answers the value");
  check(bn_integerValue(transfer(b, bn_nil)) == 11000, "the other one ends too");
  check(isKind(bn_transfer(bn_nil, bn_nil), "wrongType"), "only a coroutine can continue");
  a= onStack(fails);
  transfer(a, bn_nil);
  check(isKind(transfer(a, bn_nil), "doesNotUnderstand"), "an error is the answer");
  bn_export("Filled", filled);
  define(filled, "forever", bn_closure0(forever, 0));
  a= onStack(fills);
  transfer(a, bn_nil);
  check(isKind(transfer(a, bn_nil), "stackOverflow"), "a full stack is an error in a coroutine");
  check(isKind(send("forever", filled), "stackOverflow"), "and the other stacks have their own limit");
  a= onStack(leaving);
  b= onStack(leaving);
  transfer(a, bn_nil);
  transfer(b, bn_nil);
  check(transfer(a, bn_nil) == s("left") && transfer(b, bn_nil) == s("left") && leaves == 2, "each has its homes");
  a= onStack(ends);
  b= onStack(adds);
  send1("next:", a, b);
  check(bn_integerValue(transfer(a, bn_nil)) == 5 && send("isEnded", a) == bn_true, "a new coroutine can be the next one");
  check(bn_integerValue(transfer(b, bn_integer(2))) == 7, "and it continues");
  kept= onStack(keeps);
  transfer(kept, bn_nil);
  for (int i= 0;  i < 3000;  ++i)
    {
      a= onStack(keeps);
      if (bn.whenFree) bn.whenFree((oop *)a - 1, countFree, 0);
      transfer(a, bn_nil);			/* most of them never continue */
      if (i % 3 == 0) transfer(a, bn_nil);
      if (i % 500 == 0) { collect();  transfer(kept, bn_true); }
    }
  collect();
  check(bn_integerValue(transfer(kept, bn_nil)) == 'o', "a collection looks into the stacks");
#ifndef NO_COLLECTOR
  check(freed > 2900, "a coroutine that nothing can continue becomes free");
#endif
}

/* So many stacks at once that the collector's list of work becomes full. */

#ifndef NO_COLLECTOR
static int lost= 0;
static void countLost(void *data)		{ ++lost; }

static oop holds(oop closure, oop self, oop unused)
{
  oop object= bn_vector(3, 0);
  bn.whenFree((oop *)object - 1, countLost, 0);
  back(bn_nil);
  return ((struct bn_vector *)object)->elements[0];
}

/* The collector puts all of this stack into its list at once. */

static oop holdsMany(oop closure, oop self, oop unused)
{
  enum { count= 6000 };
  struct bn_stack *volatile stacks[count];
  for (int i= 0;  i < count;  ++i)
    {
      oop coroutine= onStack(holds);
      transfer(coroutine, bn_nil);
      stacks[i]= ((struct bn_coroutine *)coroutine)->stack;
    }
  back(bn_nil);
  return bn_boolean(stacks[0]->pointer && stacks[count - 1]->pointer);
}

static void testManyStacks(void)
{
  size_t size= bn_stackSize;
  oop a= onStack(holdsMany);
  bn_stackSize= 512 * 1024;
  transfer(a, bn_nil);
  collect();
  GC_invoke_finalizers();
  check(lost == 0 && transfer(a, bn_nil) == bn_true, "a collection looks into each of many stacks");
  bn_stackSize= size;
}
#endif

static void measureCoroutines(void)
{
  long n= 5000000;
  oop a= onStack(adds), one= bn_integer(1), sum= 0;
  clock_t start= clock();
  bn_transfer(a, one);
  for (long i= 1;  i < n;  ++i) sum= bn_transfer(a, one);
  printf("%.1f ns  a transfer\n", (double)(clock() - start) * 1e9 / CLOCKS_PER_SEC / (double)(2 * n));
  check(bn_integerValue(sum) == n, "all transfers arrive");
}

int main(int argc, char **argv)
{
  if (argc < 2) return 2;
#ifndef NO_COLLECTOR
  bn_useCollector();
#endif
  bn_init();
  bn_initObjects();
  bn_initValues();
  bn_initCoroutines();
#ifndef NO_COLLECTOR
  testManyStacks();				/* first, because later the list has more room */
#endif
  testKernel();
  testLookup();
  testReplaceSend();
  testSites();
  testErrors();
  testStack();
  testControl();
  testObjects();
  testMemory();
  check(!bn_isError(bn_load(argv[1])) && send("answer", bn_import("Loaded")) == s("from the library"), "a module loads");
  check(isKind(bn_load("./none.so"), "cannotLoad"), "a missing module is an error");
  check(isKind(bn_require("none"), "cannotLoad") && isKind(bn_require("none"), "cannotLoad"), "a missing module is not marked as loaded");
  testValues();
  testCoroutines();
  collect();
  check(send("answer", bn_import("Loaded")) == s("from the library"), "a module's objects survive collection");
#ifndef NO_COLLECTOR
  check(GC_get_gc_no() > 3 && GC_get_heap_size() < 100000000, "the collector runs and frees memory");
#endif
  if (argc > 2) measure();
  if (argc > 2) measureCoroutines();
  printf("%d checks, %d failures\n", checks, failures);
  return !!failures;
}
