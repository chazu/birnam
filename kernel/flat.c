/* flat.c -- the flat form of a function, and an interpreter for it
 *
 * The compiler in compiler/live writes the flat form, and makes machine code
 * from it.  The interpreter can start at any position, with the locations of a
 * call that machine code began.  It can also run a function from its start, so
 * a system without a machine code generator can use it.
 */

#include "bn.h"

#include <stdlib.h>
#include <string.h>

/* The operands: l is a location, k the index of a literal (from 1), p the
 * position of an instruction (from 1), n an integer, and v a number of
 * locations with these locations after it. */

enum operation
{
  op_move= 1, op_literal, op_global, op_setGlobal, op_state, op_setState, op_slot, op_setSlot, op_send, op_sendIn, op_same,
  op_different, op_branch, op_jump, op_skip, op_check, op_return, op_returnHome, op_block, op_line, op_makeState, op_openHome,
  op_argument, op_nextArgument, op_jolt
};

const char *bn_operations[]=
{
  "move",	  "ll",		/* to from */
  "literal",	  "lk",
  "global",	  "lk",		/* to assoc */
  "setGlobal",	  "kl",
  "state",	  "lnn",	/* to distance offset */
  "setState",	  "nnl",
  "slot",	  "llk",	/* to object name */
  "setSlot",	  "llkl",	/* to object name from */
  "send",	  "lklv",	/* to selector receiver arguments */
  "sendIn",	  "lkknlv",	/* to selector vtable isSuper receiver arguments */
  "same",	  "lll",
  "different",	  "lll",
  "branch",	  "lnpp",	/* value condition label error */
  "jump",	  "p",
  "skip",	  "lp",		/* to the position if the value is not an _error */
  "check",	  "",
  "return",	  "l",
  "returnHome",	  "l",
  "block",	  "lkn",	/* to code flags */
  "line",	  "n",
  "makeState",	  "ln",
  "openHome",	  "",
  "argument",	  "lln",	/* to vector index */
  "nextArgument", "lll",	/* to vector next */
  "jolt",	  "k",
  0
};

static oop flatVtable;


static struct bn_vector *asVector(oop object)	{ return (struct bn_vector *)object; }
static struct bn_block *asBlock(oop object)	{ return (struct bn_block *)object; }
static struct bn_flat *asFlat(oop object)	{ return (struct bn_flat *)object; }

/* Several threads can run one function.  A count can then be too small, which
 * does no harm. */

static inline uint32_t heatOf(struct bn_flat *flat)		{ return __atomic_load_n(&flat->heat, __ATOMIC_RELAXED); }
static inline void setHeat(struct bn_flat *flat, uint32_t heat)	{ __atomic_store_n(&flat->heat, heat, __ATOMIC_RELAXED); }
static inline bn_code codeOf(struct bn_flat *flat)		{ return BN_READ(&flat->code); }

static oop state(struct bn_flat *flat, oop *l, uint32_t distance)
{
  oop block= l[0];
  if (!distance) return l[flat->state];
  while (--distance) block= asBlock(block)->outer;
  return asBlock(block)->state;
}

static oop callMethod(bn_code code, oop closure, oop r, uint32_t count, const oop *a)
{
  switch (count)
    {
    case 0: return ((bn_method0)code)(closure, r);
    case 1: return ((bn_method1)code)(closure, r, a[0]);
    case 2: return ((bn_method2)code)(closure, r, a[0], a[1]);
    case 3: return ((bn_method3)code)(closure, r, a[0], a[1], a[2]);
    case 4: return ((bn_method4)code)(closure, r, a[0], a[1], a[2], a[3]);
    case 5: return ((bn_method5)code)(closure, r, a[0], a[1], a[2], a[3], a[4]);
    case 6: return ((bn_method6)code)(closure, r, a[0], a[1], a[2], a[3], a[4], a[5]);
    case 7: return ((bn_method7)code)(closure, r, a[0], a[1], a[2], a[3], a[4], a[5], a[6]);
    default: return ((bn_method8)code)(closure, r, a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7]);
    }
}

