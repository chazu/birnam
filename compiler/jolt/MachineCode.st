" MachineCode.st -- the bytes of machine code
  Copyright (c) 2006, 2007 Ian Piumarta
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

{ import: Object }
{ import: SmallInteger }

{ include <string.h> }

"I collect the bytes of machine code.  Positions start at 0.  The code can run anywhere in memory,
 because all distances in it are relative.  install copies it to memory that the processor can
 execute."

{
  static unsigned char *bytes(oop text)		{ return (unsigned char *)((struct bn_selector *)text)->elements; }
  static size_t capacity(oop text)		{ return ((struct bn_selector *)text)->size; }
}

MachineCode : Object ( buffer size )

MachineCode initialize
[
    super initialize.
    buffer := ByteArray new: 256.
    size := 0.
]

MachineCode size		[ ^size ]

"One byte, or a number of bytes with the low byte first.  Only the low bits of the integer are used."

MachineCode byte: anInteger	[ self bytes: 1 of: anInteger ]
MachineCode word: anInteger	[ self bytes: 4 of: anInteger ]

MachineCode bytes: count of: anInteger
[
    size + count > buffer size ifTrue: [buffer := (ByteArray new: buffer size * 2) replaceFrom: 1 to: size with: buffer startingAt: 1].
    self bytes: count at: size put: anInteger.
    size := size + count.
]

MachineCode bytes: count at: position put: anInteger	[ self store: count bytesOf: anInteger into: buffer at: position ]
MachineCode wordAt: position				[ ^buffer wordAt: position // 4 + 1 ]

MachineCode store: count bytesOf: anInteger into: aByteArray at: position
{
  if (!bn_isInteger(v_anInteger)) return bn_fail("wrongType", "machine code consists of integers", bn_nil, v_anInteger);
  uint64_t value= (uint64_t)bn_integerValue(v_anInteger), n= (uint64_t)bn_integerValue(v_count);
  size_t start= (size_t)bn_integerValue(v_position);
  if (n > 8 || start + n > capacity(v_aByteArray)) return bn_fail("noElement", "this position is outside of the code", bn_nil, v_self);
  for (;  n--;  value >>= 8) bytes(v_aByteArray)[start++]= (unsigned char)value;
}

"Answer the address."

MachineCode install			[ ^self install: buffer size: size ]

MachineCode install: aByteArray size: count
{
  size_t size= (size_t)bn_integerValue(v_count);
  void *code= bn_codeAllocate(size);
  bn_codeWrite(code, bytes(v_aByteArray), size);
  return bn_integer((int64_t)(intptr_t)code);
}

MachineCode free: address		{ bn_codeFree((void *)(intptr_t)bn_integerValue(v_address)); }

MachineCode contents			[ ^(ByteArray new: size) replaceFrom: 1 to: size with: buffer startingAt: 1 ]
