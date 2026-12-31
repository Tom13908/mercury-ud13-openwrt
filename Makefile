# 默认构建：需要 clang（macOS / Linux 均可，交叉汇编 AArch64）
# 若在 Linux 上装了 aarch64-linux-gnu-gcc，也可以：
#   aarch64-linux-gnu-gcc -nostdlib -static -Wl,-Ttext=0x400000 -Wl,-e,_start \
#       -o mt7612-eject src/mt7612-eject.S

.PHONY: all clean

all: bin/mt7612-eject

bin/mt7612-eject: src/mt7612-eject.S tools/build_elf.py
	/usr/bin/env python3 tools/build_elf.py bin/mt7612-eject

clean:
	rm -f bin/mt7612-eject
