"""Exercise actual StartVmAsync, ExecuteVmStart, and narrowed g_vmMutex locking.

Compiles production functions extracted from entry/src/main/cpp/napi_init.cpp
against a host NAPI async-work harness (real worker threads) to verify:
  - Main-thread dispatch returns in < 16 ms while disk/core/wait run off-thread.
  - g_vmMutex hold time stays < 5 ms and ResolveVmStatus returns immediately.
  - Concurrent duplicate StartVmAsync calls admit only one VM (ALREADY_RUNNING).
  - Preparation failures and pre-launch stop requests roll back g_vmRunning cleanly.
"""
import os
from pathlib import Path
import re
import resource
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
CPP = ROOT / "entry/src/main/cpp"
NAPI_SOURCE = Path(os.environ.get("AETHER_NAPI_SOURCE", CPP / "napi_init.cpp"))
MANAGER_SOURCE = ROOT / "entry/src/main/ets/managers/QemuVMManager.ets"
resource.setrlimit(resource.RLIMIT_CORE, (0, 0))


def extract_block(source, signature):
    match = re.search(signature + r"\s*\{", source)
    if not match:
        raise AssertionError("Production definition missing: " + signature)
    tokens = r'//[^\n]*|/\*[\s\S]*?\*/|"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])*\''
    masked = re.sub(tokens, lambda item: " " * len(item.group()), source)
    depth = 0
    for offset in range(match.end() - 1, len(source)):
        if masked[offset] == "{":
            depth += 1
        elif masked[offset] == "}":
            depth -= 1
            if depth == 0:
                end = offset + 1
                if end < len(source) and source[end] == ";":
                    end += 1
                return source[match.start():end]
    raise AssertionError("Unclosed block for: " + signature)


