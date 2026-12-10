#pragma once

#include <cstddef>

namespace aether {

inline constexpr int kMaxVncDimension = 8192;
inline constexpr size_t kMaxVncFramebufferBytes = 128ULL * 1024ULL * 1024ULL;
inline constexpr size_t kVncBytesPerPixel = 4;

// Validates server-controlled VNC framebuffer dimensions and computes the
// 32bpp BGRA/RGBA byte size using overflow-safe arithmetic.
inline bool ComputeVncFramebufferBytes(int width, int height, size_t& outBytes)
{
    outBytes = 0;
    if (width <= 0 || height <= 0) {
        return false;
    }
    if (width > kMaxVncDimension || height > kMaxVncDimension) {
        return false;
    }

    size_t pixels = 0;
    if (__builtin_mul_overflow(static_cast<size_t>(width), static_cast<size_t>(height), &pixels)) {
        return false;
    }

    size_t bytes = 0;
    if (__builtin_mul_overflow(pixels, kVncBytesPerPixel, &bytes)) {
        return false;
    }

    if (bytes == 0 || bytes > kMaxVncFramebufferBytes) {
        return false;
    }

    outBytes = bytes;
    return true;
}

} // namespace aether
