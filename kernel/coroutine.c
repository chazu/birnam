/* coroutine.c -- computations with their own stacks
 *
 * A coroutine runs until it transfers control to another one.  Then its state
 * stays on its stack.  Stacks do not move, because C code can hold addresses
 * in them.  They are large, but a page of a stack uses memory only after the
 * first access to it.
 *
 * What runs next is a decision of birnam code (lib/st80/Process.st). */

#if !defined(_GNU_SOURCE)
# define _GNU_SOURCE
#endif
#if defined(__APPLE__)
# define _DARWIN_C_SOURCE
#endif

#include "bn.h"

#include <errno.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>

#if defined(__has_feature)
# if __has_feature(address_sanitizer)
#  define FIBERS 1
# endif
# if __has_feature(thread_sanitizer)
#  define THREAD_FIBERS 1
# endif
#endif
#if defined(__SANITIZE_ADDRESS__)
# define FIBERS 1
#endif
#if defined(__SANITIZE_THREAD__)
# define THREAD_FIBERS 1
#endif

#if defined(FIBERS)
# include <sanitizer/common_interface_defs.h>
#endif
#if defined(THREAD_FIBERS)
# include <sanitizer/tsan_interface.h>
#endif

/* ---- the switch ---- */

/* Save the registers that a call must keep, put the stack pointer into *from,
 * and continue at the stack pointer "to".  A new stack begins in bn_firstSwitch,
 * which calls the function in one saved register with another as argument. */

void bn_switch(void *volatile *from, void *to);
void bn_firstSwitch(void);

#if defined(__APPLE__)
# define SYMBOL(NAME)	"_" #NAME
#else
# define SYMBOL(NAME)	#NAME
#endif

#if defined(__aarch64__)

enum { savedWords= 20, functionWord= 0, argumentWord= 1, returnWord= 11 };

__asm__(
  ".text\n"
  ".globl " SYMBOL(bn_switch) "\n"
  ".p2align 2\n"
  SYMBOL(bn_switch) ":\n"
  "	sub sp, sp, #160\n"
  "	stp x19, x20, [sp, #0]\n"
  "	stp x21, x22, [sp, #16]\n"
  "	stp x23, x24, [sp, #32]\n"
  "	stp x25, x26, [sp, #48]\n"
  "	stp x27, x28, [sp, #64]\n"
  "	stp x29, x30, [sp, #80]\n"
  "	stp d8, d9, [sp, #96]\n"
  "	stp d10, d11, [sp, #112]\n"
  "	stp d12, d13, [sp, #128]\n"
  "	stp d14, d15, [sp, #144]\n"
  "	mov x9, sp\n"
  "	str x9, [x0]\n"
  "	mov sp, x1\n"
  "	ldp x19, x20, [sp, #0]\n"
  "	ldp x21, x22, [sp, #16]\n"
  "	ldp x23, x24, [sp, #32]\n"
  "	ldp x25, x26, [sp, #48]\n"
  "	ldp x27, x28, [sp, #64]\n"
  "	ldp x29, x30, [sp, #80]\n"
  "	ldp d8, d9, [sp, #96]\n"
  "	ldp d10, d11, [sp, #112]\n"
  "	ldp d12, d13, [sp, #128]\n"
  "	ldp d14, d15, [sp, #144]\n"
  "	add sp, sp, #160\n"
  "	ret\n"
  ".globl " SYMBOL(bn_firstSwitch) "\n"
  ".p2align 2\n"
  SYMBOL(bn_firstSwitch) ":\n"
  "	mov x0, x20\n"
  "	blr x19\n"
  "	brk #0\n");

#elif defined(__x86_64__)

enum { savedWords= 8, functionWord= 1, argumentWord= 2, returnWord= 7 };

