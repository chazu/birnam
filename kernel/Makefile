# make test		build and test the kernel
# make test SAN=address,undefined	the same with sanitizers, and without the collector
# make measure		the cost of a send

OS	= $(shell uname -s)
SAN	=
COMMA	= ,
BUILD	= ../build/kernel$(if $(SAN),-$(subst $(COMMA),-,$(SAN)))
GC	= ../third_party/gc-8.2.12
CFLAGS	= -std=gnu11 -O2 -g -Wall -Wextra -pedantic -Werror -Wno-unused-parameter \
	  $(if $(SAN),-fsanitize=$(SAN) -fno-sanitize-recover=all)
GCFLAGS	= -O2 -w -I$(GC)/include -DALL_INTERIOR_POINTERS -DGC_BUILTIN_ATOMIC -DNO_EXECUTE_PERMISSION -DGC_THREADS -DTHREAD_LOCAL_ALLOC
SHARED	= $(if $(filter Darwin,$(OS)),-bundle -undefined dynamic_lookup,-shared -fPIC)
LIBS	= $(if $(filter Darwin,$(OS)),,-rdynamic -ldl -lpthread)
OBJECTS	= bn.o object.o values.o flat.o alien.o code.o image.o coroutine.o header.o $(if $(SAN),,collector.o gc.o)

all : $(BUILD)/birnam

test : $(BUILD)/test $(BUILD)/testlib.so
	$(BUILD)/test $(BUILD)/testlib.so

measure : $(BUILD)/test $(BUILD)/testlib.so
	$(BUILD)/test $(BUILD)/testlib.so measure

$(BUILD)/%.o : %.c bn.h Makefile
	@mkdir -p $(BUILD)
	$(CC) $(CFLAGS) $(if $(SAN),-DNO_COLLECTOR,-I$(GC)/include) -c $< -o $@

$(BUILD)/header.c : bn.h Makefile
	@mkdir -p $(BUILD)
	(echo 'extern const char bn_header[];'; echo 'const char bn_header[]='; sed -e 's/[\\"]/\\&/g' -e 's/^/"/' -e 's/$$/\\n"/' $<; echo ';') > $@

$(BUILD)/header.o : $(BUILD)/header.c
	$(CC) $(CFLAGS) -Wno-overlength-strings -c $< -o $@

$(BUILD)/gc.o : $(GC)/extra/gc.c Makefile
	@mkdir -p $(BUILD)
	$(CC) $(GCFLAGS) -c $< -o $@

$(BUILD)/test : $(BUILD)/test.o $(OBJECTS:%=$(BUILD)/%)
	$(CC) $(CFLAGS) $^ $(LIBS) -o $@

$(BUILD)/birnam : $(BUILD)/main.o $(OBJECTS:%=$(BUILD)/%)
	$(CC) $(CFLAGS) $^ $(LIBS) -o $@

$(BUILD)/testlib.so : testlib.c bn.h Makefile
	@mkdir -p $(BUILD)
	$(CC) $(CFLAGS) $(SHARED) $< -o $@

clean :
	rm -rf ../build/kernel*

.PHONY : all test measure clean
