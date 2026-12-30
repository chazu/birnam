/* bn.h -- the seed kernel of birnam.
 *
 * Rules:
 *
 *   1. An oop is the address of a payload.  The word before the payload holds
 *      the vtable.  There are no tagged integers.  The word 0 is not an object:
 *      a send to it fails.  "nothing" is the object bn_nil.
 *   2. Only the methods of a family know what is in its payloads.  The kernel
 *      knows the families that it needs for dispatch, and no others.
 *   3. Every value that crosses a send is an oop, and every method is called
 *      through a pointer of exactly its own type.
 *   4. Code calls the kernel's policies through the struct "bn".  A running
 *      system can replace each pointer in it.
 *   5. A failure is a value: an _error that the send answers.  A handler sees
 *      it first, while the calls that led to it are still active.
 *   6. The state of a computation is in its bn_context, never in a global
 *      variable, so that there can be more than one computation.
 */

#pragma once

#include <setjmp.h>
#include <stddef.h>
#include <stdint.h>

/* struct bn_object is never defined, so the compiler rejects an integer or a
 * C string as an oop. */

typedef struct bn_object *oop;

/* ---- methods ---- */

/* closure: the _closure that holds this method (and its data) */

typedef oop (*bn_method0)(oop closure, oop self);
typedef oop (*bn_method1)(oop closure, oop self, oop a);
typedef oop (*bn_method2)(oop closure, oop self, oop a, oop b);
typedef oop (*bn_method3)(oop closure, oop self, oop a, oop b, oop c);
typedef oop (*bn_method4)(oop closure, oop self, oop a, oop b, oop c, oop d);
typedef oop (*bn_method5)(oop closure, oop self, oop a, oop b, oop c, oop d, oop e);
typedef oop (*bn_method6)(oop closure, oop self, oop a, oop b, oop c, oop d, oop e, oop f);
typedef oop (*bn_method7)(oop closure, oop self, oop a, oop b, oop c, oop d, oop e, oop f, oop g);
typedef oop (*bn_method8)(oop closure, oop self, oop a, oop b, oop c, oop d, oop e, oop f, oop g, oop h);

typedef void (*bn_code)(void);		/* storage for any of the above */

/* ---- payloads of the kernel's families ---- */

struct bn_selector { size_t size;  char *elements; };		/* NUL-terminated; size excludes the NUL */
struct bn_assoc	   { oop key, value, origin; };		/* origin: the value that a library gave it, or 0 */
struct bn_closure  { bn_code method;  oop data;  int arity; };	/* arity < 0: arguments arrive in one _vector */
struct bn_vector   { size_t size;  oop elements[]; };
struct bn_vtable
{
  size_t tally;
  oop bindings, delegate;
  oop data;				/* for the use of the family */
  oop removed;				/* a _vector with the selectors of removed methods that came from a library, or nil */
};

struct bn_error
{
  oop kind, message;			/* selectors */
  oop selector, receiver;		/* of the send that failed, or nil */
  struct bn_methodinfo *method;		/* the method that ran, or 0 */
  int line;
};

/* ---- the replaceable part ---- */

