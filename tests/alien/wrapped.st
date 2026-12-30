{ import: Wrapped }

"Wrapped.st comes from tests/alien/library.h."

[
    (Array with: Wrapped GREEN with: Wrapped LAST) println.
    (Array with: Wrapped LIBRARY_VERSION with: Wrapped LIBRARY_NUMBER with: Wrapped LIBRARY_MASK with: Wrapped LIBRARY_SMALL
	   with: Wrapped LIBRARY_FLOAT) println.
    Wrapped LIBRARY_NEXT println.
    (Wrapped sum: 3 : 1 : 2 : 3) println.
    (Wrapped add: (Wrapped point new x: 1; yourself) : (Wrapped point new y: 2; yourself)) y println.
    (Wrapped typeNamed: 'struct item') size println.
    (Wrapped typeNamed: 'struct packed') size println.
    (Wrapped typeNamed: 'struct opened') size println.
    ((Wrapped make_item: 'an item' : nil) name) println.
    Wrapped hidden isError println.
]
