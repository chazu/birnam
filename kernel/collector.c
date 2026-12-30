/* collector.c -- memory from the Boehm collector. */

#include "bn.h"

#include <gc.h>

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

void bn_useCollector(void)
{
  GC_set_all_interior_pointers(1);	/* an oop is one word past the start of its block */
  GC_INIT();
  bn.pointers= pointers;
  bn.bytes= bytes;
  bn.whenFree= whenFree;
}