struct bn_kernel
{
  oop (*bind)(oop selector, oop receiver);	/* answers the _closure to call, never 0 */
  oop (*bindIn)(oop selector, oop vtable, oop receiver);	/* the same, but the search starts at vtable */
  oop (*send0)(oop selector, oop receiver);
  oop (*send1)(oop selector, oop receiver, oop a);
  oop (*send2)(oop selector, oop receiver, oop a, oop b);
  oop (*send3)(oop selector, oop receiver, oop a, oop b, oop c);
  oop (*send4)(oop selector, oop receiver, oop a, oop b, oop c, oop d);
  oop (*send5)(oop selector, oop receiver, oop a, oop b, oop c, oop d, oop e);
  oop (*send6)(oop selector, oop receiver, oop a, oop b, oop c, oop d, oop e, oop f);
  oop (*send7)(oop selector, oop receiver, oop a, oop b, oop c, oop d, oop e, oop f, oop g);
  oop (*send8)(oop selector, oop receiver, oop a, oop b, oop c, oop d, oop e, oop f, oop g, oop h);
  void *(*pointers)(size_t size);		/* zeroed memory that can hold oops, or 0 */
  void *(*bytes)(size_t size);			/* zeroed memory that never holds oops, or 0 */
  void (*pause)(void);				/* runs at a check when the limit is up; see bn_requestPause() */
  struct bn_place *(*place)(oop object, oop name);	/* the fixed place of a slot, or &bn_noPlace.  0: there are none */
  void (*flushed)(oop selector);		/* runs after bn_flush(), or 0 */
  struct bn_stack *(*stack)(void);		/* memory for a struct bn_stack, or 0: calloc() */
  void (*switches)(struct bn_stack *to);	/* runs before a coroutine continues on another stack, or 0 */
  void (*switched)(void);			/* ... and after it, on that stack, or 0 */
  int (*thread)(void *(*function)(void *), void *argument);	/* starts a thread that can use objects.  Answers 0 if it did */
  void (*whenFree)(void *memory, void (*action)(void *data), void *data);	/* runs action when nothing refers to memory.  0: never */
  bn_code (*hot)(oop flat, size_t position);	/* the interpreter asks for machine code, or 0; see struct bn_flat */
  uint32_t heat;				/* ... after so many calls and ends of loops */
  struct bn_entry *(*entry)(oop vtable, oop selector);	/* the entry in the method cache, or 0 */
  void (*flushEntries)(oop selector);		/* see bn_flushEntries() */
  oop (*lookup)(oop vtable, oop selector);	/* see bn_lookup() */
  long (*offset)(oop vtable, oop name);		/* see bn_slotOffset() */
  oop (*fail)(const char *kind, const char *message, oop selector, oop receiver);
  oop (*intern)(const char *string);
  oop (*global)(oop name, uintptr_t make);	/* the _assoc of a global name.  If there is none: a new one, or 0 */
};

extern struct bn_kernel bn;	/* after a change of bind or a send, call bn_flush(0): compiled code remembers answers */

/* Compiled code remembers answers only if bind and the sends are those of this
 * kernel.  This makes the functions that are in bn now the correct ones.  They
 * must call the method that bn.entry() answers, and nothing else.  With 0, no
 * functions are correct, and compiled code remembers nothing. */

void bn_acceptSends(int accept);

/* The tables of the kernel are vtables whose bindings are not methods. */

extern oop bn_selectorTable;			/* selectors, in the order of their names */
extern oop bn_globalTable;			/* the _assoc of each global name */
extern oop bn_defaultLookup;			/* the #lookup:for: whose answers go to the cache */

/* Set bn.pointers and bn.bytes first, or keep the default (calloc).  A
 * collector must accept pointers one word past the start of a block. */

void bn_init(void);

/* ---- objects ---- */

extern oop bn_nil, bn_true, bn_false;
extern oop bn_retry;					/* an answer of a handler: look up the message again */

oop   bn_vtable(oop object);				/* 0 for the word 0 */
int   bn_isKindOf(oop object, oop vtable);
oop   bn_alloc(oop vtable, size_t size);		/* a payload of zero bytes */
oop   bn_delegated(oop vtable);				/* a new, empty vtable */
void *bn_pointers(size_t size);				/* stops the program if there is no memory */
void *bn_bytes(size_t size);

oop bn_intern(const char *string);			/* the unique _selector with this name */
const char *bn_name(oop selector);
oop bn_vector(size_t size, const oop *elements);	/* elements may be 0: filled with nil */

oop bn_closure0(bn_method0 method, oop data);
oop bn_closure1(bn_method1 method, oop data);
oop bn_closure2(bn_method2 method, oop data);
oop bn_closure3(bn_method3 method, oop data);
oop bn_closure4(bn_method4 method, oop data);
oop bn_closure5(bn_method5 method, oop data);
oop bn_closure6(bn_method6 method, oop data);
oop bn_closure7(bn_method7 method, oop data);
oop bn_closure8(bn_method8 method, oop data);
oop bn_collector(bn_method1 method, oop data);		/* accepts any number of arguments, in a _vector */
oop bn_answering(oop value);				/* a method that ignores its arguments and answers value */

