/* a C library for the test of alien */

#ifndef LIBRARY_H
#define LIBRARY_H

#include <stddef.h>
#include <stdint.h>

#define LIBRARY_VERSION "1.2 \"beta\""
#define LIBRARY_NUMBER	((1 << 8) | 0x0F)
#define LIBRARY_MASK	(~(uint32_t)0)
#define LIBRARY_SMALL	(-5)
#define LIBRARY_FLOAT	2.5
#define LIBRARY_NEXT	(LIBRARY_NUMBER + 1)
#define LIBRARY_CALL(X)	((X) + 1)

typedef enum { RED, GREEN = 5, BLUE, LAST = BLUE * 2 } color;

typedef struct { double x, y; } point;

struct item
{
  struct item *next;
  const char *name;
  color color;
  unsigned ready : 1, level : 5;
  signed int delta : 6;
  union { int32_t whole; uint8_t bytes[4]; };
  point corners[2];
  int (*measure)(const struct item *item, int factor);
};

#pragma pack(push, 1)
struct packed { char tag; int32_t value; short tail; };
#pragma pack(pop)

struct opened { char tag; int32_t value __attribute__((aligned(8))); char end; };

extern int library_count;

point add(point a, point b);
struct item *make_item(const char *name, struct item *next) __attribute__((returns_nonnull));
void free_items(struct item *item);
int sum_items(const struct item *item, int (*visit)(struct item *item, void *data), void *data);
int measure_item(struct item *item, int factor);
int sum(int count, ...);
double mean(int count, ...);
uint64_t largest(void);
_Bool flip(_Bool value);
int fail(int error);
int many(int a, int b, int c, int d, int e, int f, int g, int h, int i, int j);
void fill(char *place, size_t size, char with);
long double too_long(long double x);
void sizes(size_t *sizes);
int32_t packed_value(const struct packed *p);
char *echo(char *text);

static inline int hidden(int x) { return x ? hidden(x - 1) : 0; }

#endif
