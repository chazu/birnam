/* alien.c -- objects for the memory of C programs
 *
 * A _memory is an address with a C type.  The type is an object from
 * compiler/alien, which the kernel only passes on.  The functions here move a
 * value between an object and the memory, for calls and for the fields of a
 * structure.
 */

#include "bn.h"

#include <errno.h>
#include <string.h>

static oop memoryVtable;
static __thread int lastError;

static struct bn_memory *asMemory(oop object)	{ return (struct bn_memory *)object; }

static int isMemory(oop object)
{
  if (!memoryVtable) memoryVtable= bn_vtable(bn_import("_memory"));
  return bn_isKindOf(object, memoryVtable);
}

/* prototype gives the family and the type */

oop bn_memoryAt(oop prototype, void *address, size_t size, oop owner)
{
  oop memory= 0;
  if (!isMemory(prototype)) return bn_fail("wrongType", "the prototype must be a _memory", bn_nil, prototype);
  memory= bn_alloc(bn_vtable(prototype), sizeof(struct bn_memory));
  *asMemory(memory)= (struct bn_memory){ address, size, asMemory(prototype)->type, owner };
  return memory;
}

/* The collector looks into this memory, so it can hold pointers to other memory from here. */

oop bn_memory(oop prototype, size_t size)
{
  return bn_memoryAt(prototype, bn_pointers(size ? size : 1), size, bn_nil);
}

int bn_cError(void)	{ return lastError; }

/* ---- from an object to C ---- */

static oop reject(const char *kind, const char *message, oop value)	{ return bn_fail(kind, message, bn_nil, value); }

static int wordOf(oop value, int64_t *word)
{
  if (bn_isInteger(value))	  *word= bn_integerValue(value);
  else if (bn_isCharacter(value)) *word= bn_characterValue(value);
  else if (value == bn_true)	  *word= 1;
  else if (value == bn_false)	  *word= 0;
  else return 0;
  return 1;
}

/* A value of size bytes can have or not have a sign: 255 and -1 are the same byte. */

static int fits(int64_t word, size_t size)
{
  if (size >= 8) return 1;
  return word >= -((int64_t)1 << (size * 8 - 1)) && word < (int64_t)1 << (size * 8);
}

static void storeWord(int64_t word, size_t size, void *place)
{
  int8_t w1= (int8_t)word;  int16_t w2= (int16_t)word;  int32_t w4= (int32_t)word;
  switch (size)
    {
    case 1:  memcpy(place, &w1, 1);  break;
    case 2:  memcpy(place, &w2, 2);  break;
    case 4:  memcpy(place, &w4, 4);  break;
    default: memcpy(place, &word, 8);
    }
}

static int64_t loadWord(int kind, size_t size, const void *place)
{
  int sign= kind == bn_cSigned;
  int8_t w1;  int16_t w2;  int32_t w4;  int64_t w8;
  switch (size)
    {
    case 1:  memcpy(&w1, place, 1);  return sign ? w1 : (uint8_t)w1;
    case 2:  memcpy(&w2, place, 2);  return sign ? w2 : (uint16_t)w2;
    case 4:  memcpy(&w4, place, 4);  return sign ? w4 : (int64_t)(uint32_t)w4;
    default: memcpy(&w8, place, 8);  return w8;
    }
}

/* An object that is not simple converts itself: #asC: gets the prototype of
 * the type.  The answer is what must stay alive while C uses the value, or an
 * _error.  If wide is true, an integer fills 8 bytes, as in a register. */

