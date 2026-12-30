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

void bn_useCollector(void)
{
  GC_set_all_interior_pointers(1);	/* an oop is one word past the start of its block */
  GC_INIT();
  bn.pointers= pointers;
  bn.bytes= bytes;
}
