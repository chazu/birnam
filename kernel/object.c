/* object.c -- ordinary objects: named slots, clones, and behavior for one object.
 *
 * This file uses only the public interface of the kernel, and nothing outside
 * it knows how an object stores its slots.  Everything is a message that a
 * family can replace:
 *
 *   object _slotAt: name		object clone
 *   object _slotAt: name put: value	object _new	(a clone with empty slots)
 *   object _slotNames			object _own
 *   object _addSlot: name
 *   object _slots: names		(a prototype that adds slots to the receiver's)
 *
 * The data of a vtable is a _layout.  It gives a fixed place to the slots that
 * the family had when it was made.  Slots that were added later are in a list
 * of names and values, which the first word of the payload refers to.
 */

#include "bn.h"

#include <string.h>

struct layout { oop owner, fixed, added; };	/* fixed, added: vectors of selectors */
struct object { oop extra, slots[]; };		/* extra: nil, or a vector { name, value, ... } */

static oop layoutVtable, selectorVtable, vectorVtable;

static struct layout *asLayout(oop object)	{ return (struct layout *)object; }
static struct object *asObject(oop object)	{ return (struct object *)object; }
static struct bn_vector *asVector(oop object)	{ return (struct bn_vector *)object; }
static struct bn_vtable *asVtable(oop object)	{ return (struct bn_vtable *)object; }

static size_t sizeOf(oop vector)		{ return asVector(vector)->size; }

static oop newLayout(oop owner, oop fixed)
{
  oop layout= bn_alloc(layoutVtable, sizeof(struct layout));
  *asLayout(layout)= (struct layout){ owner, fixed, bn_vector(0, 0) };
  return layout;
}

static oop newFamily(oop parent, oop owner, oop fixed)
{
  oop vtable= bn_delegated(parent);
  asVtable(vtable)->data= newLayout(owner, fixed);
  return vtable;
}

static oop newObject(oop vtable, oop fixed)
{
  size_t size= sizeOf(fixed), i;
  oop object= bn_alloc(vtable, sizeof(struct object) + size * sizeof(oop));
  asObject(object)->extra= bn_nil;
  for (i= 0;  i < size;  ++i) asObject(object)->slots[i]= bn_nil;
  return object;
}

/* The layout is 0 if this file did not make the family.  An integer, for
 * example, can delegate to Object, but its payload does not contain slots. */

static struct layout *layoutOf(oop object)
{
  oop data= asVtable(bn_vtable(object))->data;
  return bn_isKindOf(data, layoutVtable) ? asLayout(data) : 0;
}

static oop notOrdinary(oop object)
{
  return bn_fail("notOrdinary", "the payload of this object does not contain slots", bn_nil, object);
}

/* A family that delegates to this one has the slots that are added here, too. */

static int isAdded(oop object, oop name)
{
  oop vtable= bn_vtable(object);
  for (;  vtable != bn_nil;  vtable= asVtable(vtable)->delegate)
    if (bn_isKindOf(asVtable(vtable)->data, layoutVtable))
      {
	oop added= asLayout(asVtable(vtable)->data)->added;
	for (size_t i= 0;  i < sizeOf(added);  ++i)
	  if (asVector(added)->elements[i] == name) return 1;
      }
  return 0;
}

static oop append(oop vector, size_t count, const oop *elements)
{
  size_t size= sizeOf(vector);
  oop larger= bn_vector(size + count, 0);
  memcpy(asVector(larger)->elements, asVector(vector)->elements, size * sizeof(oop));
  if (count) memcpy(asVector(larger)->elements + size, elements, count * sizeof(oop));
  return larger;
}

/* The place of a slot, or 0.  An added slot has no place before the first store. */

static oop *place(oop object, oop name)
{
  oop fixed= layoutOf(object)->fixed, extra= asObject(object)->extra;
  size_t i;
  for (i= 0;  i < sizeOf(fixed);  ++i)
    if (asVector(fixed)->elements[i] == name) return asObject(object)->slots + i;
  if (extra != bn_nil)
    for (i= 0;  i < sizeOf(extra);  i += 2)
      if (asVector(extra)->elements[i] == name) return asVector(extra)->elements + i + 1;
  return 0;
}