static void fillSite(struct bn_site *site, oop selector, oop vtable, uint32_t count)
{
  struct bn_entry *old= BN_READ(&site->entry);
  bn_fill(&site->entry, selector, vtable, (int)count);
  if (old && BN_READ(&old->vtable) && BN_READ(&old->vtable) != vtable)
    __atomic_store_n(&site->changes, __atomic_load_n(&site->changes, __ATOMIC_RELAXED) + 1, __ATOMIC_RELAXED);
}

/* A normal send, or one that starts its search at a vtable (from is not 0).
 * site can be 0. */

static oop send(struct bn_site *site, oop selector, oop from, oop receiver, uint32_t count, const uint32_t *w, oop *l)
{
  oop a[8], closure= 0;
  if (count > 8)
    {
      oop arguments= bn_vector(count, 0);
      for (uint32_t i= 0;  i < count;  ++i) asVector(arguments)->elements[i]= l[w[i]];
      return bn_apply(from ? bn.bindIn(selector, from, receiver) : bn.bind(selector, receiver), receiver, arguments);
    }
  for (uint32_t i= 0;  i < count;  ++i) a[i]= l[w[i]];
  if (site)
    {
      oop vtable= from ? from : bn_vtable(receiver);
      struct bn_entry *entry= BN_READ(&site->entry);
      if (entry && vtable && BN_READ(&entry->vtable) == vtable) return callMethod(entry->method, entry->closure, receiver, count, a);
      fillSite(site, selector, vtable, count);
    }
  if (from)
    {
      closure= bn.bindIn(selector, from, receiver);
      if (((struct bn_closure *)closure)->arity == (int)count)
	return callMethod(((struct bn_closure *)closure)->method, closure, receiver, count, a);
      return bn_apply(closure, receiver, bn_vector(count, a));
    }
  switch (count)
    {
    case 0: return bn.send0(selector, receiver);
    case 1: return bn.send1(selector, receiver, a[0]);
    case 2: return bn.send2(selector, receiver, a[0], a[1]);
    case 3: return bn.send3(selector, receiver, a[0], a[1], a[2]);
    case 4: return bn.send4(selector, receiver, a[0], a[1], a[2], a[3]);
    case 5: return bn.send5(selector, receiver, a[0], a[1], a[2], a[3], a[4]);
    case 6: return bn.send6(selector, receiver, a[0], a[1], a[2], a[3], a[4], a[5]);
    case 7: return bn.send7(selector, receiver, a[0], a[1], a[2], a[3], a[4], a[5], a[6]);
    default: return bn.send8(selector, receiver, a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7]);
    }
}

/* The site of the operation whose operands are at w */

#define SITES	BN_READ(&flat->sites)
#define SITE	(SITES ? SITES + (w - words) : 0)
#define PLACE	((struct bn_place **)&SITES[w - words].entry)

/* A function that runs a second time gets sites. */

static inline void warm(struct bn_flat *flat)
{
  setHeat(flat, heatOf(flat) + 1);
  if (heatOf(flat) >= 2 && !SITES)
    {
      struct bn_place **place= 0;
      struct bn_site *sites= bn_pointers(flat->size * sizeof(*sites));
      for (size_t i= 0;  i < flat->size;  ++i)
	{
	  place= (struct bn_place **)&sites[i].entry;
	  *place= &bn_noPlace;		/* also right for an entry: the vtable is the first word of both */
	}
      __atomic_store_n(&flat->sites, sites, __ATOMIC_RELEASE);
    }
}

static bn_code askForCode(struct bn_flat *flat, oop code, size_t position)
{
  setHeat(flat, 0);
  return bn.hot(code, position);
}

static oop s_slotAt_, s_slotAt_put_, blockVtable;

