---
status: accepted
---

# 一键找回背包采用唤醒远距 LOD 并瞬移背包实体到玩家脚边

实现「一键找回背包」时，我们选择扫描世界中全部玩家掉落背包（包括通过 `ULootBagLODActor:ConvertToFullActorBlocking()` 唤醒远距离已卸载的背包代理），过滤掉建筑战利品袋（`ELootBagType != PlayerBackpack`）与已空背包后，按 Grounded 实际比例（`100 UE 单位 = 游戏内 1 cm`）确认目标玩家站稳实体地面，并按「正前方 `95` UE 单位（多包 `55` UE 单位扇形） → 较近或侧前方 → 脚边多槽」顺序经水平防穿墙与向下地面射线校验后仅使用 `K2_TeleportTo` 安全落位，最后通过 UE4 标准服务端复制接口 `FlushNetDormancy()` + `ForceNetUpdate()` 推送联机坐标。

## Considered Options

- **调用引擎内置 `USurvivalGameplayStatics::RecoverPlayerBackpacks()`**：引擎原生支持把所有玩家背包送回开局手提箱（Kid Case），但存在每次读档只能用一次（`bHasRecoveredPlayerBackpacks`）的限制，且玩家仍需从地图另一端跑回出生点拾取。
- **直接调用 `UInventoryComponent::ServerTransferAllFrom()` 自动转入玩家背包**：当玩家当前背包格子已满或同时存在多个死亡背包时，会出现部分物品装不下的拆分溢出问题，还需额外兜底处理剩余容器。

## Consequences

- 玩家无论身处地图何处，点击后背包实体立刻出现在身边已确认实体地面上，按 `E` 即可像原版一样自由拾取或挑拣，彻底规避满包溢出与丢物品风险。
- 移动世界实体依赖服务端权威，因此多人联机中该操作仅限房主执行（客机端灰显禁用）；房主可通过「找回我的背包」与「找回全队背包（在线队友送至各自身边、离线玩家送至房主身边）」兼顾单人与联机场景。
- **关键引擎安全约束（LOD 零误唤醒）**：Grounded 世界中大量未流式加载的实验室 Ominent 宝箱与建筑战利品袋底层同样使用 `ULootBagLODActor`，严禁对其批量调用 `ConvertToFullActorBlocking()`（否则会在未加载子关卡强行生成实体并引发 `UBaseLODActor` 空指针闪退）。因此在唤醒任何 LOD 前，必须先完成只读前置校验（`HUDMarkerManagerComponent` 的 `DroppedBackpack` 标记 / `BP_Backpack` 类型白名单与宝箱黑名单 / `UProxyLootBagActor` 归属者校验 / `UProxyInventoryComponent` 非空校验），仅唤醒确认匹配的少量玩家掉落背包。
- **关键引擎安全约束（严禁房主侧调用 `ALootBag:ResyncReplicationTransform()`）**：经对 `Maine-Win64-Shipping.exe` 反汇编确认，`ALootBag::ResyncReplicationTransform` 直接尾调用 `AActor::PostNetReceiveLocationAndRotation`，用 `ReplicatedMovement.Location` 覆写 `RootComponent` 世界坐标，原本仅用于客机端回拉对齐。房主/单人侧在瞬移背包后调用它，会把刚落到脚边的坐标覆写回旧值（刚唤醒的 LOD 或静止背包往往为 `(0, 0, 0)` 地下越界坐标），进而触发游戏越界保护将背包送回开局手提箱（Kid Case）；服务端同步必须仅使用 `FlushNetDormancy()` + `ForceNetUpdate()`。
- **关键引擎安全约束（规避 UE4SS `OutHit` 位域漏掩码缺陷与动态背包碰撞净空）**：
  - `FHitResult` 中 `bBlockingHit`（位 0）与 `bStartPenetrating`（位 1）共用偏移 `0x005D`，而 UE4SS 4.x 在 `push_boolproperty(Operation::GetNonTrivialLocal)` 将 `LineTraceSingle` 输出结构转为 Lua 表时未应用 `field_mask`，直接把整字节强转为 `bool`，导致任意正常命中地面的射线都会把 `OutHit.bStartPenetrating` 误读为 `true`。因此 Lua 层严禁信任 `OutHit` 表的 `bStartPenetrating` 位域，必须仅使用非位域浮点字段（`PenetrationDepth > 0.001`，或同时满足 `Time <= 0.0001` 与 `Distance <= 0.001`）判定真实起点穿透。
  - 为避免石块平台、地基等表面因固定 `15` UE 抬高不足导致背包底部碰撞体贴地穿模而被 `K2_TeleportTo` 拒绝或顶高超限，传送前优先通过 `GetActorBounds(true)` 动态计算当前姿态下背包原点到碰撞底部的净空高度（叠加安全余量并夹紧至 `[15, 60]` UE，读不到时回退 `15` UE），并在首次调用 `K2_TeleportTo` 时**优先保留背包原旋转 `origRot`**，确保净空与落位姿态严格一致（避免侧倒背包按薄边净空却被强行扶正至零旋转导致底部穿模全拒）；仅当原姿态被引擎拒放时，再沿背包当前世界 `Up` 向量反投影计算目标扶正姿态净空并尝试 `{0, 0, 0}` 回退，同时在失败日志中细化输出各阶段拦截原因计数。
- **落点探测、零无碰撞硬放与回滚确认规则**：
  1. **先确认人站稳**：`UCharacterMovementComponent::CurrentFloor` 仅在着地行走时更新，因此必须先确认角色当前处于着地行走态（`IsMovingOnGround()` 或 `MOVE_Walking`/`MOVE_NavWalking`，拒绝下落/游泳/飞行）才采用有效 `CurrentFloor` 地面命中；读不到时使用真实 `CapsuleComponent:GetScaledCapsuleHalfHeight()` 配合向下 `LineTraceSingle` 探测地面，严禁用固定偏移猜测脚底；未确认站在实体地面上时拒绝移动并提示站到平地重试。
  2. **拆开两个距离标准与多包防重叠**：`120` UE 单位（游戏内 `1.2 cm`）仅作为候选点与实际落点下方的**地面落差上限**（防悬崖/深渊，并限制台阶上浮 ≤ `60` UE 单位），绝不作为传送成功容差；传送微调容差收紧为水平 ≤ `35` UE / 垂直 ≤ `40` UE，并复核实际读回坐标满足就地可拾取（水平 ≤ `220` UE 单位、与玩家脚底高度差与动态净空匹配）、玩家腰部至落点水平射线不隔墙、落点正下方存在实体地面且与同玩家已落位背包保持 ≥ `35`–`40` UE 单位间距（多包回退绝不堆叠到同一点）。
  3. **彻底移除 `bSweep=false` 无碰撞硬放与失败回滚确认**：所有候选点均仅调用 `K2_TeleportTo`，必须同时满足引擎返回 `true` 且读回坐标通过全部检查才计为找回成功（离线玩家背包同样仅在实际送达房主身边后计入代收计数，绝不在分组阶段提前累加）。若所有候选点均未通过但背包已发生位移（> `5` UE 单位），须尝试迁回原位并读回确认（误差 ≤ `15` UE 单位）；若无法确认回到原位，须单独向玩家警示，严禁宣称“留在原位”。