__asm__(
  ".text\n"
  ".globl " SYMBOL(bn_switch) "\n"
  ".p2align 4\n"
  SYMBOL(bn_switch) ":\n"
  "	pushq %rbp\n"
  "	pushq %rbx\n"
  "	pushq %r15\n"
  "	pushq %r14\n"
  "	pushq %r13\n"
  "	pushq %r12\n"
  "	subq $8, %rsp\n"
  "	stmxcsr (%rsp)\n"
  "	fnstcw 4(%rsp)\n"
  "	movq %rsp, (%rdi)\n"
  "	movq %rsi, %rsp\n"
  "	ldmxcsr (%rsp)\n"
  "	fldcw 4(%rsp)\n"
  "	addq $8, %rsp\n"
  "	popq %r12\n"
  "	popq %r13\n"
  "	popq %r14\n"
  "	popq %r15\n"
  "	popq %rbx\n"
  "	popq %rbp\n"
  "	ret\n"
  ".globl " SYMBOL(bn_firstSwitch) "\n"
  ".p2align 4\n"
  SYMBOL(bn_firstSwitch) ":\n"
  "	movq %r13, %rdi\n"
  "	xorl %ebp, %ebp\n"
  "	call *%r12\n"
  "	ud2\n");

#else
# error "bn_switch() is not available for this processor"
#endif

#if defined(__linux__) && defined(__ELF__)
__asm__(".section .note.GNU-stack,\"\",%progbits\n.text\n");
#endif

/* ---- memory for stacks ---- */

struct mapping { char *memory;  size_t size;  struct mapping *next;  struct bn_stack *user; };

enum { keptStacks= 64 };

static struct mapping *kept= 0;			/* they are free, but the next coroutines can use them */
static size_t keptCount= 0;
static pthread_mutex_t lock= PTHREAD_MUTEX_INITIALIZER;

size_t bn_stackSize= (size_t)1024 * 1024;

static struct mapping *newMapping(void)
{
  size_t page= (size_t)sysconf(_SC_PAGESIZE), size= (bn_stackSize + page - 1) / page * page + page;
  struct mapping *mapping= 0, **each= 0;
  pthread_mutex_lock(&lock);
  for (each= &kept;  *each && (*each)->size != size;  each= &(*each)->next);
  if ((mapping= *each))
    {
      *each= mapping->next;
      --keptCount;
    }
  pthread_mutex_unlock(&lock);
  if (mapping || !(mapping= malloc(sizeof(*mapping)))) return mapping;
  mapping->size= size;
  mapping->user= 0;
  mapping->memory= mmap(0, size, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON
#if defined(MAP_NORESERVE)
			| MAP_NORESERVE
#endif
			, -1, 0);
  if (mapping->memory != MAP_FAILED && !mprotect(mapping->memory, page, PROT_NONE)) return mapping;
  if (mapping->memory != MAP_FAILED) munmap(mapping->memory, size);
  free(mapping);
  return 0;
}

/* The collector can still find an old address of the struct bn_stack, and must
 * then not look into the stack. */

static void freeMapping(void *address)
{
  struct mapping *mapping= address;
  if (mapping->user) mapping->user->pointer= 0;
  mapping->user= 0;
  pthread_mutex_lock(&lock);
  if (keptCount < keptStacks)
    {
      mapping->next= kept;
      kept= mapping;
      ++keptCount;
      mapping= 0;
    }
  pthread_mutex_unlock(&lock);
  if (!mapping) return;
  munmap(mapping->memory, mapping->size);
  free(mapping);
}

/* ---- coroutines ---- */

static oop coroutineVtable;

static struct bn_coroutine *asCoroutine(oop object)	{ return (struct bn_coroutine *)object; }

/* What the kernel knows about one thread.  The timer writes into the context
 * that runs.  The lock keeps it from a context that has just stopped, because
 * the collector could free that one. */

struct worker
{
  struct worker *next;
  struct bn_coroutine *running;
  oop process;
  oop block;					/* what the thread starts with */
  char lock;
};

static struct worker mainWorker;
static struct worker *workers= &mainWorker;	/* a new one goes to the front, and none goes away */
static _Thread_local struct worker *thisWorker= &mainWorker;

static void lockWorker(struct worker *worker)	{ while (__atomic_test_and_set(&worker->lock, __ATOMIC_ACQUIRE)); }
static void unlockWorker(struct worker *worker)	{ __atomic_clear(&worker->lock, __ATOMIC_RELEASE); }

/* These are not inline, because a coroutine can continue on another thread. */

