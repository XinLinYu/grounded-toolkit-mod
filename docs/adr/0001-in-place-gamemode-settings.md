---
status: accepted
---

# 原地覆写运行时游戏模式设置以保留 Steam 成就（含 CDO 基准防污染与进程会话快照）

为了在不将存档切换为自定义模式（`EGameMode::Custom`）的前提下提供战斗伤害倍率、无材料秒建/免费制作、死亡背包保留与免除死亡耐久惩罚，我们直接原地覆写活跃的 `USurvivalGameModeSettings` 字段，绝不调用 `SwapToCustom()`、`SetGameMode()` 或 `UpdateCustomSettings()`。

由于游戏内建难度（`Relaxed / Normal / Hard`）的 `SurvivalModeManagerComponent.GameModeSettings` 直接指向随进程常驻内存的蓝图 **CDO（类默认对象）**（如 `Default__BP_NormalModeSettings_C`），读档、切换存档或退回主菜单时引擎并不会重置其字段。为彻底杜绝反复读档导致的伤害倍率复利暴增与开关基准粘滞污染，以及 UE4SS 热重载 Lua（`Ctrl+R`）引发的二次叠乘，我们确立以下约束：

1. **CDO 与临时实例分层管理**：对常驻蓝图 CDO，在首次修改前动态采集全部 7 个受管字段（玩家/怪物伤害倍率、无材料秒建、免费制作、解锁全部配方、死亡背包保留、死亡耐久惩罚）的原版基准，按稳定完整对象名在进程内永久保留、**切档与退回主菜单严禁清空**；对每局临时非 CDO 实例（如自定义模式），按完整对象名独立缓存并在离图时清理，避免 GC 地址复用。
2. **离图、切难度与关开关主动无损还原**：退回主菜单、暂停菜单在线切换难度或关闭对应开关时，立即将此前改写过的 CDO 字段无损还原为原版基准，防止跨存档串味。
3. **进程会话级基准快照防热重载**：由进程常驻的 C++ 悬浮层 DLL 在进程启动时生成唯一 `session` 标识并落盘，Lua 层将首次采集的 `USurvivalGameModeSettings` CDO 基准与 `UGlobalItemData` 堆叠基准绑定该 `session` 持久化为临时快照；同进程触发 UE4SS 热重载时自动复原首次基准，重启游戏进程后 `session` 变更即自动作废重采。
4. **房主权威边界与个人/全队免费制作双向纯内存同步（v2 协议）**：战斗伤害倍率、无材料秒建（`bAutoCompleteBuildings`）与死亡保护严格归房主权威，客机端严禁覆写对应本地 CDO。免费制作（`bRecipesRequireIngredients`）与解锁全部配方（`bUnlockAllRecipes`）则显式拆分为「**房主全队开关**（`teamFreeCraftEnabled` / `teamUnlockAllRecipes`）」与「**个人开关**（`freeCraftEnabled` / `unlockAllRecipes`）」：
   - **房主→客机（双向身份绑定与确认槽）**：房主端使用 IEEE-754 `float32` 精确整数划分互不重叠的两段编码：仅向严格校验为本机房主的活跃 `APlayerState::Score` 写入 `0xA00000..0xAFFFFF` 房主信标（含 2-bit 全队开关、基于房主身份计算的 10-bit `hostTag` 与 8-bit 校验和），同时由服务端权威向每位在线非房主客机的 `APlayerState::Score` 写入 `0xB00000..0xBFFFFF` 客机确认槽（含该客机已应用的 2-bit 个人偏好、3-bit 确认序号 `ackedSeq`、同一 10-bit `hostTag` 与 5-bit 校验和），并覆盖清理非活跃/历史旧版残留值；身份暂缺时等待，严禁回退写入 `PlayerArray[1]`。客机侧接收时必须同时验证本机 `PlayerState::Score` 存在当前房主下发的合法确认槽，且非本机活跃玩家中存在唯一一枚 `hostTag` 同时匹配该玩家自身身份指纹与本机确认槽的房主信标；仅队友残留旧值、上一轮旧候选码（`7104000..7104015`）或来源无法核对时保守失败关闭，既不点亮也不发包。
   - **客机→兼容房主（带序确认与同房重生保活）**：当且仅当客机完成上述 v2 房主核验（`hostCraftSynced == true`）时，客机可独立勾选或关闭本机「个人免费制作 / 个人解锁配方」，通过原生整型 RPC `ASurvivalPlayerController::ServerUpdateConnectionGroupIndex` 发送 `0xC00000..0xCFFFFF` 编码（携带目标 `hostTag`、2-bit 期望偏好、3-bit 递增序号与 5-bit 校验和），开启与关闭均严格等待当前房主写回对应确认槽后才切换已生效状态，未确认期间菜单明确显示「待同步」且不提前点亮本地制作。兼容房主收到校验通过的偏好后按客机 `PlayerState` 地址隔离记录并立即回写该客机确认槽与 `ForceNetUpdate()`，在制作/修理/强化类 Server RPC 入口按实际发起玩家临时切换 `USurvivalGameModeSettings` 并在 Post-Hook 立刻无损还原。同房间内房主或客机死亡重生导致 `Pawn` 短暂失效但 `SurvivalGameState` 未结束时保留已确认偏好，仅在真正离房/切档或收到 `ASurvivalGameState::MulticastNotifyPlayerLeave` / 玩家失活时清理相应偏好并还原 `Score = 0.0`。