/* ---- places for compiled code ---- */

/* A fixed slot has the same place in all objects with the same vtable.  This
 * is true until the family gets another method for the messages.  A slot
 * without a fixed place never gets one, so this remembers that also. */

enum { placeBits= 12, placeCount= 1 << placeBits };	/* the entry n can also be at n ^ 1 */

#define NO_PLACE	SIZE_MAX	/* the offset if the slot has no fixed place */

static struct bn_place *places[placeCount];
static oop s_slotAt_, s_slotAt_put_, standardGet, standardPut;

static size_t offsetIn(oop vtable, oop name)
{
  oop data= asVtable(vtable)->data;
  if (bn_lookup(vtable, s_slotAt_) != standardGet || bn_lookup(vtable, s_slotAt_put_) != standardPut) return NO_PLACE;
  if (!bn_isKindOf(data, layoutVtable)) return NO_PLACE;
  for (size_t i= 0;  i < sizeOf(asLayout(data)->fixed);  ++i)
    if (asVector(asLayout(data)->fixed)->elements[i] == name) return offsetof(struct object, slots) / sizeof(oop) + i;
  return NO_PLACE;
}

static struct bn_place *findOrMakePlace(oop vtable, oop name)
{
  size_t index= bn_hash(vtable, name, placeBits), offset= NO_PLACE;
  struct bn_place *known= 0;
  for (size_t i= 0;  i < 2;  ++i)
    if ((known= places[index ^ i]) && known->vtable == vtable && known->name == name)
      return known->offset == NO_PLACE ? &bn_noPlace : known;
  offset= offsetIn(vtable, name);
  if ((known= places[index ^ 1])) __atomic_store_n(&known->vtable, 0, __ATOMIC_RELEASE);
  places[index ^ 1]= places[index];
  places[index]= known= bn_pointers(sizeof(*known));
  *known= (struct bn_place){ vtable, name, offset };
  return offset == NO_PLACE ? &bn_noPlace : known;
}

static struct bn_place *findPlace(oop object, oop name)
{
  struct bn_place *place= 0;
  bn_lock();
  place= findOrMakePlace(bn_vtable(object), name);
  bn_unlock();
  return place;
}

/* This is true until a method for one of the two messages changes. */

long bn_slotOffset(oop vtable, oop name)	{ return bn.offset ? bn.offset(vtable, name) : -1; }

static long offsetOf(oop vtable, oop name)
{
  size_t offset= offsetIn(vtable, name);
  return offset == NO_PLACE ? -1 : (long)offset;
}

static void flushed(oop selector)
{
  if (selector && selector != s_slotAt_ && selector != s_slotAt_put_) return;
  for (size_t i= 0;  i < placeCount;  ++i)
    if (places[i])
      {
	__atomic_store_n(&places[i]->vtable, 0, __ATOMIC_RELEASE);
	places[i]= 0;
      }
}

static oop noSlot(oop object, oop name)	{ return bn_fail("noSlot", "the object has no slot with this name", name, object); }

static oop slotAt_(oop closure, oop self, oop name)
{
  oop *slot= 0;
  if (!layoutOf(self)) return notOrdinary(self);
  slot= place(self, name);
  if (slot) return *slot;
  return isAdded(self, name) ? bn_nil : noSlot(self, name);
}

static oop slotAt_put_(oop closure, oop self, oop name, oop value)
{
  oop *slot= 0;
  if (!layoutOf(self)) return notOrdinary(self);
  slot= place(self, name);
  if (slot) return *slot= value;
  if (!isAdded(self, name)) return noSlot(self, name);
  if (asObject(self)->extra == bn_nil) asObject(self)->extra= bn_vector(0, 0);
  asObject(self)->extra= append(asObject(self)->extra, 2, (oop[]){ name, value });
  return value;
}

static oop slotNames(oop closure, oop self)
{
  oop names= 0, vtable= bn_vtable(self);
  if (!layoutOf(self)) return notOrdinary(self);
  names= layoutOf(self)->fixed;
  for (;  vtable != bn_nil;  vtable= asVtable(vtable)->delegate)
    if (bn_isKindOf(asVtable(vtable)->data, layoutVtable))
      {
	oop added= asLayout(asVtable(vtable)->data)->added;
	names= append(names, sizeOf(added), asVector(added)->elements);
      }
  return names;
}

