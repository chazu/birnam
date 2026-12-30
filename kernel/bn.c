/* bn.c -- see bn.h for the rules that this file obeys. */

#define _GNU_SOURCE

#include "bn.h"

#include <dlfcn.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

enum { cacheBits= 11, cacheSize= 1 << cacheBits, /* sets of two entries */ collects= -1, initialBindings= 4, reserve= 64 * 1024 };

oop bn_nil, bn_true, bn_false, bn_retry;

static oop objectVtable, selectorVtable, assocVtable, closureVtable, vectorVtable, vtableVtable, errorVtable;
static oop s_lookup_for_, s_methodAt_put_, s_doesNotUnderstand_, s_handle_;
static oop moduleTable;		/* a vtable whose bindings are { name of a loaded module, true } */

oop bn_selectorTable, bn_globalTable, bn_defaultLookup;

static struct bn_selector *asSelector(oop object)	{ return (struct bn_selector *)object; }
static struct bn_assoc	  *asAssoc   (oop object)	{ return (struct bn_assoc    *)object; }
static struct bn_closure  *asClosure (oop object)	{ return (struct bn_closure  *)object; }
static struct bn_vector	  *asVector  (oop object)	{ return (struct bn_vector   *)object; }
static struct bn_vtable	  *asVtable  (oop object)	{ return (struct bn_vtable   *)object; }

/* The method changes when a function gets machine code. */

static inline bn_code methodOf(oop closure)		{ return BN_READ(&asClosure(closure)->method); }

static void setVtable(oop object, oop vtable)		{ ((oop *)object)[-1]= vtable; }

oop bn_vtable(oop object)				{ return object ? ((oop *)object)[-1] : 0; }

static int isBelow(oop vtable, oop family)
{
  if (!vtable) return 0;
  while (vtable != bn_nil && vtable != family) vtable= asVtable(vtable)->delegate;
  return vtable == family;
}

int bn_isKindOf(oop object, oop family)			{ return isBelow(bn_vtable(object), family); }

const char *bn_name(oop selector)			{ return asSelector(selector)->elements; }

/* ---- threads ---- */

int bn_isParallel= 0;

static pthread_mutex_t kernelLock;
static pthread_once_t lockOnce= PTHREAD_ONCE_INIT;

static void makeLock(void)
{
  pthread_mutexattr_t attributes;
  pthread_mutexattr_init(&attributes);
  pthread_mutexattr_settype(&attributes, PTHREAD_MUTEX_RECURSIVE);
  pthread_mutex_init(&kernelLock, &attributes);
  pthread_mutexattr_destroy(&attributes);
}

void bn_lock(void)
{
  if (!bn_isParallel) return;
  pthread_once(&lockOnce, makeLock);
  pthread_mutex_lock(&kernelLock);
}

void bn_unlock(void)		{ if (bn_isParallel) pthread_mutex_unlock(&kernelLock); }

static oop unlocked(oop value)	{ bn_unlock();  return value; }

void bn_store(void *place, uintptr_t word)	{ __atomic_store_n((uintptr_t *)place, word, __ATOMIC_RELEASE); }

void bn_change(void *place, uintptr_t word)
{
  bn_lock();
  bn_flush(0);
  bn_store(place, word);
  bn_flush(0);
  bn_unlock();
}

/* ---- the state of one computation ---- */

static struct bn_context mainContext;
static _Thread_local struct bn_context *current;

/* Not inline: a computation can continue on another thread after a call, and
 * the compiler must then not use the old address of a thread-local variable. */

__attribute__((noinline)) struct bn_context *bn_context(void)	{ return current; }
void bn_useContext(struct bn_context *context)			{ current= context; }

void bn_initContext(struct bn_context *context, void *low)
{
  memset(context, 0, sizeof(*context));
  context->low= (uintptr_t)low;
  context->floor= context->limit= context->low + 2 * reserve;
}

static void *stackLow(void)
{
#if defined(__APPLE__)
  pthread_t self= pthread_self();
  return (char *)pthread_get_stackaddr_np(self) - pthread_get_stacksize_np(self);
#else
  pthread_attr_t attributes;
  void *low= 0;
  size_t size= 0;
  pthread_getattr_np(pthread_self(), &attributes);
  pthread_attr_getstack(&attributes, &low, &size);
  pthread_attr_destroy(&attributes);
  return low;
#endif
}

void bn_requestPause(struct bn_context *context)
{
  __atomic_store_n(&context->limit, UINTPTR_MAX, __ATOMIC_RELEASE);
}

void bn_hold(void)		{ ++bn_context()->held; }

void bn_release(void)
{
  struct bn_context *context= bn_context();
  if (--context->held || !context->waits) return;
  context->waits= 0;
  bn_requestPause(context);
}

/* The floor is one reserve higher while no overflow is in progress, so that
 * there is room to report a full stack. */

static void setFloor(struct bn_context *context, uintptr_t floor)
{
  uintptr_t old= context->floor;
  context->floor= floor;
  /* this keeps a request to pause */
  __atomic_compare_exchange_n(&context->limit, &old, floor, 0, __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE);
}

__attribute__((noinline)) static int slowCheck(uintptr_t here)
{
  struct bn_context *context= bn_context();
  if (__atomic_load_n(&context->limit, __ATOMIC_ACQUIRE) == UINTPTR_MAX)
    {
      __atomic_store_n(&context->limit, context->floor, __ATOMIC_RELEASE);
      if (context->held) context->waits= 1;
      else if (bn.pause) bn.pause();
    }
  return here >= bn_context()->floor;
}

/* This is in every send, so it reads "current" directly: there is no call
 * before it that could change the thread. */

static inline int check(void)
{
  uintptr_t here= (uintptr_t)__builtin_frame_address(0);
  return here >= __atomic_load_n(&current->limit, __ATOMIC_RELAXED) || slowCheck(here);
}

int bn_check(void)					{ return check(); }

size_t bn_stackLeft(void)
{
  char here= 0;
  uintptr_t low= bn_context()->floor;
  return (uintptr_t)&here > low ? (uintptr_t)&here - low : 0;
}

