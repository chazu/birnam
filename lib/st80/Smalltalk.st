" Smalltalk.st -- clearinghouse for system-wide information

  Copyright (c) 2005, 2006 Ian Piumarta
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

{ include <errno.h> }
{ include <stdio.h> }
{ include <stdlib.h> }
{ include <string.h> }

"The program and its environment.  There is one of these objects: the prototype."

Smalltalk : Object ()

Smalltalk quit			{ exit(0); }
Smalltalk quit: status		{ exit(bn_isInteger(v_status) ? (int)bn_integerValue(v_status) : 1); }

Smalltalk abort
{
  fflush(stdout);
  fprintf(stderr, "\nSmalltalk abort\n");
  bn_printFrames();
  abort();
}

Smalltalk osError		{ return bn_integer(errno); }
Smalltalk osErrorString		[ ^self osErrorString: self osError ]

Smalltalk osErrorString: errorNumber
[
    { if (bn_isInteger(v_errorNumber))
	{
	  const char *message= strerror((int)bn_integerValue(v_errorNumber));
	  return bn_text(message, strlen(message));
	}
    }.
    ^self primitiveFailed
]

Smalltalk osWarning: message	[ (message, ': ', self osErrorString) putln ]
Smalltalk osError: message	[ self osWarning: message; quit: 1 ]

Smalltalk directoryDelimiter	[ ^$/ ]

"The first element of the argument vector is the name of the module that the program runs."

Smalltalk argumentVector	[ ^_arguments ]
Smalltalk argumentCount		[ ^self argumentVector size ]
Smalltalk argumentAt: index	[ ^(index between: 1 and: self argumentCount) ifTrue: [self argumentVector at: index] ]
Smalltalk arguments		[ ^self argumentVector copyFrom: 2 to: self argumentCount ]