static oop addSlot_(oop closure, oop self, oop name)
{
  struct layout *layout= layoutOf(self);
  if (!layout) return notOrdinary(self);
  if (!bn_isKindOf(name, selectorVtable)) return bn_fail("wrongType", "a slot name must be a _selector", bn_nil, name);
  if (place(self, name) || isAdded(self, name)) return bn_fail("slotExists", "the object has this slot", name, self);
  bn_lock();
  layout->added= append(layout->added, 1, &name);
  bn_unlock();
  return self;
}

static oop slots_(oop closure, oop self, oop names)
{
  oop fixed= 0;
  if (!layoutOf(self)) return notOrdinary(self);
  fixed= layoutOf(self)->fixed;
  if (!bn_isKindOf(names, vectorVtable)) return bn_fail("wrongType", "the slot names must be a _vector", bn_nil, names);
  for (size_t i= 0;  i < sizeOf(names);  ++i)
    {
      oop name= asVector(names)->elements[i];
      if (!bn_isKindOf(name, selectorVtable)) return bn_fail("wrongType", "a slot name must be a _selector", bn_nil, name);
      if (isAdded(self, name)) return bn_fail("slotExists", "the parent has this slot", name, self);
      for (size_t j= 0;  j < sizeOf(fixed);  ++j)
	if (asVector(fixed)->elements[j] == name) return bn_fail("slotExists", "the slot has two definitions", name, self);
      fixed= append(fixed, 1, &name);
    }
  return newObject(newFamily(bn_vtable(self), bn_nil, fixed), fixed);
}

static oop delegated(oop closure, oop self)		{ return slots_(closure, self, bn_vector(0, 0)); }

/* The clone shares the behavior.  If the behavior belonged to one object, it
 * now belongs to none, so a later #_own cannot change the clone. */

static oop clone(oop closure, oop self)
{
  struct layout *layout= layoutOf(self);
  oop copy= 0, extra= 0;
  if (!layout) return notOrdinary(self);
  copy= newObject(bn_vtable(self), layout->fixed);
  extra= asObject(self)->extra;
  memcpy(asObject(copy)->slots, asObject(self)->slots, sizeOf(layout->fixed) * sizeof(oop));
  if (extra != bn_nil) asObject(copy)->extra= append(extra, 0, 0);
  if (layout->owner == self) layout->owner= bn_nil;
  return copy;
}

static oop new(oop closure, oop self)
{
  struct layout *layout= layoutOf(self);
  if (!layout) return notOrdinary(self);
  if (layout->owner == self) layout->owner= bn_nil;
  return newObject(bn_vtable(self), layout->fixed);
}

/* After #_own, a change to the receiver's vtable changes the receiver only. */

static oop own(oop closure, oop self)
{
  struct layout *layout= layoutOf(self);
  if (!layout) return notOrdinary(self);
  if (layout->owner != self) ((oop *)self)[-1]= newFamily(bn_vtable(self), self, layout->fixed);
  return self;
}

oop bn_layout(oop object)	{ return (oop)layoutOf(object); }

const char *bn_shape(oop object)
{
  struct layout *layout= layoutOf(object);
  size_t size= 2;
  char *text= 0, *end= 0;
  if (!layout) return "-";
  for (size_t i= 0;  i < sizeOf(layout->fixed);  ++i) size += strlen(bn_name(asVector(layout->fixed)->elements[i])) + 1;
  text= end= bn_bytes(size);
  if (layout->owner == object) *end++= '*';
  for (size_t i= 0;  i < sizeOf(layout->fixed);  ++i)
    {
      const char *name= bn_name(asVector(layout->fixed)->elements[i]);
      if (i) *end++= ' ';
      memcpy(end, name, strlen(name));
      end += strlen(name);
    }
  return text;
}

/* ---- images ---- */

