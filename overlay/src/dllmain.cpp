/*
 * 文件：overlay/src/dllmain.cpp
 * 职责：GroundedQoLOverlay.dll 入口模块与导出符号定义。
 * 线程与加载约束：
 *   - Windows Loader Lock 期间禁止直接加载 D3D/DXGI 模块或安装 MinHook 钩子，
 *     因此 DllMain(DLL_PROCESS_ATTACH) 仅拉起独立后台线程 InitThreadProc 执行初始化。
 *   - DLL_PROCESS_DETACH 时根据 reserved 区分显式 FreeLibrary 与进程退出，防止进程退出阶段 join 线程死锁。
 *   - GroundedQoL_Bootstrap 供 UE4SS Lua 通过 package.loadlib 触发加载；
 *     GroundedQoL_QueryTestState 与辅助测试导出符号供离线自动化回归测试验证全部业务规则。
 */

#include "dx11_hook.h"
#include "ipc.h"
#include "overlay_ui.h"
#include "update_checker.h"

#include <Windows.h>
#include <atomic>
#include <fstream>
#include <string>

namespace {

HMODULE g_selfModule = nullptr;
std::atomic<bool> g_started{false};

/// 查询当前 DLL 所在绝对目录（不含末尾分隔符），用于定位同级 data/ 通信目录。
std::wstring GetDllDirectory(HMODULE mod) {
    wchar_t buf[MAX_PATH * 2]{};
    DWORD len = GetModuleFileNameW(mod, buf, static_cast<DWORD>(std::size(buf)));
    std::wstring full(buf, len);
    size_t pos = full.find_last_of(L"\\/");
    return (pos == std::wstring::npos) ? L"." : full.substr(0, pos);
}

/// 独立初始化线程：脱离 Windows Loader Lock 后初始化异步 IPC、重置当次日志并安装 DX12/DX11 钩子。
DWORD WINAPI InitThreadProc(LPVOID) {
    std::wstring dir = GetDllDirectory(g_selfModule);
    gqol::IpcBridge::Instance().Initialize(dir);
    const auto initCfg = gqol::IpcBridge::Instance().GetConfigSnapshot();
    gqol::UpdateChecker::Instance().Initialize(
        gqol::IpcBridge::Instance().GetDataDir(),
        initCfg->autoCheckUpdate);
    // 每次进程启动清空旧的 overlay.log，确保日志仅反映本次运行期的诊断信息
    DeleteFileW((dir + L"\\data\\overlay.log").c_str());
    gqol::OverlayLog("GroundedQoLOverlay.dll v%s initialized in PID=%lu",
                     gqol::GetCurrentAppVersion(), GetCurrentProcessId());
    gqol::InstallGraphicsHook();
    return 0;
}

} // namespace

/// 供 UE4SS Lua 通过 package.loadlib 触发 LoadLibraryA 的轻量引导导出符号。
extern "C" __declspec(dllexport) int __cdecl GroundedQoL_Bootstrap(void*) {
    return 0;
}

/// 供自动化回归测试查询当前激活图形后端与渲染状态的位掩码导出函数。
/// 位定义：
///   bit0 = DX12 已激活
///   bit1 = DX11 已激活
///   bit2 = 菜单已打开
///   bit3 = M 地图本帧已绘制有效标点
///   bit4 = 最近一帧走了空闲零开销直通路径（跳过 DX12/DX11 提交）
///   bit5 = 当前窗口线程 IME 已启用
///   bit6 = 当前处于中文输入法组词中
///   bit7 = 当前自绘候选条模式生效
///   bit8 = 最近一帧顶层前景自绘候选条已实际绘制
extern "C" __declspec(dllexport) int __cdecl GroundedQoL_QueryTestState() {
    int flags = 0;
    const char* api = gqol::GetActiveGraphicsBackend();
    if (api && api[0] == 'D' && api[2] == '1' && api[3] == '2') flags |= (1 << 0);
    if (api && api[0] == 'D' && api[2] == '1' && api[3] == '1') flags |= (1 << 1);
    if (gqol::IsMenuOpen()) flags |= (1 << 2);
    if (gqol::GetLastRenderedMapPinCount() > 0) flags |= (1 << 3);
    if (gqol::WasLastFrameIdlePassThrough()) flags |= (1 << 4);
    auto ime = gqol::GetImeCandidateState();
    if (ime.active) flags |= (1 << 5);
    if (ime.composing) flags |= (1 << 6);
    if (ime.useSelfDrawnUi) flags |= (1 << 7);
    if (gqol::WasSelfDrawnImeBarRenderedLastFrame()) flags |= (1 << 8);
    return flags;
}