void bn_method(oop vtable, const char *selector, oop closure);	/* sends #methodAt:put: */

oop bn_export(const char *name, oop value);		/* for a library */
oop bn_define(const char *name, oop value);		/* the same, for a program that runs */
oop bn_import(const char *name);			/* an _error if the name is not defined */
oop bn_global(const char *name);			/* the _assoc that holds the value, or an _error */
int bn_isDefined(const char *name);
oop bn_declare(const char *name);			/* the same, but a new name gets the value nil */
const char *bn_familyName(oop object);			/* the global name of the nearest prototype.  A name without _ is better */

/* A module is a shared library with the function  oop bn_module(void).  It
 * answers an _error if it cannot start.  bn_require() loads NAME.so one time,
 * from the directories in BIRNAM_PATH (separated by colons) or from ".". */

oop bn_load(const char *fileName);
oop bn_require(const char *name);
const char *bn_starting(void);				/* the name of the module that starts now, or 0 */
const char *bn_findModule(const char *name);		/* the path name of the library, or 0 */
int  bn_isProvided(const char *name);			/* true if a module with this name is there, or starts */
void bn_provide(const char *name);			/* the module is there, but not from a library */
oop  bn_modules(int fromLibraries);			/* a _vector with the names, in the order of their start */
oop  bn_names(void);					/* a _vector with the _assoc of each global name.  Those of the kernel are first */
size_t bn_kernelNames(void);				/* the number of names that the kernel gave */
void bn_withdraw(const char *name);			/* the next bn_require() loads it again */

/* Each library has a table with the names of its C functions, so that an image
 * can refer to them.  The name of a method is "Family selector", and a block in
 * it has a number after that.  A method has its source text, so that the live
 * system can show it and compile it again. */

struct bn_methodinfo { const char *name, *type, *file;  int line; };

struct bn_function { const char *name;  bn_code code;  struct bn_methodinfo *info;  const char *source; };	/* info and source can be 0 */

const struct bn_function *bn_functionFor(bn_code code);		/* or 0 */

void	    bn_nameFunctions(const char *module, const struct bn_function *functions);	/* the last one has the name 0 */
const char *bn_functionName(bn_code code, const char **module);				/* or 0 */
bn_code	    bn_functionNamed(const char *module, const char *name);			/* or 0 */

/* ---- calls ---- */

/* A send is bn.send1(selector, receiver, a).  To call a closure that is bound: */

oop bn_call0(oop closure, oop self);
oop bn_call1(oop closure, oop self, oop a);
oop bn_call2(oop closure, oop self, oop a, oop b);
oop bn_call3(oop closure, oop self, oop a, oop b, oop c);
oop bn_call4(oop closure, oop self, oop a, oop b, oop c, oop d);
oop bn_call5(oop closure, oop self, oop a, oop b, oop c, oop d, oop e);
oop bn_call6(oop closure, oop self, oop a, oop b, oop c, oop d, oop e, oop f);
oop bn_call7(oop closure, oop self, oop a, oop b, oop c, oop d, oop e, oop f, oop g);
oop bn_call8(oop closure, oop self, oop a, oop b, oop c, oop d, oop e, oop f, oop g, oop h);
oop bn_apply(oop closure, oop self, oop arguments);	/* arguments is a _vector */

void bn_flush(oop selector);				/* a method changed: forget cached methods, and all that depends on them; 0: all of them */
void bn_flushEntries(oop selector);			/* forget cached methods.  They are the same, but their code changed */
oop  bn_lookup(oop vtable, oop selector);		/* the method that every receiver gets, or nil if that is not certain */

/* A site is a word in compiled code that remembers the last method.  It points
 * to an entry of the cache.  When the entry is not valid any more, its vtable
 * becomes 0, and nothing else in it changes.  So one comparison is sufficient,
 * and a change of a method reaches all sites. */

static inline size_t bn_hash(oop a, oop b, int bits)
{
  return ((((uintptr_t)a >> 4) + (uintptr_t)b * 3) * (uintptr_t)0x9E3779B97F4A7C15u) >> (64 - bits);
}

