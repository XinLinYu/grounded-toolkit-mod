--[[
    文件：lua/GroundedQoL/Scripts/milk_molars.lua
    职责：已加点乳牙全部返还（纯 Lua 房主权威版，见 ADR-0009）。
    设计原则：
      1. 严格遵循房主权威：仅在 GameThread 且 HasAuthority()==true 时写入，客机零写入；
      2. 普通乳牙（UPlayerUpgradeComponent.PlayerUpgrades）：
         - 通过 UE4SS TArray 表重写移除已重置条目（绝不残留 Tier=0 条目，规避 GetPerkCountBonus 索引钳位 +1 槽位缺陷）；
         - 0 周目全部返还并经原版 UPerkComponent 接口静默裁剪全部突变套装超出新上限的尾部突变；
         - 多周目 NG+ 自动保留原版 PlayerUpgradesToNotReset 免重置项与 LegacyEffects 历史周目永久增益；
         - 按计数精准撤销存活角色对应的 EStatusEffectOriginType::Upgrade 常驻增益并钳位当前生命/耐力至新上限；
      3. 高级乳牙（UPartyComponent.ItemStackUpgrades）：
         - 清空全队共享堆叠强化条目并全额退还可用高级乳牙点数，不销毁现存超上限物品堆叠；
      4. 所有改动经 OnRep_* 与 ForceNetUpdate 原生同步给全队在线客机并随存档永久保存，100% 保留 Steam 成就。
]]

local MilkMolars = {}

local E_LOAD_RESET_NEW_GAME_PLUS = 2
local E_PLAYER_UPGRADE_TYPE_PERK = 2
local E_STATUS_EFFECT_ORIGIN_UPGRADE = 5

--- 兼容 UE4SS 4.x 中 RemoteUnrealParam 与直接 UObject 两种形态。
local function unwrapObject(val)
    if val == nil then return nil end
    local okValid, hasIsValid = pcall(function()
        return type(val.IsValid) == "function"
    end)
    if okValid and hasIsValid then
        return val
    end
    local okGet, inner = pcall(function()
        if type(val.get) == "function" then return val:get() end
        if type(val.Get) == "function" then return val:Get() end
        return nil
    end)
    if okGet and inner ~= nil then
        return inner
    end
    return val
end

local function address(obj)
    if not obj then return nil end
    local ok, addr = pcall(function()
        if type(obj.IsValid) ~= "function" or obj:IsValid() ~= true then return nil end
        if type(obj.GetAddress) ~= "function" then return nil end
        local a = obj:GetAddress()
        if not a or a == 0 then return nil end
        return a
    end)
    return ok and addr or nil
end

--- 兼容普通 Lua table 与带 GetArrayNum() 的 UE4SS TArray userdata。
local function arrayCount(list)
    if type(list) == "table" then return #list end
    if list == nil then return nil end
    local ok, count = pcall(function()
        if type(list.GetArrayNum) == "function" then
            return list:GetArrayNum()
        end
        return #list
    end)
    if ok and type(count) == "number" and count >= 0 and count % 1 == 0 then
        return count
    end
    return nil
end

local function nameToString(rawName)
    if rawName == nil then return nil end
    if type(rawName) == "string" then
        return (rawName ~= "" and rawName ~= "None") and rawName or nil
    end
    local ok, s = pcall(function()
        if type(rawName.ToString) == "function" then
            return rawName:ToString()
        end
        if rawName.Name ~= nil then
            return nameToString(rawName.Name)
        end
        return nil
    end)
    if ok and type(s) == "string" and s ~= "" and s ~= "None" then
        return s
    end
    return nil
end

local function readRowName(handle)
    if handle == nil then return nil end
    local ok, rn = pcall(function()
        return nameToString(handle.RowName)
    end)
    return ok and rn or nil
end

local function safePlayerLabel(ps, fallbackIndex)
    local ok, name = pcall(function()
        if type(ps.GetPlayerName) == "function" then
            local n = ps:GetPlayerName()
            if type(n) == "string" then return n end
            if n and type(n.ToString) == "function" then return n:ToString() end
        end
        return nil
    end)
    if ok and type(name) == "string" and name ~= "" then
        return name
    end
    return "玩家#" .. tostring(fallbackIndex or 0)