oop bn_cStore(int kind, size_t size, oop prototype, oop value, void *place)
{
  int wide= kind & bn_cWide;
  int64_t word= 0;
  kind &= ~bn_cWide;
  for (int again= 0;  ;  again= 1)
    {
      if (bn_isError(value)) return value;
      switch (kind)
	{
	case bn_cVoid:
	  return value;
	case bn_cBoolean:
	  storeWord(value != bn_false && value != bn_nil && !(wordOf(value, &word) && !word), wide ? 8 : size, place);
	  return value;
	case bn_cSigned:
	case bn_cUnsigned:
	  if (!wordOf(value, &word)) break;
	  if (!fits(word, size)) return reject("outOfRange", "the number does not fit in the C type", value);
	  if (wide)
	    {
	      int64_t narrow= 0;
	      storeWord(word, size, &narrow);
	      word= loadWord(kind, size, &narrow);
	      size= 8;
	    }
	  storeWord(word, size, place);
	  return value;
	case bn_cFloat:
	  {
	    double number= 0;
	    if (bn_isFloat(value))	  number= bn_floatValue(value);
	    else if (bn_isInteger(value)) number= (double)bn_integerValue(value);
	    else break;
	    if (size == 4)
	      {
		float single= (float)number;
		memcpy(place, &single, 4);
	      }
	    else
	      memcpy(place, &number, 8);
	    return value;
	  }
	case bn_cPointer:
	case bn_cString:
	  {
	    const void *address= 0;
	    if (value == bn_nil)	   address= 0;
	    else if (isMemory(value))	   address= asMemory(value)->address;
	    else if (bn_isBytes(value))	   address= ((struct bn_selector *)value)->elements;
	    else if (bn_isInteger(value))  address= (void *)(intptr_t)bn_integerValue(value);
	    else break;
	    memcpy(place, &address, sizeof(address));
	    return value;
	  }
	case bn_cStructure:
	  if (!isMemory(value) || asMemory(value)->type != asMemory(prototype)->type) break;
	  memmove(place, asMemory(value)->address, size);
	  return value;
	default:
	  return reject("wrongType", "a value of this C type cannot be copied", prototype);
	}
      if (again) return reject("wrongType", "the object cannot become a value of the C type", value);
      value= bn.send1(bn_intern("asC:"), value, prototype);
    }
}

/* ---- from C to an object ---- */

static oop unsignedWord(int64_t word)
{
  oop half= 0;
  if (word >= 0) return bn_integer(word);
  half= bn_integer((int64_t)((uint64_t)word >> 1));		/* the library makes a large integer */
  return bn.send1(bn_intern("+"), bn.send1(bn_intern("+"), half, half), bn_integer(word & 1));
}

/* prototype: for a pointer, that of the type it points to.  For a structure, that of its type. */

oop bn_cLoad(int kind, size_t size, oop prototype, const void *place)
{
  switch (kind & ~bn_cWide)
    {
    case bn_cBoolean:	return bn_boolean(*(const char *)place != 0);
    case bn_cSigned:	return bn_integer(loadWord(bn_cSigned, size, place));
    case bn_cUnsigned:	return unsignedWord(loadWord(bn_cUnsigned, size, place));
    case bn_cFloat:
      {
	double number= 0;
	float single= 0;
	if (size == 8) memcpy(&number, place, 8);
	else
	  {
	    memcpy(&single, place, 4);
	    number= single;
	  }
	return bn_float(number);
      }
    case bn_cString:
    case bn_cPointer:
      {
	void *address= 0;
	memcpy(&address, place, sizeof(address));
	if (!address) return bn_nil;
	if ((kind & ~bn_cWide) == bn_cString) return bn_text(address, strlen(address));
	return bn_memoryAt(prototype, address, 0, bn_nil);
      }
    case bn_cStructure:
      {
	oop memory= bn_memory(prototype, size);
	if (!bn_isError(memory)) memcpy(asMemory(memory)->address, place, size);
	return memory;
      }
    default:
      return bn_nil;
    }
}

/* The result of a call.  errno is still that of the called function. */

oop bn_cResult(int kind, size_t size, oop prototype, const void *place)
{
  struct bn_context *context= bn_context();
  oop pending= context->pending;
  lastError= errno;
  if (!pending) return bn_cLoad(kind, size, prototype, place);
  context->pending= 0;
  return pending;
}