/* An entry and a place never change, but a flush writes 0 into the vtable.  So
 * a thread can use one without a lock. */

struct bn_entry { oop vtable, selector, closure;  bn_code method;  int arity; };
struct bn_place { oop vtable, name;  size_t offset; };	/* offset: from the payload, in words */

extern struct bn_entry bn_noEntry;
extern struct bn_place bn_noPlace;

void bn_fill(struct bn_entry **site, oop selector, oop vtable, int count);	/* if the method takes count arguments */
void bn_fillPlace(struct bn_place **site, oop object, oop name);
long bn_slotOffset(oop vtable, oop name);		/* in words, or -1 if the family has no such slot at a fixed place */

/* ---- the state of one computation ---- */

struct bn_frame	  { struct bn_frame *caller;  struct bn_methodinfo *info;  struct bn_context *context;  int line; };
struct bn_handler { struct bn_handler *outer;  oop handler; };

struct bn_home					/* where a non-local return arrives */
{
  struct bn_home *outer;
  uintptr_t serial;
  struct bn_frame *frame;
  struct bn_handler *handlers;
  uintptr_t floor;
  oop result;
  struct bn_home *target;			/* for bn_openStop(): where the return goes, or 0 */
  uintptr_t targetSerial;
  int isStop;
  jmp_buf jump;
};

struct bn_context
{
  uintptr_t limit;				/* a check stops below this address.  Another thread may raise it */
  uintptr_t floor;				/* the limit while there is no request to pause */
  uintptr_t low;				/* the lowest address of the stack */
  struct bn_frame *frame;
  struct bn_handler *handlers;
  struct bn_home *homes;
  uintptr_t serial;
  int held;					/* if not 0, a request to pause waits */
  int waits;					/* there is such a request */
  int locks;					/* calls of bn_lockProcesses() without bn_unlockProcesses() */
  const char *starting;				/* the name of the module that starts now, or 0 */
  int cError;					/* errno after the last call of a C function */
  oop pending;					/* the _error of a callback, or 0.  It answers the call of the C function */
};

/* Several threads can run computations at the same time.  The kernel's tables
 * have one lock.  No send and no transfer may run while a thread has it.  It
 * can nest, and it does nothing before the second thread starts. */

extern int bn_isParallel;

void bn_lock(void);
void bn_unlock(void);
void bn_store(void *place, uintptr_t word);	/* other threads see it after all that this thread wrote before */
void bn_change(void *place, uintptr_t word);	/* the same for a part of the kernel: nothing remembers the old word */

struct bn_context *bn_context(void);
void bn_useContext(struct bn_context *context);
void bn_initContext(struct bn_context *context, void *low);

/* Every bind makes this check, and a loop must make it at its end.  It finds a
 * full stack, and it is a point where a computation can stop. */

int  bn_check(void);				/* false if the stack is full */
void bn_requestPause(struct bn_context *context);

/* Between these two, the current computation does not pause.  They can nest. */

void bn_hold(void);
void bn_release(void);

/* frame.line= 12;  records the current line */

void bn_enter(struct bn_frame *frame, struct bn_methodinfo *info);

/* A computation has the same context from its start to its end. */

static inline void bn_leave(struct bn_frame *frame)	{ frame->context->frame= frame->caller; }

/* A call through a site does not make the check, so each compiled function
 * begins with it:
 *   if (!bn_begin(&frame, &info)) { answer= bn_fullStack(); bn_leave(&frame); return answer; } */

int  bn_begin(struct bn_frame *frame, struct bn_methodinfo *info);	/* bn_enter() and bn_check() */
size_t bn_stackLeft(void);			/* in bytes */
oop  bn_fullStack(void);			/* the _error */
oop  bn_fullStackIn(oop selector, oop receiver);	/* the same for a send */

/*   struct bn_home home;
 *   bn_openHome(&home);
 *   if (_setjmp(home.jump)) return home.result;	 (bn_return has closed it)
 *   ...
 *   bn_closeHome(&home);			 before each ordinary return
 *
 * bn_return() returns only if the home is not active: it answers an _error. */

