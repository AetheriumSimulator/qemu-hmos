#pragma once

#include <algorithm>
#include <array>
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <vector>

namespace aether {
namespace vnc {

struct DirtyRect {
    int32_t x = 0;
    int32_t y = 0;
    int32_t w = 0;
    int32_t h = 0;
    bool valid = false;
};

// Conservative encoding list supported by this repository's LibVNCClient build
// (tools/build_libvnc_ohos.sh disables JPEG/PNG/LZO, so "tight" is avoided).
inline const char* VncPreferredEncodings(bool hasZlib)
{
    return hasZlib ? "copyrect zrle zlib hextile rre raw"
                   : "copyrect hextile rre raw";
}

inline DirtyRect FullFrameRect(int32_t fbW, int32_t fbH)
{
    if (fbW <= 0 || fbH <= 0) {
        return {};
    }
    return {0, 0, fbW, fbH, true};
}

inline DirtyRect ClampRect(int32_t x, int32_t y, int32_t w, int32_t h, int32_t fbW, int32_t fbH)
{
    if (fbW <= 0 || fbH <= 0 || w <= 0 || h <= 0) {
        return {};
    }
    const int64_t x0 = std::max<int64_t>(0, x);
    const int64_t y0 = std::max<int64_t>(0, y);
    const int64_t x1 = std::min<int64_t>(fbW, static_cast<int64_t>(x) + w);
    const int64_t y1 = std::min<int64_t>(fbH, static_cast<int64_t>(y) + h);
    if (x1 <= x0 || y1 <= y0) {
        return {};
    }
    return {
        static_cast<int32_t>(x0),
        static_cast<int32_t>(y0),
        static_cast<int32_t>(x1 - x0),
        static_cast<int32_t>(y1 - y0),
        true
    };
}

inline DirtyRect ClampRect(const DirtyRect& rect, int32_t fbW, int32_t fbH)
{
    if (!rect.valid) {
        return {};
    }
    return ClampRect(rect.x, rect.y, rect.w, rect.h, fbW, fbH);
}

inline void MergeDirtyRect(DirtyRect& acc, const DirtyRect& add)
{
    if (!add.valid) {
        return;
    }
    if (!acc.valid) {
        acc = add;
        return;
    }
    const int64_t x0 = std::min<int64_t>(acc.x, add.x);
    const int64_t y0 = std::min<int64_t>(acc.y, add.y);
    const int64_t x1 = std::max<int64_t>(
        static_cast<int64_t>(acc.x) + acc.w,
        static_cast<int64_t>(add.x) + add.w);
    const int64_t y1 = std::max<int64_t>(
        static_cast<int64_t>(acc.y) + acc.h,
        static_cast<int64_t>(add.y) + add.h);
    acc = {
        static_cast<int32_t>(x0),
        static_cast<int32_t>(y0),
        static_cast<int32_t>(x1 - x0),
        static_cast<int32_t>(y1 - y0),
        true
    };
}

// Copies only the clamped dirty rectangle rows between two 32bpp BGRA buffers.
// Returns the total number of bytes copied.
inline size_t CopyBgraRect(
    uint8_t* dst,
    int32_t dstW,
    int32_t dstH,
    size_t dstStrideBytes,
    const uint8_t* src,
    int32_t srcW,
    int32_t srcH,
    size_t srcStrideBytes,
    const DirtyRect& rect)
{
    if (!dst || !src || !rect.valid || dstW <= 0 || dstH <= 0 || srcW <= 0 || srcH <= 0) {
        return 0;
    }
    const DirtyRect clamped = ClampRect(rect, std::min(dstW, srcW), std::min(dstH, srcH));
    if (!clamped.valid) {
        return 0;
    }
    const size_t xOffsetBytes = static_cast<size_t>(clamped.x) * 4;
    const size_t rowCopyBytes = static_cast<size_t>(clamped.w) * 4;
    if (dstStrideBytes < xOffsetBytes + rowCopyBytes || srcStrideBytes < xOffsetBytes + rowCopyBytes) {
        return 0;
    }
    for (int32_t row = clamped.y; row < clamped.y + clamped.h; ++row) {
        const size_t dstOff = static_cast<size_t>(row) * dstStrideBytes + xOffsetBytes;
        const size_t srcOff = static_cast<size_t>(row) * srcStrideBytes + xOffsetBytes;
        std::memcpy(dst + dstOff, src + srcOff, rowCopyBytes);
    }
    return static_cast<size_t>(clamped.h) * rowCopyBytes;
}

// Converts only the clamped dirty rectangle rows from BGRA8888 to opaque RGBA8888.
// Returns the total number of bytes written.
inline size_t CopyBgraToRgbaRect(
    uint8_t* dstRgba,
    int32_t fbW,
    int32_t fbH,
    const uint8_t* srcBgra,
    const DirtyRect& rect)
{
    if (!dstRgba || !srcBgra || !rect.valid || fbW <= 0 || fbH <= 0) {
        return 0;
    }
    const DirtyRect clamped = ClampRect(rect, fbW, fbH);
    if (!clamped.valid) {
        return 0;
    }
    const size_t strideBytes = static_cast<size_t>(fbW) * 4;
    const size_t xOffsetBytes = static_cast<size_t>(clamped.x) * 4;
    const size_t rowBytes = static_cast<size_t>(clamped.w) * 4;
    for (int32_t row = clamped.y; row < clamped.y + clamped.h; ++row) {
        const uint8_t* sRow = srcBgra + static_cast<size_t>(row) * strideBytes + xOffsetBytes;
        uint8_t* dRow = dstRgba + static_cast<size_t>(row) * strideBytes + xOffsetBytes;
        for (size_t i = 0; i < rowBytes; i += 4) {
            dRow[i + 0] = sRow[i + 2];
            dRow[i + 1] = sRow[i + 1];
            dRow[i + 2] = sRow[i + 0];
            dRow[i + 3] = 255;
        }
    }
    return static_cast<size_t>(clamped.h) * rowBytes;
}

// Persistent staging buffer reused across VncRenderWorker frames to avoid
// per-frame heap allocations in steady state.
class StagingBuffer {
public:
    struct SyncResult {
        bool hasData = false;
        bool fullFrame = false;
        DirtyRect dirty;
        size_t bytesCopied = 0;
    };

