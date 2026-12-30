/* collector.c -- memory from the Boehm collector. */

#include "bn.h"

#include <pthread.h>

#define GC_THREADS
#include <gc.h>
#include <gc_mark.h>

static void *pointers(size_t size)	{ return GC_malloc(size); }

static void *bytes(size_t size)		/* unlike GC_malloc, this does not clear the memory */
{
  char *memory= GC_malloc_atomic(size);
  for (size_t i= 0;  memory && i < size;  ++i) memory[i]= 0;
  return memory;
}

static void run(void *memory, void *data)
{
  union { void (*action)(void *data);  void *word; } *call= data;
  (void)memory;
  call[0].action(call[1].word);
  GC_free(call);
}

/* The memory is not free before nothing refers to it. */

static void whenFree(void *memory, void (*action)(void *data), void *data)
{
  union { void (*action)(void *data);  void *word; } *call= 0;
  if (!GC_base(memory)) return;		/* it is in an image, which stays in memory */
  if (action && !(call= GC_malloc_uncollectable(2 * sizeof(*call)))) return;
  if (call)
    {
      call[0].action= action;
      call[1].word= data;
    }
  GC_register_finalizer_no_order(GC_base(memory), call ? run : 0, call, 0, 0);
}

/* ---- stacks ---- */

/* The stack of a coroutine that does not run is a part of its struct bn_stack.
 * So a coroutine that nothing can continue becomes free, with all that only
 * its stack mentions. */

static int stackKind= 0;

/* When its list of work is full, the collector looks at all marked objects
 * again.  For objects of 16, 32 and 64 bytes it then does not use the function
 * markStack().  So a struct bn_stack must be larger. */

enum { stackObject= 72 };

static struct GC_ms_entry *markStack(GC_word *memory, struct GC_ms_entry *top, struct GC_ms_entry *limit, GC_word unused)
{
  struct bn_stack *stack= (struct bn_stack *)memory;
  void **each= stack->pointer;
  (void)unused;
  if (each)
    for (;  (char *)each < stack->base;  ++each) top= GC_MARK_AND_PUSH(*each, top, limit, each);
  return top;
}

static struct bn_stack *newStack(void)
{
  if (!stackKind) stackKind= (int)GC_new_kind(GC_new_free_list(), GC_MAKE_PROC(GC_new_proc(markStack), 0), 0, 1);
  return GC_generic_malloc(stackObject, stackKind);
}

/* The collector knows for each thread where its stack begins.  Between the
 * change of that address and the switch, no collection can run. */

static void *setBase(void *base)
{
  struct GC_stack_base stack;
  stack.mem_base= base;
  GC_set_stackbottom(0, &stack);
  return 0;
}

static void switches(struct bn_stack *to)
{
  GC_disable();
  GC_call_with_alloc_lock(setBase, to->base);
}

static void switched(void)		{ GC_enable(); }

/* The collector must know each thread that uses objects. */

static int thread(void *(*function)(void *), void *argument)
{
  pthread_t new;
  int error= GC_pthread_create(&new, 0, function, argument);
  if (!error) GC_pthread_detach(new);
  return error;
}

void bn_useCollector(void)
{
  GC_set_all_interior_pointers(1);	/* an oop is one word past the start of its block */
  GC_INIT();
  bn.pointers= pointers;
  bn.bytes= bytes;
  bn.whenFree= whenFree;
  bn.stack= newStack;
  bn.switches= switches;
  bn.switched= switched;
  bn.thread= thread;
}