void bn_openHome(struct bn_home *home);
void bn_closeHome(struct bn_home *home);
oop  bn_return(struct bn_home *home, uintptr_t serial, oop value);

/* The same for code that must run before a non-local return goes on:
 *   bn_openStop(&home);
 *   if (_setjmp(home.jump)) { ...;  return bn_return(home.target, home.targetSerial, home.result); } */

void bn_openStop(struct bn_home *home);

/* ---- coroutines ---- */

/* The stack of a coroutine.  While it does not run, a collector must look into
 * the part from pointer to base.  In free memory, pointer must be 0. */

struct bn_stack
{
  char *low;					/* the lowest address */
  void *volatile pointer;			/* 0 while the coroutine runs */
  char *base;					/* the first address above the stack */
};

enum { bn_new, bn_stopped, bn_running, bn_ended };

struct bn_coroutine				/* the payload of _coroutine */
{
  struct bn_context context;
  struct bn_stack *stack;			/* 0 before the start and after the end */
  void *mapping;
  void *fiber;					/* for the address sanitizer */
  struct bn_coroutine *last;			/* the one that ran before the switch to this one */
  oop block;
  oop value;					/* what the next bn_transfer() to this one gives, or the answer of the block */
  oop next;					/* it continues when this one ends.  At first: the one that started this one */
  int state;
};

extern size_t bn_stackSize;			/* for the next coroutines, in bytes.  A page uses no memory before its first use */

oop bn_coroutine(oop family, oop block);	/* the block can have a parameter: the value of the first transfer */
oop bn_currentCoroutine(void);
oop bn_transfer(oop to, oop value);		/* the current one stops here, until a transfer to it.  Answers the value of that */
void bn_initCoroutines(void);

/* Request a pause of the computation that runs, again and again: after so many
 * microseconds.  0: never. */

void bn_timeSlice(unsigned microseconds);

/* ---- threads ---- */

/* A thread runs a coroutine, and that coroutine can later continue on another
 * thread.  Each thread remembers one object for the scheduler: the process that
 * runs there.  A plain bn_transfer() does not change it. */

oop  bn_currentProcess(void);			/* or nil */
void bn_setProcess(oop process);
void bn_pauseAll(void);				/* bn_requestPause() for each computation that runs */
oop  bn_startThread(oop block);			/* the block must not end */

/* The lock of the scheduler.  The current computation does not pause while it
 * has the lock.  The lock can nest.  At a transfer, the coroutine that
 * continues has the lock if it had it when it stopped, and not otherwise. */

void bn_lockProcesses(void);
void bn_unlockProcesses(void);

/* For a thread that has the lock and nothing to do: wait without the lock for
 * a bn_signalProcess(), or until a time.  -1: no such time.  Answers 0 without
 * a wait if there is no time and all other threads wait, too. */

int64_t bn_time(void);				/* in microseconds, from any fixed start */
int  bn_waitForProcess(int64_t until);
void bn_signalProcess(void);

_Noreturn void bn_stop(const char *message, const char *detail);	/* for a failure that cannot be a value */
void bn_printFrames(void);			/* the active calls, newest first, on stderr */

/* ---- failures ---- */

/* Makes an _error and sends #handle: to each handler, newest first, until one
 * answers something else than the _error.  That answer is the value of the
 * operation that failed.  While a handler runs, only the outer ones are active. */

oop  bn_fail(const char *kind, const char *message, oop selector, oop receiver);
int  bn_isError(oop object);
int  bn_isErrorFamily(oop vtable);
void bn_pushHandler(struct bn_handler *handler, oop object);
void bn_popHandler(struct bn_handler *handler);

/* ---- values (values.c) ---- */

/* The families of literals and blocks.  A library can put them below its own
 * prototypes with  _integer _vtable _delegate: Number _vtable. */

struct bn_block					/* a block is also a _closure */
{
  struct bn_closure closure;
  oop outer;					/* the block that contains this one, or nil */
  oop state;					/* the variables that inner blocks use: a _vector or nil */
  struct bn_home *home;				/* where ^ goes, or 0 */
  uintptr_t serial;
};

void bn_initValues(void);