/// 供自动化回归测试读取运行期统计指标（空闲直通帧数、完整渲染帧数、自定义测试辅助）。
extern "C" __declspec(dllexport) void __cdecl GroundedQoL_QueryTestMetrics(
    unsigned long long* outIdleFrames,
    unsigned long long* outRenderedFrames,
    int* outImeCharCount) {
    gqol::GetTestMetrics(outIdleFrames, outRenderedFrames, outImeCharCount);
}

/// 供自动化回归测试查询 DX12 ResizeBuffers1 / 后端重建 / SwapChain 重绑次数。
extern "C" __declspec(dllexport) void __cdecl GroundedQoL_QueryDx12Resilience(
    int* outResizeBuffers1Count,
    int* outBackendRebuildCount,
    int* outSwapChainRebindCount) {
    gqol::GetDx12ResilienceMetrics(outResizeBuffers1Count, outBackendRebuildCount, outSwapChainRebindCount);
}

/// 供自动化回归测试查询最近一帧主菜单窗口在视口内的坐标与尺寸（验证分辨率变化防越界）。
extern "C" __declspec(dllexport) void __cdecl GroundedQoL_QueryMenuRect(
    float* outX, float* outY, float* outW, float* outH) {
    gqol::GetLastMenuWindowRect(outX, outY, outW, outH);
}

/// 供自动化回归测试强制跳过开场 10 秒提示条，以即时验证空闲零开销直通路径。
extern "C" __declspec(dllexport) void __cdecl GroundedQoL_TestExpireStartupBanner() {
    gqol::ForceExpireStartupBannerForTest();
}

/// 供自动化回归测试直接驱动输入框获焦态以验证窗口线程 IME 激活与还原行为。
extern "C" __declspec(dllexport) void __cdecl GroundedQoL_TestSetWantTextInput(int want, float x, float y) {
    gqol::ForceWantTextInputForTest(want != 0, x, y);
}

/// 供自动化回归测试注入自绘候选列表并验证顶层前景渲染与零抢焦鼠标点击。
extern "C" __declspec(dllexport) void __cdecl GroundedQoL_TestInjectImeCandidates(
    const char* compositionUtf8, const char* const* candidates, int count) {
    gqol::ForceInjectImeCandidatesForTest(compositionUtf8, candidates, count);
}

/// 供自动化回归测试查询最近一次被鼠标点击选中的候选字页内索引（-1 表示未点击）。
extern "C" __declspec(dllexport) int __cdecl GroundedQoL_TestGetLastClickedCandidate() {
    return gqol::GetLastClickedImeCandidateForTest();
}

/// 供自动化回归测试直接推送一条一次性操作指令，验证 actions.json 队列批量保留不相互覆盖。
extern "C" __declspec(dllexport) void __cdecl GroundedQoL_TestPushAction(const char* type, const char* payload) {
    if (type && type[0] != '\0') {
        gqol::IpcBridge::Instance().PushAction(type, payload ? payload : "");
    }
}