    SyncResult SyncFrom(
        const uint8_t* srcBgra,
        size_t srcBytes,
        int32_t w,
        int32_t h,
        uint64_t resetGen,
        const DirtyRect& pendingDirty)
    {
        SyncResult res{};
        if (!srcBgra || w <= 0 || h <= 0) {
            return res;
        }
        const size_t expectedBytes = static_cast<size_t>(w) * static_cast<size_t>(h) * 4;
        if (srcBytes < expectedBytes) {
            return res;
        }

        const bool needFullSync =
            (width_ != w) ||
            (height_ != h) ||
            (resetGen_ != resetGen) ||
            (pixels_.size() != expectedBytes);

        if (needFullSync) {
            if (pixels_.size() != expectedBytes) {
                pixels_.resize(expectedBytes);
            }
            std::memcpy(pixels_.data(), srcBgra, expectedBytes);
            width_ = w;
            height_ = h;
            resetGen_ = resetGen;
            res.hasData = true;
            res.fullFrame = true;
            res.dirty = FullFrameRect(w, h);
            res.bytesCopied = expectedBytes;
            return res;
        }

        const DirtyRect clamped = ClampRect(pendingDirty, w, h);
        if (!clamped.valid) {
            return res;
        }
        const size_t stride = static_cast<size_t>(w) * 4;
        res.bytesCopied = CopyBgraRect(
            pixels_.data(), w, h, stride,
            srcBgra, w, h, stride,
            clamped);
        res.hasData = res.bytesCopied > 0;
        res.fullFrame = (clamped.x == 0 && clamped.y == 0 && clamped.w == w && clamped.h == h);
        res.dirty = clamped;
        return res;
    }