oop	bn_integer(int64_t value);		/* a small number is always the same object */
int64_t bn_integerValue(oop integer);
int	bn_isInteger(oop object);
oop	bn_character(int64_t value);		/* the same */
int64_t bn_characterValue(oop character);
int	bn_isCharacter(oop object);
oop	bn_float(double value);
double	bn_floatValue(oop number);
int	bn_isFloat(oop object);
oop	bn_text(const char *elements, size_t size);	/* a _string.  Its payload is a struct bn_selector */
oop	bn_byteArray(const char *elements, size_t size);
int	bn_isBytes(oop object);			/* a _string, a _byteArray or a _selector */
oop	bn_block(bn_code code, int arity, oop outer, oop state, struct bn_home *home, uintptr_t serial);

static inline oop bn_boolean(int value)		{ return value ? bn_true : bn_false; }

/* The test of a condition: 1, 0, or -1 for an _error.  nil is false. */

static inline int bn_test(oop value)
{
  if (value == bn_true) return 1;
  if (value == bn_false || value == bn_nil) return 0;
  return bn_isError(value) ? -1 : 1;
}

/* ---- sends from compiled code ---- */

/* Another thread can change a site at any time.  The processor reads the words
 * of the entry after the address of the entry, because they depend on it.  The
 * thread sanitizer does not know this rule. */

#if defined(__SANITIZE_THREAD__)
# define BN_READ(PLACE)		__atomic_load_n(PLACE, __ATOMIC_ACQUIRE)
#elif defined(__has_feature)
# if __has_feature(thread_sanitizer)
#  define BN_READ(PLACE)	__atomic_load_n(PLACE, __ATOMIC_ACQUIRE)
# endif
#endif
#if !defined(BN_READ)
# define BN_READ(PLACE)		__atomic_load_n(PLACE, __ATOMIC_RELAXED)
#endif

#define BN_VTABLE(OBJECT)	(((oop *)(OBJECT))[-1])
#define BN_HIT(ENTRY, RECEIVER)	((RECEIVER) && __builtin_expect(BN_READ(&(ENTRY)->vtable) == BN_VTABLE(RECEIVER), 1))

static inline oop bn_site0(struct bn_entry **site, oop selector, oop r)
{
  struct bn_entry *entry= BN_READ(site);
  if (BN_HIT(entry, r)) return ((bn_method0)entry->method)(entry->closure, r);
  bn_fill(site, selector, bn_vtable(r), 0);
  return bn.send0(selector, r);
}

static inline oop bn_site1(struct bn_entry **site, oop selector, oop r, oop a)
{
  struct bn_entry *entry= BN_READ(site);
  if (BN_HIT(entry, r)) return ((bn_method1)entry->method)(entry->closure, r, a);
  bn_fill(site, selector, bn_vtable(r), 1);
  return bn.send1(selector, r, a);
}

static inline oop bn_site2(struct bn_entry **site, oop selector, oop r, oop a, oop b)
{
  struct bn_entry *entry= BN_READ(site);
  if (BN_HIT(entry, r)) return ((bn_method2)entry->method)(entry->closure, r, a, b);
  bn_fill(site, selector, bn_vtable(r), 2);
  return bn.send2(selector, r, a, b);
}

static inline oop bn_site3(struct bn_entry **site, oop selector, oop r, oop a, oop b, oop c)
{
  struct bn_entry *entry= BN_READ(site);
  if (BN_HIT(entry, r)) return ((bn_method3)entry->method)(entry->closure, r, a, b, c);
  bn_fill(site, selector, bn_vtable(r), 3);
  return bn.send3(selector, r, a, b, c);
}

/* #_slotAt: and #_slotAt:put: */

static inline oop bn_slot(struct bn_place **site, oop selector, oop r, oop name)
{
  struct bn_place *entry= BN_READ(site);
  if (BN_HIT(entry, r)) return ((oop *)r)[entry->offset];
  bn_fillPlace(site, r, name);
  return bn.send1(selector, r, name);
}

static inline oop bn_setSlot(struct bn_place **site, oop selector, oop r, oop name, oop value)
{
  struct bn_place *entry= BN_READ(site);
  if (BN_HIT(entry, r)) return ((oop *)r)[entry->offset]= value;
  bn_fillPlace(site, r, name);
  return bn.send2(selector, r, name, value);
}

