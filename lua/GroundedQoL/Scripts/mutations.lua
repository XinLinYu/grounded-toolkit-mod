--[[
    文件：lua/GroundedQoL/Scripts/mutations.lua
    职责：突变一键解锁并满阶（纯 Lua 房主权威版，见 ADR-0007）。
    设计原则：
      1. 严格遵循房主权威：仅在 GameThread 且 HasAuthority()==true 时写入，客机零写入；
      2. 遍历目标玩家的 PerkComponent.Perks，对照 PerksTable 原版阶数调用原生 UnlockPerkTier，
         自然保留已装备突变、套装、槽位与原版生存模式（100% 保留 Steam 成就）；
      3. 支持「解锁我的突变并满阶」（仅房主本人）与「解锁全队突变并满阶」（房主及当前在线队友），
         修改由引擎原生同步给客机并随存档保存，无需客机安装 Mod 或 Steam/PlayFab 身份映射。
]]

local Mutations = {}

--- 兼容 UE4SS 4.x 中 UFunction / TArray<UObject*> 元素的 RemoteUnrealParam 与直接 UObject 两种形态。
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

local function readPerkTier(perks, name, hintIndex)
    local count = arrayCount(perks)
    if type(count) ~= "number" then return nil end
    if hintIndex and hintIndex >= 1 and hintIndex <= count then
        local entry = perks[hintIndex]
        if entry and entry.PerkName and entry.PerkName.Name and entry.PerkName.Name:ToString() == name then
            return entry.Tier
        end
    end
    for i = 1, count do
        local entry = perks[i]
        if entry and entry.PerkName and entry.PerkName.Name and entry.PerkName.Name:ToString() == name then
            return entry.Tier
        end
    end
    return nil
end

local function getValidPerkComponent(ps)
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

    local okComp, comp = pcall(function() return ps.PerkComponent end)
    if not okComp or not address(comp) then return nil end
    local okOwner, owner = pcall(function() return comp:GetOwner() end)
    if not okOwner or address(owner) ~= psAddr then return nil end
    return comp
end

