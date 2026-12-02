---
status: accepted
---

# 乳牙返还沿用房主权威、数组移除重写与 NG+ 保护

在《Grounded》Steam 1.4.7 中，个人普通乳牙加点（`UPlayerUpgradeComponent.PlayerUpgrades`）与全队共享高级乳牙加点（`UPartyComponent.ItemStackUpgrades`）均仅在房主端拥有写权威，原版不存在任何洗点 RPC。因此我们决定乳牙返还沿用与 [ADR-0007](./0007-host-authority-mutation-unlock.md) 一致的纯房主权威：仅房主在菜单第一页执行（提供「我的普通乳牙」「全队普通乳牙」「指定在线队友普通乳牙」与「全队高级乳牙」四项操作，均配 3 秒二次点击防误触确认），由房主直接从权威数组移除已重置条目、按计数撤销角色对应常驻 `UStatusEffect`、通过原版 `UPerkComponent` 接口裁剪全部突变套装超出新槽位上限的尾部突变，并经 `OnRep_*` 与 `ForceNetUpdate` 原生同步给所有在线客机及随存档持久化；客机端保持只读提示。

## Considered Options

- **客机复用 `ServerUnlockUpgradeTier` 哨兵 RPC 委托房主执行**：反汇编确认 `UPlayerUpgradeComponent::ServerUnlockUpgradeTier_Validate` 恒返回 `true` 且未知 `RowName` 在 `_Implementation` 中会安全空返回，理论上可由客机借该原生 RPC 向装有 Mod 的房主发起自助洗点请求。但该路线强依赖主客机同时安装本 Mod、无法覆盖未装 Mod 或跨平台队友，且打破全仓统一的**房主权威**边界；最终决定保持纯房主权威，并以「指定在线队友单选」满足队友单独洗点且不误伤他人的联机诉求。
- **仅将 `PlayerUpgrades[i].Tier` 置 `0` 而不移除数组条目**：反汇编证实 `UPlayerUpgradeComponent::GetPerkCountBonus()` 会将 `Tier - 1` 钳位至索引 `0`，导致残留条目仍错误提供 `+1` 突变槽位；因此必须通过 UE4SS `TArray` 表重写直接移除已重置条目（而非原地置 0）。
- **多周目 NG+ 一刀切清空 `PlayerUpgrades`**：反汇编证实当 `NewGamePlusLevel > 0` 时，`GetTotalSpentPoints()` 会按 `GlobalSaveLoadData.CustomLoadRestoreSettings[NewGamePlus].PlayerUpgradesToNotReset` 跳过跨周目免重置项（如最大激活突变槽位）；若强行清零既不会退还当前周目点数、又会白白丢失槽位。因此 NG+ 自动保留免重置项与 `LegacyEffects` 历史周目永久增益。

## Consequences

- 零客机端协议与状态机复杂度，未装 Mod 或跨平台（Xbox/PS/Switch）队友同样可由房主精准定向返还或全队返还，并随存档永久生效且 100% 保留 Steam 成就。
- 0 周目全部返还后，目标玩家全部套装中超出默认 2 格的尾部突变会被原版接口静默卸下，杜绝 `5/2` 异常超装状态；角色当前生命/耐力同步钳位至新上限，避免血条/耐力条溢出显示。
- 返还全队高级乳牙仅清空 `ItemStackUpgrades` 堆叠强化记录，不销毁背包或储物箱中已超过新上限的现存物品堆叠，且与本 Mod 独立的物品堆叠上限倍率互不冲突。