__attribute__((noinline)) oop bn_currentCoroutine(void)		{ return (oop)thisWorker->running; }
__attribute__((noinline)) oop bn_currentProcess(void)		{ return thisWorker->process ? thisWorker->process : bn_nil; }
__attribute__((noinline)) void bn_setProcess(oop process)	{ thisWorker->process= process; }
__attribute__((noinline)) static int getError(void)		{ return errno; }
__attribute__((noinline)) static void setError(int error)	{ errno= error; }

__attribute__((noinline)) static void setRunning(struct bn_coroutine *coroutine)
{
  struct worker *worker= thisWorker;
  bn_useContext(&coroutine->context);
  lockWorker(worker);
  worker->running= coroutine;
  unlockWorker(worker);
}

/* Each computation that runs now gets a request to pause. */

void bn_pauseAll(void)
{
  for (struct worker *each= __atomic_load_n(&workers, __ATOMIC_ACQUIRE);  each;  each= each->next)
    {
      lockWorker(each);
      if (each->running) bn_requestPause(&each->running->context);
      unlockWorker(each);
    }
}

/* ---- the lock of the scheduler ---- */

static pthread_mutex_t processLock= PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t processReady;
static int threads= 1, idlers= 0;

/* One coroutine can take the lock, and the next one releases it on the same
 * thread.  The thread sanitizer thinks that a coroutine is a thread, so it
 * must hear what the lock means. */

static void takeLock(void)
{
  if (!bn_isParallel) return;
  pthread_mutex_lock(&processLock);
#if defined(THREAD_FIBERS)
  __tsan_acquire(&processReady);
#endif
}

static void giveLock(void)
{
  if (!bn_isParallel) return;
#if defined(THREAD_FIBERS)
  __tsan_release(&processReady);
#endif
  pthread_mutex_unlock(&processLock);
}

void bn_lockProcesses(void)
{
  if (bn_context()->locks++) return;
  bn_hold();
  takeLock();
}

void bn_unlockProcesses(void)
{
  if (--bn_context()->locks) return;
  giveLock();
  bn_release();
}

int64_t bn_time(void)
{
  struct timespec now;
  clock_gettime(CLOCK_MONOTONIC, &now);
  return (int64_t)now.tv_sec * 1000000 + now.tv_nsec / 1000;
}

int bn_waitForProcess(int64_t until)
{
  int64_t left= until < 0 ? 0 : until - bn_time();
  struct timespec time;
  if (until < 0 && idlers + 1 == threads) return 0;
  if (until >= 0 && left <= 0) return 1;
  fflush(stdout);
  time.tv_sec= left / 1000000;
  time.tv_nsec= left % 1000000 * 1000;
  if (!bn_isParallel) return nanosleep(&time, 0), 1;
  ++idlers;
#if defined(THREAD_FIBERS)
  __tsan_release(&processReady);
#endif
  if (until < 0)
    pthread_cond_wait(&processReady, &processLock);
  else
    {
#if defined(__APPLE__)
      pthread_cond_timedwait_relative_np(&processReady, &processLock, &time);
#else
      time.tv_sec= until / 1000000;
      time.tv_nsec= until % 1000000 * 1000;
      pthread_cond_timedwait(&processReady, &processLock, &time);
#endif
    }
#if defined(THREAD_FIBERS)
  __tsan_acquire(&processReady);
#endif
  --idlers;
  return 1;
}

void bn_signalProcess(void)	{ if (idlers) pthread_cond_signal(&processReady); }

/* ---- the life of a coroutine ---- */

static struct bn_stack *newStack(void)
{
  struct bn_stack *stack= bn.stack ? bn.stack() : calloc(1, sizeof(*stack));
  if (stack) stack->pointer= 0;
  return stack;
}

/* The stack that the operating system made for this thread. */

static void findStack(struct bn_stack *stack)
{
#if defined(__APPLE__)
  stack->base= pthread_get_stackaddr_np(pthread_self());
  stack->low= stack->base - pthread_get_stacksize_np(pthread_self());
#else
  pthread_attr_t attributes;
  void *low= 0;
  size_t size= 0;
  pthread_getattr_np(pthread_self(), &attributes);
  pthread_attr_getstack(&attributes, &low, &size);
  pthread_attr_destroy(&attributes);
  stack->low= low;
  stack->base= (char *)low + size;
#endif
}