oop bn_run(oop code, oop *l, struct bn_frame *frame, struct bn_home *home, size_t position)
{
  struct bn_flat *flat= asFlat(code);
  const uint32_t *words= flat->words, *w= words + position - 1;
  const uint32_t *end= words + flat->size;
  oop *k= asVector(flat->literals)->elements - 1;
  while (w < end)
    {
      enum operation operation= (enum operation)*w++;
      switch (operation)
	{
	case op_move:		l[w[0]]= l[w[1]];						w += 2;  break;
	case op_literal:	l[w[0]]= k[w[1]];						w += 2;  break;
	case op_global:		l[w[0]]= ((struct bn_assoc *)k[w[1]])->value;			w += 2;  break;
	case op_setGlobal:	((struct bn_assoc *)k[w[0]])->value= l[w[1]];			w += 2;  break;
	case op_state:		l[w[0]]= asVector(state(flat, l, w[1]))->elements[w[2]];	w += 3;  break;
	case op_setState:	asVector(state(flat, l, w[0]))->elements[w[1]]= l[w[2]];	w += 3;  break;
	case op_slot:
	  if (SITES)
	    l[w[0]]= bn_slot(PLACE, s_slotAt_, l[w[1]], k[w[2]]);
	  else
	    l[w[0]]= bn.send1(s_slotAt_, l[w[1]], k[w[2]]);
	  w += 3;
	  break;
	case op_setSlot:
	  if (SITES)
	    l[w[0]]= bn_setSlot(PLACE, s_slotAt_put_, l[w[1]], k[w[2]], l[w[3]]);
	  else
	    l[w[0]]= bn.send2(s_slotAt_put_, l[w[1]], k[w[2]], l[w[3]]);
	  w += 4;
	  break;
	case op_send:
	  l[w[0]]= send(SITE, k[w[1]], 0, l[w[2]], w[3], w + 4, l);
	  w += 4 + w[3];
	  break;
	case op_sendIn:
	  {
	    oop vtable= k[w[2]];
	    if (w[3]) vtable= ((struct bn_vtable *)vtable)->delegate;
	    l[w[0]]= send(SITE, k[w[1]], vtable, l[w[4]], w[5], w + 6, l);
	    w += 6 + w[5];
	    break;
	  }
	case op_same:		l[w[0]]= bn_boolean(l[w[1]] == l[w[2]]);			w += 3;  break;
	case op_different:	l[w[0]]= bn_boolean(l[w[1]] != l[w[2]]);			w += 3;  break;
	case op_branch:
	  {
	    int test= bn_test(l[w[0]]);
	    if (test < 0)		  w= words + w[3] - 1;
	    else if (test == (int)w[1])	  w= words + w[2] - 1;
	    else			  w += 4;
	    break;
	  }
	case op_jump:		w= words + w[0] - 1;						break;
	case op_skip:		w= bn_isError(l[w[0]]) ? w + 2 : words + w[1] - 1;		break;
	case op_check:
	  bn_check();
	  warm(flat);
	  if (bn.hot && heatOf(flat) >= bn.heat)
	    {
	      bn_code loop= askForCode(flat, code, (size_t)(w - words) + 1);
	      if (loop) return ((oop (*)(oop *, struct bn_frame *, struct bn_home *))loop)(l, frame, home);
	    }
	  break;
	case op_return:		return l[w[0]];
	case op_returnHome:	return bn_return(asBlock(l[0])->home, asBlock(l[0])->serial, l[w[0]]);
	case op_block:
	  {
	    oop inner= k[w[1]], outer= bn_nil, vector= bn_nil;
	    struct bn_home *target= 0;
	    uintptr_t serial= 0;
	    if (w[2] & bn_blockOuter) outer= l[0];
	    if (w[2] & bn_blockState) vector= l[flat->state];
	    if (w[2] & bn_blockHome)  { target= home;		     serial= home->serial; }
	    if (w[2] & bn_blockHomes) { target= asBlock(l[0])->home; serial= asBlock(l[0])->serial; }
	    l[w[0]]= bn_block(asFlat(inner)->code, asFlat(inner)->arity, outer, vector, target, serial);
	    asBlock(l[w[0]])->closure.data= inner;
	    w += 3;
	    break;
	  }
	case op_line:		frame->line= (int)w[0];						w += 1;  break;
	case op_makeState:	l[w[0]]= bn_vector(w[1], 0);					w += 2;  break;
	case op_openHome:	break;		/* the function that began the call did it */
	case op_argument:
	  l[w[0]]= w[2] < asVector(l[w[1]])->size ? asVector(l[w[1]])->elements[w[2]] : bn_nil;
	  w += 3;
	  break;
	case op_nextArgument:
	  {
	    uintptr_t index= (uintptr_t)l[w[2]];	/* a number, not an object */
	    l[w[0]]= index < asVector(l[w[1]])->size ? asVector(l[w[1]])->elements[index] : bn_nil;
	    l[w[2]]= (oop)(index + 1);
	    w += 3;
	    break;
	  }
	case op_jolt:
	  {
	    /* Jolt code gets the closure and the locations.  It answers 0, or the value for a return. */
	    oop closure= k[w[0]], answer= ((oop (*)(oop, oop *))((struct bn_closure *)closure)->method)(l[0], l);
	    if (answer) return answer;
	    w += 1;
	    break;
	  }
	}
    }
  return bn_fail("badCode", "the end of the flat code", bn_nil, code);
}

