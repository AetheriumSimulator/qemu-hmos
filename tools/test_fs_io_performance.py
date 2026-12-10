"""Execute production FirmwareManager, KeymapsManager, StoragePaths, and Index
methods with mocked @ohos.* APIs to verify parallel I/O and in-memory memoization.

Node strips TypeScript annotations; this is behavioral coverage, not an ArkTS SDK build.
"""
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]


def extract_index_method(source: str, name: str) -> str:
    match = re.search(
        r"^  private (?:async )?" + name + r"\([^\n]*\{\n.*?^  }$",
        source,
        re.MULTILINE | re.DOTALL,
    )
    if not match:
        raise AssertionError(f"Production Index method missing: {name}")
    return match.group()


def rewrite_imports(source: str, replacements: dict[str, str]) -> str:
    for original, replacement in replacements.items():
        if original not in source:
            raise AssertionError(f"Expected import not found: {original}")
        source = source.replace(original, replacement, 1)
    return source


def prepare_workspace(root: Path) -> None:
    fw_src = (ROOT / "entry/src/main/ets/utils/FirmwareManager.ets").read_text(encoding="utf-8")
    fw_src = rewrite_imports(
        fw_src,
        {
            "import fs from '@ohos.file.fs'": "import { fs } from './platform.mjs'",
            "import common from '@ohos.app.ability.common'": "",
            "import hilog from '@ohos.hilog'": "import { hilog } from './platform.mjs'",
        },
    )
    (root / "FirmwareManager.ts").write_text(fw_src, encoding="utf-8")

    km_src = (ROOT / "entry/src/main/ets/utils/KeymapsManager.ets").read_text(encoding="utf-8")
    km_src = rewrite_imports(
        km_src,
        {
            "import fs from '@ohos.file.fs'": "import { fs } from './platform.mjs'",
            "import common from '@ohos.app.ability.common'": "",
            "import hilog from '@ohos.hilog'": "import { hilog } from './platform.mjs'",
        },
    )
    (root / "KeymapsManager.ts").write_text(km_src, encoding="utf-8")

    sp_src = (ROOT / "entry/src/main/ets/utils/StoragePaths.ets").read_text(encoding="utf-8")
    sp_src = rewrite_imports(
        sp_src,
        {
            "import fs from '@ohos.file.fs'": "import { fs } from './platform.mjs'",
            "import hilog from '@ohos.hilog'": "import { hilog } from './platform.mjs'",
            "import common from '@ohos.app.ability.common'": "",
            "import abilityAccessCtrl, { Permissions } from '@ohos.abilityAccessCtrl'":
                "import { abilityAccessCtrl } from './platform.mjs'\ntype Permissions = string",
            "import bundleManager from '@ohos.bundle.bundleManager'":
                "import { bundleManager } from './platform.mjs'",
        },
    )
    (root / "StoragePaths.ts").write_text(sp_src, encoding="utf-8")

    index_src = (ROOT / "entry/src/main/ets/pages/Index.ets").read_text(encoding="utf-8")
    # Extract production methods from Index.ets
    open_sheet = extract_index_method(index_src, "openSheet")
    refresh_km = extract_index_method(index_src, "refreshKeymapsAvailability")
    export_logs = extract_index_method(index_src, "exportLogs")
    start_vm = extract_index_method(index_src, "startVM")
    # Truncate startVM right after the ISO/prereq section (before VNC/QEMU native launch)
    # so the test executes the exact production prerequisite orchestration without native QEMU.
    marker = "      // 根据启动模式配置 QEMU 参数"
    if marker not in start_vm:
        raise AssertionError("Expected QEMU config marker in Index.startVM")
    start_vm_prefix = start_vm.split(marker, 1)[0] + """      vm.status = 'running'
    } catch (e) {
      this.errorMessage = (e as Error).message
      vm.status = 'failed'
    } finally {
      this.isLoading = false
    }
  }"""

    harness = f"""
import {{ fs, hilog, promptAction }} from './platform.mjs'
import type {{ VmLogExportResult }} from './StoragePaths.ts'

type SheetType = 'none' | 'startMode' | 'wizard' | 'console'
type VMStatus = string
type VMMeta = {{ name: string; status: VMStatus; config: {{ isoPath: string }} }}
namespace common {{ export type UIAbilityContext = any }}

export function createIndexHarness(
  ctx: any,
  FirmwareManager: any,
  KeymapsManager: any,
  StoragePaths: any
) {{
  const getContext = (_self: any) => ctx
  class IndexHarness {{
    vms: VMMeta[] = []
    isLoading: boolean = false
    errorMessage: string = ''
    currentSheet: SheetType = 'none'
    sheetVisible: boolean = false
    keymapsAvailable: boolean = true
    openWizard(): void {{}}
    closeSheet(): void {{ this.sheetVisible = false; this.currentSheet = 'none' }}
    async saveAllVMs(): Promise<void> {{}}
{export_logs}
{open_sheet}
{refresh_km}
{start_vm_prefix}
  }}
  return new IndexHarness()
}}
"""
    (root / "IndexHarness.ts").write_text(harness, encoding="utf-8")

    for name in ("platform.mjs", "fs_io.test.mjs", "benchmark.mjs"):
        shutil.copyfile(ROOT / "tools/tests/fs_io" / name, root / name)


class FsIoPerformanceTests(unittest.TestCase):
    def test_parallel_fs_io_and_memoization(self):
        node = shutil.which("node")
        self.assertIsNotNone(node, "Node 22.6+ is required for TypeScript stripping")
        version = subprocess.check_output([node, "--version"], text=True).strip()
        parts = tuple(int(v) for v in version.lstrip("v").split(".")[:2])
        self.assertGreaterEqual(parts, (22, 6))

        with tempfile.TemporaryDirectory(prefix="aether-fs-io-") as tmp:
            root = Path(tmp)
            prepare_workspace(root)
            res = subprocess.run(
                [node, "--experimental-strip-types", "--test", str(root / "fs_io.test.mjs")],
                capture_output=True,
                text=True,
                timeout=60,
            )
            self.assertEqual(res.returncode, 0, res.stdout + res.stderr)
            print(res.stdout, end="")


if __name__ == "__main__":
    unittest.main()
