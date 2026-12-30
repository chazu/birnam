#include "library.h"

#include <errno.h>
#include <stdarg.h>
#include <stdlib.h>
#include <string.h>

int library_count= 7;

point add(point a, point b)	{ return (point){ a.x + b.x, a.y + b.y }; }

static int measure(const struct item *item, int factor)	{ return (int)strlen(item->name) * factor; }

struct item *make_item(const char *name, struct item *next)
{
  struct item *item= calloc(1, sizeof(*item));
  item->name= strdup(name);
  item->next= next;
  item->color= BLUE;
  item->ready= 1;
  item->level= 17;
  item->delta= -3;
  item->whole= 0x01020304;
  item->corners[1]= (point){ 1.5, 2.5 };
  item->measure= measure;
  ++library_count;
  return item;
}

void free_items(struct item *item)
{
  while (item)
    {
      struct item *next= item->next;
      free((void *)item->name);
      free(item);
      item= next;
    }
}

int sum_items(const struct item *item, int (*visit)(struct item *item, void *data), void *data)
{
  int sum= 0;
  for (;  item;  item= item->next) sum += visit((struct item *)item, data);
  return sum;
}

int measure_item(struct item *item, int factor)		{ return item->measure(item, factor); }

int sum(int count, ...)
{
  va_list all;
  int sum= 0;
  va_start(all, count);
  while (count--) sum += va_arg(all, int);
  va_end(all);
  return sum;
}

double mean(int count, ...)
{
  va_list all;
  double sum= 0;
  va_start(all, count);
  for (int i= 0;  i < count;  ++i) sum += va_arg(all, double);
  va_end(all);
  return sum / count;
}

uint64_t largest(void)			{ return UINT64_MAX; }
_Bool flip(_Bool value)			{ return !value; }
int fail(int error)			{ errno= error;  return -1; }
int many(int a, int b, int c, int d, int e, int f, int g, int h, int i, int j)	{ return a - b + c - d + e - f + g - h + i * j; }
void fill(char *place, size_t size, char with)	{ memset(place, with, size); }
long double too_long(long double x)	{ return x; }
int32_t packed_value(const struct packed *p)	{ return p->value; }
char *echo(char *text)			{ return text; }

void sizes(size_t *sizes)
{
  *sizes++= sizeof(struct item);
  *sizes++= offsetof(struct item, whole);
  *sizes++= offsetof(struct item, corners);
  *sizes++= offsetof(struct item, measure);
  *sizes++= sizeof(struct packed);
  *sizes++= offsetof(struct packed, tail);
  *sizes++= sizeof(struct opened);
  *sizes++= offsetof(struct opened, end);
}
