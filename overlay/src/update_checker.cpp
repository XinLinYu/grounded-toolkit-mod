/*
 * 文件：overlay/src/update_checker.cpp
 * 职责：实现 GroundedQoL 的稳定版语义化版本比对、仓库 HTTPS 白名单校验、后台异步 ShellExecuteW 外链跳转，
 *       以及基于 WinHTTP 的 GitHub 正式版自动检查更新与 data/update_state.json 冷却缓存（见 ADR-0008）。
 */

#include "update_checker.h"
#include "dx11_hook.h"

#include <Windows.h>
#include <objbase.h>
#include <shellapi.h>
#include <winhttp.h>

#include <algorithm>
#include <chrono>
#include <cstdio>
#include <ctime>
#include <fstream>
#include <limits>
#include <sstream>
#include <nlohmann/json.hpp>

#ifndef GQOL_APP_VERSION
#define GQOL_APP_VERSION "1.1.2"
#endif

using json = nlohmann::json;

namespace gqol {

namespace {

constexpr const char* kAllowedRepoPrefixLower = "https://github.com/xinlinyu/grounded-toolkit-mod";
constexpr const char* kRelativeRepoTagPrefixLower = "/xinlinyu/grounded-toolkit-mod/releases/tag/";
constexpr size_t kMaxApiResponseBytes = 512 * 1024;

inline char LowerAscii(char c) {
    return (c >= 'A' && c <= 'Z') ? static_cast<char>(c - 'A' + 'a') : c;
}

std::string_view TrimAscii(std::string_view s) {
    while (!s.empty() && (s.front() == ' ' || s.front() == '\t' || s.front() == '\r' || s.front() == '\n')) {
        s.remove_prefix(1);
    }
    while (!s.empty() && (s.back() == ' ' || s.back() == '\t' || s.back() == '\r' || s.back() == '\n')) {
        s.remove_suffix(1);
    }
    return s;
}

bool StartsWithIgnoreCaseAscii(std::string_view text, std::string_view lowerPrefix) {
    if (text.size() < lowerPrefix.size()) return false;
    for (size_t i = 0; i < lowerPrefix.size(); ++i) {
        if (LowerAscii(text[i]) != lowerPrefix[i]) return false;
    }
    return true;
}

bool ParsePositiveIntPart(std::string_view part, int& outVal) {
    if (part.empty() || part.size() > 6) return false;
    int val = 0;
    for (char c : part) {
        if (c < '0' || c > '9') return false;
        val = val * 10 + (c - '0');
    }
    outVal = val;
    return true;
}

long long CurrentUnixEpochSeconds() {
    using namespace std::chrono;
    return duration_cast<seconds>(system_clock::now().time_since_epoch()).count();
}

std::wstring Utf8ToWide(std::string_view utf8) {
    if (utf8.empty()) return {};
    const int needed = MultiByteToWideChar(
        CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), nullptr, 0);
    if (needed <= 0) return {};
    std::wstring out(static_cast<size_t>(needed), L'\0');
    MultiByteToWideChar(CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), out.data(), needed);
    return out;
}

std::string WideToUtf8(std::wstring_view wide) {
    if (wide.empty()) return {};
    const int needed = WideCharToMultiByte(
        CP_UTF8, 0, wide.data(), static_cast<int>(wide.size()), nullptr, 0, nullptr, nullptr);
    if (needed <= 0) return {};
    std::string out(static_cast<size_t>(needed), '\0');
    WideCharToMultiByte(CP_UTF8, 0, wide.data(), static_cast<int>(wide.size()), out.data(), needed, nullptr, nullptr);
    return out;
}

bool WriteTextToWin32Clipboard(std::string_view utf8) {
    const std::wstring wide = Utf8ToWide(utf8);
    if (wide.empty()) return false;
    if (!OpenClipboard(nullptr)) return false;

    EmptyClipboard();
    const size_t bytes = (wide.size() + 1) * sizeof(wchar_t);
    HGLOBAL mem = GlobalAlloc(GMEM_MOVEABLE, bytes);
    if (!mem) {
        CloseClipboard();
        return false;
    }
    void* dst = GlobalLock(mem);
    if (!dst) {
        GlobalFree(mem);
        CloseClipboard();
        return false;
    }
    std::memcpy(dst, wide.c_str(), bytes);
    GlobalUnlock(mem);

    if (!SetClipboardData(CF_UNICODETEXT, mem)) {
        GlobalFree(mem);
        CloseClipboard();
        return false;
    }
    CloseClipboard();
    return true;
}

bool AtomicWriteFile(const std::wstring& path, const std::string& content) {
    const std::wstring tmp = path + L".tmp";
    {
        std::ofstream ofs(tmp, std::ios::binary | std::ios::trunc);
        if (!ofs.is_open()) return false;
        ofs.write(content.data(), static_cast<std::streamsize>(content.size()));
        ofs.flush();
        if (!ofs.good()) return false;
    }
    for (int attempt = 0; attempt < 4; ++attempt) {
        if (MoveFileExW(tmp.c_str(), path.c_str(), MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH) != 0) {
            return true;
        }
        Sleep(1);
    }
    return false;
}

