" Array.st -- support for arrays of pointers

  Copyright (c) 2005 Ian Piumarta
  All rights reserved.

  Permission is hereby granted, free of charge, to any person obtaining a
  copy of this software and associated documentation files (the 'Software'),
  to deal in the Software without restriction, including without limitation
  the rights to use, copy, modify, merge, publish, distribute, and/or sell
  copies of the Software, and to permit persons to whom the Software is
  furnished to do so, provided that the above copyright notice(s) and this
  permission notice appear in all copies of the Software and that both the
  above copyright notice(s) and this permission notice appear in supporting
  documentation.

  THE SOFTWARE IS PROVIDED 'AS IS'.  USE ENTIRELY AT YOUR OWN RISK.

  Changed for birnam in 2026.
"

{ import: ArrayedCollection }

{ include <string.h> }

"An Array is a _vector of the kernel."

{
  static struct bn_vector *vector(oop object)	{ return (struct bn_vector *)object; }

  /* the place of an element, or 0.  The first index is 1 */

  static oop *place(oop array, oop index)
  {
    uint64_t offset= bn_isInteger(index) ? (uint64_t)bn_integerValue(index) - 1 : UINT64_MAX;
    return offset < vector(array)->size ? vector(array)->elements + offset : 0;
  }
}

Array species	[ ^Array ]

Object isArray	[ ^false ]
Array  isArray	[ ^true ]

Array new: anInteger
[
    { if (bn_isInteger(v_anInteger) && bn_integerValue(v_anInteger) >= 0) return bn_vector((size_t)bn_integerValue(v_anInteger), 0); }.
    ^self primitiveFailed
]

Array size	{ return bn_integer((int64_t)vector(v_self)->size); }

Array at: anInteger
[
    { oop *element= place(v_self, v_anInteger);
      if (element) return *element; }.
    ^self errorNoSuchElement
]

Array at: anInteger put: anObject
[
    { oop *element= place(v_self, v_anInteger);
      if (element) return *element= v_anObject; }.
    ^self errorNoSuchElement
]

Array replaceFrom: first to: last with: elements startingAt: offset
[
    { if (bn_isKindOf(v_elements, t_Array) && place(v_self, v_first) && place(v_self, v_last) && place(v_elements, v_offset))
	{
	  int64_t count= bn_integerValue(v_last) - bn_integerValue(v_first) + 1;
	  oop *source= place(v_elements, v_offset);
	  if (count > 0 && count <= vector(v_elements)->elements + vector(v_elements)->size - source)
	    {
	      memmove(place(v_self, v_first), source, (size_t)count * sizeof(oop));
	      return v_self;
	    }
	}
    }.
    ^super replaceFrom: first to: last with: elements startingAt: offset
]

Array printOn: aStream
[
    aStream nextPutAll: '#('.
    self do: [:element | element printOn: aStream] separatedBy: [aStream space].
    aStream nextPut: $)
]

Collection asArray	[ ^self as: Array ]