/* ---- calls that begin in the interpreter ---- */

static __attribute__((noinline)) oop runWithHome(oop code, oop *l, struct bn_frame *frame)
{
  struct bn_home home;
  oop answer= 0;
  bn_openHome(&home);
  if (_setjmp(home.jump)) return home.result;
  answer= bn_run(code, l, frame, &home, 1);
  bn_closeHome(&home);
  return answer;
}

static const struct bn_function run[10];

/* The closure, or an entry of the cache, does not know the new code yet. */

static void tellClosure(oop closure)
{
  struct bn_flat *flat= asFlat(((struct bn_closure *)closure)->data);
  bn_code code= codeOf(flat);
  if (__atomic_load_n(&((struct bn_closure *)closure)->method, __ATOMIC_RELAXED) == code) return;
  __atomic_store_n(&((struct bn_closure *)closure)->method, code, __ATOMIC_RELEASE);
  if (!bn_isKindOf(closure, blockVtable)) bn_flushEntries(bn_intern(flat->info.name));
}

static oop runNewCode(oop closure, oop self, int count, const oop *a)
{
  tellClosure(closure);
  return callMethod(BN_READ(&((struct bn_closure *)closure)->method), closure, self, (uint32_t)count, a);
}

static oop interpret(oop closure, oop self, int count, const oop *arguments)
{
  oop code= ((struct bn_closure *)closure)->data, answer= 0;
  struct bn_flat *flat= asFlat(code);
  struct bn_frame frame;
  oop l[flat->locations];
  warm(flat);
  if (codeOf(flat) == run[count].code && bn.hot && heatOf(flat) >= bn.heat) askForCode(flat, code, 0);
  if (codeOf(flat) != run[count].code) return runNewCode(closure, self, count, arguments);
  l[0]= closure;
  l[1]= self;
  for (int i= 0;  i < count;  ++i) l[i + 2]= arguments[i];
  for (int i= count + 2;  i < flat->locations;  ++i) l[i]= bn_nil;
  if (flat->next) l[flat->next]= (oop)(uintptr_t)flat->parameters;
  if (!bn_begin(&frame, &flat->info))
    answer= bn_fullStack();
  else
    answer= flat->home ? runWithHome(code, l, &frame) : bn_run(code, l, &frame, 0, 1);
  bn_leave(&frame);
  return answer;
}

static oop run0(oop closure, oop self)						{ return interpret(closure, self, 0, 0); }
static oop run1(oop closure, oop self, oop a)					{ return interpret(closure, self, 1, (oop[]){ a }); }
static oop run2(oop closure, oop self, oop a, oop b)				{ return interpret(closure, self, 2, (oop[]){ a, b }); }
static oop run3(oop closure, oop self, oop a, oop b, oop c)			{ return interpret(closure, self, 3, (oop[]){ a, b, c }); }
static oop run4(oop closure, oop self, oop a, oop b, oop c, oop d)		{ return interpret(closure, self, 4, (oop[]){ a, b, c, d }); }
static oop run5(oop closure, oop self, oop a, oop b, oop c, oop d, oop e)	{ return interpret(closure, self, 5, (oop[]){ a, b, c, d, e }); }