/* ---- ordinary objects (object.c) ---- */

/* The kernel does not know how these store their slots.  Compiled code uses
 * the messages #_slotAt: and #_slotAt:put:, and so must everything else. */

void bn_initObjects(void);

/* The names of the fixed slots of an object, with spaces between them.  A - in
 * front: the object has no slots.  A * in front: its behavior belongs to it alone. */

const char *bn_shape(oop object);
oop bn_layout(oop object);			/* the object with the places of its slots, or 0 */

/* ---- the flat form of functions (flat.c) ---- */

/* The payload of a _flat.  It is the data of the closure that runs it.
 *
 * The interpreter counts the calls and the ends of loops.  At the limit it
 * calls bn.hot() with the position 0 at the start of a call, and then uses the
 * code that bn.hot() has put into the _flat, if there is any.  At the end of a
 * loop the position is that of the next operation.  The answer is a function
 * that continues there, like bn_run(), or 0:
 *   oop loop(oop *locations, struct bn_frame *frame, struct bn_home *home) */

struct bn_flat
{
  bn_code code;					/* 0 in bn_flat(): the interpreter */
  oop owner;					/* what the compiler wants to keep with it */
  oop literals;					/* a _vector */
  uint32_t *words;
  size_t size;					/* the number of words */
  int arity;					/* as in a closure */
  int parameters;				/* the number of parameters with names */
  int locations;				/* the number of words for values in the frame */
  int state;					/* the location of the state vector, or 0 */
  int next;					/* the location of the index of the next argument, or 0 */
  int home;					/* true if a block returns to this function */
  uint32_t heat;				/* the count */
  struct bn_site *sites;			/* what the sends found, or 0: one for each word.  Only those of sends and slots have a use */
  uint8_t *refused;				/* 1 at the position of an operation where a guess was wrong too often, or 0 */
  struct bn_methodinfo info;
};

struct bn_site { struct bn_entry *entry;  uint32_t changes; };	/* changes: how often the family of the receiver was another one */

enum { bn_blockOuter= 1, bn_blockState= 2, bn_blockHome= 4, bn_blockHomes= 8 };

extern const char *bn_operations[];		/* the names of the operations and the kinds of their operands */

oop bn_flat(const struct bn_flat *flat);
oop bn_flatClosure(oop code);
void bn_initFlat(void);				/* bn_initValues() calls it */
bn_code bn_interpreter(int arity);		/* the function that interprets a _flat with this arity */

/* Continue at a position (from 1) of a call that began somewhere else.  Who
 * began it also ends it, and answers the value of bn_run(). */

oop bn_run(oop code, oop *locations, struct bn_frame *frame, struct bn_home *home, size_t position);

/* ---- optimized code (flat.c) ---- */

/* Optimized code is correct as long as its assumptions are true: that certain
 * selectors find the same methods.  They belong to a version.  When a method
 * with such a selector changes, valid becomes 0, and the _flat goes back to the
 * interpreter.  The code looks at valid at its start and after each operation
 * that can run unknown code. */

struct bn_version { uintptr_t valid;  oop flat;  bn_code code;  uintptr_t serial, changes; };	/* code: for calls, or 0 */

oop  bn_version(oop flat);			/* an object with this payload */
void bn_assume(oop version, oop selector);
void bn_dropVersions(oop selector);		/* bn_flush() calls it */

/* The code can have methods and blocks in it that it would call otherwise, each
 * with its own locations, and it can keep integers as numbers.  When a guess
 * is wrong, or the version is not valid any more, it returns the answer of
 * bn_exit().  This gives the interpreter the state that it would have, and lets
 * it finish all the calls.  exit is a _vector:
 *
 *   the version, a count or nil if there was no guess,
 *   a _vector with the locations of the numbers, a _vector with pairs of a location and its object,
 *   a _vector with triples for variables that blocks share: the location of the state vector, the index
 *   in it, and the location that has the value,
 *   and for each call, the outermost first: _flat, first location, position, location of the result, line
 *
 * The locations of the outermost call are at outer.  The others are at inner,
 * and their frames are in frames. */

