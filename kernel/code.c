/* code.c -- memory for generated machine code
 *
 * Current systems do not execute code in memory from malloc().  This
 * allocates executable regions, and divides them into blocks.
 *
 * On Apple arm64, a thread can either write to the region or execute it.  So
 * the only way to write is bn_codeWrite(), and no generated code runs in it.
 *
 * The collector does not look into this memory.  Who installs code must keep
 * the objects alive that the code mentions.
 */

#if !defined(_GNU_SOURCE)
# define _GNU_SOURCE
#endif
#if defined(__APPLE__)
# define _DARWIN_C_SOURCE
#endif

#include "bn.h"

#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>

#if defined(__APPLE__) && defined(__aarch64__)
# include <libkern/OSCacheControl.h>
# define MAP_FLAGS	(MAP_PRIVATE | MAP_ANON | MAP_JIT)
#else
# define MAP_FLAGS	(MAP_PRIVATE | MAP_ANON)
#endif

#define REGION_SIZE	((size_t)1024 * 1024)
#define ALIGN		((size_t)16)	/* also the size of the header, which has the size of the block */

struct hole { char *address;  size_t size;  struct hole *next; };

static struct hole *holes= 0;		/* in the order of the addresses */
static size_t used= 0;
static pthread_mutex_t lock= PTHREAD_MUTEX_INITIALIZER;

static void stop(const char *reason)
{
  perror(reason);
  exit(1);
}

void bn_codeWrite(void *to, const void *from, size_t size)
{
#if defined(__APPLE__) && defined(__aarch64__)
  pthread_jit_write_protect_np(0);
  memcpy(to, from, size);
  pthread_jit_write_protect_np(1);
  sys_icache_invalidate(to, size);
#else
  memcpy(to, from, size);
  __builtin___clear_cache((char *)to, (char *)to + size);
#endif
}

static void release(char *address, size_t size)
{
  struct hole **link= &holes, *hole= 0, *next= 0;
  while (*link && (*link)->address + (*link)->size < address) link= &(*link)->next;
  hole= *link;
  if (hole && hole->address + hole->size == address)
    hole->size += size;
  else
    {
      if (!(hole= malloc(sizeof(*hole)))) stop("no memory");
      hole->address= address;
      hole->size= size;
      hole->next= *link;
      *link= hole;
    }
  next= hole->next;
  if (next && hole->address + hole->size == next->address)
    {
      hole->size += next->size;
      hole->next= next->next;
      free(next);
    }
}

void *bn_codeAllocate(size_t size)
{
  struct hole **link= 0, *hole= 0;
  char *block= 0;
  size= (size + ALIGN + ALIGN - 1) & ~(ALIGN - 1);
  pthread_mutex_lock(&lock);
  for (;;)
    {
      for (link= &holes;  *link && (*link)->size < size;  link= &(*link)->next);
      if (*link) break;
      size_t regionSize= (size + REGION_SIZE - 1) / REGION_SIZE * REGION_SIZE;
      char *region= mmap(0, regionSize, PROT_READ | PROT_WRITE | PROT_EXEC, MAP_FLAGS, -1, 0);
      if (region == MAP_FAILED) stop("no memory for machine code");
      release(region, regionSize);
    }
  hole= *link;
  block= hole->address;
  hole->address += size;
  hole->size -= size;
  if (!hole->size)
    {
      *link= hole->next;
      free(hole);
    }
  used += size;
  bn_codeWrite(block, &size, sizeof(size));
  pthread_mutex_unlock(&lock);
  return block + ALIGN;
}

void bn_codeFree(void *code)
{
  char *block= (char *)code - ALIGN;
  size_t size= 0;
  memcpy(&size, block, sizeof(size));
  pthread_mutex_lock(&lock);
  release(block, size);
  used -= size;
  pthread_mutex_unlock(&lock);
}

size_t bn_codeSize(void)
{
  size_t size= 0;
  pthread_mutex_lock(&lock);
  size= used;
  pthread_mutex_unlock(&lock);
  return size;
}
