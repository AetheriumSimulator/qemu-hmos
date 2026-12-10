"""Regression checks for the HarmonyOS built-in minimal TPM2 QEMU patch."""
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
PATCH = ROOT / 'patches/qemu/0001-ohos-builtin-minimal-tpm2.patch'
HARNESS = ROOT / 'tools/tests/tpm2/harness.c'


def extract_tpm2_minimal_block(patch_text: str) -> str:
    """Extract the added minimal TPM2 helper functions from the unified diff."""
    lines = patch_text.splitlines()
    start_marker = '+/* ------------------------- HarmonyOS built-in minimal TPM2 backend ------------------------- */'
    start = None
    for i, line in enumerate(lines):
        if line == start_marker:
            start = i
            break
    if start is None:
        raise AssertionError('Could not locate minimal TPM2 backend block in patch')

    extracted = []
    for line in lines[start:]:
        if line == '+#endif':
            break
        if not line.startswith('+'):
            raise AssertionError(f'Unexpected non-added line inside minimal TPM2 block: {line!r}')
        extracted.append(line[1:])
    return '\n'.join(extracted) + '\n'


class Tpm2MinimalTests(unittest.TestCase):
    def test_patch_uses_guest_csprng_and_has_no_bom(self):
        raw = PATCH.read_bytes()
        self.assertFalse(raw.startswith(b'\xef\xbb\xbf'), 'Patch file must not have a UTF-8 BOM')
        text = raw.decode('utf-8')
        self.assertIn('+#include "qemu/guest-random.h"', text)
        self.assertIn('qemu_guest_getrandom(', text)
        self.assertNotIn('(i * 131) ^ 0x5a', text)

    def test_minimal_tpm2_handler_behavior(self):
        patch_text = PATCH.read_text(encoding='utf-8')
        extracted = extract_tpm2_minimal_block(patch_text)

        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            (tmp_dir / 'tpm2_minimal.c').write_text(extracted, encoding='utf-8')
            binary = tmp_dir / 'tpm2_harness'
            subprocess.run(
                [
                    'cc',
                    '-std=c11',
                    '-Wall',
                    '-Wextra',
                    '-Werror',
                    '-I',
                    str(tmp_dir),
                    str(HARNESS),
                    '-o',
                    str(binary),
                ],
                check=True,
            )
            subprocess.run([str(binary)], check=True, timeout=15)


if __name__ == '__main__':
    unittest.main()
