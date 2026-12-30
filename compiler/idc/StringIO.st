" StringIO.st -- bogus input/output support 		-*- Smalltalk -*-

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

{ import: String }
{ import: Smalltalk }
{ import: tokenization }

{ include <errno.h> }
{ include <fcntl.h> }
{ include <limits.h> }
{ include <stdio.h> }
{ include <stdlib.h> }
{ include <string.h> }
{ include <sys/stat.h> }
{ include <unistd.h> }

"Input and output methods for String.  A receiver is a path name or the contents of a file."

{ static struct bn_selector *text(oop object)	{ return (struct bn_selector *)object; } }

String directoryName	"the part before the last /"
[
    | last |
    last := self lastIndexOf: $/.
    ^last = 1 ifTrue: ['/'] ifFalse: [self copyFrom: 1 to: last - 1]
]

String baseName		"the part after the last /"
[
    ^self copyFrom: (self lastIndexOf: $/) + 1
]

String normalizedPath
[
    "Answer an equal path name that has no '.' and as few '..' as possible."
    | parts |
    parts := OrderedCollection new.
    (self tokenized: '/') do: [:part |
	part = '.' ifFalse:
	   [(part = '..' and: [parts notEmpty and: [parts last ~= '..']])
		ifTrue:  [parts removeLast]
		ifFalse: [parts add: part]]].
    parts isEmpty ifTrue: [^(self beginsWith: '/') ifTrue: ['/'] ifFalse: ['.']].
    parts := ((parts as: Array) delimited: '/') flattened.
    ^(self beginsWith: '/') ifTrue: ['/', parts] ifFalse: [parts]
]

String realPath
[
    "Answer the absolute path name of an existing file, without symbolic links."
    { char buffer[PATH_MAX];
      if (realpath(text(v_self)->elements, buffer)) return bn_text(buffer, strlen(buffer)); }.
    ^self fileError
]

String isFile
{
    struct stat status;
    return bn_boolean(!stat(text(v_self)->elements, &status) && S_ISREG(status.st_mode));
}

String fileError	[ ^self error: self, ': ', Smalltalk osErrorString ]

String fileContents
[
    "Answer the contents of the file named by the receiver."
    {
	struct stat status;
	int fd= open(text(v_self)->elements, O_RDONLY);
	if (fd >= 0 && !fstat(fd, &status))
	  {
	    size_t size= (size_t)status.st_size, position= 0;
	    oop contents= bn_text(0, size);
	    while (position < size)
	      {
		ssize_t count= read(fd, text(contents)->elements + position, size - position);
		if (count < 1) break;
		position += (size_t)count;
	      }
	    close(fd);
	    if (position == size) return contents;
	  }
    }.
    ^self fileError
]

String writeToFileNamed: path
[
    "Write the receiver into the file."
    path isString ifFalse: [^path error: 'writeToFileNamed: expects a String'].
    {
	int fd= open(text(v_path)->elements, O_WRONLY | O_CREAT | O_TRUNC, 0666);
	if (fd >= 0)
	  {
	    size_t size= text(v_self)->size, position= 0;
	    while (position < size)
	      {
		ssize_t count= write(fd, text(v_self)->elements + position, size - position);
		if (count < 1) break;
		position += (size_t)count;
	      }
	    if (!close(fd) && position == size) return v_self;
	  }
    }.
    ^path fileError
]

String putError		"write the receiver and an end of line to the standard error output"
{
    fflush(stdout);
    fprintf(stderr, "%s\n", text(v_self)->elements);
}