bool IsHorizontalRule(std::string_view line) {
    if (line.size() < 3) return false;
    const char ch = line.front();
    if (ch != '-' && ch != '*' && ch != '_') return false;
    for (char c : line) {
        if (c != ch && c != ' ') return false;
    }
    return true;
}

/// 将单行 Markdown 链接/图片与常见强调符号清洗为纯文本。
std::string CleanMarkdownLine(std::string_view line) {
    std::string out;
    out.reserve(line.size());
    size_t i = 0;
    while (i < line.size()) {
        // 跳过图片标记 ![alt](url)
        if (line[i] == '!' && i + 1 < line.size() && line[i + 1] == '[') {
            const size_t closeBracket = line.find(']', i + 2);
            if (closeBracket != std::string_view::npos &&
                closeBracket + 1 < line.size() && line[closeBracket + 1] == '(') {
                const size_t closeParen = line.find(')', closeBracket + 2);
                if (closeParen != std::string_view::npos) {
                    i = closeParen + 1;
                    continue;
                }
            }
        }
        // 转换链接标记 [label](url) -> label
        if (line[i] == '[') {
            const size_t closeBracket = line.find(']', i + 1);
            if (closeBracket != std::string_view::npos &&
                closeBracket + 1 < line.size() && line[closeBracket + 1] == '(') {
                const size_t closeParen = line.find(')', closeBracket + 2);
                if (closeParen != std::string_view::npos) {
                    out.append(line.substr(i + 1, closeBracket - i - 1));
                    i = closeParen + 1;
                    continue;
                }
            }
        }
        // 剥离 ** / __ / ` 装饰符号
        if (line[i] == '`') {
            ++i;
            continue;
        }
        if ((line[i] == '*' || line[i] == '_') && i + 1 < line.size() && line[i + 1] == line[i]) {
            i += 2;
            continue;
        }
        out.push_back(line[i]);
        ++i;
    }
    return out;
}

/// 在不切断 UTF-8 多字节序列的前提下将字符串截断到不超过 maxBytes 字节。
void TruncateUtf8InPlace(std::string& s, size_t maxBytes) {
    if (s.size() <= maxBytes) return;
    size_t cut = maxBytes;
    while (cut > 0 && (static_cast<unsigned char>(s[cut]) & 0xC0u) == 0x80u) {
        --cut;
    }
    s.resize(cut);
}

std::string ExtractIsoDate(std::string_view publishedAt) {
    if (publishedAt.size() < 10) return {};
    if (publishedAt[4] != '-' || publishedAt[7] != '-') return {};
    for (int idx : {0, 1, 2, 3, 5, 6, 8, 9}) {
        const char c = publishedAt[static_cast<size_t>(idx)];
        if (c < '0' || c > '9') return {};
    }
    return std::string(publishedAt.substr(0, 10));
}

bool IsNetworkDisabledByEnv() {
    wchar_t buf[16]{};
    const DWORD len = GetEnvironmentVariableW(L"GQOL_DISABLE_NETWORK_UPDATE", buf, static_cast<DWORD>(std::size(buf)));
    return len > 0 && buf[0] != L'0';
}

std::wstring BuildUserAgentWide(const std::string& currentVersion) {
    return Utf8ToWide("GroundedQoL/" + currentVersion);
}

HINTERNET OpenWinHttpSession(const std::wstring& userAgent) {
    HINTERNET hSession = WinHttpOpen(
        userAgent.c_str(),
        WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY,
        WINHTTP_NO_PROXY_NAME,
        WINHTTP_NO_PROXY_BYPASS,
        0);
    if (hSession) return hSession;
    return WinHttpOpen(
        userAgent.c_str(),
        WINHTTP_ACCESS_TYPE_DEFAULT_PROXY,
        WINHTTP_NO_PROXY_NAME,
        WINHTTP_NO_PROXY_BYPASS,
        0);
}

} // namespace

const char* GetCurrentAppVersion() {
    return GQOL_APP_VERSION;
}

bool ParseStableSemVer(std::string_view text, SemVer& out) {
    std::string_view s = TrimAscii(text);
    if (s.empty()) return false;
    if (s.front() == 'v' || s.front() == 'V') {
        s.remove_prefix(1);
    }
    if (s.empty()) return false;
    if (s.find('-') != std::string_view::npos || s.find('+') != std::string_view::npos) {
        return false;
    }

    const size_t dot1 = s.find('.');
    if (dot1 == std::string_view::npos) return false;
    const size_t dot2 = s.find('.', dot1 + 1);
    if (dot2 == std::string_view::npos) return false;
    if (s.find('.', dot2 + 1) != std::string_view::npos) return false;

    SemVer parsed{};
    if (!ParsePositiveIntPart(s.substr(0, dot1), parsed.major)) return false;
    if (!ParsePositiveIntPart(s.substr(dot1 + 1, dot2 - dot1 - 1), parsed.minor)) return false;
    if (!ParsePositiveIntPart(s.substr(dot2 + 1), parsed.patch)) return false;

    out = parsed;
    return true;
}