--- 收集房主本人（unlockAllParty=false）或当前房间所有在线玩家（unlockAllParty=true）的 PerkComponent。
local function collectTargetComponents(world, gs, statics, unlockAllParty)
    local list = {}
    local seen = {}

    local function addPlayerState(rawPs)
        local ps = unwrapObject(rawPs)
        local psAddr = address(ps)
        if not psAddr or seen[psAddr] then return end
        local comp = getValidPerkComponent(ps)
        if not comp then return end
        seen[psAddr] = true
        list[#list + 1] = { ps = ps, component = comp }
    end

    -- 1. 始终先定位本机房主 PlayerState（避免 UEHelpers.GetPlayerController() 取到远端客机控制器）
    local hostPs = nil
    pcall(function() hostPs = statics:GetLocalSurvivalPlayerState(world) end)
    if not address(hostPs) then
        pcall(function()
            local hostPc = statics:GetLocalSurvivalPlayerController(world)
            if address(hostPc) then hostPs = hostPc.PlayerState end
        end)
    end
    addPlayerState(hostPs)

    if not unlockAllParty then
        return list
    end

    -- 2. 全队模式：遍历 GameState.PlayerArray 与 PartyComponent.PartyMembers 收集全部在线队友（按地址去重）
    pcall(function()
        local players = gs.PlayerArray
        local count = arrayCount(players)
        if type(count) == "number" then
            for i = 1, count do
                addPlayerState(players[i])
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
                    addPlayerState(pawn.PlayerState)
                end
            end
        end
    end)

    return list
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

--- 对单个玩家的 PerkComponent 将全部突变补至各自原版最高阶。
local function unlockSinglePlayer(component, perkTable)
    local perks = component.Perks
    local perkCount = arrayCount(perks)
    if type(perkCount) ~= "number" or perkCount == 0 then
        return false, 0, 0, "玩家突变列表尚未就绪"
    end

    local grants = {}
    local validTotal = 0
    for i = 1, perkCount do
        local entry = perks[i]
        local name = entry and entry.PerkName and entry.PerkName.Name and entry.PerkName.Name:ToString() or nil
        local curTier = entry and entry.Tier or nil
        if name and name ~= "" and type(curTier) == "number" and curTier % 1 == 0 then
            local okRow, row = pcall(function() return perkTable:FindRow(name) end)
            local tierCount = (okRow and row) and arrayCount(row.Tiers) or nil
            local maxTier = (type(tierCount) == "number" and tierCount > 0) and (tierCount - 1) or -1
            if maxTier >= 0 then
                validTotal = validTotal + 1
                if curTier < maxTier then
                    grants[#grants + 1] = { name = name, index = i, maxTier = maxTier }
                end
            end
        end
    end

    if validTotal == 0 then
        return false, 0, 0, "未能匹配到任何有效突变定义"
    end

    local updated = 0
    for _, grant in ipairs(grants) do
        local ok, afterTier = pcall(function()
            component:UnlockPerkTier({ DataTable = perkTable, RowName = FName(grant.name) }, grant.maxTier)
            return readPerkTier(component.Perks, grant.name, grant.index)
        end)
        if not ok or afterTier ~= grant.maxTier then
            local detail = ok
                and string.format("%s 原版升阶结果不匹配 (期望=%d, 实际=%s)", grant.name, grant.maxTier, tostring(afterTier))
                or (grant.name .. ": " .. tostring(afterTier))
            return false, updated, validTotal, detail
        end
        updated = updated + 1
    end

    return true, updated, validTotal, nil
end

--- 房主执行一键解锁并满阶（必须在 GameThread 调用）。
-- @param viewport       UGameViewportClient
-- @param statics        USurvivalGameplayStatics CDO
-- @param unlockAllParty false=仅房主本人；true=房主及当前在线全队
-- @return ok, message, stats
function Mutations.unlock(viewport, statics, unlockAllParty)
    if not address(viewport) or not address(statics) then
        return false, "当前尚未进入生存存档，无法解锁突变。"
    end

    local world = viewport:GetWorld()
    local gs = address(world) and world.GameState or nil
    if not address(world) or not address(gs) then
        return false, "当前尚未进入生存存档，无法解锁突变。"
    end

    if statics:IsLoadingSave(world) ~= false or statics:IsPlaygroundMode(world) ~= false then
        return false, "存档正在加载或处于游乐场模式，未修改突变进度。"
    end

    if gs:HasAuthority() ~= true then
        return false, "仅房主可执行突变一键解锁并满阶（请由房主点击“解锁全队突变并满阶”）。"
    end

    local instance = statics:GetSurvivalGameInstance(world)
    local tables = address(instance) and instance.GlobalTableData or nil
    local perkTable = address(tables) and tables.PerksTable or nil
    if not address(perkTable) then
        return false, "突变数据表尚未就绪，未修改进度。"
    end

    local targets = collectTargetComponents(world, gs, statics, unlockAllParty == true)
    if #targets == 0 then
        return false, "当前角色突变组件尚未就绪，请稍后再试。"
    end

    local totalPlayers = #targets
    local updatedPlayers = 0
    local totalUpdatedPerks = 0
    local sampleTotalPerks = 0
    local failedDetails = {}

    for idx, target in ipairs(targets) do
        local ok, updated, perkTotal, detail = unlockSinglePlayer(target.component, perkTable)
        if perkTotal > sampleTotalPerks then
            sampleTotalPerks = perkTotal
        end
        if updated > 0 then
            updatedPlayers = updatedPlayers + 1
            totalUpdatedPerks = totalUpdatedPerks + updated
        end
        if not ok then
            local label = safePlayerLabel(target.ps, idx)
            failedDetails[#failedDetails + 1] = label .. ": " .. (detail or "未知异常")
        end
    end

    local stats = {
        totalPlayers = totalPlayers,
        updatedPlayers = updatedPlayers,
        totalUpdatedPerks = totalUpdatedPerks,
        totalPerks = sampleTotalPerks,
        failedCount = #failedDetails,
        failedDetails = failedDetails,
    }

    if #failedDetails > 0 then
        local msg = string.format(
            "突变升阶部分中止：已更新 %d 名玩家共 %d 项，%d 名玩家异常（详见 UE4SS.log）。",
            updatedPlayers, totalUpdatedPerks, #failedDetails
        )
        return false, msg, stats
    end

    if unlockAllParty then
        if totalUpdatedPerks == 0 then
            return true, string.format(
                "全队 %d 名在线玩家的全部 %d 项突变均已是最高阶，无需更新。",
                totalPlayers, sampleTotalPerks
            ), stats
        end
        return true, string.format(
            "已为全队 %d 名在线玩家解锁全部 %d 项突变并满阶（本次为 %d 名玩家共更新 %d 项，随存档保存）。",
            totalPlayers, sampleTotalPerks, updatedPlayers, totalUpdatedPerks
        ), stats
    end

    if totalUpdatedPerks == 0 then
        return true, string.format("你的全部 %d 项突变已是最高阶，无需更新。", sampleTotalPerks), stats
    end
    return true, string.format(
        "已解锁你的全部 %d 项突变并满阶（本次更新 %d 项，随存档保存）。",
        sampleTotalPerks, totalUpdatedPerks
    ), stats
end

return Mutations