/// 供离线自动化回归测试直接校验生产级版本比对、URL 白名单、API/302 解析、摘要清洗与冷却缓存逻辑（零真实联网）。
/// 返回 0 表示全部断言通过，非 0 返回具体失败步骤编号。
extern "C" __declspec(dllexport) int __cdecl GroundedQoL_TestRunUpdateSelfCheck(const wchar_t* tempDataDir) {
    if (!tempDataDir || tempDataDir[0] == L'\0') return 1;

    // 1. 编译期 VERSION 注入非空且为有效稳定版
    gqol::SemVer curVer{};
    if (!gqol::ParseStableSemVer(gqol::GetCurrentAppVersion(), curVer)) return 2;

    // 2. 语义化版本解析与大小比较（覆盖双位数版本号、前导 v 与预发布拒绝）
    if (!gqol::IsNewerStableVersion("v1.1.10", "1.1.2")) return 3;
    if (!gqol::IsNewerStableVersion("1.2.0", "1.1.9")) return 4;
    if (gqol::IsNewerStableVersion("v1.1.2", "1.1.2")) return 5;
    if (gqol::IsNewerStableVersion("1.1.1", "1.1.2")) return 6;
    if (gqol::IsNewerStableVersion("v1.2.0-beta.1", "1.1.2")) return 7;
    if (gqol::IsNewerStableVersion("1.2.0+build5", "1.1.2")) return 8;

    // 3. 仓库 HTTPS URL 白名单校验
    if (!gqol::IsAllowedProjectUrl(gqol::kRepoUrl)) return 9;
    if (!gqol::IsAllowedProjectUrl("https://github.com/XinLinYu/grounded-toolkit-mod/releases/tag/v1.2.0")) return 10;
    if (gqol::IsAllowedProjectUrl("https://github.com/XinLinYu/grounded-toolkit-mod.evil.com/releases")) return 11;
    if (gqol::IsAllowedProjectUrl("http://github.com/XinLinYu/grounded-toolkit-mod")) return 12;
    if (gqol::IsAllowedProjectUrl("file:///C:/Windows/System32/cmd.exe")) return 13;
    if (gqol::IsAllowedProjectUrl("https://github.com/XinLinYu/grounded-toolkit-mod/../other")) return 14;
    if (gqol::UpdateChecker::Instance().OpenExternalUrlAsync("file:///C:/Windows/notepad.exe")) return 15;

    // 4. GitHub Releases API JSON 解析（正常正式版、草稿/预发布过滤、恶意 html_url 回落）
    gqol::ParsedReleaseInfo apiInfo{};
    std::string apiErr;
    const char* validApiJson = R"({
        "tag_name": "v1.2.0",
        "draft": false,
        "prerelease": false,
        "html_url": "https://evil.example.com/phish",
        "published_at": "2026-12-01T08:30:00Z",
        "body": "<div>### 新特性</div>\n- **关于标签页**与[自动检查](https://example.com)\n![img](https://x/y.png)\n---"
    })";
    if (!gqol::ParseGitHubReleaseApiJson(validApiJson, apiInfo, apiErr)) return 16;
    if (apiInfo.version != "1.2.0") return 17;
    if (apiInfo.releaseUrl != "https://github.com/XinLinYu/grounded-toolkit-mod/releases/tag/v1.2.0") return 18;
    if (apiInfo.publishedAt != "2026-12-01") return 19;
    if (apiInfo.releaseNotes.find("关于标签页") == std::string::npos ||
        apiInfo.releaseNotes.find("<div>") != std::string::npos ||
        apiInfo.releaseNotes.find("![img]") != std::string::npos) {
        return 20;
    }

    gqol::ParsedReleaseInfo prereleaseInfo{};
    const char* preJson = R"({"tag_name":"v1.3.0","draft":false,"prerelease":true})";
    if (gqol::ParseGitHubReleaseApiJson(preJson, prereleaseInfo, apiErr)) return 21;

    // 5. 302 限流降级 Location 头解析
    gqol::ParsedReleaseInfo redirInfo{};
    if (!gqol::ParseReleaseRedirectLocation(
            "https://github.com/XinLinYu/grounded-toolkit-mod/releases/tag/v1.2.5?from=latest", redirInfo)) {
        return 22;
    }
    if (redirInfo.version != "1.2.5") return 23;
    if (gqol::ParseReleaseRedirectLocation("https://evil.com/releases/tag/v9.9.9", redirInfo)) return 24;

    // 6. 缓存加载、冷却期一致展示、升级自消与忽略版本/更高版本唤醒
    const std::wstring stateFile = std::wstring(tempDataDir) + L"\\update_state.json";
    {
        std::ofstream ofs(stateFile, std::ios::binary | std::ios::trunc);
        ofs << R"({
            "lastCheckEpoch": 1764650000,
            "latestVersion": "1.2.0",
            "releaseUrl": "https://github.com/XinLinYu/grounded-toolkit-mod/releases/tag/v1.2.0",
            "publishedAt": "2026-12-01",
            "releaseNotes": "修复与新增关于页",
            "usedRedirectFallback": false
        })";
    }

    // 6a. 本地旧版 1.1.2 在冷却期内重启：直接命中缓存显示有更新
    gqol::UpdateChecker::Instance().ReloadStateForTest(tempDataDir, "1.1.2", 1764653600);
    const auto snapOld = gqol::UpdateChecker::Instance().GetSnapshot();
    if (snapOld->status != gqol::UpdateCheckStatus::UpdateAvailable || !snapOld->fromCache) return 25;
    if (!gqol::ShouldShowUpdateBadge(*snapOld, "")) return 26;
    if (gqol::ShouldShowUpdateBadge(*snapOld, "1.2.0")) return 27;
    if (!gqol::ShouldShowUpdateBadge(*snapOld, "1.1.9")) return 28;

    // 6b. 玩家升级到 1.2.0 后即使仍在冷却期内：不联网即自动消去旧更新提示
    gqol::UpdateChecker::Instance().ReloadStateForTest(tempDataDir, "1.2.0", 1764653600);
    const auto snapUpgraded = gqol::UpdateChecker::Instance().GetSnapshot();
    if (snapUpgraded->status != gqol::UpdateCheckStatus::UpToDate) return 29;
    if (gqol::ShouldShowUpdateBadge(*snapUpgraded, "")) return 30;

    DeleteFileW(stateFile.c_str());
    gqol::UpdateChecker::Instance().ReloadStateForTest(tempDataDir, gqol::GetCurrentAppVersion(), 1764653600);
    return 0;
}