void bn_enter(struct bn_frame *frame, struct bn_methodinfo *info)
{
  struct bn_context *context= bn_context();
  frame->caller= context->frame;
  frame->context= context;
  frame->info= info;
  frame->line= info->line;
  context->frame= frame;
}

int bn_begin(struct bn_frame *frame, struct bn_methodinfo *info)
{
  struct bn_context *context= current;
  uintptr_t here= (uintptr_t)frame;
  frame->caller= context->frame;
  frame->context= context;
  frame->info= info;
  frame->line= info->line;
  context->frame= frame;
  return here >= __atomic_load_n(&context->limit, __ATOMIC_RELAXED) || slowCheck(here);
}

void bn_openHome(struct bn_home *home)
{
  struct bn_context *context= bn_context();
  home->outer= context->homes;
  home->serial= ++context->serial;
  home->frame= context->frame;
  home->handlers= context->handlers;
  home->floor= context->floor;
  home->result= bn_nil;
  home->target= 0;
  home->isStop= 0;
  context->homes= home;
}

void bn_openStop(struct bn_home *home)
{
  bn_openHome(home);
  home->isStop= 1;
}

void bn_closeHome(struct bn_home *home)			{ bn_context()->homes= home->outer; }

oop bn_return(struct bn_home *target, uintptr_t serial, oop value)
{
  struct bn_context *context= bn_context();
  struct bn_home *home= context->homes, *stop= 0;
  while (home && !(home == target && home->serial == serial))
    {
      if (home->isStop && !stop) stop= home;
      home= home->outer;
    }
  if (!home) return bn_fail("deadReturn", "the method of this block has already returned", bn_nil, bn_nil);
  if (stop)
    {
      stop->target= home;
      stop->targetSerial= serial;
      home= stop;
    }
  context->homes= home->outer;
  context->frame= home->frame;
  context->handlers= home->handlers;
  setFloor(context, home->floor);
  home->result= value;
  _longjmp(home->jump, 1);
}

/* ---- failures ---- */

/* For a failure that cannot be a value, because there is no memory for it or
 * the kernel does not exist yet. */

void bn_printFrames(void)
{
  struct bn_context *context= bn_context();
  struct bn_frame *frame= context ? context->frame : 0;
  for (;  frame;  frame= frame->caller)
    fprintf(stderr, "  %s:%d %s %s\n", frame->info->file, frame->line, frame->info->type, frame->info->name);
}

_Noreturn void bn_stop(const char *message, const char *detail)
{
  fflush(stdout);
  fprintf(stderr, "birnam: %s%s\n", message, detail);
  bn_printFrames();
  exit(1);
}

int bn_isError(oop object)				{ return bn_isKindOf(object, errorVtable); }
int bn_isErrorFamily(oop vtable)			{ return isBelow(vtable, errorVtable); }

void bn_pushHandler(struct bn_handler *handler, oop object)
{
  struct bn_context *context= bn_context();
  handler->outer= context->handlers;
  handler->handler= object;
  context->handlers= handler;
}

void bn_popHandler(struct bn_handler *handler)		{ bn_context()->handlers= handler->outer; }

oop bn_fail(const char *kind, const char *message, oop selector, oop receiver)
{
  return bn.fail(kind, message, selector, receiver);
}

static oop fail(const char *kind, const char *message, oop selector, oop receiver)
{
  struct bn_context *context= bn_context();
  struct bn_handler *saved= context->handlers, *handler= 0;
  oop error= bn_alloc(errorVtable, sizeof(struct bn_error)), answer= error;
  struct bn_error *payload= (struct bn_error *)error;
  payload->kind= bn_intern(kind);
  payload->message= bn_intern(message);
  payload->selector= selector ? selector : bn_nil;
  payload->receiver= receiver ? receiver : bn_nil;
  payload->method= context->frame ? context->frame->info : 0;
  payload->line= context->frame ? context->frame->line : 0;
  for (handler= saved;  handler && answer == error;  handler= handler->outer)
    {
      context->handlers= handler->outer;
      answer= bn.send1(s_handle_, handler->handler, error);
      if (bn_isError(answer)) answer= error;	/* a handler that fails has not handled anything */
    }
  context->handlers= saved;
  return answer;
}

static oop wrongType(const char *message, oop receiver)	{ return bn_fail("wrongType", message, bn_nil, receiver); }

/* ---- memory ---- */

static void *callocate(size_t size)			{ return calloc(1, size); }

void *bn_pointers(size_t size)
{
  void *memory= bn.pointers(size);
  if (!memory) bn_stop("out of memory", "");
  return memory;
}

void *bn_bytes(size_t size)
{
  void *memory= bn.bytes(size);
  if (!memory) bn_stop("out of memory", "");
  return memory;
}

oop bn_alloc(oop vtable, size_t size)
{
  oop *header= 0;
  if (size > SIZE_MAX - sizeof(oop)) bn_stop("object too large", "");
  if (!size) size= 1;		/* an oop must point into its own block, not past the end */
  header= bn_pointers(sizeof(oop) + size);
  *header= vtable;
  return (oop)(header + 1);
}

/* ---- the kernel's objects ---- */

oop bn_vector(size_t size, const oop *elements)
{
  oop vector= 0;
  size_t i;
  if (size > (SIZE_MAX - sizeof(struct bn_vector)) / sizeof(oop)) bn_stop("vector too large", "");
  vector= bn_alloc(vectorVtable, sizeof(struct bn_vector) + size * sizeof(oop));
  asVector(vector)->size= size;
  for (i= 0;  i < size;  ++i) asVector(vector)->elements[i]= elements ? elements[i] : bn_nil;
  return vector;
}

static oop newVtable(oop vtable, oop delegate)
{
  oop object= bn_alloc(vtable, sizeof(struct bn_vtable));
  asVtable(object)->bindings= bn_vector(initialBindings, 0);
  asVtable(object)->delegate= delegate;
  asVtable(object)->data= bn_nil;
  asVtable(object)->removed= bn_nil;
  return object;
}

oop bn_delegated(oop vtable)				{ return newVtable(bn_vtable(vtable), vtable); }

