---
status: accepted
---

# 突变一键满阶走房主权威与原版逐项升阶

在《Grounded》Steam 1.4.7 中，`UPerkComponent::UnlockPerkTier` 与 `UnlockAllPerks` 都在入口强制检查 `Owner->Role == ROLE_Authority`，客机不存在可解锁突变的原生 Server RPC；而房主进程权威持有房主及所有在线客机的 `ASurvivalPlayerState.PerkComponent`。因此我们决定由房主在菜单第一页通过纯 Lua 触发「解锁我的突变并满阶」或「解锁全队突变并满阶」，直接遍历 `PerksTable` 调用原版 `UnlockPerkTier(rowHandle, maxTier)`，由游戏原生复制到在线客机并随存档持久化；客机端保持只读提示。

## Considered Options

- **客机自助 + Steam Networking Messages P2P 桥接**：曾尝试通过 C++ 绑定 `UE4SS.dll` 私有导出与 Steamworks API，在客机与房主间建立自定义握手协议。但 Grounded Steam 版即使关闭跨平台也默认走 `PlayFabPartyNetDriver` 与三段式 PlayFab 身份（`PLAYFAB:<hex>.<hex>.<SteamID64>`），该通道不仅引入 ~400 行高脆弱度代码（绑死特定 UE4SS 版本与内部结构尺寸），还把客机拦截在 Steam 身份核验阶段，且无法惠及未装 Mod 或跨平台队友。
- **改写 `USurvivalGameModeSettings::bPerksUnlocked`**：该标志仅在服务端玩家加载时调用 `UnlockAllPerks()`，既不是可随时开关的临时状态，也无法让客机本地直接生效。

## Consequences

- 彻底移除 C++ Steam P2P 桥接与联机协议状态机，零 UE4SS 私有符号依赖、零 PlayFab/Steam 身份适配负担。
- 不修改 `bPerksUnlocked`、不切换自定义模式，100% 保留 Steam 成就与当前已装备突变、套装及槽位。
- 房主点击「解锁全队突变并满阶」时，未装 Mod 或跨平台（Xbox/PS/Switch）的在线队友同样即时生效并随存档保存；操作幂等，新队友后续进房时房主再点一次即可补齐。
- 不再因「发现 5 个果汁盒」附带的 `SmoothieFiber` 配方或待结算 BURG.L 任务整批拦截，一次点击即补满全部突变。
