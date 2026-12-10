"""Exercise async QMP status/screenshot NAPI work and guarded Index.ets polling timers.

1. Host C++ benchmark with a stalled AF_UNIX QMP socket verifies GetVmStatusAsync
   and TakeScreenshotAsync dispatch in < 1 ms while socket I/O blocks off-thread,
   and verifies post-I/O VmLifecycle re-check overrides stale QMP replies.
2. Node TypeScript-stripping harness exercises actual Index.ets methods to verify:
   - Async methods (getVmStatusAsync, takeScreenshotAsync) are awaited when available.
   - Overlapping 2000 ms ticks do not start concurrent status or preview polls.
   - Stale responses after page teardown or selected VM change are discarded.
   - onPageHide stops both timers and onPageShow restarts them.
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
INDEX_SOURCE = Path(os.environ.get("AETHER_INDEX_SOURCE",
                                   ROOT / "entry/src/main/ets/pages/Index.ets"))
MANAGER_SOURCE = ROOT / "entry/src/main/ets/managers/QemuVMManager.ets"
resource.setrlimit(resource.RLIMIT_CORE, (0, 0))


def extract_cpp(source, signature):
    match = re.search(signature + r"\s*\{", source)
    if not match:
        raise AssertionError("Production C++ definition missing: " + signature)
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
    raise AssertionError("Unclosed C++ block for: " + signature)


def extract_ts_method(source, name, is_private=True):
    prefix = r"private (?:async )?" if is_private else r"(?:async )?"
    match = re.search(r"^  " + prefix + name + r"\([^\n]*\{\n.*?^  }$",
                      source, re.MULTILINE | re.DOTALL)
    if not match:
        raise AssertionError("Production Index method missing: " + name)
    return match.group()


CPP_PREFIX = r'''
#include "vm_lifecycle.h"
#include <atomic>
#include <cassert>
#include <chrono>
#include <cstring>
#include <future>
#include <iostream>
#include <map>
#include <memory>
#include <mutex>
#include <string>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <thread>
#include <unistd.h>
#include <utility>
#include <vector>

#define NAPI_AUTO_LENGTH ((size_t)-1)

using napi_env = void*;
using napi_callback_info = void*;
using napi_status = int;
constexpr napi_status napi_ok = 0;

struct NapiValue {
    bool boolVal = false;
    std::string strVal;
    std::shared_ptr<std::promise<std::string>> strPromise;
    std::shared_ptr<std::future<std::string>> strFuture;
    std::shared_ptr<std::promise<bool>> boolPromise;
    std::shared_ptr<std::future<bool>> boolFuture;
};
using napi_value = NapiValue*;

struct DeferredHandle {
    std::shared_ptr<std::promise<std::string>> strPromise;
    std::shared_ptr<std::promise<bool>> boolPromise;
};
using napi_deferred = DeferredHandle*;

struct CallbackArgs {
    std::vector<napi_value> argv;
};

struct NapiAsyncWork {
    void (*execute)(napi_env, void*) = nullptr;
    void (*complete)(napi_env, napi_status, void*) = nullptr;
    void* data = nullptr;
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
    auto* args = static_cast<CallbackArgs*>(info);
    size_t count = std::min(*argc, args->argv.size());
    for (size_t i = 0; i < count; ++i) argv[i] = args->argv[i];
    *argc = count;
    return napi_ok;
}

static bool NapiGetStringUtf8(napi_env, napi_value val, std::string& out) {
    if (!val) return false;
    out = val->strVal;
    return true;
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
    auto sp = std::make_shared<std::promise<std::string>>();
    auto bp = std::make_shared<std::promise<bool>>();
    *deferred = new DeferredHandle{sp, bp};
    *promiseOut = AllocValue();
    (*promiseOut)->strPromise = sp;
    (*promiseOut)->strFuture = std::make_shared<std::future<std::string>>(sp->get_future());
    (*promiseOut)->boolPromise = bp;
    (*promiseOut)->boolFuture = std::make_shared<std::future<bool>>(bp->get_future());
    return napi_ok;
}

static napi_status napi_resolve_deferred(napi_env, napi_deferred deferred, napi_value resolution) {
    deferred->strPromise->set_value(resolution->strVal);
    deferred->boolPromise->set_value(resolution->boolVal);
    delete deferred;
    return napi_ok;
}

static napi_status napi_create_async_work(
    napi_env, napi_value, napi_value,
    void (*execute)(napi_env, void*),
    void (*complete)(napi_env, napi_status, void*),
    void* data, napi_async_work* result)
{
    *result = new NapiAsyncWork{execute, complete, data};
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

static std::map<std::string, std::shared_ptr<aether::VmLifecycle>> g_vmRunning;
static std::map<std::string, std::string> g_vmStates;
static std::mutex g_vmMutex;
static std::mutex g_vmStateMutex;
static void HilogPrint(const std::string&) {}
'''


class AsyncQmpPollingTests(unittest.TestCase):
    def test_cpp_stalled_socket_async_dispatch_and_post_io_override(self):
        source = NAPI_SOURCE.read_text(encoding="utf-8")
        self.assertIn('{ "getVmStatusAsync", 0, GetVmStatusAsync,', source)
        self.assertIn('{ "takeScreenshotAsync", 0, TakeScreenshotAsync,', source)
        self.assertIn('{ "getVmStatus", 0, GetVmStatus,', source)
        self.assertIn('{ "takeScreenshot", 0, TakeScreenshot,', source)

        body = ""
        for sig in (
            r"static std::string QueryVmStatusViaQmp\(const std::string& vmName\)",
            r"static std::string ResolveVmStatus\(const std::string& vmName\)",
            r"static napi_value GetVmStatus\(napi_env env, napi_callback_info info\)",
            r"struct GetVmStatusWorkContext",
            r"static void ExecuteGetVmStatusWork\(napi_env env, void\* data\)",
            r"static void CompleteGetVmStatusWork\(napi_env env, napi_status status, void\* data\)",
            r"static napi_value GetVmStatusAsync\(napi_env env, napi_callback_info info\)",
            r"static bool TakeScreenshotViaQmp\(const std::string& vmName, const std::string& outputPath\)",
            r"static napi_value TakeScreenshot\(napi_env env, napi_callback_info info\)",
            r"struct TakeScreenshotWorkContext",
            r"static void ExecuteTakeScreenshotWork\(napi_env env, void\* data\)",
            r"static void CompleteTakeScreenshotWork\(napi_env env, napi_status status, void\* data\)",
            r"static napi_value TakeScreenshotAsync\(napi_env env, napi_callback_info info\)",
        ):
            body += extract_cpp(source, sig) + "\n\n"

        # Redirect the hardcoded OHOS socket directory to a local relative directory inside temp cwd.
        body = body.replace("/data/storage/el2/base/haps/entry/files/vms/", "./vms/")

        body += r'''
static void ReadLine(int fd) {
    char ch = 0;
    while (recv(fd, &ch, 1, 0) == 1) {
        if (ch == '\n') break;
    }
}

int main() {
    mkdir("./vms", 0755);
    mkdir("./vms/stallvm", 0755);
    const std::string sockPath = "./vms/stallvm/qmp.sock";
    unlink(sockPath.c_str());

    int listener = socket(AF_UNIX, SOCK_STREAM, 0);
    assert(listener >= 0);
    sockaddr_un addr{};
    addr.sun_family = AF_UNIX;
    std::memcpy(addr.sun_path, sockPath.c_str(), sockPath.size() + 1);
    assert(bind(listener, reinterpret_cast<sockaddr*>(&addr), sizeof(addr)) == 0);
    assert(listen(listener, 8) == 0);

    auto run = std::make_shared<aether::VmLifecycle>();
    assert(run->MarkRunning());
    g_vmRunning["stallvm"] = run;

    // 1. Stalled QMP socket benchmark for GetVmStatusAsync (< 1 ms dispatch while socket stalls 250 ms)
    std::thread statusServer([&]() {
        int fd = accept(listener, nullptr, nullptr);
        assert(fd >= 0);
        std::this_thread::sleep_for(std::chrono::milliseconds(250));
        const char* greeting = "{\"QMP\":{}}\n";
        assert(send(fd, greeting, strlen(greeting), MSG_NOSIGNAL) > 0);
        ReadLine(fd);
        const char* capResp = "{\"return\":{}}\n";
        assert(send(fd, capResp, strlen(capResp), MSG_NOSIGNAL) > 0);
        ReadLine(fd);
        const char* statusResp = "{\"return\":{\"running\":false,\"status\":\"paused\"}}\n";
        assert(send(fd, statusResp, strlen(statusResp), MSG_NOSIGNAL) > 0);
        close(fd);
    });

    napi_value vmArg = AllocValue();
    vmArg->strVal = "stallvm";
    CallbackArgs statusArgs{{vmArg}};

    auto t0 = std::chrono::steady_clock::now();
    napi_value statusPromise = GetVmStatusAsync(nullptr, &statusArgs);
    auto statusDispatchUs = std::chrono::duration_cast<std::chrono::microseconds>(
        std::chrono::steady_clock::now() - t0).count();
    assert(statusDispatchUs < 1000 && "GetVmStatusAsync must dispatch in < 1 ms");
    assert(statusPromise->strFuture->get() == "paused");
    statusServer.join();

    // 2. Stalled QMP socket benchmark for TakeScreenshotAsync (< 1 ms dispatch while socket stalls 250 ms)
    std::thread shotServer([&]() {
        int fd = accept(listener, nullptr, nullptr);
        assert(fd >= 0);
        std::this_thread::sleep_for(std::chrono::milliseconds(250));
        const char* greeting = "{\"QMP\":{}}\n";
        assert(send(fd, greeting, strlen(greeting), MSG_NOSIGNAL) > 0);
        ReadLine(fd);
        const char* capResp = "{\"return\":{}}\n";
        assert(send(fd, capResp, strlen(capResp), MSG_NOSIGNAL) > 0);
        ReadLine(fd);
        const char* dumpResp = "{\"return\":{}}\n";
        assert(send(fd, dumpResp, strlen(dumpResp), MSG_NOSIGNAL) > 0);
        close(fd);
    });

    napi_value outArg = AllocValue();
    outArg->strVal = "./vms/stallvm/preview.ppm";
    CallbackArgs shotArgs{{vmArg, outArg}};

    auto t1 = std::chrono::steady_clock::now();
    napi_value shotPromise = TakeScreenshotAsync(nullptr, &shotArgs);
    auto shotDispatchUs = std::chrono::duration_cast<std::chrono::microseconds>(
        std::chrono::steady_clock::now() - t1).count();
    assert(shotDispatchUs < 1000 && "TakeScreenshotAsync must dispatch in < 1 ms");
    assert(shotPromise->boolFuture->get() == true);
    shotServer.join();

    // 3. Post-I/O VmLifecycle re-check: intervening stop overrides stale QMP "paused" reply
    std::atomic<bool> accepted{false};
    std::thread overrideServer([&]() {
        int fd = accept(listener, nullptr, nullptr);
        assert(fd >= 0);
        accepted.store(true);
        std::this_thread::sleep_for(std::chrono::milliseconds(150));
        const char* greeting = "{\"QMP\":{}}\n";
        assert(send(fd, greeting, strlen(greeting), MSG_NOSIGNAL) > 0);
        ReadLine(fd);
        const char* capResp = "{\"return\":{}}\n";
        assert(send(fd, capResp, strlen(capResp), MSG_NOSIGNAL) > 0);
        ReadLine(fd);
        const char* statusResp = "{\"return\":{\"running\":false,\"status\":\"paused\"}}\n";
        assert(send(fd, statusResp, strlen(statusResp), MSG_NOSIGNAL) > 0);
        close(fd);
    });

    napi_value overridePromise = GetVmStatusAsync(nullptr, &statusArgs);
    while (!accepted.load()) std::this_thread::sleep_for(std::chrono::milliseconds(2));
    assert(run->ClaimStop());
    assert(overridePromise->strFuture->get() == "stopping");
    overrideServer.join();

    DrainAsyncWorkers();
    close(listener);
    unlink(sockPath.c_str());

    std::cout << "PASS GetVmStatusAsync dispatch=" << statusDispatchUs
              << "us, TakeScreenshotAsync dispatch=" << shotDispatchUs
              << "us, post-IO VmLifecycle override preserved\n";
    return 0;
}
'''
        with tempfile.TemporaryDirectory(prefix="aether-qmp-async-") as directory:
            root = Path(directory)
            cpp_path = root / "test.cpp"
            bin_path = root / "test"
            cpp_path.write_text(CPP_PREFIX + body, encoding="utf-8")
            subprocess.run(
                ["g++", "-std=c++17", "-pthread", "-Wall", "-Wextra",
                 "-Wno-unused-function", "-I", str(CPP), str(cpp_path), "-o", str(bin_path)],
                check=True,
            )
            result = subprocess.run([str(bin_path)], check=False, timeout=20, cwd=root,
                                    capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            print(result.stdout, end="")

    def test_index_guarded_timers_async_polling_and_lifecycle(self):
        node = shutil.which("node")
        self.assertIsNotNone(node, "Node 22.6+ is required for TypeScript stripping")
        source = INDEX_SOURCE.read_text(encoding="utf-8")
        manager_source = MANAGER_SOURCE.read_text(encoding="utf-8")
        self.assertIn("takeScreenshotAsync", manager_source)

        fixture = r'''
import assert from 'node:assert/strict';
type VMStatus = string;
type VMMeta = { id: string, name: string, status: VMStatus };

let nextTimerId = 1;
const activeTimers = new Map<number, () => void>();
let setIntervalCalls = 0;
let clearIntervalCalls = 0;

const setInterval = (callback: () => void, ms: number): number => {
  assert.equal(ms, 2000);
  setIntervalCalls++;
  const id = nextTimerId++;
  activeTimers.set(id, callback);
  return id;
};

const clearInterval = (id: number): void => {
  clearIntervalCalls++;
  activeTimers.delete(id);
};

let statusAsyncCalls = 0;
let statusSyncCalls = 0;
let resolveStatusAsync: ((val: string) => void) | null = null;

const qemuModule = {
  getVmStatus: (_name: string): string => {
    statusSyncCalls++;
    throw new Error('sync getVmStatus must not be called when getVmStatusAsync exists');
  },
  getVmStatusAsync: (_name: string): Promise<string> => {
    statusAsyncCalls++;
    return new Promise((resolve) => {
      resolveStatusAsync = resolve;
    });
  },
};

let screenshotCalls = 0;
let resolveScreenshot: ((val: boolean) => void) | null = null;
let stopResponse: { success: boolean, message?: string } = { success: false, message: 'stop failed' };

const QemuVMManager = {
  getInstance: () => ({
    takeScreenshot: (_name: string, _path: string): Promise<boolean> => {
      screenshotCalls++;
      return new Promise((resolve) => {
        resolveScreenshot = resolve;
      });
    },
    stopVM: async (_name: string) => stopResponse,
  }),
};

const MicrophoneManager = {
  getInstance: () => ({
    pageVisible: (_ctx: unknown, _visible: boolean) => {},
  }),
};
const getContext = (_self: unknown) => ({});
const promptAction = { showToast: (_: unknown) => {} };
const hilog = {
  info: (..._: unknown[]) => {},
  warn: (..._: unknown[]) => {},
  error: (..._: unknown[]) => {},
};
namespace common {
  export type UIAbilityContext = object;
}

class IndexPollingHarness {
  vms: VMMeta[] = [
    { id: 'vm-1', name: 'alpha', status: 'running' },
    { id: 'vm-2', name: 'beta', status: 'running' },
  ];
  selectedVmId = 'vm-1';
  isLoading = false;
  errorMessage = '';
  previewImagePath = '';
  previewLoading = false;
  previewError = '';
  previewTimerId = -1;
  statusTimerId = -1;
  statusPollingInFlight = false;
  previewInFlight = false;
  isPageDestroyed = false;
  readonly PREVIEW_INTERVAL = 2000;
  saves = 0;

  getSelectedVM(): VMMeta | null {
    return this.vms.find((v) => v.id === this.selectedVmId) ?? null;
  }
  async saveAllVMs(): Promise<void> { this.saves++; }
'''
        for name, is_private in (
            ("onPageShow", False),
            ("onPageHide", False),
            ("aboutToDisappear", False),
            ("startPreviewTimer", True),
            ("stopPreviewTimer", True),
            ("startStatusTimer", True),
            ("stopStatusTimer", True),
            ("refreshVmStatusesOnce", True),
            ("refreshPreview", True),
            ("stopVM", True),
        ):
            fixture += extract_ts_method(source, name, is_private=is_private) + "\n"

        fixture += r'''
}

const page = new IndexPollingHarness();

// 1. Start both timers and verify overlapping ticks do NOT start concurrent polls
page.startStatusTimer();
page.startPreviewTimer();
assert.equal(activeTimers.size, 2);
assert.equal(screenshotCalls, 1, 'startPreviewTimer triggers initial preview');

const statusTick = activeTimers.get(page.statusTimerId)!;
const previewTick = activeTimers.get(page.previewTimerId)!;

// Trigger status poll, then fire overlapping ticks while in flight
statusTick();
assert.equal(statusAsyncCalls, 1);
assert.equal(statusSyncCalls, 0, 'must prefer getVmStatusAsync over sync getVmStatus');
statusTick();
statusTick();
assert.equal(statusAsyncCalls, 1, 'overlapping status ticks must be skipped while in flight');

// Fire overlapping preview ticks while screenshot is in flight
previewTick();
previewTick();
assert.equal(screenshotCalls, 1, 'overlapping preview ticks must be skipped while in flight');

// Switch selected VM before screenshot resolves -> stale response must be discarded
page.selectedVmId = 'vm-2';
resolveScreenshot!(true);
await new Promise((r) => setTimeout(r, 0));
assert.equal(page.previewImagePath, '', 'stale preview for vm-1 must not overwrite vm-2');
assert.equal(page.previewInFlight, false);

// Resolve both VMs for status poll (alpha -> paused, beta -> shutdown -> stopped)
resolveStatusAsync!('paused');
await new Promise((r) => setTimeout(r, 0));
assert.equal(statusAsyncCalls, 2);
resolveStatusAsync!('shutdown');
await new Promise((r) => setTimeout(r, 0));
assert.equal(page.vms[0].status, 'paused');
assert.equal(page.vms[1].status, 'stopped');
assert.equal(page.statusPollingInFlight, false);
assert.equal(page.saves, 1);
console.log('PASS async polling, re-entrancy guards, and stale preview discard');

// 2. onPageHide stops both timers; onPageShow restarts both timers
page.onPageHide();
assert.equal(activeTimers.size, 0, 'onPageHide must clear both timers');
assert.equal(page.statusTimerId, -1);
assert.equal(page.previewTimerId, -1);

page.vms[1].status = 'running';
page.onPageShow();
assert.equal(activeTimers.size, 2, 'onPageShow must restart both timers');
assert.notEqual(page.statusTimerId, -1);
assert.notEqual(page.previewTimerId, -1);
resolveScreenshot!(true);
await new Promise((r) => setTimeout(r, 0));
assert.ok(page.previewImagePath.includes('/beta/preview.ppm'), 'fresh preview for vm-2 applied');
console.log('PASS onPageHide pauses timers and onPageShow resumes timers');

// 3. stopVM error recovery awaits getVmStatusAsync
const stopPromise = page.stopVM(page.vms[1]);
await new Promise((r) => setTimeout(r, 0));
resolveStatusAsync!('running');
await stopPromise;
assert.equal(page.vms[1].status, 'running');
assert.equal(statusSyncCalls, 0);
console.log('PASS stopVM error recovery uses getVmStatusAsync');

// 4. Stale response after aboutToDisappear is discarded
const statusTick2 = activeTimers.get(page.statusTimerId)!;
statusTick2();
page.aboutToDisappear();
assert.equal(activeTimers.size, 0);
resolveStatusAsync!('failed');
await new Promise((r) => setTimeout(r, 0));
assert.equal(page.vms[0].status, 'paused', 'teardown must discard late status updates');
console.log('PASS aboutToDisappear discards late async status replies');
'''
        with tempfile.TemporaryDirectory(prefix="aether-poll-ui-") as directory:
            path = Path(directory) / "poll.test.mts"
            path.write_text(fixture, encoding="utf-8")
            result = subprocess.run([node, "--experimental-strip-types", str(path)],
                                    capture_output=True, text=True, timeout=20)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            print(result.stdout, end="")


if __name__ == "__main__":
    unittest.main()