static oop newAssoc(oop key, oop value)
{
  oop assoc= bn_alloc(assocVtable, sizeof(struct bn_assoc));
  asAssoc(assoc)->key= key;
  asAssoc(assoc)->value= value;
  asAssoc(assoc)->origin= 0;
  return assoc;
}

static oop newSelector(const char *string)
{
  oop selector= bn_alloc(selectorVtable, sizeof(struct bn_selector));
  size_t size= strlen(string);
  asSelector(selector)->size= size;
  asSelector(selector)->elements= bn_bytes(size + 1);
  memcpy(asSelector(selector)->elements, string, size);
  return selector;
}

static oop newClosure(bn_code method, int arity, oop data)
{
  oop closure= bn_alloc(closureVtable, sizeof(struct bn_closure));
  asClosure(closure)->method= method;
  asClosure(closure)->arity= arity;
  asClosure(closure)->data= data ? data : bn_nil;
  return closure;
}

oop bn_closure0(bn_method0 method, oop data)	{ return newClosure((bn_code)method, 0, data); }
oop bn_closure1(bn_method1 method, oop data)	{ return newClosure((bn_code)method, 1, data); }
oop bn_closure2(bn_method2 method, oop data)	{ return newClosure((bn_code)method, 2, data); }
oop bn_closure3(bn_method3 method, oop data)	{ return newClosure((bn_code)method, 3, data); }
oop bn_closure4(bn_method4 method, oop data)	{ return newClosure((bn_code)method, 4, data); }
oop bn_closure5(bn_method5 method, oop data)	{ return newClosure((bn_code)method, 5, data); }
oop bn_closure6(bn_method6 method, oop data)	{ return newClosure((bn_code)method, 6, data); }
oop bn_closure7(bn_method7 method, oop data)	{ return newClosure((bn_code)method, 7, data); }
oop bn_closure8(bn_method8 method, oop data)	{ return newClosure((bn_code)method, 8, data); }
oop bn_collector(bn_method1 method, oop data)	{ return newClosure((bn_code)method, collects, data); }

static oop answerData(oop closure, oop self, oop arguments)	{ return asClosure(closure)->data; }

oop bn_answering(oop value)				{ return bn_collector(answerData, value); }

/* ---- tables ---- */

static void insert(oop table, size_t index, oop element)
{
  struct bn_vtable *vtable= asVtable(table);
  oop *elements= 0;
  if (vtable->tally == asVector(vtable->bindings)->size)
    {
      oop bindings= bn_vector(vtable->tally * 2, 0);
      memcpy(asVector(bindings)->elements, asVector(vtable->bindings)->elements, vtable->tally * sizeof(oop));
      vtable->bindings= bindings;
    }
  elements= asVector(vtable->bindings)->elements;
  memmove(elements + index + 1, elements + index, (vtable->tally - index) * sizeof(oop));
  elements[index]= element;
  vtable->tally++;
}

static oop *findKey(oop table, oop key)			/* the place of the assoc, or 0 */
{
  oop *assocs= asVector(asVtable(table)->bindings)->elements;
  size_t i;
  for (i= asVtable(table)->tally;  i--;)
    if (asAssoc(assocs[i])->key == key) return assocs + i;
  return 0;
}

static void removeAt(oop table, oop *assoc)
{
  oop *end= asVector(asVtable(table)->bindings)->elements + asVtable(table)->tally--;
  memmove(assoc, assoc + 1, (size_t)(end - assoc - 1) * sizeof(oop));
  end[-1]= bn_nil;
}

oop bn_intern(const char *string)	{ return bn.intern(string); }

static oop intern(const char *string)
{
  oop *selectors= 0, selector= 0;
  size_t low= 0, high= 0;
  bn_lock();
  selectors= asVector(asVtable(bn_selectorTable)->bindings)->elements;
  high= asVtable(bn_selectorTable)->tally;
  while (low < high)
    {
      size_t mid= (low + high) / 2;
      int order= strcmp(bn_name(selectors[mid]), string);
      if (!order) return unlocked(selectors[mid]);
      if (order < 0) low= mid + 1;  else high= mid;
    }
  selector= newSelector(string);
  insert(bn_selectorTable, low, selector);
  return unlocked(selector);
}

static oop findIn(oop table, oop key)			/* the assoc, or 0 */
{
  oop *assoc= 0;
  bn_lock();
  assoc= findKey(table, key);
  return unlocked(assoc ? *assoc : 0);
}

static oop global(oop name, uintptr_t make)
{
  oop assoc= 0;
  bn_lock();
  assoc= findIn(bn_globalTable, name);
  if (!assoc && make) insert(bn_globalTable, asVtable(bn_globalTable)->tally, assoc= newAssoc(name, bn_nil));
  return unlocked(assoc);
}

oop bn_define(const char *name, oop value)	{ return asAssoc(bn.global(bn_intern(name), 1))->value= value; }

oop bn_export(const char *name, oop value)
{
  struct bn_assoc *assoc= asAssoc(bn.global(bn_intern(name), 1));
  return assoc->origin= assoc->value= value;
}

oop bn_global(const char *name)
{
  oop key= bn_intern(name), assoc= bn.global(key, 0);
  return assoc ? assoc : bn_fail("undefinedName", "no value has this name", key, bn_nil);
}

oop bn_import(const char *name)
{
  oop key= bn_intern(name), assoc= bn.global(key, 0);
  return assoc ? asAssoc(assoc)->value : bn_fail("undefinedName", "no value has this name", key, bn_nil);
}

int bn_isDefined(const char *name)	{ return bn.global(bn_intern(name), 0) != 0; }

oop bn_declare(const char *name)
{
  if (!bn_isDefined(name)) bn_export(name, bn_nil);
  return bn_global(name);
}

static const char *familyName(oop object)
{
  struct bn_vtable *table= asVtable(bn_globalTable);
  for (oop vtable= bn_vtable(object);  vtable && vtable != bn_nil;  vtable= asVtable(vtable)->delegate)
    {
      const char *found= 0;
      for (size_t i= 0;  i < table->tally;  ++i)
	{
	  struct bn_assoc *global= asAssoc(asVector(table->bindings)->elements[i]);
	  if (bn_vtable(global->value) != vtable) continue;
	  if (*bn_name(global->key) != '_') return bn_name(global->key);
	  if (!found) found= bn_name(global->key);
	}
      if (found) return found;
    }
  return "?";
}