## Considered Options

- **调用官方 `UpdateCustomSettings()` / `SwapToCustom()`**：虽然直接由引擎持久化且天然同步自定义面板，但会触发 `OnGameModeChanged` 并将 `CurrentGameMode` 永久切换为 `Custom`，导致 `UAchievementsComponent` 永久锁定该存档的 Steam 成就。
- **将免费制作彻底收口为房主单一全队开关并禁用客机开关**：虽然逻辑最简单，但在房主关闭全队开关时客机无法自行开启个人免费制作，不符合单客机按需体验的使用诉求；拆分为「全队开关 + 个人开关」并由兼容房主按发起玩家裁决后，可同时兼顾全队一键同步与单客机独立开关。
- **切世界/退回主菜单时清空 `origDamageMap`**：曾为早期初版方案；由于未意识到 `GameModeSettings` 指向跨存档常驻蓝图 CDO，多次读档会把上次放大的倍率反复当成“原版基准”引发严重复利（如 3 次读档叠乘至 34.32x）且使开关关闭后无法还原，已明确废止。
- **按三难度枚举硬编码原版伤害数值表**：虽能抵抗外部改写，但会与第三方平衡 Mod 冲突且在官方后续调整难度数值时过期，不如动态首次采集 + 进程会话快照稳健。
- **拦截并改写玩家死亡/伤害结算函数（Hook 战斗与死亡逻辑）**：可实现更细粒度的过滤，但跨游戏小版本维护成本高，且需要自行处理联机客户端同步与异常中断回滚。

## Consequences

- 存档始终保持 `Normal / Relaxed / Hard` 原版生存模式，卸载插件后不留任何存档污染，Steam 成就完全不受影响。
- 无论同一游戏进程内读档多少次、切换难度多少次、开关切换多少次或触发 UE4SS 热重载，玩家/怪物伤害倍率始终严格等于 `难度原版基准 × 菜单倍率`，堆叠上限与全部 7 个游戏模式字段均彻底杜绝复利叠乘与还原失效。
- 联机客机端不会污染本地伤害/秒建/死亡 CDO 或篡改本机 `config.json`；加入兼容房主时既可自动跟随房主全队开关，也可在全队关闭时自行开启或关闭个人免费制作而不影响其他队友；加入未装兼容 Mod 的原版房主时严格维持原版规则。
