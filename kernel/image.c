/* image.c -- images: the objects of a running system as a shared library
 *
 * Only a family knows what is in its payloads, so an object writes itself:
 * #_writeOn: sends one message to the image for each word.  Then compiler/image
 * writes a C file.  In the library, the objects are data, and the references
 * between them are correct when the system has loaded it.  This file connects
 * them to the objects that exist already.  See bn.h.
 */

#include "bn.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static oop s_object_, s_integer_, s_bytes_, s_constant_, s_pointerInto_offset_, s_function_module_, s_codeOf_, s_writeCodeOf_on_, s_isNamed_,
  s_includes_of_, s_includesMethod_, s_updateFrom_, s_loaded, s_clearPointersIn_, s_removeMethod_, s_methodAt_put_, s_delegate_;

static struct bn_vector *asVector(oop object)	{ return (struct bn_vector *)object; }
static struct bn_vtable *asVtable(oop object)	{ return (struct bn_vtable *)object; }
static struct bn_assoc *asAssoc(oop object)	{ return (struct bn_assoc *)object; }

/* ---- writing ---- */

oop bn_writeObject(oop image, oop object)	{ return bn.send1(s_object_, image, object ? object : bn_nil); }
oop bn_writeInteger(oop image, int64_t value)	{ return bn.send1(s_integer_, image, bn_integer(value)); }

oop bn_writeBytes(oop image, const void *bytes, size_t size)
{
  return bn.send1(s_bytes_, image, bn_byteArray(bytes, size));
}

#define TRY(EXPRESSION)	do { oop answer_= EXPRESSION;  if (bn_isError(answer_)) return answer_; } while (0)

#define OBJECT(VALUE)	TRY(bn_writeObject(image, VALUE))
#define INTEGER(VALUE)	TRY(bn_writeInteger(image, VALUE))
#define PAIR(PLACE)	do { int64_t pair_= 0;  memcpy(&pair_, PLACE, sizeof(pair_));  INTEGER(pair_); } while (0)	/* two ints */

static oop object__writeOn_(oop closure, oop self, oop image)
{
  return bn_fail("notSaved", "the family of this object does not describe its payload to an image", bn_nil, self);
}

static oop object__forImage(oop closure, oop self)		{ return self; }

static oop number__writeOn_(oop closure, oop self, oop image)	{ return bn_writeInteger(image, *(int64_t *)self); }

static oop bytes__writeOn_(oop closure, oop self, oop image)
{
  struct bn_selector *text= (struct bn_selector *)self;
  INTEGER((int64_t)text->size);
  return bn_writeBytes(image, text->elements, text->size + 1);
}

static oop vector__writeOn_(oop closure, oop self, oop image)
{
  INTEGER((int64_t)asVector(self)->size);
  for (size_t i= 0;  i < asVector(self)->size;  ++i) OBJECT(asVector(self)->elements[i]);
  return self;
}

static oop assoc__writeOn_(oop closure, oop self, oop image)
{
  OBJECT(asAssoc(self)->key);
  OBJECT(asAssoc(self)->value);
  INTEGER(0);
  return self;
}

static oop assoc__updateFrom_(oop closure, oop self, oop copy)
{
  asAssoc(self)->value= asAssoc(copy)->value;
  return self;
}

/* The function is code of a library, or the code of a _flat, or else the data
 * of the closure knows it. */

static oop writeCode(oop self, oop image)
{
  struct bn_closure *closure= (struct bn_closure *)self;
  const char *module= 0, *name= 0;
  if (bn_isKindOf(closure->data, bn_vtable(bn_import("_flat")))) return bn.send1(s_codeOf_, image, closure->data);
  name= bn_functionName(closure->method, &module);
  if (name) return bn.send2(s_function_module_, image, bn_text(name, strlen(name)), bn_text(module, strlen(module)));
  return bn.send2(s_writeCodeOf_on_, closure->data, self, image);
}

static oop object__writeCodeOf_on_(oop closure, oop self, oop code, oop image)
{
  return bn_fail("notSaved", "an image cannot contain this machine code", bn_nil, self);
}

static oop closure__writeOn_(oop closure, oop self, oop image)
{
  TRY(writeCode(self, image));
  OBJECT(((struct bn_closure *)self)->data);
  INTEGER(((struct bn_closure *)self)->arity);
  return self;
}

/* The method around the block is not active any more, so a return from the
 * block has no home. */

