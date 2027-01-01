# Campus LISP -> Z80MiniFrame (port/campus-lisp)
#
# Target build needs SDCC with the Z80 backend (Debian/Ubuntu: apt install
# sdcc). SDCC is only used as a cross-compiler here; at runtime the program
# is a plain Z80 binary loaded in RAM that talks to the firmware through
# the RST $08/$10/$18/$20 vectors (see src/z80mf.h).
#
#   make        -> build/campus.ihx + build/campus.bin (prints entry point)
#   make host   -> build/clisp_host (same clisp.c against libc, for tests)
#   make clean

SDCC     ?= sdcc
SDCC_BIN := $(shell command -v $(SDCC) || echo $(SDCC))
TOOLS    := $(dir $(SDCC_BIN))
SDAS     := $(TOOLS)sdasz80
SDLD     := $(TOOLS)sdldz80
LIBDIR   := $(TOOLS)../share/sdcc/lib/z80

CC       := gcc
BUILD    := build
ORG      := 0x9000
# Campus options: SHORT (16-bit atoms; numbers -2047..2048) so the whole
# system fits in RAM $9000-$F9FF together with its data structures.
OPTS     := -DZ80MF -DSHORT -DLARGEMEM=1200 -DNOTIMER -DFORCE_LOWER
CFLAGS   := -mz80 -Isrc $(OPTS)

all: $(BUILD)/campus.ihx $(BUILD)/campus.bin
	@grep -E "__start|_main" $(BUILD)/campus.map | head -3
	@echo "Load $(BUILD)/campus.ihx with the monitor (R), then run G<__start>."

$(BUILD)/clisp.rel: src/clisp.c src/z80mf.h | $(BUILD)
	$(SDCC) $(CFLAGS) -c src/clisp.c -o $@

$(BUILD)/z80mf_console.rel: src/z80mf_console.c src/z80mf.h | $(BUILD)
	$(SDCC) $(CFLAGS) -c src/z80mf_console.c -o $@

$(BUILD)/z80mf_asm.rel: src/z80mf_asm.s | $(BUILD)
	$(SDAS) -o $@ src/z80mf_asm.s

$(BUILD)/crt0.rel: src/crt0.s | $(BUILD)
	$(SDAS) -o $@ src/crt0.s

$(BUILD)/campus.lnk: | $(BUILD)
	printf '%s\n' '-mjwx' '-i $(BUILD)/campus.ihx' '-b _CODE = $(ORG)' \
	  '-k $(LIBDIR)' '-l z80' \
	  '$(BUILD)/crt0.rel' '$(BUILD)/clisp.rel' \
	  '$(BUILD)/z80mf_console.rel' '$(BUILD)/z80mf_asm.rel' '-e' \
	  > $@

$(BUILD)/campus.ihx: $(BUILD)/campus.lnk $(BUILD)/crt0.rel $(BUILD)/clisp.rel \
		$(BUILD)/z80mf_console.rel $(BUILD)/z80mf_asm.rel
	$(SDLD) -f $<

$(BUILD)/campus.bin: $(BUILD)/campus.ihx ihx2bin.py
	python3 ihx2bin.py $< $@ 0xF9FF

host: $(BUILD)/clisp_host

$(BUILD)/clisp_host: src/clisp.c $(BUILD)
	$(CC) -w -o $@ src/clisp.c

$(BUILD):
	mkdir -p $(BUILD)

clean:
	rm -rf $(BUILD)

.PHONY: all host clean