    const uint8_t* Data() const { return pixels_.data(); }
    int32_t Width() const { return width_; }
    int32_t Height() const { return height_; }
    size_t Size() const { return pixels_.size(); }
    bool Empty() const { return pixels_.empty(); }

    void InvalidateContent()
    {
        width_ = 0;
        height_ = 0;
    }

private:
    std::vector<uint8_t> pixels_;
    int32_t width_ = 0;
    int32_t height_ = 0;
    uint64_t resetGen_ = 0;
};

// Fixed-size, zero-allocation tracker for rotating OHNativeWindow buffer-queue slots.
// Ensures any unseen/resized/stale buffer receives a full-frame blit from the
// persistent staging buffer, while previously presented slots receive the exact
// union of dirty rectangles accumulated since that slot was last presented.
class BufferQueueDamageTracker {
public:
    static constexpr size_t kMaxTrackedBuffers = 16;
    static constexpr size_t kDamageHistorySize = 16;

    void Reset()
    {
        currentGen_ = 0;
        slotCount_ = 0;
        nextEvictSlot_ = 0;
        for (auto& slot : slots_) {
            slot = {};
        }
        for (auto& entry : history_) {
            entry = {};
        }
    }

    void RecordFrame(const DirtyRect& dirty)
    {
        if (!dirty.valid) {
            return;
        }
        ++currentGen_;
        history_[currentGen_ % kDamageHistorySize] = {currentGen_, dirty};
    }

    DirtyRect ComputeBlitRect(uintptr_t bufferKey, int32_t w, int32_t h) const
    {
        if (w <= 0 || h <= 0) {
            return {};
        }
        const Slot* slot = FindSlot(bufferKey);
        if (!slot || slot->lastGen == 0 || slot->width != w || slot->height != h) {
            return FullFrameRect(w, h);
        }
        if (currentGen_ <= slot->lastGen) {
            return {};
        }
        if ((currentGen_ - slot->lastGen) > kDamageHistorySize) {
            return FullFrameRect(w, h);
        }

        DirtyRect merged{};
        for (uint64_t g = slot->lastGen + 1; g <= currentGen_; ++g) {
            const HistoryEntry& entry = history_[g % kDamageHistorySize];
            if (entry.generation != g || !entry.rect.valid) {
                return FullFrameRect(w, h);
            }
            MergeDirtyRect(merged, entry.rect);
        }
        return ClampRect(merged, w, h);
    }

    void MarkBufferPresented(uintptr_t bufferKey, int32_t w, int32_t h)
    {
        if (bufferKey == 0 || w <= 0 || h <= 0 || currentGen_ == 0) {
            return;
        }
        for (size_t i = 0; i < slotCount_; ++i) {
            if (slots_[i].key == bufferKey) {
                slots_[i].lastGen = currentGen_;
                slots_[i].width = w;
                slots_[i].height = h;
                return;
            }
        }
        size_t idx = 0;
        if (slotCount_ < kMaxTrackedBuffers) {
            idx = slotCount_++;
        } else {
            idx = nextEvictSlot_;
            nextEvictSlot_ = (nextEvictSlot_ + 1) % kMaxTrackedBuffers;
        }
        slots_[idx] = {bufferKey, currentGen_, w, h};
    }

    uint64_t CurrentGeneration() const { return currentGen_; }

private:
    struct Slot {
        uintptr_t key = 0;
        uint64_t lastGen = 0;
        int32_t width = 0;
        int32_t height = 0;
    };

    struct HistoryEntry {
        uint64_t generation = 0;
        DirtyRect rect{};
    };

    const Slot* FindSlot(uintptr_t bufferKey) const
    {
        for (size_t i = 0; i < slotCount_; ++i) {
            if (slots_[i].key == bufferKey) {
                return &slots_[i];
            }
        }
        return nullptr;
    }

    std::array<Slot, kMaxTrackedBuffers> slots_{};
    std::array<HistoryEntry, kDamageHistorySize> history_{};
    uint64_t currentGen_ = 0;
    size_t slotCount_ = 0;
    size_t nextEvictSlot_ = 0;
};

} // namespace vnc
} // namespace aether
