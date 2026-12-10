"""Host-runnable security hardening verification suite for QEMU-HMOS.

Exercises production C++ helpers and functions from entry/src/main/cpp/
(qemu_wrapper.cpp, napi_init.cpp, vm_name_validation.h,
vnc_framebuffer_validation.h) and ArkTS storage validation from
entry/src/main/ets/utils/StoragePaths.ets.
"""
import json
import os
from pathlib import Path
import re
import resource
import shutil
import socket
import subprocess
import tempfile
import threading
import unittest

ROOT = Path(__file__).resolve().parents[1]
CPP = ROOT / "entry/src/main/cpp"
ETS = ROOT / "entry/src/main/ets"
NAPI_SOURCE = CPP / "napi_init.cpp"
WRAPPER_SOURCE = CPP / "qemu_wrapper.cpp"

resource.setrlimit(resource.RLIMIT_CORE, (0, 0))


def extract_function(source: str, signature_regex: str) -> str:
    match = re.search(signature_regex + r"\s*\{", source)
    if not match:
        raise AssertionError("Production function missing: " + signature_regex)
    tokens = r'//[^\n]*|/\*[\s\S]*?\*/|"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])*\''
    masked = re.sub(tokens, lambda item: " " * len(item.group()), source)
    depth = 0
    for offset in range(match.end() - 1, len(source)):
        if masked[offset] == "{":
            depth += 1
        elif masked[offset] == "}":
            depth -= 1
            if depth == 0:
                return source[match.start():offset + 1]
    raise AssertionError("Unclosed function: " + signature_regex)


def compile_and_run_cpp(source_text: str, *args: str, extra_flags=None) -> str:
    extra_flags = extra_flags or []
    with tempfile.TemporaryDirectory(prefix="aether-sec-") as directory:
        root = Path(directory)
        src = root / "test.cpp"
        binary = root / "test"
        src.write_text(source_text, encoding="utf-8")
        cmd = [
            "g++", "-std=c++17", "-pthread", "-Wall", "-Wextra",
            "-Wno-unused-function", "-I", str(CPP),
            *extra_flags, str(src), "-o", str(binary),
        ]
        subprocess.run(cmd, check=True)
        result = subprocess.run(
            [str(binary), *args],
            check=False,
            timeout=20,
            cwd=root,
            capture_output=True,
            text=True,
        )
        if result.returncode != 0:
            raise AssertionError(
                f"C++ test binary exited {result.returncode}:\n{result.stdout}{result.stderr}"
            )
        return result.stdout