int CompareSemVer(const SemVer& a, const SemVer& b) {
    if (a.major != b.major) return (a.major < b.major) ? -1 : 1;
    if (a.minor != b.minor) return (a.minor < b.minor) ? -1 : 1;
    if (a.patch != b.patch) return (a.patch < b.patch) ? -1 : 1;
    return 0;
}

std::string NormalizeStableVersion(std::string_view text) {
    SemVer v{};
    if (!ParseStableSemVer(text, v)) return {};
    char buf[48];
    std::snprintf(buf, sizeof(buf), "%d.%d.%d", v.major, v.minor, v.patch);
    return buf;
}

bool IsNewerStableVersion(std::string_view candidate, std::string_view current) {
    SemVer cand{};
    SemVer cur{};
    if (!ParseStableSemVer(candidate, cand)) return false;
    if (!ParseStableSemVer(current, cur)) return false;
    return CompareSemVer(cand, cur) > 0;
}

bool IsAllowedProjectUrl(std::string_view url) {
    if (url.empty() || url.size() > 512) return false;
    const std::string_view prefix(kAllowedRepoPrefixLower);
    if (!StartsWithIgnoreCaseAscii(url, prefix)) return false;

    if (url.size() > prefix.size()) {
        const char next = url[prefix.size()];
        if (next != '/' && next != '?' && next != '#') return false;
    }

    for (char c : url) {
        const unsigned char uc = static_cast<unsigned char>(c);
        if (uc <= 0x20u || uc == 0x7Fu || c == '\\' || c == '"' || c == '\'' || c == '<' || c == '>') {
            return false;
        }
    }
    if (url.find("..") != std::string_view::npos) return false;
    return true;
}

std::string CleanReleaseNotesSnippet(std::string_view rawBody, size_t maxBytes, int maxLines) {
    if (rawBody.empty() || maxBytes == 0 || maxLines <= 0) return {};

    // 第一步：统一换行并剥离简单 HTML 标签
    std::string noHtml;
    noHtml.reserve(rawBody.size());
    bool inTag = false;
    for (char c : rawBody) {
        if (c == '\r') continue;
        if (c == '<') {
            inTag = true;
            continue;
        }
        if (c == '>') {
            inTag = false;
            continue;
        }
        if (!inTag) {
            noHtml.push_back(c);
        }
    }

    // 第二步：逐行清洗 Markdown 标记并按行数与 UTF-8 字节上限截断
    std::string result;
    result.reserve(std::min(noHtml.size(), maxBytes + 16));
    int emittedLines = 0;
    bool truncated = false;

    size_t pos = 0;
    while (pos <= noHtml.size()) {
        const size_t nl = noHtml.find('\n', pos);
        const size_t end = (nl == std::string::npos) ? noHtml.size() : nl;
        std::string_view rawLine(noHtml.data() + pos, end - pos);
        pos = (nl == std::string::npos) ? (noHtml.size() + 1) : (nl + 1);

        std::string_view trimmed = TrimAscii(rawLine);
        if (trimmed.empty() || IsHorizontalRule(trimmed)) continue;

        while (!trimmed.empty() && trimmed.front() == '#') {
            trimmed.remove_prefix(1);
        }
        trimmed = TrimAscii(trimmed);
        if (!trimmed.empty() && trimmed.front() == '>') {
            trimmed.remove_prefix(1);
            trimmed = TrimAscii(trimmed);
        }

        std::string cleaned = CleanMarkdownLine(trimmed);
        std::string_view finalLine = TrimAscii(cleaned);
        if (finalLine.empty()) continue;

        if (emittedLines >= maxLines) {
            truncated = true;
            break;
        }

        const size_t sepSize = result.empty() ? 0 : 1;
        if (result.size() + sepSize + finalLine.size() > maxBytes) {
            if (result.empty()) {
                result.assign(finalLine.data(), finalLine.size());
                TruncateUtf8InPlace(result, maxBytes);
            }
            truncated = true;
            break;
        }

        if (!result.empty()) {
            result.push_back('\n');
        }
        result.append(finalLine.data(), finalLine.size());
        ++emittedLines;
    }

    if (truncated && !result.empty()) {
        result.append("\n...");
    }
    return result;
}