const char *bn_familyName(oop object)
{
  const char *name= 0;
  bn_lock();
  name= familyName(object);
  bn_unlock();
  return name;
}

/* ---- lookup ---- */

struct bn_entry bn_noEntry= { 0, 0, 0, 0, 0 };
struct bn_place bn_noPlace= { 0, 0, 0 };

static struct set { struct bn_entry *first, *second; } cache[cacheSize];
static unsigned present[256];		/* the number of entries for each hash of a selector */

static unsigned *presence(oop selector)	{ return present + (((uintptr_t)selector >> 4) & 255); }

static struct set *cacheSet(oop vtable, oop selector)
{
  return cache + bn_hash(vtable, selector, cacheBits);
}

static struct bn_entry *cached(oop vtable, oop selector)	/* or 0 */
{
  struct set *set= cacheSet(vtable, selector);
  struct bn_entry *first= __atomic_load_n(&set->first, __ATOMIC_ACQUIRE), *second= __atomic_load_n(&set->second, __ATOMIC_ACQUIRE);
  if (first && BN_READ(&first->vtable) == vtable && first->selector == selector) return first;
  return second && BN_READ(&second->vtable) == vtable && second->selector == selector ? second : 0;
}

static void discard(struct bn_entry **place)
{
  struct bn_entry *entry= *place;
  if (!entry) return;
  __atomic_store_n(&entry->vtable, 0, __ATOMIC_RELEASE);
  --*presence(entry->selector);
  __atomic_store_n(place, 0, __ATOMIC_RELEASE);
}

static void remember(oop vtable, oop selector, oop closure)
{
  struct set *set= cacheSet(vtable, selector);
  struct bn_entry *entry= bn_pointers(sizeof(*entry));
  *entry= (struct bn_entry){ vtable, selector, closure, methodOf(closure), asClosure(closure)->arity };
  discard(&set->second);
  __atomic_store_n(&set->second, set->first, __ATOMIC_RELEASE);
  __atomic_store_n(&set->first, entry, __ATOMIC_RELEASE);
  ++*presence(selector);
}

void bn_flushEntries(oop selector)	{ bn.flushEntries(selector); }

static void flushEntries(oop selector)
{
  bn_lock();
  if (!selector || *presence(selector))
    for (size_t i= 0;  i < cacheSize;  ++i)
      {
	if (cache[i].first && (!selector || cache[i].first->selector == selector)) discard(&cache[i].first);
	if (cache[i].second && (!selector || cache[i].second->selector == selector)) discard(&cache[i].second);
      }
  bn_unlock();
}

void bn_flush(oop selector)
{
  bn_lock();
  bn_flushEntries(selector);
  bn_dropVersions(selector);
  if (bn.flushed) bn.flushed(selector);
  bn_unlock();
}

static int isStandard(void);

void bn_fill(struct bn_entry **site, oop selector, oop vtable, int count)
{
  struct bn_entry *entry= vtable && isStandard() ? bn.entry(vtable, selector) : 0;
  __atomic_store_n(site, entry && entry->arity == count ? entry : &bn_noEntry, __ATOMIC_RELEASE);
}

void bn_fillPlace(struct bn_place **site, oop object, oop name)
{
  __atomic_store_n(site, object && bn.place && isStandard() ? bn.place(object, name) : &bn_noPlace, __ATOMIC_RELEASE);
}

static oop search(oop vtable, oop selector)		/* a _closure or nil */
{
  for (;  vtable != bn_nil;  vtable= asVtable(vtable)->delegate)
    {
      oop *assoc= findKey(vtable, selector);
      if (assoc) return asAssoc(*assoc)->value;
    }
  return bn_nil;
}

static oop vtable__lookup_for_(oop closure, oop self, oop selector, oop receiver)	
{
  bn_lock();
  return unlocked(search(self, selector));
}

/* A family can supply its own #lookup:for:.  Its answer can depend on the
 * receiver, or on anything else, so it does not go to the cache.  The search
 * for #lookup:for: itself is direct, which is what ends the recursion.  So
 * that an entry is valid without a second test, a new #lookup:for: clears the
 * whole cache. */

static oop find(oop selector, oop vtable, oop receiver)	/* a _closure, nil, or an _error */
{
  oop lookup= 0, found= 0;
  struct bn_entry *entry= cached(vtable, selector);
  if (entry) return entry->closure;
  bn_lock();					/* no method can change between the search and the entry */
  lookup= search(bn_vtable(vtable), s_lookup_for_);
  if (lookup == bn_defaultLookup)
    {
      found= search(vtable, selector);
      if (bn_isKindOf(found, closureVtable)) remember(vtable, selector, found);
      return unlocked(found);
    }
  bn_unlock();
  if (lookup == bn_nil) return bn_nil;		/* vtable is nil: the end of the chain */
  found= bn_call2(lookup, vtable, selector, receiver);
  if (found == bn_nil || bn_isError(found) || bn_isKindOf(found, closureVtable)) return found;
  return wrongType("lookup:for: must answer a _closure or nil", vtable);
}

oop bn_lookup(oop vtable, oop selector)		{ return isStandard() ? bn.lookup(vtable, selector) : bn_nil; }

static oop lookup(oop vtable, oop selector)
{
  oop found= bn_nil;
  bn_lock();
  if (search(bn_vtable(vtable), s_lookup_for_) == bn_defaultLookup) found= search(vtable, selector);
  return unlocked(found);
}

/* #doesNotUnderstand: answers a closure to call in place of the missing
 * method (it receives the original arguments), or bn_retry. */

oop bn_fullStackIn(oop selector, oop receiver)
{
  struct bn_context *context= bn_context();
  uintptr_t floor= context->floor;
  oop answer= 0;
  if (floor == context->low + reserve) bn_stop("stack overflow while a stack overflow was handled", "");
  setFloor(context, context->low + reserve);
  answer= bn_fail("stackOverflow", "the stack is full", selector, receiver);
  setFloor(context, floor);
  return answer;
}

