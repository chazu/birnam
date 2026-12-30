/* main.c -- birnam NAME: load a module from BIRNAM_PATH, and report its error. */

#include "bn.h"

#include <stdio.h>

int main(int argc, char **argv)
{
  oop answer= 0;
  struct bn_error *error= 0;
  if (argc != 2)
    {
      fprintf(stderr, "usage: birnam MODULE\n");
      return 2;
    }
#ifndef NO_COLLECTOR
  bn_useCollector();
#endif
  bn_init();
  bn_initObjects();
  bn_initValues();
  answer= bn_require(argv[1]);
  fflush(stdout);
  if (!bn_isError(answer)) return 0;
  error= (struct bn_error *)answer;
  if (error->method) fprintf(stderr, "%s:%d: ", error->method->file, error->line);
  fprintf(stderr, "%s: %s", bn_name(error->kind), bn_name(error->message));
  if (error->selector != bn_nil) fprintf(stderr, ": %s", bn_name(error->selector));
  if (error->receiver != bn_nil || error->selector != bn_nil) fprintf(stderr, " (receiver: %s)", bn_familyName(error->receiver));
  fprintf(stderr, "\n");
  return 1;
}
