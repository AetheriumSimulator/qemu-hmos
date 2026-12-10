"""Regression tests and 1080p dirty-rect benchmark for native VNC XComponent rendering.

Compiles and executes the actual production VNC functions extracted from
entry/src/main/cpp/napi_init.cpp together with entry/src/main/cpp/vnc_dirty_rect.h
using deterministic OHNativeWindow / LibVNCClient test doubles, and exercises
entry/src/main/ets/pages/VNCNativeViewer.ets methods under Node TypeScript stripping.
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
VIEWER_SOURCE = Path(os.environ.get("AETHER_VNC_VIEWER_SOURCE",
                                    ROOT / "entry/src/main/ets/pages/VNCNativeViewer.ets"))
QEMU_DTS = ROOT / "entry/src/main/ets/types/qemu.d.ts"
INDEX_DTS = ROOT / "entry/src/main/cpp/types/libqemu_hmos/Index.d.ts"
resource.setrlimit(resource.RLIMIT_CORE, (0, 0))


def extract_cpp_function(source, signature):
    match = re.search(signature + r"\s*\{", source)
    if not match:
        raise AssertionError("Production C++ function missing: " + signature)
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
    raise AssertionError("Unclosed C++ function: " + signature)


def extract_cpp_struct(source, name):
    match = re.search(r"struct\s+" + name + r"\s*\{", source)
    if not match:
        raise AssertionError("Production C++ struct missing: " + name)
    tokens = r'//[^\n]*|/\*[\s\S]*?\*/|"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])*\''
    masked = re.sub(tokens, lambda item: " " * len(item.group()), source)
    depth = 0
    for offset in range(match.end() - 1, len(source)):
        if masked[offset] == "{":
            depth += 1
        elif masked[offset] == "}":
            depth -= 1
            if depth == 0:
                end = source.find(";", offset)
                if end == -1:
                    raise AssertionError("Missing semicolon after struct " + name)
                return source[match.start():end + 1]
    raise AssertionError("Unclosed C++ struct: " + name)


def extract_ets_method(source, name):
    match = re.search(r"^  (?:private )?(?:async )?" + name + r"\([^\n]*\{\n.*?^  }$",
                      source, re.MULTILINE | re.DOTALL)
    if not match:
        raise AssertionError("Production VNCNativeViewer method missing: " + name)
    return match.group()


def compile_and_run_cpp(code, defines, extra_flags=()):
    with tempfile.TemporaryDirectory(prefix="aether-vnc-") as directory:
        root = Path(directory)
        source = root / "vnc_test.cpp"
        binary = root / "vnc_test"
        source.write_text(code, encoding="utf-8")
        cmd = [
            "g++", "-std=c++17", "-O2", "-pthread", "-Wall", "-Wextra",
            "-Wno-unused-function", "-I", str(CPP),
            *[f"-D{d}" for d in defines],
            *extra_flags,
            str(source), "-o", str(binary),
        ]
        subprocess.run(cmd, check=True)
        result = subprocess.run([str(binary)], check=False, timeout=30,
                                capture_output=True, text=True)
        if result.returncode != 0:
            raise AssertionError(f"C++ harness exited {result.returncode}:\n{result.stdout}{result.stderr}")
        return result.stdout


OHOS_HARNESS_PREFIX = r'''
#include "vnc_dirty_rect.h"
#include <atomic>
#include <cassert>
#include <chrono>
#include <condition_variable>
#include <cstdarg>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <iostream>
#include <map>
#include <memory>
#include <mutex>
#include <new>
#include <poll.h>
#include <string>
#include <thread>
#include <unistd.h>
#include <vector>

// Global allocation counter for verifying zero steady-state heap allocations.
static std::atomic<bool> g_count_allocs{false};
static std::atomic<uint64_t> g_alloc_count{0};

void* operator new(std::size_t sz) {
    if (g_count_allocs.load(std::memory_order_relaxed)) {
        g_alloc_count.fetch_add(1, std::memory_order_relaxed);
    }
    if (void* p = std::malloc(sz ? sz : 1)) {
        return p;
    }
    throw std::bad_alloc();
}
void operator delete(void* p) noexcept { std::free(p); }
void operator delete(void* p, std::size_t) noexcept { std::free(p); }

static void HilogPrint(const std::string&) {}

// Minimal LibVNCClient test doubles
using rfbBool = int;
#ifndef TRUE
#define TRUE 1
#define FALSE 0
#endif

struct rfbPixelFormat {
    int bitsPerPixel = 0;
    int depth = 0;
    int bigEndian = 0;
    int trueColour = 0;
    int redMax = 0, greenMax = 0, blueMax = 0;
    int redShift = 0, greenShift = 0, blueShift = 0;
};

struct rfbAppData {
    rfbBool shareDesktop = FALSE;
    const char* encodingsString = nullptr;
};

struct rfbClient {
    int width = 0;
    int height = 0;
    uint8_t* frameBuffer = nullptr;
    rfbPixelFormat format{};
    rfbAppData appData{};
    rfbBool (*MallocFrameBuffer)(rfbClient*) = nullptr;
    void (*GotFrameBufferUpdate)(rfbClient*, int, int, int, int) = nullptr;
    int canHandleNewFBSize = 0;
    char* serverHost = nullptr;
    int serverPort = 0;
    void* clientData = nullptr;
};

static std::string g_last_encodings;
static int g_update_requests = 0;
static rfbClient* rfbGetClient(int, int, int) { return new rfbClient(); }
static void rfbClientSetClientData(rfbClient* cl, void*, void* data) { cl->clientData = data; }
static void* rfbClientGetClientData(rfbClient* cl, void*) { return cl->clientData; }
static rfbBool rfbClientConnect(rfbClient* cl) {
    g_last_encodings = cl->appData.encodingsString ? cl->appData.encodingsString : "";
    return TRUE;
}
static rfbBool rfbClientInitialise(rfbClient* cl) {
    cl->width = 640;
    cl->height = 480;
    return cl->MallocFrameBuffer ? cl->MallocFrameBuffer(cl) : TRUE;
}
static void rfbClientCleanup(rfbClient* cl) {
    if (!cl) return;
    if (cl->frameBuffer) std::free(cl->frameBuffer);
    if (cl->serverHost) std::free(cl->serverHost);
    delete cl;
}
static rfbBool SendFramebufferUpdateRequest(rfbClient*, int, int, int, int, rfbBool) {
    ++g_update_requests;
    return TRUE;
}
static int WaitForMessage(rfbClient*, unsigned int) {
    std::this_thread::sleep_for(std::chrono::milliseconds(5));
    return 0;
}
static rfbBool HandleRFBServerMessage(rfbClient*) { return TRUE; }

// Minimal OHNativeWindow / OH_NativeBuffer test doubles
enum {
    SET_BUFFER_GEOMETRY = 1,
    SET_FORMAT = 2,
    SET_USAGE = 3,
    NATIVEBUFFER_PIXEL_FMT_BGRA_8888 = 12,
    NATIVEBUFFER_USAGE_CPU_READ = 1,
    NATIVEBUFFER_USAGE_CPU_WRITE = 2,
    NATIVEBUFFER_USAGE_CPU_READ_OFTEN = 4,
    NATIVEBUFFER_USAGE_MEM_DMA = 8,
};

struct Region {
    struct Rect {
        int32_t x;
        int32_t y;
        uint32_t w;
        uint32_t h;
    };
    Rect* rects;
    int32_t rectNumber;
};

struct OH_NativeBuffer_Config {
    int32_t width = 0;
    int32_t height = 0;
    int32_t stride = 0;
};

struct OH_NativeBuffer {
    int32_t width = 0;
    int32_t height = 0;
    int32_t stride = 0;
    std::vector<uint8_t> mem;
};

struct OHNativeWindowBuffer {
    OH_NativeBuffer nb;
};

struct OHNativeWindow {
    uint64_t surfaceId = 0;
    int32_t geomW = 0;
    int32_t geomH = 0;
    std::array<OHNativeWindowBuffer, 3> slots;
    size_t nextSlot = 0;
};

struct FlushRecord {
    uintptr_t bufferKey = 0;
    int32_t x = 0, y = 0;
    uint32_t w = 0, h = 0;
    int32_t bufW = 0, bufH = 0;
    uint64_t surfaceId = 0;
    std::vector<uint8_t> snapshot;
};

static std::mutex g_mock_win_mtx;
static std::condition_variable g_mock_win_cv;
static std::vector<FlushRecord> g_flushes;
static int g_geom_changes = 0;
static bool g_record_snapshots = true;
static uint64_t g_total_flushes = 0;

static int OH_NativeWindow_CreateNativeWindowFromSurfaceId(uint64_t surfaceId, OHNativeWindow** win) {
    auto* w = new OHNativeWindow();
    w->surfaceId = surfaceId;
    *win = w;
    return 0;
}

static void OH_NativeWindow_DestroyNativeWindow(OHNativeWindow* win) {
    delete win;
}

static int OH_NativeWindow_NativeWindowHandleOpt(OHNativeWindow* win, int code, ...) {
    va_list ap;
    va_start(ap, code);
    if (code == SET_BUFFER_GEOMETRY) {
        int w = va_arg(ap, int);
        int h = va_arg(ap, int);
        win->geomW = w;
        win->geomH = h;
        for (auto& slot : win->slots) {
            slot.nb.width = w;
            slot.nb.height = h;
            slot.nb.stride = w * 4;
            slot.nb.mem.assign(static_cast<size_t>(w) * static_cast<size_t>(h) * 4, 0xCC);
        }
        ++g_geom_changes;
    } else if (code == SET_FORMAT) {
        (void)va_arg(ap, int);
    } else if (code == SET_USAGE) {
        (void)va_arg(ap, uint64_t);
    }
    va_end(ap);
    return 0;
}

static int OH_NativeWindow_NativeWindowRequestBuffer(OHNativeWindow* win, OHNativeWindowBuffer** buf, int* fenceFd) {
    *buf = &win->slots[win->nextSlot % win->slots.size()];
    win->nextSlot++;
    *fenceFd = -1;
    return 0;
}

static int OH_NativeWindow_NativeWindowAbortBuffer(OHNativeWindow*, OHNativeWindowBuffer*) {
    return 0;
}

static int OH_NativeBuffer_FromNativeWindowBuffer(OHNativeWindowBuffer* wndBuf, OH_NativeBuffer** nb) {
    *nb = &wndBuf->nb;
    return 0;
}

static void OH_NativeBuffer_GetConfig(OH_NativeBuffer* nb, OH_NativeBuffer_Config* cfg) {
    cfg->width = nb->width;
    cfg->height = nb->height;
    cfg->stride = nb->stride;
}

static int OH_NativeBuffer_Map(OH_NativeBuffer* nb, void** virAddr) {
    *virAddr = nb->mem.data();
    return 0;
}

static int OH_NativeBuffer_Unmap(OH_NativeBuffer*) {
    return 0;
}

static int OH_NativeWindow_NativeWindowFlushBuffer(OHNativeWindow* win, OHNativeWindowBuffer* wndBuf, int, Region region) {
    std::lock_guard<std::mutex> lk(g_mock_win_mtx);
    ++g_total_flushes;
    if (g_record_snapshots) {
        FlushRecord rec{};
        rec.bufferKey = reinterpret_cast<uintptr_t>(wndBuf);
        if (region.rects && region.rectNumber > 0) {
            rec.x = region.rects[0].x;
            rec.y = region.rects[0].y;
            rec.w = region.rects[0].w;
            rec.h = region.rects[0].h;
        }
        rec.bufW = wndBuf->nb.width;
        rec.bufH = wndBuf->nb.height;
        rec.surfaceId = win->surfaceId;
        rec.snapshot = wndBuf->nb.mem;
        g_flushes.push_back(std::move(rec));
    }
    g_mock_win_cv.notify_all();
    return 0;
}

static int g_vnc_clientdata_tag = 0;
'''


class VncRenderingTests(unittest.TestCase):
    def _extract_production_vnc_cpp(self):
        source = NAPI_SOURCE.read_text(encoding="utf-8")
        parts = [
            extract_cpp_struct(source, "VncSession"),
            extract_cpp_function(source, r"static void VncRenderWorker\(VncSession\* s\)"),
            extract_cpp_function(source, r"static rfbBool VncMallocFB\(rfbClient\* cl\)"),
            extract_cpp_function(source, r"static void VncGotUpdate\(rfbClient\* cl, int x, int y, int w, int h\)"),
            extract_cpp_function(source, r"static void VncWorker\(VncSession\* s\)"),
            extract_cpp_function(source, r"static void VncStopAndCleanupAsync\(VncSession\* s, bool clearSurface = true\)"),
            extract_cpp_function(source, r"static void VncConnectAsync\(VncSession\* s, uint32_t seq, std::string host, int port\)"),
        ]
        return "\n\n".join(parts)

    def test_dirty_rect_encodings_and_buffer_queue_correctness(self):
        prod = self._extract_production_vnc_cpp()
        test_main = r'''
static void fillRect(uint8_t* fb, int fbW, int x, int y, int w, int h, uint8_t b, uint8_t g, uint8_t r) {
    for (int row = y; row < y + h; ++row) {
        for (int col = x; col < x + w; ++col) {
            size_t off = (static_cast<size_t>(row) * static_cast<size_t>(fbW) + static_cast<size_t>(col)) * 4;
            fb[off + 0] = b;
            fb[off + 1] = g;
            fb[off + 2] = r;
            fb[off + 3] = 255;
        }
    }
}

static void waitForFlushes(uint64_t expected) {
    std::unique_lock<std::mutex> lk(g_mock_win_mtx);
    bool ok = g_mock_win_cv.wait_for(lk, std::chrono::seconds(5), [&]() {
        return g_total_flushes >= expected;
    });
    assert(ok && "Timed out waiting for VncRenderWorker flush");
}

int main() {
    // 1. Verify encoding negotiation (with zlib enabled via -DLIBVNCSERVER_HAVE_LIBZ=1)
    {
        VncSession s;
        s.connect_seq.store(1);
        s.connecting.store(true);
        VncConnectAsync(&s, 1, "127.0.0.1", 5901);
        assert(!g_last_encodings.empty());
        assert(g_last_encodings != "raw");
        assert(g_last_encodings.find("copyrect") != std::string::npos);
        assert(g_last_encodings.find("hextile") != std::string::npos);
        assert(g_last_encodings.find("zrle") != std::string::npos);
        assert(g_last_encodings.find("tight") == std::string::npos);
        // Also verify non-zlib encoding list excludes tight and is not raw-only
        std::string noZlib = aether::vnc::VncPreferredEncodings(false);
        assert(noZlib != "raw");
        assert(noZlib.find("copyrect") != std::string::npos);
        assert(noZlib.find("hextile") != std::string::npos);
        assert(noZlib.find("tight") == std::string::npos);
        assert(noZlib.find("zrle") == std::string::npos);
        VncStopAndCleanupAsync(&s, true);
        std::cout << "PASS encodings negotiation: " << g_last_encodings << "\n";
    }

    // 2. Verify VncMallocFB full-frame reset and VncGotUpdate dirty-rect bounds & copy isolation
    {
        VncSession s;
        rfbClient cl{};
        rfbClientSetClientData(&cl, &g_vnc_clientdata_tag, &s);
        cl.width = 64;
        cl.height = 48;
        assert(VncMallocFB(&cl) == TRUE);
        assert(s.pending_dirty.valid);
        assert(s.pending_dirty.x == 0 && s.pending_dirty.y == 0 &&
               s.pending_dirty.w == 64 && s.pending_dirty.h == 48);

        // Clear pending_dirty and poison s.fb_bgra with 0x55 so we can verify untouched pixels are NOT copied
        s.pending_dirty = {};
        std::fill(s.fb_bgra.begin(), s.fb_bgra.end(), 0x55);
        std::memset(cl.frameBuffer, 0xAA, 64 * 48 * 4);
        fillRect(cl.frameBuffer, 64, 10, 8, 12, 6, 0x11, 0x22, 0x33);

        // Partial update should copy ONLY [10..22) x [8..14)
        VncGotUpdate(&cl, 10, 8, 12, 6);
        assert(s.pending_dirty.valid);
        assert(s.pending_dirty.x == 10 && s.pending_dirty.y == 8 &&
               s.pending_dirty.w == 12 && s.pending_dirty.h == 6);
        // Inside rect was copied
        size_t inside = (8 * 64 + 10) * 4;
        assert(s.fb_bgra[inside] == 0x11 && s.fb_bgra[inside + 1] == 0x22 && s.fb_bgra[inside + 2] == 0x33);
        // Outside rect remained untouched (0x55, NOT 0xAA!)
        assert(s.fb_bgra[0] == 0x55);

        // Out-of-bounds rect is clamped to framebuffer bounds and merged into pending_dirty
        fillRect(cl.frameBuffer, 64, 60, 44, 4, 4, 0x77, 0x88, 0x99);
        VncGotUpdate(&cl, 60, 44, 20, 20);
        assert(s.pending_dirty.x == 10 && s.pending_dirty.y == 8 &&
               s.pending_dirty.w == 54 && s.pending_dirty.h == 40);

        // Negative / empty / fully out-of-bounds rect must not crash or corrupt pending_dirty
        auto prevDirty = s.pending_dirty;
        VncGotUpdate(&cl, -20, -20, 10, 10);
        VncGotUpdate(&cl, 100, 100, 10, 10);
        VncGotUpdate(&cl, 5, 5, 0, 10);
        assert(s.pending_dirty.x == prevDirty.x && s.pending_dirty.y == prevDirty.y &&
               s.pending_dirty.w == prevDirty.w && s.pending_dirty.h == prevDirty.h);

        // Resolution change in VncMallocFB resets pending_dirty to new full frame
        cl.width = 80;
        cl.height = 60;
        assert(VncMallocFB(&cl) == TRUE);
        assert(s.pending_dirty.valid && s.pending_dirty.x == 0 && s.pending_dirty.y == 0 &&
               s.pending_dirty.w == 80 && s.pending_dirty.h == 60);

        std::free(cl.frameBuffer);
        std::cout << "PASS VncGotUpdate clamping, selective copy, merging, and VncMallocFB reset\n";
    }

    // 3. Verify VncRenderWorker rotating 3-slot OHNativeWindow buffer queue & zero steady-state allocations
    {
        g_flushes.clear();
        g_total_flushes = 0;
        g_record_snapshots = true;

        VncSession s;
        rfbClient cl{};
        rfbClientSetClientData(&cl, &g_vnc_clientdata_tag, &s);
        cl.width = 64;
        cl.height = 48;
        assert(VncMallocFB(&cl) == TRUE);

        // Bind surface and start VncRenderWorker
        {
            std::lock_guard<std::mutex> lk(s.surface_mtx);
            s.pending_surface_id = 1001;
            s.pending_surface_w = 64;
            s.pending_surface_h = 48;
            s.surface_dirty.store(true);
        }
        s.render_running.store(true);
        s.render_worker = std::thread(VncRenderWorker, &s);
        s.render_cv.notify_one();

        // Wait for initial paint (triggered by surface bind on already-allocated fb)
        waitForFlushes(1);

        // Frame 1: Full background fill -> slot 0
        fillRect(cl.frameBuffer, 64, 0, 0, 64, 48, 0x10, 0x20, 0x30);
        VncGotUpdate(&cl, 0, 0, 64, 48);
        waitForFlushes(2);

        // Frame 2: Dirty rect R2 -> slot 1 (unseen! must still match full framebuffer!)
        fillRect(cl.frameBuffer, 64, 4, 4, 8, 8, 0xAA, 0x00, 0x00);
        VncGotUpdate(&cl, 4, 4, 8, 8);
        waitForFlushes(3);

        // Frame 3: Dirty rect R3 -> slot 2 (unseen! must still match full framebuffer!)
        fillRect(cl.frameBuffer, 64, 20, 12, 10, 6, 0x00, 0xBB, 0x00);
        VncGotUpdate(&cl, 20, 12, 10, 6);
        waitForFlushes(4);

        // Frame 4: Dirty rect R4 -> rotates back to slot 0 (missed R2 & R3!).
        // Also enable allocation counter during steady-state frames (with snapshot recording disabled for alloc test).
        fillRect(cl.frameBuffer, 64, 40, 24, 12, 8, 0x00, 0x00, 0xCC);
        VncGotUpdate(&cl, 40, 24, 12, 8);
        waitForFlushes(5);

        {
            std::lock_guard<std::mutex> lk(g_mock_win_mtx);
            assert(g_flushes.size() == 5);
            // Check damage rect on Frame 2, 3, 4
            assert(g_flushes[2].x == 4 && g_flushes[2].y == 4 && g_flushes[2].w == 8 && g_flushes[2].h == 8);
            assert(g_flushes[3].x == 20 && g_flushes[3].y == 12 && g_flushes[3].w == 10 && g_flushes[3].h == 6);
            assert(g_flushes[4].x == 40 && g_flushes[4].y == 24 && g_flushes[4].w == 12 && g_flushes[4].h == 8);
            // Frame 4's flushed buffer (slot 0) MUST be 100% pixel-identical to cl.frameBuffer
            // (proving it received R2, R3, and R4 with zero stale pixels!)
            assert(g_flushes[4].snapshot.size() == 64 * 48 * 4);
            assert(std::memcmp(g_flushes[4].snapshot.data(), cl.frameBuffer, 64 * 48 * 4) == 0);
        }

        // Steady-state zero-heap-allocation verification across 20 partial updates
        g_record_snapshots = false;
        g_alloc_count.store(0);
        g_count_allocs.store(true);
        for (int i = 0; i < 20; ++i) {
            fillRect(cl.frameBuffer, 64, (i * 2) % 48, 10, 8, 8, static_cast<uint8_t>(i), 0x44, 0x88);
            VncGotUpdate(&cl, (i * 2) % 48, 10, 8, 8);
            waitForFlushes(6 + static_cast<uint64_t>(i));
        }
        g_count_allocs.store(false);
        assert(g_alloc_count.load() == 0 && "Expected ZERO heap allocations during steady-state frames");

        // Resolution change mid-session
        g_record_snapshots = true;
        cl.width = 96;
        cl.height = 64;
        assert(VncMallocFB(&cl) == TRUE);
        fillRect(cl.frameBuffer, 96, 0, 0, 96, 64, 0x22, 0x44, 0x66);
        VncGotUpdate(&cl, 0, 0, 96, 64);
        waitForFlushes(26);
        {
            std::lock_guard<std::mutex> lk(g_mock_win_mtx);
            const auto& last = g_flushes.back();
            assert(last.bufW == 96 && last.bufH == 64);
            assert(last.snapshot.size() == 96 * 64 * 4);
            assert(std::memcmp(last.snapshot.data(), cl.frameBuffer, 96 * 64 * 4) == 0);
        }

        VncStopAndCleanupAsync(&s, true);
        std::free(cl.frameBuffer);
        std::cout << "PASS VncRenderWorker 3-slot rotating buffer queue, zero steady-state allocs, and resize\n";
    }

    return 0;
}
'''
        out = compile_and_run_cpp(
            OHOS_HARNESS_PREFIX + prod + "\n" + test_main,
            defines=["__OHOS__=1", "LIBVNC_HAVE_CLIENT=1", "LIBVNCSERVER_HAVE_LIBZ=1"],
        )
        print(out, end="")
        self.assertIn("PASS encodings negotiation", out)
        self.assertIn("PASS VncGotUpdate clamping", out)
        self.assertIn("PASS VncRenderWorker 3-slot rotating buffer queue", out)

    def test_non_ohos_fallback_got_update_clamping(self):
        source = NAPI_SOURCE.read_text(encoding="utf-8")
        prod = "\n\n".join([
            extract_cpp_struct(source, "VncSession"),
            extract_cpp_function(source, r"static rfbBool VncMallocFB\(rfbClient\* cl\)"),
            extract_cpp_function(source, r"static void VncGotUpdate\(rfbClient\* cl, int x, int y, int w, int h\)"),
        ])
        prefix = r'''
#include "vnc_dirty_rect.h"
#include <atomic>
#include <cassert>
#include <cstdlib>
#include <cstring>
#include <iostream>
#include <mutex>
#include <thread>
#include <vector>

using rfbBool = int;
#ifndef TRUE
#define TRUE 1
#endif
struct rfbPixelFormat {
    int bitsPerPixel, depth, bigEndian, trueColour;
    int redMax, greenMax, blueMax, redShift, greenShift, blueShift;
};
struct rfbClient {
    int width = 0, height = 0;
    uint8_t* frameBuffer = nullptr;
    rfbPixelFormat format{};
    void* clientData = nullptr;
};
static void* rfbClientGetClientData(rfbClient* cl, void*) { return cl->clientData; }
static rfbBool SendFramebufferUpdateRequest(rfbClient*, int, int, int, int, rfbBool) { return TRUE; }
static int g_vnc_clientdata_tag = 0;
'''
        main_code = r'''
int main() {
    VncSession s;
    rfbClient cl{};
    cl.clientData = &s;
    cl.width = 16;
    cl.height = 16;
    assert(VncMallocFB(&cl) == TRUE);
    std::fill(s.frame.begin(), s.frame.end(), 0x42);
    std::memset(cl.frameBuffer, 0x00, 16 * 16 * 4);
    // Write BGRA=(0x11, 0x22, 0x33, 0x00) at (2, 3)
    size_t off = (3 * 16 + 2) * 4;
    cl.frameBuffer[off + 0] = 0x11;
    cl.frameBuffer[off + 1] = 0x22;
    cl.frameBuffer[off + 2] = 0x33;
    cl.frameBuffer[off + 3] = 0x00;
    VncGotUpdate(&cl, 2, 3, 1, 1);
    // Converted to RGBA=(0x33, 0x22, 0x11, 0xFF) at (2, 3), untouched elsewhere
    assert(s.frame[off + 0] == 0x33 && s.frame[off + 1] == 0x22 &&
           s.frame[off + 2] == 0x11 && s.frame[off + 3] == 0xFF);
    assert(s.frame[0] == 0x42);
    assert(s.seq == 1 && s.dirty);
    std::free(cl.frameBuffer);
    std::cout << "PASS non-OHOS fallback VncGotUpdate selective BGRA->RGBA copy\n";
    return 0;
}
'''
        out = compile_and_run_cpp(
            prefix + prod + "\n" + main_code,
            defines=["LIBVNC_HAVE_CLIENT=1"],
        )
        print(out, end="")
        self.assertIn("PASS non-OHOS fallback", out)

    def test_1080p_dirty_rect_benchmark(self):
        bench_code = r'''
#include "vnc_dirty_rect.h"
#include <atomic>
#include <cassert>
#include <chrono>
#include <cstdint>
#include <cstring>
#include <iomanip>
#include <iostream>
#include <new>
#include <vector>

static std::atomic<bool> g_track{false};
static std::atomic<uint64_t> g_allocs{0};

void* operator new(std::size_t sz) {
    if (g_track.load(std::memory_order_relaxed)) {
        g_allocs.fetch_add(1, std::memory_order_relaxed);
    }
    if (void* p = std::malloc(sz ? sz : 1)) return p;
    throw std::bad_alloc();
}
void operator delete(void* p) noexcept { std::free(p); }
void operator delete(void* p, std::size_t) noexcept { std::free(p); }

int main() {
    constexpr int W = 1920;
    constexpr int H = 1080;
    constexpr int DW = 64;
    constexpr int DH = 64;
    constexpr size_t FULL_BYTES = static_cast<size_t>(W) * H * 4;
    constexpr size_t STRIDE = static_cast<size_t>(W) * 4;
    constexpr int ITERS = 100;

    std::vector<uint8_t> clientFb(FULL_BYTES, 0x2A);
    std::vector<uint8_t> sessionFb(FULL_BYTES, 0x2A);
    std::vector<uint8_t> surfaceSlots[3] = {
        std::vector<uint8_t>(FULL_BYTES, 0x2A),
        std::vector<uint8_t>(FULL_BYTES, 0x2A),
        std::vector<uint8_t>(FULL_BYTES, 0x2A),
    };

    // Baseline (old path): full-frame copy in VncGotUpdate + per-frame vector alloc/copy
    // in VncRenderWorker + full-frame blit to NativeWindow buffer
    g_allocs.store(0);
    g_track.store(true);
    size_t oldBytesTotal = 0;
    auto t0 = std::chrono::steady_clock::now();
    for (int i = 0; i < ITERS; ++i) {
        std::memcpy(sessionFb.data(), clientFb.data(), FULL_BYTES);
        oldBytesTotal += FULL_BYTES;
        std::vector<uint8_t> tmp = sessionFb;
        oldBytesTotal += FULL_BYTES;
        std::memcpy(surfaceSlots[i % 3].data(), tmp.data(), FULL_BYTES);
        oldBytesTotal += FULL_BYTES;
    }
    auto t1 = std::chrono::steady_clock::now();
    g_track.store(false);
    const uint64_t oldAllocs = g_allocs.load();
    const double oldUsPerFrame =
        std::chrono::duration<double, std::micro>(t1 - t0).count() / ITERS;

    // New path: dirty-rect copy in VncGotUpdate + persistent StagingBuffer +
    // BufferQueueDamageTracker partial blit (warm up 3 slots first)
    aether::vnc::StagingBuffer staging;
    aether::vnc::BufferQueueDamageTracker tracker;
    const auto full = aether::vnc::FullFrameRect(W, H);
    auto initSync = staging.SyncFrom(sessionFb.data(), sessionFb.size(), W, H, 1, full);
    assert(initSync.hasData);
    tracker.RecordFrame(initSync.dirty);
    for (int s = 0; s < 3; ++s) {
        uintptr_t key = reinterpret_cast<uintptr_t>(surfaceSlots[s].data());
        auto blit = tracker.ComputeBlitRect(key, W, H);
        aether::vnc::CopyBgraRect(surfaceSlots[s].data(), W, H, STRIDE, staging.Data(), W, H, STRIDE, blit);
        tracker.MarkBufferPresented(key, W, H);
    }

    g_allocs.store(0);
    g_track.store(true);
    size_t newBytesTotal = 0;
    auto t2 = std::chrono::steady_clock::now();
    for (int i = 0; i < ITERS; ++i) {
        const aether::vnc::DirtyRect dirty{100, 100, DW, DH, true};
        newBytesTotal += aether::vnc::CopyBgraRect(
            sessionFb.data(), W, H, STRIDE,
            clientFb.data(), W, H, STRIDE,
            dirty);
        auto sync = staging.SyncFrom(sessionFb.data(), sessionFb.size(), W, H, 1, dirty);
        newBytesTotal += sync.bytesCopied;
        tracker.RecordFrame(sync.dirty);
        uintptr_t key = reinterpret_cast<uintptr_t>(surfaceSlots[i % 3].data());
        auto blit = tracker.ComputeBlitRect(key, W, H);
        newBytesTotal += aether::vnc::CopyBgraRect(
            surfaceSlots[i % 3].data(), W, H, STRIDE,
            staging.Data(), W, H, STRIDE,
            blit);
        tracker.MarkBufferPresented(key, W, H);
    }
    auto t3 = std::chrono::steady_clock::now();
    g_track.store(false);
    const uint64_t newAllocs = g_allocs.load();
    const double newUsPerFrame =
        std::chrono::duration<double, std::micro>(t3 - t2).count() / ITERS;

    const double oldBytesPerFrame = static_cast<double>(oldBytesTotal) / ITERS;
    const double newBytesPerFrame = static_cast<double>(newBytesTotal) / ITERS;
    const double oldFps = 1e6 / oldUsPerFrame;
    const double newFps = 1e6 / newUsPerFrame;

    std::cout << std::fixed << std::setprecision(2)
              << "BENCH 1080p 64x64 dirty update:\n"
              << "  OLD: " << (oldBytesPerFrame / (1024.0 * 1024.0)) << " MiB/frame, "
              << oldAllocs << " allocs/" << ITERS << " frames, "
              << oldUsPerFrame << " us/frame (~" << oldFps << " FPS)\n"
              << "  NEW: " << (newBytesPerFrame / 1024.0) << " KiB/frame, "
              << newAllocs << " allocs/" << ITERS << " frames, "
              << newUsPerFrame << " us/frame (~" << newFps << " FPS)\n"
              << "  REDUCTION: " << (oldBytesPerFrame / newBytesPerFrame) << "x less memory traffic, "
              << (oldUsPerFrame / newUsPerFrame) << "x faster CPU time\n";

    assert(oldAllocs >= static_cast<uint64_t>(ITERS));
    assert(newAllocs == 0);
    assert(newBytesPerFrame * 100.0 < oldBytesPerFrame);
    assert(newUsPerFrame < oldUsPerFrame);
    assert(newFps > 10.0);
    return 0;
}
'''
        out = compile_and_run_cpp(bench_code, defines=[])
        print(out, end="")
        self.assertIn("BENCH 1080p 64x64 dirty update:", out)
        self.assertIn("0 allocs/100 frames", out)

    def test_viewer_xcomponent_surface_and_fallback_behavior(self):
        node = shutil.which("node")
        self.assertIsNotNone(node, "Node 22.6+ is required for TypeScript stripping")
        viewer = VIEWER_SOURCE.read_text(encoding="utf-8")

        # Verify XComponent is present in build() and d.ts declarations match
        self.assertIn("XComponent({", viewer)
        self.assertIn("XComponentType.SURFACE", viewer)
        self.assertIn("vncSetSurface", QEMU_DTS.read_text(encoding="utf-8"))
        self.assertIn("vncClearSurface", QEMU_DTS.read_text(encoding="utf-8"))
        self.assertIn("vncGetInfo", QEMU_DTS.read_text(encoding="utf-8"))
        self.assertIn("vncSetSurface", INDEX_DTS.read_text(encoding="utf-8"))
        self.assertIn("vncClearSurface", INDEX_DTS.read_text(encoding="utf-8"))
        self.assertIn("vncGetInfo", INDEX_DTS.read_text(encoding="utf-8"))

        methods = [
            "inputApi", "hasSurfaceApi", "autoConnect", "bindSurface",
            "unbindSurface", "handleSurfaceLoad", "handleSurfaceDestroy",
            "enableFallbackPixelMap", "syncVncInfo", "startRendering",
            "startInfoSync", "stopInfoSync", "startFallbackRendering",
            "stopFallbackRendering", "stopRendering", "renderFrame",
            "getContainedSurfaceSize", "clampPos", "mapPointToFrame",
            "handleTouch", "disconnectNative",
        ]
        extracted = "\n".join(extract_ets_method(viewer, m) for m in methods)

        harness = r'''
import assert from 'node:assert/strict';

interface VncPoint { x: number; y: number; }
interface VncSize { width: number; height: number; }
interface QemuVncInputApi {
  vncSendPointer?: (id: number, x: number, y: number, buttonMask: number) => boolean;
  vncSendKey?: (id: number, keysym: number, down: boolean) => boolean;
}
interface TouchEvent { type: number; touches: { x: number; y: number }[]; }
const TouchType = { Down: 0, Up: 1, Move: 2, Cancel: 3 };

let createPixelMapCalls = 0;
const image = {
  PixelMapFormat: { RGBA_8888: 3 },
  AlphaType: { OPAQUE: 1 },
  createPixelMap: async () => { createPixelMapCalls++; return { release: () => {} }; }
};
const hilog = { info: () => {}, warn: () => {}, error: () => {} };

let nextTimerId = 1;
const timers = new Map<number, () => void>();
const setInterval = (cb: () => void, _ms: number): number => {
  const id = nextTimerId++;
  timers.set(id, cb);
  return id;
};
const clearInterval = (id: number): void => { timers.delete(id); };

let setSurfaceResult = true;
let setSurfaceCalls: { id: number; sid: string; w: number; h: number }[] = [];
let clearSurfaceCalls: number[] = [];
let getFrameCalls = 0;
let pointerCalls: { id: number; x: number; y: number; mask: number }[] = [];
let mockInfo = { width: 0, height: 0, connected: false };

const qemu = {
  vncAvailable: () => true,
  vncCreate: () => 42,
  vncConnect: (_id: number, _h: string, _p: number) => true,
  vncDisconnect: (_id: number) => {},
  vncGetFrame: (_id: number) => { getFrameCalls++; return { width: 640, height: 480, pixels: new ArrayBuffer(16) }; },
  vncGetInfo: (_id: number) => mockInfo,
  vncSetSurface: (id: number, sid: string, w: number, h: number) => {
    setSurfaceCalls.push({ id, sid, w, h });
    return setSurfaceResult;
  },
  vncClearSurface: (id: number) => { clearSurfaceCalls.push(id); return true; },
  vncSendPointer: (id: number, x: number, y: number, mask: number) => {
    pointerCalls.push({ id, x, y, mask });
    return true;
  },
};

class ViewerHarness {
  vncHost = '127.0.0.1';
  vncPort = 5901;
  status = '准备中';
  connected = false;
  hasFrame = false;
  frameWidth = 640;
  frameHeight = 480;
  pixelMap: { release: () => void } | null = null;
  useFallbackPixelMap = false;
  viewWidth = 1280;
  viewHeight = 800;
  sessionId = -1;
  xComponentController = { getXComponentSurfaceId: () => '987654321' };
  surfaceId = '';
  surfaceBound = false;
  sawNativeConnected = false;
  infoTimer = -1;
  renderTimer = -1;
  renderInFlight = false;
  buttonMask = 0;
''' + extracted + r'''
}

// 1. OHOS XComponent path: zero vncGetFrame and zero createPixelMap calls
const v = new ViewerHarness();
await v.autoConnect();
assert.equal(v.connected, true);
assert.equal(v.useFallbackPixelMap, false);
v.handleSurfaceLoad();
assert.equal(setSurfaceCalls.length, 1);
assert.equal(setSurfaceCalls[0].sid, '987654321');
assert.equal(v.surfaceBound, true);

// Sync while async connect is still handshaking (connected=false before sawNativeConnected)
v.syncVncInfo();
assert.equal(v.connected, true, 'must not disconnect during async handshake');
assert.equal(v.hasFrame, false);

// Guest comes online at 1920x1080
mockInfo = { width: 1920, height: 1080, connected: true };
v.syncVncInfo();
assert.equal(v.frameWidth, 1920);
assert.equal(v.frameHeight, 1080);
assert.equal(v.hasFrame, true);
assert.equal(getFrameCalls, 0, 'surface mode must not call vncGetFrame');
assert.equal(createPixelMapCalls, 0, 'surface mode must not call createPixelMap');

// Aspect-ratio contained size for 1920x1080 inside 1280x800 => 1280x720
const sz = v.getContainedSurfaceSize();
assert.equal(sz.width, 1280);
assert.equal(sz.height, 720);

// Center touch (640, 400) maps to center of 1920x1080 => (960, 540)
v.handleTouch({ type: TouchType.Down, touches: [{ x: 640, y: 400 }] });
assert.equal(pointerCalls.length, 1);
assert.equal(pointerCalls[0].x, 960);
assert.equal(pointerCalls[0].y, 540);
assert.equal(pointerCalls[0].mask, 1);

// Surface destroy unbinds via vncClearSurface
v.handleSurfaceDestroy();
assert.deepEqual(clearSurfaceCalls, [42]);
assert.equal(v.surfaceBound, false);

// 2. Non-OHOS fallback path: vncSetSurface returns false -> activates fallback PixelMap
setSurfaceResult = false;
const fb = new ViewerHarness();
await fb.autoConnect();
fb.handleSurfaceLoad();
assert.equal(fb.surfaceBound, false);
assert.equal(fb.useFallbackPixelMap, true);
await fb.renderFrame();
assert.equal(getFrameCalls, 1);
assert.equal(createPixelMapCalls, 1);
fb.stopRendering();
fb.disconnectNative();
console.log('PASS VNCNativeViewer XComponent surface, vncGetInfo sync, coordinate mapping, and fallback');
'''
        with tempfile.TemporaryDirectory(prefix="aether-vnc-ui-") as directory:
            path = Path(directory) / "viewer.test.mts"
            path.write_text(harness, encoding="utf-8")
            result = subprocess.run([node, "--experimental-strip-types", str(path)],
                                    capture_output=True, text=True, timeout=30)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            print(result.stdout, end="")


if __name__ == "__main__":
    unittest.main()