oop bn_fullStack(void)					{ return bn_fullStackIn(bn_nil, bn_nil); }

static inline __attribute__((always_inline)) oop bindFrom(oop selector, oop vtable, oop receiver)
{
  if (!check()) return bn_answering(bn_fullStackIn(selector, receiver));
  if (!receiver) return bn_answering(bn_fail("noObject", "the receiver is the word 0", selector, bn_nil));
  for (;;)
    {
      oop closure= find(selector, vtable, receiver);
      if (closure == bn_nil)
	{
	  if (selector == s_doesNotUnderstand_) bn_stop("no method for doesNotUnderstand:", "");
	  closure= bn.send1(s_doesNotUnderstand_, receiver, selector);
	  if (closure == bn_retry) continue;
	}
      if (bn_isKindOf(closure, closureVtable)) return closure;
      if (bn_isError(closure)) return bn_answering(closure);
      return bn_answering(wrongType("doesNotUnderstand: must answer a _closure", receiver));
    }
}

static oop bind(oop selector, oop receiver)			{ return bindFrom(selector, bn_vtable(receiver), receiver); }
static oop bindIn(oop selector, oop vtable, oop receiver)	{ return bindFrom(selector, vtable, receiver); }

/* ---- calls ---- */

static oop collect(oop closure, oop self, size_t count, const oop *arguments)
{
  if (asClosure(closure)->arity != collects)
    return bn_fail("wrongArgumentCount", "the method has a different number of parameters", bn_nil, self);
  return ((bn_method1)methodOf(closure))(closure, self, bn_vector(count, arguments));
}

oop bn_call0(oop closure, oop self)
{
  if (asClosure(closure)->arity == 0) return ((bn_method0)methodOf(closure))(closure, self);
  return collect(closure, self, 0, 0);
}

oop bn_call1(oop closure, oop self, oop a)
{
  if (asClosure(closure)->arity == 1) return ((bn_method1)methodOf(closure))(closure, self, a);
  return collect(closure, self, 1, (oop[]){ a });
}

oop bn_call2(oop closure, oop self, oop a, oop b)
{
  if (asClosure(closure)->arity == 2) return ((bn_method2)methodOf(closure))(closure, self, a, b);
  return collect(closure, self, 2, (oop[]){ a, b });
}

oop bn_call3(oop closure, oop self, oop a, oop b, oop c)
{
  if (asClosure(closure)->arity == 3) return ((bn_method3)methodOf(closure))(closure, self, a, b, c);
  return collect(closure, self, 3, (oop[]){ a, b, c });
}

oop bn_call4(oop closure, oop self, oop a, oop b, oop c, oop d)
{
  if (asClosure(closure)->arity == 4) return ((bn_method4)methodOf(closure))(closure, self, a, b, c, d);
  return collect(closure, self, 4, (oop[]){ a, b, c, d });
}

oop bn_call5(oop closure, oop self, oop a, oop b, oop c, oop d, oop e)
{
  if (asClosure(closure)->arity == 5) return ((bn_method5)methodOf(closure))(closure, self, a, b, c, d, e);
  return collect(closure, self, 5, (oop[]){ a, b, c, d, e });
}

oop bn_call6(oop closure, oop self, oop a, oop b, oop c, oop d, oop e, oop f)
{
  if (asClosure(closure)->arity == 6) return ((bn_method6)methodOf(closure))(closure, self, a, b, c, d, e, f);
  return collect(closure, self, 6, (oop[]){ a, b, c, d, e, f });
}

oop bn_call7(oop closure, oop self, oop a, oop b, oop c, oop d, oop e, oop f, oop g)
{
  if (asClosure(closure)->arity == 7) return ((bn_method7)methodOf(closure))(closure, self, a, b, c, d, e, f, g);
  return collect(closure, self, 7, (oop[]){ a, b, c, d, e, f, g });
}

oop bn_call8(oop closure, oop self, oop a, oop b, oop c, oop d, oop e, oop f, oop g, oop h)
{
  if (asClosure(closure)->arity == 8) return ((bn_method8)methodOf(closure))(closure, self, a, b, c, d, e, f, g, h);
  return collect(closure, self, 8, (oop[]){ a, b, c, d, e, f, g, h });
}

oop bn_apply(oop closure, oop self, oop arguments)
{
  oop *v= 0;
  if (!bn_isKindOf(arguments, vectorVtable)) return wrongType("the arguments must be a _vector", arguments);
  if (asClosure(closure)->arity == collects) return ((bn_method1)methodOf(closure))(closure, self, arguments);
  v= asVector(arguments)->elements;
  switch (asVector(arguments)->size)
    {
    case 0: return bn_call0(closure, self);
    case 1: return bn_call1(closure, self, v[0]);
    case 2: return bn_call2(closure, self, v[0], v[1]);
    case 3: return bn_call3(closure, self, v[0], v[1], v[2]);
    case 4: return bn_call4(closure, self, v[0], v[1], v[2], v[3]);
    case 5: return bn_call5(closure, self, v[0], v[1], v[2], v[3], v[4]);
    case 6: return bn_call6(closure, self, v[0], v[1], v[2], v[3], v[4], v[5]);
    case 7: return bn_call7(closure, self, v[0], v[1], v[2], v[3], v[4], v[5], v[6]);
    case 8: return bn_call8(closure, self, v[0], v[1], v[2], v[3], v[4], v[5], v[6], v[7]);
    }
  return bn_fail("wrongArgumentCount", "the method has a different number of parameters", bn_nil, self);
}

static oop send0(oop selector, oop receiver)
{
  return bn_call0(bn.bind(selector, receiver), receiver);
}

static oop send1(oop selector, oop receiver, oop a)
{
  return bn_call1(bn.bind(selector, receiver), receiver, a);
}

static oop send2(oop selector, oop receiver, oop a, oop b)
{
  return bn_call2(bn.bind(selector, receiver), receiver, a, b);
}

