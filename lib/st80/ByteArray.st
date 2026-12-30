" ByteArray.st -- arrayed collections of bytes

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

"A ByteArray, a String and a Symbol have the same payload: a size, and the address of the bytes."

{
  static struct bn_selector *asBytes(oop object)	{ return (struct bn_selector *)object; }

  /* the place of an element of SIZE bytes, or 0.  The first index is 1 */

  static unsigned char *place(oop array, oop index, size_t size)
  {
    uint64_t offset= bn_isInteger(index) ? (uint64_t)bn_integerValue(index) - 1 : UINT64_MAX;
    return offset < asBytes(array)->size / size ? (unsigned char *)asBytes(array)->elements + offset * size : 0;
  }
}

ByteArray species	[ ^ByteArray ]

Object    isByteArray	[ ^false ]
ByteArray isByteArray	[ ^true ]

ByteArray new: anInteger
[
    { if (bn_isInteger(v_anInteger) && bn_integerValue(v_anInteger) >= 0) return bn_byteArray(0, (size_t)bn_integerValue(v_anInteger)); }.
    ^self primitiveFailed
]

ByteArray size		{ return bn_integer((int64_t)asBytes(v_self)->size); }

ByteArray byteAt: anInteger
[
    { unsigned char *byte= place(v_self, v_anInteger, 1);
      if (byte) return bn_integer(*byte); }.
    ^self errorNoSuchElement
]

ByteArray byteAt: anInteger put: aByte
[
    { unsigned char *byte= place(v_self, v_anInteger, 1);
      if (byte && bn_isInteger(v_aByte) && bn_integerValue(v_aByte) >= -128 && bn_integerValue(v_aByte) < 256)
	{
	  *byte= (unsigned char)bn_integerValue(v_aByte);
	  return v_aByte;
	}
    }.
    ^(anInteger between: 1 and: self size) ifTrue: [self errorImproperStore] ifFalse: [self errorNoSuchElement]
]

ByteArray at: anInteger			[ ^self byteAt: anInteger ]
ByteArray at: anInteger put: aByte	[ ^self byteAt: anInteger put: aByte ]

"A word has 32 bits, in the byte order of the machine.  The index counts words."

ByteArray wordAt: anInteger
[
    { uint32_t word;
      unsigned char *place4= place(v_self, v_anInteger, 4);
      if (place4) { memcpy(&word, place4, 4);  return bn_integer(word); } }.
    ^self errorNoSuchElement
]

ByteArray wordAt: anInteger put: aWord
[
    { unsigned char *place4= place(v_self, v_anInteger, 4);
      if (place4 && bn_isInteger(v_aWord) && bn_integerValue(v_aWord) >= INT32_MIN && bn_integerValue(v_aWord) <= UINT32_MAX)
	{
	  uint32_t word= (uint32_t)bn_integerValue(v_aWord);
	  memcpy(place4, &word, 4);
	  return v_aWord;
	}
    }.
    ^(anInteger between: 1 and: self size // 4) ifTrue: [self errorImproperStore] ifFalse: [self errorNoSuchElement]
]

ByteArray replaceFrom: first to: last with: bytes startingAt: offset
[
    self isString == bytes isString ifFalse: [^super replaceFrom: first to: last with: bytes startingAt: offset].
    { if (bn_isBytes(v_bytes) && place(v_self, v_first, 1) && place(v_self, v_last, 1) && place(v_bytes, v_offset, 1))
	{
	  int64_t count= bn_integerValue(v_last) - bn_integerValue(v_first) + 1;
	  if (count > 0 && (uint64_t)count <= asBytes(v_bytes)->size - (uint64_t)(bn_integerValue(v_offset) - 1))
	    {
	      memmove(place(v_self, v_first, 1), place(v_bytes, v_offset, 1), (size_t)count);
	      return v_self;
	    }
	}
    }.
    ^super replaceFrom: first to: last with: bytes startingAt: offset
]

ByteArray hash
{
  uint32_t hash= 2166136261u;
  for (size_t i= 0;  i < asBytes(v_self)->size;  ++i) hash= (hash ^ (unsigned char)asBytes(v_self)->elements[i]) * 16777619u;
  return bn_integer((hash ^ hash >> 24) & 0x00FFFFFF);
}

ByteArray printOn: aStream
[
    aStream nextPutAll: '#['.
    self do: [:element | element printOn: aStream] separatedBy: [aStream space].
    aStream nextPut: $]
]