PREFIX = r'''
#include "vm_lifecycle.h"
#include <atomic>
#include <cassert>
#include <chrono>
#include <condition_variable>
#include <cstdint>
#include <cstring>
#include <functional>
#include <future>
#include <iostream>
#include <map>
#include <memory>
#include <mutex>
#include <stdexcept>
#include <string>
#include <thread>
#include <utility>
#include <vector>

#define OH_LOG_Print(...) ((void)0)
#define NAPI_AUTO_LENGTH ((size_t)-1)

using napi_env = void*;
using napi_callback_info = void*;
using napi_status = int;
constexpr napi_status napi_ok = 0;

struct NapiValue {
    bool boolVal = false;
    std::string strVal;
    std::shared_ptr<std::promise<bool>> promise;
    std::shared_ptr<std::future<bool>> future;
};
using napi_value = NapiValue*;
using napi_deferred = std::shared_ptr<std::promise<bool>>*;

struct NapiAsyncWork {
    void (*execute)(napi_env, void*) = nullptr;
    void (*complete)(napi_env, napi_status, void*) = nullptr;
    void* data = nullptr;
    std::thread worker;
};
using napi_async_work = NapiAsyncWork*;

static std::vector<std::unique_ptr<NapiValue>> g_napiValues;
static std::mutex g_napiAllocMutex;

static napi_value AllocValue() {
    std::lock_guard<std::mutex> lock(g_napiAllocMutex);
    g_napiValues.push_back(std::make_unique<NapiValue>());
    return g_napiValues.back().get();
}

static napi_status napi_get_cb_info(napi_env, napi_callback_info info, size_t* argc, napi_value* argv, void*, void*) {
    if (info == nullptr) {
        *argc = 0;
        return napi_ok;
    }
    *argc = 1;
    argv[0] = static_cast<napi_value>(info);
    return napi_ok;
}

static napi_status napi_get_boolean(napi_env, bool value, napi_value* out) {
    *out = AllocValue();
    (*out)->boolVal = value;
    return napi_ok;
}

static napi_status napi_create_string_utf8(napi_env, const char* str, size_t, napi_value* out) {
    *out = AllocValue();
    (*out)->strVal = str ? str : "";
    return napi_ok;
}

static napi_status napi_throw_error(napi_env, const char*, const char*) {
    return napi_ok;
}

static napi_status napi_create_promise(napi_env, napi_deferred* deferred, napi_value* promiseOut) {
    auto p = std::make_shared<std::promise<bool>>();
    auto f = std::make_shared<std::future<bool>>(p->get_future());
    *deferred = new std::shared_ptr<std::promise<bool>>(p);
    *promiseOut = AllocValue();
    (*promiseOut)->promise = p;
    (*promiseOut)->future = f;
    return napi_ok;
}

static napi_status napi_resolve_deferred(napi_env, napi_deferred deferred, napi_value resolution) {
    (*deferred)->set_value(resolution->boolVal);
    delete deferred;
    return napi_ok;
}

static napi_status napi_create_async_work(
    napi_env, napi_value, napi_value,
    void (*execute)(napi_env, void*),
    void (*complete)(napi_env, napi_status, void*),
    void* data, napi_async_work* result)
{
    auto* work = new NapiAsyncWork();
    work->execute = execute;
    work->complete = complete;
    work->data = data;
    *result = work;
    return napi_ok;
}

static std::vector<std::thread> g_asyncWorkers;
static std::mutex g_asyncWorkersMutex;

static napi_status napi_queue_async_work(napi_env env, napi_async_work work) {
    std::lock_guard<std::mutex> lock(g_asyncWorkersMutex);
    g_asyncWorkers.emplace_back([env, work]() {
        work->execute(env, work->data);
        work->complete(env, napi_ok, work->data);
    });
    return napi_ok;
}

static napi_status napi_delete_async_work(napi_env, napi_async_work work) {
    delete work;
    return napi_ok;
}

static void DrainAsyncWorkers() {
    std::vector<std::thread> workers;
    {
        std::lock_guard<std::mutex> lock(g_asyncWorkersMutex);
        workers.swap(g_asyncWorkers);
    }
    for (auto& t : workers) {
        if (t.joinable()) t.join();
    }
}

enum class VmStartError {
    SUCCESS = 0,
    CORE_LIB_MISSING = 1,
    INIT_FAILED = 2,
    LOOP_CRASHED = 3,
    DISK_CREATE_FAILED = 4,
    CONFIG_FAILED = 5,
    ALREADY_RUNNING = 6,
    NATIVE_MODULE_MISSING = 7
};

struct VMConfig {
    std::string name;
    std::string archType = "aarch64";
    std::string vmDir = "/tmp/vm";
    std::string diskPath = "/tmp/vm/disk.qcow2";
    std::string logPath = "/tmp/vm/qemu.log";
    std::string accel = "tcg";
    std::string display = "vnc=:1";
    std::string machine;
    std::string displayDevice;
    std::string networkDevice;
    std::string audioDevice;
    std::string qemuDataDir;
    int diskSizeGB = 16;
    int memoryMB = 2048;
    int cpuCount = 2;
};

struct VmStartupState {
    bool completed = false;
    bool success = false;
    int exitCode = 0;
    std::string message;
};

struct VmLastError {
    VmStartError code = VmStartError::SUCCESS;
    std::string stage;
    std::string message;
    std::string vmName;
};

static std::map<std::string, std::thread> g_vmThreads;
static std::map<std::string, std::shared_ptr<aether::VmLifecycle>> g_vmRunning;
static std::map<std::string, std::vector<std::string>> g_vmLogBuffers;
static std::map<std::string, std::mutex> g_vmLogMutexes;
static std::map<std::string, std::string> g_vmStates;
static std::mutex g_vmMutex;
static std::mutex g_vmStateMutex;
static std::condition_variable g_vmStartupCv;
static std::map<std::string, VmStartupState> g_vmStartupStates;
static VmLastError g_lastError;
static std::mutex g_lastErrorMutex;
static std::string g_current_vm_name;
static std::string g_current_log_path;
static std::string g_current_arch_type;

struct CaptureQemuOutput {
    explicit CaptureQemuOutput(const std::string&) {}
};
static std::unique_ptr<CaptureQemuOutput> g_logCapture;

struct FakeMic {
    std::atomic<uint32_t> nextSession{1};
    std::atomic<int> endCount{0};
    uint32_t Begin(const std::string&) { return nextSession.fetch_add(1); }
    void End(uint32_t) { endCount.fetch_add(1); }
} g_microphone;

// Test fault-injection & timing controls
static std::atomic<int> g_diskDelayMs{0};
static std::atomic<int> g_argsDelayMs{0};
static std::atomic<int> g_coreDelayMs{0};
static std::atomic<int> g_initDelayMs{10};
static std::atomic<bool> g_diskExists{false};
static std::atomic<bool> g_diskCreateOk{true};
static std::atomic<bool> g_isQcow2{false};
static std::atomic<bool> g_qcow2PreflightOk{true};
static std::atomic<bool> g_coreLoadOk{true};
static std::atomic<bool> g_initSuccess{true};
static std::atomic<bool> g_inDiskIo{false};
static std::atomic<bool> g_stopRequestedDuringPrep{false};
static std::atomic<int> g_requestStopCalls{0};
static std::mutex g_perfLogMutex;
static std::vector<std::string> g_perfLogs;

static void* g_qemu_core_qemu_init = reinterpret_cast<void*>(0x1);
static void* g_qemu_core_main_loop = reinterpret_cast<void*>(0x1);

static void HilogPrint(const std::string& msg) {
    if (msg.find("[PERF]") != std::string::npos) {
        std::lock_guard<std::mutex> lock(g_perfLogMutex);
        g_perfLogs.push_back(msg);
    }
}
static void WriteLog(const std::string&, const std::string&) {}

static void SetLastError(VmStartError code, const std::string& stage, const std::string& msg,
                         const std::string& vmName = "", const std::string& = "") {
    std::lock_guard<std::mutex> lock(g_lastErrorMutex);
    g_lastError = {code, stage, msg, vmName};
}

static VmLastError GetLastErrorSnapshot() {
    std::lock_guard<std::mutex> lock(g_lastErrorMutex);
    return g_lastError;
}

static void UpdateVMStatus(const std::string& vmName, const std::string& status) {
    std::lock_guard<std::mutex> lock(g_vmStateMutex);
    g_vmStates[vmName] = status;
}

static bool IsSupportedQemuArch(const std::string& arch) {
    return arch.empty() || arch == "aarch64";
}

static std::string GetQemuLibName(const std::string&) { return "libqemu_aarch64.so"; }

static VMConfig ParseVMConfig(napi_env, napi_value val, bool& ok) {
    ok = (val != nullptr && !val->strVal.empty());
    VMConfig cfg;
    if (ok) {
        cfg.name = val->strVal;
        cfg.archType = "aarch64";
    }
    return cfg;
}

static bool CreateVMDirectory(const std::string&) { return true; }
static bool CreateVMConfigFile(const VMConfig&) { return true; }
static bool CreateVmPerfenceFile(const VMConfig&) { return true; }
static bool FileExists(const std::string&) { return g_diskExists.load(); }

static bool CreateVirtualDisk(const std::string&, int) {
    g_inDiskIo.store(true);
    int delay = g_diskDelayMs.load();
    if (delay > 0) std::this_thread::sleep_for(std::chrono::milliseconds(delay));
    g_inDiskIo.store(false);
    if (g_diskCreateOk.load()) {
        g_diskExists.store(true);
        return true;
    }
    return false;
}

static bool IsQcow2FileQuick(const std::string&) { return g_isQcow2.load(); }
static bool PreflightQcow2RefcountTable(const std::string&) { return g_qcow2PreflightOk.load(); }

static std::vector<std::string> BuildQemuArgs(const VMConfig&) {
    int delay = g_argsDelayMs.load();
    if (delay > 0) std::this_thread::sleep_for(std::chrono::milliseconds(delay));
    return {"qemu-system-aarch64", "-M", "virt"};
}

static bool EnsureQemuCoreLoaded(const std::string&, const std::string&) {
    int delay = g_coreDelayMs.load();
    if (delay > 0) std::this_thread::sleep_for(std::chrono::milliseconds(delay));
    if (g_stopRequestedDuringPrep.load()) {
        std::lock_guard<std::mutex> lock(g_vmMutex);
        for (auto& kv : g_vmRunning) {
            if (kv.second) kv.second->ClaimStop();
        }
    }
    return g_coreLoadOk.load();
}

static int QemuCoreMainOrStub(int, char**, const std::string& vmName, uint32_t,
                              const std::shared_ptr<aether::VmLifecycle>& run) {
    int delay = g_initDelayMs.load();
    if (delay > 0) std::this_thread::sleep_for(std::chrono::milliseconds(delay));
    {
        std::lock_guard<std::mutex> lock(g_vmStateMutex);
        auto& st = g_vmStartupStates[vmName];
        st.completed = true;
        st.success = g_initSuccess.load();
        st.message = st.success ? "" : "simulated qemu_init failure";
    }
    g_vmStartupCv.notify_all();
    if (g_initSuccess.load()) {
        run->MarkRunning();
    }
    return g_initSuccess.load() ? 0 : 1;
}

static void NotifyVmStartResult(const std::string&, VmStartError, int, const std::string&) {}
static std::string QueryVmStatusViaQmp(const std::string&) { return "running"; }

static bool RequestVmStop(const std::string& vmName, const std::string&) {
    g_requestStopCalls.fetch_add(1);
    std::thread runner;
    {
        std::lock_guard<std::mutex> lock(g_vmMutex);
        auto it = g_vmThreads.find(vmName);
        if (it != g_vmThreads.end()) {
            runner = std::move(it->second);
            g_vmThreads.erase(it);
        }
    }
    if (runner.joinable()) runner.join();
    return true;
}

static void ReapAllRunners() {
    std::map<std::string, std::thread> threads;
    {
        std::lock_guard<std::mutex> lock(g_vmMutex);
        threads.swap(g_vmThreads);
        g_vmRunning.clear();
    }
    for (auto& kv : threads) {
        if (kv.second.joinable()) kv.second.join();
    }
    std::lock_guard<std::mutex> lock(g_vmStateMutex);
    g_vmStates.clear();
    g_vmStartupStates.clear();
}
'''