static oop send3(oop selector, oop receiver, oop a, oop b, oop c)
{
  return bn_call3(bn.bind(selector, receiver), receiver, a, b, c);
}

static oop send4(oop selector, oop receiver, oop a, oop b, oop c, oop d)
{
  return bn_call4(bn.bind(selector, receiver), receiver, a, b, c, d);
}

static oop send5(oop selector, oop receiver, oop a, oop b, oop c, oop d, oop e)
{
  return bn_call5(bn.bind(selector, receiver), receiver, a, b, c, d, e);
}

static oop send6(oop selector, oop receiver, oop a, oop b, oop c, oop d, oop e, oop f)
{
  return bn_call6(bn.bind(selector, receiver), receiver, a, b, c, d, e, f);
}

static oop send7(oop selector, oop receiver, oop a, oop b, oop c, oop d, oop e, oop f, oop g)
{
  return bn_call7(bn.bind(selector, receiver), receiver, a, b, c, d, e, f, g);
}

static oop send8(oop selector, oop receiver, oop a, oop b, oop c, oop d, oop e, oop f, oop g, oop h)
{
  return bn_call8(bn.bind(selector, receiver), receiver, a, b, c, d, e, f, g, h);
}

/* ---- the names of C functions ---- */

static struct functions { const char *module;  const struct bn_function *all;  struct functions *next; } *functions= 0;

/* the same, sorted by the address of the code */

static struct known { const struct bn_function *function;  const char *module; } *known= 0;
static size_t knownCount= 0;

void bn_nameFunctions(const char *module, const struct bn_function *all)
{
  struct functions *table= malloc(sizeof(*table)), **link= &functions;
  if (!table) bn_stop("out of memory", "");
  bn_lock();
  while (*link) link= &(*link)->next;
  *table= (struct functions){ strdup(module), all, 0 };
  *link= table;
  free(known);
  known= 0;
  knownCount= 0;
  bn_unlock();
}

static int compareKnown(const void *a, const void *b)
{
  uintptr_t x= (uintptr_t)((const struct known *)a)->function->code, y= (uintptr_t)((const struct known *)b)->function->code;
  return x < y ? -1 : x > y;
}

static struct known findKnown(bn_code code)
{
  size_t low= 0, high= 0;
  if (!known)
    {
      for (struct functions *table= functions;  table;  table= table->next)
	for (const struct bn_function *each= table->all;  each->name;  ++each) ++knownCount;
      known= malloc((knownCount + 1) * sizeof(*known));
      if (!known) bn_stop("out of memory", "");
      knownCount= 0;
      for (struct functions *table= functions;  table;  table= table->next)
	for (const struct bn_function *each= table->all;  each->name;  ++each) known[knownCount++]= (struct known){ each, table->module };
      qsort(known, knownCount, sizeof(*known), compareKnown);
    }
  high= knownCount;
  while (low < high)
    {
      size_t middle= (low + high) / 2;
      uintptr_t here= (uintptr_t)known[middle].function->code;
      if (here == (uintptr_t)code) return known[middle];
      if (here < (uintptr_t)code) low= middle + 1; else high= middle;
    }
  return (struct known){ 0, 0 };
}

static struct known findFunction(bn_code code)
{
  struct known found;
  bn_lock();
  found= findKnown(code);
  bn_unlock();
  return found;
}

const struct bn_function *bn_functionFor(bn_code code)	{ return findFunction(code).function; }

const char *bn_functionName(bn_code code, const char **module)
{
  struct known found= findFunction(code);
  if (found.function && module) *module= found.module;
  return found.function ? found.function->name : 0;
}

bn_code bn_functionNamed(const char *module, const char *name)
{
  for (struct functions *table= functions;  table;  table= table->next)
    if (!strcmp(table->module, module))
      for (const struct bn_function *each= table->all;  each->name;  ++each)
	if (!strcmp(each->name, name)) return each->code;
  return 0;
}

/* ---- libraries ---- */

static size_t kernelNames= 0;		/* the number of global names before the first library */

const char *bn_findModule(const char *name)
{
  const char *path= getenv("BIRNAM_PATH");
  if (!path || !*path) path= ".";
  while (*path)
    {
      int length= (int)strcspn(path, ":");
      size_t size= (size_t)length + strlen(name) + sizeof("/.so");
      char *fileName= bn_bytes(size);
      snprintf(fileName, size, "%.*s/%s.so", length, path, name);
      if (!access(fileName, R_OK)) return fileName;
      path += length;
      if (*path) ++path;
    }
  return 0;
}

int bn_isProvided(const char *name)	{ return findIn(moduleTable, bn_intern(name)) != 0; }

static void provide(const char *name, oop fromLibrary)
{
  oop key= bn_intern(name), *assoc= 0;
  bn_lock();
  assoc= findKey(moduleTable, key);
  if (assoc)
    asAssoc(*assoc)->value= fromLibrary;
  else
    insert(moduleTable, asVtable(moduleTable)->tally, newAssoc(key, fromLibrary));
  bn_unlock();
}

void bn_provide(const char *name)	{ provide(name, bn_false); }

static oop elementsOf(oop table)
{
  bn_lock();
  return unlocked(bn_vector(asVtable(table)->tally, asVector(asVtable(table)->bindings)->elements));
}

oop bn_modules(int fromLibraries)
{
  oop modules= elementsOf(moduleTable), names= 0;
  oop *elements= asVector(modules)->elements;
  size_t count= 0;
  for (size_t i= 0;  i < asVector(modules)->size;  ++i)
    if (asAssoc(elements[i])->value == bn_boolean(fromLibraries)) elements[count++]= asAssoc(elements[i])->key;
  names= bn_vector(count, elements);
  return names;
}

oop    bn_names(void)			{ return elementsOf(bn_globalTable); }
size_t bn_kernelNames(void)		{ return kernelNames ? kernelNames : asVtable(bn_globalTable)->tally; }

void bn_withdraw(const char *name)
{
  oop *assoc= 0;
  bn_lock();
  assoc= findKey(moduleTable, bn_intern(name));
  if (assoc) removeAt(moduleTable, assoc);
  bn_unlock();
}

const char *bn_starting(void)		{ return bn_context()->starting; }

