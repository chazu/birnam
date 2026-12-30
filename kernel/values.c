/* values.c -- the families of literals and blocks. */

#include "bn.h"

#include <string.h>

static oop integerVtable, characterVtable, floatVtable, stringVtable, bytesVtable, blockVtable;

static oop number(oop vtable, int64_t value)
{
  oop object= bn_alloc(vtable, sizeof(int64_t));
  *(int64_t *)object= value;
  return object;
}

/* Small numbers and characters are always the same objects. */

enum { firstShared= -128, sharedIntegers= 1024 + 128, sharedCharacters= 256 };

static oop integers[sharedIntegers], characters[sharedCharacters];

static void makeShared(void)
{
  for (int i= 0;  i < sharedIntegers;  ++i) integers[i]= number(integerVtable, firstShared + i);
  for (int i= 0;  i < sharedCharacters;  ++i) characters[i]= number(characterVtable, i);
}

oop bn_integer(int64_t value)
{
  uint64_t index= (uint64_t)value - (uint64_t)(int64_t)firstShared;
  return index < sharedIntegers ? integers[index] : number(integerVtable, value);
}

oop bn_character(int64_t value)
{
  return (uint64_t)value < sharedCharacters ? characters[value] : number(characterVtable, value);
}

int64_t bn_integerValue(oop integer)		{ return *(int64_t *)integer; }
int	bn_isInteger(oop object)		{ return bn_isKindOf(object, integerVtable); }
int64_t bn_characterValue(oop character)	{ return *(int64_t *)character; }
int	bn_isCharacter(oop object)		{ return bn_isKindOf(object, characterVtable); }
double	bn_floatValue(oop object)		{ return *(double *)object; }
int	bn_isFloat(oop object)			{ return bn_isKindOf(object, floatVtable); }

oop bn_float(double value)
{
  oop object= bn_alloc(floatVtable, sizeof(double));
  *(double *)object= value;
  return object;
}

int bn_isBytes(oop object)
{
  static oop selectorVtable= 0;
  if (!selectorVtable) selectorVtable= bn_vtable(bn_intern(""));
  return bn_isKindOf(object, stringVtable) || bn_isKindOf(object, bytesVtable) || bn_isKindOf(object, selectorVtable);
}

static oop bytes(oop vtable, const char *elements, size_t size)
{
  oop object= bn_alloc(vtable, sizeof(struct bn_selector));
  struct bn_selector *payload= (struct bn_selector *)object;
  payload->size= size;
  payload->elements= bn_bytes(size + 1);
  if (elements) memcpy(payload->elements, elements, size);
  return object;
}

oop bn_text(const char *elements, size_t size)		{ return bytes(stringVtable, elements, size); }
oop bn_byteArray(const char *elements, size_t size)	{ return bytes(bytesVtable, elements, size); }

oop bn_block(bn_code code, int arity, oop outer, oop state, struct bn_home *home, uintptr_t serial)
{
  oop block= bn_alloc(blockVtable, sizeof(struct bn_block));
  *(struct bn_block *)block= (struct bn_block){ { code, bn_nil, arity }, outer, state, home, serial };
  return block;
}

static oop value0(oop closure, oop self)					{ return bn_call0(self, self); }
static oop value1(oop closure, oop self, oop a)					{ return bn_call1(self, self, a); }
static oop value2(oop closure, oop self, oop a, oop b)				{ return bn_call2(self, self, a, b); }
static oop value3(oop closure, oop self, oop a, oop b, oop c)			{ return bn_call3(self, self, a, b, c); }
static oop value4(oop closure, oop self, oop a, oop b, oop c, oop d)		{ return bn_call4(self, self, a, b, c, d); }
static oop valueAll(oop closure, oop self, oop arguments)			{ return bn_apply(self, self, arguments); }

static oop error__line(oop closure, oop self)	{ return bn_integer(((struct bn_error *)self)->line); }

static oop error__file(oop closure, oop self)
{
  struct bn_methodinfo *method= ((struct bn_error *)self)->method;
  return method ? bn_text(method->file, strlen(method->file)) : bn_nil;
}

static const struct bn_function names[]=
{
#define NAME(FUNCTION)	{ "values." #FUNCTION, (bn_code)FUNCTION, 0, 0 }
  NAME(value0), NAME(value1), NAME(value2), NAME(value3), NAME(value4), NAME(valueAll), NAME(error__line), NAME(error__file), { 0 }
};

static oop family(oop parent)			{ return bn_delegated(bn_vtable(parent)); }

void bn_initValues(void)
{
  oop object= bn_import("_object"), error= bn_vtable(bn_import("_error"));
  if (integerVtable) return;
  bn_nameFunctions("kernel", names);
  bn_export("_integer",	  number(integerVtable= family(object), 0));
  bn_export("_character", number(characterVtable= family(object), 0));
  floatVtable= family(object);
  bn_export("_float",	  bn_float(0));
  bn_export("_string",	  bytes(stringVtable= family(object), 0, 0));
  bn_export("_byteArray", bytes(bytesVtable= family(object), 0, 0));
  blockVtable= family(bn_import("_closure"));
  makeShared();
  bn_export("_flat",	  bn_alloc(family(object), sizeof(struct bn_flat)));
  bn_export("_memory",	  bn_alloc(family(object), sizeof(struct bn_memory)));
  bn_export("_block",	  bn_block((bn_code)value0, 0, bn_nil, bn_nil, 0, 0));

  bn_method(blockVtable, "value",		 bn_closure0(value0, 0));
  bn_method(blockVtable, "value:",		 bn_closure1(value1, 0));
  bn_method(blockVtable, "value:value:",	 bn_closure2(value2, 0));
  bn_method(blockVtable, "value:value:value:",	 bn_closure3(value3, 0));
  bn_method(blockVtable, "value:value:value:value:", bn_closure4(value4, 0));
  bn_method(blockVtable, "valueWithArguments:",	 bn_closure1(valueAll, 0));
  bn_method(error, "line", bn_closure0(error__line, 0));
  bn_method(error, "file", bn_closure0(error__file, 0));
}
