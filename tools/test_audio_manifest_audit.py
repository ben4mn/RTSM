"""The audio credits have a byte-range exemption only in the exported pack."""

import hashlib
import re
import struct
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import verify_mobile_web_artifacts as audit


NAME = b"assets/audio/identity/manifest.json"
CREDITS = (Path(__file__).resolve().parents[1] / NAME.decode()).read_bytes()
URLS = audit.URL_PATTERN.findall(CREDITS)


def make_pack(*files: tuple[bytes, bytes]) -> bytes:
    """Create a small standalone PCK v3 with the same layout as the Web export."""
    base = 112
    payload = bytearray(base)
    directory = bytearray(struct.pack("<I", len(files)))
    for name, data in files:
        name += b"\0" * (-len(name) % 4)
        directory += struct.pack("<I", len(name)) + name
        digest = hashlib.md5(data, usedforsecurity=False).digest()
        directory += struct.pack("<QQ16sI", len(payload) - base, len(data), digest, 0)
        payload += data + b"\0" * (-len(data) % 16)
    struct.pack_into("<4s5IQQ", payload, 0, b"GDPC", 3, 4, 6, 0, 2, base, len(payload))
    return bytes(payload + directory)


class AudioManifestAuditTests(unittest.TestCase):
    def setUp(self) -> None:
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        wasm = self.root / "index.wasm"
        wasm.write_bytes(b"stock template fixture")
        template = patch.object(audit, "installed_template_wasm_sha", return_value=audit.sha256(wasm))
        template.start()
        self.addCleanup(template.stop)

    def scan(self, pack: bytes) -> dict[str, int]:
        (self.root / "index.pck").write_bytes(pack)
        return audit.scan_content(self.root)

    def test_reviewed_source_and_directory_entry_match(self):
        self.assertEqual(hashlib.sha256(CREDITS).hexdigest(), audit.AUDIO_MANIFEST_SHA256)
        self.assertEqual((len(URLS), len(set(URLS))), (66, 47))
        pack = make_pack((b"before", b"data"), (NAME, CREDITS), (b"after", b"data"))
        self.assertEqual(self.scan(pack)["unexpected_urls"], 0)
        self.assertEqual(self.scan(make_pack((b"other", b"data")))["unexpected_urls"], 0)

    def test_unchanged_urls_do_not_authorize_changed_metadata(self):
        for change in (CREDITS + b" ", CREDITS[:-1], b"{}"):
            with self.assertRaises(audit.VerificationError):
                self.scan(make_pack((NAME, change)))

    def test_exact_bytes_in_another_entry_or_without_a_directory_are_scanned(self):
        for pack in (make_pack((b"assets/unrelated.json", CREDITS)), CREDITS):
            self.assertEqual(self.scan(pack)["unexpected_urls"], 47)

    def test_duplicate_urls_and_new_paths_on_the_same_host_are_scanned(self):
        same_host = b"/".join(URLS[0].split(b"/", 3)[:3]) + b"/unreviewed"
        for url in (URLS[0], same_host):
            for files in (((b"before", url), (NAME, CREDITS)), ((NAME, CREDITS), (b"after", url))):
                self.assertEqual(self.scan(make_pack(*files))["unexpected_urls"], 1)

    def test_duplicate_manifest_or_second_copy_is_rejected(self):
        with self.assertRaises(audit.VerificationError):
            self.scan(make_pack((NAME, CREDITS), (NAME, CREDITS)))
        self.assertEqual(self.scan(make_pack((NAME, CREDITS), (b"copy", CREDITS)))["unexpected_urls"], 47)

    def test_outer_files_and_nested_packs_get_no_exemption(self):
        pack = make_pack((NAME, CREDITS))
        (self.root / "index.js").write_bytes(URLS[0])
        self.assertEqual(self.scan(pack)["unexpected_urls"], 1)
        (self.root / "nested").mkdir()
        (self.root / "nested/index.pck").write_bytes(pack)
        self.assertEqual(self.scan(pack)["unexpected_urls"], 47)

    def test_duplicate_in_nested_file_named_like_stock_wasm_is_scanned(self):
        (self.root / "nested").mkdir()
        (self.root / "nested/index.wasm").write_bytes(URLS[0])
        self.assertEqual(self.scan(make_pack((NAME, CREDITS)))["unexpected_urls"], 1)

    def test_alias_into_reviewed_data_is_rejected(self):
        pack = bytearray(make_pack((NAME, CREDITS), (b"alias", b"data")))
        struct.pack_into("<Q", pack, len(pack) - 36, CREDITS.index(URLS[0]))
        with self.assertRaises(audit.VerificationError):
            self.scan(bytes(pack))

    def test_malformed_headers_and_directory_bounds_fail_closed(self):
        pack = make_pack((NAME, CREDITS))
        for bad in (b"FAIL" + pack[4:], pack[:-1], pack[:32] + b"\xff" * 8 + pack[40:],
                    pack[:-36] + b"\xff" * 8 + pack[-28:], pack[:-4] + struct.pack("<I", 1)):
            with self.assertRaises(audit.VerificationError):
                self.scan(bad)

    def test_other_sensitive_material_scans_still_see_the_reviewed_bytes(self):
        # Use a harmless sentinel known to occur inside the exact signed-off data.
        with patch.object(audit, "CREDENTIAL_PATTERN", re.compile(re.escape(URLS[0]))):
            self.assertGreater(self.scan(make_pack((NAME, CREDITS)))["credentials"], 0)


if __name__ == "__main__":
    unittest.main()