oop bn_exit(oop exit, oop *outer, oop *inner, int64_t *numbers, struct bn_frame *frame, struct bn_frame *frames, struct bn_home *home);

/* ---- machine code (code.c) ---- */

void *bn_codeAllocate(size_t size);		/* memory that the processor can execute.  Stops the program if there is none */
void  bn_codeWrite(void *to, const void *from, size_t size);	/* the only way to change it */
void  bn_codeFree(void *code);
size_t bn_codeSize(void);			/* the number of bytes in use */

/* ---- the memory of C programs (alien.c) ---- */

struct bn_memory { char *address;  size_t size;  oop type, owner; };	/* size 0: not known.  owner keeps the memory alive */

/* The kinds of C types.  A string is a pointer whose value in birnam is a copy of the text. */

enum { bn_cVoid, bn_cBoolean, bn_cSigned, bn_cUnsigned, bn_cFloat, bn_cPointer, bn_cString, bn_cStructure, bn_cArray, bn_cWide= 64 };

void bn_initMemory(void);
oop  bn_memory(oop prototype, size_t size);				/* new memory */
oop  bn_memoryAt(oop prototype, void *address, size_t size, oop owner);
oop  bn_cStore(int kind, size_t size, oop prototype, oop value, void *place);	/* what must stay alive, or an _error */
oop  bn_cLoad(int kind, size_t size, oop prototype, const void *place);
oop  bn_cResult(int kind, size_t size, oop prototype, const void *place);	/* the same, and it keeps errno */
void bn_cAnswer(int kind, size_t size, oop prototype, oop value, void *place);	/* from a block to C */
void bn_cLeave(struct bn_frame *frame);					/* bn_leave(), for machine code */
void bn_cClear(void);							/* errno= 0 */
int  bn_cError(void);							/* errno after the last call */
oop  bn_cGetter(oop field);						/* closures for a field: see alien.c */
oop  bn_cSetter(oop field);

/* ---- images (image.c) ---- */

/* An image is a module whose objects are in the data of the library.  Object
 * number n is at words + n.  compiler/image writes it.
 *
 * A target is an object that can exist already.  Each line of its paths is a
 * letter, a name, and in some cases a tab and a shape:
 *
 *   S selector			A the _assoc of a global name	R the same, and it must have a value
 *   V the value of a name	T the vtable of that value	M the vtable of that vtable
 *   L the layout of the value	Y the vtable of that layout	C a C function: module, tab, name
 *   I a small integer			H a character
 *
 * The first path that leads to an object is the correct one.  If there is
 * none, the target is the copy in the image.  If there is one, it gets the
 * message #_updateFrom: with the copy. */

union bn_word { uint64_t n;  void *p;  bn_code code; };

struct bn_target { const char *paths;  uint32_t copy; };	/* copy: the number of the object, or 0 */
struct bn_fixup	 { uint32_t word, target; };			/* this word refers to this target */

enum { bn_imageVersion= 3 };			/* changes with the payloads of the kernel's families */

struct bn_image
{
  int version;
  union bn_word *words;
  const char *const *modules;			/* the libraries that it needs.  The last one is 0 */
  const char *const *contents;			/* the names of the source modules in it.  The last one is 0 */
  const struct bn_target *targets;
  size_t targetCount;
  const struct bn_fixup *fixups;
  size_t fixupCount;
  uint32_t loaded;				/* a _vector with the objects that get #_loaded */
  uint32_t start;				/* a _vector with a block to run at the end, or with nothing */
};

oop  bn_writeObject(oop image, oop object);	/* one word of the payload.  Answers an _error if that is not possible */
oop  bn_writeInteger(oop image, int64_t value);
oop  bn_writeBytes(oop image, const void *bytes, size_t size);	/* a pointer to these bytes */
oop  bn_loadImage(const struct bn_image *image);
void bn_initImages(void);			/* each family of the kernel gets #_writeOn: */
extern const char bn_header[];			/* the text of this file */

/* ---- the collector (collector.c) ---- */

void bn_useCollector(void);			/* call it first in main() */
