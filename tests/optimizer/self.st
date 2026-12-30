{ import: Compiler }

"The files before this one replaced the methods of the compiler by methods that the running compiler
 made.  Now the result compiles some files to C.  make compares the C with that of compiler/bnc."

[
    #('lib/st80/Object' 'lib/st80/OrderedCollection' 'compiler/idc/Parser' 'compiler/idc/SendNode'
      'compiler/idc/CCodeGenerator' 'compiler/jolt/JoltInstruction' 'compiler/live/FlatTranslator')
	do: [:name |
	    | program |
	    program := (Compiler withSearchPaths: #('lib/st80' 'compiler/idc' 'compiler/jolt' 'compiler/live')) compile: name, '.st'.
	    program writeToFileNamed: 'build/optimizer/', name baseName, '.c'].
]
