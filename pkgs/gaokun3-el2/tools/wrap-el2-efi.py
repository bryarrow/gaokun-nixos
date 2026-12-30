#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Assemble and structurally validate a standalone gaokun3-el2 ARM64 EFI application.

Pure-Python PE32+ section appender (similar to systemd's ukify) with zero
external objcopy dependency.
"""

from __future__ import annotations

import argparse
import struct
import sys
from pathlib import Path

SL_TCB_MAX_BYTES = 0x200000
ADSP_MEM_SIZE = 0x02000000
SLPI_MEM_SIZE = 0x01500000
NSP0_MEM_SIZE = 0x01E00000
MAX_METADATA_BYTES = 4 * 4096

IMAGE_SCN_CNT_INITIALIZED_DATA = 0x00000040
IMAGE_SCN_MEM_READ = 0x40000000


def align_up(value: int, alignment: int) -> int:
    return (value + alignment - 1) & ~(alignment - 1)


def parse_pe32plus(image: bytes) -> dict:
    if len(image) < 0x200 or image[:2] != b"MZ":
        raise ValueError("not a valid PE image (missing MZ header)")
    pe_off = struct.unpack_from("<I", image, 0x3C)[0]
    if pe_off < 0x40 or pe_off + 24 > len(image):
        raise ValueError("invalid PE header offset")
    sig, machine, num_sec, _, _, _, opt_size, _ = struct.unpack_from(
        "<IHHIIIHH", image, pe_off
    )
    if sig != 0x4550 or machine != 0xAA64:
        raise ValueError(f"expected ARM64 PE image (got sig={sig:#x}, machine={machine:#x})")
    oh_off = pe_off + 24
    if oh_off + opt_size > len(image) or opt_size < 112 + 6 * 8:
        raise ValueError("PE optional header truncated")
    magic = struct.unpack_from("<H", image, oh_off)[0]
    if magic != 0x20B:
        raise ValueError(f"expected PE32+ optional header (got magic={magic:#x})")
    image_base = struct.unpack_from("<Q", image, oh_off + 24)[0]
    sec_align, file_align = struct.unpack_from("<II", image, oh_off + 32)
    size_of_image, size_of_headers = struct.unpack_from("<II", image, oh_off + 56)
    subsystem = struct.unpack_from("<H", image, oh_off + 68)[0]
    num_dirs = struct.unpack_from("<I", image, oh_off + 108)[0]
    if num_dirs < 6 or num_dirs > (opt_size - 112) // 8:
        raise ValueError("invalid PE data directory count")
    sec_dir_off, sec_dir_size = struct.unpack_from("<II", image, oh_off + 112 + 4 * 8)
    reloc_rva, reloc_size = struct.unpack_from("<II", image, oh_off + 112 + 5 * 8)

    sec_table = oh_off + opt_size
    if sec_table + num_sec * 40 > len(image):
        raise ValueError("PE section table truncated")
    sections = []
    for i in range(num_sec):
        off = sec_table + i * 40
        raw_name = image[off : off + 8]
        name = raw_name.split(b"\x00", 1)[0].decode("ascii", errors="replace")
        vsize, vaddr, rsize, roff = struct.unpack_from("<IIII", image, off + 8)
        sections.append(
            {
                "name": name,
                "vsize": vsize,
                "vaddr": vaddr,
                "rsize": rsize,
                "roff": roff,
            }
        )
    return {
        "pe_off": pe_off,
        "oh_off": oh_off,
        "sec_table": sec_table,
        "num_sec": num_sec,
        "image_base": image_base,
        "sec_align": sec_align,
        "file_align": file_align,
        "size_of_image": size_of_image,
        "size_of_headers": size_of_headers,
        "subsystem": subsystem,
        "sec_dir_off": sec_dir_off,
        "sec_dir_size": sec_dir_size,
        "reloc_rva": reloc_rva,
        "reloc_size": reloc_size,
        "sections": sections,
    }


def check_tcblaunch(blob: bytes) -> None:
    if len(blob) < 0x200 or len(blob) > SL_TCB_MAX_BYTES:
        raise ValueError(f"tcblaunch.exe size {len(blob)} outside [512, {SL_TCB_MAX_BYTES}]")
    info = parse_pe32plus(blob)
    if info["subsystem"] != 16:
        raise ValueError(
            f"tcblaunch.exe must be WINDOWS_BOOT_APPLICATION (subsystem 16, got {info['subsystem']})"
        )
    if info["size_of_image"] > SL_TCB_MAX_BYTES:
        raise ValueError("tcblaunch.exe SizeOfImage exceeds 2 MiB")
    cert_off, cert_len = info["sec_dir_off"], info["sec_dir_size"]
    if not cert_len or (cert_off & 7) or (cert_len & 7) or cert_off + cert_len > len(blob):
        raise ValueError("tcblaunch.exe missing or misaligned Authenticode certificate directory")
    pos = cert_off
    rem = cert_len
    while rem:
        if rem < 8:
            raise ValueError("tcblaunch.exe truncated WIN_CERTIFICATE entry")
        wlen, wrev, wtype = struct.unpack_from("<IHH", blob, pos)
        if wlen <= 8 or wlen > rem or wrev != 0x0200 or wtype != 0x0002:
            raise ValueError("tcblaunch.exe invalid WIN_CERTIFICATE record")
        stride = align_up(wlen, 8)
        pos += stride
        rem -= stride


def check_pil_elf(blob: bytes, max_mem_size: int, label: str) -> None:
    if len(blob) < 52:
        raise ValueError(f"{label}: PIL ELF truncated before ELF32 header")
    if blob[:4] != b"\x7fELF" or blob[4] != 1 or blob[5] != 1 or blob[6] != 1:
        raise ValueError(f"{label}: PIL image must be little-endian ELF32 v1")
    _, _, e_version, _, e_phoff, _, _, e_ehsize, e_phentsize, e_phnum = struct.unpack_from(
        "<HHIIIIIHHH", blob, 16
    )
    if e_version != 1 or e_ehsize != 52 or e_phentsize != 32 or (e_phoff & 3):
        raise ValueError(f"{label}: invalid PIL ELF32 header geometry")
    if e_phoff + e_phentsize * e_phnum > len(blob):
        raise ValueError(f"{label}: PIL ELF32 program header table out of bounds")

    meta_bytes = 0
    min_paddr = 0xFFFFFFFF
    max_paddr = 0
    load_segments = 0
    for idx in range(e_phnum):
        p_type, p_offset, _, p_paddr, p_filesz, p_memsz, _, _ = struct.unpack_from(
            "<IIIIIIII", blob, e_phoff + idx * e_phentsize
        )
        if p_paddr + p_memsz > 0xFFFFFFFF:
            raise ValueError(f"{label}: segment {idx} overflows 32-bit address")
        if p_filesz > 0 and p_offset + p_filesz > len(blob):
            raise ValueError(f"{label}: segment {idx} exceeds file size")
        if p_type == 0 and p_filesz > 0:
            meta_bytes += p_filesz
        elif p_type == 1:
            if p_filesz > p_memsz:
                raise ValueError(f"{label}: PT_LOAD segment {idx} filesz > memsz")
            load_segments += 1
            min_paddr = min(min_paddr, p_paddr)
            max_paddr = max(max_paddr, p_paddr + p_memsz)

    if meta_bytes == 0 or meta_bytes > MAX_METADATA_BYTES:
        raise ValueError(f"{label}: PT_NULL metadata {meta_bytes} B outside (0, {MAX_METADATA_BYTES}]")
    if load_segments == 0 or min_paddr > max_paddr:
        raise ValueError(f"{label}: missing PT_LOAD segments")
    if max_paddr - min_paddr > max_mem_size:
        raise ValueError(
            f"{label}: PT_LOAD span {max_paddr - min_paddr:#x} exceeds carveout {max_mem_size:#x}"
        )


def check_linux_image(blob: bytes) -> None:
    info = parse_pe32plus(blob)
    if info["subsystem"] != 10:
        raise ValueError(f"Linux Image must be EFI_APPLICATION (subsystem 10, got {info['subsystem']})")


def check_dtb(blob: bytes) -> None:
    if len(blob) < 40 or struct.unpack_from(">I", blob, 0)[0] != 0xD00DFEED:
        raise ValueError("invalid FDT magic in DTB")
    totalsize = struct.unpack_from(">I", blob, 4)[0]
    if totalsize > len(blob):
        raise ValueError("truncated DTB")


def compute_pe_checksum(data: bytes, checksum_offset: int) -> int:
    buf = bytearray(data)
    struct.pack_into("<I", buf, checksum_offset, 0)
    if len(buf) & 1:
        buf.append(0)
    acc = 0
    for (word,) in struct.iter_unpack("<H", buf):
        acc += word
        acc = (acc & 0xFFFF) + (acc >> 16)
    acc = (acc & 0xFFFF) + (acc >> 16)
    return (acc + len(data)) & 0xFFFFFFFF


def append_pe_sections(stub_bytes: bytes, sections_to_add: list[tuple[str, bytes]]) -> bytes:
    info = parse_pe32plus(stub_bytes)
    if info["subsystem"] != 10 or not info["reloc_rva"] or not info["reloc_size"]:
        raise ValueError("invalid gaokun3-el2 stub EFI application or missing .reloc directory")
    if info["sec_dir_size"] != 0:
        raise ValueError("stub must not already carry an Authenticode signature")

    existing_names = {s["name"] for s in info["sections"]}
    for name, blob in sections_to_add:
        if not name or len(name) > 8 or not name.isascii():
            raise ValueError(f"PE section name must be 1..8 ASCII chars: {name!r}")
        if name in existing_names:
            raise ValueError(f"duplicate PE section name: {name}")
        if not blob:
            raise ValueError(f"section {name} payload is empty")
        existing_names.add(name)

    sec_align = max(info["sec_align"], 0x1000)
    file_align = max(info["file_align"], 0x200)
    total_sec = info["num_sec"] + len(sections_to_add)
    needed_headers = info["sec_table"] + total_sec * 40

    out = bytearray(stub_bytes)
    if needed_headers > info["size_of_headers"]:
        # Expand SizeOfHeaders on FileAlignment boundary and shift raw section
        # file offsets (RVAs remain unchanged because SizeOfHeaders <= first VA).
        new_headers = align_up(needed_headers, file_align)
        min_vaddr = min((s["vaddr"] for s in info["sections"] if s["vaddr"]), default=sec_align)
        if new_headers > min_vaddr:
            raise ValueError("expanded PE headers would overlap first section VirtualAddress")
        delta = new_headers - info["size_of_headers"]
        out[info["size_of_headers"] : info["size_of_headers"]] = bytes(delta)
        for i, s in enumerate(info["sections"]):
            if s["roff"]:
                off = info["sec_table"] + i * 40 + 20
                struct.pack_into("<I", out, off, s["roff"] + delta)
        struct.pack_into("<I", out, info["oh_off"] + 60, new_headers)
        info = parse_pe32plus(bytes(out))

    # Align current file end to FileAlignment before appending new payloads.
    if len(out) % file_align:
        out.extend(bytes(file_align - (len(out) % file_align)))

    next_rva = info["size_of_image"]
    for s in info["sections"]:
        span = max(s["vsize"], s["rsize"])
        next_rva = max(next_rva, align_up(s["vaddr"] + span, sec_align))

    size_of_init_data = struct.unpack_from("<I", out, info["oh_off"] + 8)[0]

    for idx, (name, blob) in enumerate(sections_to_add):
        vsize = len(blob)
        rsize = align_up(vsize, file_align)
        roff = len(out)
        vaddr = next_rva

        out.extend(blob)
        if rsize > vsize:
            out.extend(bytes(rsize - vsize))

        hdr_off = info["sec_table"] + (info["num_sec"] + idx) * 40
        raw_name = name.encode("ascii").ljust(8, b"\x00")
        struct.pack_into(
            "<8sIIIIIIHHI",
            out,
            hdr_off,
            raw_name,
            vsize,
            vaddr,
            rsize,
            roff,
            0,  # PointerToRelocations
            0,  # PointerToLinenumbers
            0,  # NumberOfRelocations
            0,  # NumberOfLinenumbers
            IMAGE_SCN_CNT_INITIALIZED_DATA | IMAGE_SCN_MEM_READ,
        )

        next_rva = align_up(vaddr + vsize, sec_align)
        size_of_init_data = (size_of_init_data + rsize) & 0xFFFFFFFF

    # Update NumberOfSections, SizeOfInitializedData, SizeOfImage, CheckSum.
    struct.pack_into("<H", out, info["pe_off"] + 6, total_sec)
    struct.pack_into("<I", out, info["oh_off"] + 8, size_of_init_data)
    struct.pack_into("<I", out, info["oh_off"] + 56, next_rva)
    checksum = compute_pe_checksum(bytes(out), info["oh_off"] + 64)
    struct.pack_into("<I", out, info["oh_off"] + 64, checksum)

    return bytes(out)


def assemble(args: argparse.Namespace) -> None:
    stub_bytes = args.stub.read_bytes()
    sections_to_add: list[tuple[str, bytes]] = []

    linux_bytes = args.linux.read_bytes()
    check_linux_image(linux_bytes)
    sections_to_add.append((".linux", linux_bytes))

    if args.tcblaunch is not None:
        tcb_bytes = args.tcblaunch.read_bytes()
        check_tcblaunch(tcb_bytes)
        sections_to_add.append((".tcb", tcb_bytes))

    if args.adsp_fw is not None:
        adsp_bytes = args.adsp_fw.read_bytes()
        check_pil_elf(adsp_bytes, ADSP_MEM_SIZE, "ADSP")
        sections_to_add.append((".qadsp", adsp_bytes))

    if args.cdsp_fw is not None:
        cdsp_bytes = args.cdsp_fw.read_bytes()
        check_pil_elf(cdsp_bytes, NSP0_MEM_SIZE, "NSP0/CDSP")
        sections_to_add.append((".qcdsp", cdsp_bytes))

    if args.slpi_fw is not None:
        slpi_bytes = args.slpi_fw.read_bytes()
        check_pil_elf(slpi_bytes, SLPI_MEM_SIZE, "SLPI")
        sections_to_add.append((".qslpi", slpi_bytes))

    if args.dtb is not None:
        dtb_bytes = args.dtb.read_bytes()
        check_dtb(dtb_bytes)
        sections_to_add.append((".dtb", dtb_bytes))

    if args.initrd is not None:
        initrd_bytes = args.initrd.read_bytes()
        if not initrd_bytes:
            raise ValueError("initrd file is empty")
        sections_to_add.append((".initrd", initrd_bytes))

    if args.cmdline is not None:
        cmd_bytes = args.cmdline.encode("ascii") + b"\x00"
        sections_to_add.append((".cmdline", cmd_bytes))

    result = append_pe_sections(stub_bytes, sections_to_add)

    # Round-trip validation of assembled PE32+ image.
    out_info = parse_pe32plus(result)
    if out_info["subsystem"] != 10 or not out_info["reloc_rva"] or not out_info["reloc_size"]:
        raise ValueError("assembled output lost EFI_APPLICATION subsystem or .reloc directory")
    by_name = {s["name"]: s for s in out_info["sections"]}
    for name, blob in sections_to_add:
        if name not in by_name:
            raise ValueError(f"assembled output missing expected section {name}")
        sec = by_name[name]
        if sec["vsize"] != len(blob):
            raise ValueError(f"section {name} VirtualSize mismatch")
        if result[sec["roff"] : sec["roff"] + len(blob)] != blob:
            raise ValueError(f"section {name} payload bytes mismatch")

    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_bytes(result)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--stub", type=Path, required=True, help="gaokun3-el2-stub.efi path")
    parser.add_argument("--linux", type=Path, required=True, help="ARM64 Linux EFI Image path")
    parser.add_argument("--tcblaunch", type=Path, default=None, help="Optional tcblaunch.exe path")
    parser.add_argument("--adsp-fw", type=Path, default=None, help="Optional qcadsp8280.mbn path")
    parser.add_argument("--cdsp-fw", type=Path, default=None, help="Optional qccdsp8280.mbn path")
    parser.add_argument("--slpi-fw", type=Path, default=None, help="Optional qcslpi8280.mbn path")
    parser.add_argument("--dtb", type=Path, default=None, help="Optional EL2 DTB path")
    parser.add_argument("--initrd", type=Path, default=None, help="Optional initrd path")
    parser.add_argument("--cmdline", type=str, default=None, help="Optional fallback kernel cmdline")
    parser.add_argument("--output", type=Path, required=True, help="Output EFI image path")
    args = parser.parse_args()
    assemble(args)
    return 0


if __name__ == "__main__":
    sys.exit(main())
