ASM = nasm
LD = ld
HARE = hare
GRUB_MKRESCUE = grub-mkrescue

BUILD = build
ISO_ROOT = $(BUILD)/iso
KERNEL = $(BUILD)/pyonos.elf
ISO = $(BUILD)/pyonos.iso
DISK = disk.img
CC = gcc
WAD ?= doom/doom1.wad
DOOM_BIN = $(BUILD)/doom.big
DISK_FLAGS = -drive file=$(DISK),format=raw,if=ide,index=0 -boot d

PROGRAMS = $(filter-out pyon auth,$(basename $(notdir $(wildcard user/*.ha))))
PROGRAM_BINS = $(PROGRAMS:%=$(BUILD)/user/%.bin)

.PHONY: all clean run debug check 

all: $(ISO)

$(BUILD):
	mkdir -p $(BUILD)

$(BUILD)/boot.o: boot/boot.asm | $(BUILD)
	$(ASM) -f elf64 $< -o $@

$(BUILD)/main.o: $(wildcard kernel/core/*.ha) kernel/rt/rt.ha | $(BUILD)
	HAREPATH=$(CURDIR)/kernel $(HARE) build -F -R -t o -o $@ kernel/core

$(BUILD)/rt.o: kernel/rt/rt.ha | $(BUILD)
	HAREPATH=$(CURDIR)/kernel $(HARE) build -F -R -t o -o $@ kernel/rt/rt.ha

$(KERNEL): $(BUILD)/boot.o $(BUILD)/main.o $(BUILD)/rt.o linker.ld
	$(LD) -m elf_x86_64 -T linker.ld -nostdlib -z max-page-size=0x1000 $(BUILD)/boot.o $(BUILD)/main.o $(BUILD)/rt.o -o $@

check: $(KERNEL)
	grub-file --is-x86-multiboot2 $(KERNEL)

$(BUILD)/user:
	mkdir -p $@

$(BUILD)/user/start.o: user/start.asm | $(BUILD)/user
	$(ASM) -f elf64 $< -o $@

$(BUILD)/user/%.bin: user/%.ha user/pyon.ha user/auth.ha kernel/core/font.ha user/user.ld $(BUILD)/user/start.o $(BUILD)/rt.o
	cat user/pyon.ha $(if $(filter login prv passwd lock users adduser deluser admin,$*),user/auth.ha) $(if $(filter garuda,$*),kernel/core/font.ha) $< > $(BUILD)/user/$*.ha
	HAREPATH=$(CURDIR)/kernel $(HARE) build -F -R -t o -o $(BUILD)/user/$*.o $(BUILD)/user/$*.ha
	$(LD) -m elf_x86_64 -T user/user.ld -nostdlib $(BUILD)/user/start.o $(BUILD)/user/$*.o $(BUILD)/rt.o -o $(BUILD)/user/$*.elf
	objcopy -O binary $(BUILD)/user/$*.elf $@

# Doom, in C. No SSE: the kernel neither enables it nor saves its registers.
DOOM_CFLAGS = -std=gnu11 -O2 -ffreestanding -fno-pic -fno-pie -fno-stack-protector \
	-fcf-protection=none -fno-asynchronous-unwind-tables -fno-strict-aliasing \
	-fwrapv -mno-sse -mno-mmx -mno-80387 -w -nostdinc \
	-isystem $(shell $(CC) -print-file-name=include) \
	-Idoom/include -Idoom/engine -Idoom
DOOM_SRC = $(wildcard doom/*.c doom/engine/*.c)
DOOM_OBJS = $(patsubst %.c,$(BUILD)/%.o,$(DOOM_SRC))

$(BUILD)/doom/%.o: doom/%.c $(wildcard doom/*.h doom/engine/*.h doom/include/*.h)
	mkdir -p $(dir $@)
	$(CC) $(DOOM_CFLAGS) -c $< -o $@

$(DOOM_BIN): $(DOOM_OBJS) doom/doom.ld
	$(LD) -m elf_x86_64 -T doom/doom.ld -nostdlib $(DOOM_OBJS) -o $(BUILD)/doom.elf
	objcopy -O binary $(BUILD)/doom.elf $@

$(ISO): $(KERNEL) grub/grub.cfg $(PROGRAM_BINS) $(DOOM_BIN) $(wildcard $(WAD))
	mkdir -p $(ISO_ROOT)/boot/grub
	cp $(KERNEL) $(ISO_ROOT)/boot/pyonos.elf
	cp grub/grub.cfg $(ISO_ROOT)/boot/grub/grub.cfg
	rm -rf $(ISO_ROOT)/boot/programs
	mkdir -p $(ISO_ROOT)/boot/programs
	cp $(PROGRAM_BINS) $(ISO_ROOT)/boot/programs/
	for p in $(PROGRAMS); do echo "module2 /boot/programs/$$p.bin $$p"; done > $(ISO_ROOT)/boot/grub/programs.cfg
	if [ -f "$(WAD)" ]; then \
		cp $(DOOM_BIN) $(ISO_ROOT)/boot/doom.big && \
		cp "$(WAD)" $(ISO_ROOT)/boot/doom.wad && \
		echo "module2 /boot/doom.big doom.big" >> $(ISO_ROOT)/boot/grub/programs.cfg && \
		echo "module2 /boot/doom.wad doom.wad" >> $(ISO_ROOT)/boot/grub/programs.cfg; \
	else echo "no $(WAD): building without Doom"; rm -f $(ISO_ROOT)/boot/doom.*; fi
	$(GRUB_MKRESCUE) -o $(ISO) $(ISO_ROOT)

$(DISK):
	truncate -s 4M $@

run: $(ISO) $(DISK)
	qemu-system-x86_64 -cdrom $(ISO) -m 256M -display gtk -serial stdio --enable-kvm $(DISK_FLAGS)

debug: $(ISO) $(DISK)
	qemu-system-x86_64 -cdrom $(ISO) -m 256M -serial stdio -no-reboot -no-shutdown -d int,cpu_reset $(DISK_FLAGS)

clean:
	rm -rf $(BUILD)