bool ParseGitHubReleaseApiJson(std::string_view body, ParsedReleaseInfo& out, std::string& outError) {
    json parsed;
    try {
        parsed = json::parse(body.begin(), body.end());
    } catch (...) {
        outError = "GitHub 返回的数据格式异常";
        return false;
    }

    if (!parsed.is_object()) {
        outError = "GitHub 返回的数据结构无效";
        return false;
    }
    if (parsed.value("draft", false) || parsed.value("prerelease", false)) {
        outError = "最新条目为草稿或预发布版本，已忽略";
        return false;
    }

    const std::string tagName = parsed.value("tag_name", std::string{});
    const std::string normalized = NormalizeStableVersion(tagName);
    if (normalized.empty()) {
        outError = "最新 Release 的版本号格式无法识别";
        return false;
    }

    std::string htmlUrl = parsed.value("html_url", std::string{});
    if (!IsAllowedProjectUrl(htmlUrl)) {
        htmlUrl = std::string(kRepoUrl) + "/releases/tag/v" + normalized;
    }

    out.version = normalized;
    out.releaseUrl = std::move(htmlUrl);
    out.publishedAt = ExtractIsoDate(parsed.value("published_at", std::string{}));
    out.releaseNotes = CleanReleaseNotesSnippet(parsed.value("body", std::string{}));
    return true;
}

bool ParseReleaseRedirectLocation(std::string_view locationHeader, ParsedReleaseInfo& out) {
    std::string_view loc = TrimAscii(locationHeader);
    if (loc.empty()) return false;

    const size_t qPos = loc.find_first_of("?#");
    if (qPos != std::string_view::npos) {
        loc = loc.substr(0, qPos);
    }

    std::string fullUrl;
    if (StartsWithIgnoreCaseAscii(loc, kRelativeRepoTagPrefixLower)) {
        fullUrl = "https://github.com" + std::string(loc);
    }
    if (fullUrl.empty()) {
        fullUrl.assign(loc.data(), loc.size());
    }
    if (!IsAllowedProjectUrl(fullUrl)) return false;

    constexpr std::string_view kTagMarker = "/releases/tag/";
    const size_t markerPos = fullUrl.find(kTagMarker);
    if (markerPos == std::string::npos) return false;

    const std::string_view tagPart = std::string_view(fullUrl).substr(markerPos + kTagMarker.size());
    if (tagPart.empty() || tagPart.find('/') != std::string_view::npos) return false;

    const std::string normalized = NormalizeStableVersion(tagPart);
    if (normalized.empty()) return false;

    out.version = normalized;
    out.releaseUrl = std::move(fullUrl);
    out.publishedAt.clear();
    out.releaseNotes.clear();
    return true;
}

bool ShouldShowUpdateBadge(const UpdateSnapshot& snap, std::string_view ignoredVersion) {
    if (snap.status != UpdateCheckStatus::UpdateAvailable) return false;
    if (!IsNewerStableVersion(snap.latestVersion, snap.currentVersion)) return false;
    if (ignoredVersion.empty()) return true;

    SemVer ignored{};
    if (!ParseStableSemVer(ignoredVersion, ignored)) return true;

    SemVer latest{};
    if (!ParseStableSemVer(snap.latestVersion, latest)) return false;
    return CompareSemVer(latest, ignored) > 0;
}

std::string FormatLocalTimestamp(long long unixEpochSeconds) {
    if (unixEpochSeconds <= 0) return {};
    const std::time_t tt = static_cast<std::time_t>(unixEpochSeconds);
    std::tm localTm{};
    if (localtime_s(&localTm, &tt) != 0) return {};
    char buf[32];
    std::snprintf(
        buf, sizeof(buf), "%04d-%02d-%02d %02d:%02d",
        localTm.tm_year + 1900,
        localTm.tm_mon + 1,
        localTm.tm_mday,
        localTm.tm_hour,
        localTm.tm_min);
    return buf;
}

UpdateChecker::UpdateChecker()
    : m_currentVersion(NormalizeStableVersion(GetCurrentAppVersion())) {
    if (m_currentVersion.empty()) {
        m_currentVersion = "1.1.2";
    }
    auto initSnap = std::make_shared<UpdateSnapshot>();
    initSnap->currentVersion = m_currentVersion;
    m_snapshot = std::move(initSnap);
}

UpdateChecker& UpdateChecker::Instance() {
    // 永生堆单例：进程退出阶段不触发 atexit 析构锁，避免后台分离线程访问已销毁锁闪退
    static UpdateChecker* inst = new UpdateChecker();
    return *inst;
}

void UpdateChecker::Initialize(const std::wstring& dataDir, bool autoCheckEnabled) {
    m_networkDisabled = IsNetworkDisabledByEnv();
    m_statePath = dataDir;
    if (!m_statePath.empty() && m_statePath.back() != L'\\' && m_statePath.back() != L'/') {
        m_statePath.push_back(L'\\');
    }
    m_statePath += L"update_state.json";

    const long long nowEpoch = CurrentUnixEpochSeconds();
    bool withinCooldown = false;
    {
        std::lock_guard<std::mutex> lk(m_snapMutex);
        withinCooldown = LoadCacheLocked(m_currentVersion, nowEpoch);
    }

    {
        std::lock_guard<std::mutex> lk(m_workerMutex);
        if (!m_workerStarted) {
            m_stop.store(false, std::memory_order_release);
            m_workerStarted = true;
            m_workerThread = std::thread(&UpdateChecker::WorkerLoop, this);
        }
    }

    if (autoCheckEnabled && !withinCooldown && !m_networkDisabled) {
        TriggerCheck(false);
    }
}

