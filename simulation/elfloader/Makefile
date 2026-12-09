CC=gcc
AR=ar
RANLIB=ranlib
INCLUDE=/usr/include

all: libelfloader.a
libelfloader.a: elfloader.c elfloader.h
# Include bfd headers for RISCV
	$(CC) -c $< -I$(INCLUDE) -ggdb
	$(AR) rcs $@ elfloader.o 
	$(RANLIB) $@
clean:
	@rm -f *.o *.a
