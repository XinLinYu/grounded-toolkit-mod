---
status: accepted
---

# 悬浮层原生 WinHTTP 异步查更、外部浏览器引导与状态解耦

为向玩家提供低打扰的版本更新感知与外链访问，同时维持零外部运行库依赖（`/MT`）、零杀软误报以及 ADR-0004 空闲零开销直通约束，我们决定将版本检查与外链跳转全部收口在 C++ 悬浮层独立后台线程中完成：以仓库根目录 `VERSION` 为版本号单一事实来源，启动后按 6 小时冷却节流静默请求 GitHub 官方正式版 Releases API（通过 Windows 原生 `WinHTTP` 自动继承系统代理），遇匿名 API 限流时自动降级解析 `/releases/latest` 的 302 重定向目标提取版本号；检查到新版后仅在打开 Mod 菜单时于顶部状态栏与“关于”标签页展示，点击外链或下载按钮时在后台线程校验本仓库 HTTPS 白名单后通过 `ShellExecuteW` 拉起系统外部默认浏览器，由玩家手动下载绿色包并在退出游戏后解压覆盖。同时，用户偏好（`autoCheckUpdate`、`ignoredUpdateVersion`）留在 `data/config.json`，而检查时间戳与最近命中的新版元数据独立落盘到 `data/update_state.json`。

## Considered Options

- **游戏内下载压缩包或独立自更新程序（退出游戏后自动覆写）**：游戏运行期间 `GroundedQoLOverlay.dll`、`UE4SS.dll` 与 `dwmapi.dll` 均被 Windows 进程锁定无法热替换；引入外部等待进程与文件覆盖脚本会显著提高杀毒软件误报风险，并增加解压失败回滚、配置保护与多路径权限适配复杂度，与本项目轻量化绿色分享包定位背离。
- **把更新检查时间与缓存合并写回 `data/config.json`**：`main.lua` 通过比对 `config.json` 文本变化触发配置重载，把后台查更时间戳频繁写回会导致 Lua 无意义重刷配置；若不持久化最近查到的版本信息，冷却期内重启游戏会导致原本可见的新版提示突然消失。
- **在 Lua 侧检查更新或引入第三方 HTTPS 库（libcurl / OpenSSL）**：RE-UE4SS Lua 环境缺少原生 HTTPS 客户端，引入第三方网络库会破坏 C++ 覆盖层 `/MT` 零额外依赖构建，而 Windows 系统自带 `WinHTTP` 既能原生继承系统代理又无需随包分发额外 DLL。
- **维护国内镜像或自建加速代理**：引入长期域名/反代运维成本与单点失效风险；优先使用系统代理直连 GitHub 官方源配合 302 限流降级即可覆盖主流使用场景。

## Consequences

- 正常游玩期（菜单关闭）绝不额外弹屏、不打破 ADR-0004 的 `Present` 空闲零开销直通；网络请求与 `ShellExecuteW` 均脱离渲染线程执行，零帧率抖动。
- `ShellExecuteW` 仅放行 `https://github.com/XinLinYu/grounded-toolkit-mod` 及其子路径，杜绝异常响应触发非 HTTPS 协议或本地可执行文件风险；打开外部浏览器时沿用现有 `Alt+Tab` 失焦托管逻辑，不强制关闭悬浮菜单。
- `VERSION` 作为 CMake、Lua 与 `deploy.ps1` 的唯一版本源，避免发版漏改版本号导致新包误报更新；玩家升级覆盖后，即使处于 6 小时冷却期也能通过本地语义化版本比对立即消去旧缓存提示。
- 进程退出（`DLL_PROCESS_DETACH` 且 `reserved != nullptr`）时安全分离后台查更线程并采用永生堆单例避免析构锁竞争，显式卸载（如离线回归测试 `FreeLibrary`）时主动关闭 `WinHTTP` 句柄并可靠回收线程。
