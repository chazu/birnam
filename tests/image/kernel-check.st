{ import: changed }

[ P x println.  P triple println.  P third println ]

[ | before |
  before := nil searches.
  (before > 0) println.
  P _vtable methodAt: #y put: (P _vtable lookup: #x for: P).
  P y println.
  (nil searches > before) println ]

"A change after the load"

{ (define kernel.triple (lambda (n) (* 30 n))) }
[ P triple println ]