void UpdateChecker::Shutdown(bool processTerminating) {
    m_stop.store(true, std::memory_order_release);
    m_workerCv.notify_all();

    if (processTerminating) {
        std::lock_guard<std::mutex> lk(m_workerMutex);
        if (m_workerThread.joinable()) {
            m_workerThread.detach();
        }
        m_workerStarted = false;
        return;
    }

    CloseActiveHandles();
    std::thread toJoin;
    {
        std::lock_guard<std::mutex> lk(m_workerMutex);
        if (m_workerThread.joinable()) {
            toJoin = std::move(m_workerThread);
        }
        m_workerStarted = false;
    }
    if (toJoin.joinable()) {
        toJoin.join();
    }
}

void UpdateChecker::TriggerCheck(bool manual) {
    if (m_networkDisabled) {
        if (!manual) return;
        std::lock_guard<std::mutex> lk(m_snapMutex);
        UpdateSnapshot next = *m_snapshot;
        next.status = UpdateCheckStatus::Error;
        next.lastCheckWasManual = true;
        next.errorMessage = "当前运行环境已禁用联网检查";
        PublishSnapshotLocked(next);
        return;
    }

    {
        std::lock_guard<std::mutex> lk(m_workerMutex);
        if (!m_workerStarted) return;
        m_checkRequested = true;
        m_pendingManual = m_pendingManual || manual;
    }
    m_workerCv.notify_one();
}

void UpdateChecker::NotifyAutoCheckEnabled() {
    if (m_networkDisabled) return;
    const auto snap = GetSnapshot();
    const long long nowEpoch = CurrentUnixEpochSeconds();
    const bool withinCooldown =
        snap->lastCheckEpoch > 0 &&
        nowEpoch >= snap->lastCheckEpoch &&
        (nowEpoch - snap->lastCheckEpoch) < kAutoCheckCooldownSeconds;
    if (withinCooldown || snap->status == UpdateCheckStatus::Checking) return;
    TriggerCheck(false);
}

bool UpdateChecker::OpenExternalUrlAsync(std::string_view url) {
    if (!IsAllowedProjectUrl(url)) {
        SetActionFeedback("目标链接未通过安全校验，已拦截");
        OverlayLog("Blocked non-allowlisted external URL request");
        return false;
    }

    std::string urlCopy(url);
    SetActionFeedback("正在调用系统默认浏览器打开链接...");
    std::thread([this, urlCopy = std::move(urlCopy)]() {
        const HRESULT hr = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED | COINIT_DISABLE_OLE1DDE);
        const std::wstring wideUrl = Utf8ToWide(urlCopy);
        const HINSTANCE res = ShellExecuteW(
            nullptr, L"open", wideUrl.c_str(), nullptr, nullptr, SW_SHOWNORMAL);
        if (SUCCEEDED(hr)) {
            CoUninitialize();
        }
        if (reinterpret_cast<INT_PTR>(res) > 32) {
            SetActionFeedback("已调用系统默认浏览器打开链接");
            return;
        }
        const bool copied = WriteTextToWin32Clipboard(urlCopy);
        SetActionFeedback(copied
                              ? "无法自动唤起浏览器，已将链接复制到剪贴板"
                              : "无法自动唤起系统默认浏览器，请手动复制链接");
    }).detach();
    return true;
}

bool UpdateChecker::CopyUrlToClipboard(std::string_view url) {
    if (!IsAllowedProjectUrl(url)) {
        SetActionFeedback("链接未通过安全校验，未复制");
        return false;
    }
    const bool ok = WriteTextToWin32Clipboard(url);
    SetActionFeedback(ok ? "已复制链接到剪贴板" : "复制链接失败，请重试");
    return ok;
}

std::shared_ptr<const UpdateSnapshot> UpdateChecker::GetSnapshot() {
    std::lock_guard<std::mutex> lk(m_snapMutex);
    return m_snapshot;
}

void UpdateChecker::ReloadStateForTest(
    const std::wstring& dataDir,
    const std::string& currentVersionOverride,
    long long nowEpochOverride) {
    m_networkDisabled = true;
    m_statePath = dataDir;
    if (!m_statePath.empty() && m_statePath.back() != L'\\' && m_statePath.back() != L'/') {
        m_statePath.push_back(L'\\');
    }
    m_statePath += L"update_state.json";

    const std::string normalized = NormalizeStableVersion(currentVersionOverride);
    if (!normalized.empty()) {
        m_currentVersion = normalized;
    }

    std::lock_guard<std::mutex> lk(m_snapMutex);
    LoadCacheLocked(m_currentVersion, nowEpochOverride);
}

