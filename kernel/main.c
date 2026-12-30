/* main.c -- birnam MODULE ARGUMENTS...: load a module from BIRNAM_PATH, and report its error.
 *
 * The global name _arguments is a _vector with the name of the module and the
 * arguments.  If the environment variable BIRNAM_TRACE is set, each failure
 * prints the calls that led to it. */

#include "bn.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void report(oop object)
{
  struct bn_error *error= (struct bn_error *)object;
  fflush(stdout);
  if (error->method) fprintf(stderr, "%s:%d: ", error->method->file, error->line);
  fprintf(stderr, "%s: %s", bn_name(error->kind), bn_name(error->message));
  if (error->selector != bn_nil) fprintf(stderr, ": %s", bn_name(error->selector));
  if (error->receiver != bn_nil || error->selector != bn_nil) fprintf(stderr, " (receiver: %s)", bn_familyName(error->receiver));
  fprintf(stderr, "\n");
}

static oop trace(oop closure, oop self, oop error)
{
  report(error);
  bn_printFrames();
  return error;
}

int main(int argc, char **argv)
{
  oop answer= 0, arguments= 0;
  struct bn_handler tracer;
  if (argc < 2)
    {
      fprintf(stderr, "usage: birnam MODULE ARGUMENTS...\n");
      return 2;
    }
#ifndef NO_COLLECTOR
  bn_useCollector();
#endif
  bn_init();
  bn_initObjects();
  bn_initValues();
  bn_initCoroutines();
  bn_initImages();
  arguments= bn_vector((size_t)argc - 1, 0);
  for (int i= 1;  i < argc;  ++i) ((struct bn_vector *)arguments)->elements[i - 1]= bn_text(argv[i], strlen(argv[i]));
  bn_export("_arguments", arguments);
  if (getenv("BIRNAM_TRACE"))
    {
      oop handler= bn_alloc(bn_delegated(bn_vtable(bn_import("_object"))), 0);
      bn_method(bn_vtable(handler), "handle:", bn_closure1(trace, 0));
      bn_pushHandler(&tracer, handler);
    }
  answer= bn_require(argv[1]);
  fflush(stdout);
  if (!bn_isError(answer)) return 0;
  report(answer);
  return 1;
}
