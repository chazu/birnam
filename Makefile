# make help lists the targets.  It prints the lines in this file that start with two number signs:
# "## TARGET: text" stands directly above the rule of the target, and "##@ text" is a heading.

OS	= $(shell uname -s)
CFLAGS	= -std=gnu11 -O1 -g -Wall -Ikernel
SHARED	= $(if $(filter Darwin,$(OS)),-bundle -undefined dynamic_lookup,-shared -fPIC)
PYTHON	= python3
PATHS	= -I lib/st80 -I compiler/idc -I compiler/jolt -I compiler/live -I compiler/alien -I compiler/image -I kernel/live
BNC	= PYTHONDONTWRITEBYTECODE=1 PYTHONPATH=compiler $(PYTHON) -m bnc $(PATHS)
BIRNAM	= build/kernel/birnam
IDC	= BIRNAM_PATH=build/lib $(BIRNAM) compile $(PATHS)
SOURCES	= $(wildcard lib/st80/*.st compiler/idc/*.st compiler/jolt/*.st compiler/live/*.st compiler/alien/*.st compiler/image/*.st)
LIBS	= $(patsubst %.st,build/lib/%.so,$(notdir $(SOURCES)))
TESTS	= $(patsubst tests/%.st,%,$(wildcard tests/*.st))
COMPARE	= $(SOURCES) $(wildcard tests/*.st tests/compare/*.st)
LIVE	= BIRNAM_PATH=build/lib $(BIRNAM) live $(PATHS)
# the parts of the compiler without C code
PURE	= $(patsubst %,compiler/idc/%.st,ParseNode Variable Scope Encoder VariableNode LiteralNode BlockNode SendNode \
		DeclarationNode CCodeGenerator ScannerPosition ScannerContext Scanner Parser) \
	  $(patsubst %,compiler/jolt/%.st,JoltResource JoltInstruction JoltGrammar JoltCodeGenerator JoltARM64 JoltX86_64 \
		JoltReader JoltCompiler)
SELF	= Object OrderedCollection Parser SendNode CCodeGenerator JoltInstruction FlatTranslator
# the tests that change to the interpreter, and at how many operations
LEAVE	= language errors stop library numbers
LAST	= 20
# the tests that run beside another process
PAUSE	= $(LEAVE) guesses generators
# the programs that work as an image: jolt keeps an address of machine code
IMAGES	= $(filter-out jolt,$(TESTS))
# groups of random programs for the optimizer
RANDOM	= 1 2 3 4
REJECT	= $(patsubst tests/reject/%.st,%,$(wildcard tests/reject/*.st))

##@ Build

## all: the kernel, the library and the birnam command, in build/ (the default)
all : $(LIBS) kernel

## kernel: only the kernel
kernel :
	$(MAKE) -C kernel all

## clean: remove build/
clean :
	rm -rf build

## help: this list
help :
	@echo "usage: make [-j4] [TARGET]"
	@awk '/^##@ / { printf "\n%s\n", substr($$0, 5) } \
	  /^## / { line= substr($$0, 4);  at= index(line, ": ");  printf "  %-22s %s\n", substr(line, 1, at - 1), substr(line, at + 2) }' $(firstword $(MAKEFILE_LIST))
	@echo; echo "NAME is one of: $(TESTS)"

##@ Use

## live: the prompt
live : all
	@$(LIVE)

## run FILE=x.st: compile a program to C, and run it
run : all
	@mkdir -p build/run
	@$(BNC) $(FILE) -o build/run/$(basename $(notdir $(FILE))).c
	@$(CC) $(CFLAGS) $(SHARED) build/run/$(basename $(notdir $(FILE))).c -lm -o build/run/$(basename $(notdir $(FILE))).so
	@BIRNAM_PATH=build/lib:build/run $(BIRNAM) $(basename $(notdir $(FILE)))

## bench: times of some small programs
bench : all
	@echo "normal";  $(LIVE) bench/bench.st
	@echo "machine code at once";  $(LIVE) -m 0 bench/bench.st
	@echo "interpreter";  $(LIVE) -n bench/bench.st

##@ Tests

## test: all tests except test-races
test : test-compilers test-live test-optimizer test-images test-live-kernel

## test-compilers: the kernel, compiled programs, and both compilers against each other
test-compilers : test-kernel $(TESTS:%=test-%) $(REJECT:%=reject-%) $(COMPARE:%=compare-%)

## test-live: the live compiler, the interpreter, the prompt and C libraries
test-live : $(TESTS:%=live-%) live-prompt live-jolt-code live-definitions live-free live-self interpret-jolt-code $(TESTS:%=interpret-%) $(TESTS:%=hot-%) \
	$(LEAVE:%=leave-%) $(PAUSE:%=pause-%) alien-random alien-layout alien-wrap alien-zlib

## test-optimizer: the optimizer, also with random programs
test-optimizer : $(TESTS:%=optimize-%) optimize-guesses $(RANDOM:%=optimize-random-%) optimize-self

## test-images: images
test-images : $(IMAGES:%=image-%) image-objects image-self

## test-live-kernel: the same programs on the kernel in birnam
test-live-kernel : $(TESTS:%=kernel-%) kernel-changes kernel-image kernel-random kernel-self

# The machine code of the live compiler and the libraries do not tell the sanitizer what they do.

## test-races: several threads, with the thread sanitizer of the C compiler
test-races : all build/tests/threads.so
	$(MAKE) -C kernel all SAN=thread
	@for mode in threads "live $(PATHS) -n tests/threads.st" "live $(PATHS) -m 20 tests/threads.st"; do \
	  TSAN_OPTIONS=report_mutex_bugs=0 BIRNAM_PATH=build/lib:build/tests build/kernel-thread/birnam $$mode > build/races.out 2>&1 \
	    || { grep -A12 "^WARNING" build/races.out | head -40; exit 1; }; echo "no races: $$mode"; done

## test-kernel: the C kernel
test-kernel : kernel
	$(MAKE) -C kernel test

##@ One test

.SECONDARY :

build/lib/%.c : lib/st80/%.st $(wildcard compiler/bnc/*.py) $(SOURCES)
	@mkdir -p $(@D)
	$(BNC) $< -o $@

build/lib/%.c : compiler/idc/%.st $(wildcard compiler/bnc/*.py) $(SOURCES)
	@mkdir -p $(@D)
	$(BNC) $< -o $@

build/lib/%.c : compiler/jolt/%.st $(wildcard compiler/bnc/*.py) $(SOURCES)
	@mkdir -p $(@D)
	$(BNC) $< -o $@

build/lib/%.c : compiler/live/%.st $(wildcard compiler/bnc/*.py) $(SOURCES)
	@mkdir -p $(@D)
	$(BNC) $< -o $@

build/lib/%.c : compiler/alien/%.st $(wildcard compiler/bnc/*.py) $(SOURCES)
	@mkdir -p $(@D)
	$(BNC) $< -o $@

build/lib/%.c : compiler/image/%.st $(wildcard compiler/bnc/*.py) $(SOURCES)
	@mkdir -p $(@D)
	$(BNC) $< -o $@

build/tests/%.c : tests/%.st $(wildcard compiler/bnc/*.py) $(SOURCES)
	@mkdir -p $(@D)
	$(BNC) $< -o $@

build/%.so : build/%.c kernel/bn.h
	$(CC) $(CFLAGS) $(SHARED) $< -lm -o $@

# The expected output is in tests/NAME.out, with the exit status at the end.

## test-NAME: tests/NAME.st, compiled to C
$(TESTS:%=test-%) : test-% : build/tests/%.so all
	@BIRNAM_PATH=build/lib:build/tests $(BIRNAM) $* > build/tests/$*.out 2>&1; echo "exit $$?" >> build/tests/$*.out
	@diff tests/$*.out build/tests/$*.out && echo "ok: $*"

# Both compilers must reject these, with the message in tests/reject/NAME.out.

## reject-X: both compilers reject tests/reject/X.st
$(REJECT:%=reject-%) : reject-% : all
	@mkdir -p build/tests
	@if $(BNC) tests/reject/$*.st > /dev/null 2> build/tests/$*.err; then echo "FAIL: $* compiled"; exit 1; fi
	@if $(IDC) tests/reject/$*.st > /dev/null 2> build/tests/$*.idc; then echo "FAIL: $* compiled"; exit 1; fi
	@diff tests/reject/$*.out build/tests/$*.err && diff tests/reject/$*.out build/tests/$*.idc && echo "rejected: $*"

# compiler/idc must write the same C as compiler/bnc, also for its own source.  The build has the
# output of bnc for most files.

bncOutput = $(if $(filter tests/compare/%,$1),build/compare/$1.bnc.c,$(if $(filter tests/%,$1),build/$(1:.st=.c),build/lib/$(notdir $(1:.st=.c))))

build/compare/tests/compare/%.bnc.c : tests/compare/% $(wildcard compiler/bnc/*.py) $(SOURCES)
	@mkdir -p $(@D)
	@$(BNC) $< -o $@ 2> $@.err

## compare-FILE: both compilers write the same C for a source file, for example compare-tests/errors.st
define COMPARISON
compare-$1 : $(call bncOutput,$1) all
	@mkdir -p build/compare/$(dir $1)
	@$$(IDC) -o build/compare/$1.idc.c $1 2> build/compare/$1.err
	@cmp $$< build/compare/$1.idc.c && echo "same: $1"
endef
$(foreach each,$(COMPARE),$(eval $(call COMPARISON,$(each))))

# The live compiler must give the same results as the C compiler.  The output is in tests/live if
# the text of an error at the end is different.  Here each function has machine code at once.

## live-NAME: machine code at once
$(TESTS:%=live-%) : live-% : all
	@mkdir -p build/live
	@$(LIVE) -m 0 tests/$*.st > build/live/$*.out 2>&1; echo "exit $$?" >> build/live/$*.out
	@diff $(or $(wildcard tests/live/$*.out),tests/$*.out) build/live/$*.out && echo "live: $*"

# Each function gets machine code after its first call, and each loop after its first round.

## hot-NAME: machine code after one call
$(TESTS:%=hot-%) : hot-% : all
	@mkdir -p build/live
	@$(LIVE) -e -m 1 tests/$*.st > build/live/$*.hot 2>&1; echo "exit $$?" >> build/live/$*.hot
	@diff $(or $(wildcard tests/live/$*.out),tests/$*.out) build/live/$*.hot && echo "live: $* changes to machine code"

# The interpreter knows something about the functions before the optimizer makes code for them.

## optimize-NAME: the optimizer after 2, 3, 7 and 30 calls
$(TESTS:%=optimize-%) : optimize-% : all
	@mkdir -p build/optimizer
	@for calls in 2 3 7 30; do $(LIVE) -e -m $$calls tests/$*.st > build/optimizer/$*.out 2>&1; echo "exit $$?" >> build/optimizer/$*.out; \
	  diff $(or $(wildcard tests/live/$*.out),tests/$*.out) build/optimizer/$*.out || exit 1; done; echo "optimized: $*"

# The processes change at each send and at each end of a loop, while another process works.

$(PAUSE:%=pause-%) : pause-% : all
	@mkdir -p build/live
	@for mode in -n "-m 2" "-m 20"; do \
	  $(LIVE) -e $$mode tests/live/pause.st $(or $(wildcard tests/$*.st tests/live/$*.st),tests/optimizer/$*.st) > build/live/$*.pause 2>&1; echo "exit $$?" >> build/live/$*.pause; \
	  diff $(or $(wildcard tests/live/$*.out),$(wildcard tests/$*.out),tests/optimizer/$*.out) build/live/$*.pause || exit 1; done; echo "live: $* while the processes change"

# Guesses that become wrong, random programs, and the compiler.

optimize-guesses : all
	@mkdir -p build/optimizer
	@for mode in -n "-m 0" "-m 1" "-m 2" "-m 5" "-m 20" "-m 1000"; do \
	  $(LIVE) -e $$mode tests/optimizer/guesses.st > build/optimizer/guesses.out 2>&1; echo "exit $$?" >> build/optimizer/guesses.out; \
	  diff tests/optimizer/guesses.out build/optimizer/guesses.out || exit 1; done; echo "optimized: wrong guesses"

$(RANDOM:%=optimize-random-%) : optimize-random-% : all
	@mkdir -p build/optimizer
	@PYTHONDONTWRITEBYTECODE=1 BIRNAM_PATH=build/lib $(PYTHON) tests/optimizer/compare.py $*1 $*9 $(BIRNAM) live $(PATHS) && echo "optimized: random programs $*1 to $*9"

optimize-self : all
	@mkdir -p build/optimizer
	@$(LIVE) -e -m 400 $(PURE) $(PURE) tests/optimizer/self.st
	@for each in $(SELF); do cmp build/optimizer/$$each.c build/lib/$$each.c || exit 1; done; echo "optimized: the compiler"

# The interpreter runs all methods, or it continues methods that began in machine code.

## interpret-NAME: only the interpreter
$(TESTS:%=interpret-%) : interpret-% : all
	@mkdir -p build/live
	@$(LIVE) -n tests/$*.st > build/live/$*.int 2>&1; echo "exit $$?" >> build/live/$*.int
	@diff $(or $(wildcard tests/live/$*.out),tests/$*.out) build/live/$*.int && echo "interpreted: $*"

$(LEAVE:%=leave-%) : leave-% : all
	@mkdir -p build/live
	@tests/live/leave.sh "$(LIVE)" $(or $(wildcard tests/live/$*.out),tests/$*.out) tests/$*.st $* $(LAST)

## live-prompt: the prompt, with the input tests/live/prompt.in
live-prompt : all
	@mkdir -p build/live
	@$(LIVE) -m 0 -I tests/live < tests/live/prompt.in > build/live/prompt.out 2>&1; echo "exit $$?" >> build/live/prompt.out
	@diff tests/live/prompt.out build/live/prompt.out && echo "live: prompt"

live-jolt-code : all
	@mkdir -p build/live
	@$(LIVE) -m 0 tests/live/jolt-code.st > build/live/jolt-code.out 2>&1; echo "exit $$?" >> build/live/jolt-code.out
	@diff tests/live/jolt-code.out build/live/jolt-code.out && echo "live: Jolt code in methods"

live-definitions : all
	@mkdir -p build/live
	@for mode in -n "-m 0"; do \
	  $(LIVE) $$mode tests/live/definitions.st > build/live/definitions.out 2>&1; echo "exit $$?" >> build/live/definitions.out; \
	  diff tests/live/definitions.out build/live/definitions.out || exit 1; done; echo "live: definitions for Jolt"

live-free : all
	@mkdir -p build/live
	@$(LIVE) -m 0 tests/live/free.st > build/live/free.out 2>&1; echo "exit $$?" >> build/live/free.out
	@diff tests/live/free.out build/live/free.out && echo "live: machine code that nothing uses goes away"

interpret-jolt-code : all
	@mkdir -p build/live
	@$(LIVE) -n tests/live/jolt-code.st > build/live/jolt-code.int 2>&1; echo "exit $$?" >> build/live/jolt-code.int
	@diff tests/live/jolt-code.out build/live/jolt-code.int && echo "interpreted: Jolt code in methods"

# birnam save writes a program to an image, and birnam runs it.  Then images of objects of all kinds:
# make.st writes one, and the others load it in new processes.

## image-NAME: an image of the program (not jolt)
$(IMAGES:%=image-%) : image-% : all
	@mkdir -p build/image
	@BIRNAM_PATH=build/lib $(BIRNAM) save $(PATHS) -o build/image/run_$* tests/$*.st
	@BIRNAM_PATH=build/lib:build/image $(BIRNAM) run_$* > build/image/run_$*.out 2>&1; echo "exit $$?" >> build/image/run_$*.out
	@diff $(or $(wildcard tests/image/run_$*.out),tests/$*.out) build/image/run_$*.out && echo "image: $*"

image-objects : all build/alien/library.so
	@mkdir -p build/image
	@for each in make check again shapes "own tests/image/update" errors; do \
	  BIRNAM_PATH=build/lib:build/image $(BIRNAM) live $(PATHS) tests/image/`echo $$each | sed 's/ /.st /'`.st 2>&1 || exit 1; done > build/image/objects.out
	@diff tests/image/objects.out build/image/objects.out && echo "image: objects of all kinds"

# The compiler compiles itself into the running system, and an image keeps the result.

image-self : live-self
	@$(LIVE) $(PURE) tests/image/self.st
	@mkdir -p build/live && rm -f $(SELF:%=build/live/%.c)
	@$(LIVE) build/image/compiler.so tests/live/self.st
	@for each in $(SELF); do cmp build/live/$$each.c build/lib/$$each.c || exit 1; done; echo "image: the compiler"

# C libraries: random function types, the structures of the system headers, a module from a header,
# and zlib if this computer has it.

build/alien/library.so : tests/alien/library.c tests/alien/library.h
	@mkdir -p $(@D)
	$(CC) $(CFLAGS) -shared -fPIC $< -o $@

test-clibrary live-clibrary interpret-clibrary hot-clibrary optimize-clibrary image-clibrary kernel-clibrary alien-wrap : build/alien/library.so

SEED	= 1

## alien-random SEED=1: calls of C functions with random types
alien-random : all
	@mkdir -p build/alien
	@PYTHONDONTWRITEBYTECODE=1 $(PYTHON) tests/alien/generate.py build/alien 80 $(SEED)
	@$(CC) -w -shared -fPIC build/alien/random.c -o build/alien/librandom.so
	@$(LIVE) build/alien/random.st && echo "alien: functions with random types"

alien-layout : all
	@mkdir -p build/alien
	@test "`$(LIVE) tests/alien/layout.st`" = true && $(CC) -D_GNU_SOURCE -fsyntax-only build/alien/layout.c && echo "alien: the structures of the system headers"

alien-wrap : all
	@mkdir -p build/alien
	@BIRNAM_PATH=build/lib $(BIRNAM) wrap -l build/alien/library -o build/alien/Wrapped.st -c -Itests/alien library.h
	@$(LIVE) -I build/alien tests/alien/wrapped.st > build/alien/wrapped.out && diff tests/alien/wrapped.out build/alien/wrapped.out && echo "alien: a module from a header"

## alien-zlib: a module for zlib
alien-zlib : all
	@mkdir -p build/alien
	@if echo '#include <zlib.h>' | $(CC) -E - > /dev/null 2>&1; then \
	  BIRNAM_PATH=build/lib $(BIRNAM) wrap -l libz -o build/alien/Zlib.st zlib.h zconf.h && \
	  $(LIVE) -I build/alien tests/alien/zlib.st > build/alien/zlib.out && diff tests/alien/zlib.out build/alien/zlib.out && echo "alien: zlib"; \
	else echo "alien: this computer has no zlib.h"; fi

# The compiler replaces its own methods two times, and then compiles some files.

## live-self: the compiler replaces itself while it runs
live-self : all
	@mkdir -p build/live
	@$(LIVE) $(PURE) $(PURE) tests/live/self.st
	@for each in $(SELF); do cmp build/live/$$each.c build/lib/$$each.c || exit 1; done; echo "live: the compiler replaced itself"

# The kernel in birnam replaces the functions of the C kernel before the program starts.

## kernel-NAME: on the kernel in birnam
$(TESTS:%=kernel-%) : kernel-% : all
	@mkdir -p build/kernel-live
	@for mode in -n "-m 0" "-m 20" "-m 1000"; do \
	  $(LIVE) -e $$mode kernel/live/Kernel.st tests/$*.st > build/kernel-live/$*.out 2>&1; echo "exit $$?" >> build/kernel-live/$*.out; \
	  diff $(or $(wildcard tests/live/$*.out),tests/$*.out) build/kernel-live/$*.out || exit 1; done; echo "kernel in birnam: $*"

kernel-changes : all
	@mkdir -p build/kernel-live
	@for mode in -n "-m 0" "-m 20" "-m 1000"; do \
	  $(LIVE) -e $$mode tests/live/kernel.st > build/kernel-live/changes.out 2>&1; echo "exit $$?" >> build/kernel-live/changes.out; \
	  diff tests/live/kernel.out build/kernel-live/changes.out || exit 1; done; echo "kernel in birnam: changes while it runs"

kernel-image : all
	@mkdir -p build/image
	@for each in kernel kernel-check; do \
	  BIRNAM_PATH=build/lib:build/image $(BIRNAM) live $(PATHS) tests/image/$$each.st 2>&1 || exit 1; done > build/image/kernel.out
	@diff tests/image/kernel.out build/image/kernel.out && echo "kernel in birnam: an image"

kernel-random : all
	@PYTHONDONTWRITEBYTECODE=1 BIRNAM_PATH=build/lib $(PYTHON) tests/optimizer/compare.py 51 59 $(BIRNAM) live $(PATHS) kernel/live/Kernel.st && echo "kernel in birnam: random programs"

kernel-self : live-self
	@$(LIVE) kernel/live/Kernel.st $(PURE) $(PURE) tests/live/self.st
	@for each in $(SELF); do cmp build/live/$$each.c build/lib/$$each.c || exit 1; done; echo "kernel in birnam: the compiler"

.PHONY : all help kernel bench test test-races test-compilers test-live test-optimizer test-images test-kernel run live optimize-guesses optimize-self live-prompt live-jolt-code live-definitions live-free live-self interpret-jolt-code image-objects image-self test-live-kernel kernel-changes kernel-image kernel-random kernel-self alien-random alien-layout alien-wrap alien-zlib clean