void UpdateChecker::WorkerLoop() {
    while (!m_stop.load(std::memory_order_acquire)) {
        bool manual = false;
        {
            std::unique_lock<std::mutex> lk(m_workerMutex);
            m_workerCv.wait(lk, [this]() {
                return m_stop.load(std::memory_order_acquire) || m_checkRequested;
            });
            if (m_stop.load(std::memory_order_acquire)) break;
            m_checkRequested = false;
            manual = m_pendingManual;
            m_pendingManual = false;
        }
        PerformCheckOnWorker(manual);
    }
}

void UpdateChecker::PerformCheckOnWorker(bool manual) {
    {
        std::lock_guard<std::mutex> lk(m_snapMutex);
        UpdateSnapshot checking = *m_snapshot;
        checking.status = UpdateCheckStatus::Checking;
        checking.lastCheckWasManual = manual;
        checking.errorMessage.clear();
        PublishSnapshotLocked(checking);
    }

    ParsedReleaseInfo info{};
    bool rateLimited = false;
    bool usedFallback = false;
    std::string errMsg;

    bool ok = FetchLatestViaApi(info, rateLimited, errMsg);
    if (!ok && rateLimited && !m_stop.load(std::memory_order_acquire)) {
        OverlayLog("GitHub Releases API rate-limited; falling back to /releases/latest redirect");
        usedFallback = true;
        errMsg.clear();
        ok = FetchLatestViaRedirect(info, errMsg);
    }

    if (m_stop.load(std::memory_order_acquire)) return;

    if (!ok) {
        std::lock_guard<std::mutex> lk(m_snapMutex);
        UpdateSnapshot failed = *m_snapshot;
        failed.status = UpdateCheckStatus::Error;
        failed.lastCheckWasManual = manual;
        failed.errorMessage = errMsg.empty() ? "无法连接 GitHub（请检查网络或系统代理）" : errMsg;
        PublishSnapshotLocked(failed);
        OverlayLog("Update check failed (manual=%d): %s", manual ? 1 : 0, failed.errorMessage.c_str());
        return;
    }

    const long long nowEpoch = CurrentUnixEpochSeconds();
    SaveCacheToDisk(nowEpoch, info, usedFallback);

    const bool hasUpdate = IsNewerStableVersion(info.version, m_currentVersion);
    {
        std::lock_guard<std::mutex> lk(m_snapMutex);
        UpdateSnapshot done = *m_snapshot;
        done.status = hasUpdate ? UpdateCheckStatus::UpdateAvailable : UpdateCheckStatus::UpToDate;
        done.lastCheckWasManual = manual;
        done.usedRedirectFallback = usedFallback;
        done.fromCache = false;
        done.lastCheckEpoch = nowEpoch;
        done.currentVersion = m_currentVersion;
        done.latestVersion = info.version;
        done.releaseUrl = info.releaseUrl;
        done.publishedAt = info.publishedAt;
        done.releaseNotes = hasUpdate ? info.releaseNotes : std::string{};
        done.errorMessage.clear();
        PublishSnapshotLocked(done);
    }
    OverlayLog("Update check succeeded: current=v%s latest=v%s update=%d fallback=%d",
               m_currentVersion.c_str(), info.version.c_str(), hasUpdate ? 1 : 0, usedFallback ? 1 : 0);
}

bool UpdateChecker::FetchLatestViaApi(ParsedReleaseInfo& out, bool& outRateLimited, std::string& outError) {
    outRateLimited = false;
    const std::wstring ua = BuildUserAgentWide(m_currentVersion);
    HINTERNET hSession = OpenWinHttpSession(ua);
    if (!hSession) {
        outError = "初始化系统网络组件失败";
        return false;
    }

    WinHttpSetTimeouts(hSession, 5000, 5000, 5000, 8000);
    HINTERNET hConnect = WinHttpConnect(hSession, L"api.github.com", INTERNET_DEFAULT_HTTPS_PORT, 0);
    if (!hConnect) {
        WinHttpCloseHandle(hSession);
        outError = "无法连接 GitHub API";
        return false;
    }

    HINTERNET hRequest = WinHttpOpenRequest(
        hConnect,
        L"GET",
        L"/repos/XinLinYu/grounded-toolkit-mod/releases/latest",
        nullptr,
        WINHTTP_NO_REFERER,
        WINHTTP_DEFAULT_ACCEPT_TYPES,
        WINHTTP_FLAG_SECURE);
    if (!hRequest) {
        WinHttpCloseHandle(hConnect);
        WinHttpCloseHandle(hSession);
        outError = "创建更新检查请求失败";
        return false;
    }

    if (!TrackActiveHandles(hSession, hConnect, hRequest)) return false;

    constexpr const wchar_t* kApiHeaders =
        L"Accept: application/vnd.github+json\r\n"
        L"X-GitHub-Api-Version: 2022-11-28\r\n";

    bool ok = false;
    std::string responseBody;
    DWORD statusCode = 0;

    if (WinHttpSendRequest(hRequest, kApiHeaders, static_cast<DWORD>(-1), WINHTTP_NO_REQUEST_DATA, 0, 0, 0) &&
        WinHttpReceiveResponse(hRequest, nullptr)) {
        DWORD statusSize = sizeof(statusCode);
        WinHttpQueryHeaders(
            hRequest,
            WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER,
            WINHTTP_HEADER_NAME_BY_INDEX,
            &statusCode,
            &statusSize,
            WINHTTP_NO_HEADER_INDEX);

        if (statusCode == 403 || statusCode == 429) {
            outRateLimited = true;
            outError = "GitHub API 触发匿名限流";
        }
        if (statusCode == 200) {
            DWORD avail = 0;
            while (!m_stop.load(std::memory_order_acquire) &&
                   WinHttpQueryDataAvailable(hRequest, &avail) && avail > 0) {
                if (responseBody.size() + avail > kMaxApiResponseBytes) {
                    outError = "更新响应体积超出预期";
                    break;
                }
                const size_t prevSize = responseBody.size();
                responseBody.resize(prevSize + avail);
                DWORD bytesRead = 0;
                if (!WinHttpReadData(hRequest, responseBody.data() + prevSize, avail, &bytesRead)) {
                    responseBody.resize(prevSize);
                    outError = "读取 GitHub 响应失败";
                    break;
                }
                responseBody.resize(prevSize + bytesRead);
            }
            if (outError.empty() && !responseBody.empty()) {
                ok = ParseGitHubReleaseApiJson(responseBody, out, outError);
            }
        }
        if (!ok && outError.empty()) {
            char msg[96];
            std::snprintf(msg, sizeof(msg), "GitHub 接口返回异常状态码 (%lu)", static_cast<unsigned long>(statusCode));
            outError = msg;
        }
    }
    if (!ok && outError.empty()) {
        outError = "无法连接 GitHub（请检查网络或系统代理设置）";
    }

    CloseActiveHandles();
    return ok;
}