oop bn_coroutine(oop family, oop block)
{
  oop coroutine= bn_alloc(family, sizeof(struct bn_coroutine));
  struct bn_coroutine *payload= asCoroutine(coroutine);
  payload->block= block;
  payload->value= payload->next= bn_nil;
  payload->state= bn_new;
  return coroutine;
}

/* The first thing after each switch, on the stack that continues.  The last
 * coroutine counts as stopped only now: before this, its registers were not
 * all in memory, and another thread could not continue it. */

static void arrive(struct bn_coroutine *here)
{
  struct bn_coroutine *last= here->last;
  int hadLock= last->context.locks != 0;
  setRunning(here);
  here->stack->pointer= 0;
  here->last= 0;
#if defined(FIBERS)
  __sanitizer_finish_switch_fiber(here->fiber, 0, 0);
#endif
  if (last->state == bn_ended)
    {
      struct mapping *mapping= last->mapping;
#if defined(THREAD_FIBERS)
      __tsan_destroy_fiber(last->fiber);
#endif
      if (bn.whenFree) bn.whenFree(last->stack, 0, 0);
      last->mapping= 0;
      last->stack= 0;
      freeMapping(mapping);
    }
  else
    __atomic_store_n(&last->state, bn_stopped, __ATOMIC_RELEASE);
  if (bn.switched) bn.switched();
  if (hadLock && !here->context.locks) giveLock();
  if (!hadLock && here->context.locks) takeLock();
}

static void switchTo(struct bn_coroutine *here, struct bn_coroutine *to)
{
  int error= getError();
  to->last= here;
  if (bn.switches) bn.switches(to->stack);
#if defined(FIBERS)
  __sanitizer_start_switch_fiber(here->state == bn_ended ? 0 : &here->fiber, to->stack->low, (size_t)(to->stack->base - to->stack->low));
#endif
#if defined(THREAD_FIBERS)
  __tsan_switch_to_fiber(to->fiber, 0);
#endif
  bn_switch(&here->stack->pointer, to->stack->pointer);
  arrive(here);
  setError(error);
}

static oop mainCoroutine;
static _Noreturn void run(void *address);

static int start(struct bn_coroutine *coroutine)
{
  struct mapping *mapping= newMapping();
  struct bn_stack *stack= mapping ? newStack() : 0;
  void **words= 0;
  if (!stack)
    {
      if (mapping) freeMapping(mapping);
      return 0;
    }
  mapping->user= stack;
  if (bn.whenFree) bn.whenFree(stack, freeMapping, mapping);
  stack->low= mapping->memory + sysconf(_SC_PAGESIZE);
  stack->base= mapping->memory + mapping->size;
  words= (void **)(void *)stack->base - 2 - savedWords;		/* the processors want an address that 16 divides */
  memset(words, 0, (savedWords + 2) * sizeof(*words));
  words[functionWord]= (void *)(uintptr_t)run;
  words[argumentWord]= coroutine;
  words[returnWord]= (void *)(uintptr_t)bn_firstSwitch;
#if defined(__x86_64__)
  __asm__("stmxcsr (%0)\n\tfnstcw 4(%0)" : : "r"(words) : "memory");
#endif
  bn_initContext(&coroutine->context, stack->low);
  coroutine->mapping= mapping;
  coroutine->stack= stack;
  stack->pointer= words;
#if defined(THREAD_FIBERS)
  coroutine->fiber= __tsan_create_fiber(0);
#endif
  return 1;
}

/* Only one thread can continue a coroutine.  After this, its state is
 * bn_running, or the answer is the state that makes it impossible.  bn_new:
 * there is no memory for a stack. */

static int claim(struct bn_coroutine *coroutine, struct bn_coroutine *starter)
{
  int state= bn_stopped;
  if (__atomic_compare_exchange_n(&coroutine->state, &state, bn_running, 0, __ATOMIC_ACQUIRE, __ATOMIC_ACQUIRE)) return bn_stopped;
  if (state != bn_new) return state;
  if (!__atomic_compare_exchange_n(&coroutine->state, &state, bn_running, 0, __ATOMIC_ACQUIRE, __ATOMIC_ACQUIRE)) return bn_running;
  if (start(coroutine))
    {
      if (coroutine->next == bn_nil) coroutine->next= (oop)starter;
      return bn_stopped;
    }
  __atomic_store_n(&coroutine->state, bn_new, __ATOMIC_RELEASE);
  return bn_new;
}

