"""Host C++17 unit and benchmark tests for WriteLog stream reuse and deque buffer."""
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
SOURCE = Path(os.environ.get("AETHER_NAPI_SOURCE", CPP / "napi_init.cpp"))
resource.setrlimit(resource.RLIMIT_CORE, (0, 0))


def extract_function(source: str, signature: str) -> str:
    match = re.search(signature + r"\s*\{", source)
    if not match:
        raise AssertionError("Production function missing: " + signature)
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
    raise AssertionError("Unclosed function: " + signature)


PREFIX = r'''
#include <algorithm>
#include <cassert>
#include <chrono>
#include <cstdio>
#include <cstring>
#include <deque>
#include <errno.h>
#include <fstream>
#include <iomanip>
#include <iostream>
#include <map>
#include <mutex>
#include <sstream>
#include <string>
#include <sys/stat.h>
#include <sys/types.h>
#include <unistd.h>
#include <vector>

constexpr size_t MAX_LOG_BUFFER_SIZE = 1000;
static std::string g_current_vm_name;
static std::map<std::string, std::deque<std::string>> g_vmLogBuffers;
static std::map<std::string, std::mutex> g_vmLogMutexes;
static std::mutex g_logFileMutex;
static std::ofstream g_logFileStream;
static std::string g_logFilePath;
static int g_createDirCalls = 0;

static void HilogPrint(const std::string&) {}

struct FakeNapiValue {
    std::string str;
    int32_t i32 = 0;
    std::vector<std::string> arr;
};
using napi_env = void*;
using napi_callback_info = void*;
using napi_value = FakeNapiValue*;
static constexpr size_t NAPI_AUTO_LENGTH = static_cast<size_t>(-1);
static std::vector<FakeNapiValue> g_napiPool;
static FakeNapiValue g_cbArgs[2];
static size_t g_cbArgc = 0;

static void napi_get_cb_info(napi_env, napi_callback_info, size_t* argc, napi_value* argv, void*, void*) {
    size_t n = std::min(*argc, g_cbArgc);
    *argc = n;
    for (size_t i = 0; i < n; ++i) argv[i] = &g_cbArgs[i];
}
static void napi_throw_error(napi_env, const char*, const char* msg) {
    throw std::runtime_error(msg);
}
static bool NapiGetStringUtf8(napi_env, napi_value v, std::string& out) {
    out = v->str;
    return true;
}
static void napi_get_value_int32(napi_env, napi_value v, int32_t* out) {
    *out = v->i32;
}
static void napi_create_array(napi_env, napi_value* out) {
    g_napiPool.emplace_back();
    *out = &g_napiPool.back();
}
static void napi_create_string_utf8(napi_env, const char* s, size_t, napi_value* out) {
    g_napiPool.emplace_back();
    g_napiPool.back().str = s;
    *out = &g_napiPool.back();
}
static void napi_set_element(napi_env, napi_value arr, uint32_t idx, napi_value elem) {
    if (arr->arr.size() <= idx) arr->arr.resize(idx + 1);
    arr->arr[idx] = elem->str;
}
'''


def build_binary(root: Path, body: str) -> Path:
    source = root / "test_write_log.cpp"
    binary = root / "test_write_log"
    source.write_text(PREFIX + body, encoding="utf-8")
    subprocess.run(
        ["g++", "-std=c++17", "-O2", "-pthread", "-Wall", "-Wextra",
         "-Wno-unused-function", str(source), "-o", str(binary)],
        check=True,
    )
    return binary


def read_production_functions() -> str:
    src = SOURCE.read_text(encoding="utf-8")
    assert "std::map<std::string, std::deque<std::string>> g_vmLogBuffers" in src
    create_dirs = extract_function(src, r"static bool CreateDirectories\(const std::string& path\)")
    create_dirs = create_dirs.replace("{", "{\n    ++g_createDirCalls;", 1)
    close_stream = extract_function(src, r"static void CloseLogFileStream\(\)")
    write_log = extract_function(src, r"static void WriteLog\(const std::string& logPath, const std::string& message\)")
    get_logs = extract_function(src, r"static napi_value GetVmLogs\(napi_env env, napi_callback_info info\)")
    return "\n".join([create_dirs, close_stream, write_log, get_logs])