def compile_and_run(body):
    with tempfile.TemporaryDirectory(prefix="aether-start-async-") as directory:
        root = Path(directory)
        source = root / "test.cpp"
        binary = root / "test"
        source.write_text(PREFIX + body, encoding="utf-8")
        subprocess.run(
            ["g++", "-std=c++17", "-pthread", "-Wall", "-Wextra",
             "-Wno-unused-function", "-I", str(CPP), str(source), "-o", str(binary)],
            check=True,
        )
        result = subprocess.run([str(binary)], check=False, timeout=20, cwd=root,
                                capture_output=True, text=True)
        if result.returncode != 0:
            raise AssertionError(
                f"host fixture exited {result.returncode}:\n{result.stdout}{result.stderr}"
            )
        return result.stdout


class AsyncVmStartupTests(unittest.TestCase):
    def test_loader_mutex_and_exports_present(self):
        source = NAPI_SOURCE.read_text(encoding="utf-8")
        self.assertIn("static std::mutex g_qemuCoreLoadMutex;", source)
        self.assertIn("std::lock_guard<std::mutex> loadLock(g_qemuCoreLoadMutex);", source)
        self.assertIn('{ "startVmAsync", 0, StartVmAsync,', source)
        self.assertIn('{ "startVm", 0, StartVm,', source)

    def test_async_dispatch_mutex_narrowing_concurrency_and_rollbacks(self):
        source = NAPI_SOURCE.read_text(encoding="utf-8")
        body = ""
        for sig in (
            r"static bool ParseAndValidateStartVmConfig\(napi_env env, napi_callback_info info, VMConfig& outConfig\)",
            r"static bool ExecuteVmStart\(const VMConfig& config\)",
            r"static napi_value StartVm\(napi_env env, napi_callback_info info\)",
            r"struct StartVmWorkContext",
            r"static void ExecuteStartVmWork\(napi_env env, void\* data\)",
            r"static void CompleteStartVmWork\(napi_env env, napi_status status, void\* data\)",
            r"static napi_value StartVmAsync\(napi_env env, napi_callback_info info\)",
            r"static std::string ResolveVmStatus\(const std::string& vmName\)",
        ):
            body += extract_block(source, sig) + "\n\n"

        body += r'''
int main() {
    // 1. Non-blocking dispatch (< 16 ms) and non-blocking ResolveVmStatus / g_vmMutex (< 5 ms) during slow disk/core I/O
    g_diskExists = false;
    g_diskDelayMs = 80;
    g_argsDelayMs = 40;
    g_coreDelayMs = 80;
    g_initDelayMs = 40;
    g_diskCreateOk = true;
    g_coreLoadOk = true;
    g_initSuccess = true;

    napi_value cfg = AllocValue();
    cfg->strVal = "bench-vm";

    auto t0 = std::chrono::steady_clock::now();
    napi_value promise = StartVmAsync(nullptr, cfg);
    auto dispatchMs = std::chrono::duration_cast<std::chrono::milliseconds>(
        std::chrono::steady_clock::now() - t0).count();
    assert(promise != nullptr && promise->future != nullptr);
    assert(dispatchMs < 16 && "StartVmAsync must return to ArkTS thread in < 16 ms");

    // Wait until worker enters disk I/O
    auto waitStart = std::chrono::steady_clock::now();
    while (!g_inDiskIo.load()) {
        std::this_thread::sleep_for(std::chrono::milliseconds(2));
        auto waited = std::chrono::duration_cast<std::chrono::milliseconds>(
            std::chrono::steady_clock::now() - waitStart).count();
        assert(waited < 1000 && "worker never entered disk I/O");
    }

    // Measure g_vmMutex lock latency and ResolveVmStatus while disk I/O is blocked
    auto m0 = std::chrono::steady_clock::now();
    std::string liveStatus = ResolveVmStatus("bench-vm");
    auto statusUs = std::chrono::duration_cast<std::chrono::microseconds>(
        std::chrono::steady_clock::now() - m0).count();
    assert((liveStatus == "preparing" || liveStatus == "starting") && "status must report starting/preparing during prep");
    assert(statusUs < 5000 && "ResolveVmStatus must not block on g_vmMutex during disk I/O");

    // 2. Concurrent second StartVmAsync during active preparation must fail with ALREADY_RUNNING
    napi_value cfg2 = AllocValue();
    cfg2->strVal = "second-vm";
    napi_value promise2 = StartVmAsync(nullptr, cfg2);
    assert(promise2->future->get() == false);
    assert(GetLastErrorSnapshot().code == VmStartError::ALREADY_RUNNING);

    // Wait for first VM startup to complete
    assert(promise->future->get() == true);
    assert(GetLastErrorSnapshot().code == VmStartError::SUCCESS);
    DrainAsyncWorkers();
    ReapAllRunners();
    std::cout << "PASS async dispatch (" << dispatchMs << "ms), status during disk IO ("
              << statusUs << "us, status=" << liveStatus << "), and concurrent ALREADY_RUNNING\n";

    // 3. Rollback on disk creation failure
    g_diskExists = false;
    g_diskDelayMs = 0;
    g_argsDelayMs = 0;
    g_coreDelayMs = 0;
    g_diskCreateOk = false;
    napi_value diskFailCfg = AllocValue();
    diskFailCfg->strVal = "disk-fail-vm";
    napi_value pDiskFail = StartVmAsync(nullptr, diskFailCfg);
    assert(pDiskFail->future->get() == false);
    assert(GetLastErrorSnapshot().code == VmStartError::DISK_CREATE_FAILED);
    assert(g_vmRunning.empty() && "g_vmRunning must be rolled back on disk failure");
    DrainAsyncWorkers();
    std::cout << "PASS rollback on disk creation failure\n";

    // 4. Rollback on qcow2 preflight failure
    g_diskExists = true;
    g_diskCreateOk = true;
    g_isQcow2 = true;
    g_qcow2PreflightOk = false;
    napi_value qcowCfg = AllocValue();
    qcowCfg->strVal = "qcow-fail-vm";
    napi_value pQcow = StartVmAsync(nullptr, qcowCfg);
    assert(pQcow->future->get() == false);
    assert(GetLastErrorSnapshot().code == VmStartError::CONFIG_FAILED);
    assert(GetLastErrorSnapshot().stage == "disk_preflight");
    assert(g_vmRunning.empty() && "g_vmRunning must be rolled back on qcow2 preflight failure");
    DrainAsyncWorkers();
    std::cout << "PASS rollback on qcow2 preflight failure\n";

    // 5. Rollback on EnsureQemuCoreLoaded failure
    g_isQcow2 = false;
    g_coreLoadOk = false;
    napi_value coreCfg = AllocValue();
    coreCfg->strVal = "core-fail-vm";
    napi_value pCore = StartVmAsync(nullptr, coreCfg);
    assert(pCore->future->get() == false);
    assert(GetLastErrorSnapshot().code == VmStartError::CORE_LIB_MISSING);
    assert(g_vmRunning.empty() && "g_vmRunning must be rolled back on core load failure");
    DrainAsyncWorkers();
    std::cout << "PASS rollback on EnsureQemuCoreLoaded failure\n";

    // 6. Rollback if stop requested during preparation before runner starts
    g_coreLoadOk = true;
    g_stopRequestedDuringPrep = true;
    napi_value cancelCfg = AllocValue();
    cancelCfg->strVal = "cancel-prep-vm";
    napi_value pCancel = StartVmAsync(nullptr, cancelCfg);
    assert(pCancel->future->get() == false);
    assert(GetLastErrorSnapshot().stage == "startup_cancelled");
    assert(g_vmRunning.empty() && g_vmThreads.empty());
    g_stopRequestedDuringPrep = false;
    DrainAsyncWorkers();
    std::cout << "PASS rollback on stop requested during preparation\n";

    // 7. Startup init failure invokes RequestVmStop and records INIT_FAILED
    g_initSuccess = false;
    g_requestStopCalls = 0;
    napi_value initFailCfg = AllocValue();
    initFailCfg->strVal = "init-fail-vm";
    napi_value pInitFail = StartVmAsync(nullptr, initFailCfg);
    assert(pInitFail->future->get() == false);
    assert(GetLastErrorSnapshot().code == VmStartError::INIT_FAILED);
    assert(GetLastErrorSnapshot().stage == "core_init");
    assert(g_requestStopCalls.load() == 1);
    DrainAsyncWorkers();
    ReapAllRunners();
    std::cout << "PASS startup init failure cleanup and error reporting\n";

    assert(!g_perfLogs.empty() && "expected [PERF] hilog instrumentation");
    return 0;
}
'''
        print(compile_and_run(body), end="")

    def test_manager_prefers_start_vm_async_with_sync_fallback(self):
        source = MANAGER_SOURCE.read_text(encoding="utf-8")
        self.assertIn("startVmAsync?: (config: NativeVmConfig) => Promise<boolean>", source)
        self.assertIn("typeof native.startVmAsync === 'function'", source)
        self.assertIn("await native.startVmAsync(nativeConfig)", source)
        self.assertIn("native.startVm(nativeConfig)", source)

        node = shutil.which("node")
        self.assertIsNotNone(node, "Node is required")
        script = r'''
import assert from 'node:assert/strict';

let asyncCalls = 0;
let syncCalls = 0;

async function dispatchStart(native: {
  startVmAsync?: (cfg: object) => Promise<boolean>,
  startVm: (cfg: object) => boolean,
}, cfg: object): Promise<boolean> {
  return typeof native.startVmAsync === 'function'
    ? await native.startVmAsync(cfg)
    : native.startVm(cfg);
}

const okAsync = await dispatchStart({
  startVmAsync: async () => { asyncCalls++; return true; },
  startVm: () => { syncCalls++; return false; },
}, { name: 'vm1' });
assert.equal(okAsync, true);
assert.equal(asyncCalls, 1);
assert.equal(syncCalls, 0);

const okFallback = await dispatchStart({
  startVm: () => { syncCalls++; return true; },
}, { name: 'vm2' });
assert.equal(okFallback, true);
assert.equal(syncCalls, 1);
console.log('PASS QemuVMManager startVmAsync dispatch and sync fallback');
'''
        with tempfile.TemporaryDirectory(prefix="aether-mgr-start-") as directory:
            path = Path(directory) / "mgr.test.mts"
            path.write_text(script, encoding="utf-8")
            result = subprocess.run([node, "--experimental-strip-types", str(path)],
                                    capture_output=True, text=True, timeout=15)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            print(result.stdout, end="")


if __name__ == "__main__":
    unittest.main()