static oop writeOn_(oop closure, oop self, oop image)
{
  struct layout *layout= layoutOf(self);
  oop answer= 0;
  if (!layout) return notOrdinary(self);
  answer= bn_writeObject(image, asObject(self)->extra);
  for (size_t i= 0;  i < sizeOf(layout->fixed) && !bn_isError(answer);  ++i) answer= bn_writeObject(image, asObject(self)->slots[i]);
  return answer;
}

/* The copy has the same fixed slots. */

static oop updateFrom_(oop closure, oop self, oop copy)
{
  struct layout *layout= layoutOf(copy);
  if (!layout) return notOrdinary(copy);
  ((oop *)self)[-1]= bn_vtable(copy);
  asObject(self)->extra= asObject(copy)->extra;
  memcpy(asObject(self)->slots, asObject(copy)->slots, sizeOf(layout->fixed) * sizeof(oop));
  return self;
}

static oop layout__writeOn_(oop closure, oop self, oop image)
{
  oop answer= bn_writeObject(image, asLayout(self)->owner);
  if (!bn_isError(answer)) answer= bn_writeObject(image, asLayout(self)->fixed);
  if (!bn_isError(answer)) answer= bn_writeObject(image, asLayout(self)->added);
  return answer;
}

/* The family can have added slots that the image does not know. */

static oop layout__updateFrom_(oop closure, oop self, oop copy)
{
  oop added= asLayout(copy)->added;
  asLayout(self)->owner= asLayout(copy)->owner;
  for (size_t i= 0;  i < sizeOf(added);  ++i)
    {
      size_t j= 0;
      while (j < sizeOf(asLayout(self)->added) && asVector(asLayout(self)->added)->elements[j] != asVector(added)->elements[i]) ++j;
      if (j == sizeOf(asLayout(self)->added)) asLayout(self)->added= append(asLayout(self)->added, 1, asVector(added)->elements + i);
    }
  return self;
}

static const struct bn_function names[]=
{
#define NAME(FUNCTION)	{ "object." #FUNCTION, (bn_code)FUNCTION, 0, 0 }
  NAME(slotAt_), NAME(slotAt_put_), NAME(slotNames), NAME(addSlot_), NAME(slots_), NAME(delegated), NAME(clone), NAME(new), NAME(own),
  NAME(writeOn_), NAME(updateFrom_), NAME(layout__writeOn_), NAME(layout__updateFrom_), { 0 }
};

void bn_initObjects(void)
{
  oop object= 0, vtable= 0;
  if (layoutVtable) return;
  bn_nameFunctions("kernel", names);
  layoutVtable= bn_delegated(bn_vtable(bn_import("_object")));
  selectorVtable= bn_vtable(bn_intern("Object"));
  vectorVtable= bn_vtable(bn_vector(0, 0));
  vtable= newFamily(bn_vtable(bn_import("_object")), bn_nil, bn_vector(0, 0));
  object= newObject(vtable, bn_vector(0, 0));
  s_slotAt_= bn_intern("_slotAt:");
  s_slotAt_put_= bn_intern("_slotAt:put:");
  bn_method(vtable, "_slotAt:",	    standardGet= bn_closure1(slotAt_, 0));
  bn_method(vtable, "_slotAt:put:", standardPut= bn_closure2(slotAt_put_, 0));
  bn.place= findPlace;
  bn.offset= offsetOf;
  bn.flushed= flushed;
  bn_method(vtable, "_slotNames",   bn_closure0(slotNames, 0));
  bn_method(vtable, "_addSlot:",    bn_closure1(addSlot_, 0));
  bn_method(vtable, "_slots:",	    bn_closure1(slots_, 0));
  bn_method(vtable, "_delegated",   bn_closure0(delegated, 0));
  bn_method(vtable, "clone",	    bn_closure0(clone, 0));
  bn_method(vtable, "_new",	    bn_closure0(new, 0));
  bn_method(vtable, "_own",	    bn_closure0(own, 0));
  bn_method(vtable, "_writeOn:",    bn_closure1(writeOn_, 0));
  bn_method(vtable, "_updateFrom:", bn_closure1(updateFrom_, 0));
  bn_method(layoutVtable, "_writeOn:",	  bn_closure1(layout__writeOn_, 0));
  bn_method(layoutVtable, "_updateFrom:", bn_closure1(layout__updateFrom_, 0));
  bn_export("Object", object);
}