/* The answer of a block goes to C.  C knows nothing about an _error, so the
 * next bn_cResult() answers it. */

void bn_cAnswer(int kind, size_t size, oop prototype, oop value, void *place)
{
  oop kept= bn_cStore(kind, size, prototype, value, place);
  if (!bn_isError(kept)) return;
  memset(place, 0, kind & bn_cWide && size < 8 ? 8 : size);
  if (!bn_context()->pending) bn_context()->pending= kept;
}

void bn_cLeave(struct bn_frame *frame)	{ bn_leave(frame); }

void bn_cClear(void)	{ errno= 0; }

/* ---- fields ---- */

/* The data of these closures: a _vector with the kind, the size, the offset,
 * the first bit, the number of bits (0: not a bit field), the prototype for
 * bn_cLoad, and the prototype for bn_cStore. */

enum { f_kind, f_size, f_offset, f_shift, f_width, f_load, f_store };

static int64_t part(const oop *field, int index)	{ return bn_integerValue(field[index]); }

static oop getField(oop closure, oop self)
{
  const oop *field= ((struct bn_vector *)((struct bn_closure *)closure)->data)->elements;
  int kind= (int)part(field, f_kind), width= (int)part(field, f_width);
  size_t size= (size_t)part(field, f_size);
  char *place= 0;
  if (!isMemory(self) || !asMemory(self)->address) return reject("wrongType", "only C memory has fields", self);
  place= asMemory(self)->address + part(field, f_offset);
  if (width)
    {
      uint64_t bits= (uint64_t)loadWord(bn_cUnsigned, size, place) << (64 - width - part(field, f_shift));
      if (kind == bn_cBoolean) return bn_boolean(bits != 0);
      return kind == bn_cSigned ? bn_integer((int64_t)bits >> (64 - width)) : unsignedWord((int64_t)(bits >> (64 - width)));
    }
  if (kind == bn_cStructure || kind == bn_cArray)		/* the memory in the outer structure, not a copy */
    return bn_memoryAt(field[f_load], place, size, asMemory(self)->owner == bn_nil ? self : asMemory(self)->owner);
  return bn_cLoad(kind, size, field[f_load], place);
}

static oop setField(oop closure, oop self, oop value)
{
  const oop *field= ((struct bn_vector *)((struct bn_closure *)closure)->data)->elements;
  int kind= (int)part(field, f_kind), width= (int)part(field, f_width);
  size_t size= (size_t)part(field, f_size);
  oop kept= 0;
  char *place= 0;
  if (!isMemory(self) || !asMemory(self)->address) return reject("wrongType", "only C memory has fields", self);
  place= asMemory(self)->address + part(field, f_offset);
  if (width)
    {
      int64_t word= 0, shift= part(field, f_shift);
      uint64_t mask= width == 64 ? UINT64_MAX : ((uint64_t)1 << width) - 1, old= (uint64_t)loadWord(bn_cUnsigned, size, place);
      if (!wordOf(value, &word)) return reject("wrongType", "the object cannot become a value of the C type", value);
      if (width < 64 && (word < -((int64_t)1 << (width - 1)) || word > (int64_t)mask))
	return reject("outOfRange", "the number does not fit in the C type", value);
      storeWord((int64_t)((old & ~(mask << shift)) | (((uint64_t)word & mask) << shift)), size, place);
      return value;
    }
  kept= bn_cStore(kind, size, field[f_store], value, place);
  return bn_isError(kept) ? kept : value;
}

static const struct bn_function names[]= { { "getField", (bn_code)getField, 0, 0 }, { "setField", (bn_code)setField, 0, 0 }, { 0 } };

void bn_initMemory(void)
{
  static int isNamed= 0;
  if (!isNamed) bn_nameFunctions("kernel", names);
  isNamed= 1;
}

oop bn_cGetter(oop field)	{ return bn_closure0(getField, field); }
oop bn_cSetter(oop field)	{ return bn_closure1(setField, field); }
