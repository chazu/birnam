{ import: Zlib }

"zlib from birnam.  Zlib.st comes from zlib.h.  These methods are what a person adds to it."

Zlib check: code		[ code < 0 ifTrue: [^self error: 'zlib: ', (self zError: code)].  ^code ]

Zlib bytes: count		[ ^(self typeNamed: 'unsigned char') new: count ]

"Compress a String or a ByteArray with one call."

Zlib pack: aString
[
    | size buffer |
    size := (self typeNamed: 'unsigned long') new.
    size value: (self compressBound: aString size).
    buffer := self bytes: size value.
    self check: (self compress2: buffer : size : aString : aString size : self Z_BEST_COMPRESSION).
    ^buffer asByteArray: size value
]

"Decompress with a stream and a small buffer, because the size of the result is not known."

Zlib unpack: aByteArray
[
    | stream buffer parts code |
    stream := self z_stream new.
    buffer := self bytes: 64.
    parts := (String new: 100) writeStream.
    self check: (self inflateInit_: stream : self ZLIB_VERSION : self z_stream size).
    stream next_in: aByteArray; avail_in: aByteArray size.
    code := self Z_OK.
    [code = self Z_STREAM_END]
	whileFalse:
	   [stream next_out: buffer; avail_out: 64.
	    code := self check: (self inflate: stream : self Z_NO_FLUSH).
	    parts nextPutAll: (buffer asString: 64 - stream avail_out)].
    self check: (self inflateEnd: stream).
    ^parts contents
]

[
    | text packed |
    ((Zlib crc32: 0 : '123456789' : 9) printStringRadix: 16) putln.
    (Zlib adler32: 1 : 'Wikipedia' : 9) println.
    (Zlib zlibVersion first = Zlib ZLIB_VERSION first) println.
    text := ''.
    1 to: 200 do: [:i | text := text, 'line ', i printString, ' of the text\n'].
    packed := Zlib pack: text.
    (packed size < (text size // 4)) println.
    ((Zlib unpack: packed) = text) println.
    packed at: 1 put: 0.
    (Zlib unpack: packed) message asString println.
]