static oop block__writeOn_(oop closure, oop self, oop image)
{
  TRY(closure__writeOn_(closure, self, image));
  OBJECT(((struct bn_block *)self)->outer);
  OBJECT(((struct bn_block *)self)->state);
  INTEGER(0);
  INTEGER(0);
  return self;
}

static oop error__writeOn_(oop closure, oop self, oop image)
{
  struct bn_error *error= (struct bn_error *)self;
  OBJECT(error->kind);
  OBJECT(error->message);
  OBJECT(error->selector);
  OBJECT(error->receiver);
  INTEGER(0);
  INTEGER(error->line);
  return bn_true;
}

/* The methods of a library are in the library.  So if the vtable has a name,
 * the image gets only the others. */

static oop vtable__writeOn_(oop closure, oop self, oop image)
{
  struct bn_vtable *vtable= asVtable(self);
  oop bindings= bn_vector(vtable->tally < 4 ? 4 : vtable->tally, 0);
  int isNamed= bn.send1(s_isNamed_, image, self) == bn_true;
  size_t count= 0;
  for (size_t i= 0;  i < vtable->tally;  ++i)
    {
      oop each= asVector(vtable->bindings)->elements[i], isIncluded= 0;
      if (isNamed && asAssoc(each)->origin == asAssoc(each)->value) continue;
      if (isNamed && bn.send2(s_includes_of_, image, asAssoc(each)->key, self) != bn_true) continue;
      isIncluded= bn.send1(s_includesMethod_, image, asAssoc(each)->value);
      if (bn_isError(isIncluded)) return isIncluded;
      if (isIncluded != bn_true) continue;
      asVector(bindings)->elements[count++]= each;
    }
  INTEGER((int64_t)count);
  OBJECT(bindings);
  OBJECT(vtable->delegate);
  OBJECT(vtable->data);
  OBJECT(vtable->removed);
  return self;
}

static int hasBinding(oop vtable, oop selector)
{
  for (size_t i= 0;  i < asVtable(vtable)->tally;  ++i)
    if (asAssoc(asVector(asVtable(vtable)->bindings)->elements[i])->key == selector) return 1;
  return 0;
}

static oop vtable__updateFrom_(oop closure, oop self, oop copy)
{
  struct bn_vtable *new= asVtable(copy);
  if (new->removed != bn_nil)
    for (size_t i= 0;  i < asVector(new->removed)->size;  ++i)
      if (hasBinding(self, asVector(new->removed)->elements[i]))
	TRY(bn.send1(s_removeMethod_, self, asVector(new->removed)->elements[i]));
  if (new->delegate != asVtable(self)->delegate) TRY(bn.send1(s_delegate_, self, new->delegate));
  asVtable(self)->data= new->data;
  for (size_t i= 0;  i < new->tally;  ++i)
    {
      struct bn_assoc *each= asAssoc(asVector(new->bindings)->elements[i]);
      TRY(bn.send2(s_methodAt_put_, self, each->key, each->value));
    }
  return self;
}

static oop writeText(oop image, const char *text)	{ return bn.send1(s_constant_, image, bn_byteArray(text, strlen(text) + 1)); }

static oop flat__writeOn_(oop closure, oop self, oop image)
{
  struct bn_flat *flat= (struct bn_flat *)self;
  TRY(bn.send1(s_codeOf_, image, self));
  OBJECT(flat->owner);
  OBJECT(flat->literals);
  TRY(bn_writeBytes(image, flat->words, flat->size * sizeof(*flat->words)));
  INTEGER((int64_t)flat->size);
  PAIR(&flat->arity);			/* and parameters */
  PAIR(&flat->locations);		/* and state */
  PAIR(&flat->next);			/* and home */
  INTEGER(0);				/* heat */
  INTEGER(0);				/* sites */
  INTEGER(0);				/* refused */
  TRY(writeText(image, flat->info.name));
  TRY(writeText(image, flat->info.type));
  TRY(writeText(image, flat->info.file));
  INTEGER(flat->info.line);
  return self;
}

/* An address in the memory of the process has no meaning in another one.  So
 * the pointers in the memory are 0 in the image, and so is the address of
 * memory that does not belong to an object. */

