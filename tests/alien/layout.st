{ import: Alien }
{ import: StringIO }

"Write a C program with an assertion for the place of each field in the structures of some system
 headers.  The C compiler then checks the rules in compiler/alien."

Headers := [ #('stdio.h' 'stdlib.h' 'string.h' 'math.h' 'time.h' 'errno.h' 'signal.h' 'pthread.h' 'unistd.h' 'fcntl.h' 'dirent.h'
	       'termios.h' 'netdb.h' 'pwd.h' 'dlfcn.h' 'locale.h' 'poll.h' 'sys/stat.h' 'sys/socket.h' 'sys/time.h' 'sys/resource.h'
	       'sys/mman.h' 'sys/un.h' 'sys/uio.h' 'sys/statvfs.h' 'netinet/in.h' 'netinet/tcp.h' 'netinet/ip.h' 'arpa/inet.h') ]

Layout : Object ( header text count )

Layout write
[
    header := CHeader names: Headers options: '-D_GNU_SOURCE'.
    count := 0.
    text := (String new: 1000) writeStream.
    text nextPutAll: '#include <stddef.h>\n'.
    Headers do: [:name | text nextPutAll: '#include <', name, '>\n'].
    header parser tags do: [:type |
	(type isStructure and: [type isComplete]) ifTrue: [self check: type]].
    text contents writeToFileNamed: 'build/alien/layout.c'.
    (count > 40) println.
    header parser skipped do: [:each | each println].
    (count printString, ' structures, ', header parser functions size printString, ' functions') putError.
]

Layout check: type
[
    count := count + 1.
    text nextPutAll: '_Static_assert(sizeof('; nextPutAll: type name; nextPutAll: ') == '; print: type size;
	nextPutAll: ' && _Alignof('; nextPutAll: type name; nextPutAll: ') == '; print: type alignment; nextPutAll: ', "'; nextPutAll: type name; nextPutAll: '");\n'.
    type fieldsFrom: 0 do: [:field :offset |
	field width isNil
	    ifTrue:
	       [text nextPutAll: '_Static_assert(offsetof('; nextPutAll: type name; nextPutAll: ', '; nextPutAll: field name;
		nextPutAll: ') == '; print: offset; nextPutAll: ', "'; nextPutAll: type name; space; nextPutAll: field name; nextPutAll: '");\n']]
]

[ Layout new write ]