end

local function makePlayerKey(ps, psAddr)
    local okPid, pid = pcall(function() return ps.PlayerId end)
    if okPid and type(pid) == "number" and pid > 0 and pid % 1 == 0 then
        return "pid:" .. tostring(pid)
    end
    return "addr:" .. tostring(psAddr)
end

local function readIntResult(obj, methodName, fallbackProp)
    if not obj then return 0 end
    local ok, val = pcall(function()
        if type(obj[methodName]) == "function" then
            return obj[methodName](obj)
        end
        if fallbackProp then
            return obj[fallbackProp]
        end
        return 0
    end)
    if ok and type(val) == "number" and val == val then
        return math.floor(val)
    end
    return 0
end

local function getValidUpgradeComponent(ps)
    local psAddr = address(ps)
    if not psAddr then return nil end
    local okAuth, hasAuth = pcall(function() return ps:HasAuthority() end)
    if not okAuth or hasAuth ~= true then return nil end
    local okInactive, inactive = pcall(function() return ps.bIsInactive end)
    if okInactive and (inactive == true or inactive == 1) then return nil end
    local okSpec, onlySpec = pcall(function() return ps.bOnlySpectator end)
    if okSpec and (onlySpec == true or onlySpec == 1) then return nil end
    local okBot, isBot = pcall(function() return ps.bIsABot end)
    if okBot and (isBot == true or isBot == 1) then return nil end

    local okComp, comp = pcall(function() return ps.PlayerUpgradeComponent end)
    if not okComp or not address(comp) then return nil end
    local okOwner, owner = pcall(function() return comp:GetOwner() end)
    if not okOwner or address(owner) ~= psAddr then return nil end
    return comp
end

local function getPlayerPawn(ps)
    local ok, pawn = pcall(function()
        local p = ps.PawnPrivate
        if address(p) then return p end
        return ps.Pawn
    end)
    if ok and address(pawn) then
        return pawn
    end
    return nil
end