static oop run6(oop closure, oop self, oop a, oop b, oop c, oop d, oop e, oop f)
{
  return interpret(closure, self, 6, (oop[]){ a, b, c, d, e, f });
}

static oop run7(oop closure, oop self, oop a, oop b, oop c, oop d, oop e, oop f, oop g)
{
  return interpret(closure, self, 7, (oop[]){ a, b, c, d, e, f, g });
}

static oop run8(oop closure, oop self, oop a, oop b, oop c, oop d, oop e, oop f, oop g, oop h)
{
  return interpret(closure, self, 8, (oop[]){ a, b, c, d, e, f, g, h });
}

/* ---- making flat code ---- */

static const struct bn_function run[10]=
{
#define NAME(FUNCTION)	{ #FUNCTION, (bn_code)FUNCTION, 0, 0 }
  NAME(run0), NAME(run1), NAME(run2), NAME(run3), NAME(run4), NAME(run5), NAME(run6), NAME(run7), NAME(run8), { 0 }
};

bn_code bn_interpreter(int arity)	{ return run[arity < 0 ? 1 : arity].code; }

/* The prototype _flat exists before this. */

void bn_initFlat(void)
{
  s_slotAt_put_= bn_intern("_slotAt:put:");
  s_slotAt_= bn_intern("_slotAt:");
  blockVtable= bn_vtable(bn_import("_block"));
  flatVtable= bn_vtable(bn_import("_flat"));
  bn_nameFunctions("kernel", run);
}

oop bn_flat(const struct bn_flat *flat)
{
  oop code= 0;
  if (flat->arity > 8) return bn_fail("wrongArgumentCount", "a function has at most 8 parameters", bn_nil, bn_nil);
  code= bn_alloc(flatVtable, sizeof(*flat));
  *asFlat(code)= *flat;
  if (!asFlat(code)->code) asFlat(code)->code= bn_interpreter(flat->arity);
  return code;
}

oop bn_flatClosure(oop code)
{
  oop closure= bn_closure0(0, code);
  ((struct bn_closure *)closure)->method= asFlat(code)->code;
  ((struct bn_closure *)closure)->arity= asFlat(code)->arity;
  return closure;
}

/* ---- optimized code ---- */

/* The collector does not look into this table.  So a version can go away, and
 * then forget() removes it. */

static struct assumption { oop selector;  struct bn_version *version;  uintptr_t serial; } *assumptions= 0;
static size_t assumptionCount= 0, assumptionSize= 0;
static uintptr_t changes= 0;			/* the number of calls of bn_dropVersions() */

static void forget(void *serial)
{
  size_t count= 0;
  bn_lock();
  for (size_t i= 0;  i < assumptionCount;  ++i)
    if (assumptions[i].serial != (uintptr_t)serial) assumptions[count++]= assumptions[i];
  assumptionCount= count;
  bn_unlock();
}

oop bn_version(oop flat)
{
  static uintptr_t serial= 0;
  oop version= bn_alloc(bn_vtable(bn_import("_object")), sizeof(struct bn_version));
  bn_lock();
  *(struct bn_version *)version= (struct bn_version){ 1, flat, 0, ++serial, changes };
  if (bn.whenFree) bn.whenFree(version, forget, (void *)serial);
  bn_unlock();
  return version;
}

void bn_assume(oop object, oop selector)
{
  struct bn_version *version= (struct bn_version *)object;
  bn_lock();
  if (version->changes != changes) version->valid= 0;	/* the compiler can have seen an old method */
  if (assumptionCount == assumptionSize)
    {
      assumptionSize= assumptionSize * 2 + 64;
      assumptions= realloc(assumptions, assumptionSize * sizeof(*assumptions));
      if (!assumptions) abort();
    }
  assumptions[assumptionCount++]= (struct assumption){ selector, version, version->serial };
  bn_unlock();
}

