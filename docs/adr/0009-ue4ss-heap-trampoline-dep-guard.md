---
status: superseded by ADR-0010
---

# 在悬浮层安装四重白名单 First-Chance VEH 作为 UE4SS PolyHook2 堆跳板 DEP 闪退的过渡缓解层

对 `2026-12-02 21:59:37` 实机崩溃转储与 `UE4SS.dll`（v4.0.0 `#30afe5ff`）反汇编取证表明：异常为 `0xC0000005`（`Param[0] = 8`，DEP 执行权限违例），故障点与 `ProcessLocalScriptFunction` 的 PolyHook2 钩子跳板完全吻合。上游 PolyHook2（`x64Detour.cpp`）通过 `operator new[]` 将 x64 钩子跳板直接分配在 Windows 默认普通进程堆的共享 4KB 页上并赋予 `PAGE_EXECUTE_READWRITE`；转储未记录究竟是谁、在何时剥离了该页的执行权限，但可以确认共享堆页在运行期失去了执行权限并触发了 DEP 闪退。在完成源头页隔离版 `UE4SS.dll` 编译部署前，我们曾在 `GroundedQoLOverlay.dll`（原 `overlay/src/trampoline_guard.cpp`）引入严格四重白名单校验的 First-Chance VEH 作为临时缓解层；现已依据 `ADR-0010` 完成 `RE-UE4SS v4.0.0 (#30afe5ff)` 独立 `VirtualAlloc` + `PAGE_EXECUTE_READ` (W^X) 隔离版 `UE4SS.dll` 编译、二进制校验与部署替换，并已从悬浮层彻底移除该 VEH 缓解层。

## Considered Options

- **基于官方 `RE-UE4SS v4.0.0 (#30afe5ff)` 源码将 PolyHook2 跳板改用独立 `VirtualAlloc` + `PAGE_EXECUTE_READ` (W^X) 专有页（目标长期方案）**：已确立为正式治本路线（补丁已归档于 `patches/ue4ss-v4.0.0-polyhook2-virtualalloc.patch`，构建脚本为 `scripts/build_ue4ss.ps1`）；由于拉取 `deps/first/Unreal`（`Re-UE4SS/UEPseudo.git`）需要 GitHub 账号关联 Epic Games 授权，待授权打通完成编译与校验后即切换上线并取代本缓解层。
- **仅在 `UE4SS-settings.ini` 中关闭 `HookProcessLocalScriptFunction = 0`**：治标不治本，`EngineTick`、`ProcessEvent`、`LoadMap` 等其余十余个核心钩子仍位于共享普通堆页上，依然面临同类随机 DEP 闪退，且会破坏依赖蓝图脚本钩子的功能与其他第三方 Mod。

## Consequences

- **过渡期定位与微软文档约束**：VEH 属于异常发生后对共享堆页补加 `PAGE_EXECUTE_READWRITE` 的被动止血方案，而微软 `VirtualProtect` 文档明确建议避免修改 `HeapAlloc` 共享堆页的保护属性；在真实游戏实机验证及切换为独立 `VirtualAlloc` 版 `UE4SS.dll` 前，本层严格按临时缓解看待，不宣称已从源头彻底消除。
- **严格四重白名单边界**：VEH 仅在同时满足 ① `EXCEPTION_ACCESS_VIOLATION` 且 `Param[0] == 8`、`FaultAddr == RIP`（DEP 执行违例）、② `RIP` 位于已提交私有（`MEM_PRIVATE`）可读非执行页、③ 栈顶返回地址位于 `UE4SS.dll` 可执行段（支持跨页序言邻近栈槽）、④ `RIP` 处机器码确认为跳向 `Maine-Win64-Shipping.exe` 可执行段的 PolyHook2 x64 跳板（`FF 25 <disp32>` 或 `push/mov/ret`）时，才恢复 `PAGE_EXECUTE_READWRITE` 并刷新指令缓存后返回 `EXCEPTION_CONTINUE_EXECUTION`；其余一切异常与非跳板野指针跳转均原样返回 `EXCEPTION_CONTINUE_SEARCH`，绝不掩盖真实缺陷。
- **零锁零分配的 VEH 并发安全**：`UE4SS.dll` 与游戏主模块可执行段范围在初始化阶段通过无锁原子指针发布，VEH 回调内部不加锁、不分配堆内存、不触发磁盘 I/O 或 Loader Lock；自愈事件写入无锁环形缓冲，由 `IpcBridge::IoWorkerLoop` 后台线程静默限频落盘到 `overlay.log`，游戏内无感不弹提示。
- **离线回归范围说明**：`overlay_regression_test.exe` 使用独立 `VirtualAlloc` 模拟非可执行页验证 5 条 DEP 正反边界，可证实白名单与过滤逻辑有效，但不能替代真实游戏进程共享堆与实机长时间验收。
