"""Command-line interface for QCA WCN6855 NVM preparation."""

from __future__ import annotations

import argparse
import os
import sys
from pathlib import Path

from .core import derive_bdaddr, parse_bdaddr, patch_nvm, read_serial, write_atomic

DEFAULT_SERIAL_PATH = Path("/sys/class/dmi/id/product_serial")


def _parser() -> argparse.ArgumentParser:
  parser = argparse.ArgumentParser(
    description="Generate a device-specific QCA WCN6855 Bluetooth NVM image."
  )
  parser.add_argument("--source", required=True, type=Path, help="uncompressed source NVM file")
  parser.add_argument("--output", required=True, type=Path, help="patched NVM output file")

  address = parser.add_mutually_exclusive_group()
  address.add_argument(
    "--serial-file",
    type=Path,
    help=f"DMI serial file to hash (default: {DEFAULT_SERIAL_PATH})",
  )
  address.add_argument(
    "--bdaddr",
    help="explicit display-order address, for example 02:11:22:33:44:55",
  )
  return parser


def _same_path(source: Path, output: Path) -> bool:
  if source.resolve() == output.resolve():
    return True
  return output.exists() and os.path.samefile(source, output)


def main(argv: list[str] | None = None) -> int:
  arguments = _parser().parse_args(argv)

  try:
    if _same_path(arguments.source, arguments.output):
      raise ValueError("source and output must be different files")

    if arguments.bdaddr is not None:
      address = parse_bdaddr(arguments.bdaddr)
    else:
      serial = read_serial(arguments.serial_file or DEFAULT_SERIAL_PATH)
      address = derive_bdaddr(serial)

    source = arguments.source.read_bytes()
    write_atomic(arguments.output, patch_nvm(source, address))
  except (OSError, ValueError) as error:
    print(f"error: {error}", file=sys.stderr)
    return 1

  return 0


if __name__ == "__main__":
  raise SystemExit(main())