bool UpdateChecker::FetchLatestViaRedirect(ParsedReleaseInfo& out, std::string& outError) {
    const std::wstring ua = BuildUserAgentWide(m_currentVersion);
    HINTERNET hSession = OpenWinHttpSession(ua);
    if (!hSession) {
        outError = "初始化系统网络组件失败";
        return false;
    }

    WinHttpSetTimeouts(hSession, 5000, 5000, 5000, 8000);
    HINTERNET hConnect = WinHttpConnect(hSession, L"github.com", INTERNET_DEFAULT_HTTPS_PORT, 0);
    if (!hConnect) {
        WinHttpCloseHandle(hSession);
        outError = "无法连接 GitHub 备用检测通道";
        return false;
    }

    HINTERNET hRequest = WinHttpOpenRequest(
        hConnect,
        L"GET",
        L"/XinLinYu/grounded-toolkit-mod/releases/latest",
        nullptr,
        WINHTTP_NO_REFERER,
        WINHTTP_DEFAULT_ACCEPT_TYPES,
        WINHTTP_FLAG_SECURE);
    if (!hRequest) {
        WinHttpCloseHandle(hConnect);
        WinHttpCloseHandle(hSession);
        outError = "创建备用更新请求失败";
        return false;
    }

    DWORD redirectPolicy = WINHTTP_OPTION_REDIRECT_POLICY_NEVER;
    WinHttpSetOption(hRequest, WINHTTP_OPTION_REDIRECT_POLICY, &redirectPolicy, sizeof(redirectPolicy));
    if (!TrackActiveHandles(hSession, hConnect, hRequest)) return false;

    bool ok = false;
    if (WinHttpSendRequest(hRequest, WINHTTP_NO_ADDITIONAL_HEADERS, 0, WINHTTP_NO_REQUEST_DATA, 0, 0, 0) &&
        WinHttpReceiveResponse(hRequest, nullptr)) {
        DWORD statusCode = 0;
        DWORD statusSize = sizeof(statusCode);
        WinHttpQueryHeaders(
            hRequest,
            WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER,
            WINHTTP_HEADER_NAME_BY_INDEX,
            &statusCode,
            &statusSize,
            WINHTTP_NO_HEADER_INDEX);

        if (statusCode == 301 || statusCode == 302 || statusCode == 303 || statusCode == 307 || statusCode == 308) {
            DWORD locBytes = 0;
            WinHttpQueryHeaders(
                hRequest, WINHTTP_QUERY_LOCATION, WINHTTP_HEADER_NAME_BY_INDEX,
                nullptr, &locBytes, WINHTTP_NO_HEADER_INDEX);
            if (locBytes > sizeof(wchar_t) && locBytes <= 2048) {
                std::wstring locBuf(locBytes / sizeof(wchar_t), L'\0');
                if (WinHttpQueryHeaders(
                        hRequest, WINHTTP_QUERY_LOCATION, WINHTTP_HEADER_NAME_BY_INDEX,
                        locBuf.data(), &locBytes, WINHTTP_NO_HEADER_INDEX)) {
                    while (!locBuf.empty() && locBuf.back() == L'\0') {
                        locBuf.pop_back();
                    }
                    ok = ParseReleaseRedirectLocation(WideToUtf8(locBuf), out);
                }
            }
        }
        if (!ok) {
            outError = "GitHub 备用检测通道未能识别最新版本";
        }
    }
    if (!ok && outError.empty()) {
        outError = "无法连接 GitHub（请检查网络或系统代理设置）";
    }

    CloseActiveHandles();
    return ok;
}