/* The first function on a new stack. */

static _Noreturn void run(void *address)
{
  struct bn_coroutine *here= address, *next= 0;
  oop answer= 0;
  arrive(here);
  answer= ((struct bn_closure *)here->block)->arity ? bn_call1(here->block, here->block, here->value) : bn_call0(here->block, here->block);
  here->block= bn_nil;
  here->state= bn_ended;
  next= asCoroutine(here->next);
  here->next= bn_nil;
  here->value= answer;
  if (claim(next, asCoroutine(mainCoroutine)) != bn_stopped)
    {
      fflush(stdout);
      fprintf(stderr, "birnam: a coroutine has ended, and the next one cannot continue\n");
      exit(1);
    }
  next->value= answer;
  switchTo(here, next);
  abort();
}

oop bn_transfer(oop to, oop value)
{
  oop here= bn_currentCoroutine();
  struct bn_coroutine *next= asCoroutine(to);
  if (!bn_isKindOf(to, coroutineVtable)) return bn_fail("wrongType", "the object is not a coroutine", bn_nil, to);
  if (to == here) return value;
  switch (claim(next, asCoroutine(here)))
    {
    case bn_new:	return bn_fail("noMemory", "there is no memory for the stack of a coroutine", bn_nil, to);
    case bn_ended:	return bn_fail("ended", "the coroutine has ended", bn_nil, to);
    case bn_running:	return bn_fail("isRunning", "the coroutine runs on another thread", bn_nil, to);
    }
  next->value= value;
  switchTo(asCoroutine(here), next);
  value= asCoroutine(here)->value;
  asCoroutine(here)->value= bn_nil;
  return value;
}

/* ---- time slices ---- */

static unsigned slice= 0;
static pthread_mutex_t timerLock= PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t timerChange= PTHREAD_COND_INITIALIZER;

static void *timer(void *unused)
{
  (void)unused;
  for (;;)
    {
      struct timespec time;
      unsigned now= 0;
      pthread_mutex_lock(&timerLock);
      while (!(now= slice)) pthread_cond_wait(&timerChange, &timerLock);
      pthread_mutex_unlock(&timerLock);
      time.tv_sec= now / 1000000;
      time.tv_nsec= (long)(now % 1000000) * 1000;
      nanosleep(&time, 0);
      bn_pauseAll();
    }
  return 0;
}

/* The collector does not know this thread, and the thread uses no object. */

void bn_timeSlice(unsigned microseconds)
{
  static int isStarted= 0;
  pthread_mutex_lock(&timerLock);
  slice= microseconds;
  pthread_cond_signal(&timerChange);
  if (slice && !isStarted)
    {
      pthread_t thread;
      isStarted= !pthread_create(&thread, 0, timer, 0);
      if (isStarted) pthread_detach(thread);
    }
  pthread_mutex_unlock(&timerLock);
}

/* ---- the family ---- */

static oop on_(oop closure, oop self, oop block)
{
  if (!bn_isKindOf(block, bn_vtable(bn_import("_closure")))) return bn_fail("wrongType", "a coroutine needs a block", bn_nil, block);
  return bn_coroutine(bn_vtable(self), block);
}

static oop current(oop closure, oop self)		{ return bn_currentCoroutine(); }
static oop transfer_(oop closure, oop self, oop value)	{ return bn_transfer(self, value); }
static oop isEnded(oop closure, oop self)		{ return bn_boolean(asCoroutine(self)->state == bn_ended); }
static oop isStopped(oop closure, oop self)		{ return bn_boolean(asCoroutine(self)->state == bn_stopped); }
static oop next(oop closure, oop self)			{ return asCoroutine(self)->next; }

static oop next_(oop closure, oop self, oop coroutine)
{
  if (!bn_isKindOf(coroutine, coroutineVtable)) return bn_fail("wrongType", "the object is not a coroutine", bn_nil, coroutine);
  return asCoroutine(self)->next= coroutine;
}