static oop memory__writeOn_(oop closure, oop self, oop image)
{
  struct bn_memory *memory= (struct bn_memory *)self;
  oop owner= memory->owner ? memory->owner : bn_nil;
  int isPart= bn_isKindOf(owner, bn_vtable(bn_import("_memory")));
  struct bn_memory *whole= isPart ? (struct bn_memory *)owner : memory;
  if (isPart && whole->address && memory->address >= whole->address && memory->address <= whole->address + whole->size)
    {
      TRY(bn.send2(s_pointerInto_offset_, image, owner, bn_integer(memory->address - whole->address)));
      INTEGER((int64_t)memory->size);
    }
  else if (!isPart && memory->address && memory->size)
    {
      oop bytes= bn_byteArray(memory->address, memory->size);
      if (memory->type && memory->type != bn_nil) TRY(bn.send1(s_clearPointersIn_, memory->type, bytes));
      TRY(bn.send1(s_bytes_, image, bytes));
      INTEGER((int64_t)memory->size);
    }
  else
    {
      INTEGER(0);
      INTEGER(0);
    }
  OBJECT(memory->type ? memory->type : bn_nil);
  OBJECT(owner);
  return self;
}

/* ---- loading ---- */

static oop needs(const char *message, const char *name)
{
  size_t size= strlen(message) + strlen(name) + 1;
  char *text= bn_bytes(size);
  snprintf(text, size, "%s%s", message, name);
  return bn_fail("cannotLoad", text, bn_nil, bn_nil);
}

static const char *slotNames(const char *shape)		{ return *shape == '*' ? shape + 1 : shape; }

/* Answers the object, or 0, or an _error in *error. */

static void *follow(const char *path, size_t size, oop *error)
{
  char *name= bn_bytes(size), *detail= 0;	/* without the letter */
  const char *shape= 0;
  oop value= 0;
  memcpy(name, path + 1, size - 1);
  if (*path == 'S') return bn_intern(name);
  if (*path == 'I') return bn_integer(strtoll(name, 0, 10));
  if (*path == 'H') return bn_character(strtoll(name, 0, 10));
  detail= strchr(name, '\t');
  if (detail) *detail++= 0;
  switch (*path)
    {
    case 'A':
      if (!bn_isDefined(name)) bn_define(name, bn_nil);
      return bn_global(name);
    case 'R':
      if (!bn_isDefined(name) || bn_import(name) == bn_nil) { *error= needs("the image needs a value for the name ", name);  return 0; }
      return bn_global(name);
    case 'C':
      {
	bn_code code= bn_functionNamed(name, detail);
	void *address= 0;
	if (!code) { *error= needs("the image needs this C function of a library: ", detail);  return 0; }
	memcpy(&address, &code, sizeof(address));
	return address;
      }
    }
  if (!bn_isDefined(name)) return 0;
  value= bn_import(name);
  if (value == bn_nil && strcmp(name, "nil")) return 0;
  shape= bn_shape(value);
  if (strcmp(slotNames(shape), slotNames(detail)))
    {
      if (asAssoc(bn_global(name))->origin == value) *error= needs("a library has other slots than the image for ", name);
      return 0;
    }
  if (*path == 'V') return value;
  if (strcmp(shape, detail)) return 0;		/* the behavior of one object is not that of a family */
  switch (*path)
    {
    case 'T': return bn_vtable(value);
    case 'M': return bn_vtable(bn_vtable(value));
    case 'L': return bn_layout(value);
    case 'Y': return bn_layout(value) ? bn_vtable(bn_layout(value)) : 0;
    }
  *error= needs("the image has an unknown path: ", path);
  return 0;
}

static void *resolve(const struct bn_image *image, const struct bn_target *target, oop *error)
{
  const char *path= target->paths;
  while (*path)
    {
      size_t size= strcspn(path, "\n");
      void *found= follow(path, size, error);
      if (*error) return 0;
      if (found) return found;
      path += size;
      if (*path) ++path;
    }
  if (target->copy) return image->words + target->copy;
  {
    size_t size= strcspn(target->paths + 1, "\t\n");
    char *name= bn_bytes(size + 1);
    memcpy(name, target->paths + 1, size);
    *error= needs("the image needs an object with the same slots as its ", name);
  }
  return 0;
}

/* Nothing changes before all targets are there. */

