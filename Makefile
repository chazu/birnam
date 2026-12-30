# make		the kernel, the library and the birnam command, in build/
# make test	all tests
# make run FILE=x.st

OS	= $(shell uname -s)
CFLAGS	= -std=gnu11 -O1 -g -Wall -Ikernel
SHARED	= $(if $(filter Darwin,$(OS)),-bundle -undefined dynamic_lookup,-shared -fPIC)
PYTHON	= python3
BNC	= PYTHONDONTWRITEBYTECODE=1 PYTHONPATH=compiler $(PYTHON) -m bnc -Ilib
BIRNAM	= build/kernel/birnam
LIBS	= $(patsubst lib/%.st,build/lib/%.so,$(wildcard lib/*.st))
TESTS	= $(patsubst tests/%.st,%,$(wildcard tests/*.st))
REJECT	= $(patsubst tests/reject/%.st,%,$(wildcard tests/reject/*.st))

all : $(LIBS) kernel

kernel :
	$(MAKE) -C kernel all

test : test-kernel $(TESTS:%=test-%) $(REJECT:%=reject-%)

test-kernel : kernel
	$(MAKE) -C kernel test

.SECONDARY :

build/lib/%.c : lib/%.st $(wildcard compiler/bnc/*.py lib/*.st)
	@mkdir -p $(@D)
	$(BNC) $< -o $@

build/tests/%.c : tests/%.st $(wildcard compiler/bnc/*.py lib/*.st)
	@mkdir -p $(@D)
	$(BNC) $< -o $@

build/%.so : build/%.c kernel/bn.h
	$(CC) $(CFLAGS) $(SHARED) $< -o $@

# The expected output is in tests/NAME.out, with the exit status at the end.

$(TESTS:%=test-%) : test-% : build/tests/%.so all
	@BIRNAM_PATH=build/lib:build/tests $(BIRNAM) $* > build/tests/$*.out 2>&1; echo "exit $$?" >> build/tests/$*.out
	@diff tests/$*.out build/tests/$*.out && echo "ok: $*"

# The compiler must reject these, with the message in tests/reject/NAME.out.

$(REJECT:%=reject-%) : reject-% :
	@mkdir -p build/tests
	@if $(BNC) tests/reject/$*.st > /dev/null 2> build/tests/$*.err; then echo "FAIL: $* compiled"; exit 1; fi
	@diff tests/reject/$*.out build/tests/$*.err && echo "rejected: $*"

run : all
	@mkdir -p build/run
	@$(BNC) $(FILE) -o build/run/$(basename $(notdir $(FILE))).c
	@$(CC) $(CFLAGS) $(SHARED) build/run/$(basename $(notdir $(FILE))).c -o build/run/$(basename $(notdir $(FILE))).so
	@BIRNAM_PATH=build/lib:build/run $(BIRNAM) $(basename $(notdir $(FILE)))

clean :
	rm -rf build

.PHONY : all kernel test test-kernel run clean