bool UpdateChecker::LoadCacheLocked(const std::string& currentVer, long long nowEpoch) {
    UpdateSnapshot fresh{};
    fresh.currentVersion = currentVer;

    std::ifstream ifs(m_statePath, std::ios::binary);
    if (!ifs.is_open()) {
        PublishSnapshotLocked(fresh);
        return false;
    }

    json j;
    try {
        j = json::parse(ifs);
    } catch (...) {
        PublishSnapshotLocked(fresh);
        return false;
    }

    if (!j.is_object()) {
        PublishSnapshotLocked(fresh);
        return false;
    }

    const long long lastEpoch = j.value("lastCheckEpoch", 0LL);
    const std::string cachedLatest = NormalizeStableVersion(j.value("latestVersion", std::string{}));
    std::string cachedUrl = j.value("releaseUrl", std::string{});
    if (!IsAllowedProjectUrl(cachedUrl)) {
        cachedUrl = cachedLatest.empty()
                        ? std::string(kLatestReleaseUrl)
                        : (std::string(kRepoUrl) + "/releases/tag/v" + cachedLatest);
    }

    fresh.lastCheckEpoch = lastEpoch;
    fresh.usedRedirectFallback = j.value("usedRedirectFallback", false);
    fresh.fromCache = true;

    if (!cachedLatest.empty()) {
        const bool hasUpdate = IsNewerStableVersion(cachedLatest, currentVer);
        fresh.status = hasUpdate ? UpdateCheckStatus::UpdateAvailable : UpdateCheckStatus::UpToDate;
        fresh.latestVersion = cachedLatest;
        fresh.releaseUrl = std::move(cachedUrl);
        fresh.publishedAt = ExtractIsoDate(j.value("publishedAt", std::string{}));
        fresh.releaseNotes = hasUpdate ? CleanReleaseNotesSnippet(j.value("releaseNotes", std::string{})) : std::string{};
    }

    PublishSnapshotLocked(fresh);
    return lastEpoch > 0 && nowEpoch >= lastEpoch && (nowEpoch - lastEpoch) < kAutoCheckCooldownSeconds;
}

void UpdateChecker::SaveCacheToDisk(long long checkedEpoch, const ParsedReleaseInfo& info, bool usedFallback) {
    if (m_statePath.empty()) return;
    const json stateJson{
        {"lastCheckEpoch", checkedEpoch},
        {"latestVersion", info.version},
        {"releaseUrl", info.releaseUrl},
        {"publishedAt", info.publishedAt},
        {"releaseNotes", info.releaseNotes},
        {"usedRedirectFallback", usedFallback},
    };
    AtomicWriteFile(m_statePath, stateJson.dump(2));
}

void UpdateChecker::PublishSnapshotLocked(const UpdateSnapshot& next) {
    m_snapshot = std::make_shared<const UpdateSnapshot>(next);
}

void UpdateChecker::SetActionFeedback(const std::string& text) {
    std::lock_guard<std::mutex> lk(m_snapMutex);
    UpdateSnapshot next = *m_snapshot;
    next.actionFeedback = text;
    next.actionFeedbackTick = GetTickCount64();
    PublishSnapshotLocked(next);
}

bool UpdateChecker::TrackActiveHandles(void* hSession, void* hConnect, void* hRequest) {
    bool alreadyStopping = false;
    {
        std::lock_guard<std::mutex> lk(m_httpMutex);
        alreadyStopping = m_stop.load(std::memory_order_acquire);
        if (!alreadyStopping) {
            m_activeSession = hSession;
            m_activeConnect = hConnect;
            m_activeRequest = hRequest;
        }
    }
    if (alreadyStopping) {
        if (hRequest) WinHttpCloseHandle(static_cast<HINTERNET>(hRequest));
        if (hConnect) WinHttpCloseHandle(static_cast<HINTERNET>(hConnect));
        if (hSession) WinHttpCloseHandle(static_cast<HINTERNET>(hSession));
        return false;
    }
    return true;
}

void UpdateChecker::CloseActiveHandles() {
    void* req = nullptr;
    void* conn = nullptr;
    void* sess = nullptr;
    {
        std::lock_guard<std::mutex> lk(m_httpMutex);
        req = m_activeRequest;
        conn = m_activeConnect;
        sess = m_activeSession;
        m_activeRequest = nullptr;
        m_activeConnect = nullptr;
        m_activeSession = nullptr;
    }
    if (req) WinHttpCloseHandle(static_cast<HINTERNET>(req));
    if (conn) WinHttpCloseHandle(static_cast<HINTERNET>(conn));
    if (sess) WinHttpCloseHandle(static_cast<HINTERNET>(sess));
}

} // namespace gqol
