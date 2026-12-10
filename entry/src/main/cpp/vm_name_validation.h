#pragma once

#include <cctype>
#include <cerrno>
#include <cstddef>
#include <cstdio>
#include <cstring>
#include <fcntl.h>
#include <filesystem>
#include <string>
#include <sys/stat.h>
#include <unistd.h>

namespace aether {

inline constexpr size_t kMaxVmNameLength = 64;
inline constexpr const char* kVmStorageBaseDir = "/data/storage/el2/base/haps/entry/files/vms";

// Strict VM name allowlist: [A-Za-z0-9._-], 1..64 chars, rejecting ".", "..",
// any ".." substring, path separators, NUL bytes, whitespace, quotes, and
// shell/QMP metacharacters.
inline bool IsValidVmName(const std::string& name)
{
    if (name.empty() || name.size() > kMaxVmNameLength) {
        return false;
    }
    if (name == "." || name == ".." || name.find("..") != std::string::npos) {
        return false;
    }
    for (unsigned char c : name) {
        if (!(std::isalnum(c) || c == '.' || c == '_' || c == '-')) {
            return false;
        }
    }
    return true;
}

inline bool IsValidVmName(const char* name)
{
    if (!name || !*name) {
        return false;
    }
    return IsValidVmName(std::string(name));
}

// Checks whether `candidate` is strictly contained within `baseDir` (i.e. has
// `baseDir/` as a prefix after lexical normalization and weakly_canonical
// resolution).
inline bool IsPathContainedInBase(const std::string& baseDir, const std::string& candidate)
{
    if (baseDir.empty() || candidate.empty()) {
        return false;
    }
    if (candidate.find('\0') != std::string::npos) {
        return false;
    }

    namespace fs = std::filesystem;
    const fs::path basePath = fs::path(baseDir).lexically_normal();
    const fs::path candPath = fs::path(candidate).lexically_normal();

    auto hasPrefix = [](const fs::path& base, const fs::path& target) -> bool {
        std::string baseStr = base.generic_string();
        std::string targetStr = target.generic_string();
        while (baseStr.size() > 1 && baseStr.back() == '/') {
            baseStr.pop_back();
        }
        if (targetStr.size() <= baseStr.size()) {
            return false;
        }
        if (targetStr.compare(0, baseStr.size(), baseStr) != 0) {
            return false;
        }
        return baseStr == "/" || targetStr[baseStr.size()] == '/';
    };

    if (!hasPrefix(basePath, candPath)) {
        return false;
    }

    std::error_code baseEc;
    std::error_code candEc;
    const fs::path canonBase = fs::weakly_canonical(basePath, baseEc);
    const fs::path canonCand = fs::weakly_canonical(candPath, candEc);
    if (!baseEc && !candEc) {
        if (!hasPrefix(canonBase, canonCand)) {
            return false;
        }
    }

    return true;
}

// Builds a child path `<baseDir>/<vmName><suffix>` after validating `vmName`
// and verifying base-directory containment.
inline bool BuildContainedPath(const std::string& baseDir,
                               const std::string& vmName,
                               const std::string& suffix,
                               std::string& outPath)
{
    outPath.clear();
    if (!IsValidVmName(vmName) || baseDir.empty()) {
        return false;
    }
    if (suffix.find('\0') != std::string::npos || suffix.find("..") != std::string::npos) {
        return false;
    }

    std::string normalizedBase = baseDir;
    while (normalizedBase.size() > 1 && normalizedBase.back() == '/') {
        normalizedBase.pop_back();
    }

    std::string candidate = normalizedBase + "/" + vmName + suffix;
    if (!IsPathContainedInBase(normalizedBase, candidate)) {
        return false;
    }

    outPath = std::move(candidate);
    return true;
}

// Validates a screenshot output path for QMP `screendump`: rejects empty paths,
// NUL bytes, ASCII control characters, quotes, backslashes, `..` traversal
// segments, and paths outside `baseDir`.
inline bool ValidateScreenshotOutputPath(const std::string& outputPath,
                                         const std::string& baseDir = kVmStorageBaseDir)
{
    if (outputPath.empty() || baseDir.empty()) {
        return false;
    }
    for (unsigned char c : outputPath) {
        if (c < 0x20 || c == 0x7f || c == '"' || c == '\\') {
            return false;
        }
    }
    namespace fs = std::filesystem;
    const fs::path rawPath(outputPath);
    if (!rawPath.is_absolute()) {
        return false;
    }
    for (const auto& part : rawPath) {
        if (part == "..") {
            return false;
        }
    }
    return IsPathContainedInBase(baseDir, outputPath);
}

// RFC 8259 compliant JSON string content escaping (without surrounding quotes).
inline std::string JsonEscape(const std::string& value)
{
    std::string escaped;
    escaped.reserve(value.size() + 2);
    for (unsigned char c : value) {
        switch (c) {
            case '\\': escaped += "\\\\"; break;
            case '"': escaped += "\\\""; break;
            case '\b': escaped += "\\b"; break;
            case '\f': escaped += "\\f"; break;
            case '\n': escaped += "\\n"; break;
            case '\r': escaped += "\\r"; break;
            case '\t': escaped += "\\t"; break;
            default:
                if (c < 0x20) {
                    char buf[7];
                    std::snprintf(buf, sizeof(buf), "\\u%04x", c);
                    escaped += buf;
                } else {
                    escaped += static_cast<char>(c);
                }
                break;
        }
    }
    return escaped;
}

// Single-quote shell escaping for legacy command lines.
inline std::string ShellQuote(const std::string& value)
{
    std::string quoted = "'";
    for (char c : value) {
        if (c == '\'') {
            quoted += "'\\''";
        } else {
            quoted += c;
        }
    }
    quoted += "'";
    return quoted;
}

// Recursive POSIX mkdir() helper (avoids invoking /bin/sh via system()).
inline bool CreateDirectoriesRecursive(const std::string& path)
{
    if (path.empty()) {
        return false;
    }
    size_t pos = 0;
    while ((pos = path.find('/', pos + 1)) != std::string::npos) {
        std::string dir = path.substr(0, pos);
        if (!dir.empty() && mkdir(dir.c_str(), 0755) != 0 && errno != EEXIST) {
            return false;
        }
    }
    return mkdir(path.c_str(), 0755) == 0 || errno == EEXIST;
}

// Direct POSIX file copy (replaces system("cp ...")).
inline bool CopyFilePosix(const std::string& src, const std::string& dst)
{
    int inFd = open(src.c_str(), O_RDONLY);
    if (inFd < 0) {
        return false;
    }
    int outFd = open(dst.c_str(), O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (outFd < 0) {
        close(inFd);
        return false;
    }
    char buf[8192];
    bool ok = true;
    while (true) {
        ssize_t r = read(inFd, buf, sizeof(buf));
        if (r == 0) {
            break;
        }
        if (r < 0) {
            if (errno == EINTR) {
                continue;
            }
            ok = false;
            break;
        }
        ssize_t written = 0;
        while (written < r) {
            ssize_t w = write(outFd, buf + written, static_cast<size_t>(r - written));
            if (w < 0) {
                if (errno == EINTR) {
                    continue;
                }
                ok = false;
                break;
            }
            written += w;
        }
        if (!ok) {
            break;
        }
    }
    if (close(outFd) != 0) {
        ok = false;
    }
    close(inFd);
    return ok;
}

// Direct POSIX zero-filled file creation (replaces system("dd if=/dev/zero ...")).
inline bool CreateZeroFilePosix(const std::string& dst, size_t sizeBytes)
{
    int outFd = open(dst.c_str(), O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (outFd < 0) {
        return false;
    }
    bool ok = (ftruncate(outFd, static_cast<off_t>(sizeBytes)) == 0);
    if (close(outFd) != 0) {
        ok = false;
    }
    return ok;
}

// Shared loopback-by-default VNC & hostfwd formatting helpers.
inline std::string FormatLoopbackHostfwd(int hostPort, int guestPort)
{
    return "hostfwd=tcp:127.0.0.1:" + std::to_string(hostPort) + "-:" + std::to_string(guestPort);
}

inline std::string FormatLoopbackHostfwdAdd(int hostPort, int guestPort)
{
    return "hostfwd_add tcp:127.0.0.1:" + std::to_string(hostPort) + "-:" + std::to_string(guestPort);
}

inline std::string FormatLoopbackVncDisplay(int displayNum, const std::string& extraOpts = "")
{
    const int safeDisplay = displayNum >= 0 ? displayNum : 0;
    std::string out = "127.0.0.1:" + std::to_string(safeDisplay);
    if (!extraOpts.empty()) {
        out += "," + extraOpts;
    }
    return out;
}

inline std::string FormatMonitorChangeVnc(int displayNum)
{
    const int safeDisplay = displayNum >= 0 ? displayNum : 0;
    return "change vnc 127.0.0.1:" + std::to_string(safeDisplay);
}

// Normalizes and validates a QEMU VNC argument:
// - Strips optional "vnc=" prefix and any removed "websocket=..." option.
// - Normalizes hostless ":<display>" to "127.0.0.1:<display>".
// - Accepts loopback hosts ("127.0.0.1", "localhost", "[::1]", "::1").
// - Rejects non-loopback hosts (e.g. "0.0.0.0:1") unless `allowExternalVnc` is
//   true AND VNC authentication is enabled ("password=on", "sasl=on", or
//   "tls-creds=").
inline bool SanitizeAndValidateVncArg(const std::string& rawDisplay,
                                      bool allowExternalVnc,
                                      std::string& outVncArg,
                                      std::string& outError)
{
    outVncArg.clear();
    outError.clear();

    std::string vncArg = rawDisplay;
    if (vncArg.rfind("vnc=", 0) == 0) {
        vncArg = vncArg.substr(4);
    }

    for (unsigned char c : vncArg) {
        if (c < 0x20 || c == 0x7f || std::isspace(c)) {
            outError = "VNC display contains invalid control or whitespace characters";
            return false;
        }
    }

    // Remove legacy websocket= parameter if present.
    const std::string wsKey = "websocket=";
    size_t wsPos = vncArg.find(wsKey);
    while (wsPos != std::string::npos) {
        size_t start = wsPos;
        if (start > 0 && vncArg[start - 1] == ',') {
            start -= 1;
        }
        size_t end = vncArg.find(',', wsPos);
        if (end == std::string::npos) {
            end = vncArg.size();
        } else if (start == 0) {
            end += 1;
        }
        vncArg.erase(start, end - start);
        wsPos = vncArg.find(wsKey);
    }

    if (vncArg.empty()) {
        outVncArg = FormatLoopbackVncDisplay(1);
        return true;
    }

    const size_t commaPos = vncArg.find(',');
    std::string addrPart = (commaPos == std::string::npos) ? vncArg : vncArg.substr(0, commaPos);
    std::string optsPart = (commaPos == std::string::npos) ? "" : vncArg.substr(commaPos + 1);

    const size_t colonPos = addrPart.rfind(':');
    if (colonPos == std::string::npos) {
        outError = "VNC display must specify :<display>";
        return false;
    }

    std::string host = addrPart.substr(0, colonPos);
    std::string displayStr = addrPart.substr(colonPos + 1);
    if (displayStr.empty()) {
        outError = "VNC display number is missing";
        return false;
    }
    for (unsigned char c : displayStr) {
        if (!std::isdigit(c)) {
            outError = "VNC display number must be numeric";
            return false;
        }
    }

    // Hostless ":1" normalizes to loopback "127.0.0.1:1".
    if (host.empty()) {
        host = "127.0.0.1";
    }

    const bool isLoopback =
        (host == "127.0.0.1" || host == "localhost" || host == "[::1]" || host == "::1");

    if (!isLoopback) {
        if (!allowExternalVnc) {
            outError = "Non-loopback VNC bind '" + host + "' requires explicit allowExternalVnc opt-in";
            return false;
        }
        bool hasAuth = false;
        size_t optStart = 0;
        while (optStart <= optsPart.size()) {
            size_t optEnd = optsPart.find(',', optStart);
            std::string opt = (optEnd == std::string::npos)
                ? optsPart.substr(optStart)
                : optsPart.substr(optStart, optEnd - optStart);
            if (opt == "password=on" || opt == "sasl=on" || opt.rfind("tls-creds=", 0) == 0) {
                hasAuth = true;
                break;
            }
            if (optEnd == std::string::npos) {
                break;
            }
            optStart = optEnd + 1;
        }
        if (!hasAuth) {
            outError = "Non-loopback VNC bind '" + host +
                       "' requires authentication (password=on, sasl=on, or tls-creds=)";
            return false;
        }
    }

    outVncArg = host + ":" + displayStr;
    if (!optsPart.empty()) {
        outVncArg += "," + optsPart;
    }
    return true;
}

} // namespace aether
