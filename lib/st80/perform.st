" perform.st -- explicit message sends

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

{ import: Symbol }

"A Symbol is a selector, so these are ordinary sends."

{
  static oop notSelector(oop object)	{ return bn_fail("wrongType", "perform: expects a Symbol", bn_nil, object); }

  static int isSelector(oop object)
  {
    static oop vtable= 0;
    if (!vtable) vtable= bn_vtable(bn_intern(""));
    return bn_isKindOf(object, vtable);
  }

  #define SEND(N, ARGUMENTS...)	return isSelector(v_aSymbol) ? bn.send##N(v_aSymbol, v_self, ##ARGUMENTS) : notSelector(v_aSymbol)
}

Object perform: aSymbol						{ SEND(0); }
Object perform: aSymbol with: a					{ SEND(1, v_a); }
Object perform: aSymbol with: a with: b				{ SEND(2, v_a, v_b); }
Object perform: aSymbol with: a with: b with: c			{ SEND(3, v_a, v_b, v_c); }
Object perform: aSymbol with: a with: b with: c with: d		{ SEND(4, v_a, v_b, v_c, v_d); }
Object perform: aSymbol with: a with: b with: c with: d with: e	{ SEND(5, v_a, v_b, v_c, v_d, v_e); }

Object perform: aSymbol withArguments: arguments
{
  if (!isSelector(v_aSymbol)) return notSelector(v_aSymbol);
  return bn_apply(bn.bind(v_aSymbol, v_self), v_self, v_arguments);
}

"To start the lookup in another type:"

Object in: aType perform: aSymbol withArguments: arguments
{
  if (!isSelector(v_aSymbol)) return notSelector(v_aSymbol);
  return bn_apply(bn.bindIn(v_aSymbol, bn_vtable(v_aType), v_self), v_self, v_arguments);
}

Object in: aType perform: aSymbol		[ ^self in: aType perform: aSymbol withArguments: #() ]
Object in: aType perform: aSymbol with: a	[ ^self in: aType perform: aSymbol withArguments: (Array with: a) ]

Object respondsTo: aSymbol			[ ^(self _vtable lookup: aSymbol for: self) notNil ]