/// 供离线自动化回归测试切换至“关于”标签页，验证新版状态与关于页在真实 DX12/DX11 管线中稳定渲染。
extern "C" __declspec(dllexport) void __cdecl GroundedQoL_TestSelectAboutTab() {
    gqol::RequestSelectAboutTabForTest();
}

/// 供离线自动化回归测试读取最近一帧联机客机第 4 节渲染的状态文案（验证待同步与房主已确认显示）。
extern "C" __declspec(dllexport) int __cdecl GroundedQoL_TestGetClientCraftStatusText(char* outBuf, int bufSize) {
    return gqol::GetLastClientCraftStatusTextForTest(outBuf, bufSize);
}

/// 供离线自动化回归测试注入临时缓存目录状态（不联网），便于在真实渲染帧中验证顶部更新条与关于页布局。
extern "C" __declspec(dllexport) void __cdecl GroundedQoL_TestReloadUpdateState(
    const wchar_t* dataDir, const char* currentVer, long long nowEpoch) {
    if (dataDir && dataDir[0] != L'\0') {
        gqol::UpdateChecker::Instance().ReloadStateForTest(
            dataDir, (currentVer && currentVer[0] != '\0') ? currentVer : gqol::GetCurrentAppVersion(), nowEpoch);
    }
}

/// DLL 生命周期入口：Attach 时保证只拉起一次初始化线程，Detach 时安全卸载图形钩子、更新检查与异步 IPC 线程。
BOOL APIENTRY DllMain(HMODULE hModule, DWORD reason, LPVOID reserved) {
    if (reason == DLL_PROCESS_ATTACH) {
        DisableThreadLibraryCalls(hModule);
        g_selfModule = hModule;
        if (!g_started.exchange(true)) {
            HANDLE hThread = CreateThread(nullptr, 0, InitThreadProc, nullptr, 0, nullptr);
            if (hThread) {
                CloseHandle(hThread);
            }
        }
    } else if (reason == DLL_PROCESS_DETACH) {
        const bool processTerminating = (reserved != nullptr);
        gqol::UpdateChecker::Instance().Shutdown(processTerminating);
        gqol::UninstallGraphicsHook(processTerminating);
        gqol::IpcBridge::Instance().Shutdown(processTerminating);
    }
    return TRUE;
}