class WriteLogPerfTests(unittest.TestCase):
    def test_writelog_correctness_and_stream_lifecycle(self):
        prod = read_production_functions()
        main_code = r'''
static std::vector<std::string> ReadLines(const std::string& path) {
    std::ifstream in(path);
    assert(in.is_open());
    std::vector<std::string> lines;
    std::string line;
    while (std::getline(in, line)) lines.push_back(line);
    return lines;
}

int main() {
    g_napiPool.reserve(4096);
    g_current_vm_name = "vm-alpha";

    // 1. Missing nested directory is created once and reused across writes.
    const std::string logA = "./nested/dir/vm-alpha/qemu.log";
    WriteLog(logA, "line-0");
    assert(g_createDirCalls == 1);
    for (int i = 1; i < 1500; ++i) {
        WriteLog(logA, "line-" + std::to_string(i));
    }
    assert(g_createDirCalls == 1 && "CreateDirectories must not repeat on subsequent lines");

    // 2. Immediate disk visibility before CloseLogFileStream().
    auto diskLines = ReadLines(logA);
    assert(diskLines.size() == 1500);
    assert(diskLines.front().find("] line-0") != std::string::npos);
    assert(diskLines.back().find("] line-1499") != std::string::npos);

    // 3. FIFO retention in deque capped at MAX_LOG_BUFFER_SIZE (1000).
    assert(g_vmLogBuffers["vm-alpha"].size() == MAX_LOG_BUFFER_SIZE);
    assert(g_vmLogBuffers["vm-alpha"].front().find("] line-500") != std::string::npos);
    assert(g_vmLogBuffers["vm-alpha"].back().find("] line-1499") != std::string::npos);

    // 4. GetVmLogs indexing against deque.
    g_cbArgc = 2;
    g_cbArgs[0].str = "vm-alpha";
    g_cbArgs[1].i32 = 995;
    napi_value tail = GetVmLogs(nullptr, nullptr);
    assert(tail->arr.size() == 5);
    assert(tail->arr.front().find("] line-1495") != std::string::npos);
    assert(tail->arr.back().find("] line-1499") != std::string::npos);

    g_cbArgs[1].i32 = 2000;
    napi_value emptyTail = GetVmLogs(nullptr, nullptr);
    assert(emptyTail->arr.empty());

    // 5. Path switching flushes/closes previous stream and opens the new path.
    const std::string logB = "./nested/dir/vm-beta/qemu.log";
    g_current_vm_name = "vm-beta";
    WriteLog(logB, "beta-1");
    assert(g_createDirCalls == 2);
    assert(ReadLines(logB).size() == 1);

    // 6. CloseLogFileStream releases fd so directory removal + recreate reopens cleanly.
    CloseLogFileStream();
    assert(!g_logFileStream.is_open() && g_logFilePath.empty());
    assert(unlink(logB.c_str()) == 0);
    assert(rmdir("./nested/dir/vm-beta") == 0);
    WriteLog(logB, "beta-recreated");
    assert(g_createDirCalls == 3);
    auto recreatedLines = ReadLines(logB);
    assert(recreatedLines.size() == 1);
    assert(recreatedLines[0].find("] beta-recreated") != std::string::npos);

    // 7. Log path without '/' skips CreateDirectories.
    int callsBeforeLocal = g_createDirCalls;
    WriteLog("local_only.log", "local-entry");
    assert(g_createDirCalls == callsBeforeLocal);
    assert(ReadLines("local_only.log").size() == 1);

    CloseLogFileStream();
    std::cout << "PASS WriteLog correctness, deque FIFO, GetVmLogs indexing, and stream lifecycle\n";
    return 0;
}
'''
        with tempfile.TemporaryDirectory(prefix="aether-writelog-test-") as tmp:
            root = Path(tmp)
            binary = build_binary(root, prod + main_code)
            res = subprocess.run([str(binary)], cwd=root, capture_output=True, text=True, check=False)
            if res.returncode != 0:
                self.fail(f"WriteLog test failed ({res.returncode}):\n{res.stdout}{res.stderr}")
            print(res.stdout, end="")

    def test_writelog_benchmark_2000_lines(self):
        prod = read_production_functions()
        bench_code = r'''
static std::map<std::string, std::vector<std::string>> g_legacyBuffers;
static int g_legacyDirCalls = 0;

static void LegacyWriteLog(const std::string& logPath, const std::string& message) {
    std::string dirPath = logPath.substr(0, logPath.find_last_of('/'));
    ++g_legacyDirCalls;
    CreateDirectories(dirPath);
    auto now = std::chrono::system_clock::now();
    auto time_t = std::chrono::system_clock::to_time_t(now);
    std::ostringstream oss;
    oss << "[" << std::put_time(std::localtime(&time_t), "%Y-%m-%d %H:%M:%S") << "] " << message;
    std::string formattedMessage = oss.str();
    std::ofstream log(logPath, std::ios::app);
    if (log) {
        log << formattedMessage << std::endl;
    }
    auto& buffer = g_legacyBuffers[g_current_vm_name];
    buffer.push_back(formattedMessage);
    if (buffer.size() > MAX_LOG_BUFFER_SIZE) {
        buffer.erase(buffer.begin(), buffer.begin() + (buffer.size() - MAX_LOG_BUFFER_SIZE));
    }
}

int main(int argc, char** argv) {
    const std::string mode = argc > 1 ? argv[1] : "compare";
    constexpr int N = 2000;
    g_current_vm_name = "bench-vm";

    auto runLegacy = [&]() {
        g_legacyBuffers.clear();
        g_createDirCalls = 0;
        g_legacyDirCalls = 0;
        auto t0 = std::chrono::steady_clock::now();
        for (int i = 0; i < N; ++i) {
            LegacyWriteLog("./bench/legacy/qemu.log", "benchmark-log-line-" + std::to_string(i));
        }
        auto t1 = std::chrono::steady_clock::now();
        return std::chrono::duration_cast<std::chrono::microseconds>(t1 - t0).count();
    };

    auto runOptimized = [&]() {
        g_vmLogBuffers.clear();
        CloseLogFileStream();
        g_createDirCalls = 0;
        auto t0 = std::chrono::steady_clock::now();
        for (int i = 0; i < N; ++i) {
            WriteLog("./bench/optimized/qemu.log", "benchmark-log-line-" + std::to_string(i));
        }
        CloseLogFileStream();
        auto t1 = std::chrono::steady_clock::now();
        return std::chrono::duration_cast<std::chrono::microseconds>(t1 - t0).count();
    };

    if (mode == "legacy") {
        auto us = runLegacy();
        std::cout << "legacy_us=" << us << " dir_calls=" << g_createDirCalls << "\n";
        return 0;
    }
    if (mode == "optimized") {
        auto us = runOptimized();
        std::cout << "optimized_us=" << us << " dir_calls=" << g_createDirCalls << "\n";
        return 0;
    }

    auto legacyUs = runLegacy();
    int legacyDirs = g_createDirCalls;
    auto optUs = runOptimized();
    int optDirs = g_createDirCalls;
    assert(legacyDirs == N);
    assert(optDirs == 1);
    assert(optUs < legacyUs);
    double speedup = static_cast<double>(legacyUs) / std::max<long long>(1, optUs);
    std::cout << "BENCH 2000 WriteLog lines: legacy=" << legacyUs << "us (dir_calls=" << legacyDirs
              << ") vs optimized=" << optUs << "us (dir_calls=" << optDirs
              << "), speedup=" << std::fixed << std::setprecision(2) << speedup << "x\n";
    return 0;
}
'''
        with tempfile.TemporaryDirectory(prefix="aether-writelog-bench-") as tmp:
            root = Path(tmp)
            binary = build_binary(root, prod + bench_code)
            res = subprocess.run([str(binary), "compare"], cwd=root, capture_output=True, text=True, check=True)
            print(res.stdout, end="")

            strace = shutil.which("strace")
            if strace:
                legacy_trace = subprocess.run(
                    [strace, "-c", "-e", "trace=mkdir,openat,close", str(binary), "legacy"],
                    cwd=root, capture_output=True, text=True, check=False,
                )
                opt_trace = subprocess.run(
                    [strace, "-c", "-e", "trace=mkdir,openat,close", str(binary), "optimized"],
                    cwd=root, capture_output=True, text=True, check=False,
                )
                if legacy_trace.returncode == 0 and opt_trace.returncode == 0:
                    def parse_total(stderr: str) -> int:
                        for line in stderr.splitlines():
                            parts = line.split()
                            if parts and parts[-1] == "total" and len(parts) >= 4:
                                # Columns: %time, seconds, usecs/call, calls, [errors], total
                                if parts[3].isdigit():
                                    return int(parts[3])
                        return -1

                    legacy_syscalls = parse_total(legacy_trace.stderr)
                    opt_syscalls = parse_total(opt_trace.stderr)
                    if legacy_syscalls > 0 and opt_syscalls > 0:
                        print(f"STRACE mkdir/openat/close total calls: legacy={legacy_syscalls} vs optimized={opt_syscalls}")
                        self.assertLess(opt_syscalls, legacy_syscalls // 10)


if __name__ == "__main__":
    unittest.main()