oop bn_loadImage(const struct bn_image *image)
{
  const char *name= bn_starting() ? bn_starting() : "image";
  void **found= bn_pointers((image->targetCount + 1) * sizeof(*found));
  oop error= 0, loaded= 0, start= 0, answer= bn_true;
  if (image->version != bn_imageVersion) return needs("another version of the kernel wrote the image ", name);
  for (size_t i= 0;  image->modules[i];  ++i)
    {
      answer= bn_require(image->modules[i]);
      if (bn_isError(answer)) return answer;
    }
  for (size_t i= 0;  i < image->targetCount;  ++i)
    {
      found[i]= resolve(image, image->targets + i, &error);
      if (error) return error;
    }
  bn_provide(name);
  for (size_t i= 0;  image->contents[i];  ++i) bn_provide(image->contents[i]);
  for (size_t i= 0;  i < image->fixupCount;  ++i) image->words[image->fixups[i].word].p= found[image->fixups[i].target];
  for (size_t i= 0;  i < image->targetCount;  ++i)
    {
      union bn_word *copy= image->words + image->targets[i].copy;
      if (image->targets[i].copy && found[i] != copy)
	{
	  answer= bn.send1(s_updateFrom_, (oop)found[i], (oop)copy);
	  if (bn_isError(answer)) return answer;
	}
    }
  bn_flush(0);
  loaded= (oop)(image->words + image->loaded);
  start= (oop)(image->words + image->start);
  for (size_t i= 0;  i < asVector(loaded)->size;  ++i)
    {
      answer= bn.send0(s_loaded, asVector(loaded)->elements[i]);
      if (bn_isError(answer)) return answer;
    }
  if (asVector(start)->size) return bn.send0(bn_intern("value"), asVector(start)->elements[0]);
  return bn_true;
}

static const struct bn_function names[]=
{
#define NAME(FUNCTION)	{ "image." #FUNCTION, (bn_code)FUNCTION, 0, 0 }
  NAME(object__forImage), NAME(object__writeOn_), NAME(number__writeOn_), NAME(bytes__writeOn_), NAME(vector__writeOn_), NAME(assoc__writeOn_),
  NAME(assoc__updateFrom_), NAME(object__writeCodeOf_on_), NAME(closure__writeOn_), NAME(block__writeOn_), NAME(error__writeOn_),
  NAME(vtable__writeOn_), NAME(vtable__updateFrom_), NAME(flat__writeOn_), NAME(memory__writeOn_), { 0 }
};

void bn_initImages(void)
{
  static const struct { const char *family;  bn_method1 write; } writers[]=
    {
      { "_object", object__writeOn_ }, { "_integer", number__writeOn_ }, { "_character", number__writeOn_ }, { "_float", number__writeOn_ },
      { "_string", bytes__writeOn_ }, { "_byteArray", bytes__writeOn_ }, { "_vector", vector__writeOn_ }, { "_assoc", assoc__writeOn_ },
      { "_closure", closure__writeOn_ }, { "_block", block__writeOn_ }, { "_error", error__writeOn_ }, { "_vtable", vtable__writeOn_ },
      { "_flat", flat__writeOn_ }, { "_memory", memory__writeOn_ }
    };
  if (s_object_) return;
  bn_nameFunctions("kernel", names);
  bn_initMemory();
  s_object_=		  bn_intern("object:");
  s_integer_=		  bn_intern("integer:");
  s_bytes_=		  bn_intern("bytes:");
  s_constant_=		  bn_intern("constant:");
  s_pointerInto_offset_=  bn_intern("pointerInto:offset:");
  s_function_module_=	  bn_intern("function:module:");
  s_codeOf_=		  bn_intern("codeOf:");
  s_writeCodeOf_on_=	  bn_intern("_writeCodeOf:on:");
  s_isNamed_=		  bn_intern("isNamed:");
  s_includes_of_=	  bn_intern("includes:of:");
  s_includesMethod_=	  bn_intern("includesMethod:");
  s_updateFrom_=	  bn_intern("_updateFrom:");
  s_loaded=		  bn_intern("_loaded");
  s_clearPointersIn_=	  bn_intern("_clearPointersIn:");
  s_removeMethod_=	  bn_intern("_removeMethod:");
  s_methodAt_put_=	  bn_intern("methodAt:put:");
  s_delegate_=		  bn_intern("_delegate:");
  for (size_t i= 0;  i < sizeof(writers) / sizeof(*writers);  ++i)
    bn_method(bn_vtable(bn_import(writers[i].family)), "_writeOn:", bn_closure1(writers[i].write, 0));
  bn_method(bn_vtable(bn_import("_object")), "_forImage", bn_closure0(object__forImage, 0));
  bn_method(bn_vtable(bn_import("_object")), "_writeCodeOf:on:", bn_closure2(object__writeCodeOf_on_, 0));
  bn_method(bn_vtable(bn_import("_assoc")), "_updateFrom:", bn_closure1(assoc__updateFrom_, 0));
  bn_method(bn_vtable(bn_import("_vtable")), "_updateFrom:", bn_closure1(vtable__updateFrom_, 0));
}
