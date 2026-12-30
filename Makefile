# make		the kernel, the library and the birnam command, in build/
# make test	all tests
# make run FILE=x.st

OS	= $(shell uname -s)
CFLAGS	= -std=gnu11 -O1 -g -Wall -Ikernel
SHARED	= $(if $(filter Darwin,$(OS)),-bundle -undefined dynamic_lookup,-shared -fPIC)
PYTHON	= python3
BNC	= PYTHONDONTWRITEBYTECODE=1 PYTHONPATH=compiler $(PYTHON) -m bnc -Ilib/st80 -Icompiler/idc
BIRNAM	= build/kernel/birnam
IDC	= BIRNAM_PATH=build/lib $(BIRNAM) idc -I lib/st80 -I compiler/idc
SOURCES	= $(wildcard lib/st80/*.st compiler/idc/*.st)
LIBS	= $(patsubst %.st,build/lib/%.so,$(notdir $(SOURCES)))
TESTS	= $(patsubst tests/%.st,%,$(wildcard tests/*.st))
COMPARE	= $(SOURCES) $(wildcard tests/*.st tests/compare/*.st)
REJECT	= $(patsubst tests/reject/%.st,%,$(wildcard tests/reject/*.st))

all : $(LIBS) kernel

kernel :
	$(MAKE) -C kernel all

test : test-kernel $(TESTS:%=test-%) $(REJECT:%=reject-%) $(COMPARE:%=compare-%)

test-kernel : kernel
	$(MAKE) -C kernel test

.SECONDARY :

build/lib/%.c : lib/st80/%.st $(wildcard compiler/bnc/*.py) $(SOURCES)
	@mkdir -p $(@D)
	$(BNC) $< -o $@

build/lib/%.c : compiler/idc/%.st $(wildcard compiler/bnc/*.py) $(SOURCES)
	@mkdir -p $(@D)
	$(BNC) $< -o $@

build/tests/%.c : tests/%.st $(wildcard compiler/bnc/*.py) $(SOURCES)
	@mkdir -p $(@D)
	$(BNC) $< -o $@

build/%.so : build/%.c kernel/bn.h
	$(CC) $(CFLAGS) $(SHARED) $< -lm -o $@

# The expected output is in tests/NAME.out, with the exit status at the end.

$(TESTS:%=test-%) : test-% : build/tests/%.so all
	@BIRNAM_PATH=build/lib:build/tests $(BIRNAM) $* > build/tests/$*.out 2>&1; echo "exit $$?" >> build/tests/$*.out
	@diff tests/$*.out build/tests/$*.out && echo "ok: $*"

# Both compilers must reject these, with the message in tests/reject/NAME.out.

$(REJECT:%=reject-%) : reject-% : all
	@mkdir -p build/tests
	@if $(BNC) tests/reject/$*.st > /dev/null 2> build/tests/$*.err; then echo "FAIL: $* compiled"; exit 1; fi
	@if $(IDC) tests/reject/$*.st > /dev/null 2> build/tests/$*.idc; then echo "FAIL: $* compiled"; exit 1; fi
	@diff tests/reject/$*.out build/tests/$*.err && diff tests/reject/$*.out build/tests/$*.idc && echo "rejected: $*"

# compiler/idc must write the same C as compiler/bnc, also for its own source.

$(COMPARE:%=compare-%) : compare-% : all
	@mkdir -p build/compare/$(*D)
	@$(BNC) $* -o build/compare/$*.bnc.c 2> build/compare/$*.err
	@$(IDC) -o build/compare/$*.idc.c $* 2> build/compare/$*.err
	@cmp build/compare/$*.bnc.c build/compare/$*.idc.c && echo "same: $*"

run : all
	@mkdir -p build/run
	@$(BNC) $(FILE) -o build/run/$(basename $(notdir $(FILE))).c
	@$(CC) $(CFLAGS) $(SHARED) build/run/$(basename $(notdir $(FILE))).c -lm -o build/run/$(basename $(notdir $(FILE))).so
	@BIRNAM_PATH=build/lib:build/run $(BIRNAM) $(basename $(notdir $(FILE)))

clean :
	rm -rf build

.PHONY : all kernel test test-kernel run clean
