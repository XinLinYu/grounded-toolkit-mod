---
status: accepted
---

# 自编译隔离页版 RE-UE4SS v4.0.0（PolyHook2 独立 VirtualAlloc + W^X）并移除悬浮层 VEH

`2026-12-02 21:59:37` 实机崩溃转储证实 `ProcessLocalScriptFunction` 的 PolyHook2 跳板触发了 `0xC0000005`（`Param[0] = 8`，DEP 执行权限违例）。上游 `RE-UE4SS v4.0.0`（commit `30afe5fff94a94c2313e220b2002059a080da9a0`）内嵌的 `PolyHook_2_0`（commit `298d56210b9d9e66cde8f96481d6053925c6ae15`）通过 `new uint8_t[]` 在默认进程堆共享页上分配 `m_trampoline` 并调用 `VirtualProtect(..., PAGE_EXECUTE_READWRITE)`，违背微软避免修改共享 `HeapAlloc` 页保护属性的建议。为此，我们基于官方精确基线 `RE-UE4SS v4.0.0 (#30afe5ff)` 应用最小 CMake 补丁 [ue4ss-v4.0.0-polyhook2-virtualalloc.patch](../../patches/ue4ss-v4.0.0-polyhook2-virtualalloc.patch)，在仓库外通过 [build_ue4ss.ps1](../../scripts/build_ue4ss.ps1) 自编译 `Game__Shipping__Win64` 版 `UE4SS.dll`，将全部 PolyHook2 跳板改由独立 `VirtualAlloc` 私有页承载并在写入完成后锁定为 `PAGE_EXECUTE_READ`（W^X）+ `FlushInstructionCache`，同时彻底移除 `GroundedQoLOverlay.dll` 中 `ADR-0009` 的全局 First-Chance VEH 缓解层。

## Considered Options

- **继续保留 `ADR-0009` 悬浮层 First-Chance VEH 自愈层**：属于异常触发后对共享普通堆页补加 `PAGE_EXECUTE_READWRITE` 的被动止血方案，无法消除共享堆页保护属性被外部修改的根因，且引入了进程级全局异常处理器。
- **在自定义 `dwmapi.dll` 代理中对官方 `UE4SS.dll` 做运行期二进制偏移热补丁**：存在与 `UE4SS.dll` `DllMain` 初始化线程竞态、强绑定脆性 RVA、以及遗漏析构路径时 `delete[]` 与 `VirtualFree` 混用导致堆损坏闪退的风险，且需额外维护系统 `dwmapi.dll` 全部 143 项转发导出。
- **在 `UE4SS-settings.ini` 关闭 `HookProcessLocalScriptFunction`**：其余十余个 UE4SS 核心钩子跳板仍位于共享普通堆页上，且会破坏蓝图脚本钩子功能。

## Consequences

- **源头页隔离与 W^X 加固**：`PLH::Detour::allocateTrampolineBuffer` 改用 `VirtualAlloc(nullptr, size, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE)` 分配独立私有页，写入完成经 `PLH::Detour::finalizeTrampolineBuffer` 切换为 `PAGE_EXECUTE_READ`（禁止同时可写可执行）并调用 `FlushInstructionCache`，卸载/析构/失败路径统一经 `PLH::Detour::freeTrampolineBuffer` 调用 `VirtualFree(..., 0, MEM_RELEASE)`。所有 UE4SS 钩子跳板彻底脱离 Windows 默认进程堆。
- **最小二进制差异与 `dwmapi.dll` 零耦合兼容**：实编产物 `UE4SS.dll`（SHA256 `EC9DD189E64ABA0796812999145DBEA7C78F6BE873BD0F53CBD8D76AAA7F4972`）与官方 `v4.0.0` `UE4SS.dll` 对比：`4511/4511` 导出符号零差异，`MSVCP140`/`VCRUNTIME140`/`VCRUNTIME140_1` 导入零新增，`KERNEL32` 仅新增 `FlushInstructionCache` 一项；反汇编确认 `PLH::x64Detour::makeTrampoline`、`PLH::Detour::unHook` 与 `PLH::Detour::~Detour` 均不再出现 `operator new[]`/`delete[]` 跳板分配。`dwmapi.dll` 仅转发系统导出并调用 `LoadLibrary("ue4ss\\UE4SS.dll")`，与 `UE4SS.dll` 无符号级耦合（143/143 导出完全一致），沿用官方 `dwmapi.dll` 即可。
- **仓库轻量化与部署防回退**：不将 20 MB 级构建产物提交至 Git，仓库内仅归档最小补丁、构建脚本与已验收构建清单 [ue4ss-v4.0.0-isolated.manifest.json](../../patches/ue4ss-v4.0.0-isolated.manifest.json)；[deploy.ps1](../../deploy.ps1) 在写入任何文件前按清单正向校验补丁哈希、Win64 PE/DLL 头、精确字节数与 SHA256，拒绝缺件、未修补官方旧版（`3843D81A...`）与任意非匹配文件且不回退游戏目录现有 `UE4SS.dll`，安装目录与分享包 ZIP 均从同一份已校验 DLL 取件。
- **悬浮层回归纯净**：彻底删除 `overlay/src/trampoline_guard.cpp`/`.h` 及相关测试导出，悬浮层不再注册任何全局 VEH，不再修改任何堆页内存保护属性。
- **实机验证边界**：隔离页分配与 W^X 保护已通过独立 PolyHook2 实测与 `UE4SS.dll` 机器码反汇编双重验证；真实游戏长时间联机稳定性仍以实机游玩验收结果为准。
