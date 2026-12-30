#include "bn.h"

static oop answer(oop closure, oop self)	{ return bn_intern("from the library"); }

void bn_module(void);
void bn_module(void)
{
  oop object= bn.send0(bn_intern("_delegated"), bn_import("Object"));
  bn_method(bn_vtable(object), "answer", bn_closure0(answer, 0));
  bn_export("Loaded", object);
}