static oop start(const char *fileName, const char *name)
{
  oop (*module)(void)= 0;
  void *library= dlopen(fileName, RTLD_NOW | RTLD_LOCAL), *address= 0;
  if (!library) return bn_fail("cannotLoad", dlerror(), bn_intern(fileName), bn_nil);
  address= dlsym(library, "bn_module");
  if (!address) return bn_fail("cannotLoad", "the library has no bn_module()", bn_intern(fileName), bn_nil);
  memcpy(&module, &address, sizeof(module));	/* ISO C has no cast from void * to a function pointer */
  if ((address= dlsym(library, "bn_functions"))) bn_nameFunctions(name, address);
  if (!kernelNames) kernelNames= asVtable(bn_globalTable)->tally;
  return module();
}

/* The module is there before it runs, because imports can be circular. */

oop bn_load(const char *fileName)
{
  const char *name= strrchr(fileName, '/'), *outer= bn_starting();
  oop answer= 0;
  char *text= bn_bytes(strlen(fileName) + 1);
  strcpy(text, name ? name + 1 : fileName);
  text[strcspn(text, ".")]= 0;
  provide(text, bn_true);
  bn_context()->starting= text;
  answer= start(fileName, text);
  bn_context()->starting= outer;
  if (bn_isError(answer)) bn_withdraw(text);
  return answer;
}

oop bn_require(const char *name)
{
  const char *fileName= 0;
  if (bn_isProvided(name)) return bn_true;
  fileName= bn_findModule(name);
  return fileName ? bn_load(fileName) : bn_fail("cannotLoad", "no module in BIRNAM_PATH has this name", bn_intern(name), bn_nil);
}

/* ---- the kernel's methods ---- */

static oop object___vtable(oop closure, oop self)	{ return bn_vtable(self); }
static oop object___delegated(oop closure, oop self)	{ return bn_alloc(bn_delegated(bn_vtable(self)), 0); }
static oop object___isError(oop closure, oop self)	{ return bn_false; }

static oop object__doesNotUnderstand_(oop closure, oop self, oop selector)
{
  oop answer= bn_fail("doesNotUnderstand", "no method for this selector", selector, self);
  return answer == bn_retry ? answer : bn_answering(answer);
}

/* An _error answers itself to every message that it does not understand, so
 * a failure goes through later sends until something looks at it. */

static oop error__doesNotUnderstand_(oop closure, oop self, oop selector)	{ return bn_answering(self); }
static oop error___isError(oop closure, oop self)	{ return bn_true; }
static oop error__kind(oop closure, oop self)		{ return ((struct bn_error *)self)->kind; }
static oop error__message(oop closure, oop self)	{ return ((struct bn_error *)self)->message; }
static oop error__selector(oop closure, oop self)	{ return ((struct bn_error *)self)->selector; }
static oop error__receiver(oop closure, oop self)	{ return ((struct bn_error *)self)->receiver; }

static oop vtable___delegate(oop closure, oop self)	{ return asVtable(self)->delegate; }
static oop vtable___delegated(oop closure, oop self)	{ return bn_delegated(self); }

/* After #_own, a method that is defined on the vtable of this vtable is for
 * this family (and the families that are made from it later) only.  That is
 * how a family gets its own #lookup:for:. */

static oop vtable___own(oop closure, oop self)
{
  bn_lock();
  if (asVtable(bn_vtable(self))->data != self)
    {
      oop vtable= bn_delegated(bn_vtable(self));
      asVtable(vtable)->data= self;
      setVtable(self, vtable);
    }
  return unlocked(self);
}

static void changed(oop selector)			{ bn_flush(selector == s_lookup_for_ ? 0 : selector); }

static oop vtable___delegate_(oop closure, oop self, oop delegate)
{
  if (delegate != bn_nil && !bn_isKindOf(delegate, vtableVtable))
    return wrongType("_delegate: expects a _vtable or nil", delegate);
  for (oop each= delegate;  each != bn_nil;  each= asVtable(each)->delegate)
    if (each == self) return bn_fail("delegationCycle", "a vtable cannot delegate to itself", bn_nil, self);
  bn_lock();
  asVtable(self)->delegate= delegate;
  bn_flush(0);
  return unlocked(self);
}

static oop vtable__methodAt_put_(oop closure, oop self, oop selector, oop method)
{
  oop *assoc= 0;
  if (!bn_isKindOf(selector, selectorVtable)) return wrongType("methodAt:put: expects a _selector", selector);
  if (!bn_isKindOf(method, closureVtable)) return wrongType("methodAt:put: expects a _closure", method);
  bn_lock();
  assoc= findKey(self, selector);
  if (assoc)
    asAssoc(*assoc)->value= method;
  else
    insert(self, asVtable(self)->tally, newAssoc(selector, method));
  changed(selector);
  return unlocked(method);
}

static oop vtable___removeMethod_(oop closure, oop self, oop selector)
{
  oop *assoc= 0;
  bn_lock();
  assoc= findKey(self, selector);
  if (!assoc) return bn_unlock(), bn_fail("undefinedName", "this vtable has no method for the selector", selector, self);
  if (asAssoc(*assoc)->origin)
    {
      oop removed= asVtable(self)->removed;
      size_t size= removed == bn_nil ? 0 : asVector(removed)->size;
      oop all= bn_vector(size + 1, 0);
      if (size) memcpy(asVector(all)->elements, asVector(removed)->elements, size * sizeof(oop));
      asVector(all)->elements[size]= selector;
      asVtable(self)->removed= all;
    }
  removeAt(self, assoc);
  changed(selector);
  return unlocked(self);
}

/* ---- start-up ---- */

static const struct bn_function names[]=
{
#define NAME(FUNCTION)	{ #FUNCTION, (bn_code)FUNCTION, 0, 0 }
  NAME(answerData), NAME(vtable__lookup_for_), NAME(object___vtable), NAME(object___delegated), NAME(object___isError),
  NAME(object__doesNotUnderstand_), NAME(error__doesNotUnderstand_), NAME(error___isError), NAME(error__kind), NAME(error__message),
  NAME(error__selector), NAME(error__receiver), NAME(vtable___delegate), NAME(vtable___delegated), NAME(vtable___own),
  NAME(vtable___delegate_), NAME(vtable__methodAt_put_), NAME(vtable___removeMethod_), { 0 }
};

