/*
 * 文件：overlay/src/update_checker.h
 * 职责：声明 GroundedQoL 悬浮层的版本常量、GitHub 仓库 URL 白名单校验、后台异步外部浏览器跳转，
 *       以及基于 Windows 原生 WinHTTP 的 GitHub 正式版自动检查更新与 6 小时本地冷却缓存模块（见 ADR-0008）。
 */

#pragma once

#include <Windows.h>
#include <atomic>
#include <condition_variable>
#include <memory>
#include <mutex>
#include <string>
#include <string_view>
#include <thread>

namespace gqol {

inline constexpr const char* kProjectAuthor = "XinLinYu";
inline constexpr const char* kProjectLicense = "MIT";
inline constexpr const char* kRepoUrl = "https://github.com/XinLinYu/grounded-toolkit-mod";
inline constexpr const char* kReleasesUrl = "https://github.com/XinLinYu/grounded-toolkit-mod/releases";
inline constexpr const char* kLatestReleaseUrl = "https://github.com/XinLinYu/grounded-toolkit-mod/releases/latest";
inline constexpr const char* kIssuesUrl = "https://github.com/XinLinYu/grounded-toolkit-mod/issues";
inline constexpr long long kAutoCheckCooldownSeconds = 6LL * 3600LL;

/// 三段式语义化版本号（仅接受稳定版 major.minor.patch，不含预发布后缀）。
struct SemVer {
    int major = 0;
    int minor = 0;
    int patch = 0;
};

/// 更新检查状态枚举。
enum class UpdateCheckStatus {
    Idle,
    Checking,
    UpToDate,
    UpdateAvailable,
    Error,
};

/// 供渲染线程每帧零拷贝只读的不可变更新状态快照。
struct UpdateSnapshot {
    UpdateCheckStatus status = UpdateCheckStatus::Idle;
    bool lastCheckWasManual = false;
    bool usedRedirectFallback = false;
    bool fromCache = false;
    long long lastCheckEpoch = 0;
    std::string currentVersion;
    std::string latestVersion;
    std::string releaseUrl;
    std::string publishedAt;
    std::string releaseNotes;
    std::string errorMessage;
    std::string actionFeedback;
    unsigned long long actionFeedbackTick = 0;
};

/// 解析 GitHub Releases API JSON 或 302 重定向得到的版本信息（边界解析结果）。
struct ParsedReleaseInfo {
    std::string version;      ///< 归一化后的稳定版本号，例如 "1.2.0"
    std::string releaseUrl;   ///< 已通过仓库白名单校验的 Release 页面链接
    std::string publishedAt;  ///< YYYY-MM-DD 发布日期（降级通道可能为空）
    std::string releaseNotes; ///< 经纯文本清洗与截断后的摘要（降级通道为空）
};

/// 返回编译期由仓库根目录 VERSION 注入的当前插件版本号（不含前导 v）。
const char* GetCurrentAppVersion();

/// 解析稳定版语义化版本号（允许可选前导 v/V，拒绝 -alpha/-beta/+build 等预发布后缀）。
bool ParseStableSemVer(std::string_view text, SemVer& out);

/// 比较两个已解析的语义化版本号，返回 -1 / 0 / +1。
int CompareSemVer(const SemVer& a, const SemVer& b);

/// 将稳定版号归一化为 "major.minor.patch"；格式不合法时返回空字符串。
std::string NormalizeStableVersion(std::string_view text);

/// 判断 candidate 是否为严格高于 current 的稳定版本。
bool IsNewerStableVersion(std::string_view candidate, std::string_view current);

/// 严格校验目标外链是否属于本项目的 HTTPS GitHub 仓库白名单。
bool IsAllowedProjectUrl(std::string_view url);

/// 将 GitHub Release Markdown/HTML 正文清洗为适合 ImGui 展示的紧凑纯文本摘要（UTF-8 安全截断）。
std::string CleanReleaseNotesSnippet(std::string_view rawBody, size_t maxBytes = 900, int maxLines = 14);

/// 解析 GitHub `/releases/latest` API JSON 响应；遇到草稿、预发布或非法版本号时返回 false。
bool ParseGitHubReleaseApiJson(std::string_view body, ParsedReleaseInfo& out, std::string& outError);

/// 从 GitHub `/releases/latest` 的 Location 重定向头中提取稳定版本号与 Release 页面链接。
bool ParseReleaseRedirectLocation(std::string_view locationHeader, ParsedReleaseInfo& out);

/// 判断当前快照在结合用户已忽略版本后，是否应在菜单顶部状态栏与“关于”标签页展示新版本提醒。
bool ShouldShowUpdateBadge(const UpdateSnapshot& snap, std::string_view ignoredVersion);

/// 格式化 Unix 秒时间戳为本地 "YYYY-MM-DD HH:MM" 字符串；无效时间戳返回空字符串。
std::string FormatLocalTimestamp(long long unixEpochSeconds);

/// 异步版本检查器与安全外链管理器（永生堆单例，渲染线程仅做 O(1) 不可变快照读取）。
class UpdateChecker {
public:
    static UpdateChecker& Instance();