static void drop(struct bn_version *version)
{
  struct bn_flat *flat= asFlat(version->flat);
  version->valid= 0;
  if (codeOf(flat) != version->code) return;
  __atomic_store_n(&flat->code, bn_interpreter(flat->arity), __ATOMIC_RELEASE);
  setHeat(flat, 0);
}

void bn_dropVersions(oop selector)
{
  size_t count= 0;
  int isUsed= 0;
  bn_lock();
  ++changes;
  for (size_t i= 0;  i < assumptionCount;  ++i)
    if (!selector || assumptions[i].selector == selector)
      {
	drop(assumptions[i].version);
	isUsed= 1;
      }
  if (isUsed && bn_isParallel) bn_pauseAll();	/* a loop on another thread leaves its old code only then */
  for (size_t i= 0;  i < assumptionCount;  ++i)
    if (assumptions[i].version->valid) assumptions[count++]= assumptions[i];
  assumptionCount= count;
  bn_unlock();
}

enum { maximumWrong= 4, levelSize= 5 };

/* The guess was wrong again.  After a few times, the next version must not
 * make it. */

static void countWrong(oop *exit, struct bn_flat *flat, size_t position)
{
  int64_t count= bn_integerValue(exit[1]) + 1;
  exit[1]= bn_integer(count);
  if (count < maximumWrong) return;
  if (!flat->refused) flat->refused= bn_bytes(flat->size);
  flat->refused[position - 1]= 1;
  drop((struct bn_version *)exit[0]);
}

oop bn_exit(oop exit, oop *outer, oop *inner, int64_t *numbers, struct bn_frame *frame, struct bn_frame *frames, struct bn_home *home)
{
#define N(OBJECT)	((size_t)bn_integerValue(OBJECT))
#define LOCATION(N)	((N) < size ? outer + (N) : inner + ((N) - size))
  oop *e= asVector(exit)->elements, *each= e + 5;
  size_t size= (size_t)asFlat(each[0])->locations, last= (asVector(exit)->size - 5) / levelSize - 1;
  for (size_t i= 0;  i < asVector(e[2])->size;  ++i)
    {
      size_t n= N(asVector(e[2])->elements[i]);
      *LOCATION(n)= bn_integer(numbers[n]);
    }
  for (size_t i= 0;  i < asVector(e[3])->size;  i += 2) *LOCATION(N(asVector(e[3])->elements[i]))= asVector(e[3])->elements[i + 1];
  for (size_t i= 0;  i < asVector(e[4])->size;  i += 3)
    {
      oop *variable= asVector(e[4])->elements + i;
      asVector(*LOCATION(N(variable[0])))->elements[N(variable[1])]= *LOCATION(N(variable[2]));
    }
  frame->line= (int)N(each[4]);
  for (size_t i= 0;  i < last;  ++i)
    {
      struct bn_flat *flat= asFlat(each[(i + 1) * levelSize]);
      frames[i]= (struct bn_frame){ i ? frames + i - 1 : frame, &flat->info, frame->context, (int)N(each[(i + 1) * levelSize + 4]) };
    }
  frame->context->frame= last ? frames + last - 1 : frame;
  if (e[1] != bn_nil)
    countWrong(e, asFlat(each[last * levelSize]), N(each[last * levelSize + 2]));
  else if (((struct bn_version *)e[0])->valid)	/* there is a request: come back soon */
    setHeat(asFlat(each[0]), bn.heat);
  for (;  last;  --last)
    {
      oop *level= each + last * levelSize, answer= bn_run(level[0], LOCATION(N(level[1])), frames + last - 1, 0, N(level[2]));
      frame->context->frame= frames[last - 1].caller;
      *LOCATION(N(level[3]))= answer;
    }
  if (N(each[2]) == 1)				/* a new call: this code is old */
    {
      struct bn_flat *flat= asFlat(each[0]);
      warm(flat);
      if (codeOf(flat) == bn_interpreter(flat->arity) && bn.hot && heatOf(flat) >= bn.heat) askForCode(flat, each[0], 0);
      tellClosure(outer[0]);
    }
  return bn_run(each[0], outer, frame, home, N(each[2]));
}
