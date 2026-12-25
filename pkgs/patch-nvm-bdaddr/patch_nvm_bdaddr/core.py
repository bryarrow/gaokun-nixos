"""Pure helpers for preparing a patched QCA NVM image."""

from __future__ import annotations

import hashlib
import os
import string
import struct
import tempfile
from pathlib import Path

TLV_HEADER_SIZE = 4
ENTRY_HEADER_SIZE = 12
BD_ADDR_TAG_ID = 2
BD_ADDR_LEN = 6

_ADDRESS_DOMAIN = b"gaokun3-bluetooth-bdaddr-v1\0"
_PLACEHOLDER_SERIALS = {
  "default string",
  "none",
  "not specified",
  "system serial number",
  "to be filled by o.e.m.",
  "unknown",
}


class FirmwareFormatError(ValueError):
  """The NVM image does not have the expected QCA TLV structure."""


def parse_bdaddr(value: str) -> bytes:
  """Parse a colon-separated BDADDR in display order."""
  parts = value.split(":")
  if len(parts) != BD_ADDR_LEN:
    raise ValueError("Bluetooth address must contain six octets")

  if any(len(part) != 2 or any(character not in string.hexdigits for character in part) for part in parts):
    raise ValueError("Bluetooth address octets must contain two hexadecimal digits")

  address = bytes(int(part, 16) for part in parts)

  if address[0] & 0x01:
    raise ValueError("Bluetooth address must be unicast")
  return address


def derive_bdaddr(serial: str) -> bytes:
  """Derive a stable locally-administered unicast address from a serial."""
  if not serial or serial.casefold() in _PLACEHOLDER_SERIALS:
    raise ValueError("device serial is empty or a known placeholder")

  digest = hashlib.sha256(_ADDRESS_DOMAIN + serial.encode("utf-8")).digest()
  address = bytearray(digest[:BD_ADDR_LEN])
  address[0] = (address[0] | 0x02) & 0xFE
  return bytes(address)


def read_serial(path: Path) -> str:
  """Read and validate a DMI product serial."""
  serial = path.read_text(encoding="utf-8").strip()
  derive_bdaddr(serial)
  return serial


def _read_type_length(data: bytes, offset: int) -> tuple[int, int]:
  if offset + TLV_HEADER_SIZE > len(data):
    raise FirmwareFormatError("truncated QCA TLV header")
  value = struct.unpack_from("<I", data, offset)[0]
  return value & 0xFF, value >> 8


def find_bdaddr_offset(data: bytes) -> int:
  """Return the file offset of the single BDADDR TLV payload."""
  outer_type, outer_length = _read_type_length(data, 0)

  if outer_type == 4:
    _, payload_length = _read_type_length(data, TLV_HEADER_SIZE)
    cursor = TLV_HEADER_SIZE * 2
  else:
    payload_length = outer_length
    cursor = TLV_HEADER_SIZE

  payload_end = cursor + payload_length
  if payload_end > len(data):
    raise FirmwareFormatError("QCA TLV payload extends beyond the input file")

  matches: list[int] = []
  while cursor < payload_end:
    if payload_end - cursor < ENTRY_HEADER_SIZE:
      raise FirmwareFormatError("truncated NVM entry header")

    tag_id, tag_length = struct.unpack_from("<HH", data, cursor)
    data_offset = cursor + ENTRY_HEADER_SIZE
    next_entry = data_offset + tag_length
    if next_entry > payload_end:
      raise FirmwareFormatError("NVM entry extends beyond the TLV payload")

    if tag_id == BD_ADDR_TAG_ID:
      if tag_length != BD_ADDR_LEN:
        raise FirmwareFormatError("BDADDR TLV has an unexpected length")
      matches.append(data_offset)

    cursor = next_entry

  if not matches:
    raise FirmwareFormatError("BDADDR TLV is missing")
  if len(matches) != 1:
    raise FirmwareFormatError("NVM contains more than one BDADDR TLV")
  return matches[0]


def patch_nvm(data: bytes, address: bytes) -> bytes:
  """Write a display-order address into its reversed NVM representation."""
  if len(address) != BD_ADDR_LEN:
    raise ValueError("Bluetooth address must contain six octets")

  offset = find_bdaddr_offset(data)
  encoded = address[::-1]
  patched = bytearray(data)
  patched[offset : offset + BD_ADDR_LEN] = encoded
  result = bytes(patched)

  if len(result) != len(data):
    raise AssertionError("patched NVM changed size")
  if result[:offset] != data[:offset] or result[offset + BD_ADDR_LEN :] != data[offset + BD_ADDR_LEN :]:
    raise AssertionError("patched NVM changed bytes outside the BDADDR field")
  return result


def write_atomic(path: Path, data: bytes) -> None:
  """Publish firmware with mode 0644 without exposing a partial file."""
  path = Path(path)
  path.parent.mkdir(parents=True, exist_ok=True, mode=0o755)

  descriptor, temporary_name = tempfile.mkstemp(prefix=f".{path.name}.", dir=path.parent)
  temporary_path = Path(temporary_name)
  try:
    with os.fdopen(descriptor, "wb") as output:
      output.write(data)
      output.flush()
      os.fsync(output.fileno())

    os.chmod(temporary_path, 0o644)
    os.replace(temporary_path, path)

    directory_descriptor = os.open(path.parent, os.O_RDONLY | os.O_DIRECTORY)
    try:
      os.fsync(directory_descriptor)
    finally:
      os.close(directory_descriptor)
  finally:
    temporary_path.unlink(missing_ok=True)