--- 收集房主本人与当前房间所有在线队友的 PlayerState / PlayerUpgradeComponent（按地址去重）。
local function collectOnlinePlayers(world, gs, statics)
    local hostEntry = nil
    local all = {}
    local teammates = {}
    local seen = {}

    local function addPlayerState(rawPs, isHostFlag)
        local ps = unwrapObject(rawPs)
        local psAddr = address(ps)
        if not psAddr or seen[psAddr] then return end
        local comp = getValidUpgradeComponent(ps)
        if not comp then return end
        seen[psAddr] = true
        local idx = #all + 1
        local entry = {
            ps = ps,
            psAddr = psAddr,
            component = comp,
            key = makePlayerKey(ps, psAddr),
            name = safePlayerLabel(ps, idx),
            isHost = isHostFlag == true,
        }
        all[idx] = entry
        if isHostFlag then
            hostEntry = entry
            return
        end
        teammates[#teammates + 1] = entry
    end

    -- 1. 优先通过局部 SurvivalPlayerState 精确定位房主本人
    local hostPs = nil
    if address(statics) and address(world) then
        pcall(function() hostPs = statics:GetLocalSurvivalPlayerState(world) end)
        if not address(hostPs) then
            pcall(function()
                local hostPc = statics:GetLocalSurvivalPlayerController(world)
                if address(hostPc) then hostPs = hostPc.PlayerState end
            end)
        end
    end
    addPlayerState(hostPs, true)

    -- 2. 遍历 GameState.PlayerArray 与 PartyComponent.PartyMembers 收集全部在线队友
    pcall(function()
        local players = gs.PlayerArray
        local count = arrayCount(players)
        if type(count) == "number" then
            for i = 1, count do
                addPlayerState(players[i], false)
            end
        end
    end)
    pcall(function()
        local party = gs.PartyComponent
        local members = address(party) and party.PartyMembers or nil
        local count = arrayCount(members)
        if type(count) == "number" then
            for i = 1, count do
                local pawn = unwrapObject(members[i])
                if address(pawn) then
                    addPlayerState(pawn.PlayerState, false)
                end
            end
        end
    end)

    table.sort(teammates, function(a, b)
        if a.name ~= b.name then return a.name < b.name end
        return a.key < b.key
    end)

    return hostEntry, all, teammates
end

local function areUpgradesForcedUnlocked(gs)
    local okFn, unlocked = pcall(function()
        if type(gs.AreUpgradesUnlocked) == "function" then
            return gs:AreUpgradesUnlocked()
        end
        return false
    end)
    if okFn and unlocked == true then return true end
    local okMode, modeUnlocked = pcall(function()
        local smm = gs.SurvivalModeManagerComponent
        local settings = address(smm) and smm.GameModeSettings or nil
        if not address(settings) then return false end
        return settings.bUpgradesUnlocked == true or settings.bUpgradesUnlocked == 1
    end)
    return okMode and modeUnlocked == true
end

local function getNewGamePlusLevel(world, statics)
    local level = 0
    pcall(function()
        if address(statics) and address(world) and type(statics.GetNewGamePlusVersion) == "function" then
            local lv = statics:GetNewGamePlusVersion(world)
            if type(lv) == "number" and lv > 0 then
                level = math.floor(lv)
            end
        end
    end)
    return level
end

--- 读取 NG+ 原版免重置项集合（GlobalSaveLoadData.CustomLoadRestoreSettings[NewGamePlus].PlayerUpgradesToNotReset）。
-- @return protectedSet, hasExplicitConfig
local function collectProtectedUpgradeNames(ngPlusLevel, instance)
    local protected = {}
    if ngPlusLevel <= 0 then
        return protected, true
    end

    local function extractFromSettings(settings)
        if not settings then return end
        local list = nil
        pcall(function() list = settings.PlayerUpgradesToNotReset end)
        local count = arrayCount(list)
        if type(count) ~= "number" or count <= 0 then return end
        for i = 1, count do
            local rn = readRowName(list[i])
            if rn then
                protected[rn] = true
            end
        end
    end

    pcall(function()
        local saveData = address(instance) and instance.GlobalSaveLoadData or nil
        local settingsMap = address(saveData) and saveData.CustomLoadRestoreSettings or nil
        if not settingsMap then return end
        if type(settingsMap.ForEach) == "function" then
            settingsMap:ForEach(function(kParam, vParam)
                local k = unwrapObject(kParam)
                if k == E_LOAD_RESET_NEW_GAME_PLUS then
                    extractFromSettings(unwrapObject(vParam))
                end
            end)
        end
        if next(protected) == nil and type(settingsMap) == "table" then
            extractFromSettings(settingsMap[E_LOAD_RESET_NEW_GAME_PLUS])
        end
    end)

    return protected, (next(protected) ~= nil)
end

--- 按需要撤销的状态效果 RowName 计数，从角色 StatusEffectComponent 精准移除本轮洗掉的 Upgrade 增益（绝不误删 NG+ LegacyEffects）。
local function removeResetStatusEffects(pawn, removeNeed)
    if not address(pawn) or next(removeNeed) == nil then
        return 0
    end

    local sec = nil
    pcall(function() sec = pawn.StatusEffectComponent end)
    if not address(sec) then
        return 0
    end

    local toRemove = {}
    local seenEff = {}

    local function scanList(rawList)
        local count = arrayCount(rawList)
        if type(count) ~= "number" or count <= 0 then return end
        for i = 1, count do
            local eff = unwrapObject(rawList[i])
            local effAddr = address(eff)
            if effAddr and not seenEff[effAddr] then
                seenEff[effAddr] = true
                local okMatch, rn = pcall(function()
                    local origin = (type(eff.GetOriginType) == "function") and eff:GetOriginType() or eff.OriginType
                    if origin ~= E_STATUS_EFFECT_ORIGIN_UPGRADE then
                        return nil
                    end
                    local handle = (type(eff.GetDataHandle) == "function") and eff:GetDataHandle() or eff.StatusEffectRowHandle
                    return readRowName(handle)
                end)
                if okMatch and rn and removeNeed[rn] and removeNeed[rn] > 0 then
                    removeNeed[rn] = removeNeed[rn] - 1
                    toRemove[#toRemove + 1] = eff
                end
            end
        end
    end

    pcall(function()
        if type(sec.GetStatusEffects) == "function" then
            scanList(sec:GetStatusEffects())
        end
    end)
    pcall(function() scanList(sec.StatusEffects) end)
    pcall(function() scanList(sec.InfiniteDefaultStatusEffects) end)

    local removed = 0
    for _, eff in ipairs(toRemove) do
        local okRem = pcall(function()
            sec:RemoveEffect(eff, true)
        end)
        if okRem then
            removed = removed + 1
        end
    end

    -- 生命上限/耐力上限回落后钳位当前值，防止 HUD 血条或耐力条溢出显示
    pcall(function()
        local hc = pawn.HealthComponent
        if address(hc) and type(hc.GetCurrentHealth) == "function" and type(hc.GetMaxHealth) == "function" and type(hc.SetCurrentHealth) == "function" then
            local curHp = hc:GetCurrentHealth()
            local maxHp = hc:GetMaxHealth()
            if type(curHp) == "number" and type(maxHp) == "number" and maxHp > 0 and curHp > maxHp then
                hc:SetCurrentHealth(maxHp)
            end
        end
    end)
    pcall(function()
        local sc = pawn.StaminaComponent
        if address(sc) and type(sc.GetCurrentStamina) == "function" and type(sc.GetMaxStamina) == "function" then
            local curStam = sc:GetCurrentStamina()
            local maxStam = sc:GetMaxStamina()
            if type(curStam) == "number" and type(maxStam) == "number" and maxStam > 0 and curStam > maxStam then
                if type(sc.ConsumeStamina) == "function" then
                    sc:ConsumeStamina(curStam - maxStam)
                    return
                end
                sc.CurrentStamina = maxStam
            end
        end
    end)

    return removed
end

--- 槽位上限下降后，经原版 UPerkComponent 接口静默卸下当前激活与全部切换套装超出新上限的尾部突变。
-- 底层契约（基于实机反汇编）：
--   1. ServerUnequipPerk_Implementation 按 FName_NetCrc+0x08 未反射 CRC 比对，必须原样传入实体的 PerkName 结构体句柄；
--   2. 当前激活套装的实时已装备突变存于 UPerkComponent.Perks（bEquipped==true），Loadouts[ActiveLoadout] 仅在切套装时回写；
--   3. ServerSwitchLoadout 先将当前已装备突变回写至原套装，再按 GetMaxEquippedPerks() 上限装备目标套装（超额尾部自动跳过）。
local function trimExcessEquippedPerks(ps)
    local perkComp = nil
    pcall(function() perkComp = ps.PerkComponent end)
    if not address(perkComp) then
        return 0
    end

    local okMax, maxSlots = pcall(function() return perkComp:GetMaxEquippedPerks() end)
    if not okMax or type(maxSlots) ~= "number" or maxSlots < 0 then
        return 0
    end

    local function unequipActiveExcess()
        local perksList = nil
        pcall(function() perksList = perkComp.Perks end)
        local pCount = arrayCount(perksList)
        if type(pCount) ~= "number" or pCount <= 0 then
            return 0
        end

        local equipped = {}
        for i = 1, pCount do
            local entry = perksList[i]
            local isEq = entry and (entry.bEquipped == true or entry.bEquipped == 1)
            if isEq and entry.PerkName ~= nil then
                equipped[#equipped + 1] = entry.PerkName
            end
        end
        if #equipped <= maxSlots then
            return 0
        end

        local unequipped = 0
        for k = #equipped, maxSlots + 1, -1 do
            local okUneq = pcall(function()
                perkComp:ServerUnequipPerk(equipped[k])
            end)
            if okUneq then
                unequipped = unequipped + 1
            end
        end
        return unequipped
    end

    local loadouts = nil
    pcall(function() loadouts = perkComp.Loadouts end)
    local loadoutCount = arrayCount(loadouts) or 0

    local origLoadout = 0
    pcall(function()
        if type(perkComp.ActiveLoadout) == "number" then
            origLoadout = perkComp.ActiveLoadout
        end
    end)

    -- 1. 先卸下当前激活套装（Perks 中 bEquipped==true）超出新槽位上限的尾部突变
    local activeTrimmed = unequipActiveExcess()
    local trimmed = activeTrimmed
    local currentLoadout = origLoadout
    local touchedInactive = {}

    -- 2. 遍历全部非激活套装：凡历史保存条目超出 maxSlots 者，静默切入裁剪并由后续切换自动回写精简结果
    for li = 0, loadoutCount - 1 do
        if li ~= origLoadout then
            local ld = loadouts[li + 1]
            local beforeCnt = arrayCount(ld and ld.Perks) or 0
            if beforeCnt > maxSlots then
                local okSw = pcall(function()
                    perkComp:ServerSwitchLoadout(li, false)
                end)
                if okSw then
                    currentLoadout = li
                    unequipActiveExcess()
                    touchedInactive[#touchedInactive + 1] = { idx = li, before = beforeCnt }
                end
            end
        end
    end

    -- 3. 切回原激活套装（同步将最后一个非激活套装与当前激活套装的裁剪结果回写至 Loadouts 并静默通知客机）
    local origLoadoutStale = origLoadout >= 0 and origLoadout < loadoutCount
        and ((arrayCount(loadouts[origLoadout + 1] and loadouts[origLoadout + 1].Perks) or 0) > maxSlots)
    if (currentLoadout ~= origLoadout or activeTrimmed > 0 or origLoadoutStale)
        and origLoadout >= 0 and origLoadout < loadoutCount then
        pcall(function() perkComp:ServerSwitchLoadout(origLoadout, false) end)
    end

    local freshLoadouts = loadouts
    pcall(function() freshLoadouts = perkComp.Loadouts end)
    for _, item in ipairs(touchedInactive) do
        local ld = freshLoadouts and freshLoadouts[item.idx + 1] or nil
        local afterCnt = arrayCount(ld and ld.Perks) or 0
        if item.before > afterCnt then
            trimmed = trimmed + (item.before - afterCnt)
        end
    end

    return trimmed
end

--- 对单个玩家的 UPlayerUpgradeComponent 执行普通乳牙返还。
local function refundSinglePlayer(ps, comp, upgradeTable, protectedSet, ngPlusFallbackPerkProtect)
    local beforeSpent = readIntResult(comp, "GetTotalSpentPoints")
    local beforeRem = readIntResult(comp, "GetRemainingUpgradePoints")

    local upgrades = nil
    local okUpg = pcall(function() upgrades = comp.PlayerUpgrades end)
    if not okUpg or upgrades == nil then
        return false, 0, 0, 0, "玩家乳牙加点数组尚未就绪"
    end

    local count = arrayCount(upgrades)
    if type(count) ~= "number" then
        return false, 0, 0, 0, "无法读取玩家乳牙加点数组长度"
    end

    local keptEntries = {}
    local removeNeed = {}
    local resetEntryCount = 0

    for i = 1, count do
        local entry = upgrades[i]
        local rn = entry and nameToString(entry.UpgradeName) or nil
        local tier = entry and tonumber(entry.Tier) or 0
        if rn and tier > 0 then
            local okRow, row = pcall(function() return upgradeTable:FindRow(rn) end)
            local validRow = (okRow and row) and row or nil
            local isProtected = (protectedSet[rn] == true)
                or (ngPlusFallbackPerkProtect and validRow and validRow.UpgradeType == E_PLAYER_UPGRADE_TYPE_PERK)
            if isProtected then
                -- 原样保留原始 FPlayerUpgrade 结构体句柄，由 UE4SS CopyScriptStruct 完整拷贝全部 32 字节（含未反射的 FName_NetCrc+0x08 CRC）
                keptEntries[#keptEntries + 1] = entry
            end
            if not isProtected then
                resetEntryCount = resetEntryCount + 1
                local tiers = validRow and validRow.Tiers or nil
                local tierCount = arrayCount(tiers) or 0
                if tierCount > 0 then
                    local tierIdx = math.max(1, math.min(tier, tierCount))
                    local tierData = tiers[tierIdx]
                    local effList = tierData and tierData.StatusEffectData or nil
                    local effCount = arrayCount(effList) or 0
                    for ei = 1, effCount do
                        local effName = readRowName(effList[ei])
                        if effName then
                            removeNeed[effName] = (removeNeed[effName] or 0) + 1
                        end
                    end
                end
            end
        end
    end

    if resetEntryCount == 0 and beforeSpent <= 0 then
        return true, 0, 0, 0, nil
    end

    -- 通过表重写移除已重置条目（避免残留 Tier=0 条目导致 GetPerkCountBonus 钳位残留 +1 槽位）
    local okWrite, writeErr = pcall(function()
        comp.PlayerUpgrades = keptEntries
    end)
    if not okWrite then
        return false, 0, 0, 0, "写入 PlayerUpgrades 失败: " .. tostring(writeErr)
    end

    local afterCount = arrayCount(comp.PlayerUpgrades)
    local afterSpent = readIntResult(comp, "GetTotalSpentPoints")
    local afterRem = readIntResult(comp, "GetRemainingUpgradePoints")
    if afterCount ~= #keptEntries or afterSpent ~= 0 then
        return false, 0, 0, 0, string.format(
            "返还结果校验不匹配 (数组=%s期望%d, 剩余消耗=%d)",
            tostring(afterCount), #keptEntries, afterSpent
        )
    end

    local pawn = getPlayerPawn(ps)
    removeResetStatusEffects(pawn, removeNeed)
    local trimmedPerks = trimExcessEquippedPerks(ps)

    -- 刷新房主本地事件并立即推向所有在线客机
    pcall(function() comp:OnRep_PlayerUpgrades() end)
    pcall(function() if type(ps.ForceNetUpdate) == "function" then ps:ForceNetUpdate() end end)
    pcall(function() if address(pawn) and type(pawn.ForceNetUpdate) == "function" then pawn:ForceNetUpdate() end end)

    local refunded = math.max(0, beforeSpent - afterSpent)
    if refunded == 0 and afterRem > beforeRem then
        refunded = afterRem - beforeRem
    end

    return true, refunded, resetEntryCount, trimmedPerks, nil
end

--- 读取全队共享高级乳牙（UPartyComponent.ItemStackUpgrades）的已加点与可用摘要。
local function readPartyMegaSummary(party)
    if not address(party) then
        return 0, 0, 0, 0
    end
    local total = readIntResult(party, "GetTotalPartyUpgradePoints", "PartyUpgradePoints")
    local remaining = readIntResult(party, "GetRemainingPartyUpgradePoints")
    local spent = math.max(0, total - remaining)
    local upgrades = nil
    pcall(function() upgrades = party.ItemStackUpgrades end)
    local entryCount = arrayCount(upgrades) or 0
    return total, spent, remaining, entryCount
end

local function emptySummary()
    return {
        spentMilkMolars = 0,
        remainingMilkMolars = 0,
        spentMegaMolars = 0,
        remainingMegaMolars = 0,
        newGamePlusLevel = 0,
        onlineTeammates = {},
    }
end

--- 只读查询房主个人普通乳牙、全队高级乳牙与在线队友列表（仅在房主进图时调用，零 FindFirstOf）。
function MilkMolars.getSummary(viewport, statics, gsOverride)
    local summary = emptySummary()
    local world = address(viewport) and viewport:GetWorld() or nil
    local gs = address(gsOverride) and gsOverride or (address(world) and world.GameState or nil)
    if not address(gs) then
        return summary
    end

    local okAuth, hasAuth = pcall(function() return gs:HasAuthority() end)
    if not okAuth or hasAuth ~= true then
        return summary
    end

    summary.newGamePlusLevel = getNewGamePlusLevel(world, statics)

    local hostEntry, _, teammates = collectOnlinePlayers(world, gs, statics)
    if hostEntry then
        summary.spentMilkMolars = readIntResult(hostEntry.component, "GetTotalSpentPoints")
        summary.remainingMilkMolars = readIntResult(hostEntry.component, "GetRemainingUpgradePoints")
    end

    local party = nil
    pcall(function() party = gs.PartyComponent end)
    local _, spentMega, remMega = readPartyMegaSummary(party)
    summary.spentMegaMolars = spentMega
    summary.remainingMegaMolars = remMega

    for _, mate in ipairs(teammates) do
        summary.onlineTeammates[#summary.onlineTeammates + 1] = {
            key = mate.key,
            name = mate.name,
            spentMilkMolars = readIntResult(mate.component, "GetTotalSpentPoints"),
            remainingMilkMolars = readIntResult(mate.component, "GetRemainingUpgradePoints"),
        }
    end

    return summary
end

--- 公共房主权威前置校验。
local function validateHostContext(viewport, statics)
    if not address(viewport) or not address(statics) then
        return nil, nil, nil, "当前尚未进入生存存档，无法返还乳牙。"
    end

    local world = viewport:GetWorld()
    local gs = address(world) and world.GameState or nil
    if not address(world) or not address(gs) then
        return nil, nil, nil, "当前尚未进入生存存档，无法返还乳牙。"
    end

    if statics:IsLoadingSave(world) ~= false or statics:IsPlaygroundMode(world) ~= false then
        return nil, nil, nil, "存档正在加载或处于游乐场模式，未修改乳牙进度。"
    end

    if gs:HasAuthority() ~= true then
        return nil, nil, nil, "仅房主可执行乳牙返还（请由房主在菜单中操作）。"
    end

    if areUpgradesForcedUnlocked(gs) then
        return nil, nil, nil, "当前存档已开启全乳牙自动解锁模式，无法返还乳牙点数。"
    end

    return world, gs, statics:GetSurvivalGameInstance(world), nil
end

--- 房主执行普通乳牙（个人强化）返还。
-- @param viewport  UGameViewportClient
-- @param statics   USurvivalGameplayStatics CDO
-- @param mode      "self"=仅房主本人；"all"=房主及全队在线玩家；"player"=指定在线队友
-- @param targetKey mode=="player" 时的目标队友唯一键（pid:... 或 addr:...）
-- @return ok, message, stats
function MilkMolars.refundPersonal(viewport, statics, mode, targetKey)
    local world, gs, instance, errMsg = validateHostContext(viewport, statics)
    if errMsg then
        return false, errMsg
    end

    local tables = address(instance) and instance.GlobalTableData or nil
    local upgradeTable = address(tables) and tables.PlayerUpgradesTable or nil
    if not address(upgradeTable) then
        return false, "乳牙升级数据表尚未就绪，未修改进度。"
    end

    local hostEntry, allEntries, teammates = collectOnlinePlayers(world, gs, statics)
    local targets = {}
    if mode == "all" then
        targets = allEntries
    end
    if mode == "self" and hostEntry then
        targets = { hostEntry }
    end
    if mode == "player" then
        local wanted = tostring(targetKey or "")
        for _, mate in ipairs(teammates) do
            if mate.key == wanted then
                targets = { mate }
                break
            end
        end
        if #targets == 0 then
            return false, "所选在线队友已离线或不存在，未修改乳牙进度。"
        end
    end

    if #targets == 0 then
        return false, "当前角色乳牙组件尚未就绪，请稍后再试。"
    end

    local ngPlusLevel = getNewGamePlusLevel(world, statics)
    local protectedSet, hasExplicitProtected = collectProtectedUpgradeNames(ngPlusLevel, instance)
    local ngPlusFallbackPerkProtect = (ngPlusLevel > 0) and (not hasExplicitProtected)

    local totalPlayers = #targets
    local refundedPlayers = 0
    local totalRefundedPoints = 0
    local totalResetUpgrades = 0
    local totalTrimmedPerks = 0
    local failedDetails = {}

    for _, target in ipairs(targets) do
        local ok, pts, resetCnt, trimmedCnt, detail = refundSinglePlayer(
            target.ps, target.component, upgradeTable, protectedSet, ngPlusFallbackPerkProtect
        )
        if not ok then
            failedDetails[#failedDetails + 1] = target.name .. ": " .. (detail or "未知异常")
        end
        if ok and (pts > 0 or resetCnt > 0) then
            refundedPlayers = refundedPlayers + 1
            totalRefundedPoints = totalRefundedPoints + pts
            totalResetUpgrades = totalResetUpgrades + resetCnt
            totalTrimmedPerks = totalTrimmedPerks + trimmedCnt
        end
    end

    local stats = {
        totalPlayers = totalPlayers,
        refundedPlayers = refundedPlayers,
        totalRefundedPoints = totalRefundedPoints,
        totalResetUpgrades = totalResetUpgrades,
        totalTrimmedPerks = totalTrimmedPerks,
        newGamePlusLevel = ngPlusLevel,
        failedCount = #failedDetails,
        failedDetails = failedDetails,
    }

    if #failedDetails > 0 then
        return false, string.format(
            "普通乳牙返还部分中止：已返还 %d 名玩家共 %d 颗，%d 名玩家异常（详见 UE4SS.log）。",
            refundedPlayers, totalRefundedPoints, #failedDetails
        ), stats
    end

    local perkNote = (totalTrimmedPerks > 0)
        and string.format("，已自动卸下 %d 个超额已装备突变", totalTrimmedPerks)
        or ""
    local ngNote = (ngPlusLevel > 0) and "（已保留 NG+ 免重置项与历史周目增益）" or ""

    if mode == "all" then
        if refundedPlayers == 0 then
            return true, string.format("全队 %d 名在线玩家暂无已加点的普通乳牙，无需返还。", totalPlayers), stats
        end
        return true, string.format(
            "已为全队 %d/%d 名在线玩家返还共 %d 颗已加点普通乳牙%s%s（随存档保存）。",
            refundedPlayers, totalPlayers, totalRefundedPoints, perkNote, ngNote
        ), stats
    end

    if mode == "player" then
        local targetName = targets[1].name
        if refundedPlayers == 0 then
            return true, string.format("队友「%s」暂无已加点的普通乳牙，无需返还。", targetName), stats
        end
        local remNow = readIntResult(targets[1].component, "GetRemainingUpgradePoints")
        return true, string.format(
            "已为队友「%s」返还全部 %d 颗已加点普通乳牙（当前可用 %d 颗%s）%s。",
            targetName, totalRefundedPoints, remNow, perkNote, ngNote
        ), stats
    end

    if refundedPlayers == 0 then
        return true, "你暂无已加点的普通乳牙，无需返还。", stats
    end
    local myRem = readIntResult(targets[1].component, "GetRemainingUpgradePoints")
    return true, string.format(
        "已返还你的全部 %d 颗已加点普通乳牙（当前可用 %d 颗%s）%s，随存档保存。",
        totalRefundedPoints, myRem, perkNote, ngNote
    ), stats
end

--- 房主执行全队共享高级乳牙（UPartyComponent.ItemStackUpgrades）返还。
function MilkMolars.refundPartyMega(viewport, statics)
    local _, gs, _, errMsg = validateHostContext(viewport, statics)
    if errMsg then
        return false, errMsg
    end

    local party = nil
    pcall(function() party = gs.PartyComponent end)
    if not address(party) then
        return false, "全队进度组件尚未就绪，未修改高级乳牙进度。"
    end

    local totalParty, beforeSpent, beforeRem, beforeCount = readPartyMegaSummary(party)
    if beforeSpent <= 0 and beforeCount == 0 then
        return true, "全队暂无已加点的高级乳牙，无需返还。", {
            refundedPoints = 0,
            remainingPoints = beforeRem,
            resetEntries = 0,
        }
    end

    local okWrite, writeErr = pcall(function()
        party.ItemStackUpgrades = {}
    end)
    if not okWrite then
        return false, "写入 ItemStackUpgrades 失败: " .. tostring(writeErr)
    end

    local afterTotal, afterSpent, afterRem, afterCount = readPartyMegaSummary(party)
    if afterCount ~= 0 or afterSpent ~= 0 then
        return false, string.format(
            "高级乳牙返还结果校验不匹配 (数组=%d, 剩余消耗=%d)。",
            afterCount, afterSpent
        )
    end

    pcall(function() party:OnRep_ItemStackUpgrades() end)
    pcall(function() if type(gs.ForceNetUpdate) == "function" then gs:ForceNetUpdate() end end)

    local refunded = math.max(0, beforeSpent - afterSpent)
    if refunded == 0 and afterRem > beforeRem then
        refunded = afterRem - beforeRem
    end

    return true, string.format(
        "已返还全队全部 %d 颗已加点高级乳牙（当前可用高级乳牙：%d/%d 颗，已堆叠物品不受影响，随存档保存）。",
        refunded, afterRem, afterTotal
    ), {
        refundedPoints = refunded,
        remainingPoints = afterRem,
        totalPoints = afterTotal,
        resetEntries = beforeCount,
    }
end

return MilkMolars