class SecurityHardeningTests(unittest.TestCase):
    def test_1_loopback_vnc_and_hostfwd_bindings(self):
        """P0: Verify VNC and hostfwd default to 127.0.0.1 and reject unauthenticated external opt-in."""
        wrapper_src = WRAPPER_SOURCE.read_text(encoding="utf-8")

        # Prepare a testable copy of qemu_wrapper.cpp with captured monitor commands
        # and captured qemu_run_thread argv so we can run qemu_vm_start,
        # qemu_build_win11_args, qemu_start_vnc_server, qemu_forward_port, and build_qemu_command.
        hook_code = r'''
#include <cassert>
#include <vector>
#include <string>
static std::vector<std::string> g_captured_monitor_cmds;
static std::vector<std::string> g_captured_vm_start_args;
'''
        modified = wrapper_src
        # Intercept send_monitor_command to capture commands without needing a real socket
        modified = modified.replace(
            "static std::string send_monitor_command(const std::string& vm_name, const std::string& command) {",
            "static std::string send_monitor_command(const std::string& vm_name, const std::string& command) {\n"
            "    (void)vm_name;\n"
            "    g_captured_monitor_cmds.push_back(command);\n"
            "    return \"OK\";\n"
            "}\n"
            "static std::string unused_orig_send_monitor_command(const std::string& vm_name, const std::string& command) {",
            1,
        )
        # Intercept try_load_qemu_library and check_disk_space
        modified = modified.replace(
            "static bool try_load_qemu_library() {",
            "static bool try_load_qemu_library() { return true; }\n"
            "static bool unused_orig_try_load_qemu_library() {",
            1,
        )
        modified = modified.replace(
            "static bool check_disk_space(const std::string& path, size_t required_bytes) {",
            "static bool check_disk_space(const std::string& path, size_t required_bytes) { (void)path; (void)required_bytes; return true; }\n"
            "static bool unused_orig_check_disk_space(const std::string& path, size_t required_bytes) {",
            1,
        )
        # Intercept qemu_run_thread to capture args and mark state running
        modified = modified.replace(
            "static void qemu_run_thread(QemuVmInstance* instance, std::vector<std::string> args) {",
            "static void qemu_run_thread(QemuVmInstance* instance, std::vector<std::string> args) {\n"
            "    g_captured_vm_start_args = args;\n"
            "    instance->state = QEMU_VM_RUNNING;\n"
            "}\n"
            "static void unused_orig_qemu_run_thread(QemuVmInstance* instance, std::vector<std::string> args) {",
            1,
        )

        harness = hook_code + modified + r'''
int main() {
    // 1. qemu_vm_start -> verify loopback VNC and loopback hostfwd
    qemu_vm_config_t cfg{};
    cfg.name = "verify-loopback";
    cfg.arch_type = "aarch64";
    cfg.memory_mb = 2048;
    cfg.cpu_count = 2;
    qemu_vm_handle_t h = qemu_vm_create(&cfg);
    assert(h != nullptr);
    int rc = qemu_vm_start(h);
    assert(rc == 0);
    std::string vm_start_vnc;
    std::string vm_start_netdev;
    for (size_t i = 0; i + 1 < g_captured_vm_start_args.size(); ++i) {
        if (g_captured_vm_start_args[i] == "-vnc") vm_start_vnc = g_captured_vm_start_args[i + 1];
        if (g_captured_vm_start_args[i] == "-netdev") vm_start_netdev = g_captured_vm_start_args[i + 1];
    }
    assert(vm_start_vnc.rfind("127.0.0.1:", 0) == 0);
    assert(vm_start_netdev.find("hostfwd=tcp::") == std::string::npos);
    assert(vm_start_netdev.find("hostfwd=tcp:127.0.0.1:3390-:3389") != std::string::npos);
    assert(vm_start_netdev.find("hostfwd=tcp:127.0.0.1:5901-:5900") != std::string::npos);
    assert(vm_start_netdev.find("hostfwd=tcp:127.0.0.1:2222-:22") != std::string::npos);
    qemu_vm_destroy(h);

    // 2. build_qemu_command -> verify loopback VNC
    std::string built_cmd = build_qemu_command(&cfg);
    assert(built_cmd.find("-vnc 127.0.0.1:0,share=allow-exclusive") != std::string::npos);
    assert(built_cmd.find(" -vnc :") == std::string::npos);

    // 3. qemu_build_win11_args -> verify loopback VNC and hostfwd
    std::string win11_args = qemu_build_win11_args("win11-verify", 2048, "/tmp/disk.qcow2", "");
    assert(win11_args.find("-vnc 127.0.0.1:1") != std::string::npos);
    assert(win11_args.find("hostfwd=tcp::") == std::string::npos);
    assert(win11_args.find("hostfwd=tcp:127.0.0.1:3390-:3389") != std::string::npos);
    assert(win11_args.find("hostfwd=tcp:127.0.0.1:2222-:22") != std::string::npos);

    // 4. qemu_start_vnc_server & qemu_forward_port
    g_captured_monitor_cmds.clear();
    assert(qemu_start_vnc_server("mon-verify", 5901) == 0);
    assert(g_captured_monitor_cmds.size() == 1);
    assert(g_captured_monitor_cmds[0] == "change vnc 127.0.0.1:1");

    g_captured_monitor_cmds.clear();
    assert(qemu_forward_port("mon-verify", 3390, 3389) == 0);
    assert(g_captured_monitor_cmds.size() == 1);
    assert(g_captured_monitor_cmds[0] == "hostfwd_add tcp:127.0.0.1:3390-:3389");

    // 5. SanitizeAndValidateVncArg rules
    std::string out, err;
    assert(aether::SanitizeAndValidateVncArg("vnc=:1", false, out, err));
    assert(out == "127.0.0.1:1");
    assert(aether::SanitizeAndValidateVncArg("vnc=:1,websocket=5701", false, out, err));
    assert(out == "127.0.0.1:1");
    assert(aether::SanitizeAndValidateVncArg("vnc=127.0.0.1:2", false, out, err));
    assert(out == "127.0.0.1:2");
    assert(!aether::SanitizeAndValidateVncArg("vnc=0.0.0.0:1", false, out, err));
    assert(!aether::SanitizeAndValidateVncArg("vnc=0.0.0.0:1", true, out, err));
    assert(aether::SanitizeAndValidateVncArg("vnc=0.0.0.0:1,password=on", true, out, err));
    assert(out == "0.0.0.0:1,password=on");
    assert(aether::SanitizeAndValidateVncArg("vnc=0.0.0.0:1,tls-creds=vnc0", true, out, err));
    assert(out == "0.0.0.0:1,tls-creds=vnc0");
    assert(!aether::SanitizeAndValidateVncArg("vnc=192.168.1.10:1", false, out, err));

    std::cout << "PASS P0 loopback VNC and hostfwd bindings\n";
    return 0;
}
'''
        out = compile_and_run_cpp(harness, extra_flags=["-ldl", "-Wno-unused-parameter"])
        self.assertIn("PASS P0 loopback VNC and hostfwd bindings", out)

        # Verify ArkTS defaults contain no wildcard VNC bindings
        for rel in ("pages/Index.ets", "managers/QemuVMManager.ets", "pages/VMs.ets"):
            content = (ETS / rel).read_text(encoding="utf-8")
            self.assertNotIn("vnc=0.0.0.0:", content, f"Wildcard VNC found in {rel}")
            self.assertNotIn("vnc=:1", content, f"Hostless VNC found in {rel}")

    def test_2_qmp_json_escaping_and_screenshot_validation(self):
        """P1: Verify TakeScreenshotViaQmp escapes JSON and rejects QMP injection/traversal."""
        napi_src = NAPI_SOURCE.read_text(encoding="utf-8")
        take_fn = extract_function(
            napi_src,
            r"static bool TakeScreenshotViaQmp\(const std::string& vmName, const std::string& outputPath\)",
        )

        with tempfile.TemporaryDirectory(prefix="aether-qmp-") as tmpdir:
            base_dir = Path(tmpdir) / "vms"
            vm_dir = base_dir / "test-vm"
            vm_dir.mkdir(parents=True)
            sock_path = vm_dir / "qmp.sock"

            captured_payloads = []
            server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            server.bind(str(sock_path))
            server.listen(4)
            server.settimeout(5.0)
            stop_server = threading.Event()

            def serve():
                while not stop_server.is_set():
                    try:
                        conn, _ = server.accept()
                    except socket.timeout:
                        continue
                    except OSError:
                        break
                    with conn:
                        conn.settimeout(2.0)
                        conn.sendall(b'{"QMP": {"version": {"qemu": {"major": 9}}}}\n')
                        cap = conn.recv(4096)
                        conn.sendall(b'{"return": {}}\n')
                        cmd = conn.recv(4096)
                        captured_payloads.append(cmd.decode("utf-8", errors="replace"))
                        conn.sendall(b'{"return": {}}\n')

            t = threading.Thread(target=serve, daemon=True)
            t.start()

            # Redirect kVmStorageBaseDir to our temp base_dir in the test harness
            test_take_fn = take_fn.replace(
                "aether::kVmStorageBaseDir",
                f'std::string("{base_dir}")',
            )

            cpp_code = f'''
#include "vm_name_validation.h"
#include <cassert>
#include <cstring>
#include <iostream>
#include <string>
#include <sys/socket.h>
#include <sys/time.h>
#include <sys/un.h>
#include <unistd.h>

static void HilogPrint(const std::string&) {{}}

{test_take_fn}

int main() {{
    // 1. Direct JsonEscape unit checks
    std::string esc = aether::JsonEscape("/tmp/a.ppm\\"}}\\n{{\\"execute\\":\\"query-version\\"}}");
    assert(esc.find("\\"") == std::string::npos || esc.find("\\\\\\"") != std::string::npos);
    assert(esc.find('\\n') == std::string::npos);
    assert(esc.find("\\\\n") != std::string::npos);
    assert(aether::JsonEscape(std::string(1, '\\x01')) == "\\\\u0001");

    // 2. Injection payload must be rejected before connecting to socket
    const std::string inert = "/tmp/a.ppm\\"}}\\n{{\\"execute\\":\\"query-version\\"}}";
    assert(!TakeScreenshotViaQmp("test-vm", inert));
    assert(!TakeScreenshotViaQmp("test-vm", "{base_dir}/test-vm/../../outside.ppm"));
    assert(!TakeScreenshotViaQmp("../escape", "{base_dir}/test-vm/preview.ppm"));
    assert(!TakeScreenshotViaQmp("test-vm", "{base_dir}/test-vm/a\\nb.ppm"));

    // 3. Valid contained path must succeed and send exactly 1 JSON screendump object
    assert(TakeScreenshotViaQmp("test-vm", "{base_dir}/test-vm/preview.ppm"));

    std::cout << "PASS P1 QMP JSON escaping and screenshot validation\\n";
    return 0;
}}
'''
            try:
                out = compile_and_run_cpp(cpp_code)
                self.assertIn("PASS P1 QMP JSON escaping and screenshot validation", out)
            finally:
                stop_server.set()
                server.close()
                t.join(timeout=2.0)

            # Verify only the single valid screendump reached the mock QMP socket
            self.assertEqual(len(captured_payloads), 1)
            raw = captured_payloads[0]
            decoder = json.JSONDecoder()
            objs, idx = [], 0
            while idx < len(raw):
                while idx < len(raw) and raw[idx].isspace():
                    idx += 1
                if idx >= len(raw):
                    break
                obj, idx = decoder.raw_decode(raw, idx)
                objs.append(obj)
            self.assertEqual(len(objs), 1)
            self.assertEqual(objs[0]["execute"], "screendump")
            self.assertEqual(objs[0]["arguments"]["filename"], f"{base_dir}/test-vm/preview.ppm")

    def test_3_no_shell_injection_in_tpm_uefi_and_disk_resize(self):
        """P1: Verify qemu_setup_tpm and qemu_setup_uefi use POSIX APIs and block command injection."""
        wrapper_src = WRAPPER_SOURCE.read_text(encoding="utf-8")
        tpm_fn = extract_function(
            wrapper_src,
            r"int qemu_setup_tpm\(const char\* vm_name, tpm_setup_result_t\* result\)",
        )
        uefi_fn = extract_function(
            wrapper_src,
            r"int qemu_setup_uefi\(const char\* vm_name, uefi_setup_result_t\* result\)",
        )
        strip_comments = lambda code: re.sub(r"//[^\n]*|/\*[\s\S]*?\*/", "", code)
        self.assertNotIn("system(", strip_comments(tpm_fn), "qemu_setup_tpm must not call system()")
        self.assertNotIn("system(", strip_comments(uefi_fn), "qemu_setup_uefi must not call system()")

        napi_src = NAPI_SOURCE.read_text(encoding="utf-8")
        resize_fn = extract_function(
            napi_src,
            r"static napi_value QemuImgResizeDisk\(napi_env env, napi_callback_info info\)",
        )
        self.assertNotIn("system(", strip_comments(resize_fn), "QemuImgResizeDisk must not call system()")
        self.assertIn("IsValidVmName", resize_fn)

        with tempfile.TemporaryDirectory(prefix="aether-cmdi-") as tmpdir:
            root = Path(tmpdir)
            vm_data = root / "vm_data"
            canary_tpm = root / "canary_tpm"
            canary_uefi = root / "canary_uefi"

            test_wrapper = wrapper_src.replace(
                '"/data/storage/el1/bundle/vm_data"',
                f'"{vm_data}"',
            )

            harness = test_wrapper + f'''
#include <cassert>
#include <filesystem>

int main() {{
    const std::string canary_tpm = "{canary_tpm}";
    const std::string canary_uefi = "{canary_uefi}";

    // Malicious shell injection payloads must be rejected without creating canary files
    std::string tpm_input = "win11; touch " + canary_tpm + "; #";
    tpm_setup_result_t tpm_res{{}};
    assert(qemu_setup_tpm(tpm_input.c_str(), &tpm_res) == -1);
    assert(tpm_res.success == 0);
    assert(!std::filesystem::exists(canary_tpm));

    std::string uefi_input = "win11; touch " + canary_uefi + "; #";
    uefi_setup_result_t uefi_res{{}};
    assert(qemu_setup_uefi(uefi_input.c_str(), &uefi_res) == -1);
    assert(uefi_res.success == 0);
    assert(!std::filesystem::exists(canary_uefi));

    // Valid VM name must succeed using POSIX mkdir + 1 MiB zero-fill fallback
    tpm_setup_result_t good_tpm{{}};
    assert(qemu_setup_tpm("Windows11-ARM", &good_tpm) == 0);
    assert(good_tpm.success == 1);
    assert(std::filesystem::is_directory("{vm_data}/Windows11-ARM/tpm"));

    uefi_setup_result_t good_uefi{{}};
    assert(qemu_setup_uefi("Windows11-ARM", &good_uefi) == 0);
    assert(good_uefi.success == 1);
    assert(std::filesystem::exists("{vm_data}/Windows11-ARM/OVMF_VARS.fd"));
    assert(std::filesystem::file_size("{vm_data}/Windows11-ARM/OVMF_VARS.fd") == 1024ULL * 1024ULL);

    std::cout << "PASS P1 TPM/UEFI POSIX APIs and command injection blocked\\n";
    return 0;
}}
'''
            out = compile_and_run_cpp(harness, extra_flags=["-ldl", "-Wno-unused-parameter"])
            self.assertIn("PASS P1 TPM/UEFI POSIX APIs and command injection blocked", out)
            self.assertFalse(canary_tpm.exists())
            self.assertFalse(canary_uefi.exists())

    def test_4_vm_name_validation_and_path_containment_cpp(self):
        """P2: Verify C++ validator and qemu_wrapper log APIs block path traversal."""
        wrapper_src = WRAPPER_SOURCE.read_text(encoding="utf-8")

        with tempfile.TemporaryDirectory(prefix="aether-trav-") as tmpdir:
            root = Path(tmpdir)
            logs_dir = root / "qemu/logs"
            logs_dir.mkdir(parents=True)
            benign_log = logs_dir / "benign-vm.log"
            benign_log.write_text("line1\nline2\n", encoding="utf-8")
            canary = root / "canary_outside_logs.log"
            canary.write_text("DO_NOT_TOUCH\n", encoding="utf-8")

            test_wrapper = wrapper_src.replace(
                '"/data/storage/el2/base/files/qemu/logs"',
                f'"{logs_dir}"',
            )

            harness = test_wrapper + f'''
#include <cassert>
#include <fstream>
#include <sstream>

int main() {{
    // Validator unit checks
    assert(aether::IsValidVmName("benign-vm"));
    assert(aether::IsValidVmName("ubuntu_24.04"));
    assert(!aether::IsValidVmName(""));
    assert(!aether::IsValidVmName("."));
    assert(!aether::IsValidVmName(".."));
    assert(!aether::IsValidVmName("../../canary_outside_logs"));
    assert(!aether::IsValidVmName("a/b"));
    assert(!aether::IsValidVmName("a\\\\b"));
    assert(!aether::IsValidVmName("vm name"));
    assert(!aether::IsValidVmName(std::string(65, 'a')));
    assert(!aether::IsValidVmName(std::string("bad\\0name", 8)));

    // Benign VM log read succeeds
    char* benign_logs[16] = {{nullptr}};
    int benign_count = 0;
    int benign_rc = qemu_get_vm_logs("benign-vm", benign_logs, &benign_count);
    assert(benign_rc == 0);
    assert(benign_count == 2);
    for (int i = 0; i < benign_count; ++i) free(benign_logs[i]);

    // Traversal VM is rejected and external canary remains untouched
    const char* traversal_vm = "../../canary_outside_logs";
    char* logs[16] = {{nullptr}};
    int line_count = 99;
    int get_rc = qemu_get_vm_logs(traversal_vm, logs, &line_count);
    assert(get_rc == -1 && line_count == 0);

    int clear_rc = qemu_clear_vm_logs(traversal_vm);
    assert(clear_rc == -1);

    qemu_append_log(traversal_vm, "TRAVERSAL_APPEND_MARKER");

    std::ifstream in("{canary}");
    std::ostringstream ss;
    ss << in.rdbuf();
    assert(ss.str() == "DO_NOT_TOUCH\\n");

    std::cout << "PASS P2 C++ VM name validation and path containment\\n";
    return 0;
}}
'''
            out = compile_and_run_cpp(harness, extra_flags=["-ldl", "-Wno-unused-parameter"])
            self.assertIn("PASS P2 C++ VM name validation and path containment", out)

    def test_4b_storage_paths_arkts_validation(self):
        """P2: Verify StoragePaths.ets rejects traversal before calling @ohos.file.fs."""
        node = shutil.which("node")
        self.assertIsNotNone(node, "Node 22.6+ is required for TypeScript stripping")

        src = (ETS / "utils/StoragePaths.ets").read_text(encoding="utf-8")
        # Strip OHOS module imports and replace with tracking mocks
        stripped = re.sub(r"^import .*$", "", src, flags=re.MULTILINE)
        fixture = r'''
import assert from 'node:assert/strict';

let fsCalls = 0;
const fs = {
  access: async () => { fsCalls++; },
  stat: async () => { fsCalls++; return { size: 0 }; },
  rmdir: async () => { fsCalls++; },
  unlink: async () => { fsCalls++; },
  listFile: async () => { fsCalls++; return []; },
  copyFile: async () => { fsCalls++; },
  mkdir: async () => { fsCalls++; },
};
const hilog = {
  info: (..._: unknown[]) => {},
  warn: (..._: unknown[]) => {},
  error: (..._: unknown[]) => {},
};
namespace common { export interface Context { filesDir: string } }
const abilityAccessCtrl = {};
const bundleManager = {};
type Permissions = string;

''' + stripped + r'''

// Valid names work
assert.equal(StoragePaths.isValidVmName('Ubuntu-24.04'), true);
assert.equal(StoragePaths.isValidVmName('win11_arm'), true);
assert.equal(StoragePaths.getVmDir('Ubuntu-24.04'), '/data/storage/el2/base/haps/entry/files/vms/Ubuntu-24.04');

// Invalid / traversal names rejected before any fs call
const invalidNames = ['', '.', '..', '../escape', '../../canary_outside_logs', 'a/b', 'a\\b', 'bad name', 'a'.repeat(65)];
for (const bad of invalidNames) {
  assert.equal(StoragePaths.isValidVmName(bad), false, `expected invalid: ${bad}`);
  assert.throws(() => StoragePaths.getVmDir(bad));
  assert.throws(() => StoragePaths.getVmSharedDir(bad));
  const exportRes = await StoragePaths.exportVmLog({ filesDir: '/tmp' }, bad);
  assert.equal(exportRes.ok, false);
  const delRes = await StoragePaths.deleteVmFiles(bad);
  assert.equal(delRes, false);
  const integRes = await StoragePaths.checkVmIntegrity(bad);
  assert.equal(integRes.hasDir, false);
}
assert.equal(fsCalls, 0, 'StoragePaths must never invoke @ohos.file.fs for invalid VM names');
console.log('PASS P2 ArkTS StoragePaths validation');
'''
        with tempfile.TemporaryDirectory(prefix="aether-storage-") as directory:
            path = Path(directory) / "storage.test.mts"
            path.write_text(fixture, encoding="utf-8")
            result = subprocess.run(
                [node, "--experimental-strip-types", str(path)],
                capture_output=True,
                text=True,
                timeout=30,
            )
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertIn("PASS P2 ArkTS StoragePaths validation", result.stdout)

    def test_5_vnc_framebuffer_validation_and_callbacks(self):
        """P2: Verify VNC framebuffer dimension bounds, overflow safety, and callback exception guards."""
        napi_src = NAPI_SOURCE.read_text(encoding="utf-8")
        malloc_fn = extract_function(napi_src, r"static rfbBool VncMallocFB\(rfbClient\* cl\)")
        update_fn = extract_function(
            napi_src,
            r"static void VncGotUpdate\(rfbClient\* cl, int x, int y, int w, int h\)",
        )

        cpp_code = f'''
#include "vnc_framebuffer_validation.h"
#include <atomic>
#include <cassert>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <iostream>
#include <mutex>
#include <new>
#include <string>
#include <vector>

using rfbBool = int8_t;
static constexpr rfbBool TRUE = 1;
static constexpr rfbBool FALSE = 0;

struct rfbPixelFormat {{
    uint8_t bitsPerPixel;
    uint8_t depth;
    uint8_t bigEndian;
    uint8_t trueColour;
    uint16_t redMax, greenMax, blueMax;
    uint8_t redShift, greenShift, blueShift;
}};

struct rfbClient {{
    rfbPixelFormat format;
    int width = 0;
    int height = 0;
    uint8_t* frameBuffer = nullptr;
    void* clientData = nullptr;
}};

struct VncSession {{
    int width = 0;
    int height = 0;
    int allocated_fb_w = 0;
    int allocated_fb_h = 0;
    size_t allocated_fb_bytes = 0;
    std::vector<uint8_t> frame;
    uint32_t seq = 0;
    bool dirty = false;
    std::mutex mtx;
}};

static int g_vnc_clientdata_tag = 0;
static int g_update_requests = 0;

static void* rfbClientGetClientData(rfbClient* cl, void*) {{ return cl ? cl->clientData : nullptr; }}
static void SendFramebufferUpdateRequest(rfbClient*, int, int, int, int, rfbBool) {{ g_update_requests++; }}
static void HilogPrint(const std::string&) {{}}

{malloc_fn}
{update_fn}

int main() {{
    // 1. Pure helper boundary tests
    size_t bytes = 0;
    assert(!aether::ComputeVncFramebufferBytes(0, 0, bytes));
    assert(!aether::ComputeVncFramebufferBytes(-1, 100, bytes));
    assert(!aether::ComputeVncFramebufferBytes(100, -1, bytes));
    assert(!aether::ComputeVncFramebufferBytes(65535, 65535, bytes));
    assert(!aether::ComputeVncFramebufferBytes(32768, 32768, bytes));
    assert(!aether::ComputeVncFramebufferBytes(8193, 1, bytes));
    assert(!aether::ComputeVncFramebufferBytes(8192, 8192, bytes)); // 256 MiB > 128 MiB cap

    assert(aether::ComputeVncFramebufferBytes(1920, 1080, bytes));
    assert(bytes == 1920ULL * 1080ULL * 4ULL);
    assert(aether::ComputeVncFramebufferBytes(3840, 2160, bytes));
    assert(bytes == 3840ULL * 2160ULL * 4ULL);
    assert(aether::ComputeVncFramebufferBytes(7680, 4320, bytes));
    assert(bytes == 7680ULL * 4320ULL * 4ULL);
    assert(aether::ComputeVncFramebufferBytes(8192, 4096, bytes));
    assert(bytes == 128ULL * 1024ULL * 1024ULL);

    // 2. Callback tests: valid allocation -> invalid DesktopSize preserves old buffer
    VncSession session;
    rfbClient cl{{}};
    cl.clientData = &session;
    cl.width = 64;
    cl.height = 32;
    assert(VncMallocFB(&cl) == TRUE);
    uint8_t* originalFb = cl.frameBuffer;
    assert(originalFb != nullptr);
    assert(session.allocated_fb_bytes == 64ULL * 32ULL * 4ULL);

    // Malicious resize attempt must fail without freeing existing frameBuffer
    cl.width = 65535;
    cl.height = 65535;
    assert(VncMallocFB(&cl) == FALSE);
    assert(cl.frameBuffer == originalFb);
    assert(session.width == 64 && session.height == 32);

    // VncGotUpdate with invalid dimensions must return early without requesting next frame
    g_update_requests = 0;
    VncGotUpdate(&cl, 0, 0, 65535, 65535);
    assert(g_update_requests == 0);

    // VncGotUpdate with mismatched (valid) dimensions must also return early
    cl.width = 128;
    cl.height = 64;
    VncGotUpdate(&cl, 0, 0, 128, 64);
    assert(g_update_requests == 0);

    // VncGotUpdate with matching valid dimensions succeeds
    cl.width = 64;
    cl.height = 32;
    VncGotUpdate(&cl, 0, 0, 64, 32);
    assert(g_update_requests == 1);
    assert(session.seq == 1 && session.dirty);

    free(cl.frameBuffer);
    std::cout << "PASS P2 VNC framebuffer validation and callback guards\\n";
    return 0;
}}
'''
        out = compile_and_run_cpp(cpp_code)
        self.assertIn("PASS P2 VNC framebuffer validation and callback guards", out)


if __name__ == "__main__":
    unittest.main()
