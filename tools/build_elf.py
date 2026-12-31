#!/usr/bin/env python3
"""
build_elf.py — 把 src/mt7612-eject.S 汇编成与原版字节一致的最小静态 AArch64 ELF。

原理：用 clang（或 aarch64-linux-gnu-gcc）只做汇编得到 .o，取出 .text 段
（768 字节，其中前 0x2ff=767 字节是有效代码+内联数据，最后 1 字节为段对齐
填充），然后手工包上 0x78 字节的 ELF64 头（1 个 PT_LOAD、无节表、无动态段、
无 PT_INTERP），输出 887 字节的可执行文件。

用法：
    python3 tools/build_elf.py [output]
默认输出 bin/mt7612-eject
"""
import hashlib
import os
import struct
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "src", "mt7612-eject.S")
DEFAULT_OUT = os.path.join(ROOT, "bin", "mt7612-eject")

BASE_VADDR = 0x400000
EHDR_SIZE = 0x40
PHDR_SIZE = 0x38
HDR_SIZE = EHDR_SIZE + PHDR_SIZE  # 0x78
TEXT_LEN = 0x2FF                   # 767 = 887 - 0x78


def find_assembler():
    for cmd in ("clang", "aarch64-linux-gnu-gcc", "aarch64-linux-musl-gcc"):
        from shutil import which
        if which(cmd):
            return cmd
    raise SystemExit("找不到汇编器：请安装 clang 或 aarch64-linux-gnu-gcc")


def assemble(obj_path):
    asm = find_assembler()
    if asm == "clang":
        cmd = ["clang", "--target=aarch64-linux-gnu", "-c", SRC, "-o", obj_path]
    else:
        cmd = [asm, "-c", SRC, "-o", obj_path]
    subprocess.run(cmd, check=True)


def extract_text(obj_path):
    d = open(obj_path, "rb").read()
    e_shoff = struct.unpack_from("<Q", d, 40)[0]
    e_shentsize, e_shnum, e_shstrndx = struct.unpack_from("<HHH", d, 58)
    shstr_off = struct.unpack_from("<Q", d, e_shoff + e_shstrndx * e_shentsize + 24)[0]
    shstr = d[shstr_off:]
    for i in range(e_shnum):
        base = e_shoff + i * e_shentsize
        name_off = struct.unpack_from("<I", d, base)[0]
        name = shstr[name_off:shstr.index(b"\0", name_off)].decode()
        if name == ".text":
            off, size = struct.unpack_from("<QQ", d, base + 24)
            return d[off:off + size]
    raise SystemExit("对象文件里没有 .text 段")


def build_header(file_size):
    e_ident = b"\x7fELF" + bytes([2, 1, 1, 0]) + b"\x00" * 8
    ehdr = struct.pack(
        "<16sHHIQQQIHHHHHH",
        e_ident,
        2,              # e_type = ET_EXEC
        183,            # e_machine = EM_AARCH64
        1,              # e_version
        BASE_VADDR + HDR_SIZE,  # e_entry
        EHDR_SIZE,      # e_phoff
        0,              # e_shoff
        0,              # e_flags
        EHDR_SIZE,      # e_ehsize
        PHDR_SIZE,      # e_phentsize
        1,              # e_phnum
        0,              # e_shentsize
        0,              # e_shnum
        0,              # e_shstrndx
    )
    phdr = struct.pack(
        "<IIQQQQQQ",
        1,              # PT_LOAD
        7,              # PF_R | PF_W | PF_X
        0,              # p_offset
        BASE_VADDR,     # p_vaddr
        BASE_VADDR,     # p_paddr
        file_size,      # p_filesz
        file_size,      # p_memsz
        0x1000,         # p_align
    )
    return ehdr + phdr


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else DEFAULT_OUT
    with tempfile.TemporaryDirectory() as td:
        obj = os.path.join(td, "mt7612-eject.o")
        assemble(obj)
        text = extract_text(obj)
    if len(text) < TEXT_LEN:
        raise SystemExit(f".text 太短：{len(text)} < {TEXT_LEN}")
    text = text[:TEXT_LEN]
    header = build_header(HDR_SIZE + len(text))
    blob = header + text
    os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True)
    with open(out, "wb") as f:
        f.write(blob)
    os.chmod(out, 0o755)
    print(f"wrote {out} ({len(blob)} bytes) sha256={hashlib.sha256(blob).hexdigest()}")


if __name__ == "__main__":
    main()