/* A stack is not a value that another process can use. */

static oop writeOn_(oop closure, oop self, oop image)
{
  return bn_fail("wrongType", "an image cannot contain a coroutine", bn_nil, self);
}

static const struct bn_function names[]=
{
#define NAME(FUNCTION)	{ "coroutine." #FUNCTION, (bn_code)FUNCTION, 0, 0 }
  NAME(on_), NAME(current), NAME(transfer_), NAME(isEnded), NAME(isStopped), NAME(next), NAME(next_), NAME(writeOn_), { 0 }
};

/* The computation that calls this becomes a coroutine too.  No method may run. */

static oop adopt(oop family)
{
  oop coroutine= bn_coroutine(family, bn_nil);
  struct bn_coroutine *payload= asCoroutine(coroutine);
  payload->stack= newStack();
  if (!payload->stack) return 0;
  findStack(payload->stack);
  if (thisWorker == &mainWorker)
    payload->context= *bn_context();
  else
    bn_initContext(&payload->context, payload->stack->low);
  payload->state= bn_running;
#if defined(THREAD_FIBERS)
  payload->fiber= __tsan_get_current_fiber();
#endif
  setRunning(payload);
  return coroutine;
}

/* ---- new threads ---- */

static void *runThread(void *address)
{
  thisWorker= address;
  if (!adopt(coroutineVtable)) abort();
  bn_call0(((struct worker *)address)->block, ((struct worker *)address)->block);
  fflush(stdout);
  fprintf(stderr, "birnam: the block of a thread has ended\n");
  exit(1);
}

static int createThread(void *(*function)(void *), void *argument)
{
  pthread_t thread;
  int error= pthread_create(&thread, 0, function, argument);
  if (!error) pthread_detach(thread);
  return error;
}

/* The first call makes the locks work.  A computation that is between
 * bn_lockProcesses() and bn_unlockProcesses() then has the lock. */

static void beParallel(void)
{
  pthread_condattr_t attributes;
  if (bn_isParallel) return;
  pthread_condattr_init(&attributes);
#if !defined(__APPLE__)
  pthread_condattr_setclock(&attributes, CLOCK_MONOTONIC);
#endif
  pthread_cond_init(&processReady, &attributes);
  pthread_condattr_destroy(&attributes);
  bn_isParallel= 1;
  if (bn_context()->locks) takeLock();
}

oop bn_startThread(oop block)
{
  struct worker *worker= bn_pointers(sizeof(*worker));
  int error= 0;
  beParallel();
  bn_lockProcesses();
  worker->block= block;
  worker->next= workers;
  __atomic_store_n(&workers, worker, __ATOMIC_RELEASE);
  error= (bn.thread ? bn.thread : createThread)(runThread, worker);
  if (!error) ++threads;
  bn_unlockProcesses();
  return error ? bn_fail("noThread", strerror(error), bn_nil, bn_nil) : block;
}

void bn_initCoroutines(void)
{
  oop prototype= 0;
  if (coroutineVtable) return;
  bn_nameFunctions("kernel", names);
  coroutineVtable= bn_delegated(bn_vtable(bn_import("_object")));
  prototype= bn_coroutine(coroutineVtable, bn_nil);
  asCoroutine(prototype)->state= bn_ended;
  bn_export("_coroutine", prototype);
  if (!(mainCoroutine= adopt(coroutineVtable))) abort();
  bn_method(coroutineVtable, "on:",	   bn_closure1(on_, 0));
  bn_method(coroutineVtable, "current",	   bn_closure0(current, 0));
  bn_method(coroutineVtable, "transfer:",  bn_closure1(transfer_, 0));
  bn_method(coroutineVtable, "isEnded",	   bn_closure0(isEnded, 0));
  bn_method(coroutineVtable, "isStopped",  bn_closure0(isStopped, 0));
  bn_method(coroutineVtable, "next",	   bn_closure0(next, 0));
  bn_method(coroutineVtable, "next:",	   bn_closure1(next_, 0));
  bn_method(coroutineVtable, "_writeOn:",  bn_closure1(writeOn_, 0));
}