    /// 加载 data/update_state.json 缓存并在满足冷却条件时启动后台自动检查。
    void Initialize(const std::wstring& dataDir, bool autoCheckEnabled);

    /// 停止后台检查线程；显式卸载时主动关闭在途 WinHTTP 句柄避免阻塞，进程退出时安全分离避免死锁。
    void Shutdown(bool processTerminating = false);

    /// 触发一次异步更新检查（manual=true 时忽略 6 小时冷却并在界面清晰反馈结果）。
    void TriggerCheck(bool manual);

    /// 用户在界面重新开启“启动时自动检查更新”时按冷却规则补触发一次静默检查。
    void NotifyAutoCheckEnabled();

    /// 在独立后台线程调用系统默认浏览器打开经过白名单校验的项目链接，失败时兜底复制链接到剪贴板。
    bool OpenExternalUrlAsync(std::string_view url);

    /// 将 UTF-8 文本写入 Windows 系统剪贴板，并在“关于”页给出轻量状态反馈。
    bool CopyUrlToClipboard(std::string_view url);

    /// 获取不可变更新状态快照（O(1) 零拷贝，供渲染线程每帧安全读取）。
    std::shared_ptr<const UpdateSnapshot> GetSnapshot();

    /// 测试辅助：使用指定版本号与缓存目录同步重载状态（不发起真实网络请求），用于离线回归验证。
    void ReloadStateForTest(const std::wstring& dataDir, const std::string& currentVersionOverride, long long nowEpochOverride);

private:
    UpdateChecker();
    ~UpdateChecker() = default;

    void WorkerLoop();
    void PerformCheckOnWorker(bool manual);
    bool FetchLatestViaApi(ParsedReleaseInfo& out, bool& outRateLimited, std::string& outError);
    bool FetchLatestViaRedirect(ParsedReleaseInfo& out, std::string& outError);
    bool LoadCacheLocked(const std::string& currentVer, long long nowEpoch);
    void SaveCacheToDisk(long long checkedEpoch, const ParsedReleaseInfo& info, bool usedFallback);
    void PublishSnapshotLocked(const UpdateSnapshot& next);
    void SetActionFeedback(const std::string& text);
    bool TrackActiveHandles(void* hSession, void* hConnect, void* hRequest);
    void CloseActiveHandles();

    std::wstring m_statePath;
    std::string m_currentVersion;
    bool m_networkDisabled = false;

    std::mutex m_snapMutex;
    std::shared_ptr<const UpdateSnapshot> m_snapshot;

    std::mutex m_workerMutex;
    std::condition_variable m_workerCv;
    std::thread m_workerThread;
    bool m_workerStarted = false;
    bool m_checkRequested = false;
    bool m_pendingManual = false;
    std::atomic<bool> m_stop{false};

    std::mutex m_httpMutex;
    void* m_activeSession = nullptr;
    void* m_activeConnect = nullptr;
    void* m_activeRequest = nullptr;
};

} // namespace gqol
