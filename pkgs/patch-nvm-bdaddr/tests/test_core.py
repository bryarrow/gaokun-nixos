import struct
import tempfile
import unittest
from pathlib import Path

from patch_nvm_bdaddr.core import (
  FirmwareFormatError,
  derive_bdaddr,
  find_bdaddr_offset,
  parse_bdaddr,
  patch_nvm,
  read_serial,
  write_atomic,
)
from patch_nvm_bdaddr.cli import main


def type_length(kind, length):
  return struct.pack("<I", kind | (length << 8))


def entry(tag_id, payload):
  return struct.pack("<HH", tag_id, len(payload)) + bytes(8) + payload


def nvm_image(*entries):
  payload = b"".join(entries)
  inner = type_length(1, len(payload)) + payload
  return type_length(4, len(inner)) + inner


def flat_nvm_image(*entries):
  payload = b"".join(entries)
  return type_length(2, len(payload)) + payload


class NvmParsingTests(unittest.TestCase):
  def test_finds_bdaddr_payload(self):
    image = nvm_image(entry(1, b"abc"), entry(2, b"123456"), entry(3, b"xyz"))

    offset = find_bdaddr_offset(image)

    self.assertEqual(image[offset : offset + 6], b"123456")

  def test_finds_bdaddr_at_real_firmware_offset(self):
    image = nvm_image(entry(1, bytes(60)), entry(2, b"123456"))

    offset = find_bdaddr_offset(image)

    self.assertEqual(offset, 92)

  def test_finds_bdaddr_in_flat_container(self):
    image = flat_nvm_image(entry(1, b"abc"), entry(2, b"123456"))

    offset = find_bdaddr_offset(image)

    self.assertEqual(image[offset : offset + 6], b"123456")

  def test_rejects_missing_bdaddr(self):
    with self.assertRaisesRegex(FirmwareFormatError, "missing"):
      find_bdaddr_offset(nvm_image(entry(1, b"abc")))

  def test_rejects_duplicate_bdaddr(self):
    image = nvm_image(entry(2, b"123456"), entry(2, b"abcdef"))
    with self.assertRaisesRegex(FirmwareFormatError, "more than one"):
      find_bdaddr_offset(image)

  def test_rejects_wrong_bdaddr_length(self):
    with self.assertRaisesRegex(FirmwareFormatError, "unexpected length"):
      find_bdaddr_offset(nvm_image(entry(2, b"12345")))

  def test_rejects_entry_outside_declared_payload(self):
    malformed = type_length(4, 4 + 12) + type_length(1, 12) + struct.pack("<HH", 2, 6) + bytes(8)
    with self.assertRaisesRegex(FirmwareFormatError, "extends beyond"):
      find_bdaddr_offset(malformed)


class AddressTests(unittest.TestCase):
  def test_derives_stable_local_unicast_address(self):
    first = derive_bdaddr("SN-01234567")
    second = derive_bdaddr("SN-01234567")

    self.assertEqual(first, second)
    self.assertEqual(len(first), 6)
    self.assertEqual(first[0] & 0x03, 0x02)
    self.assertEqual(first, bytes.fromhex("c2f2207df60f"))

  def test_rejects_empty_and_placeholder_serials(self):
    for serial in ("", "To be filled by O.E.M."):
      with self.subTest(serial=serial):
        with self.assertRaises(ValueError):
          derive_bdaddr(serial)

  def test_reads_trimmed_serial(self):
    with tempfile.TemporaryDirectory() as directory:
      path = Path(directory) / "serial"
      path.write_text("SN-01234567\n", encoding="utf-8")
      self.assertEqual(read_serial(path), "SN-01234567")

  def test_parses_explicit_address(self):
    self.assertEqual(parse_bdaddr("02:11:22:33:44:55"), bytes.fromhex("021122334455"))

  def test_rejects_multicast_address(self):
    with self.assertRaisesRegex(ValueError, "unicast"):
      parse_bdaddr("01:11:22:33:44:55")

  def test_rejects_non_hexadecimal_octet(self):
    with self.assertRaisesRegex(ValueError, "hexadecimal"):
      parse_bdaddr("02:+1:22:33:44:55")


class PatchTests(unittest.TestCase):
  def test_patches_only_reversed_bdaddr_field(self):
    image = nvm_image(entry(1, b"abc"), entry(2, b"oldold"), entry(3, b"xyz"))
    address = bytes.fromhex("021122334455")

    patched = patch_nvm(image, address)

    offset = find_bdaddr_offset(image)
    self.assertEqual(patched[offset : offset + 6], bytes.fromhex("554433221102"))
    self.assertEqual(patched[:offset], image[:offset])
    self.assertEqual(patched[offset + 6 :], image[offset + 6 :])

  def test_atomic_write_replaces_existing_file(self):
    with tempfile.TemporaryDirectory() as directory:
      output = Path(directory) / "firmware" / "nvm.bin"
      write_atomic(output, b"first")
      write_atomic(output, b"second")

      self.assertEqual(output.read_bytes(), b"second")
      self.assertEqual(output.stat().st_mode & 0o777, 0o644)
      self.assertEqual(list(output.parent.glob(".nvm.bin.*")), [])


class CliTests(unittest.TestCase):
  def test_cli_generates_output(self):
    with tempfile.TemporaryDirectory() as directory:
      root = Path(directory)
      source = root / "source.bin"
      output = root / "output.bin"
      source.write_bytes(nvm_image(entry(2, b"oldold")))

      status = main(
        [
          "--source",
          str(source),
          "--output",
          str(output),
          "--bdaddr",
          "02:11:22:33:44:55",
        ]
      )

      self.assertEqual(status, 0)
      offset = find_bdaddr_offset(output.read_bytes())
      self.assertEqual(output.read_bytes()[offset : offset + 6], bytes.fromhex("554433221102"))

  def test_cli_does_not_invent_an_address_without_a_serial(self):
    with tempfile.TemporaryDirectory() as directory:
      root = Path(directory)
      source = root / "source.bin"
      output = root / "output.bin"
      source.write_bytes(nvm_image(entry(2, b"oldold")))

      status = main(
        [
          "--source",
          str(source),
          "--output",
          str(output),
          "--serial-file",
          str(root / "missing-serial"),
        ]
      )

      self.assertEqual(status, 1)
      self.assertFalse(output.exists())


if __name__ == "__main__":
  unittest.main()
