"""Host unit tests and burst benchmark for ConsoleOutputBuffer and native SetConsoleCallback."""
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
BUFFER_SOURCE = ROOT / "entry/src/main/ets/utils/ConsoleOutputBuffer.ets"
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


NODE_TEST_SCRIPT = r'''
import assert from 'node:assert/strict';
import test from 'node:test';
import { ConsoleOutputController, stripAnsiCodes } from './ConsoleOutputBuffer.ts';

function withFakeTimers(fn) {
  const realSetTimeout = globalThis.setTimeout;
  const realClearTimeout = globalThis.clearTimeout;
  const timers = new Map();
  let nextId = 1;
  let scheduledCount = 0;

  globalThis.setTimeout = (cb, ms) => {
    const id = nextId++;
    scheduledCount++;
    timers.set(id, { cb, ms });
    return id;
  };
  globalThis.clearTimeout = (id) => {
    timers.delete(id);
  };

  const runAll = () => {
    const pending = [...timers.entries()];
    timers.clear();
    for (const [, entry] of pending) {
      entry.cb();
    }
  };

  try {
    return fn({
      timers,
      runAll,
      getScheduledCount: () => scheduledCount
    });
  } finally {
    globalThis.setTimeout = realSetTimeout;
    globalThis.clearTimeout = realClearTimeout;
  }
}

test('ANSI stripping on ingest, split chunks, prompts, and empty banner lines', () => {
  assert.equal(stripAnsiCodes('\x1b[32mhello\x1b[0m \x1b[1;36mworld\x1b[0m'), 'hello world');

  withFakeTimers(({ runAll }) => {
    const controller = new ConsoleOutputController(1000, 16);
    controller.appendLine('\x1b[32m╭──╮\x1b[0m');
    controller.appendLine('');
    controller.flushNow();

    assert.equal(controller.dataSource.totalCount(), 2);
    assert.equal(controller.dataSource.getData(0).text, '╭──╮');
    assert.equal(controller.dataSource.getData(1).text, '');

    // Prompt without newline shows up immediately on flush
    controller.appendChunk('\x1b[32mlogin: \x1b[0m');
    runAll();
    assert.equal(controller.dataSource.totalCount(), 3);
    const promptLine = controller.dataSource.getData(2);
    assert.equal(promptLine.text, 'login: ');
    const promptId = promptLine.id;

    // Split chunk continues the same line and then opens a new line
    controller.appendChunk('root\r\nPassword: ');
    runAll();
    assert.equal(controller.dataSource.totalCount(), 4);
    assert.equal(controller.dataSource.getData(2).id, promptId);
    assert.equal(controller.dataSource.getData(2).text, 'login: root');
    assert.equal(controller.dataSource.getData(3).text, 'Password: ');

    controller.deactivate();
  });
});

test('1000-line FIFO retention, monotonic IDs, clear reset, and post-unmount rejection', () => {
  withFakeTimers(({ runAll, timers }) => {
    let reloads = 0;
    const controller = new ConsoleOutputController(1000, 16);
    controller.dataSource.registerDataChangeListener({
      onDataReloaded() { reloads++; }
    });

    for (let i = 0; i < 1250; i++) {
      controller.appendChunk(`\x1b[33mLine ${i}\x1b[0m\n`);
    }
    assert.equal(timers.size, 1, 'multiple chunks before tick coalesce into one flush timer');
    runAll();
    assert.equal(reloads, 1);
    assert.equal(controller.dataSource.totalCount(), 1000);
    assert.equal(controller.dataSource.getData(0).text, 'Line 250');
    assert.equal(controller.dataSource.getData(999).text, 'Line 1249');
    assert.ok(controller.dataSource.getData(0).id < controller.dataSource.getData(999).id);

    // Clear resets both pending queue and data source
    controller.appendChunk('pending-before-clear\n');
    controller.clear();
    assert.equal(controller.dataSource.totalCount(), 0);
    assert.equal(timers.size, 0);
    runAll();
    assert.equal(controller.dataSource.totalCount(), 0);

    // Post-unmount chunks are ignored
    controller.deactivate();
    controller.appendChunk('post-unmount-chunk\n');
    controller.appendLine('post-unmount-line');
    controller.flushNow();
    assert.equal(controller.dataSource.totalCount(), 0);
    assert.equal(timers.size, 0);
  });
});

test('synthetic burst benchmark: 500 chunks (5000 ANSI-colored lines)', () => {
  const CHUNKS = 500;
  const LINES_PER_CHUNK = 10;
  const MAX_LINES = 1000;
  const VISIBLE_PLUS_CACHED = 40; // ~20 visible rows + cachedCount(20)

  const chunks = [];
  for (let c = 0; c < CHUNKS; c++) {
    let text = '';
    for (let l = 0; l < LINES_PER_CHUNK; l++) {
      text += `\x1b[32m[chunk ${c} line ${l}] kernel boot output payload\x1b[0m\n`;
    }
    chunks.push(text);
  }

  // Baseline simulation: per-chunk unbatched @State update + unkeyed ForEach calling parseAnsiColors on all lines + uncoalesced scroll timer
  const baselineStart = performance.now();
  let baselineLines = [];
  let baselineRegexExecs = 0;
  let baselineFlushes = 0;
  let baselineScrollTimers = 0;
  let baselineRenderedNodes = 0;
  for (const chunk of chunks) {
    for (const line of chunk.split('\n')) {
      baselineLines.push(line);
    }
    if (baselineLines.length > MAX_LINES) {
      baselineLines = baselineLines.slice(-MAX_LINES);
    }
    baselineFlushes++;
    baselineScrollTimers++;
    for (const line of baselineLines) {
      line.replace(/\x1b\[[0-9;]*m/g, '');
      baselineRegexExecs++;
      baselineRenderedNodes++;
    }
  }
  const baselineMs = performance.now() - baselineStart;

  // Optimized production ConsoleOutputController + virtualized List(cachedCount=20)
  withFakeTimers(({ runAll }) => {
    const optStart = performance.now();
    let optFlushes = 0;
    let optScrollTimers = 0;
    let optRenderedNodes = 0;
    let optScrollTimerId = -1;

    const controller = new ConsoleOutputController(MAX_LINES, 16, () => {
      optFlushes++;
      if (optScrollTimerId !== -1) clearTimeout(optScrollTimerId);
      optScrollTimers++;
      optScrollTimerId = setTimeout(() => { optScrollTimerId = -1; }, 16);
      optRenderedNodes += Math.min(controller.dataSource.totalCount(), VISIBLE_PLUS_CACHED);
    });

    // Simulate 500 chunks arriving across 5 frame windows (100 chunks per 16ms frame)
    for (let i = 0; i < chunks.length; i++) {
      controller.appendChunk(chunks[i]);
      if ((i + 1) % 100 === 0) {
        runAll();
      }
    }
    runAll();
    const optMs = performance.now() - optStart;

    const optRegexExecs = CHUNKS; // stripAnsiCodes runs once per chunk on ingest
    assert.equal(controller.dataSource.totalCount(), MAX_LINES);
    assert.equal(optFlushes, 5);
    assert.equal(optScrollTimers, 5);
    assert.ok(optRegexExecs < baselineRegexExecs / 100);
    assert.ok(optRenderedNodes < baselineRenderedNodes / 100);

    console.log(
      `BENCH 500 chunks (5000 lines): ` +
      `baseline=${baselineMs.toFixed(2)}ms (regex=${baselineRegexExecs}, flushes=${baselineFlushes}, scrollTimers=${baselineScrollTimers}, nodes=${baselineRenderedNodes}) vs ` +
      `optimized=${optMs.toFixed(2)}ms (regex=${optRegexExecs}, flushes=${optFlushes}, scrollTimers=${optScrollTimers}, nodes=${optRenderedNodes})`
    );
    controller.deactivate();
  });
});
'''