#define SENDS	bind, bindIn, send0, send1, send2, send3, send4, send5, send6, send7, send8

struct bn_kernel bn=
{
  SENDS, .pointers= callocate, .bytes= callocate, .entry= cached, .flushEntries= flushEntries, .lookup= lookup,
  .fail= fail, .intern= intern, .global= global
};

static struct bn_kernel standard= { SENDS, .pointers= 0 };

static int isStandard(void)	{ return !memcmp(&bn, &standard, offsetof(struct bn_kernel, pointers)); }

void bn_acceptSends(int accept)
{
  bn_lock();
  memcpy(&standard, &bn, offsetof(struct bn_kernel, pointers));
  if (!accept) standard.bind= 0;
  bn_flush(0);
  bn_unlock();
}

void bn_method(oop vtable, const char *selector, oop closure)
{
  oop key= bn_intern(selector), *assoc= 0;
  bn.send2(s_methodAt_put_, vtable, key, closure);
  assoc= findKey(vtable, key);
  if (assoc && asAssoc(*assoc)->value == closure) asAssoc(*assoc)->origin= closure;
}

static oop family(const char *name, size_t size)
{
  oop object= bn_alloc(newVtable(vtableVtable, objectVtable), size);
  bn_export(name, object);
  return object;
}

void bn_init(void)
{
  if (bn_nil) return;
  bn_nameFunctions("kernel", names);
  bn_initContext(&mainContext, stackLow());
  bn_useContext(&mainContext);

  /* nil is first, because everything else contains it.  Its vtable, the first
   * vtables and their vectors get their own vtables when those exist. */

  bn_nil= bn_alloc(0, 0);
  vtableVtable= newVtable(0, bn_nil);
  setVtable(vtableVtable, vtableVtable);
  vectorVtable= newVtable(vtableVtable, bn_nil);
  setVtable(asVtable(vtableVtable)->bindings, vectorVtable);
  setVtable(asVtable(vectorVtable)->bindings, vectorVtable);

  objectVtable= newVtable(vtableVtable, bn_nil);
  asVtable(vtableVtable)->delegate= objectVtable;
  asVtable(vectorVtable)->delegate= objectVtable;
  setVtable(bn_nil, newVtable(vtableVtable, objectVtable));

  assocVtable=	  newVtable(vtableVtable, objectVtable);
  selectorVtable= newVtable(vtableVtable, objectVtable);
  closureVtable=  newVtable(vtableVtable, objectVtable);
  errorVtable=	  newVtable(vtableVtable, objectVtable);
  bn_selectorTable=  newVtable(vtableVtable, bn_nil);
  bn_globalTable=	  newVtable(vtableVtable, bn_nil);
  moduleTable=	  newVtable(vtableVtable, bn_nil);

  s_lookup_for_=	 bn_intern("lookup:for:");
  s_methodAt_put_=	 bn_intern("methodAt:put:");
  s_doesNotUnderstand_=	 bn_intern("doesNotUnderstand:");
  s_handle_=		 bn_intern("handle:");

  /* A send needs these two, so direct calls install them. */

  bn_defaultLookup= bn_closure2(vtable__lookup_for_, 0);
  vtable__methodAt_put_(0, vtableVtable, s_lookup_for_, bn_defaultLookup);
  vtable__methodAt_put_(0, vtableVtable, s_methodAt_put_, bn_closure2(vtable__methodAt_put_, 0));
  for (size_t i= 0;  i < asVtable(vtableVtable)->tally;  ++i)
    {
      struct bn_assoc *each= asAssoc(asVector(asVtable(vtableVtable)->bindings)->elements[i]);
      each->origin= each->value;
    }

  bn_method(objectVtable, "_vtable",		bn_closure0(object___vtable, 0));
  bn_method(objectVtable, "_delegated",		bn_closure0(object___delegated, 0));
  bn_method(objectVtable, "isError",		bn_closure0(object___isError, 0));
  bn_method(objectVtable, "doesNotUnderstand:",	bn_closure1(object__doesNotUnderstand_, 0));

  bn_method(errorVtable, "doesNotUnderstand:",	bn_closure1(error__doesNotUnderstand_, 0));
  bn_method(errorVtable, "isError",		bn_closure0(error___isError, 0));
  bn_method(errorVtable, "kind",		bn_closure0(error__kind, 0));
  bn_method(errorVtable, "message",		bn_closure0(error__message, 0));
  bn_method(errorVtable, "selector",		bn_closure0(error__selector, 0));
  bn_method(errorVtable, "receiver",		bn_closure0(error__receiver, 0));

  bn_method(vtableVtable, "_delegate",		bn_closure0(vtable___delegate, 0));
  bn_method(vtableVtable, "_delegate:",		bn_closure1(vtable___delegate_, 0));
  bn_method(vtableVtable, "_delegated",		bn_closure0(vtable___delegated, 0));
  bn_method(vtableVtable, "_own",		bn_closure0(vtable___own, 0));
  bn_method(vtableVtable, "_removeMethod:",	bn_closure1(vtable___removeMethod_, 0));

  bn_export("_object",	 bn_alloc(objectVtable, 0));
  bn_export("_vtable",	 newVtable(vtableVtable, bn_nil));
  bn_export("_selector", bn_intern(""));
  bn_export("_assoc",	 newAssoc(bn_nil, bn_nil));
  bn_export("_closure",	 bn_answering(bn_nil));
  bn_export("_vector",	 bn_vector(0, 0));
  bn_export("_error",	 bn_alloc(errorVtable, sizeof(struct bn_error)));
  bn_export("nil",	 bn_nil);
  *(struct bn_error *)bn_import("_error")= (struct bn_error){ bn_nil, bn_nil, bn_nil, bn_nil, 0, 0 };
  bn_true=  family("true", 0);
  bn_false= family("false", 0);
  bn_retry= family("retry", 0);
}
