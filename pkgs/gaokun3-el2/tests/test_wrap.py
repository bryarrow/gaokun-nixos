#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Host unit tests for wrap-el2-efi.py validators and section assembly."""

from __future__ import annotations

import importlib.util
import struct
import sys
import tempfile
from pathlib import Path

WRAP_PATH = Path(__file__).resolve().parent.parent / "tools" / "wrap-el2-efi.py"
spec = importlib.util.spec_from_file_location("wrap_el2_efi", WRAP_PATH)
assert spec and spec.loader
wrap = importlib.util.module_from_spec(spec)
spec.loader.exec_module(wrap)


def make_synthetic_pe(subsystem: int, *, with_cert: bool = False, with_reloc: bool = False) -> bytes:
    nt = 0x80
    opt = nt + 24
    table = opt + 240
    cert = 0x600
    total = cert + (24 if with_cert else 0)
    buf = bytearray(total)
    struct.pack_into("<H", buf, 0, 0x5A4D)
    struct.pack_into("<I", buf, 0x3C, nt)
    struct.pack_into("<I", buf, nt, 0x4550)
    struct.pack_into("<H", buf, nt + 4, 0xAA64)
    struct.pack_into("<H", buf, nt + 6, 1)
    struct.pack_into("<H", buf, nt + 20, 240)
    struct.pack_into("<H", buf, opt, 0x20B)
    struct.pack_into("<I", buf, opt + 32, 0x1000)
    struct.pack_into("<I", buf, opt + 36, 0x200)
    struct.pack_into("<I", buf, opt + 56, 0x2000)
    struct.pack_into("<I", buf, opt + 60, 0x200)
    struct.pack_into("<H", buf, opt + 68, subsystem)
    struct.pack_into("<I", buf, opt + 108, 16)
    if with_cert:
        struct.pack_into("<II", buf, opt + 112 + 4 * 8, cert, 24)
        struct.pack_into("<IHH", buf, cert, 21, 0x0200, 0x0002)
    if with_reloc:
        struct.pack_into("<II", buf, opt + 112 + 5 * 8, 0x1000, 12)
    buf[table : table + 6] = b".text\x00"
    struct.pack_into("<IIII", buf, table + 8, 0x200, 0x1000, 0x200, 0x200)
    return bytes(buf)


def make_synthetic_pil(mem_span: int = 0x2000, meta_size: int = 0x100) -> bytes:
    ehdr_sz = 52
    ph_sz = 32
    ph_off = ehdr_sz
    data_off = 0x100
    buf = bytearray(data_off + meta_size + 0x200)
    buf[0:4] = b"\x7fELF"
    buf[4] = 1  # ELFCLASS32
    buf[5] = 1  # ELFDATA2LSB
    buf[6] = 1  # EV_CURRENT
    struct.pack_into("<HHIIIIIHHH", buf, 16, 2, 0xA4, 1, 0, ph_off, 0, 0, ehdr_sz, ph_sz, 2)
    # PT_NULL metadata segment
    struct.pack_into("<IIIIIIII", buf, ph_off, 0, data_off, 0, 0, meta_size, meta_size, 0, 0)
    # PT_LOAD payload segment
    struct.pack_into(
        "<IIIIIIII",
        buf,
        ph_off + ph_sz,
        1,
        data_off + meta_size,
        0x10000,
        0x10000,
        0x200,
        mem_span,
        0,
        0,
    )
    return bytes(buf)


def expect_raises(fn, *args) -> None:
    try:
        fn(*args)
    except ValueError:
        return
    raise AssertionError(f"expected ValueError from {fn.__name__}")


def main() -> int:
    tcb = make_synthetic_pe(16, with_cert=True)
    wrap.check_tcblaunch(tcb)
    expect_raises(wrap.check_tcblaunch, make_synthetic_pe(10, with_cert=True))
    expect_raises(wrap.check_tcblaunch, make_synthetic_pe(16, with_cert=False))

    linux_img = make_synthetic_pe(10, with_reloc=True)
    wrap.check_linux_image(linux_img)
    expect_raises(wrap.check_linux_image, tcb)

    pil_ok = make_synthetic_pil(mem_span=0x10000, meta_size=0x200)
    wrap.check_pil_elf(pil_ok, wrap.ADSP_MEM_SIZE, "ADSP")
    expect_raises(
        wrap.check_pil_elf,
        make_synthetic_pil(mem_span=wrap.ADSP_MEM_SIZE + 0x1000),
        wrap.ADSP_MEM_SIZE,
        "ADSP",
    )
    expect_raises(
        wrap.check_pil_elf,
        make_synthetic_pil(meta_size=wrap.MAX_METADATA_BYTES + 4),
        wrap.ADSP_MEM_SIZE,
        "ADSP",
    )

    dtb = struct.pack(">II", 0xD00DFEED, 64) + b"\x00" * 56
    wrap.check_dtb(dtb)
    expect_raises(wrap.check_dtb, b"not-a-dtb" * 8)

    # Also test end-to-end assembly when a real compiled stub is passed as argv[1].
    if len(sys.argv) >= 2:
        stub_path = Path(sys.argv[1])
        with tempfile.TemporaryDirectory() as td:
            tdp = Path(td)
            (tdp / "Image").write_bytes(linux_img)
            (tdp / "tcblaunch.exe").write_bytes(tcb)
            (tdp / "adsp.mbn").write_bytes(pil_ok)
            (tdp / "el2.dtb").write_bytes(dtb)
            (tdp / "initrd").write_bytes(b"INITRD")
            out_efi = tdp / "out.efi"

            class Args:
                stub = stub_path
                linux = tdp / "Image"
                tcblaunch = tdp / "tcblaunch.exe"
                adsp_fw = tdp / "adsp.mbn"
                cdsp_fw = None
                slpi_fw = None
                dtb = tdp / "el2.dtb"
                initrd = tdp / "initrd"
                cmdline = "console=tty0 init=/init"
                output = out_efi

            wrap.assemble(Args)
            info = wrap.parse_pe32plus(out_efi.read_bytes())
            names = {s["name"] for s in info["sections"]}
            for required in (".linux", ".tcb", ".qadsp", ".dtb", ".initrd", ".cmdline"):
                assert required in names, f"missing assembled section {required}"

    print("PASS wrap-el2-efi.py unit tests")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