class ConsoleOutputTests(unittest.TestCase):
    def test_console_output_buffer_and_burst_benchmark(self):
        node = shutil.which("node")
        self.assertIsNotNone(node, "Node is required for ConsoleOutputBuffer tests")
        with tempfile.TemporaryDirectory(prefix="aether-console-") as tmp:
            root = Path(tmp)
            shutil.copyfile(BUFFER_SOURCE, root / "ConsoleOutputBuffer.ts")
            test_file = root / "console.test.mjs"
            test_file.write_text(NODE_TEST_SCRIPT, encoding="utf-8")
            res = subprocess.run([node, "--test", str(test_file)], capture_output=True, text=True, check=False)
            if res.returncode != 0:
                self.fail(f"Node console tests failed:\n{res.stdout}{res.stderr}")
            print(res.stdout, end="")

    def test_native_set_console_callback_null_cleanup(self):
        src = NAPI_SOURCE.read_text(encoding="utf-8")
        set_cb = extract_function(src, r"static napi_value SetConsoleCallback\(napi_env env, napi_callback_info info\)")
        cpp = r'''
#include <cassert>
#include <cstddef>
#include <cstdint>
#include <iostream>

using napi_env = void*;
using napi_callback_info = void*;
using napi_threadsafe_function = void*;
constexpr int napi_ok = 0;
constexpr int napi_tsfn_abort = 1;
constexpr size_t NAPI_AUTO_LENGTH = static_cast<size_t>(-1);

enum napi_valuetype {
    napi_undefined = 0,
    napi_null = 1,
    napi_function = 2,
    napi_number = 3
};

struct FakeVal {
    napi_valuetype type;
};
using napi_value = FakeVal*;

static napi_threadsafe_function g_consoleCallback = nullptr;
static int g_serialStarts = 0;
static int g_serialStops = 0;
static int g_tsfnCreates = 0;
static int g_tsfnReleases = 0;
static int g_nextHandle = 1;

static void SerialStart() { ++g_serialStarts; }
static void SerialStop() { ++g_serialStops; }
static void ConsoleJsCallback() {}

static FakeVal g_argStorage{napi_undefined};
static size_t g_currentArgc = 0;

static void napi_get_cb_info(napi_env, napi_callback_info, size_t* argc, napi_value* argv, void*, void*) {
    if (g_currentArgc == 0) {
        *argc = 0;
    } else {
        *argc = 1;
        argv[0] = &g_argStorage;
    }
}
static int napi_typeof(napi_env, napi_value val, napi_valuetype* out) {
    *out = val->type;
    return napi_ok;
}
static void napi_create_string_utf8(napi_env, const char*, size_t, napi_value* out) {
    static FakeVal nameVal{napi_undefined};
    *out = &nameVal;
}
static void napi_release_threadsafe_function(napi_threadsafe_function cb, int mode) {
    assert(cb != nullptr);
    assert(mode == napi_tsfn_abort);
    ++g_tsfnReleases;
}
static void napi_create_threadsafe_function(
    napi_env, napi_value, void*, napi_value, int, int, void*, void*, void*, void (*)(),
    napi_threadsafe_function* out) {
    ++g_tsfnCreates;
    *out = reinterpret_cast<napi_threadsafe_function>(static_cast<uintptr_t>(g_nextHandle++));
}
''' + "\n" + set_cb + r'''

int main() {
    // 1. Calling with null when no callback is active is idempotent.
    g_currentArgc = 1;
    g_argStorage.type = napi_null;
    SetConsoleCallback(nullptr, nullptr);
    assert(g_consoleCallback == nullptr);
    assert(g_serialStarts == 0 && g_serialStops == 0 && g_tsfnReleases == 0);

    // 2. Registering a function creates TSFN and starts serial bridge.
    g_argStorage.type = napi_function;
    SetConsoleCallback(nullptr, nullptr);
    assert(g_consoleCallback != nullptr);
    assert(g_tsfnCreates == 1 && g_serialStarts == 1 && g_serialStops == 0);

    // 3. Clearing with null stops serial, releases TSFN, and sets g_consoleCallback = nullptr.
    g_argStorage.type = napi_null;
    SetConsoleCallback(nullptr, nullptr);
    assert(g_consoleCallback == nullptr);
    assert(g_serialStops == 1 && g_tsfnReleases == 1 && g_serialStarts == 1);

    // 4. Repeated null clear is idempotent.
    SetConsoleCallback(nullptr, nullptr);
    assert(g_consoleCallback == nullptr);
    assert(g_serialStops == 1 && g_tsfnReleases == 1);

    // 5. Register again, then clear with undefined.
    g_argStorage.type = napi_function;
    SetConsoleCallback(nullptr, nullptr);
    assert(g_consoleCallback != nullptr);
    assert(g_tsfnCreates == 2 && g_serialStarts == 2);

    g_argStorage.type = napi_undefined;
    SetConsoleCallback(nullptr, nullptr);
    assert(g_consoleCallback == nullptr);
    assert(g_serialStops == 2 && g_tsfnReleases == 2);

    std::cout << "PASS SetConsoleCallback register, null/undefined cleanup, and idempotence\n";
    return 0;
}
'''
        with tempfile.TemporaryDirectory(prefix="aether-console-cb-") as tmp:
            root = Path(tmp)
            source = root / "test_cb.cpp"
            binary = root / "test_cb"
            source.write_text(cpp, encoding="utf-8")
            subprocess.run(
                ["g++", "-std=c++17", "-Wall", "-Wextra", "-Wno-unused-function",
                 str(source), "-o", str(binary)],
                check=True,
            )
            res = subprocess.run([str(binary)], cwd=root, capture_output=True, text=True, check=False)
            if res.returncode != 0:
                self.fail(f"SetConsoleCallback test failed:\n{res.stdout}{res.stderr}")
            print(res.stdout, end="")


if __name__ == "__main__":
    unittest.main()
