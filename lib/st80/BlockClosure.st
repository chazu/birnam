" BlockClosure.st -- support for closures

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

{ import: Object }

"A block is a _closure that holds its variables and the place where ^ returns to.  The kernel has
 the methods value to value:value:value:value: and valueWithArguments:."

BlockClosure clone	[]
BlockClosure arity	{ return bn_integer(((struct bn_closure *)v_self)->arity); }

BlockClosure value: a value: b value: c value: d value: e
{
  return bn_call5(v_self, v_self, v_a, v_b, v_c, v_d, v_e);
}

"---- loops ----"

BlockClosure whileTrue			[ [self value] whileTrue ]
BlockClosure whileTrue: aBlock		[ [self value] whileTrue: [aBlock value] ]
BlockClosure whileFalse			[ [self value] whileFalse ]
BlockClosure whileFalse: aBlock		[ [self value] whileFalse: [aBlock value] ]
BlockClosure repeat			[ [true] whileTrue: [self value] ]

"---- errors ----"

"If the receiver fails, handler gets the _error while the calls that led to it are still active.
 Its answer is the value of the operation that failed.  If it answers the _error, the next handler
 gets it.  A handler can be a block with one parameter, or any object that understands handle:."

BlockClosure handle: anError		[ ^self value: anError ]

"aBlock runs after the receiver, also if a block in it returns from a method with ^.  It does not run
 if the program ends before that, or if the receiver is in a process that never continues."

BlockClosure ensure: aBlock
{
  struct bn_home home;
  oop answer= 0, last= 0;
  bn_openStop(&home);
  if (_setjmp(home.jump))
    {
      last= bn_call0(v_aBlock, v_aBlock);
      return bn_isError(last) ? last : bn_return(home.target, home.targetSerial, home.result);
    }
  answer= bn_call0(v_self, v_self);
  bn_closeHome(&home);
  last= bn_call0(v_aBlock, v_aBlock);
  return bn_isError(last) ? last : answer;
}

BlockClosure onError: handler
{
  struct bn_handler entry;
  oop answer= 0;
  bn_pushHandler(&entry, v_handler);
  answer= bn_call0(v_self, v_self);
  bn_popHandler(&entry);
  return answer;
}
