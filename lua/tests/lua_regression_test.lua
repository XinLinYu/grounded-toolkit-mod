--[[
    文件：lua/tests/lua_regression_test.lua
    职责：GroundedQoL Lua 逻辑层全业务场景离线自动化回归测试套件。
    运行方式：
      "C:\Program Files (x86)\Lua\5.3.6\bin\lua.exe" lua\tests\lua_regression_test.lua
    验证范围（直接加载真实未改动的 main.lua 与 json.lua，在全真模拟 UE4SS 运行时中驱动调度器）：
      - L1: 默认配置与 Steam 成就保护不变量（绝不调用 SwapToCustom/SetGameMode/UpdateCustomSettings）
      - L2: 死亡背包保留独立生效（DeathBehavior=1），不影响独立关闭的死亡耐久惩罚
      - L3: 免除死亡装备耐久惩罚独立生效，且双开关关闭后精准还原不同难度的原版基准值
      - L4: 多人联机客机权限隔离（客机不能改写死亡规则，也不能触发一键找回背包）
      - L5: 一键找回我的背包（唤醒远距 LOD、排除建筑战利品袋与空包与销毁中背包、不动队友包、清除物理速度、前方扇形错开落地并同步联机坐标）
      - L6: 一键找回全队背包（在线队友送回本人脚边、K2_TeleportTo 失败自动降级 K2_SetActorLocation、离线玩家背包归房主代收）
      - L7: 本人无背包但存在队友背包时的友好中文引导提示
      - L8: 退出存档切换世界时清空基准值缓存，进入新难度存档正确读取新基准值
      - L9: 原有核心功能无回归（物品堆叠保护单件装备、伤害倍率、严禁全图扫表或篡改 CDO/GEN_VARIABLE 掉落模板）
      - L10: 游玩期性能不变量（ADR-0004：30 秒内 0 次周期全图 LOD/LootComponent 扫表、0 次重复 FindFirstOf、0 次无效写盘）
      - L11: SpawnLoot 瞬时 Pre/Post 还原（仅肩扛搬运物封顶 12 根且执行后立刻还原，普通掉落物与 CDO/GEN_VARIABLE 始终保持原版 1 倍，连续 10 次无复利）
      - L12: 打开菜单 5 秒冷却静默软刷新（refresh_catalog_soft）与 M 地图 1.8 秒刷新节流
      - L13: 采集入包倍率精确生效（橡果爆出物、联机队友拾取、虫尸直入背包均精确 1 次倍率；自然直拾开关独立控制 ISM 植被与地图预摆物）
      - L14: 四重防刷拦截回归（玩家丢弃、快捷丢弃、投掷、拆建返还、整堆、不可堆叠装备与储物箱拿取一律严格 1 倍）
      - L15: 多人联机客机 M 地图本地多源扫描（乳牙全队共享 + 全图植被 + 客机可见采集点/生物/散落物/科学点/宝箱，主客机独立追踪互不共享）
      - L16: 原版热区防闪退与真实自然资源过滤（直传纯 Lua 表禁传 DataTableArrayToNetCrc；武器/护甲/料理不再误标 surveyable）
      - L17: 联机客机静态图鉴目录补全（BestiaryTable/HarvestNodesTable 含蜜蜂/幼虫/黑工蚁/矿点，预勾选后进入同步范围自动匹配变体亮标）
      - L18: 免费制作修复回归（freeCraftEnabled 真正令 bRecipesRequireIngredients=false 并支持无损还原且 0 成就风险）
      - L19: 全路径入包倍率扩展回归（NotifySwapped 直拾/砍伐区分、无交互直拾、自动装备、多件堆、超堆叠溢出与 OnDeath->SpawnLoot 嵌套防复利）
      - L20: 一键建成未完工蓝图真实实现（ABuilding:SetUnderConstruction 状态 4->1 + 临时自动建成还原 + 客机拦截）
      - L21: 批量 actions.json 队列消费不丢失 + ULootBagLODActor:GetOwnerPlayerGuid 兜底找回
      - L22: 全量 RegisterHook 路径对照实机 SDK（Maine.hpp）严格校核 + 控制器工作台制作与长按交互防刷验证
      - L23: 同株多条肩扛搬运物总上限封顶 12 根（3+2 @ 4x -> 总计 12 而非 20）及精准还原
      - L24: actions.json 读写交错竞态回归（Lua 读 A 期间写端并发发布 A+B，验证原子认领 0 丢单且 0 重复执行）
      - L25: 建筑/储物箱交互、烤肉架与晾干架上下文防刷回归
      - L26: TryPickupItem 全四分支（AddItem / ServerEquipItem / ClientOnItemAdded / 客机主手兜底）回归
      - L27: 首次采集 Pre-Hook 同步走倍率、满包拒绝回滚与同对象防重回归
      - L28: 击杀昆虫掉落（BlueprintDropItems 单回调、投掷精准行名、昆虫 DroppedByActor 放行与易腐昆虫生肉补发）
      - L29: ADR-0006 纯 GameThread 调度静态源码红线与运行时启动引导校验（零 LoopAsync / 零运行期 ExecuteInGameThread）
      - L30: UE4SS 4.x TSoftObjectPtrUserdata 解析修复（BestiaryTable 与未加载 ULootBagLODActor 零 Userdata 指针泄漏）
      - L31: pollConfig() 历史损坏 trackedIds 自动清洗防回归（保留正常追踪项、过滤 Userdata 指针项）
      - L32: 反作弊与植被地址缓存有界 TTL + 512 上限淘汰校验（不误拦复用地址、不破坏近距防刷）
      - L33: scaleHaulingLootPre / restoreHaulingLootPost 关闭搬运开关时的纯 Lua 零 UObject 早退校验
      - L34: 蓝图 CDO 跨 5 次读档/退回主菜单零复利（根治 17.16x Bug）与全部 7 个字段无损还原校验
      - L35: 暂停菜单在线切换难度（中等 ↔ 简易 ↔ 哇哦）自动还原旧 CDO 并按新难度原版基准相对缩放
      - L36: 联机客机房主权威收口（严禁覆写本地伤害/秒建/死亡 CDO，仅同步免费制作与解锁配方并离图还原）
      - L37: UE4SS 热重载（Ctrl+R）同进程会话快照保护（CDO 游戏模式 + GlobalItemData 堆叠双免疫）与重启作废重采
      - L38–L44: 本人突变解锁、当前存档绑定、共享奖励拦截、客机请求、GetAllQuests 普通表与独立反馈回归
]]

-- ============================================================
-- 1. 路径准备与真实 json.lua 加载
-- ============================================================
local scriptPath = debug.getinfo(1, "S").source:gsub("^@", ""):gsub("/", "\\")
local repoRoot = scriptPath:match("^(.*)\\lua\\tests\\[^\\]+$") or "."
local scriptsDir = repoRoot .. "\\lua\\GroundedQoL\\Scripts"
local modDataDir = repoRoot .. "\\lua\\GroundedQoL\\data"
local mainLuaPath = scriptsDir .. "\\main.lua"

package.path = scriptsDir .. "\\?.lua;" .. package.path
local json = require("json")

--- 轻量断言辅助，失败时输出中文用例名与原因并终止测试进程（返回非零码）。
local passedCount = 0
local function assertEq(actual, expected, msg)
    if actual ~= expected then
        error(string.format("[断言失败] %s | 期望=%s, 实际=%s", msg, tostring(expected), tostring(actual)), 2)
    end
end

local function assertNear(actual, expected, eps, msg)
    if math.abs((actual or 0) - expected) > (eps or 0.001) then
        error(string.format("[断言失败] %s | 期望=%.4f (±%.4f), 实际=%.4f", msg, expected, eps or 0.001, actual or 0), 2)
    end
end

local function assertTrue(cond, msg)
    if not cond then
        error("[断言失败] " .. tostring(msg), 2)
    end
end

local function assertContains(haystack, needle, msg)
    if type(haystack) ~= "string" or not haystack:find(needle, 1, true) then
        error(string.format("[断言失败] %s | 未在 '%s' 中找到 '%s'", msg, tostring(haystack), tostring(needle)), 2)
    end
end

--- 原子写入测试用 IPC 文件（config.json / actions.json）。
local function writeJsonFile(path, tbl)
    os.execute('mkdir "' .. modDataDir .. '" >nul 2>&1')
    local f = assert(io.open(path, "wb"))
    f:write(json.encode(tbl))
    f:close()
end

--- 读取并解码 Lua 端生成的 status.json。
local function readJsonFile(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local s = f:read("*a")
    f:close()
    return json.decode(s)
end

-- ============================================================
-- 2. UE4SS 模拟运行时构建（虚拟时钟 + UObject 工厂 + 成就安全探针）
-- ============================================================
local nextAddr = 0x10000000
local function allocAddr()
    nextAddr = nextAddr + 0x1000
    return nextAddr
end

--- 构造 FName 模拟对象，支持 :ToString()。
local function makeFName(s)
    return {
        _str = tostring(s or "None"),
        ToString = function(self) return self._str end,
    }
end

--- 构造模拟 UObject 基底（IsValid / GetAddress / GetFullName / GetClass）。
local function makeUObject(className, fullName, extra)
    local obj = extra or {}
    obj._addr = obj._addr or allocAddr()
    obj._valid = (obj._valid ~= false)
    obj._className = className
    obj._fullName = fullName or (className .. "_Instance")
    function obj:IsValid() return self._valid end
    function obj:GetAddress() return self._addr end
    function obj:GetFullName() return self._fullName end
    function obj:GetClass()
        local clsName = self._className
        return {
            IsValid = function() return true end,
            GetFName = function() return makeFName(clsName) end,
        }
    end
    return obj
end

--- 构造真实 UE4SS v4.0.0 风格的 FWeakObjectPtr（不暴露 IsValid，必须通过 :Get() 解包）。
local function makeWeakPtr(obj)
    return {
        Get = function() return obj end,
    }
end

--- 构造模拟 UE4SS v4.0.0 TSoftObjectPtrUserdata（tostring 返回指针地址，直接访问 .AssetPathName 会抛错，
--- 仅提供 :GetObjectID():GetAssetPathName():ToString() 与 :GetWeakPtr()）。
local function makeSoftObjectPtrUserdata(assetPath, hexAddr)
    local fakePtrStr = "TSoftObjectPtrUserdata: " .. tostring(hexAddr or "000001D82641E4D8")
    local oid = setmetatable({
        GetAssetPathName = function()
            return makeFName(assetPath or "None")
        end,
    }, {
        __tostring = function() return "FSoftObjectPathUserdata: " .. tostring(hexAddr or "000001D82641E4D8") end,
    })
    return setmetatable({
        GetObjectID = function() return oid end,
        GetWeakPtr = function() return makeWeakPtr(nil) end,
    }, {
        __tostring = function() return fakePtrStr end,
        __index = function(_, key)
            if key == "AssetPathName" then
                error("Tried accessing non-existent property AssetPathName on TSoftObjectPtrUserdata")
            end
            return nil
        end,
    })
end

--- 构造模拟玩家角色及其 PlayerState（含 GUID、名称、位置、朝向与完整模拟背包组件）。
local function makePlayer(opts)
    local ps = makeUObject("SurvivalPlayerState", "PS_" .. opts.name, {
        PlayerGuid = opts.guid,
        Score = opts.score or 0.0,
        _netUpdates = 0,
        ForceNetUpdate = function(self) self._netUpdates = self._netUpdates + 1 end,
        GetPlayerGuid = function(self) return self.PlayerGuid end,
        GetPlayerName = function(self) return makeFName(opts.name) end,
        _surveyedHandles = {},
        _surveyVisible = false,
        ServerSetSurveyedResource = function(self, handle)
            if type(handle) == "table" and handle._isDangerousNetCrcUserdata then
                error("模拟 UE4SS 闪退：禁止将 DataTableArrayToNetCrc 返回的临时 UScriptStruct userdata 传给 ServerSetSurveyedResource！")
            end
            table.insert(self._surveyedHandles, handle)
        end,
        SetResourceSurveyVisible = function(self, vis)
            self._surveyVisible = (vis == true)
        end,
    })
    local pawn = nil
    local inv = makeUObject("InventoryComponent", "Inv_" .. opts.name, {
        Items = {},
        MaxSize = 30,
        GetOuter = function() return pawn end,
        GetOwner = function() return pawn end,
        GetEmptySlots = function(self)
            return math.max(0, (self.MaxSize or 30) - #self.Items)
        end,
    })
    local eq = makeUObject("EquipmentComponent", "Eq_" .. opts.name, {
        _weapon = nil,
        _offhand = nil,
        GetOuter = function() return pawn end,
        GetOwner = function() return pawn end,
        GetWeapon = function(self) return self._weapon end,
        GetItemInSlot = function(self, slot)
            if slot == 1 then return self._weapon end
            if slot == 2 then return self._offhand end
            return nil
        end,
    })
    local capsuleHalfH = opts.capsuleHalfH or 88.0
    local groundZ = opts.groundZ or (opts.z - capsuleHalfH)
    local cap = (opts.noCapsule == true) and nil or makeUObject("CapsuleComponent", "Cap_" .. opts.name, {
        _halfH = capsuleHalfH,
        GetScaledCapsuleHalfHeight = function(self) return self._halfH end,
    })
    local cm = (opts.noMovement == true) and nil or makeUObject("CharacterMovementComponent", "Move_" .. opts.name, {
        MovementMode = opts.movementMode or 1,
        _onGround = (opts.onGround ~= false),
        _falling = (opts.isFalling == true),
        _swimming = (opts.isSwimming == true),
        _flying = (opts.isFlying == true),
        CurrentFloor = (opts.noCurrentFloor == true) and nil or {
            bBlockingHit = (opts.floorBlocking ~= false),
            bWalkableFloor = (opts.floorWalkable ~= false),
            HitResult = {
                ImpactPoint = { X = opts.x, Y = opts.y, Z = groundZ },
                Location = { X = opts.x, Y = opts.y, Z = groundZ },
                bBlockingHit = true,
                bStartPenetrating = false,
            },
        },
        IsMovingOnGround = function(self)
            if self._falling or self._swimming or self._flying then return false end
            return self._onGround == true and (self.MovementMode == 1 or self.MovementMode == 2)
        end,
        IsFalling = function(self) return self._falling == true or self.MovementMode == 3 end,
        IsSwimming = function(self) return self._swimming == true or self.MovementMode == 4 end,
        IsFlying = function(self) return self._flying == true or self.MovementMode == 5 end,
    })
    pawn = makeUObject("SurvivalPlayerCharacter", "Char_" .. opts.name, {
        PlayerGuid = opts.guid,
        PlayerState = ps,
        _loc = { X = opts.x, Y = opts.y, Z = opts.z },
        _fwd = { X = opts.fx or 1, Y = opts.fy or 0, Z = 0 },
        _groundZ = groundZ,
        CapsuleComponent = cap,
        CharacterMovement = cm,
        IsA = function(_, clsOrPath)
            if clsOrPath == "/Script/Maine.SurvivalPlayerCharacter" then return true end
            if type(clsOrPath) == "table" and clsOrPath._classPath == "/Script/Maine.SurvivalPlayerCharacter" then return true end
            return false
        end,
        K2_GetActorLocation = function(self) return { X = self._loc.X, Y = self._loc.Y, Z = self._loc.Z } end,
        GetActorForwardVector = function(self) return { X = self._fwd.X, Y = self._fwd.Y, Z = self._fwd.Z } end,
        InventoryComponent = inv,
        EquipmentComponent = eq,
    })
    return pawn, ps
end

--- 构造模拟 ALootBag（含类型、空包状态、物理速度重置记录、瞬移结果/自定义偏移与联机同步计数）。
local function makeLootBag(opts)
    local invItems = {}
    for i = 1, (opts.itemCount or 0) do
        invItems[i] = makeUObject("Item", "Item_" .. i, { StackSize = 5 })
    end
    local inv = makeUObject("InventoryComponent", "BagInv_" .. opts.id, {
        Items = invItems,
        IsInventoryEmpty = function(self) return #self.Items == 0 end,
    })
    local root = makeUObject("PrimitiveComponent", "BagRoot_" .. opts.id, {
        linVel = { X = opts.vx or 0, Y = opts.vy or 0, Z = opts.vz or 0 },
        angVel = { X = opts.avx or 0, Y = opts.avy or 0, Z = opts.avz or 0 },
        SetPhysicsLinearVelocity = function(self, v)
            self.linVel = { X = v.X, Y = v.Y, Z = v.Z }
        end,
        SetPhysicsAngularVelocityInDegrees = function(self, v)
            self.angVel = { X = v.X, Y = v.Y, Z = v.Z }
        end,
    })
    local bag = makeUObject("LootBag", opts.fullName or ("BP_Backpack_C_" .. opts.id), {
        _id = opts.id,
        _loc = { X = opts.x or 0, Y = opts.y or 0, Z = opts.z or 0 },
        _rot = opts.rot and { Pitch = opts.rot.Pitch or 0, Yaw = opts.rot.Yaw or 0, Roll = opts.rot.Roll or 0 }
            or { Pitch = 0, Yaw = 0, Roll = 0 },
        _destroying = opts.destroying == true,
        _rejectTeleportTo = opts.rejectTeleportTo == true,
        _rejectTeleportPred = opts.rejectTeleportPred,
        _onTeleportTo = opts.onTeleportTo,
        _movedCount = 0,
        _usedFallbackSetLoc = false,
        _resyncCount = 0,
        _flushDormancyCount = 0,
        _forceNetUpdateCount = 0,
        LootBagType = opts.bagType, -- 1=PlayerBackpack, 0=Undefined(BuildingLootBag)
        OwnerPlayerGuid = opts.ownerGuid or { A = 0, B = 0, C = 0, D = 0 },
        OwnerName = makeFName(opts.ownerName or ""),
        InventoryComponent = inv,
        RootComponent = root,
        IsActorBeingDestroyed = function(self) return self._destroying end,
        K2_GetActorLocation = function(self) return { X = self._loc.X, Y = self._loc.Y, Z = self._loc.Z } end,
        K2_GetActorRotation = function(self) return { Pitch = self._rot.Pitch, Yaw = self._rot.Yaw, Roll = self._rot.Roll } end,
        K2_TeleportTo = function(self, dest, rot)
            if self._onTeleportTo then
                return self._onTeleportTo(self, dest, rot)
            end
            if self._rejectTeleportTo then return false end
            if self._rejectTeleportPred and self._rejectTeleportPred(dest, rot) then return false end
            self._loc = { X = dest.X, Y = dest.Y, Z = dest.Z }
            if rot then
                self._rot = { Pitch = rot.Pitch or 0, Yaw = rot.Yaw or 0, Roll = rot.Roll or 0 }
            end
            self._movedCount = self._movedCount + 1
            return true
        end,
        K2_SetActorLocation = function(self, dest, _sweep, _hit, _teleport)
            self._usedFallbackSetLoc = true
            self._loc = { X = dest.X, Y = dest.Y, Z = dest.Z }
            self._movedCount = self._movedCount + 1
            return true
        end,
        ResyncReplicationTransform = function(self)
            self._resyncCount = self._resyncCount + 1
            -- 模拟真实引擎行为：ALootBag::ResyncReplicationTransform 会用旧 ReplicatedMovement.Location 覆写世界坐标
            self._loc = { X = 0.0, Y = 0.0, Z = 0.0 }
        end,
        FlushNetDormancy = function(self)
            self._flushDormancyCount = self._flushDormancyCount + 1
        end,
        ForceNetUpdate = function(self)
            self._forceNetUpdateCount = self._forceNetUpdateCount + 1
        end,
    })
    return bag
end

--- 构造模拟未流式加载的远距 ULootBagLODActor（支持模拟蓝图类名、UProxyLootBagActor 归属与 ProxyInventory 判空）。
local function makeUnloadedLootBagLod(bag, lodOpts)
    lodOpts = lodOpts or {}
    local actorClsName = lodOpts.actorClassName or "BP_Backpack_C"
    local proxyInv = makeUObject("ProxyInventoryComponent", "ProxyInv_" .. bag._id, {
        Items = bag.InventoryComponent.Items,
        IsInventoryEmpty = function(self) return #self.Items == 0 end,
    })
    local invLodComp = makeUObject("InventoryLODComponent", "InvLod_" .. bag._id, {
        ProxyComponent = proxyInv,
    })
    local proxyActor = makeUObject("ProxyLootBagActor", "Proxy_" .. bag._id, {
        OwnerPlayerGuid = lodOpts.proxyGuid or bag.OwnerPlayerGuid,
        OwnerName = makeFName(lodOpts.proxyOwnerName ~= nil and lodOpts.proxyOwnerName or bag.OwnerName:ToString()),
    })
    local lod = makeUObject("LootBagLODActor", "LOD_" .. bag._id, {
        FullActor = nil,
        ProxyActor = proxyActor,
        LODComponents = { invLodComp },
        _convertCalled = 0,
        GetActorLocation = function() return bag:K2_GetActorLocation() end,
        GetActorClassHard = function()
            return {
                IsValid = function() return true end,
                GetFName = function() return makeFName(actorClsName) end,
            }
        end,
        GetActorClassSoft = function() return "/Game/Blueprints/" .. actorClsName end,
        IsFullActorType = function(_, cls)
            return cls ~= nil and actorClsName == "BP_Backpack_C"
        end,
        ConvertToFullActorBlocking = function(self)
            self._convertCalled = self._convertCalled + 1
            self.FullActor = bag
        end,
        K2_GetFullActor = function(self) return self.FullActor end,
    })
    return lod
end

--- 构造模拟游戏世界状态，内置成就安全探针（若调用任何会切自定义模式的接口立即累加计数）。
local world = {
    inWorld = true,
    isHost = true,
    customModeCalls = 0,
    gs = nil,
    pc = nil,
    hostPawn = nil,
    teammates = {},
    loadedBags = {},
    lods = {},
    lootComponents = {},
    globalItemData = nil,
}

local function buildWorld(opts)
    opts = opts or {}
    world.inWorld = true
    world.isHost = (opts.isHost ~= false)
    world.customModeCalls = 0

    local gms = opts.gms or makeUObject("SurvivalGameModeSettings", "ActiveGameModeSettings", {
        GameDifficulty = opts.difficulty or 1,
        PlayerDamageMultiplier = opts.basePlayerDmg or 1.0,
        EnemyDamageMultiplier = opts.baseEnemyDmg or 1.0,
        bAutoCompleteBuildings = false,
        bRecipesRequireIngredients = true,
        bUnlockAllRecipes = false,
        DeathBehavior = opts.baseDeathBehavior or 0,
        ItemDurabilityPenaltyOnDeathPercentage = opts.baseDurabilityPenalty or 0.10,
    })

    local modeMgr = makeUObject("SurvivalModeManagerComponent", "ModeMgr", {
        CurrentGameMode = 1, -- EGameMode::Normal（原版生存模式，Steam 成就开启）
        GameModeSettings = gms,
        SwapToCustom = function() world.customModeCalls = world.customModeCalls + 1 end,
        SetGameMode = function() world.customModeCalls = world.customModeCalls + 1 end,
        UpdateCustomSettings = function() world.customModeCalls = world.customModeCalls + 1 end,
    })

    local hostPawn, hostPs = makePlayer({
        name = "HostAlice",
        guid = { A = 1, B = 2, C = 3, D = 4 },
        x = 1000, y = 2000, z = 300,
        fx = 1, fy = 0,
    })
    local mateBPawn, mateBPs = makePlayer({
        name = "TeammateBob",
        guid = { A = 5, B = 6, C = 7, D = 8 },
        x = 9000, y = 9000, z = 500,
        fx = 0, fy = 1,
    })

    world.hostPawn = hostPawn
    world.hostPs = hostPs
    world.mateBPs = mateBPs
    world.teammates = { hostPawn, mateBPawn }
    world.pc = makeUObject("SurvivalPlayerController", "PC_Host", {
        Pawn = hostPawn,
        PlayerState = hostPs,
    })

    world.lods = {}
    world.loadedBags = {}
    world.lootComponents = {}
    world.harvestNodes = {}
    world.creatures = {}
    world.spawnedItems = {}
    world.scienceOrbs = {}
    world.worldIsms = {}
    world.buildings = {}

    world.gs = makeUObject("SurvivalGameState", "GS_World_" .. tostring(opts.worldTag or "A"), {
        HasAuthority = function() return world.isHost end,
        PlayerArray = { hostPs, mateBPs },
        SurvivalModeManagerComponent = modeMgr,
        PartyComponent = makeUObject("PartyComponent", "PartyComp", {
            PartyMembers = world.teammates,
        }),
        LODActorManagerComponent = makeUObject("LODActorManagerComponent", "LodMgr", {
            LODActors = world.lods,
        }),
        TrackedCollectibles = {},
        ResourceSurveyComponent = makeUObject("ResourceSurveyComponent", "SurveyComp", {
            _activateCalls = 0,
            _surveyableHandles = {},
            ActivateAllSurveyors = function(self) self._activateCalls = self._activateCalls + 1 end,
            GetSurveyableItems = function(self) return self._surveyableHandles end,
        }),
    })

    -- 构造用于回归校验原有核心功能的 GlobalItemData 与 LootComponent（支持复用持久化单例以模拟热重载）
    if opts.globalItemData then
        world.globalItemData = opts.globalItemData
    else
        local stackEntries = {
            { tag = "Item.Stack.Resource", val = opts.baseResourceStack or 10 },
            { tag = "Item.Stack.Equipment", val = 1 }, -- 单件装备基础堆叠=1，必须受保护不被放大
        }
        world.globalItemData = makeUObject("GlobalItemData", "GlobalItemData", {
            ItemStackBonusPerTier = opts.baseStackBonus or 5,
            MaxDropStackSize = opts.baseMaxDropStack or 10,
            _entries = stackEntries,
            StackSizes = {
                ForEach = function(_, cb)
                    for _, e in ipairs(stackEntries) do
                        cb(
                            { get = function() return { TagName = makeFName(e.tag) } end },
                            { get = function() return e.val end, set = function(_, v) e.val = v end }
                        )
                    end
                end,
            },
        })
    end

    return gms, modeMgr, hostPawn, mateBPawn
end

-- ============================================================
-- 3. 注入模拟 UE4SS 全局 API 并加载真实 main.lua
-- ============================================================
local mockClock = 10.0
os.clock = function() return mockClock end

-- 屏蔽 DLL 加载，防止 lua.exe 尝试挂接 DX12 图形钩子
package.loadlib = function() return function() return 0 end end

local capturedLoopCallback = nil
local capturedLoopDelayMs = nil
local capturedHooks = {}
local inGameThreadDepth = 0
local hooksRegisteredOutsideGameThread = 0
local perfCounters = {
    findFirst = {},
    findAll = {},
    fileWrites = {},
    gameThreadBootstraps = 0,
    loopInGameThreadRegs = 0,
    configPolls = 0,
    playerControllerQueries = 0,
}

local origIoOpen = io.open
io.open = function(path, mode)
    if type(path) == "string" then
        local base = path:match("([^\\]+)$") or path
        if type(mode) == "string" and mode:find("w") then
            perfCounters.fileWrites[base] = (perfCounters.fileWrites[base] or 0) + 1
        elseif (mode == nil or (type(mode) == "string" and mode:find("r"))) and base == "config.json" then
            perfCounters.configPolls = perfCounters.configPolls + 1
        end
    end
    return origIoOpen(path, mode)
end

local gameInstanceMock = makeUObject("SurvivalGameInstance", "GI", {
    GlobalTableData = nil,
    WidgetManager = nil,
    FoliageMappings = nil,
})

local mockKismetSystemLibrary = makeUObject("KismetSystemLibrary", "/Script/Engine.Default__KismetSystemLibrary", {
    LineTraceSingle = function(_, worldCtx, startPos, endPos, _channel, _complex, _ignore, _drawType, outHit)
        if world.traceHandler then
            return world.traceHandler(worldCtx, startPos, endPos, outHit)
        end
        local isDownward = (endPos.Z < startPos.Z - 5.0)
            and (math.abs(endPos.X - startPos.X) < 1.0)
            and (math.abs(endPos.Y - startPos.Y) < 1.0)
        if not isDownward then
            if world.wallCheck and world.wallCheck(startPos, endPos) then
                outHit.ImpactPoint = { X = (startPos.X + endPos.X) * 0.5, Y = (startPos.Y + endPos.Y) * 0.5, Z = startPos.Z }
                outHit.Location = outHit.ImpactPoint
                outHit.PenetrationDepth = 0.0
                outHit.Time = 0.5
                outHit.Distance = math.sqrt((endPos.X - startPos.X)^2 + (endPos.Y - startPos.Y)^2) * 0.5
                outHit.bBlockingHit = true
                outHit.bStartPenetrating = false
                return true
            end
            return false
        end
        local floorZ = nil
        if world.floorAt then
            floorZ = world.floorAt(startPos.X, startPos.Y, worldCtx)
        elseif worldCtx and worldCtx._groundZ then
            floorZ = worldCtx._groundZ
        end
        if type(floorZ) == "number" and floorZ <= startPos.Z and floorZ >= endPos.Z then
            local totalZ = math.max(1.0, startPos.Z - endPos.Z)
            local distZ = math.max(0.0, startPos.Z - floorZ)
            outHit.ImpactPoint = { X = startPos.X, Y = startPos.Y, Z = floorZ }
            outHit.Location = outHit.ImpactPoint
            outHit.PenetrationDepth = 0.0
            outHit.Distance = distZ
            outHit.Time = distZ / totalZ
            outHit.bBlockingHit = true
            outHit.bStartPenetrating = false
            return true
        end
        return false
    end,
})

package.loaded["UEHelpers"] = {
    GetGameInstance = function() return gameInstanceMock end,
    GetGameViewportClient = function() return world.mutationViewport end,
    GetKismetSystemLibrary = function() return mockKismetSystemLibrary end,
    GetPlayerController = function()
        perfCounters.playerControllerQueries = perfCounters.playerControllerQueries + 1
        return world.inWorld and world.pc or nil
    end,
}

_G.FName = makeFName
_G.RegisterHook = function(funcPath, preFn, postFn)
    if inGameThreadDepth <= 0 then
        hooksRegisteredOutsideGameThread = hooksRegisteredOutsideGameThread + 1
    end
    capturedHooks[funcPath] = { pre = preFn, post = postFn }
end
-- ADR-0006 禁令：严禁任何后台异步线程 API（避免 UE4SS 4.x 跨线程篡改 m_hook_lua 栈闪退）
_G.LoopAsync = function()
    error("ADR-0006 违例：禁止调用 LoopAsync！")
end
_G.ExecuteAsync = function()
    error("ADR-0006 违例：禁止调用 ExecuteAsync！")
end
_G.ExecuteWithDelay = function()
    error("ADR-0006 违例：禁止调用 ExecuteWithDelay！")
end
_G.LoopInGameThreadWithDelay = function(delayMs, fn)
    assertTrue(inGameThreadDepth > 0, "LoopInGameThreadWithDelay 必须在 GameThread 启动引导内注册")
    perfCounters.loopInGameThreadRegs = perfCounters.loopInGameThreadRegs + 1
    capturedLoopDelayMs = delayMs
    capturedLoopCallback = fn
    return 1001
end
_G.ExecuteInGameThread = function(fn)
    perfCounters.gameThreadBootstraps = perfCounters.gameThreadBootstraps + 1
    inGameThreadDepth = inGameThreadDepth + 1
    local ok, err = pcall(fn)
    inGameThreadDepth = inGameThreadDepth - 1
    if not ok then error(err, 0) end
end

local mockNaturalRows = {
    FoodMint = true,
    Clay = true,
    AcornShell = true,
    BeeFuzz = true,
}

local mockUClassCache = {}
local function getMockUClass(path)
    if not mockUClassCache[path] then
        mockUClassCache[path] = makeUObject("Class", path, { _classPath = path })
    end
    return mockUClassCache[path]
end

_G.StaticFindObject = function(path)
    if path == "/Script/Engine.Default__KismetSystemLibrary" then
        return mockKismetSystemLibrary
    end
    if path == "/Script/OEIText.Default__OEITextLibrary" then
        return makeUObject("OEITextLibrary", path, {
            GetLocStringText = function(_, loc)
                if type(loc) == "table" and loc.zh then
                    return makeFName(loc.zh)
                end
                return makeFName("")
            end,
        })
    end
    if path == "/Script/Maine.Default__SurvivalGameplayStatics" then
        return makeUObject("SurvivalGameplayStatics", path, {
            GetSurvivalGameInstance = function() return gameInstanceMock end,
            GetLocalSurvivalPlayerController = function() return world.mutationLocalPC end,
            GetLocalSurvivalPlayerState = function() return world.mutationLocalPC.PlayerState end,
            IsLoadingSave = function() return world.mutationLoading == true end,
            IsPlaygroundMode = function() return false end,
            GetPlayerCharacterFromPlayerGuid = function(_, _gs, guid)
                for _, ch in ipairs(world.teammates) do
                    local g = ch.PlayerGuid
                    if g and guid and g.A == guid.A and g.B == guid.B and g.C == guid.C and g.D == guid.D then
                        return ch
                    end
                end
                return nil
            end,
            IsNaturalResource = function(_, handle)
                local rn = handle and handle.RowName and handle.RowName:ToString() or ""
                return mockNaturalRows[rn] == true
            end,
            DataTableArrayToNetCrc = function(_, arr)
                return { { _isDangerousNetCrcUserdata = true, _src = arr } }
            end,
        })
    end
    if path == "/Script/Maine.Building"
        or path == "/Script/Maine.LootBag"
        or path == "/Script/Maine.SpawnedItem"
        or path == "/Script/Maine.SurvivalPlayerCharacter"
        or path == "/Script/Maine.SurvivalCreature"
        or path == "/Script/Maine.SurvivalCharacter" then
        return getMockUClass(path)
    end
    return nil
end

_G.FindFirstOf = function(cls)
    perfCounters.findFirst[cls] = (perfCounters.findFirst[cls] or 0) + 1
    if cls == "GlobalItemData" then return world.globalItemData end
    if cls == "GlobalTableData" then return gameInstanceMock.GlobalTableData end
    if not world.inWorld then return nil end
    if cls == "SurvivalGameState" then return world.gs end
    if cls == "SurvivalPlayerCharacter" then return world.hostPawn end
    return nil
end

_G.FindAllOf = function(cls)
    perfCounters.findAll[cls] = (perfCounters.findAll[cls] or 0) + 1
    if not world.inWorld then return {} end
    if cls == "SurvivalPlayerCharacter" then return world.teammates end
    if cls == "LootBag" then return world.loadedBags end
    if cls == "LootComponent" then return world.lootComponents end
    if cls == "HarvestNode" then return world.harvestNodes or {} end
    if cls == "SurvivalCreature" then return world.creatures or {} end
    if cls == "SpawnedItem" then return world.spawnedItems or {} end
    if cls == "ScienceCollectable" then return world.scienceOrbs or {} end
    if cls == "InstancedStaticMeshComponent" then return world.worldIsms or {} end
    if cls == "Building" then return world.buildings or {} end
    if cls == "SurvivalGameModeSettings" then
        return { world.gs.SurvivalModeManagerComponent.GameModeSettings }
    end
    return {}
end

-- 清理残留测试文件后，直接执行真实 main.lua
os.remove(modDataDir .. "\\config.json")
os.remove(modDataDir .. "\\actions.json")
os.remove(modDataDir .. "\\status.json")
os.remove(modDataDir .. "\\catalog.json")
os.remove(modDataDir .. "\\map_live.json")
os.remove(modDataDir .. "\\session.json")
os.remove(modDataDir .. "\\runtime_baselines.json")

-- 抑制 main.lua 控制台冗余输出（仅记录必要诊断）
local origPrint = print
local logs = {}
_G.print = function(s) table.insert(logs, tostring(s)) end

assert(loadfile(mainLuaPath))()
assertEq(perfCounters.gameThreadBootstraps, 1, "ADR-0006：main.lua 启动期必须且仅调用 1 次 ExecuteInGameThread 进行主线程引导")
assertEq(perfCounters.loopInGameThreadRegs, 1, "ADR-0006：main.lua 必须注册唯一 1 个 LoopInGameThreadWithDelay 调度器")
assertEq(capturedLoopDelayMs, 100, "LoopInGameThreadWithDelay 间隔应为 100ms")
assertEq(hooksRegisteredOutsideGameThread, 0, "ADR-0006：全部 RegisterHook 必须在 GameThread 引导内安装（顶层注册必须为 0）")
assertTrue(type(capturedLoopCallback) == "function", "main.lua 必须注册唯一纯 GameThread 定时回调")

--- 推进虚拟时钟并执行一次真实 onScheduledGameThreadCheck()（在 GameThread 上运行）。
local function stepTick(dt)
    mockClock = mockClock + (dt or 1.0)
    inGameThreadDepth = inGameThreadDepth + 1
    local ok, err = pcall(capturedLoopCallback)
    inGameThreadDepth = inGameThreadDepth - 1
    if not ok then error(err, 0) end
end

local actionSeq = 0
local function sendAction(actionType, payload)
    actionSeq = actionSeq + 1
    writeJsonFile(modDataDir .. "\\actions.json", { seq = actionSeq, type = actionType, payload = payload or "" })
end

-- ============================================================
-- 4. 执行 L1 ~ L9 全场景业务回归用例
-- ============================================================
local function runCase(name, fn)
    local ok, err = pcall(fn)
    if not ok then
        origPrint("[FAIL] " .. name .. "\n  " .. tostring(err))
        os.exit(1)
    end
    passedCount = passedCount + 1
    origPrint("[PASS] " .. name)
end

local gms, modeMgr, hostPawn, mateBPawn = buildWorld({ baseDeathBehavior = 0, baseDurabilityPenalty = 0.10 })

runCase("L1: 默认配置下保持原版死亡规则且 100% 不触碰自定义模式（保 Steam 成就）", function()
    writeJsonFile(modDataDir .. "\\config.json", {
        stackEnabled = true, stackMultiplier = 10,
        damageEnabled = true, playerDamageMultiplier = 1.5, enemyDamageMultiplier = 1.0,
        harvestEnabled = true, harvestMultiplier = 3,
        harvestAffectHauling = true, harvestAffectPickup = true,
        instantBuildEnabled = false, freeCraftEnabled = false, unlockAllRecipes = false,
        keepInventoryOnDeath = false, noDeathDurabilityPenalty = false,
    })
    stepTick(1.0)
    stepTick(3.0) -- 完成首次 2.5s 进图初始化扫描

    assertEq(gms.DeathBehavior, 0, "默认关闭死亡保留时 DeathBehavior 应保持原版 0")
    assertNear(gms.ItemDurabilityPenaltyOnDeathPercentage, 0.10, 0.0001, "默认关闭耐久保护时应保持原版 0.10")
    assertEq(modeMgr.CurrentGameMode, 1, "存档模式必须保持原版 Normal(1)")
    assertEq(world.customModeCalls, 0, "严禁调用 SwapToCustom/SetGameMode/UpdateCustomSettings")

    local st = readJsonFile(modDataDir .. "\\status.json")
    assertTrue(st ~= nil and st.inWorld == true and st.isHost == true, "status.json 应正确上报房主进图状态")
    assertEq(st.liveKeepInventoryOnDeath, false, "status.json 应上报 liveKeepInventoryOnDeath=false")
    assertEq(st.liveNoDeathDurabilityPenalty, false, "status.json 应上报 liveNoDeathDurabilityPenalty=false")
end)

runCase("L2: 开启死亡背包保留后独立生效（不连带修改耐久惩罚、不切自定义模式）", function()
    writeJsonFile(modDataDir .. "\\config.json", {
        keepInventoryOnDeath = true,
        noDeathDurabilityPenalty = false,
    })
    stepTick(1.0)

    assertEq(gms.DeathBehavior, 1, "开启后 DeathBehavior 必须为 KeepItemsOnDeath(1)")
    assertNear(gms.ItemDurabilityPenaltyOnDeathPercentage, 0.10, 0.0001, "未勾选耐久子开关时应保持原版 0.10")
    assertEq(world.customModeCalls, 0, "开启死亡保留绝不能触发自定义模式切换")

    local st = readJsonFile(modDataDir .. "\\status.json")
    assertEq(st.liveKeepInventoryOnDeath, true, "status.json 应实时反映 liveKeepInventoryOnDeath=true")
    assertEq(st.liveNoDeathDurabilityPenalty, false, "status.json 应实时反映 liveNoDeathDurabilityPenalty=false")
end)

runCase("L3: 独立开启免除死亡耐久惩罚及双开关关闭后的无损原版基准还原", function()
    writeJsonFile(modDataDir .. "\\config.json", {
        keepInventoryOnDeath = true,
        noDeathDurabilityPenalty = true,
    })
    stepTick(1.0)
    assertNear(gms.ItemDurabilityPenaltyOnDeathPercentage, 0.0, 0.0001, "勾选耐久子开关后应设为 0.0")
    local stOn = readJsonFile(modDataDir .. "\\status.json")
    assertEq(stOn.liveNoDeathDurabilityPenalty, true, "status.json 应上报 liveNoDeathDurabilityPenalty=true")

    -- 关闭双开关，验证精准还原为进入存档时的原版基准值
    writeJsonFile(modDataDir .. "\\config.json", {
        keepInventoryOnDeath = false,
        noDeathDurabilityPenalty = false,
    })
    stepTick(1.0)
    assertEq(gms.DeathBehavior, 0, "关闭死亡保留应精确还原为 0")
    assertNear(gms.ItemDurabilityPenaltyOnDeathPercentage, 0.10, 0.0001, "关闭耐久保护应精确还原为 0.10")
    assertEq(world.customModeCalls, 0, "还原过程同样不得触碰自定义模式")
end)

runCase("L4: 多人联机客机权限隔离（无法篡改死亡规则或执行找回背包）", function()
    world.isHost = false
    local remoteBag = makeLootBag({
        id = "ClientCheckBag", bagType = 1, itemCount = 3,
        ownerGuid = hostPawn.PlayerGuid, ownerName = "HostAlice",
        x = -5000, y = -5000, z = 0,
    })
    world.loadedBags = { remoteBag }

    writeJsonFile(modDataDir .. "\\config.json", {
        keepInventoryOnDeath = true,
        noDeathDurabilityPenalty = true,
    })
    sendAction("recover_my_backpacks")
    stepTick(1.0)

    assertEq(gms.DeathBehavior, 0, "客机不得修改 DeathBehavior")
    assertNear(gms.ItemDurabilityPenaltyOnDeathPercentage, 0.10, 0.0001, "客机不得修改死亡耐久惩罚")
    assertEq(remoteBag._movedCount, 0, "客机不得移动任何掉落背包")
    local st = readJsonFile(modDataDir .. "\\status.json")
    assertEq(st.isHost, false, "status.json 应正确上报 isHost=false")
    assertContains(st.lastMessage, "仅房主", "客机误触发找回时应提示仅房主可操作")

    -- 恢复房主身份供后续用例测试
    world.isHost = true
    writeJsonFile(modDataDir .. "\\config.json", {
        keepInventoryOnDeath = false,
        noDeathDurabilityPenalty = false,
    })
    stepTick(1.0)
end)

-- 构造全边界背包场景供 L5 与 L6 使用
local bagHostLoaded = makeLootBag({
    id = "HostLoaded", bagType = 1, itemCount = 4,
    ownerGuid = { A = 1, B = 2, C = 3, D = 4 }, ownerName = "HostAlice",
    x = -50000, y = 30000, z = -200,
    vx = 120, vy = -240, vz = -900, avx = 50, avy = 60, avz = 70,
})
local bagHostRemote = makeLootBag({
    id = "HostRemoteLOD", bagType = 1, itemCount = 2,
    ownerGuid = { A = 1, B = 2, C = 3, D = 4 }, ownerName = "HostAlice",
    x = 80000, y = -40000, z = 100,
})
local lodHostRemote = makeUnloadedLootBagLod(bagHostRemote, { actorClassName = "BP_Backpack_C" })

-- 复现真实闪退现场：68 个未加载的实验室 Ominent 宝箱 + 1 个未加载建筑战利品袋 + 1 个未加载空背包 + 1 个未加载队友远距背包
local ominentChestLods = {}
for idx = 1, 68 do
    local chestBag = makeLootBag({
        id = "OminentChest_" .. idx, bagType = 0, itemCount = 5,
        ownerGuid = { A = 0, B = 0, C = 0, D = 0 }, ownerName = "",
        x = -30000 + idx * 100, y = 40000, z = -500,
    })
    ominentChestLods[idx] = makeUnloadedLootBagLod(chestBag, { actorClassName = "BP_Ominent_Chest_C" })
end
local unloadedBuildingLod = makeUnloadedLootBagLod(makeLootBag({
    id = "UnloadedBuildingBag", bagType = 0, itemCount = 8,
    ownerGuid = { A = 1, B = 2, C = 3, D = 4 }, ownerName = "HostAlice",
}), { actorClassName = "BP_BuildingLootBag_C" })
local unloadedEmptyHostLod = makeUnloadedLootBagLod(makeLootBag({
    id = "UnloadedEmptyHostBag", bagType = 1, itemCount = 0,
    ownerGuid = { A = 1, B = 2, C = 3, D = 4 }, ownerName = "HostAlice",
}), { actorClassName = "BP_Backpack_C" })
local unloadedMateBLod = makeUnloadedLootBagLod(makeLootBag({
    id = "UnloadedMateBBag", bagType = 1, itemCount = 3,
    ownerGuid = { A = 5, B = 6, C = 7, D = 8 }, ownerName = "TeammateBob",
}), { actorClassName = "BP_Backpack_C" })

local bagHostEmpty = makeLootBag({
    id = "HostEmpty", bagType = 1, itemCount = 0,
    ownerGuid = { A = 1, B = 2, C = 3, D = 4 }, ownerName = "HostAlice",
    x = 4000, y = 4000, z = 0,
})
local bagBuilding = makeLootBag({
    id = "BuildingLoot", bagType = 0, itemCount = 10, -- 建筑战利品袋（Undefined=0）
    ownerGuid = { A = 1, B = 2, C = 3, D = 4 }, ownerName = "HostAlice",
    x = 5000, y = 5000, z = 0,
})
local bagMateB = makeLootBag({
    id = "MateBBag", bagType = 1, itemCount = 5,
    ownerGuid = { A = 5, B = 6, C = 7, D = 8 }, ownerName = "TeammateBob",
    x = -20000, y = -20000, z = 0,
    rejectTeleportTo = true, -- 模拟狭小洞穴 K2_TeleportTo 被拒，验证自动降级 K2_SetActorLocation
})
local bagOfflineC = makeLootBag({
    id = "OfflineCBag", bagType = 1, itemCount = 3,
    ownerGuid = { A = 9, B = 9, C = 9, D = 9 }, ownerName = "OfflineCharlie",
    x = 30000, y = 30000, z = 0,
})
local bagDestroying = makeLootBag({
    id = "DestroyingBag", bagType = 1, itemCount = 2,
    ownerGuid = { A = 1, B = 2, C = 3, D = 4 }, ownerName = "HostAlice",
    x = 6000, y = 6000, z = 0, destroying = true,
})

runCase("L5a: 68 个未加载 Ominent 宝箱场景下点找回（0 掉落背包时必须 0 次 LOD 唤醒，防闪退）", function()
    world.lods = {}
    for _, cl in ipairs(ominentChestLods) do table.insert(world.lods, cl) end
    table.insert(world.lods, unloadedBuildingLod)
    table.insert(world.lods, unloadedEmptyHostLod)
    world.gs.LODActorManagerComponent.LODActors = world.lods
    world.loadedBags = { bagBuilding }

    sendAction("recover_my_backpacks")
    stepTick(1.0)

    local totalWoke = 0
    for _, cl in ipairs(ominentChestLods) do totalWoke = totalWoke + cl._convertCalled end
    assertEq(totalWoke, 0, "严禁唤醒任何未加载 Ominent 实验室宝箱（防止子关卡空指针闪退）")
    assertEq(unloadedBuildingLod._convertCalled, 0, "严禁唤醒未加载建筑战利品袋")
    assertEq(unloadedEmptyHostLod._convertCalled, 0, "未加载空背包应在 ProxyInventory 层跳过，不触发唤醒")
end)

runCase("L5: 一键找回我的背包（仅唤醒房主远距包、绝不唤醒 68 宝箱/队友包、清速度、扇形错开落地并联机同步）", function()
    world.lods = { lodHostRemote, unloadedBuildingLod, unloadedEmptyHostLod, unloadedMateBLod }
    for _, cl in ipairs(ominentChestLods) do table.insert(world.lods, cl) end
    world.gs.LODActorManagerComponent.LODActors = world.lods
    world.loadedBags = { bagHostLoaded, bagHostEmpty, bagBuilding, bagMateB, bagOfflineC, bagDestroying }

    sendAction("recover_my_backpacks")
    stepTick(1.0)

    -- 1. 仅房主远距非空背包被唤醒，68 宝箱/建筑袋/空包/队友远距包均 0 唤醒
    assertEq(lodHostRemote._convertCalled, 1, "房主远距非空 ULootBagLODActor 必须调用 ConvertToFullActorBlocking 唤醒")
    assertEq(unloadedMateBLod._convertCalled, 0, "找回我的背包时不得唤醒队友的远距背包")
    local chestWoke = 0
    for _, cl in ipairs(ominentChestLods) do chestWoke = chestWoke + cl._convertCalled end
    assertEq(chestWoke, 0, "68 个未加载 Ominent 宝箱唤醒次数必须严格为 0")

    -- 2. 只有房主自己的 2 个非空玩家背包被移动
    assertEq(bagHostLoaded._movedCount, 1, "房主已加载非空背包应移动 1 次")
    assertEq(bagHostRemote._movedCount, 1, "房主远距唤醒后的非空背包应移动 1 次")
    assertEq(bagHostEmpty._movedCount, 0, "空背包必须被跳过")
    assertEq(bagBuilding._movedCount, 0, "建筑战利品袋(LootBagType=0)严禁被找回")
    assertEq(bagMateB._movedCount, 0, "找回我的背包时不得移动在线队友背包")
    assertEq(bagOfflineC._movedCount, 0, "找回我的背包时不得移动离线玩家背包")
    assertEq(bagDestroying._movedCount, 0, "正在销毁的背包必须被跳过")

    -- 3. 物理速度清零 + UE4 标准服务端复制同步（严禁调用 ResyncReplicationTransform）
    assertEq(bagHostLoaded.RootComponent.linVel.Z, 0, "瞬移前必须清空线性物理速度防止落地弹飞")
    assertEq(bagHostLoaded.RootComponent.angVel.X, 0, "瞬移前必须清空角速度")
    assertEq(bagHostLoaded._resyncCount, 0, "严禁调用客户端回拉接口 ResyncReplicationTransform（否则覆写坐标并触发回箱）")
    assertEq(bagHostRemote._resyncCount, 0, "远距唤醒背包同样严禁调用 ResyncReplicationTransform")
    assertEq(bagHostLoaded._flushDormancyCount, 1, "移动后必须调用 FlushNetDormancy 唤醒网络休眠")
    assertEq(bagHostLoaded._forceNetUpdateCount, 1, "移动后必须调用 ForceNetUpdate 触发权威坐标广播")
    assertEq(bagHostRemote._flushDormancyCount, 1, "远距背包移动后必须调用 FlushNetDormancy")
    assertEq(bagHostRemote._forceNetUpdateCount, 1, "远距背包移动后必须调用 ForceNetUpdate")

    -- 4. 校验前方扇形错开坐标（房主在 (1000, 2000, 300) 面向 +X，真实脚底地面 Z=212，2 个包应在 X=1095, Z=212+15=227, Y 错开 55 UE 单位）
    assertNear(bagHostLoaded._loc.X, 1095.0, 0.1, "背包 1 X 坐标应在房主正前方 95 UE 单位（游戏内约 0.95 cm）")
    assertNear(bagHostRemote._loc.X, 1095.0, 0.1, "背包 2 X 坐标应在房主正前方 95 UE 单位（游戏内约 0.95 cm）")
    assertNear(bagHostLoaded._loc.Z, 227.0, 0.1, "背包 1 Z 坐标应贴合真实地面高度 212 + 15 = 227 UE 单位")
    assertNear(bagHostRemote._loc.Z, 227.0, 0.1, "背包 2 Z 坐标应贴合真实地面高度 212 + 15 = 227 UE 单位")
    assertNear(math.abs(bagHostLoaded._loc.Y - bagHostRemote._loc.Y), 55.0, 0.1, "多背包左右间距应为 55 UE 单位避免碰撞重叠")

    local st = readJsonFile(modDataDir .. "\\status.json")
    assertContains(st.lastMessage, "2 个掉落背包", "顶部状态栏应明确回报找回 2 个背包")
end)

runCase("L6: 一键找回全队背包（禁用无碰撞硬放、受拒队友包如实报部分成功、离线包送至房主脚边、排除 68 宝箱与建筑袋）", function()
    -- 仅保留已加载的 bagMateB（模拟狭小洞穴全部安全传送被拒），验证绝不降级 bSweep=false 硬塞，且部分成功计数精确
    world.lods = { lodHostRemote, unloadedBuildingLod, unloadedEmptyHostLod }
    for _, cl in ipairs(ominentChestLods) do table.insert(world.lods, cl) end
    world.gs.LODActorManagerComponent.LODActors = world.lods

    sendAction("recover_all_backpacks")
    stepTick(1.0)

    local chestWoke = 0
    for _, cl in ipairs(ominentChestLods) do chestWoke = chestWoke + cl._convertCalled end
    assertEq(chestWoke, 0, "全队找回时 68 个未加载 Ominent 宝箱唤醒次数也必须严格为 0")

    -- TeammateBob 的背包因 K2_TeleportTo 全拒：严禁调用 K2_SetActorLocation 硬塞，必须停留在原位 (-20000, -20000, 0)
    assertEq(bagMateB._movedCount, 0, "全部安全传送被拒时不得计为已移动")
    assertEq(bagMateB._usedFallbackSetLoc, false, "彻底禁用 bSweep=false 的 K2_SetActorLocation 无碰撞硬放")
    assertEq(bagMateB._resyncCount, 0, "队友背包严禁调用 ResyncReplicationTransform")
    assertEq(bagMateB._flushDormancyCount, 0, "未发生移动的背包不应触发网络刷新")
    assertNear(bagMateB._loc.X, -20000.0, 0.1, "移动被拒的队友背包应留在原位 X")
    assertNear(bagMateB._loc.Y, -20000.0, 0.1, "移动被拒的队友背包应留在原位 Y")

    -- OfflineCharlie 的背包应送至房主正前方（与房主 2 个包一起排成 3 包扇形，间距 55 UE 单位无重叠）
    assertEq(bagOfflineC._movedCount, 1, "离线玩家 Charlie 的背包应送至房主脚边代收")
    assertNear(bagOfflineC._loc.X, 1095.0, 0.1, "离线玩家背包应落在房主正前方 95 UE 单位")
    assertNear(bagOfflineC._loc.Z, 227.0, 0.1, "离线玩家背包 Z 高度应贴合房主真实地面 212 + 15 = 227")
    assertTrue(
        math.abs(bagOfflineC._loc.Y - bagHostLoaded._loc.Y) >= 54.9 and
        math.abs(bagOfflineC._loc.Y - bagHostRemote._loc.Y) >= 54.9,
        "离线玩家背包与房主背包在扇形阵列中不得重叠"
    )

    -- 建筑战利品袋与空包依旧丝毫不动
    assertEq(bagBuilding._movedCount, 0, "全队找回同样严禁触碰建筑战利品袋")
    assertEq(bagHostEmpty._movedCount, 0, "全队找回同样跳过空背包")

    local st = readJsonFile(modDataDir .. "\\status.json")
    assertContains(st.lastMessage, "已找回全队 3 个掉落背包", "应按实际送达准确回报 3 个成功（绝不把失败的队友包算进去）")
    assertContains(st.lastMessage, "其中 1 个离线玩家背包已送至房主脚边", "离线玩家背包实际送达房主后应计入代收提示")
    assertContains(st.lastMessage, "另有 1 个", "应如实回报另有 1 个未能移动")
end)

runCase("L6b: 单背包贴墙阻挡时按「正前方 -> 较近/侧前方 -> 脚边」回退安全地面，无阻挡时精准落于正前方 95 UE", function()
    local bagClear = makeLootBag({
        id = "HostClearSingle", bagType = 1, itemCount = 3,
        ownerGuid = { A = 1, B = 2, C = 3, D = 4 }, ownerName = "HostAlice",
        x = -12000, y = 8000, z = -300,
    })
    world.lods = {}
    world.gs.LODActorManagerComponent.LODActors = world.lods
    world.loadedBags = { bagClear }
    sendAction("recover_my_backpacks")
    stepTick(1.0)
    assertNear(bagClear._loc.X, 1095.0, 0.1, "单背包无阻挡应落在玩家正前方 95 UE 单位")
    assertNear(bagClear._loc.Y, 2000.0, 0.1, "单背包无阻挡应居中于玩家正前方")
    assertNear(bagClear._loc.Z, 227.0, 0.1, "单背包无阻挡 Z 应贴合真实地面 212 + 15 = 227")
    assertEq(bagClear._resyncCount, 0, "单背包找回严禁调用 ResyncReplicationTransform")

    -- 模拟前方与侧前方均被墙体紧贴阻挡（X > 1020 全拒），必须回退到玩家真实脚底地面 (1000, 2000, 227)
    local bagWallBlocked = makeLootBag({
        id = "HostWallBlocked", bagType = 1, itemCount = 3,
        ownerGuid = { A = 1, B = 2, C = 3, D = 4 }, ownerName = "HostAlice",
        x = -15000, y = 9000, z = -300,
        rejectTeleportPred = function(dest) return dest.X > 1020.0 end,
    })
    world.loadedBags = { bagWallBlocked }
    sendAction("recover_my_backpacks")
    stepTick(1.0)
    assertEq(bagWallBlocked._usedFallbackSetLoc, false, "贴墙回退严禁使用无碰撞硬放")
    assertNear(bagWallBlocked._loc.X, 1000.0, 0.1, "前方受阻且较近/侧前方均被拒时 X 应回退到玩家脚边")
    assertNear(bagWallBlocked._loc.Y, 2000.0, 0.1, "前方受阻时 Y 应回退到玩家脚边")
    assertNear(bagWallBlocked._loc.Z, 227.0, 0.1, "贴墙回退 Z 应为真实地面 212 + 15 = 227（而非胶囊中心 + 20）")
    assertEq(bagWallBlocked._resyncCount, 0, "贴墙回退同样严禁调用 ResyncReplicationTransform")
end)

runCase("L6c: 全部移动被引擎拒绝时「找回我的背包」与「找回全队背包」均零误报且零硬放", function()
    local bagBlockedSelf = makeLootBag({
        id = "BlockedSelf", bagType = 1, itemCount = 2,
        ownerGuid = { A = 1, B = 2, C = 3, D = 4 }, ownerName = "HostAlice",
        x = -8000, y = -9000, z = 50,
        rejectTeleportTo = true,
    })
    world.lods = {}
    world.gs.LODActorManagerComponent.LODActors = world.lods
    world.loadedBags = { bagBlockedSelf }

    sendAction("recover_my_backpacks")
    stepTick(1.0)
    assertEq(bagBlockedSelf._movedCount, 0, "找回我的背包被全拒时不应发生移动")
    assertEq(bagBlockedSelf._usedFallbackSetLoc, false, "找回我的背包严禁降级调用 K2_SetActorLocation")
    local stSelf = readJsonFile(modDataDir .. "\\status.json")
    assertContains(stSelf.lastMessage, "未能将 1 个掉落背包安全落到地面", "找回我的背包全拒时必须如实报失败")
    assertTrue(not stSelf.lastMessage:find("已找回") and not stSelf.lastMessage:find("已将你的"), "找回我的背包全拒时严禁误报成功")

    sendAction("recover_all_backpacks")
    stepTick(1.0)
    assertEq(bagBlockedSelf._movedCount, 0, "找回全队背包被全拒时同样不应发生移动")
    assertEq(bagBlockedSelf._usedFallbackSetLoc, false, "找回全队背包严禁降级调用 K2_SetActorLocation")
    local stAll = readJsonFile(modDataDir .. "\\status.json")
    assertContains(stAll.lastMessage, "未能将 1 个掉落背包安全落到地面", "找回全队背包全拒时必须如实报失败")
    assertTrue(not stAll.lastMessage:find("已找回") and not stAll.lastMessage:find("已将全队"), "找回全队背包全拒时严禁误报成功")
end)

runCase("L6d: 先确认人站稳（忽略非行走态过期 CurrentFloor、读不到时用真实胶囊探测、绝不用 -88 硬猜）", function()
    local savedCm = world.hostPawn.CharacterMovement
    local savedCap = world.hostPawn.CapsuleComponent

    local bagAir = makeLootBag({
        id = "AirTest", bagType = 1, itemCount = 2,
        ownerGuid = { A = 1, B = 2, C = 3, D = 4 }, ownerName = "HostAlice",
        x = -5000, y = -5000, z = 100,
    })
    world.lods = {}
    world.gs.LODActorManagerComponent.LODActors = world.lods
    world.loadedBags = { bagAir }

    -- 1. 跳跃/下落中（MovementMode=3, IsMovingOnGround=false）即便 CurrentFloor 残留上次行走时的旧命中，也必须拒绝
    savedCm.MovementMode = 3
    savedCm._onGround = false
    savedCm._falling = true
    sendAction("recover_my_backpacks")
    stepTick(1.0)
    assertEq(bagAir._movedCount, 0, "玩家下落中即使 CurrentFloor 残留旧命中也不得移动背包")
    local stFall = readJsonFile(modDataDir .. "\\status.json")
    assertContains(stFall.lastMessage, "未站稳实体地面", "应明确提示玩家未站稳实体地面")

    -- 2. 游泳中同样拒绝
    savedCm.MovementMode = 4
    savedCm._falling = false
    savedCm._swimming = true
    sendAction("recover_my_backpacks")
    stepTick(1.0)
    assertEq(bagAir._movedCount, 0, "玩家游泳中不得移动背包")

    -- 3. 恢复站地但 CurrentFloor 不可读且没有 CapsuleComponent -> 不得用固定 -88 猜脚底，必须拒绝
    savedCm.MovementMode = 1
    savedCm._swimming = false
    savedCm._onGround = true
    local origFloor = savedCm.CurrentFloor
    savedCm.CurrentFloor = nil
    world.hostPawn.CapsuleComponent = nil
    sendAction("recover_my_backpacks")
    stepTick(1.0)
    assertEq(bagAir._movedCount, 0, "读不到 CurrentFloor 且无真实胶囊高度时绝不用 -88 猜测脚底")

    -- 4. 恢复真实 CapsuleComponent（设实际半高 75 UE，脚底实测地面 Z=225），应通过真实胶囊 + 向下探测成功落于 Z=240
    world.hostPawn.CapsuleComponent = savedCap
    local origHalfH = savedCap._halfH
    local origGnd = world.hostPawn._groundZ
    savedCap._halfH = 75.0
    world.hostPawn._groundZ = 225.0
    sendAction("recover_my_backpacks")
    stepTick(1.0)
    assertEq(bagAir._movedCount, 1, "读不到 CurrentFloor 但具备真实胶囊高度与地面探测时应安全落位")
    assertNear(bagAir._loc.Z, 240.0, 0.1, "落点 Z 应基于真实胶囊向下探测命中的 225 + 15 = 240")

    -- 还原 hostPawn 夹具状态
    savedCap._halfH = origHalfH
    world.hostPawn._groundZ = origGnd
    savedCm.CurrentFloor = origFloor
end)

runCase("L6e: 悬崖边（前方无地/落差超 120 UE）与贴墙射线阻挡均自动跳过危险点并落于周边安全地面", function()
    local bagCliff = makeLootBag({
        id = "CliffBag", bagType = 1, itemCount = 3,
        ownerGuid = { A = 1, B = 2, C = 3, D = 4 }, ownerName = "HostAlice",
        x = -9000, y = 4000, z = 0,
    })
    world.lods = {}
    world.gs.LODActorManagerComponent.LODActors = world.lods
    world.loadedBags = { bagCliff }

    -- 模拟玩家面向 +X 站在悬崖边缘：X > 1050 处地面暴跌至 -500（落差 > 120 UE）
    world.floorAt = function(x, _y, _ctx)
        if x > 1050.0 then return -500.0 end
        return 212.0
    end
    sendAction("recover_my_backpacks")
    stepTick(1.0)
    assertEq(bagCliff._movedCount, 1, "悬崖边应跳过深渊前方并安全回退至有实体地面的周边点")
    assertTrue(bagCliff._loc.X <= 1050.0, "悬崖边背包绝不可落在 X>1050 的深渊上方")
    assertNear(bagCliff._loc.Z, 227.0, 0.1, "悬崖回退落点必须贴合安全地面 Z=212+15=227")

    -- 模拟玩家正前方 X=1040 处有一堵墙（水平射线撞墙），应绕开墙后区域
    local bagWallRay = makeLootBag({
        id = "WallRayBag", bagType = 1, itemCount = 3,
        ownerGuid = { A = 1, B = 2, C = 3, D = 4 }, ownerName = "HostAlice",
        x = -9500, y = 4500, z = 0,
    })
    world.loadedBags = { bagWallRay }
    world.floorAt = nil
    world.wallCheck = function(s, e)
        return (s.X <= 1040.0 and e.X >= 1040.0) or (e.X <= 1040.0 and s.X >= 1040.0)
    end
    sendAction("recover_my_backpacks")
    stepTick(1.0)
    assertEq(bagWallRay._movedCount, 1, "前方水平射线撞墙时应跳过墙后点并落在同侧安全地面")
    assertTrue(bagWallRay._loc.X < 1040.0, "贴墙召回的背包绝不可穿透到 X>=1040 墙后")

    world.wallCheck = nil
    world.floorAt = nil
end)

runCase("L6f: 多包贴墙回退绝不堆叠到同一点（各包分配独立非重叠安全槽位）", function()
    local b1 = makeLootBag({ id = "MultiWall1", bagType = 1, itemCount = 2, ownerGuid = { A = 1, B = 2, C = 3, D = 4 }, ownerName = "HostAlice", x = -1000, y = -1000, z = 0 })
    local b2 = makeLootBag({ id = "MultiWall2", bagType = 1, itemCount = 2, ownerGuid = { A = 1, B = 2, C = 3, D = 4 }, ownerName = "HostAlice", x = -1100, y = -1000, z = 0 })
    local b3 = makeLootBag({ id = "MultiWall3", bagType = 1, itemCount = 2, ownerGuid = { A = 1, B = 2, C = 3, D = 4 }, ownerName = "HostAlice", x = -1200, y = -1000, z = 0 })
    world.lods = {}
    world.gs.LODActorManagerComponent.LODActors = world.lods
    world.loadedBags = { b1, b2, b3 }

    -- 正前方 X >= 1040 全部被墙体封死，迫使 3 个包全部走脚边/侧向回退
    world.wallCheck = function(s, e)
        return (s.X <= 1040.0 and e.X >= 1040.0) or (e.X <= 1040.0 and s.X >= 1040.0)
    end
    sendAction("recover_my_backpacks")
    stepTick(1.0)

    assertEq(b1._movedCount, 1, "多包贴墙回退：包 1 应成功落位")
    assertEq(b2._movedCount, 1, "多包贴墙回退：包 2 应成功落位")
    assertEq(b3._movedCount, 1, "多包贴墙回退：包 3 应成功落位")
    local function xyDist(p, q)
        return math.sqrt((p.X - q.X) ^ 2 + (p.Y - q.Y) ^ 2)
    end
    assertTrue(xyDist(b1._loc, b2._loc) >= 35.0, "包 1 与包 2 绝不可回退到同一点")
    assertTrue(xyDist(b1._loc, b3._loc) >= 35.0, "包 1 与包 3 绝不可回退到同一点")
    assertTrue(xyDist(b2._loc, b3._loc) >= 35.0, "包 2 与包 3 绝不可回退到同一点")
    assertTrue(b1._loc.X < 1040.0 and b2._loc.X < 1040.0 and b3._loc.X < 1040.0, "全部 3 个包都必须留在墙体同侧")

    world.wallCheck = nil
end)

runCase("L6f2: 16 包平地召回与超距外滑反例均严格遵守 220 UE 水平硬上限（超距换点、无合格点如实失败并回滚）", function()
    local function xyDist(p, q)
        return math.sqrt((p.X - q.X) ^ 2 + (p.Y - q.Y) ^ 2)
    end

    -- 1) 平地 16 个自己的背包：第 11/15/16 号原始扇形点分别达 232.65/232.65/260 UE，必须换用 220 UE 内候选点
    local bags16 = {}
    for i = 1, 16 do
        bags16[i] = makeLootBag({
            id = "Flat16_" .. tostring(i), bagType = 1, itemCount = 2,
            ownerGuid = { A = 1, B = 2, C = 3, D = 4 }, ownerName = "HostAlice",
            x = -3000 - i * 20, y = -2000, z = 0,
        })
    end
    world.lods = {}
    world.gs.LODActorManagerComponent.LODActors = world.lods
    world.loadedBags = bags16

    sendAction("recover_my_backpacks")
    stepTick(1.0)

    local landed16 = {}
    for _, b in ipairs(bags16) do
        if b._movedCount > 0 then
            local d = xyDist(b._loc, world.hostPawn._loc)
            assertTrue(d <= 220.0, string.format("16 包召回中 %s 实际落点距玩家 %.2f UE，超出 220 UE 硬上限", b._id, d))
            table.insert(landed16, b)
        end
    end
    assertEq(#landed16, 16, "平地 16 包应通过切换 220 UE 内候选点全部安全送达")
    for i = 1, #landed16 do
        for j = i + 1, #landed16 do
            assertTrue(xyDist(landed16[i]._loc, landed16[j]._loc) >= 35.0, "16 包落点两两间距必须 >= 35 UE")
        end
    end

    -- 2) 引擎把落在 205 UE 候选点的背包向外微滑 20 UE 至 225 UE（漂移 <= 35 UE 但距玩家 > 220 UE），无其他地面时必须复核拒绝并回滚原位
    local origX, origY, origZ = -6100.0, 4200.0, 77.0
    local bags12 = {}
    for i = 1, 11 do
        bags12[i] = makeLootBag({
            id = "Pad12_" .. tostring(i), bagType = 1, itemCount = 1,
            ownerGuid = { A = 1, B = 2, C = 3, D = 4 }, ownerName = "HostAlice",
            x = -6000 - i * 10, y = 4000, z = 50,
        })
    end
    -- 第 12 号包主候选点为 (1205, 1945) 距玩家 212.25 UE；仅开放该点附近地面并模拟引擎外滑 +15 UE 至 (1220, 1945) = 226.77 UE > 220 UE
    local bagPushedPast220 = makeLootBag({
        id = "PushedPast220", bagType = 1, itemCount = 2,
        ownerGuid = { A = 1, B = 2, C = 3, D = 4 }, ownerName = "HostAlice",
        x = origX, y = origY, z = origZ,
        onTeleportTo = function(self, dest, _rot)
            if math.abs(dest.X - origX) < 1.0 and math.abs(dest.Y - origY) < 1.0 then
                self._loc = { X = origX, Y = origY, Z = origZ }
                return true
            end
            self._loc = { X = dest.X + 15.0, Y = dest.Y, Z = dest.Z }
            self._movedCount = self._movedCount + 1
            return true
        end,
    })
    bags12[12] = bagPushedPast220
    world.loadedBags = bags12
    world.floorAt = function(x, y, _ctx)
        if x >= 1200.0 and x <= 1230.0 and math.abs(y - 1945.0) <= 10.0 then return 212.0 end
        return nil
    end
    sendAction("recover_my_backpacks")
    stepTick(1.0)
    assertNear(bagPushedPast220._loc.X, origX, 0.1, "外滑超 220 UE 且无其他合格点时必须回滚确认回原位 X")
    assertNear(bagPushedPast220._loc.Y, origY, 0.1, "外滑超 220 UE 且无其他合格点时必须回滚确认回原位 Y")
    assertNear(bagPushedPast220._loc.Z, origZ, 0.1, "外滑超 220 UE 且无其他合格点时必须回滚确认回原位 Z")
    local stOver = readJsonFile(modDataDir .. "\\status.json")
    assertTrue(not stOver.lastMessage:find("已找回") and not stOver.lastMessage:find("已将你的"),
        "超 220 UE 被拒且全部失败时绝不可误报找回成功")
    world.floorAt = nil

    -- 3) 26 包超出 220 UE 内可用非重叠槽位数时：成功包均 <= 220 UE，其余如实失败并留在原位
    local bags26 = {}
    for i = 1, 26 do
        bags26[i] = makeLootBag({
            id = "Crowd26_" .. tostring(i), bagType = 1, itemCount = 1,
            ownerGuid = { A = 1, B = 2, C = 3, D = 4 }, ownerName = "HostAlice",
            x = -8000 - i * 15, y = -3000, z = 10,
        })
    end
    world.loadedBags = bags26
    sendAction("recover_my_backpacks")
    stepTick(1.0)
    local okCount, stayedCount = 0, 0
    for i, b in ipairs(bags26) do
        if b._movedCount > 0 then
            okCount = okCount + 1
            assertTrue(xyDist(b._loc, world.hostPawn._loc) <= 220.0, "26 包场景中所有计为成功的包都必须在 220 UE 内")
        end
        if b._movedCount == 0 then
            stayedCount = stayedCount + 1
            assertNear(b._loc.X, -8000 - i * 15, 0.1, "未分到 220 UE 内槽位的包必须留在原位")
        end
    end
    assertTrue(okCount > 0 and stayedCount > 0, "26 包场景应覆盖部分成功与超槽位如实失败")
    local st26 = readJsonFile(modDataDir .. "\\status.json")
    assertTrue(st26.lastMessage:find(string.format("已找回%d 个掉落背包", okCount), 1, true) ~= nil,
        "26 包部分成功状态提示必须与实际 220 UE 内送达数严格一致，实际: " .. tostring(st26.lastMessage))
    assertTrue(st26.lastMessage:find(string.format("另有 %d 个", stayedCount), 1, true) ~= nil,
        "26 包部分成功状态提示必须如实报告未能落位的剩余包数，实际: " .. tostring(st26.lastMessage))
end)

runCase("L6g: 引擎返回 true 但把包滑到玩家身后/隔墙/错层时，读回复核必须拦截并回滚确认原位", function()
    local origX, origY, origZ = -7777.0, 6666.0, 123.0
    local bagSlidBehind = makeLootBag({
        id = "SlidBehind", bagType = 1, itemCount = 3,
        ownerGuid = { A = 1, B = 2, C = 3, D = 4 }, ownerName = "HostAlice",
        x = origX, y = origY, z = origZ,
        onTeleportTo = function(self, dest, _rot)
            -- 回滚调用（目标就是原位）放行还原；否则模拟引擎返回 true 却把包滑到玩家身后 20 UE (980, 2000, 227)
            if math.abs(dest.X - origX) < 1.0 and math.abs(dest.Y - origY) < 1.0 then
                self._loc = { X = origX, Y = origY, Z = origZ }
                return true
            end
            self._loc = { X = 980.0, Y = 2000.0, Z = 227.0 }
            self._movedCount = self._movedCount + 1
            return true
        end,
    })
    -- 仅放行第一个前方候选（墙体封住脚边避免侧槽真落到 980 附近命中）
    world.lods = {}
    world.gs.LODActorManagerComponent.LODActors = world.lods
    world.loadedBags = { bagSlidBehind }
    world.floorAt = function(x, y, _ctx)
        if math.abs(x - 1095.0) < 1.0 and math.abs(y - 2000.0) < 1.0 then return 212.0 end
        return nil
    end

    sendAction("recover_my_backpacks")
    stepTick(1.0)
    assertNear(bagSlidBehind._loc.X, origX, 0.1, "复核失败后必须将已位移背包回滚确认回原位 X")
    assertNear(bagSlidBehind._loc.Y, origY, 0.1, "复核失败后必须将已位移背包回滚确认回原位 Y")
    assertNear(bagSlidBehind._loc.Z, origZ, 0.1, "复核失败后必须将已位移背包回滚确认回原位 Z")
    local st = readJsonFile(modDataDir .. "\\status.json")
    assertTrue(not st.lastMessage:find("已找回") and not st.lastMessage:find("已将你的"), "滑到身后被复核拦截后绝不可误报找回成功")

    world.floorAt = nil
end)

runCase("L6h: 复核失败且无法确认回滚原位时单独告警（不说留在原位），且离线包失败时不提前计入代收", function()
    local origX, origY, origZ = -4444.0, 5555.0, 88.0
    local bagUnconfirmed = makeLootBag({
        id = "UnconfirmedRollback", bagType = 1, itemCount = 2,
        ownerGuid = { A = 1, B = 2, C = 3, D = 4 }, ownerName = "HostAlice",
        x = origX, y = origY, z = origZ,
        onTeleportTo = function(self, dest, _rot)
            -- 回滚调用也失败：模拟包被引擎移动到错层 (1095, 2000, 999) 后无法恢复原位
            if math.abs(dest.X - origX) < 1.0 and math.abs(dest.Y - origY) < 1.0 then
                return false
            end
            self._loc = { X = 1095.0, Y = 2000.0, Z = 999.0 }
            self._movedCount = self._movedCount + 1
            return true
        end,
    })
    world.lods = {}
    world.gs.LODActorManagerComponent.LODActors = world.lods
    world.loadedBags = { bagUnconfirmed }

    sendAction("recover_my_backpacks")
    stepTick(1.0)
    local stUnconf = readJsonFile(modDataDir .. "\\status.json")
    assertContains(stUnconf.lastMessage, "移动后复核未通过且未能确认回到原位", "无法确认回滚原位时必须单独给出警示")
    assertTrue(not stUnconf.lastMessage:find("留在原位"), "恢复不了原位时严禁说留在原位")

    -- 验证离线玩家背包移动失败时，绝不在分组阶段提前计入 offlineRecoveredToHostCount
    local bagHostOk = makeLootBag({
        id = "HostOkForOfflineCheck", bagType = 1, itemCount = 2,
        ownerGuid = { A = 1, B = 2, C = 3, D = 4 }, ownerName = "HostAlice",
        x = -3000, y = -3000, z = 0,
    })
    local bagOfflineFail = makeLootBag({
        id = "OfflineFail", bagType = 1, itemCount = 2,
        ownerGuid = { A = 9, B = 9, C = 9, D = 9 }, ownerName = "OfflineCharlie",
        x = 30000, y = 30000, z = 0,
        rejectTeleportTo = true,
    })
    world.loadedBags = { bagHostOk, bagOfflineFail }
    sendAction("recover_all_backpacks")
    stepTick(1.0)
    assertEq(bagHostOk._movedCount, 1, "房主自己的包应成功找回")
    assertEq(bagOfflineFail._movedCount, 0, "离线玩家的包移动失败应保持原位")
    local stOff = readJsonFile(modDataDir .. "\\status.json")
    assertContains(stOff.lastMessage, "已找回全队 1 个掉落背包", "实际仅送达 1 个背包")
    assertContains(stOff.lastMessage, "另有 1 个", "应如实回报另有 1 个失败")
    assertTrue(not stOff.lastMessage:find("离线玩家背包已送至房主脚边"), "离线包未实际送达时绝不可在文案里计为已送至房主脚边")
end)

runCase("L6i: 规避 UE4SS OutHit 位域漏掩码缺陷（bStartPenetrating 误报 true 仍正常落位）与动态背包碰撞净空", function()
    -- 1) 复现真实 UE4SS 4.x 缺陷：正常命中石块平台 (Z=212) 时，UE4SS 因 GetNonTrivialLocal 漏掩码把 bStartPenetrating 恒定写为 true，
    --    但非位域数值字段 PenetrationDepth=0, Time>0, Distance>0；背包必须正常落位而不是全部误判失败！
    local bagStone = makeLootBag({
        id = "StonePlatformBag", bagType = 1, itemCount = 4,
        ownerGuid = { A = 1, B = 2, C = 3, D = 4 }, ownerName = "HostAlice",
        x = -12000, y = 8000, z = 50,
    })
    -- 模拟中心锚点背包（碰撞半高 30 UE -> pivotAboveBottom=30 -> 动态净空 = 30 + 6 = 36 UE）
    bagStone.GetActorBounds = function(self, _onlyColliding, originOut, extentOut, _includeChildren)
        originOut.X = self._loc.X
        originOut.Y = self._loc.Y
        originOut.Z = self._loc.Z
        extentOut.X = 24.0
        extentOut.Y = 24.0
        extentOut.Z = 30.0
    end
    world.lods = {}
    world.gs.LODActorManagerComponent.LODActors = world.lods
    world.loadedBags = { bagStone }
    world.traceHandler = function(_worldCtx, startPos, endPos, outHit)
        local isDown = (endPos.Z < startPos.Z - 5.0)
            and (math.abs(endPos.X - startPos.X) < 1.0)
            and (math.abs(endPos.Y - startPos.Y) < 1.0)
        if not isDown then return false end
        local floorZ = 212.0
        local distZ = math.max(0.0, startPos.Z - floorZ)
        outHit.ImpactPoint = { X = startPos.X, Y = startPos.Y, Z = floorZ }
        outHit.Location = outHit.ImpactPoint
        outHit.PenetrationDepth = 0.0
        outHit.Distance = distZ
        outHit.Time = distZ / math.max(1.0, startPos.Z - endPos.Z)
        outHit.bBlockingHit = true
        outHit.bStartPenetrating = true -- 精确模拟 UE4SS 4.x 位域漏掩码污染
        return true
    end

    sendAction("recover_my_backpacks")
    stepTick(1.0)
    assertEq(bagStone._movedCount, 1, "UE4SS 位域误报 bStartPenetrating=true 时不得误杀正常石块平台落点")
    assertNear(bagStone._loc.X, 1095.0, 0.1, "石块平台无阻挡时应正常落于正前方 95 UE")
    assertNear(bagStone._loc.Z, 248.0, 0.1, "动态碰撞净空应按 GetActorBounds 抬高至 212 + 30 + 6 = 248 UE 避免贴地穿模")
    local stStone = readJsonFile(modDataDir .. "\\status.json")
    assertContains(stStone.lastMessage, "已将你的 1 个掉落背包安全落到身边地面", "石块平台应正常报告找回成功")

    -- 2) 验证真实起点穿透（PenetrationDepth > 0 或 Time=0 & Distance=0）依然被严格拦截
    local bagRealPen = makeLootBag({
        id = "RealPenBag", bagType = 1, itemCount = 2,
        ownerGuid = { A = 1, B = 2, C = 3, D = 4 }, ownerName = "HostAlice",
        x = -9999, y = 7777, z = 42,
    })
    world.loadedBags = { bagRealPen }
    world.traceHandler = function(_worldCtx, startPos, endPos, outHit)
        local isDown = (endPos.Z < startPos.Z - 5.0)
            and (math.abs(endPos.X - startPos.X) < 1.0)
            and (math.abs(endPos.Y - startPos.Y) < 1.0)
        if not isDown then return false end
        outHit.ImpactPoint = { X = startPos.X, Y = startPos.Y, Z = startPos.Z }
        outHit.Location = outHit.ImpactPoint
        outHit.PenetrationDepth = 6.5
        outHit.Distance = 0.0
        outHit.Time = 0.0
        outHit.bBlockingHit = true
        outHit.bStartPenetrating = true
        return true
    end
    sendAction("recover_my_backpacks")
    stepTick(1.0)
    assertEq(bagRealPen._movedCount, 0, "真实起点穿透（PenetrationDepth>0 / Time=0）必须被严格拦截并留在原位")
    assertNear(bagRealPen._loc.X, -9999.0, 0.1, "真实起点穿透被拒后背包必须保持原位 X")
    world.traceHandler = nil
end)

runCase("L6j: BAG-01 侧倒/倒置背包在石面按原旋转一致落位，原姿态受阻时按目标扶正姿态重算净空回退", function()
    -- 模拟真实石面 (Z=212，叠加 UE4SS bStartPenetrating=true 位域污染)：
    -- 直立姿态下背包底部距原点 30 UE（需 dest.Z >= 242），侧倒姿态下底部距原点 12 UE（需 dest.Z >= 224）。
    world.lods = {}
    world.gs.LODActorManagerComponent.LODActors = world.lods
    world.traceHandler = function(_worldCtx, startPos, endPos, outHit)
        local isDown = (endPos.Z < startPos.Z - 5.0)
            and (math.abs(endPos.X - startPos.X) < 1.0)
            and (math.abs(endPos.Y - startPos.Y) < 1.0)
        if not isDown then return false end
        local floorZ = 212.0
        local distZ = math.max(0.0, startPos.Z - floorZ)
        outHit.ImpactPoint = { X = startPos.X, Y = startPos.Y, Z = floorZ }
        outHit.Location = outHit.ImpactPoint
        outHit.PenetrationDepth = 0.0
        outHit.Distance = distZ
        outHit.Time = distZ / math.max(1.0, startPos.Z - endPos.Z)
        outHit.bBlockingHit = true
        outHit.bStartPenetrating = true
        return true
    end

    local function stoneCollisionCheck(dest, rot, rejectTilted)
        local isTilted = rot and (math.abs(rot.Pitch or 0) > 45.0 or math.abs(rot.Roll or 0) > 45.0)
        if isTilted and rejectTilted then return false end
        local bottomDrop = isTilted and 12.0 or 30.0
        return (dest.Z - bottomDrop) >= 212.0
    end

    -- 1) 直立包：Z=248 一次成功
    local uprightCalls = 0
    local bagUpright = makeLootBag({
        id = "StoneUpright", bagType = 1, itemCount = 3,
        ownerGuid = { A = 1, B = 2, C = 3, D = 4 }, ownerName = "HostAlice",
        x = -10000, y = 5000, z = 40,
        rot = { Pitch = 0, Yaw = 0, Roll = 0 },
        onTeleportTo = function(self, dest, rot)
            uprightCalls = uprightCalls + 1
            if not stoneCollisionCheck(dest, rot, false) then return false end
            self._loc = { X = dest.X, Y = dest.Y, Z = dest.Z }
            self._rot = { Pitch = rot.Pitch, Yaw = rot.Yaw, Roll = rot.Roll }
            self._movedCount = self._movedCount + 1
            return true
        end,
    })
    bagUpright.GetActorBounds = function(self, _onlyCol, oOut, eOut)
        oOut.X, oOut.Y, oOut.Z = self._loc.X, self._loc.Y, self._loc.Z
        eOut.X, eOut.Y, eOut.Z = 24.0, 18.0, 30.0
    end
    world.loadedBags = { bagUpright }
    sendAction("recover_my_backpacks")
    stepTick(1.0)
    assertEq(bagUpright._movedCount, 1, "同一石面：直立包应成功落位")
    assertEq(uprightCalls, 1, "同一石面：直立包应一次成功")
    assertNear(bagUpright._loc.Z, 248.0, 0.1, "直立包应落于 212 + 30 + 6 = 248 UE")

    -- 2) 侧倒包（Pitch=90）：优先保留原旋转 origRot，使 12+6=18 UE 净空与落位姿态完全一致，在 Z=230 一次成功！
    local sidewaysCalls = 0
    local bagSideways = makeLootBag({
        id = "StoneSideways", bagType = 1, itemCount = 3,
        ownerGuid = { A = 1, B = 2, C = 3, D = 4 }, ownerName = "HostAlice",
        x = -11000, y = 6000, z = 40,
        rot = { Pitch = 90, Yaw = 35, Roll = 0 },
        onTeleportTo = function(self, dest, rot)
            sidewaysCalls = sidewaysCalls + 1
            if not stoneCollisionCheck(dest, rot, false) then return false end
            self._loc = { X = dest.X, Y = dest.Y, Z = dest.Z }
            self._rot = { Pitch = rot.Pitch, Yaw = rot.Yaw, Roll = rot.Roll }
            self._movedCount = self._movedCount + 1
            return true
        end,
    })
    bagSideways.GetActorBounds = function(self, _onlyCol, oOut, eOut)
        oOut.X, oOut.Y, oOut.Z = self._loc.X, self._loc.Y, self._loc.Z
        eOut.X, eOut.Y, eOut.Z = 30.0, 18.0, 12.0
    end
    world.loadedBags = { bagSideways }
    sendAction("recover_my_backpacks")
    stepTick(1.0)
    assertEq(bagSideways._movedCount, 1, "同一石面：侧倒包保留原旋转应成功落位（不再 21 点全拒）")
    assertEq(sidewaysCalls, 1, "侧倒包姿态与净空一致时应一次成功")
    assertNear(bagSideways._loc.X, 1095.0, 0.1, "侧倒包应落在正前方 95 UE")
    assertNear(bagSideways._loc.Z, 230.0, 0.1, "侧倒包原旋转落位高度应为 212 + 12 + 6 = 230 UE")
    assertNear(bagSideways._rot.Pitch, 90.0, 0.1, "侧倒包首次落位应保留原 Pitch=90")
    assertNear(bagSideways._rot.Yaw, 35.0, 0.1, "侧倒包首次落位应保留原 Yaw=35")

    -- 3) 侧倒包遇狭窄地形原旋转被拒时，自动按沿局部 Up 轴反投影计算的扶正净空 (30+6=36 -> Z=248) 摆正落位
    local bagNarrowFallback = makeLootBag({
        id = "StoneSidewaysFallbackUpright", bagType = 1, itemCount = 2,
        ownerGuid = { A = 1, B = 2, C = 3, D = 4 }, ownerName = "HostAlice",
        x = -11500, y = 6500, z = 40,
        rot = { Pitch = 90, Yaw = 0, Roll = 0 },
        onTeleportTo = function(self, dest, rot)
            if not stoneCollisionCheck(dest, rot, true) then return false end
            self._loc = { X = dest.X, Y = dest.Y, Z = dest.Z }
            self._rot = { Pitch = rot.Pitch, Yaw = rot.Yaw, Roll = rot.Roll }
            self._movedCount = self._movedCount + 1
            return true
        end,
    })
    bagNarrowFallback.GetActorBounds = function(self, _onlyCol, oOut, eOut)
        oOut.X, oOut.Y, oOut.Z = self._loc.X, self._loc.Y, self._loc.Z
        eOut.X, eOut.Y, eOut.Z = 30.0, 18.0, 12.0
    end
    world.loadedBags = { bagNarrowFallback }
    sendAction("recover_my_backpacks")
    stepTick(1.0)
    assertEq(bagNarrowFallback._movedCount, 1, "侧倒原姿态受阻时应按目标扶正姿态净空回退成功")
    assertNear(bagNarrowFallback._loc.Z, 248.0, 0.1, "回退扶正落位高度应为 212 + 30 + 6 = 248 UE")
    assertNear(bagNarrowFallback._rot.Pitch, 0.0, 0.1, "回退扶正后 Pitch 应为 0")

    -- 4) 倒置偏心锚点包（Pitch=180，中心偏移 +10，半高 20 -> 扶正底部落差 30）原姿态受阻时扶正回退同样精确抬至 248 UE
    local bagUpsideDown = makeLootBag({
        id = "StoneUpsideDownOffset", bagType = 1, itemCount = 2,
        ownerGuid = { A = 1, B = 2, C = 3, D = 4 }, ownerName = "HostAlice",
        x = -11800, y = 6800, z = 40,
        rot = { Pitch = 180, Yaw = 0, Roll = 0 },
        onTeleportTo = function(self, dest, rot)
            if not stoneCollisionCheck(dest, rot, true) then return false end
            self._loc = { X = dest.X, Y = dest.Y, Z = dest.Z }
            self._rot = { Pitch = rot.Pitch, Yaw = rot.Yaw, Roll = rot.Roll }
            self._movedCount = self._movedCount + 1
            return true
        end,
    })
    bagUpsideDown.GetActorBounds = function(self, _onlyCol, oOut, eOut)
        oOut.X, oOut.Y, oOut.Z = self._loc.X, self._loc.Y, self._loc.Z + 10.0
        eOut.X, eOut.Y, eOut.Z = 12.0, 12.0, 20.0
    end
    world.loadedBags = { bagUpsideDown }
    sendAction("recover_my_backpacks")
    stepTick(1.0)
    assertEq(bagUpsideDown._movedCount, 1, "倒置偏心包原姿态受阻时应按目标扶正净空回退成功")
    assertNear(bagUpsideDown._loc.Z, 248.0, 0.1, "倒置偏心包扶正高度应精确为 212 + 30 + 6 = 248 UE")

    -- 5) 所有姿态均无可用落点时仍严格拒绝且绝不硬放
    local bagNoSpot = makeLootBag({
        id = "StoneNoSpot", bagType = 1, itemCount = 2,
        ownerGuid = { A = 1, B = 2, C = 3, D = 4 }, ownerName = "HostAlice",
        x = -12345, y = 6789, z = 55,
        rot = { Pitch = 90, Yaw = 0, Roll = 0 },
        rejectTeleportTo = true,
    })
    bagNoSpot.GetActorBounds = function(self, _onlyCol, oOut, eOut)
        oOut.X, oOut.Y, oOut.Z = self._loc.X, self._loc.Y, self._loc.Z
        eOut.X, eOut.Y, eOut.Z = 30.0, 18.0, 12.0
    end
    world.loadedBags = { bagNoSpot }
    sendAction("recover_my_backpacks")
    stepTick(1.0)
    assertEq(bagNoSpot._movedCount, 0, "无可用落点时侧倒包仍必须严格拒绝")
    assertEq(bagNoSpot._usedFallbackSetLoc, false, "严禁降级无碰撞硬放")
    assertNear(bagNoSpot._loc.X, -12345.0, 0.1, "拒绝后应保持原位")
    world.traceHandler = nil
end)

runCase("L7: 房主本人无掉落背包但世界存在队友背包时的清晰引导提示", function()
    world.lods = {}
    world.gs.LODActorManagerComponent.LODActors = world.lods
    world.loadedBags = { bagMateB }

    sendAction("recover_my_backpacks")
    stepTick(1.0)
    local st = readJsonFile(modDataDir .. "\\status.json")
    assertContains(st.lastMessage, "另有 1 个队友背包", "应提示存在队友背包并引导点击找回全队背包")
end)

runCase("L8: 退出存档并进入不同原版难度新存档时，基准值缓存彻底清空不串档", function()
    -- 模拟退回主菜单
    world.inWorld = false
    stepTick(1.0)
    local stMenu = readJsonFile(modDataDir .. "\\status.json")
    assertEq(stMenu.inWorld, false, "退回主菜单时 status.json 应上报 inWorld=false")

    -- 进入一个基准耐久惩罚为 0.25 的新存档，先开启再关闭，验证还原为 0.25 而非旧档 0.10
    local gms2 = buildWorld({ worldTag = "B", baseDeathBehavior = 0, baseDurabilityPenalty = 0.25 })
    writeJsonFile(modDataDir .. "\\config.json", {
        keepInventoryOnDeath = true,
        noDeathDurabilityPenalty = true,
    })
    stepTick(1.0)
    assertEq(gms2.DeathBehavior, 1, "新档开启死亡保留生效")
    assertNear(gms2.ItemDurabilityPenaltyOnDeathPercentage, 0.0, 0.0001, "新档开启免除耐久惩罚生效")

    writeJsonFile(modDataDir .. "\\config.json", {
        keepInventoryOnDeath = false,
        noDeathDurabilityPenalty = false,
    })
    stepTick(1.0)
    assertEq(gms2.DeathBehavior, 0, "新档关闭死亡保留精准还原")
    assertNear(gms2.ItemDurabilityPenaltyOnDeathPercentage, 0.25, 0.0001, "新档关闭耐久保护应精准还原为新档基准 0.25")
end)

runCase("L9: 原有核心功能无回归（堆叠保护装备 + 伤害倍率 + 严禁全图扫表或污染 LootComponent 蓝图模板）", function()
    local gms3 = buildWorld({ worldTag = "C", basePlayerDmg = 1.0, baseEnemyDmg = 1.0 })
    local grassEntry = { Type = 0, Count = 5, ItemData = { RowName = makeFName("GrassPlank") } }
    local acornEntry = { Type = 0, Count = 2, ItemData = { RowName = makeFName("AcornShell") } }
    local cdoEntry = { Type = 0, Count = 2, ItemData = { RowName = makeFName("AcornBits") } }

    local lcNormal = makeUObject("LootComponent", "LC_Grass", {
        GetOuter = function() return makeUObject("HarvestNode", "BP_GrassBlade_A_C_1") end,
        Items = { grassEntry, acornEntry },
    })
    local lcTemplate = makeUObject("LootComponent", "BP_Acorn_C:Loot_GEN_VARIABLE", {
        GetOuter = function() return makeUObject("HarvestNode", "Default__BP_Acorn_C") end,
        Items = { cdoEntry },
    })
    world.lootComponents = { lcNormal, lcTemplate }

    local faLootBeforeL9 = perfCounters.findAll["LootComponent"] or 0
    writeJsonFile(modDataDir .. "\\config.json", {
        stackEnabled = true, stackMultiplier = 10,
        damageEnabled = true, playerDamageMultiplier = 2.5, enemyDamageMultiplier = 0.5,
        harvestEnabled = true, harvestMultiplier = 5,
        harvestAffectHauling = true, harvestAffectPickup = true,
        keepInventoryOnDeath = false, noDeathDurabilityPenalty = false,
    })
    stepTick(1.0)
    stepTick(3.0)

    assertEq(world.globalItemData._entries[1].val, 100, "普通资源基础堆叠 10 x10 应变为 100")
    assertEq(world.globalItemData._entries[2].val, 1, "单件装备基础堆叠 1 必须受保护保持 1")
    assertNear(gms3.PlayerDamageMultiplier, 2.5, 0.001, "玩家伤害倍率应生效为 2.5")
    assertNear(gms3.EnemyDamageMultiplier, 0.5, 0.001, "怪物伤害倍率应生效为 0.5")
    assertEq((perfCounters.findAll["LootComponent"] or 0) - faLootBeforeL9, 0,
        "ADR-0005：进图与改配置期间严禁调用 FindAllOf(LootComponent) 扫表")
    assertEq(grassEntry.Count, 5, "未触发 SpawnLoot 时草板组件应保持原版 Count=5")
    assertEq(acornEntry.Count, 2, "普通可入包掉落物组件应始终保持原版 1 倍")
    assertEq(cdoEntry.Count, 2, "蓝图 CDO / GEN_VARIABLE 模板严禁被任何逻辑改写")
end)

runCase("L10: 正常游玩期 30 秒性能不变量（0 次周期全图扫描、0 次重复 FindFirstOf、0 次无效写盘）", function()
    -- 稳态再推进 1 秒让首次 status.json 稳定落盘
    stepTick(1.0)
    local ffGsBefore = perfCounters.findFirst["SurvivalGameState"] or 0
    local ffGidBefore = perfCounters.findFirst["GlobalItemData"] or 0
    local faLootBefore = perfCounters.findAll["LootComponent"] or 0
    local statusWritesBefore = perfCounters.fileWrites["status.json.tmp"] or 0
    local catWritesBefore = perfCounters.fileWrites["catalog.json.tmp"] or 0

    -- 模拟玩家关闭菜单和 M 地图持续跑图 30 秒（含高频 0.1s 定时器步进验证纯 GameThread 轻量节流与零跨线程调用）
    local bootstrapsBefore = perfCounters.gameThreadBootstraps
    local configPollsBefore = perfCounters.configPolls
    local pcQueriesBefore = perfCounters.playerControllerQueries
    for _ = 1, 300 do
        stepTick(0.1)
    end
    local bootstrapsDelta = perfCounters.gameThreadBootstraps - bootstrapsBefore
    local configPollsDelta = perfCounters.configPolls - configPollsBefore
    local pcQueriesDelta = perfCounters.playerControllerQueries - pcQueriesBefore

    assertEq(bootstrapsDelta, 0,
        "ADR-0006：稳态游玩 30 秒内严禁再调用任何跨线程 ExecuteInGameThread")
    assertEq((perfCounters.findFirst["SurvivalGameState"] or 0) - ffGsBefore, 0,
        "稳态游玩期间严禁重复 FindFirstOf(SurvivalGameState)")
    assertEq((perfCounters.findFirst["GlobalItemData"] or 0) - ffGidBefore, 0,
        "稳态游玩期间严禁重复 FindFirstOf(GlobalItemData)")
    assertEq((perfCounters.findAll["LootComponent"] or 0) - faLootBefore, 0,
        "稳态游玩期间严禁周期性 FindAllOf(LootComponent) 扫表")
    assertEq((perfCounters.fileWrites["status.json.tmp"] or 0) - statusWritesBefore, 0,
        "状态无变化时严禁每 0.6s 无效重写 status.json")
    assertEq((perfCounters.fileWrites["catalog.json.tmp"] or 0) - catWritesBefore, 0,
        "游玩期严禁每 10s 后台全图扫描并重写 catalog.json")
    assertTrue(configPollsDelta <= 55 and pcQueriesDelta <= 140,
        string.format("30 秒内 100ms 轻量检查应严格节流实际工作频率（configPolls=%d, pcQueries=%d）",
            configPollsDelta, pcQueriesDelta))
end)

runCase("L11: SpawnLoot 瞬时 Pre/Post 还原（仅肩扛搬运物缩放封顶 12 并立即还原，橡果/模板始终 1 倍零复利）", function()
    local spawnHook = capturedHooks["/Script/Maine.LootComponent:SpawnLoot"]
    assertTrue(spawnHook ~= nil and type(spawnHook.pre) == "function" and type(spawnHook.post) == "function",
        "必须注册 LootComponent:SpawnLoot Pre/Post 瞬时还原 Hook")

    local plankEntry = { Type = 0, Count = 4, ItemData = { RowName = makeFName("GrassPlank") } }
    local fiberEntry = { Type = 0, Count = 2, ItemData = { RowName = makeFName("PlantFiber") } }
    local lcGrass = makeUObject("LootComponent", "LC_GrassBlade_Live", {
        GetOuter = function() return makeUObject("HarvestNode", "BP_GrassBlade_A_C_2147400001") end,
        Items = { plankEntry, fiberEntry },
    })

    local acornShell = { Type = 0, Count = 2, ItemData = { RowName = makeFName("AcornShell") } }
    local acornBits = { Type = 0, Count = 2, ItemData = { RowName = makeFName("AcornBits") } }
    local acornTop = { Type = 0, Count = 1, ItemData = { RowName = makeFName("AcornTop") } }
    local lcAcorn = makeUObject("LootComponent", "LC_Acorn_Live", {
        GetOuter = function() return makeUObject("HarvestNode", "BP_Acorn_C_2147400002") end,
        Items = { acornShell, acornBits, acornTop },
    })

    local cdoPlank = { Type = 0, Count = 4, ItemData = { RowName = makeFName("GrassPlank") } }
    local lcCdo = makeUObject("LootComponent", "BP_GrassBlade_A_C:Loot_GEN_VARIABLE", {
        GetOuter = function() return makeUObject("HarvestNode", "Default__BP_GrassBlade_A_C") end,
        Items = { cdoPlank },
    })

    -- 连续触发 10 次 SpawnLoot（倍率=5x）：草板每次瞬时放大封顶 12 并在 Post-Hook 精准还原 4，绝不复利；橡果与纤维保持 1 倍
    for _ = 1, 10 do
        spawnHook.pre({ get = function() return lcGrass end })
        assertEq(plankEntry.Count, 12, "SpawnLoot 执行期间草板应瞬时放大并封顶 12 根")
        assertEq(fiberEntry.Count, 2, "普通可入包物品（植物纤维）落地期间必须保持原版 1 倍")
        spawnHook.post({ get = function() return lcGrass end })
        assertEq(plankEntry.Count, 4, "SpawnLoot Post-Hook 必须立刻将草板 Count 还原为原版 4")

        spawnHook.pre({ get = function() return lcAcorn end })
        assertEq(acornShell.Count, 2, "锤碎橡果壳地上爆出必须保持原版 1 倍")
        assertEq(acornBits.Count, 2, "锤碎橡果肉地上爆出必须保持原版 1 倍")
        assertEq(acornTop.Count, 1, "锤碎橡果盖地上爆出必须保持原版 1 倍")
        spawnHook.post({ get = function() return lcAcorn end })

        spawnHook.pre({ get = function() return lcCdo end })
        assertEq(cdoPlank.Count, 4, "蓝图 GEN_VARIABLE/CDO 模板即使触发 SpawnLoot 也绝不可修改")
        spawnHook.post({ get = function() return lcCdo end })
    end

    -- 关闭肩扛搬运物子开关，草板也保持原版 4
    writeJsonFile(modDataDir .. "\\config.json", {
        stackEnabled = true, stackMultiplier = 10,
        damageEnabled = true, playerDamageMultiplier = 2.5, enemyDamageMultiplier = 0.5,
        harvestEnabled = true, harvestMultiplier = 5,
        harvestAffectHauling = false, harvestAffectPickup = true,
        keepInventoryOnDeath = false, noDeathDurabilityPenalty = false,
    })
    stepTick(1.0)
    spawnHook.pre({ get = function() return lcGrass end })
    assertEq(plankEntry.Count, 4, "关闭搬运物子开关后草板应保持原版 4")
    spawnHook.post({ get = function() return lcGrass end })
end)

runCase("L12: 打开菜单静默软刷新（5 秒冷却 + 不覆盖状态提示）与 M 地图 1.8 秒刷新节流", function()
    -- 1. 先执行一次手动刷新设定基准时间与状态提示
    sendAction("refresh_catalog")
    stepTick(1.0)
    local stManual = readJsonFile(modDataDir .. "\\status.json")
    assertContains(stManual.lastMessage, "已重新扫描世界", "手动刷新应更新顶部提示")

    -- 2. 冷却期内（仅过 2 秒）收到 refresh_catalog_soft 不应触发重复写盘
    local catWrites1 = perfCounters.fileWrites["catalog.json.tmp"] or 0
    sendAction("refresh_catalog_soft")
    stepTick(2.0)
    assertEq((perfCounters.fileWrites["catalog.json.tmp"] or 0) - catWrites1, 0,
        "5 秒冷却期内收到 refresh_catalog_soft 不应重复扫表写 catalog.json")

    -- 3. 超过 5 秒后新增一颗未采集乳牙再触发 refresh_catalog_soft -> 静默更新乳牙计数且保留原提示文字
    table.insert(world.gs.TrackedCollectibles, {
        Type = 2, State = 0, bHiddenForThisNewGameLoop = 0,
        WorldPos = { X = 1200, Y = 3400, Z = 100 },
    })
    sendAction("refresh_catalog_soft")
    stepTick(6.0)
    assertEq((perfCounters.fileWrites["catalog.json.tmp"] or 0) - catWrites1, 1,
        "超过 5 秒后 refresh_catalog_soft 应静默更新 catalog.json")
    local stSoft = readJsonFile(modDataDir .. "\\status.json")
    assertEq(stSoft.uncollectedMilkMolars, 1, "静默软刷新后应同步最新未采集普通乳牙计数")
    assertEq(stSoft.lastMessage, stManual.lastMessage, "静默软刷新不得覆盖状态栏提示文案")

    -- 4. 模拟 M 地图打开，验证 1.8 秒刷新节流（打开瞬间立刻写 map_live.json，1.0s 内不再重扫，2.0s 后刷新）
    local lodReadCount = 0
    local mapPanelMock = makeUObject("MapPanelWidget", "MapPanel", {
        MinBounds = { X = -80000, Y = -80000 },
        MaxBounds = { X = 80000, Y = 80000 },
        TextureSize = { X = 2048, Y = 2048 },
        CollectibleCanvas = makeUObject("CanvasPanel", "CollectibleCanvas"),
        MapBorder = makeUObject("Border", "MapBorder"),
        PlayerCanvas = makeUObject("CanvasPanel", "PlayerCanvas", {
            GetChildrenCount = function() return 0 end,
        }),
    })
    local rootWinMock = makeUObject("InGameMenuWidget", "UI_InGameMenu", {
        Map = makeUObject("UI_Map", "UI_Map_C", {
            Active = true,
            MapPanel = mapPanelMock,
        }),
    })
    gameInstanceMock.WidgetManager = makeUObject("WidgetManager", "WM", {
        GetTopWindow = function() return rootWinMock end,
        WindowStack = { rootWinMock },
    })
    local trackedLod = makeUObject("ScienceCollectableLODActor", "RawSci_1", {
        GetActorLocation = function()
            lodReadCount = lodReadCount + 1
            return { X = 1000, Y = 2000, Z = 100 }
        end,
    })
    world.lods = { trackedLod }
    world.gs.LODActorManagerComponent.LODActors = world.lods

    stepTick(0.5) -- M 地图刚打开：立刻扫描一次
    local readsAfterOpen = lodReadCount
    assertEq(readsAfterOpen, 1, "M 地图刚打开瞬间应立刻扫描一次 LODActors")

    stepTick(1.0) -- 仅过去 1.0 秒（< 1.8 秒）：严禁重复全图扫 LODActors
    assertEq(lodReadCount, readsAfterOpen, "M 地图打开后 1.8 秒节流期内不应重复扫描 LODActors")

    stepTick(1.0) -- 累计过去 2.0 秒（>= 1.8 秒）：触发一次节流刷新
    assertEq(lodReadCount, readsAfterOpen + 1, "M 地图打开满 1.8 秒后应触发一次生物/状态刷新")

    -- 关闭 M 地图，确认立刻写出 mapOpen=false 并停止刷新
    rootWinMock.Map.Active = false
    stepTick(0.5)
    local mapClosed = readJsonFile(modDataDir .. "\\map_live.json")
    assertEq(mapClosed.mapOpen, false, "关闭 M 地图后应立刻写出 mapOpen=false")
    gameInstanceMock.WidgetManager = nil
end)

-- 辅助工厂：构造模拟背包物品与地面 ASpawnedItem 用于 L13 / L14 / L19 全路径拾取倍率与四重防刷测试
local function makeInvItem(rowName, stackSize, maxStack, canStack, visualsActor)
    local item = makeUObject("Item", "InvItem_" .. rowName, {
        ItemDataRowHandle = { RowName = makeFName(rowName) },
        StackSize = stackSize or 1,
        _maxStack = maxStack or 100,
        _canStack = (canStack ~= false),
        CanStack = function(self) return self._canStack end,
        GetMaxStackSize = function(self) return self._maxStack end,
        AdjustStackSize = function(self, delta) self.StackSize = (self.StackSize or 0) + delta end,
    })
    if visualsActor then
        local lod = makeUObject("SpawnedItemLODActor", "LOD_" .. rowName, { FullActor = visualsActor })
        item.ItemVisuals = makeWeakPtr(lod)
    end
    return item
end

local function makeSpawnedItemActor(opts)
    local actor = nil
    actor = makeUObject("SpawnedItem", opts.fullName or ("BP_WorldItem_" .. opts.rowName), {
        PreplacedType = opts.preplacedType or 0,
        bWasThrown = opts.wasThrown or false,
        bIsThrown = opts.isThrown or false,
        AttackOwner = opts.attackOwner,
        _loc = { X = opts.x or 1000, Y = opts.y or 2000, Z = opts.z or 300 },
        IsA = function(_, clsOrPath)
            if clsOrPath == "/Script/Maine.SpawnedItem" then return true end
            if type(clsOrPath) == "table" and clsOrPath._classPath == "/Script/Maine.SpawnedItem" then return true end
            return false
        end,
        GetDroppedBy = function() return opts.droppedBy end,
        GetDroppedBySpawnedActor = function() return opts.droppedBySpawned end,
        GetPreplacedType = function(self) return self.PreplacedType end,
        K2_GetActorLocation = function(self) return { X = self._loc.X, Y = self._loc.Y, Z = self._loc.Z } end,
    })
    local itemObj = opts.itemObj or makeInvItem(opts.rowName, opts.stackSize or 1, opts.maxStack or 100, opts.canStack, actor)
    if not itemObj.ItemVisuals then
        local lod = makeUObject("SpawnedItemLODActor", "LOD_" .. opts.rowName, { FullActor = actor })
        itemObj.ItemVisuals = makeWeakPtr(lod)
    end
    actor.GetItem = function() return itemObj end
    return actor, itemObj
end

--- 模拟真实引擎 UInventoryComponent:AddItem(itemObj, bIsNewItem)（触发已挂载的 Pre/Post Hook，支持超堆叠时 ServerCreateAndAddItem 溢出创建新格）。
local function attachServerCreateAndAdd(inv)
    inv.ServerCreateAndAddItem = function(self, handle, count)
        local rn = handle and handle.RowName and handle.RowName:ToString() or ""
        local maxS = 100
        for _, it in ipairs(self.Items) do
            if it.ItemDataRowHandle.RowName:ToString() == rn then
                maxS = it:GetMaxStackSize() or 100
                break
            end
        end
        local newItem = makeInvItem(rn, count, maxS, true)
        local addHook = capturedHooks["/Script/Maine.InventoryComponent:AddItem"]
        if addHook and addHook.pre then
            addHook.pre({ get = function() return self end }, { get = function() return newItem end }, { get = function() return true end })
        end
        table.insert(self.Items, newItem)
        if addHook and addHook.post then
            addHook.post({ get = function() return self end }, { get = function() return newItem end }, { get = function() return true end })
        end
    end
end

local function simulateAddItem(inv, itemOrRow, deltaOrIsNew, maybeIsNew, maxStack, canStack)
    local itemObj = itemOrRow
    local isNew = true
    if type(itemOrRow) == "string" then
        itemObj = makeInvItem(itemOrRow, deltaOrIsNew or 1, maxStack or 100, canStack)
        if maybeIsNew ~= nil then isNew = maybeIsNew end
    else
        if deltaOrIsNew ~= nil then isNew = deltaOrIsNew end
    end
    attachServerCreateAndAdd(inv)

    -- 模拟真实实机调用链：TryPickupItem 调用 ServerAddItem(Item, true) -> 尾调用 AddItem(Item, true) -> 内部派发 ClientOnItemAdded
    local srvAddHook = capturedHooks["/Script/Maine.InventoryComponent:ServerAddItem"]
    if srvAddHook and srvAddHook.pre then
        srvAddHook.pre(
            { get = function() return inv end },
            { get = function() return itemObj end },
            { get = function() return isNew end }
        )
    end

    local addHook = capturedHooks["/Script/Maine.InventoryComponent:AddItem"]
    if addHook and addHook.pre then
        addHook.pre(
            { get = function() return inv end },
            { get = function() return itemObj end },
            { get = function() return isNew end }
        )
    end

    -- 模拟真实 UE4 AddItem：优先并入未满同种堆叠，装不下或不可堆叠则占新格
    local rn = itemObj.ItemDataRowHandle.RowName:ToString()
    local rem = itemObj.StackSize or 1
    local mergedIntoExisting = false
    if itemObj:CanStack() then
        for _, it in ipairs(inv.Items) do
            if it.ItemDataRowHandle.RowName:ToString() == rn and it:CanStack() then
                local mS = it:GetMaxStackSize() or 100
                local room = math.max(0, mS - (it.StackSize or 1))
                if room >= rem then
                    it.StackSize = (it.StackSize or 1) + rem
                    rem = 0
                    mergedIntoExisting = true
                    break
                end
            end
        end
    end
    if not mergedIntoExisting and #inv.Items < (inv.MaxSize or 30) then
        table.insert(inv.Items, itemObj)
    end

    -- 模拟 AddItem_Implementation 内部发出的 ClientOnItemAdded（处于 inAddItemDepth > 0 期间，严禁二次翻倍）
    local clientAddedHook = capturedHooks["/Script/Maine.InventoryComponent:ClientOnItemAdded"]
    if clientAddedHook and clientAddedHook.pre then
        clientAddedHook.pre(
            { get = function() return inv end },
            { get = function() return { RowName = makeFName(rn) } end },
            { get = function() return isNew end }
        )
    end

    if addHook and addHook.post then
        addHook.post(
            { get = function() return inv end },
            { get = function() return itemObj end },
            { get = function() return isNew end }
        )
    end
    if srvAddHook and srvAddHook.post then
        srvAddHook.post(
            { get = function() return inv end },
            { get = function() return itemObj end },
            { get = function() return isNew end }
        )
    end
    return itemObj
end

local function getInvTotal(inv, rowName)
    local sum = 0
    for _, it in ipairs(inv.Items) do
        if it.ItemDataRowHandle.RowName:ToString() == rowName then
            sum = sum + (it.StackSize or 1)
        end
    end
    return sum
end

runCase("L13: 采集入包倍率精确生效（橡果爆出物/联机队友拾取/虫尸搜刮均 1 次倍率；自然直拾开关独立控制）", function()
    local _, _, pHost, pClient = buildWorld({ worldTag = "D_Pickup" })
    pHost.HasAuthority = function() return true end
    pClient.HasAuthority = function() return true end -- 客机按 E 通过 RPC 在房主服务端执行

    writeJsonFile(modDataDir .. "\\config.json", {
        stackEnabled = true, stackMultiplier = 10,
        harvestEnabled = true, harvestMultiplier = 3,
        harvestAffectHauling = true, harvestAffectPickup = true,
    })
    stepTick(1.0)
    stepTick(3.0)

    local interactHook = capturedHooks["/Script/Maine.SurvivalPlayerCharacter:ServerHandleInteract"]
    local addHook = capturedHooks["/Script/Maine.InventoryComponent:AddItem"]
    assertTrue(interactHook ~= nil and addHook ~= nil and addHook.pre ~= nil and addHook.post ~= nil,
        "必须注册 InventoryComponent:AddItem 与 ServerHandleInteract Pre/Post Hook")

    -- 1. 房主拾取锤碎橡果爆出的地上 1 倍橡果壳 -> 进背包精确为 3（绝不二次翻倍成 9）
    local acornActor, acornItem = makeSpawnedItemActor({ rowName = "AcornShell", preplacedType = 0 })
    pHost.InteractableInRange = { ObjectPointer = acornActor }
    pHost.InteractableFoliageKeyInRange = nil
    interactHook.pre({ get = function() return pHost end })
    simulateAddItem(pHost.InventoryComponent, acornItem, true)
    interactHook.post({ get = function() return pHost end })
    assertEq(getInvTotal(pHost.InventoryComponent, "AcornShell"), 3, "锤碎橡果爆出 1 个按 E 拾取进包应精确变为 3 个")

    -- 2. 联机客机拾取橡果肉 -> 房主端执行 AddItem 同样精确进包 3 个
    local bitsActor, bitsItem = makeSpawnedItemActor({ rowName = "AcornBits", preplacedType = 0 })
    pClient.InteractableInRange = { ObjectPointer = bitsActor }
    interactHook.pre({ get = function() return pClient end })
    simulateAddItem(pClient.InventoryComponent, bitsItem, true)
    interactHook.post({ get = function() return pClient end })
    assertEq(getInvTotal(pClient.InventoryComponent, "AcornBits"), 3, "联机客机拾取爆出物进包同样应精确为 3 倍")

    -- 3. 按 E 搜刮死蜘蛛尸体（ULootComponent 直调 AddItem(item, true) 进背包 4 块 + 1 牙 -> 3 倍后精确为 12 + 3）
    local deadSpider = makeUObject("SurvivalCreature", "BP_Spider_Wolf_C_1", {
        IsA = function(_, clsOrPath)
            return clsOrPath == "/Script/Maine.SurvivalCreature"
                or (type(clsOrPath) == "table" and clsOrPath._classPath == "/Script/Maine.SurvivalCreature")
        end,
        HealthComponent = makeUObject("HealthComponent", "HC_Spider", { IsDead = function() return true end }),
    })
    pHost.InteractableInRange = { ObjectPointer = deadSpider }
    interactHook.pre({ get = function() return pHost end })
    simulateAddItem(pHost.InventoryComponent, "SpiderChunk", 4, true)
    simulateAddItem(pHost.InventoryComponent, "SpiderFang", 1, true)
    interactHook.post({ get = function() return pHost end })
    assertEq(getInvTotal(pHost.InventoryComponent, "SpiderChunk"), 12, "搜刮死虫尸体直入背包 4 块应精确放大为 12 块")
    assertEq(getInvTotal(pHost.InventoryComponent, "SpiderFang"), 3, "搜刮死虫尸体直入背包 1 牙应精确放大为 3 牙")

    -- 4. 地面天然 ISM 植被（真实 FWeakObjectPtr 需要 :Get() 解包）与地图预摆物（鹅卵石）：开启 harvestAffectPickup 时走 3 倍
    local fakeIsm = makeUObject("InstancedStaticMeshComponent", "ISM_Sprig")
    pHost.InteractableInRange = nil
    pHost.InteractableFoliageKeyInRange = { InstancedStaticMeshComponent = makeWeakPtr(fakeIsm), MeshIndex = 7 }
    interactHook.pre({ get = function() return pHost end })
    simulateAddItem(pHost.InventoryComponent, "Sprig", 1, true)
    interactHook.post({ get = function() return pHost end })
    assertEq(getInvTotal(pHost.InventoryComponent, "Sprig"), 3, "开启自然直拾开关时 ISM 树枝直拾应为 3 个")

    local preplacedPebble, pebbleItem = makeSpawnedItemActor({ rowName = "Pebblet", preplacedType = 2 })
    pHost.InteractableInRange = { ObjectPointer = preplacedPebble }
    pHost.InteractableFoliageKeyInRange = nil
    interactHook.pre({ get = function() return pHost end })
    simulateAddItem(pHost.InventoryComponent, pebbleItem, true)
    interactHook.post({ get = function() return pHost end })
    assertEq(getInvTotal(pHost.InventoryComponent, "Pebblet"), 3, "开启自然直拾开关时地图预摆鹅卵石直拾应为 3 个")

    -- 5. 关闭 harvestAffectPickup：自然直拾保持 1 倍，但橡果爆出物仍走 3 倍
    writeJsonFile(modDataDir .. "\\config.json", {
        harvestEnabled = true, harvestMultiplier = 3,
        harvestAffectHauling = true, harvestAffectPickup = false,
    })
    stepTick(1.0)
    pHost.InteractableInRange = nil
    pHost.InteractableFoliageKeyInRange = { InstancedStaticMeshComponent = makeWeakPtr(fakeIsm), MeshIndex = 8 }
    interactHook.pre({ get = function() return pHost end })
    simulateAddItem(pHost.InventoryComponent, "Sprig", 1, true)
    interactHook.post({ get = function() return pHost end })
    assertEq(getInvTotal(pHost.InventoryComponent, "Sprig"), 4, "关闭自然直拾开关后 ISM 树枝仅增加 1 个(3->4)")

    local preplacedPebble2, pebbleItem2 = makeSpawnedItemActor({ rowName = "Pebblet", preplacedType = 2 })
    pHost.InteractableInRange = { ObjectPointer = preplacedPebble2 }
    pHost.InteractableFoliageKeyInRange = nil
    interactHook.pre({ get = function() return pHost end })
    simulateAddItem(pHost.InventoryComponent, pebbleItem2, true)
    interactHook.post({ get = function() return pHost end })
    assertEq(getInvTotal(pHost.InventoryComponent, "Pebblet"), 4, "关闭自然直拾开关后地图预摆鹅卵石仅增加 1 个(3->4)")

    local acornActor2, acornItem2 = makeSpawnedItemActor({ rowName = "AcornShell", preplacedType = 0 })
    pHost.InteractableInRange = { ObjectPointer = acornActor2 }
    interactHook.pre({ get = function() return pHost end })
    simulateAddItem(pHost.InventoryComponent, acornItem2, true)
    interactHook.post({ get = function() return pHost end })
    assertEq(getInvTotal(pHost.InventoryComponent, "AcornShell"), 6, "关闭自然直拾后锤碎橡果爆出物拾取仍按 3 倍入包(3->6)")
end)

runCase("L14: 四重防刷拦截回归（玩家丢弃/投掷/射出箭矢/拆建返还/箱子转移/制作/不可堆叠装备/建筑交互一律严格 1 倍）", function()
    local _, _, pHost = buildWorld({ worldTag = "E_AntiDupe" })
    pHost.HasAuthority = function() return true end

    writeJsonFile(modDataDir .. "\\config.json", {
        harvestEnabled = true, harvestMultiplier = 5,
        harvestAffectHauling = true, harvestAffectPickup = true,
    })
    stepTick(1.0)
    stepTick(3.0)

    local interactHook = capturedHooks["/Script/Maine.SurvivalPlayerCharacter:ServerHandleInteract"]
    local dropHook = capturedHooks["/Script/Maine.InventoryComponent:ServerDropItem"]
    local bldDropHook = capturedHooks["/Script/Maine.Building:DropNewItem"]
    local notifySpawnHook = capturedHooks["/Script/Maine.SpawnedItem:NotifySpawned"]
    local transferFromHook = capturedHooks["/Script/Maine.InventoryComponent:ServerTransferItemFrom"]
    local craftHook = capturedHooks["/Script/Maine.InventoryComponent:ServerCraftRecipe"]
    assertTrue(dropHook ~= nil and bldDropHook ~= nil and notifySpawnHook ~= nil and transferFromHook ~= nil and craftHook ~= nil,
        "必须注册丢弃、拆建返还、容器转移与合成防刷钩子")

    -- 1. 玩家从背包丢弃物品（即使 GetDroppedBy 为空，也由 ServerDropItem + NotifySpawned 黑名单拦截为 1 倍）
    local droppedItemObj = makeInvItem("Clay", 1, 100, true)
    local droppedActor = makeSpawnedItemActor({ rowName = "Clay", itemObj = droppedItemObj, x = 1010, y = 2010, z = 300 })
    dropHook.pre({ get = function() return pHost.InventoryComponent end }, { get = function() return droppedItemObj end }, { get = function() return 1 end })
    notifySpawnHook.pre({ get = function() return droppedActor end })
    dropHook.post()
    simulateAddItem(pHost.InventoryComponent, droppedItemObj, true)
    assertEq(getInvTotal(pHost.InventoryComponent, "Clay"), 1, "玩家自丢物品再捡回必须严格保持 1 倍")

    -- 2. 原生 GetDroppedBy() 非空物品 -> 严格 1 倍
    local _, nativeDroppedItem = makeSpawnedItemActor({ rowName = "Quartzite", droppedBy = pHost })
    simulateAddItem(pHost.InventoryComponent, nativeDroppedItem, true)
    assertEq(getInvTotal(pHost.InventoryComponent, "Quartzite"), 1, "GetDroppedBy 非空物品必须严格保持 1 倍")

    -- 3. 玩家投掷出的物品（bWasThrown=true）与玩家射出的箭矢（AttackOwner 非空）-> 严格 1 倍
    local _, thrownPebbleItem = makeSpawnedItemActor({ rowName = "Pebblet", wasThrown = true })
    simulateAddItem(pHost.InventoryComponent, thrownPebbleItem, true)
    assertEq(getInvTotal(pHost.InventoryComponent, "Pebblet"), 1, "玩家投掷出的物品捡回必须严格保持 1 倍")

    local _, shotArrowItem = makeSpawnedItemActor({ rowName = "ArrowThistle", attackOwner = pHost })
    simulateAddItem(pHost.InventoryComponent, shotArrowItem, true)
    assertEq(getInvTotal(pHost.InventoryComponent, "ArrowThistle"), 1, "玩家射出后回收的箭矢必须严格保持 1 倍")

    -- 4. 拆毁建筑返还掉出的材料（即使 NotifySpawned 未走 ProcessEvent，也靠空间+RowName 事件精准拦截）
    local mockBld = makeUObject("Building", "BP_ClayFoundation_C_1", {
        K2_GetActorLocation = function() return { X = 1100, Y = 2100, Z = 300 } end,
    })
    bldDropHook.pre({ get = function() return mockBld end }, { get = function() return { RowName = makeFName("Marble") } end })
    bldDropHook.post()
    local _, refundItem = makeSpawnedItemActor({ rowName = "Marble", x = 1120, y = 2110, z = 300 })
    simulateAddItem(pHost.InventoryComponent, refundItem, true)
    assertEq(getInvTotal(pHost.InventoryComponent, "Marble"), 1, "拆建返还掉在地上的材料捡回必须严格保持 1 倍")

    -- 5. 玩家放置物（PreplacedType=1）、不可堆叠武器（CanStack=false）、bIsNewItem=false -> 严格 1 倍
    local _, userPlacedItem = makeSpawnedItemActor({ rowName = "FoodMint", preplacedType = 1 })
    simulateAddItem(pHost.InventoryComponent, userPlacedItem, true)
    assertEq(getInvTotal(pHost.InventoryComponent, "FoodMint"), 1, "玩家放置物(PreplacedUser=1)必须保持 1 倍")

    local _, spearItem = makeSpawnedItemActor({ rowName = "SpearPebblet", stackSize = 1, maxStack = 1, canStack = false })
    simulateAddItem(pHost.InventoryComponent, spearItem, true)
    assertEq(getInvTotal(pHost.InventoryComponent, "SpearPebblet"), 1, "不可堆叠武器装备严禁翻倍")

    simulateAddItem(pHost.InventoryComponent, "BerryChunk", 2, false)
    assertEq(getInvTotal(pHost.InventoryComponent, "BerryChunk"), 2, "bIsNewItem=false 内部入包必须严格 1 倍")

    -- 6. 箱子转移（ServerTransferItemFrom）、合成产出（ServerCraftRecipe）与建筑/烤肉架/储物箱直接交互 -> 严格 1 倍
    transferFromHook.pre()
    simulateAddItem(pHost.InventoryComponent, "AcornTop", 3, true)
    transferFromHook.post()
    assertEq(getInvTotal(pHost.InventoryComponent, "AcornTop"), 3, "从储物箱/背包转移物品严禁翻倍")

    craftHook.pre()
    simulateAddItem(pHost.InventoryComponent, "Rope", 2, true)
    craftHook.post()
    assertEq(getInvTotal(pHost.InventoryComponent, "Rope"), 2, "工作台/背包合成产出物品严禁翻倍")

    local chestObj = makeUObject("StorageBuilding", "BP_Storage_Big_C_1", {
        IsA = function(_, clsOrPath)
            return clsOrPath == "/Script/Maine.Building"
                or (type(clsOrPath) == "table" and clsOrPath._classPath == "/Script/Maine.Building")
        end,
    })
    pHost.InteractableInRange = { ObjectPointer = chestObj }
    interactHook.pre({ get = function() return pHost end })
    simulateAddItem(pHost.InventoryComponent, "AcornShell", 1, true)
    interactHook.post({ get = function() return pHost end })
    assertEq(getInvTotal(pHost.InventoryComponent, "AcornShell"), 1, "从储物箱/烤肉架/晾干架交互直接拿取物品严禁翻倍")
end)

runCase("L15: 多人联机客机 M 地图本地多源扫描（乳牙全队共享 + 全图植被 + 客机可见实体 + 独立追踪）", function()
    buildWorld({ worldTag = "F_ClientMap", isHost = false })
    -- 模拟客机端 LODActors 为空（Grounded 原生服务端独占行为）
    world.lods = {}
    world.gs.LODActorManagerComponent.LODActors = world.lods
    -- 模拟游戏原生全队同步的乳牙（普通 + 高级）
    world.gs.TrackedCollectibles = {
        { Type = 2, State = 0, bHiddenForThisNewGameLoop = 0, WorldPos = { X = 1100, Y = 2200, Z = 100 } },
        { Type = 3, State = 0, bHiddenForThisNewGameLoop = 0, WorldPos = { X = -3300, Y = 4400, Z = -200 } },
    }
    -- 模拟客机网络相关性范围内已加载的采集点、活体生物、已死尸体(应排除)、CDO(应排除)、散落物、科学点与宝箱
    local clientAcorn = makeUObject("BP_Acorn_C", "AR_00:PersistentLevel.BP_Acorn_C_1", {
        K2_GetActorLocation = function() return { X = 2000, Y = 3000, Z = 50 } end,
        LootComponent = makeUObject("LootComponent", "LC_ClientAcorn", {
            Items = { { Type = 0, Count = 2, ItemData = { RowName = makeFName("AcornShell") } } },
        }),
    })
    local clientAcornCdo = makeUObject("BP_Acorn_C", "Default__BP_Acorn_C", {
        K2_GetActorLocation = function() return { X = 10, Y = 10, Z = 10 } end,
    })
    local clientSpiderAlive = makeUObject("BP_Spider_Wolf_C", "AR_00:PersistentLevel.BP_Spider_Wolf_C_1", {
        K2_GetActorLocation = function() return { X = 5000, Y = 6000, Z = 80 } end,
        HealthComponent = makeUObject("HealthComponent", "HC_Alive", { IsDead = function() return false end }),
    })
    local clientSpiderDead = makeUObject("BP_Spider_Wolf_C", "AR_00:PersistentLevel.BP_Spider_Wolf_C_Dead", {
        K2_GetActorLocation = function() return { X = 5100, Y = 6100, Z = 80 } end,
        HealthComponent = makeUObject("HealthComponent", "HC_Dead", { IsDead = function() return true end }),
    })
    local clientMintItem = makeSpawnedItemActor({ rowName = "FoodMint", x = 7000, y = 8000, z = 40 })
    local clientSciOrb = makeUObject("ScienceCollectable", "AR_00:PersistentLevel.BP_RawScience_1", {
        K2_GetActorLocation = function() return { X = 9000, Y = 1000, Z = 200 } end,
    })
    local clientChest = makeLootBag({
        id = "OminentChestClient", bagType = 0, itemCount = 3,
        fullName = "BP_Ominent_Chest_C_1", x = -4000, y = -5000, z = -100,
    })
    clientChest._className = "BP_Ominent_Chest_C"

    world.harvestNodes = { clientAcorn, clientAcornCdo }
    world.creatures = { clientSpiderAlive, clientSpiderDead }
    world.spawnedItems = { clientMintItem }
    world.scienceOrbs = { clientSciOrb }
    world.loadedBags = { clientChest }

    -- 模拟客机本机独立勾选追踪列表并打开 M 地图
    local mapPanelMock = makeUObject("MapPanelWidget", "MapPanelClient", {
        MinBounds = { X = -80000, Y = -80000 },
        MaxBounds = { X = 80000, Y = 80000 },
        TextureSize = { X = 2048, Y = 2048 },
        CollectibleCanvas = makeUObject("CanvasPanel", "CollectibleCanvasClient"),
        MapBorder = makeUObject("Border", "MapBorderClient"),
        PlayerCanvas = makeUObject("CanvasPanel", "PlayerCanvasClient", {
            GetChildrenCount = function() return 0 end,
        }),
    })
    local rootWinMock = makeUObject("InGameMenuWidget", "UI_InGameMenuClient", {
        Map = makeUObject("UI_Map", "UI_Map_Client", { Active = true, MapPanel = mapPanelMock }),
    })
    gameInstanceMock.WidgetManager = makeUObject("WidgetManager", "WM_Client", {
        GetTopWindow = function() return rootWinMock end,
        WindowStack = { rootWinMock },
    })

    writeJsonFile(modDataDir .. "\\config.json", {
        showMilkMolars = true, showMegaMilkMolars = true,
        trackedIds = { "node:Acorn", "creature:Spider_Wolf", "item:FoodMint", "special:RawScience", "special:OminentChest" },
    })
    stepTick(1.0)
    stepTick(3.0)
    stepTick(0.5)

    local cat = readJsonFile(modDataDir .. "\\catalog.json")
    assertTrue(cat ~= nil and #cat >= 5, "客机本地多源扫描应产出采集点/生物/散落物/科学点/宝箱目录")
    local catById = {}
    for _, e in ipairs(cat) do catById[e.id] = e end
    assertEq(catById["node:Acorn"] and catById["node:Acorn"].count, 1, "客机目录应包含 1 处橡果采集点并排除 CDO")
    assertEq(catById["creature:Spider_Wolf"] and catById["creature:Spider_Wolf"].count, 1, "客机目录应仅包含存活狼蛛并过滤死尸")
    assertEq(catById["item:FoodMint"] and catById["item:FoodMint"].count, 1, "客机目录应包含薄荷散落物")
    assertEq(catById["special:RawScience"] and catById["special:RawScience"].count, 1, "客机目录应包含原始科学点")
    assertEq(catById["special:OminentChest"] and catById["special:OminentChest"].count, 1, "客机目录应包含非空 Ominent 宝箱")

    local mapLive = readJsonFile(modDataDir .. "\\map_live.json")
    assertTrue(mapLive ~= nil and mapLive.mapOpen == true and mapLive.pins ~= nil, "客机打开 M 地图应输出实时标点")
    local pinIds = {}
    for _, p in ipairs(mapLive.pins) do pinIds[p.id] = (pinIds[p.id] or 0) + 1 end
    assertEq(pinIds["__molar"], 1, "客机应显示全队共享普通乳牙")
    assertEq(pinIds["__megamolar"], 1, "客机应显示全队共享高级乳牙")
    assertEq(pinIds["node:Acorn"], 1, "客机勾选橡果后 M 地图必须显示标点")
    assertEq(pinIds["creature:Spider_Wolf"], 1, "客机勾选狼蛛后 M 地图必须显示标点")
    assertEq(pinIds["item:FoodMint"], 1, "客机勾选薄荷后 M 地图必须显示标点")
    assertEq(pinIds["special:RawScience"], 1, "客机勾选科学点后 M 地图必须显示标点")
    assertEq(pinIds["special:OminentChest"], 1, "客机勾选宝箱后 M 地图必须显示标点")

    -- 清空客机本机 trackedIds：独立追踪标点立刻消失，但全队共享乳牙保留
    writeJsonFile(modDataDir .. "\\config.json", {
        showMilkMolars = true, showMegaMilkMolars = true,
        trackedIds = {},
    })
    stepTick(1.0)
    stepTick(0.6)
    local mapLiveCleared = readJsonFile(modDataDir .. "\\map_live.json")
    local clearedIds = {}
    for _, p in ipairs(mapLiveCleared.pins) do clearedIds[p.id] = (clearedIds[p.id] or 0) + 1 end
    assertEq(clearedIds["__molar"], 1, "清空自由追踪后共享普通乳牙仍应显示")
    assertEq(clearedIds["node:Acorn"], nil, "清空本机 trackedIds 后橡果标点应消失")
    assertEq(clearedIds["creature:Spider_Wolf"], nil, "清空本机 trackedIds 后狼蛛标点应消失")

    rootWinMock.Map.Active = false
    stepTick(0.5)
    gameInstanceMock.WidgetManager = nil
end)

--- 辅助：构造模拟 DataTable（支持 ForEachRow）
local function makeMockDataTable(name, rows)
    return makeUObject("DataTable", name, {
        ForEachRow = function(_, cb)
            for _, pair in ipairs(rows) do
                cb(pair[1], pair[2])
            end
        end,
    })
end

runCase("L16: 原版热区防闪退与真实自然资源过滤（直传纯 Lua 表，武器/护甲/食谱严禁误标 surveyable）", function()
    local allItemsTbl = makeMockDataTable("DT_AllItems", {
        { "FoodMint", { bWasCut = 0, ItemType = 0, LocalizedDisplayName = { zh = "薄荷糖碎片" } } },
        { "Clay", { bWasCut = 0, ItemType = 0, LocalizedDisplayName = { zh = "黏土" } } },
        { "BeeFuzz", { bWasCut = 0, ItemType = 0, LocalizedDisplayName = { zh = "蜜蜂绒毛" } } },
        { "SwordLarva", { bWasCut = 0, ItemType = 0, LocalizedDisplayName = { zh = "幼虫匕首" } } },
        { "ChestBee", { bWasCut = 0, ItemType = 0, LocalizedDisplayName = { zh = "蜜蜂护肩" } } },
        { "MealTier1Larvagna", { bWasCut = 0, ItemType = 0, LocalizedDisplayName = { zh = "千虫面" } } },
    })
    local harvestNodesTbl = makeMockDataTable("DT_HarvestNodes", {
        { "Rock_Clay", { DisplayName = { zh = "黏土块" } } },
        { "Food_Mint", { DisplayName = { zh = "薄荷糖" } } },
    })
    local charsTbl = makeMockDataTable("DT_Characters", {
        { "Bee", { CharacterName = { zh = "蜜蜂" } } },
        { "Larva", { CharacterName = { zh = "幼虫" } } },
        { "Ant_Black", { CharacterName = { zh = "黑工蚁" } } },
        { "Ant_Soldier_Black", { CharacterName = { zh = "黑兵蚁" } } },
        { "Ant", { CharacterName = { zh = "红工蚁" } } },
    })
    local bestiaryTbl = makeMockDataTable("DT_Bestiary", {
        { "Bee", { Creature = makeSoftObjectPtrUserdata("/Game/Blueprints/Creatures/Bee/BP_Bee.BP_Bee_C", "000001D82641E4D8") } },
        { "Larva", { Creature = makeSoftObjectPtrUserdata("None", "000001D82641FFFF") } },
        { "Ant_Black", { Creature = makeSoftObjectPtrUserdata("/Game/Blueprints/Creatures/Ant/BP_Ant_Black.BP_Ant_Black_C", "000001D82641A001") } },
    })
    gameInstanceMock.GlobalTableData = makeUObject("GlobalTableData", "GTD", {
        AllItemsTable = allItemsTbl,
        HarvestNodesTable = harvestNodesTbl,
        CharactersTable = charsTbl,
        BestiaryTable = bestiaryTbl,
    })

    buildWorld({ worldTag = "G_SurveyFix", isHost = true })
    stepTick(1.0)
    stepTick(3.0)

    local cat = readJsonFile(modDataDir .. "\\catalog.json")
    local catById = {}
    for _, e in ipairs(cat) do catById[e.id] = e end
    assertEq(catById["item:FoodMint"] and catById["item:FoodMint"].surveyable, true, "天然资源薄荷糖必须标记 surveyable=true")
    assertEq(catById["item:Clay"] and catById["item:Clay"].surveyable, true, "天然资源黏土必须标记 surveyable=true")
    assertEq(catById["item:SwordLarva"], nil, "非自然资源武器幼虫匕首(ItemType=0)严禁再误标 surveyable 进入扫描目录")
    assertEq(catById["item:ChestBee"], nil, "非自然资源护甲蜜蜂护肩(ItemType=0)严禁再误标 surveyable 进入扫描目录")
    assertEq(catById["item:MealTier1Larvagna"], nil, "非自然资源料理千虫面(ItemType=0)严禁再误标 surveyable 进入扫描目录")

    -- 点击「原版热区(全队)」：若误走 DataTableArrayToNetCrc mock 将直接抛错失败
    sendAction("survey_item", "FoodMint")
    stepTick(1.0)
    local ps = world.pc.PlayerState
    assertEq(#ps._surveyedHandles, 1, "应成功调用一次 ServerSetSurveyedResource 且不闪退")
    assertEq(ps._surveyedHandles[1].DataTable, allItemsTbl, "传入 ServerSetSurveyedResource 的纯 Lua 表 DataTable 必须匹配")
    assertEq(ps._surveyedHandles[1].RowName:ToString(), "FoodMint", "传入 ServerSetSurveyedResource 的 RowName 必须为 FoodMint")
    assertEq(ps._surveyVisible, true, "开启原版热区后必须自动设 SetResourceSurveyVisible(true)")
    local st = readJsonFile(modDataDir .. "\\status.json")
    assertEq(st.surveyedItemName, "薄荷糖碎片", "status.json 应回显当前扫描中的官方中文资源名")
end)

runCase("L17: 联机客机静态图鉴补全（蜜蜂/幼虫/黑工蚁/矿点全可见，预勾选后进入同步范围自动匹配变体亮标）", function()
    buildWorld({ worldTag = "H_ClientCatalog", isHost = false })
    world.lods = {}
    world.gs.LODActorManagerComponent.LODActors = world.lods
    -- 初始远离所有生物与采集点（客机同步范围内 0 个生物和 0 个矿点）
    world.creatures = {}
    world.harvestNodes = {}

    local mapPanelMock = makeUObject("MapPanelWidget", "MapPanelC17", {
        MinBounds = { X = -80000, Y = -80000 },
        MaxBounds = { X = 80000, Y = 80000 },
        TextureSize = { X = 2048, Y = 2048 },
        CollectibleCanvas = makeUObject("CanvasPanel", "CC17"),
        MapBorder = makeUObject("Border", "MB17"),
        PlayerCanvas = makeUObject("CanvasPanel", "PC17", { GetChildrenCount = function() return 0 end }),
    })
    local rootWinMock = makeUObject("InGameMenuWidget", "UI_InGameMenuC17", {
        Map = makeUObject("UI_Map", "UI_Map_C17", { Active = true, MapPanel = mapPanelMock }),
    })
    gameInstanceMock.WidgetManager = makeUObject("WidgetManager", "WM_C17", {
        GetTopWindow = function() return rootWinMock end,
        WindowStack = { rootWinMock },
    })

    writeJsonFile(modDataDir .. "\\config.json", {
        trackedIds = { "creature:Bee", "creature:Larva", "creature:Ant_Black", "node:Rock_Clay" },
    })
    stepTick(1.0)
    stepTick(3.0)
    stepTick(0.5)

    local cat = readJsonFile(modDataDir .. "\\catalog.json")
    local catById = {}
    for _, e in ipairs(cat) do catById[e.id] = e end
    assertTrue(catById["creature:Bee"] ~= nil and catById["creature:Bee"].name == "蜜蜂", "客机目录必须包含静态图鉴生物：蜜蜂")
    assertTrue(catById["creature:Larva"] ~= nil and catById["creature:Larva"].name == "幼虫", "客机目录必须包含静态图鉴生物：幼虫")
    assertTrue(catById["creature:Ant_Black"] ~= nil and catById["creature:Ant_Black"].name == "黑工蚁", "客机目录必须包含静态图鉴生物：黑工蚁（绝不能误译成红工蚁）")
    assertTrue(catById["node:Rock_Clay"] ~= nil and catById["node:Rock_Clay"].name == "黏土块", "客机目录必须包含静态采集点：黏土块")
    assertEq(catById["creature:Bee"].surveyable, false, "生物词条不得错误标记原版热区按钮")

    -- 玩家走向野餐桌/黑蚁巢/黏土区：
    --   - 黑工蚁同时出现 Ant_Black_UpperDeck + Ant_HillWorker_Black（非前缀命名变体），且混入黑兵蚁 Ant_Soldier_Black（不得误命中）
    --   - 黏土块同时出现基础 Rock_Clay + 变体 Rock_Clay_A（两者都必须显示，不可因基础桶非空而跳过变体）
    --   - 蜜蜂出现 Bee_HiveWorker（刷新后目录中 creature:Bee 计数必须同步更新为 1 而非继续显示 0）
    world.creatures = {
        makeUObject("BP_Bee_HiveWorker_C", "AR:Bee_1", { K2_GetActorLocation = function() return { X = 3100, Y = 4100, Z = 200 } end }),
        makeUObject("BP_Larva_Burrow_C", "AR:Larva_1", { K2_GetActorLocation = function() return { X = 3200, Y = 4200, Z = 50 } end }),
        makeUObject("BP_Ant_Black_UpperDeck_C", "AR:BlackAnt_1", { K2_GetActorLocation = function() return { X = 3300, Y = 4300, Z = 80 } end }),
        makeUObject("BP_Ant_HillWorker_Black_C", "AR:BlackAnt_2", { K2_GetActorLocation = function() return { X = 3350, Y = 4350, Z = 80 } end }),
        makeUObject("BP_Ant_Soldier_Black_C", "AR:BlackSoldier_1", { K2_GetActorLocation = function() return { X = 3390, Y = 4390, Z = 80 } end }),
    }
    world.harvestNodes = {
        makeUObject("BP_Rock_Clay_C", "AR:Clay_Base", { K2_GetActorLocation = function() return { X = 3400, Y = 4400, Z = 10 } end }),
        makeUObject("BP_Rock_Clay_A_C", "AR:Clay_VarA", { K2_GetActorLocation = function() return { X = 3450, Y = 4450, Z = 10 } end }),
    }
    stepTick(2.0) -- 超过 1.8 秒节流期触发 M 地图自动刷新（保持 M 地图持续开启，不手动点刷新）

    local mapLive = readJsonFile(modDataDir .. "\\map_live.json")
    local pinIds = {}
    for _, p in ipairs(mapLive.pins) do pinIds[p.id] = (pinIds[p.id] or 0) + 1 end
    assertEq(pinIds["creature:Bee"], 1, "客机预勾选蜜蜂后，进入同步范围的 Bee_HiveWorker 应自动亮标")
    assertEq(pinIds["creature:Larva"], 1, "客机预勾选幼虫后，进入同步范围的 Larva_Burrow 应自动亮标")
    assertEq(pinIds["creature:Ant_Black"], 2, "客机预勾选黑工蚁后，Ant_Black_UpperDeck 与 Ant_HillWorker_Black 必须 2/2 全部亮标且不误含黑兵蚁")
    assertEq(pinIds["node:Rock_Clay"], 2, "客机预勾选黏土块后，基础 Rock_Clay 与变体 Rock_Clay_A 同时出现必须 2/2 全部亮标")

    -- 地图自动刷新同步验收：无需手动点击 refresh_catalog，catalog.json 计数必须与地图实时标点同步更新
    local catAuto = readJsonFile(modDataDir .. "\\catalog.json")
    local catAutoById = {}
    for _, e in ipairs(catAuto) do catAutoById[e.id] = e end
    assertEq(catAutoById["creature:Bee"] and catAutoById["creature:Bee"].count, 1, "保持 M 地图打开自动刷新时，蜜蜂列表计数应立即同步为 1（不可滞后停在 0）")
    assertEq(catAutoById["creature:Ant_Black"] and catAutoById["creature:Ant_Black"].count, 2, "保持 M 地图打开自动刷新时，黑工蚁基础词条计数应自动汇总为 2")
    assertEq(catAutoById["creature:Ant_Black_UpperDeck"] and catAutoById["creature:Ant_Black_UpperDeck"].count, 1, "具体变体 Ant_Black_UpperDeck 计数应为自身 1 处而非误汇总同种变体")
    assertEq(catAutoById["node:Rock_Clay"] and catAutoById["node:Rock_Clay"].count, 2, "保持 M 地图打开自动刷新时，黏土块基础词条计数应自动汇总为 2")
    assertEq(catAutoById["node:Rock_Clay_A"] and catAutoById["node:Rock_Clay_A"].count, 1, "具体变体 Rock_Clay_A 计数应为自身 1 处")

    -- 基础生物/采集点与具体变体同时勾选（正向顺序与反向顺序均严禁重复标点）：
    -- 场内仅 2 只黑工蚁 + 2 处黏土，同时勾选基础项与变体项，地图必须严格输出 2 只黑工蚁(2 处不同坐标)与 2 处黏土(2 处不同坐标)
    local function verifyNoDupBaseAndVariant(orderDesc, trackedOrder)
        writeJsonFile(modDataDir .. "\\config.json", { trackedIds = trackedOrder })
        stepTick(1.0)
        stepTick(0.6)
        local ml = readJsonFile(modDataDir .. "\\map_live.json")
        local antPins, clayPins = {}, {}
        local antPosSet, clayPosSet = {}, {}
        for _, p in ipairs(ml.pins) do
            local pk = string.format("%.0f_%.0f", p.x, p.y)
            if p.id == "creature:Ant_Black" or p.id == "creature:Ant_Black_UpperDeck" then
                table.insert(antPins, p)
                antPosSet[pk] = (antPosSet[pk] or 0) + 1
            elseif p.id == "node:Rock_Clay" or p.id == "node:Rock_Clay_A" then
                table.insert(clayPins, p)
                clayPosSet[pk] = (clayPosSet[pk] or 0) + 1
            end
        end
        assertEq(#antPins, 2, orderDesc .. ": 同时勾选黑工蚁与 Ant_Black_UpperDeck 时仅应输出 2 个标点（绝不把 Ant_HillWorker_Black 重复画成 3 个）")
        local uniqueAntPos = 0
        for _, cnt in pairs(antPosSet) do
            assertEq(cnt, 1, orderDesc .. ": 同一黑工蚁坐标严禁重复叠点")
            uniqueAntPos = uniqueAntPos + 1
        end
        assertEq(uniqueAntPos, 2, orderDesc .. ": 2 个黑工蚁标点必须对应 2 个不同位置")
        assertEq(#clayPins, 2, orderDesc .. ": 同时勾选黏土块与 Rock_Clay_A 时仅应输出 2 个标点")
        local uniqueClayPos = 0
        for _, cnt in pairs(clayPosSet) do
            assertEq(cnt, 1, orderDesc .. ": 同一黏土坐标严禁重复叠点")
            uniqueClayPos = uniqueClayPos + 1
        end
        assertEq(uniqueClayPos, 2, orderDesc .. ": 2 个黏土标点必须对应 2 个不同位置")
    end

    verifyNoDupBaseAndVariant("正向勾选(基础+变体)", {
        "creature:Ant_Black", "creature:Ant_Black_UpperDeck", "node:Rock_Clay", "node:Rock_Clay_A",
    })
    verifyNoDupBaseAndVariant("反向勾选(变体+基础)", {
        "creature:Ant_Black_UpperDeck", "creature:Ant_Black", "node:Rock_Clay_A", "node:Rock_Clay",
    })

    -- 生物离开同步范围后保持 M 地图打开，等待自动刷新 -> 列表计数自动回落为 0
    world.creatures = {}
    stepTick(2.0)
    local catAfterLeave = readJsonFile(modDataDir .. "\\catalog.json")
    local catLeaveById = {}
    for _, e in ipairs(catAfterLeave) do catLeaveById[e.id] = e end
    assertEq(catLeaveById["creature:Bee"] and catLeaveById["creature:Bee"].count, 0, "蜜蜂离开范围后自动刷新目录计数应同步回落为 0")

    rootWinMock.Map.Active = false
    stepTick(0.5)
    gameInstanceMock.WidgetManager = nil
end)

runCase("L18: 免费制作修复回归（freeCraftEnabled=true 令 bRecipesRequireIngredients 真正变为 false 并可无损还原）", function()
    local gmsFree = buildWorld({ worldTag = "I_FreeCraft", isHost = true })
    assertEq(gmsFree.bRecipesRequireIngredients, true, "原版初始 bRecipesRequireIngredients 应为 true")

    writeJsonFile(modDataDir .. "\\config.json", {
        freeCraftEnabled = true,
        instantBuildEnabled = false,
        unlockAllRecipes = false,
    })
    stepTick(1.0)
    assertEq(gmsFree.bRecipesRequireIngredients, false, "开启 freeCraftEnabled 后 bRecipesRequireIngredients 必须严格变为 false（修复 Lua and false or 缺陷）")
    assertEq(world.customModeCalls, 0, "开启免费制作严禁切换自定义模式")

    writeJsonFile(modDataDir .. "\\config.json", {
        freeCraftEnabled = false,
    })
    stepTick(1.0)
    assertEq(gmsFree.bRecipesRequireIngredients, true, "关闭 freeCraftEnabled 后 bRecipesRequireIngredients 必须精准还原为 true")
end)

runCase("L19: 全路径入包倍率扩展回归（NotifySwapped直拾/砍伐、无交互直拾、自动装备、多件堆、超堆叠溢出与 OnDeath 搬运嵌套）", function()
    local _, _, pHost = buildWorld({ worldTag = "J_FullMult", isHost = true })
    pHost.HasAuthority = function() return true end

    writeJsonFile(modDataDir .. "\\config.json", {
        harvestEnabled = true, harvestMultiplier = 4,
        harvestAffectHauling = true, harvestAffectPickup = true,
    })
    stepTick(1.0)
    stepTick(3.0)

    local swapHook = capturedHooks["/Script/Maine.SpawnedItem:NotifySwapped"]
    local onDeathHook = capturedHooks["/Script/Maine.LootComponent:OnDeath"]
    local spawnLootHook = capturedHooks["/Script/Maine.LootComponent:SpawnLoot"]
    assertTrue(swapHook ~= nil and onDeathHook ~= nil and spawnLootHook ~= nil,
        "必须注册 SpawnedItem:NotifySwapped 与 LootComponent:OnDeath/SpawnLoot Hook")

    -- 1. 无 ServerHandleInteract 的接触/延迟动画直拾 + NotifySwapped(bFromDamage=false)
    local fiberActor, fiberItem = makeSpawnedItemActor({ rowName = "PlantFiber", preplacedType = 0 })
    swapHook.pre({ get = function() return fiberActor end }, nil, { get = function() return false end })
    simulateAddItem(pHost.InventoryComponent, fiberItem, true)
    assertEq(getInvTotal(pHost.InventoryComponent, "PlantFiber"), 4, "开启自然直拾时 NotifySwapped(bFromDamage=false) 植物纤维直拾应变为 4 个")

    -- 2. 关闭 harvestAffectPickup：NotifySwapped(bFromDamage=false) 保持 1 倍，但砍伐产生 NotifySwapped(bFromDamage=true) 仍走 4 倍！
    writeJsonFile(modDataDir .. "\\config.json", {
        harvestEnabled = true, harvestMultiplier = 4,
        harvestAffectHauling = true, harvestAffectPickup = false,
    })
    stepTick(1.0)

    local fiberActor2, fiberItem2 = makeSpawnedItemActor({ rowName = "PlantFiber", preplacedType = 0 })
    swapHook.pre({ get = function() return fiberActor2 end }, nil, { get = function() return false end })
    simulateAddItem(pHost.InventoryComponent, fiberItem2, true)
    assertEq(getInvTotal(pHost.InventoryComponent, "PlantFiber"), 5, "关闭自然直拾后 NotifySwapped(bFromDamage=false) 仅 +1(4->5)")

    local cloverActor, cloverItem = makeSpawnedItemActor({ rowName = "CloverLeaf", preplacedType = 0 })
    swapHook.pre({ get = function() return cloverActor end }, nil, { get = function() return true end })
    simulateAddItem(pHost.InventoryComponent, cloverItem, true)
    assertEq(getInvTotal(pHost.InventoryComponent, "CloverLeaf"), 4, "关闭自然直拾后砍伐掉落(bFromDamage=true) 仍按 4 倍入包")

    -- 3. 自动装备鹅卵石验证：AddItem Post-Hook 必须在 TryPickupItem 调用 EquipItem 前把 itemObj.StackSize 自身拉高到 4
    local _, autoEquipPebble = makeSpawnedItemActor({ rowName = "Pebblet", preplacedType = 0, stackSize = 1, maxStack = 10 })
    simulateAddItem(pHost.InventoryComponent, autoEquipPebble, true)
    assertEq(autoEquipPebble.StackSize, 4, "自动装备类物品(鹅卵石/箭矢)在 AddItem 返回时其自身 StackSize 必须已放大为 4")

    -- 4. 多件自然掉落堆（StackSize=2，4 倍 -> 8）
    local _, multiSap = makeSpawnedItemActor({ rowName = "Sap", preplacedType = 0, stackSize = 2, maxStack = 50 })
    simulateAddItem(pHost.InventoryComponent, multiSap, true)
    assertEq(getInvTotal(pHost.InventoryComponent, "Sap"), 8, "多件自然掉落堆(2件x4倍)应精确入包 8 个")

    -- 5. 超出单组堆叠上限（maxStack=10, 倍率=15x）：原格补满 10 + 自动调用 ServerCreateAndAddItem 溢出新格 5（总计 15，零递归）
    writeJsonFile(modDataDir .. "\\config.json", {
        harvestEnabled = true, harvestMultiplier = 15,
        harvestAffectHauling = true, harvestAffectPickup = true,
    })
    stepTick(1.0)
    local _, overflowClay = makeSpawnedItemActor({ rowName = "Clay", preplacedType = 0, stackSize = 1, maxStack = 10 })
    simulateAddItem(pHost.InventoryComponent, overflowClay, true)
    assertEq(getInvTotal(pHost.InventoryComponent, "Clay"), 15, "超单组堆叠上限(1x15, maxStack=10)应自动溢出到空槽总计 15 个且零递归")

    -- 6. OnDeath 内部嵌套触发 SpawnLoot：只缩放 1 次封顶 12 并精准还原为原版 4
    local stemEntry = { Type = 0, Count = 4, ItemData = { RowName = makeFName("WeedStem") } }
    local lcWeed = makeUObject("LootComponent", "LC_Weed_Nest", {
        GetOuter = function() return makeUObject("HarvestNode", "BP_Dandelion_C_1") end,
        Items = { stemEntry },
    })
    onDeathHook.pre({ get = function() return lcWeed end })
    assertEq(stemEntry.Count, 12, "OnDeath 期间杂草茎应缩放封顶 12")
    spawnLootHook.pre({ get = function() return lcWeed end })
    assertEq(stemEntry.Count, 12, "嵌套 SpawnLoot 不得二次叠加")
    spawnLootHook.post({ get = function() return lcWeed end })
    assertEq(stemEntry.Count, 12, "内层 SpawnLoot 结束时不得提前还原外层 OnDeath 缩放")
    onDeathHook.post({ get = function() return lcWeed end })
    assertEq(stemEntry.Count, 4, "最外层 OnDeath 结束后必须精准还原为原版 4")
end)

runCase("L20: 一键建成未完工蓝图真实实现（ABuilding:SetUnderConstruction 状态 4->1 + 临时自动建成还原 + 客机拦截）", function()
    local gmsBld = buildWorld({ worldTag = "K_BuildAll", isHost = true })
    local function makeMockBuilding(name, state)
        local b = makeUObject("Building", name, {
            BuildingState = state,
            GameModeManagerComponent = nil,
            _onGameModeCalls = 0,
            _setUnderCalls = 0,
            IsUnderConstruction = function(self) return self.BuildingState == 4 end,
            IsBuilt = function(self) return self.BuildingState == 1 end,
            OnGameModeChanged = function(self)
                self._onGameModeCalls = self._onGameModeCalls + 1
                self.GameModeManagerComponent = world.gs.SurvivalModeManagerComponent
            end,
            SetUnderConstruction = function(self)
                self._setUnderCalls = self._setUnderCalls + 1
                if gmsBld.bAutoCompleteBuildings == true and self.BuildingState == 4 then
                    self.BuildingState = 1
                end
            end,
        })
        return b
    end

    local bp1 = makeMockBuilding("BP_Workbench_C_1", 4)
    local bp2 = makeMockBuilding("BP_GrassWall_C_2", 4)
    local alreadyBuilt = makeMockBuilding("BP_Storage_C_3", 1)
    local cdoBld = makeMockBuilding("Default__BP_Workbench_C", 4)
    world.buildings = { bp1, bp2, alreadyBuilt, cdoBld }

    writeJsonFile(modDataDir .. "\\config.json", { instantBuildEnabled = false })
    stepTick(1.0)
    assertEq(gmsBld.bAutoCompleteBuildings, false, "未开启秒建时 bAutoCompleteBuildings 初始为 false")

    sendAction("build_all_blueprints")
    stepTick(1.0)
    assertEq(bp1.BuildingState, 1, "未完工蓝图 1 应通过 SetUnderConstruction 建成(4->1)")
    assertEq(bp2.BuildingState, 1, "未完工蓝图 2 应通过 SetUnderConstruction 建成(4->1)")
    assertEq(alreadyBuilt._setUnderCalls, 0, "已建成的建筑不应被重复调用 SetUnderConstruction")
    assertEq(cdoBld._setUnderCalls, 0, "蓝图 CDO 严禁被触碰")
    assertEq(gmsBld.bAutoCompleteBuildings, false, "未长期开启秒建时，一键建成后必须还原 bAutoCompleteBuildings=false")
    local stHost = readJsonFile(modDataDir .. "\\status.json")
    assertContains(stHost.lastMessage, "2 个未完工建筑蓝图", "顶部状态栏应准确回报建成了 2 个蓝图")

    -- 客机端触发必须被权限拦截
    buildWorld({ worldTag = "K_BuildAll_Client", isHost = false })
    world.buildings = { makeMockBuilding("BP_Wall_Client_1", 4) }
    sendAction("build_all_blueprints")
    stepTick(1.0)
    assertEq(world.buildings[1].BuildingState, 4, "客机严禁修改未完工蓝图")
    local stCli = readJsonFile(modDataDir .. "\\status.json")
    assertContains(stCli.lastMessage, "仅房主可执行", "客机点击一键建成应返回明确权限提示")
end)

runCase("L21: 批量 actions.json 队列按序全量执行 + ULootBagLODActor:GetOwnerPlayerGuid 兜底找回", function()
    local gmsQ, _, pHostQ = buildWorld({ worldTag = "L_BatchQueue", isHost = true })
    local bpQ = makeUObject("Building", "BP_Chest_Q_1", {
        BuildingState = 4,
        SetUnderConstruction = function(self)
            if gmsQ.bAutoCompleteBuildings == true then self.BuildingState = 1 end
        end,
    })
    world.buildings = { bpQ }

    -- 单次写入含 2 条指令的批量队列（模拟 0.6s 内连续快速点击两个按钮），确认单次 tick 内两条指令全部按序执行不丢失
    actionSeq = actionSeq + 1
    local seq1 = actionSeq
    actionSeq = actionSeq + 1
    local seq2 = actionSeq
    writeJsonFile(modDataDir .. "\\actions.json", {
        actions = {
            { seq = seq1, type = "activate_surveyors", payload = "" },
            { seq = seq2, type = "build_all_blueprints", payload = "" },
        },
    })
    stepTick(1.0)
    assertEq(world.gs.ResourceSurveyComponent._activateCalls, 1, "批量队列第 1 条 activate_surveyors 必须执行")
    assertEq(bpQ.BuildingState, 1, "批量队列第 2 条 build_all_blueprints 必须同时执行且不丢失")

    -- 重放旧序列号队列 -> 严格去重不重复执行
    writeJsonFile(modDataDir .. "\\actions.json", {
        actions = { { seq = seq1, type = "activate_surveyors", payload = "" } },
    })
    stepTick(1.0)
    assertEq(world.gs.ResourceSurveyComponent._activateCalls, 1, "已消费的旧序列号不得重复执行")

    -- 验证 ULootBagLODActor 在 ProxyActor 为空时通过 GetOwnerPlayerGuid() 兜底成功找回
    local bagFallback = makeLootBag({
        id = "HostFallbackGuid", bagType = 1, itemCount = 2,
        ownerGuid = pHostQ.PlayerGuid, ownerName = "",
        x = -50000, y = -50000, z = 100,
    })
    local lodFallback = makeUnloadedLootBagLod(bagFallback, { actorClassName = "BP_Backpack_C" })
    lodFallback.ProxyActor = nil
    lodFallback.GetOwnerPlayerGuid = function() return pHostQ.PlayerGuid end
    world.lods = { lodFallback }
    world.gs.LODActorManagerComponent.LODActors = world.lods
    sendAction("recover_my_backpacks")
    stepTick(1.0)
    assertEq(bagFallback._movedCount, 1, "ProxyActor 为空但 GetOwnerPlayerGuid 匹配房主时应通过兜底成功找回背包")
end)

runCase("L22: 全量 RegisterHook 路径对照实机 SDK(Maine.hpp) 校核 + 控制器工作台制作与长按三入口防刷", function()
    -- 1. 校验关键实机 SDK 路径已准确注册，且不存在错误类名/虚构函数名
    assertTrue(capturedHooks["/Script/Maine.SurvivalPlayerController:ServerCraftRecipeAtBuilding"] ~= nil,
        "ServerCraftRecipeAtBuilding 必须注册在 SurvivalPlayerController")
    assertTrue(capturedHooks["/Script/Maine.SurvivalPlayerController:ServerCraftRecipeDataAtBuilding"] ~= nil,
        "ServerCraftRecipeDataAtBuilding 必须注册在 SurvivalPlayerController")
    assertEq(capturedHooks["/Script/Maine.SurvivalPlayerCharacter:ServerCraftRecipeAtBuilding"], nil,
        "禁止将 ServerCraftRecipeAtBuilding 误注册在 SurvivalPlayerCharacter")
    assertEq(capturedHooks["/Script/Maine.SurvivalPlayerCharacter:ServerHandleHoldInteract"], nil,
        "禁止注册 SDK 中不存在的 ServerHandleHoldInteract 总入口")
    assertTrue(capturedHooks["/Script/Maine.SurvivalPlayerCharacter:ServerHandleHoldInteractActor"] ~= nil,
        "必须注册 ServerHandleHoldInteractActor")
    assertTrue(capturedHooks["/Script/Maine.SurvivalPlayerCharacter:ServerHandleHoldInteractBuilding"] ~= nil,
        "必须注册 ServerHandleHoldInteractBuilding")
    assertTrue(capturedHooks["/Script/Maine.SurvivalPlayerCharacter:ServerHandleHoldInteractFoliage"] ~= nil,
        "必须注册 ServerHandleHoldInteractFoliage")

    -- 2. 若本机存在游戏导出的 Maine.hpp，逐条静态比对 capturedHooks 中全部 /Script/Maine.Class:Func 是否 100% 真实存在
    local sdkPath = "G:\\SteamLibrary\\steamapps\\common\\Grounded\\Maine\\Binaries\\Win64\\ue4ss\\CXXHeaderDump\\Maine.hpp"
    local fSdk = origIoOpen(sdkPath, "rb")
    if fSdk then
        local sdkMethods = {}
        local curCls = nil
        for line in fSdk:lines() do
            local cls = line:match("^class%s+[AU]([A-Za-z0-9_]+)%s*:")
            if cls then
                curCls = cls
                sdkMethods[curCls] = sdkMethods[curCls] or {}
            elseif curCls then
                local fn = line:match("^%s+void%s+([A-Za-z0-9_]+)%(")
                if fn then
                    sdkMethods[curCls][fn] = true
                end
            end
        end
        fSdk:close()

        local checkedCount = 0
        for hookPath, _ in pairs(capturedHooks) do
            local hCls, hFn = hookPath:match("^/Script/Maine%.([A-Za-z0-9_]+):([A-Za-z0-9_]+)$")
            assertTrue(hCls ~= nil and hFn ~= nil, "Hook 路径格式无效: " .. tostring(hookPath))
            assertTrue(sdkMethods[hCls] ~= nil and sdkMethods[hCls][hFn] == true,
                "Hook 在实机 SDK Maine.hpp 中不存在（路径错误或挂错类）: " .. hookPath)
            checkedCount = checkedCount + 1
        end
        assertTrue(checkedCount >= 30, "应校核全部已注册的 /Script/Maine.* Hook（实际=" .. tostring(checkedCount) .. "）")
    end

    -- 3. 功能验证：SurvivalPlayerController:ServerCraftRecipeAtBuilding 与 ServerHandleHoldInteractBuilding 均拦截 AddItem 为 1 倍；
    --    ServerHandleHoldInteractFoliage 受 harvestAffectPickup 独立控制
    local _, _, pHost22 = buildWorld({ worldTag = "M_SdkHooks", isHost = true })
    pHost22.HasAuthority = function() return true end
    writeJsonFile(modDataDir .. "\\config.json", {
        harvestEnabled = true, harvestMultiplier = 4,
        harvestAffectHauling = true, harvestAffectPickup = false,
    })
    stepTick(1.0)
    stepTick(3.0)

    local craftBldHook = capturedHooks["/Script/Maine.SurvivalPlayerController:ServerCraftRecipeAtBuilding"]
    craftBldHook.pre()
    simulateAddItem(pHost22.InventoryComponent, "SilkRope", 1, true)
    craftBldHook.post()
    assertEq(getInvTotal(pHost22.InventoryComponent, "SilkRope"), 1, "工作台/建筑加工制作(SurvivalPlayerController)产出严禁倍增")

    local holdBldHook = capturedHooks["/Script/Maine.SurvivalPlayerCharacter:ServerHandleHoldInteractBuilding"]
    holdBldHook.pre({ get = function() return pHost22 end })
    simulateAddItem(pHost22.InventoryComponent, "RoastedAphid", 1, true)
    holdBldHook.post({ get = function() return pHost22 end })
    assertEq(getInvTotal(pHost22.InventoryComponent, "RoastedAphid"), 1, "长按建筑交互(ServerHandleHoldInteractBuilding)拿取严禁倍增")

    local holdFolHook = capturedHooks["/Script/Maine.SurvivalPlayerCharacter:ServerHandleHoldInteractFoliage"]
    holdFolHook.pre({ get = function() return pHost22 end })
    simulateAddItem(pHost22.InventoryComponent, "PlantFiber", 1, true)
    holdFolHook.post({ get = function() return pHost22 end })
    assertEq(getInvTotal(pHost22.InventoryComponent, "PlantFiber"), 1, "关闭自然直拾时，长按植被直拾(ServerHandleHoldInteractFoliage)必须保持 1 倍")
end)

runCase("L23: 同株植物多条肩扛搬运物总上限封顶 12 根（原始 3+2、倍率 4x -> 总计 12 而非 20）且 Post-Hook 精准还原", function()
    buildWorld({ worldTag = "N_HaulCap", isHost = true })
    writeJsonFile(modDataDir .. "\\config.json", {
        harvestEnabled = true, harvestMultiplier = 4,
        harvestAffectHauling = true, harvestAffectPickup = true,
    })
    stepTick(1.0)
    stepTick(3.0)

    local spawnHook = capturedHooks["/Script/Maine.LootComponent:SpawnLoot"]
    local e1 = { Type = 0, Count = 3, ItemData = { RowName = makeFName("GrassPlank") } }
    local e2 = { Type = 0, Count = 2, ItemData = { RowName = makeFName("WeedStem") } }
    local eNormal = { Type = 0, Count = 2, ItemData = { RowName = makeFName("PlantFiber") } }
    local lcDual = makeUObject("LootComponent", "LC_DualHaul_Live", {
        GetOuter = function() return makeUObject("HarvestNode", "BP_TallWeed_C_99") end,
        Items = { e1, e2, eNormal },
    })

    spawnHook.pre({ get = function() return lcDual end })
    local sumDuring = e1.Count + e2.Count
    assertEq(sumDuring, 12, "同株两条搬运掉落(3+2 @ 4x)合计必须严格封顶 12 根（而非每条封顶得到 20）")
    assertTrue(e1.Count >= 3 and e2.Count >= 2, "各条搬运数量不得低于原版基准")
    assertEq(eNormal.Count, 2, "同组件内普通可入包物品仍须保持原版 1 倍")
    spawnHook.post({ get = function() return lcDual end })
    assertEq(e1.Count, 3, "Post-Hook 必须将第 1 条搬运物精准还原为 3")
    assertEq(e2.Count, 2, "Post-Hook 必须将第 2 条搬运物精准还原为 2")

    -- 口径边界断言：若原版单株搬运掉落本身已 >= 12（如 8+6=14），开启 4x 时保持原版 14 不削减也不额外放大
    local eBig1 = { Type = 0, Count = 8, ItemData = { RowName = makeFName("GrassPlank") } }
    local eBig2 = { Type = 0, Count = 6, ItemData = { RowName = makeFName("WeedStem") } }
    local lcBig = makeUObject("LootComponent", "LC_BigHaul_Live", {
        GetOuter = function() return makeUObject("HarvestNode", "BP_GiantWeed_C_1") end,
        Items = { eBig1, eBig2 },
    })
    spawnHook.pre({ get = function() return lcBig end })
    assertEq(eBig1.Count + eBig2.Count, 14, "原版单株搬运已 >= 12(8+6=14) 时开启 4x 必须保持原版 14（绝不削减原版掉落）")
    assertEq(eBig1.Count, 8, "不削减原版第 1 条数量")
    assertEq(eBig2.Count, 6, "不削减原版第 2 条数量")
    spawnHook.post({ get = function() return lcBig end })
    assertEq(eBig1.Count, 8, "Post-Hook 维持原版 8")
    assertEq(eBig2.Count, 6, "Post-Hook 维持原版 6")
end)

runCase("L24: actions.json 读写交错竞态回归（Lua 读 A 期间写端并发发布 A+B，验证原子认领 0 丢单且 0 重复执行）", function()
    local gmsRace = buildWorld({ worldTag = "O_QueueRace", isHost = true })
    local bpRace = makeUObject("Building", "BP_Wall_Race_1", {
        BuildingState = 4,
        SetUnderConstruction = function(self)
            if gmsRace.bAutoCompleteBuildings == true then self.BuildingState = 1 end
        end,
    })
    world.buildings = { bpRace }
    stepTick(1.0)
    stepTick(3.0)

    actionSeq = actionSeq + 1
    local seqA = actionSeq
    actionSeq = actionSeq + 1
    local seqB = actionSeq

    -- 先写入仅含 A 的 actions.json
    writeJsonFile(modDataDir .. "\\actions.json", {
        actions = { { seq = seqA, type = "activate_surveyors", payload = "" } },
    })

    -- 注入交错竞态探针：在 Lua 即将打开已认领文件读取 A 的瞬间，模拟 C++ 写端并发向 actions.json 发布 A+B！
    -- 旧实现(读后按原文件名删除)会在此时把刚写入的 A+B 一并删掉导致 B 永久丢失；新实现(先原子重命名为 .proc 再读删)必须完整执行 A 与 B。
    local injectedConcurrentWrite = false
    local prevWrappedOpen = io.open
    io.open = function(path, mode)
        local fh = prevWrappedOpen(path, mode)
        if (not injectedConcurrentWrite) and fh and type(mode) == "string" and mode:find("r")
            and type(path) == "string" and path:find("actions%.json") then
            injectedConcurrentWrite = true
            local fConc = origIoOpen(modDataDir .. "\\actions.json", "wb")
            if fConc then
                fConc:write(json.encode({
                    actions = {
                        { seq = seqA, type = "activate_surveyors", payload = "" },
                        { seq = seqB, type = "build_all_blueprints", payload = "" },
                    },
                }))
                fConc:close()
            end
        end
        return fh
    end

    -- 第 1 次 tick：消费 A，并触发写端并发写入 A+B 到新 actions.json
    stepTick(1.0)
    io.open = prevWrappedOpen

    assertEq(injectedConcurrentWrite, true, "测试探针应成功在读 A 期间注入并发写入 A+B")
    assertEq(world.gs.ResourceSurveyComponent._activateCalls, 1, "第 1 轮应精确执行指令 A 一次")

    -- 第 2 次 tick：消费并发写入的 actions.json，自动去重跳过 A 并执行 B
    stepTick(1.0)
    assertEq(world.gs.ResourceSurveyComponent._activateCalls, 1, "指令 A 已被 lastActionSeq 去重，绝不可重复执行")
    assertEq(bpRace.BuildingState, 1, "并发写入的指令 B 必须完整保留并执行，绝不因读后删竞争丢单")

    local stRace = readJsonFile(modDataDir .. "\\status.json")
    assertEq(stRace.lastActionSeq, seqB, "status.json 应回传最新确认的 lastActionSeq 供 C++ 端裁剪队列")
end)

runCase("L25: 跨重启会话隔离（旧会话 seq=8 后新会话 seq 从 1 起连续执行 1 与 2 不丢单，同会话重放严格去重）", function()
    local gmsSess = buildWorld({ worldTag = "P_SessionRestart", isHost = true })
    local bpSess = makeUObject("Building", "BP_Wall_Sess_1", {
        BuildingState = 4,
        SetUnderConstruction = function(self)
            if gmsSess.bAutoCompleteBuildings == true then self.BuildingState = 1 end
        end,
    })
    world.buildings = { bpSess }
    stepTick(1.0)
    stepTick(3.0)

    -- 旧会话发送 seq=8
    writeJsonFile(modDataDir .. "\\actions.json", {
        session = "s_prev_session_old",
        actions = {
            { session = "s_prev_session_old", seq = 8, type = "activate_surveyors", payload = "" },
        },
    })
    stepTick(1.0)
    assertEq(world.gs.ResourceSurveyComponent._activateCalls, 1, "旧会话 seq=8 应正常执行")
    local stOld = readJsonFile(modDataDir .. "\\status.json")
    assertEq(stOld.lastActionSession, "s_prev_session_old", "status.json 应回传旧会话 lastActionSession")
    assertEq(stOld.lastActionSeq, 8, "status.json 应回传旧会话 lastActionSeq=8")

    -- 模拟重启后的新会话：seq 重新从 1 开始连续下发 [1, 2]，两条均 < 8 但属于新会话必须全部执行
    writeJsonFile(modDataDir .. "\\actions.json", {
        session = "s_new_session_after_restart",
        actions = {
            { session = "s_new_session_after_restart", seq = 1, type = "activate_surveyors", payload = "" },
            { session = "s_new_session_after_restart", seq = 2, type = "build_all_blueprints", payload = "" },
        },
    })
    stepTick(1.0)
    assertEq(world.gs.ResourceSurveyComponent._activateCalls, 2, "新会话 seq=1 绝不可被旧会话 seq=8 拦截")
    assertEq(bpSess.BuildingState, 1, "新会话 seq=2 必须紧接着执行建成蓝图")
    local stNew = readJsonFile(modDataDir .. "\\status.json")
    assertEq(stNew.lastActionSession, "s_new_session_after_restart", "status.json 应切换回传新会话 ID")
    assertEq(stNew.lastActionSeq, 2, "status.json 应回传新会话最新确认序号 2")

    -- 同会话重放 seq=1 必须被严格去重
    writeJsonFile(modDataDir .. "\\actions.json", {
        session = "s_new_session_after_restart",
        actions = {
            { session = "s_new_session_after_restart", seq = 1, type = "activate_surveyors", payload = "" },
        },
    })
    stepTick(1.0)
    assertEq(world.gs.ResourceSurveyComponent._activateCalls, 2, "同会话重放 seq=1 必须严格去重不重复执行")
end)

runCase("L26: 实机二进制 TryPickupItem 全 4 分支回归（ServerAddItem 不拦截、空手 ServerEquipItem、手持主手叠加 ClientOnItemAdded、客机兜底与防刷）", function()
    local _, _, pHost26, pCli26 = buildWorld({ worldTag = "Q_TryPickupAll4", isHost = true })
    pHost26.HasAuthority = function() return true end
    pCli26.HasAuthority = function() return true end

    writeJsonFile(modDataDir .. "\\config.json", {
        harvestEnabled = true, harvestMultiplier = 3,
        harvestAffectHauling = true, harvestAffectPickup = true,
    })
    stepTick(1.0)
    stepTick(3.0)

    -- 0. 断言严禁再把 ServerAddItem 误加入非采集屏蔽钩子（正是导致实机全部 1 倍与 0 次生效的根因）
    assertEq(capturedHooks["/Script/Maine.InventoryComponent:ServerAddItem"], nil,
        "严禁将 InventoryComponent:ServerAddItem 注册到非采集屏蔽列表（TryPickupItem 常规拾取必经 ServerAddItem->AddItem）")

    local equipHook = capturedHooks["/Script/Maine.EquipmentComponent:ServerEquipItem"]
    local unequipHook = capturedHooks["/Script/Maine.EquipmentComponent:ServerUnequipItem"]
    local clientAddedHook = capturedHooks["/Script/Maine.InventoryComponent:ClientOnItemAdded"]
    local interactHook = capturedHooks["/Script/Maine.SurvivalPlayerCharacter:ServerHandleInteract"]
    local touchHook = capturedHooks["/Script/Maine.SpawnedItem:HandleTouch"]
    assertTrue(equipHook ~= nil and unequipHook ~= nil and clientAddedHook ~= nil and touchHook ~= nil,
        "必须注册 ServerEquipItem / ServerUnequipItem / ClientOnItemAdded / HandleTouch Hook")

    -- 1. TryPickupItem 分支 1：空手捡鹅卵石（走 ServerEquipItem(Item, false) -> 紧随 ClientOnItemAdded，完全绕过 AddItem）
    local pebActor1, pebItem1 = makeSpawnedItemActor({ rowName = "Pebblet", preplacedType = 2, stackSize = 1, maxStack = 100 })
    pHost26.InteractableInRange = { ObjectPointer = pebActor1 }
    interactHook.pre({ get = function() return pHost26 end })
    equipHook.pre({ get = function() return pHost26.EquipmentComponent end }, { get = function() return pebItem1 end }, { get = function() return false end })
    pHost26.EquipmentComponent._weapon = pebItem1
    equipHook.post({ get = function() return pHost26.EquipmentComponent end }, { get = function() return pebItem1 end }, { get = function() return false end })
    -- 模拟 5 条指令后的 ClientOnItemAdded：不得二次翻倍（应保持 3 而非 9）
    clientAddedHook.pre(
        { get = function() return pHost26.InventoryComponent end },
        { get = function() return { RowName = makeFName("Pebblet") } end },
        { get = function() return true end }
    )
    interactHook.post({ get = function() return pHost26 end })
    assertEq(pebItem1.StackSize, 3, "空手捡鹅卵石(ServerEquipItem bCheckInventory=false)必须精确倍增为 3 且不被 ClientOnItemAdded 二次叠加")

    -- 2. 从背包切换装备（ServerEquipItem bCheckInventory=true）与卸下装备（ServerUnequipItem）-> 严格 1 倍绝不翻倍
    local bagPeb = makeInvItem("Pebblet", 5, 100, true)
    equipHook.pre({ get = function() return pHost26.EquipmentComponent end }, { get = function() return bagPeb end }, { get = function() return true end })
    equipHook.post({ get = function() return pHost26.EquipmentComponent end }, { get = function() return bagPeb end }, { get = function() return true end })
    assertEq(bagPeb.StackSize, 5, "从背包装备物品(bCheckInventory=true)严禁倍增")

    unequipHook.pre()
    simulateAddItem(pHost26.InventoryComponent, makeInvItem("Pebblet", 4, 100, true), true)
    unequipHook.post()
    assertEq(getInvTotal(pHost26.InventoryComponent, "Pebblet"), 4, "卸下装备回包(ServerUnequipItem)严禁倍增")

    -- 3. TryPickupItem 分支 2（房主）：手持 3 颗鹅卵石时再捡 1 颗鹅卵石（C++ 直接 AdjustStackSize(1) + ClientOnItemAdded，绕过 AddItem 与 ServerEquipItem）
    local pebActor2, _ = makeSpawnedItemActor({ rowName = "Pebblet", preplacedType = 2, stackSize = 1, maxStack = 100 })
    pHost26.InteractableInRange = { ObjectPointer = pebActor2 }
    interactHook.pre({ get = function() return pHost26 end })
    pebItem1:AdjustStackSize(1) -- 原版先 +1（3 -> 4）
    clientAddedHook.pre(
        { get = function() return pHost26.InventoryComponent end },
        { get = function() return { RowName = makeFName("Pebblet") } end },
        { get = function() return true end }
    )
    interactHook.post({ get = function() return pHost26 end })
    assertEq(pebItem1.StackSize, 6, "手持 3 颗鹅卵石再捡 1 颗(3x)必须变为 6 颗（3 + 1*3）且不被 interactHook 二次叠加")

    -- 4. 分支 2 防刷：手持鹅卵石时捡回自己投掷出的鹅卵石（bWasThrown=true）-> 严格 1 倍（6 -> 7）
    local thrownPebActor, _ = makeSpawnedItemActor({ rowName = "Pebblet", wasThrown = true, stackSize = 1, maxStack = 100 })
    touchHook.pre({ get = function() return thrownPebActor end }, { get = function() return pHost26 end })
    pebItem1:AdjustStackSize(1) -- 原版 +1（6 -> 7）
    clientAddedHook.pre(
        { get = function() return pHost26.InventoryComponent end },
        { get = function() return { RowName = makeFName("Pebblet") } end },
        { get = function() return true end }
    )
    assertEq(pebItem1.StackSize, 7, "手持鹅卵石时捡回自己投掷出的鹅卵石必须严格保持 1 倍(6->7)")

    -- 5. TryPickupItem 分支 2（联机客机兜底）：客机手持 2 颗鹅卵石在房主端按 E 拾取 1 颗（ClientOnItemAdded 为发往客机的远程 RPC 不在房主本地触发）
    local cliWeapon = makeInvItem("Pebblet", 2, 100, true)
    pCli26.EquipmentComponent._weapon = cliWeapon
    local pebActorCli, _ = makeSpawnedItemActor({ rowName = "Pebblet", preplacedType = 0, stackSize = 1, maxStack = 100 })
    pCli26.InteractableInRange = { ObjectPointer = pebActorCli }
    interactHook.pre({ get = function() return pCli26 end })
    cliWeapon:AdjustStackSize(1) -- 原版在房主服务端先 +1（2 -> 3），ClientOnItemAdded 未在房主本地执行
    interactHook.post({ get = function() return pCli26 end })
    assertEq(cliWeapon.StackSize, 5, "联机客机手持 2 颗鹅卵石再捡 1 颗(3x)通过房主端交互兜底必须精确变为 5 颗（2 + 1*3）")

    -- 6. 校验 status.json 中 lootCompCount（本次已生效计数）必须真实 > 0
    stepTick(1.0)
    local st26 = readJsonFile(modDataDir .. "\\status.json")
    assertTrue((st26.lootCompCount or 0) >= 3, "采集倍率真实生效后 status.json.lootCompCount 必须实时递增（实际=" .. tostring(st26.lootCompCount) .. "）")
end)

runCase("L27: 首次采集即在 AddItem Pre-Hook 同步走倍率（首采 HUD 播报与背包均直接 3x、满包拒绝精确回滚、分支 4 防二次翻倍）", function()
    local _, _, pHost27 = buildWorld({ worldTag = "R_FirstGather", isHost = true })
    pHost27.HasAuthority = function() return true end

    writeJsonFile(modDataDir .. "\\config.json", {
        harvestEnabled = true, harvestMultiplier = 3,
        harvestAffectHauling = true, harvestAffectPickup = true,
    })
    stepTick(1.0)
    stepTick(3.0)

    local addHook = capturedHooks["/Script/Maine.InventoryComponent:AddItem"]
    local equipHook = capturedHooks["/Script/Maine.EquipmentComponent:ServerEquipItem"]

    -- 1. 首次采集背包里原本为 0 的材料：在原生 AddItem 本体读取 item.StackSize（驱动 HUD +N 播报）之时就已经是 3，而非首次 1、二次才 3！
    local firstActor, firstItem = makeSpawnedItemActor({ rowName = "FiberRaw", preplacedType = 2, stackSize = 1, maxStack = 100 })
    local stackSeenByNativeAddItem = 0
    addHook.pre(
        { get = function() return pHost27.InventoryComponent end },
        { get = function() return firstItem end },
        { get = function() return true end }
    )
    stackSeenByNativeAddItem = firstItem.StackSize
    table.insert(pHost27.InventoryComponent.Items, firstItem)
    addHook.post(
        { get = function() return pHost27.InventoryComponent end },
        { get = function() return firstItem end },
        { get = function() return true end }
    )
    assertEq(stackSeenByNativeAddItem, 3, "首次采集在 AddItem 本体执行/播报 HUD 之前 StackSize 就必须已变为 3（解决首采不走倍率）")
    assertEq(getInvTotal(pHost27.InventoryComponent, "FiberRaw"), 3, "首次采集结束后背包内总数应精确为 3")

    -- 2. 第二次采集同样材料：继续精确 +3（3 -> 6）
    local secondActor, secondItem = makeSpawnedItemActor({ rowName = "FiberRaw", preplacedType = 2, stackSize = 1, maxStack = 100 })
    simulateAddItem(pHost27.InventoryComponent, secondItem, true)
    assertEq(getInvTotal(pHost27.InventoryComponent, "FiberRaw"), 6, "第二次采集同样材料后背包内总数应精确为 6")

    -- 3. TryPickupItem 分支 4 连续调用 AddItem 后紧跟 ServerEquipItem(item, false)：同对象防重不得二次翻倍（应保持 3 而非 9）
    local branch4Actor, branch4Item = makeSpawnedItemActor({ rowName = "Pebblet", preplacedType = 0, stackSize = 1, maxStack = 100 })
    simulateAddItem(pHost27.InventoryComponent, branch4Item, true)
    equipHook.pre({ get = function() return pHost27.EquipmentComponent end }, { get = function() return branch4Item end }, { get = function() return false end })
    equipHook.post({ get = function() return pHost27.EquipmentComponent end }, { get = function() return branch4Item end }, { get = function() return false end })
    assertEq(branch4Item.StackSize, 3, "TryPickupItem 分支 4 AddItem->ServerEquipItem 对同一 UItem 严禁二次倍增")

    -- 4. 引擎拒绝入包时（如自定义容器过滤或满包拒收），Post-Hook 必须把 Pre-Hook 预加的 StackSize 精确回滚为 1
    local rejectedItem = makeInvItem("Sap", 1, 100, true)
    addHook.pre(
        { get = function() return pHost27.InventoryComponent end },
        { get = function() return rejectedItem end },
        { get = function() return true end }
    )
    assertEq(rejectedItem.StackSize, 3, "Pre-Hook 应先尝试预加为 3")
    -- 模拟原生 AddItem 未将其加入 inv.Items（拒收）
    addHook.post(
        { get = function() return pHost27.InventoryComponent end },
        { get = function() return rejectedItem end },
        { get = function() return true end }
    )
    assertEq(rejectedItem.StackSize, 1, "原生 AddItem 拒收时，Post-Hook 必须将地面物品 StackSize 精确回滚为原版 1")
    assertEq(getInvTotal(pHost27.InventoryComponent, "Sap"), 0, "拒收物品不得凭空出现在背包中")

    -- 5. 背包 0 空槽但已有未满堆叠仅剩 1 格空间（99/100）时：Pre-Hook 必须按余量截断，绝不撑爆背包槽位
    pHost27.InventoryComponent.Items = {}
    pHost27.InventoryComponent.MaxSize = 1
    local existing99 = makeInvItem("CloverTop", 99, 100, true)
    table.insert(pHost27.InventoryComponent.Items, existing99)
    local lastClover = makeInvItem("CloverTop", 1, 100, true)
    simulateAddItem(pHost27.InventoryComponent, lastClover, true)
    assertEq(#pHost27.InventoryComponent.Items, 1, "0 空槽仅剩 1 堆叠余量时严禁溢出创建超限槽位")
    assertEq(getInvTotal(pHost27.InventoryComponent, "CloverTop"), 100, "0 空槽仅剩 1 堆叠余量时应精确填满至 100")
end)

runCase("L28: 击杀昆虫掉落全场景回归（BlueprintDropItems 不泄漏深度 + 投掷击杀不误拦虫材 + 昆虫 DroppedByActor 放行 + 易腐昆虫生肉倍增且装备/箱子严格 1x）", function()
    local _, _, pHost28 = buildWorld({ worldTag = "S_InsectDrops", isHost = true })
    pHost28.HasAuthority = function() return true end

    writeJsonFile(modDataDir .. "\\config.json", {
        harvestEnabled = true, harvestMultiplier = 3,
        harvestAffectHauling = true, harvestAffectPickup = true,
    })
    stepTick(1.0)
    stepTick(3.0)

    local bpDropHook = capturedHooks["/Script/Maine.Building:BlueprintDropItems"]
    local throwHook = capturedHooks["/Script/Maine.SurvivalPlayerCharacter:ServerReleaseThrow"]
    local notifySpawnHook = capturedHooks["/Script/Maine.SpawnedItem:NotifySpawned"]
    local touchHook = capturedHooks["/Script/Maine.SpawnedItem:HandleTouch"]
    local transferFromHook = capturedHooks["/Script/Maine.InventoryComponent:ServerTransferItemFrom"]
    local dropHook = capturedHooks["/Script/Maine.InventoryComponent:ServerDropItem"]

    -- 1. Building:BlueprintDropItems 必须是单回调（无 post），调用后绝不泄漏 inExcludedDropDepth 污染后续昆虫掉落！
    assertTrue(bpDropHook ~= nil and type(bpDropHook.pre) == "function", "必须注册 Building:BlueprintDropItems Hook")
    assertEq(bpDropHook.post, nil, "Building:BlueprintDropItems 为蓝图脚本钩子，严禁注册第二 Post-Hook 回调（防止深度永久泄漏与 UE4SS 报错）")
    local farBld = makeUObject("Building", "BP_GrassWall_Far_1", {
        K2_GetActorLocation = function() return { X = 50000, Y = 50000, Z = 0 } end,
    })
    bpDropHook.pre({ get = function() return farBld end })

    -- 紧接着一只昆虫在玩家旁边死亡并通过 NotifySpawned 生成掉落物，绝不可被污染拉黑
    local deadSpiderActor = makeUObject("SurvivalCreature", "BP_Spider_Wolf_C_Dead28", {
        IsA = function(_, clsOrPath)
            return clsOrPath == "/Script/Maine.SurvivalCreature"
                or (type(clsOrPath) == "table" and clsOrPath._classPath == "/Script/Maine.SurvivalCreature")
        end,
    })
    local deadSpiderLod = makeUObject("CharacterLODActor", "LOD_Spider_28", {
        FullActor = deadSpiderActor,
        GetActorClassHard = function()
            return { IsValid = function() return true end, GetFName = function() return makeFName("BP_Spider_Wolf_C") end }
        end,
    })

    -- 2. 玩家手持鹅卵石长矛投掷（ServerReleaseThrow）击杀 2 米内昆虫 -> 捡起昆虫掉落材料必须走 3 倍，捡回投掷长矛本身严格 1 倍！
    local heldSpear = makeInvItem("SpearPebblet", 1, 1, false)
    pHost28.EquipmentComponent._weapon = heldSpear
    throwHook.pre({ get = function() return pHost28 end })
    throwHook.post({ get = function() return pHost28 end })

    -- 昆虫掉落物带有原生 DroppedByActor = 死亡蜘蛛 LODActor，且在玩家投掷后 1 秒、距离 1 米处生成
    local spiderDropActor, spiderDropItem = makeSpawnedItemActor({
        rowName = "SpiderChunk",
        stackSize = 1, maxStack = 100, canStack = true,
        droppedBy = deadSpiderLod,
        droppedBySpawned = deadSpiderActor,
        x = 1050, y = 2000, z = 300,
    })
    notifySpawnHook.pre({ get = function() return spiderDropActor end })
    simulateAddItem(pHost28.InventoryComponent, spiderDropItem, true)
    assertEq(getInvTotal(pHost28.InventoryComponent, "SpiderChunk"), 3,
        "BlueprintDropItems 后 + 投掷击杀 1 米内 + 昆虫 DroppedByActor 的蜘蛛块必须正常走 3 倍")

    -- 对照防刷：玩家亲手丢弃（DroppedByActor = 玩家角色）或建筑掉落（DroppedByActor = Building）依然严格 1 倍
    local playerLod = makeUObject("CharacterLODActor", "LOD_Player_28", { FullActor = pHost28 })
    local _, playerDropItem = makeSpawnedItemActor({
        rowName = "AntPart", droppedBy = playerLod, droppedBySpawned = pHost28,
    })
    simulateAddItem(pHost28.InventoryComponent, playerDropItem, true)
    assertEq(getInvTotal(pHost28.InventoryComponent, "AntPart"), 1, "玩家角色作为 DroppedByActor 的丢弃物必须严格保持 1 倍")

    local bldDropper = makeUObject("Building", "BP_Storage_28", {
        IsA = function(_, clsOrPath)
            return clsOrPath == "/Script/Maine.Building"
                or (type(clsOrPath) == "table" and clsOrPath._classPath == "/Script/Maine.Building")
        end,
    })
    local _, bldDropItem = makeSpawnedItemActor({
        rowName = "BugRubber", droppedBySpawned = bldDropper,
    })
    simulateAddItem(pHost28.InventoryComponent, bldDropItem, true)
    assertEq(getInvTotal(pHost28.InventoryComponent, "BugRubber"), 1, "建筑作为 DroppedByActor 的拆建掉落物必须严格保持 1 倍")

    -- 3. 刚触碰/捡起插在虫尸上的玩家射出箭矢（ctx.target 为被拦的 ArrowThistle）后立刻摸死虫尸体直入背包：不得被残留 ctx.target 误拦截
    local stuckArrowActor, _ = makeSpawnedItemActor({ rowName = "ArrowThistle", attackOwner = pHost28 })
    touchHook.pre({ get = function() return stuckArrowActor end }, { get = function() return pHost28 end })
    simulateAddItem(pHost28.InventoryComponent, "GrubHide", 1, true)
    assertEq(getInvTotal(pHost28.InventoryComponent, "GrubHide"), 3,
        "刚触碰插在虫尸上的箭矢后摸尸直入背包的幼虫皮不得被残留 ctx.target 误拦，必须走 3 倍")

    -- 4. 易腐昆虫生肉（GrubMeat：CanStack=false, MaxStack=1, CanSpoil=true, CanEquip=false, HasDurability=false, EquipmentSlot=0）
    --    拾取时按 3 倍补发额外生肉副本到空闲槽位（1 -> 3 格）；同时从箱子取出、自丢捡回以及单件武器/装备必须严格 1 倍！
    local function makePerishableMeat(rowName)
        local it = makeInvItem(rowName, 1, 1, false)
        it.CanSpoil = function() return true end
        it.GetTotalSpoilTime = function() return 1440.0 end
        it.CanEquip = function() return false end
        it.GetEquipmentSlot = function() return 0 end
        it.HasDurability = function() return false end
        it.IsAHaulingItem = function() return false end
        return it
    end
    local grubMeatActor, grubMeatItem = makeSpawnedItemActor({
        rowName = "GrubMeat",
        itemObj = makePerishableMeat("GrubMeat"),
        droppedBy = deadSpiderLod,
        droppedBySpawned = deadSpiderActor,
    })
    simulateAddItem(pHost28.InventoryComponent, grubMeatItem, true)
    assertEq(getInvTotal(pHost28.InventoryComponent, "GrubMeat"), 3,
        "易腐昆虫生肉(CanSpoil=true 且不可装备无耐久)拾取时应按 3 倍自动补发至空闲槽位(1->3)")

    -- 防刷校验 A：从箱子取出易腐生肉必须严格 1 倍（3 -> 4）
    transferFromHook.pre()
    simulateAddItem(pHost28.InventoryComponent, makePerishableMeat("GrubMeat"), true)
    transferFromHook.post()
    assertEq(getInvTotal(pHost28.InventoryComponent, "GrubMeat"), 4, "从箱子取出易腐生肉严禁倍增(3->4)")

    -- 防刷校验 B：玩家丢弃易腐生肉再捡回必须严格 1 倍（4 -> 5）
    local droppedMeat = makePerishableMeat("GrubMeat")
    local droppedMeatActor = makeSpawnedItemActor({ rowName = "GrubMeat", itemObj = droppedMeat, droppedBy = playerLod, droppedBySpawned = pHost28 })
    dropHook.pre({ get = function() return pHost28.InventoryComponent end }, { get = function() return droppedMeat end }, { get = function() return 1 end })
    notifySpawnHook.pre({ get = function() return droppedMeatActor end })
    dropHook.post()
    simulateAddItem(pHost28.InventoryComponent, droppedMeat, true)
    assertEq(getInvTotal(pHost28.InventoryComponent, "GrubMeat"), 5, "玩家自丢易腐生肉再捡回严禁倍增(4->5)")

    -- 防刷校验 C：可装备的易腐/耐久单件道具（如带 CanEquip=true 的火把/护符）严禁复制（严格 1 倍）
    local equippablePerishable = makePerishableMeat("SlimeMoldTorch")
    equippablePerishable.CanEquip = function() return true end
    equippablePerishable.GetEquipmentSlot = function() return 2 end
    simulateAddItem(pHost28.InventoryComponent, equippablePerishable, true)
    assertEq(getInvTotal(pHost28.InventoryComponent, "SlimeMoldTorch"), 1, "可装备单件物品即使带耐久/腐败也严禁复制，必须严格 1 倍")
end)

runCase("L29: ADR-0006 纯 GameThread 调度静态源码红线与运行时启动引导校验", function()
    -- 1. 静态扫描 main.lua 有效非注释代码行：禁止任何后台异步调度调用，仅允许 1 次启动期 ExecuteInGameThread + LoopInGameThreadWithDelay
    local f = assert(origIoOpen(mainLuaPath, "rb"))
    local src = f:read("*a")
    f:close()

    local inBlockComment = false
    local execInGtCalls = 0
    local loopInGtCalls = 0
    local bannedCalls = {}
    local lineNo = 0
    for line in (src .. "\n"):gmatch("(.-)\r?\n") do
        lineNo = lineNo + 1
        local code = line
        if inBlockComment then
            local closePos = code:find("]]", 1, true)
            if closePos then
                inBlockComment = false
                code = code:sub(closePos + 2)
            else
                code = ""
            end
        end
        if code ~= "" then
            local blkStart = code:find("%-%-%[%[")
            if blkStart then
                local before = code:sub(1, blkStart - 1)
                if not code:find("]]", blkStart + 4, true) then
                    inBlockComment = true
                end
                code = before
            else
                code = code:gsub("%-%-.*$", "")
            end
        end
        if code:find("LoopAsync%s*%(") then table.insert(bannedCalls, "L" .. lineNo .. ":LoopAsync") end
        if code:find("ExecuteAsync%s*%(") then table.insert(bannedCalls, "L" .. lineNo .. ":ExecuteAsync") end
        if code:find("ExecuteWithDelay%s*%(") then table.insert(bannedCalls, "L" .. lineNo .. ":ExecuteWithDelay") end
        if code:find("ExecuteInGameThread%s*%(") then execInGtCalls = execInGtCalls + 1 end
        if code:find("LoopInGameThreadWithDelay%s*%(") then loopInGtCalls = loopInGtCalls + 1 end
    end

    assertEq(#bannedCalls, 0, "ADR-0006：main.lua 严禁存在任何 LoopAsync/ExecuteAsync/ExecuteWithDelay 调用，发现=" .. table.concat(bannedCalls, ","))
    assertEq(execInGtCalls, 1, "ADR-0006：main.lua 仅允许启动期 1 次 ExecuteInGameThread 引导调用")
    assertEq(loopInGtCalls, 1, "ADR-0006：main.lua 必须通过 LoopInGameThreadWithDelay 挂载唯一主线程循环")

    -- 2. 运行时核验：全过程至今 ExecuteInGameThread 总计严格等于 1，且全部 45 个 Hook 均在 GameThread 引导内安装完成
    assertEq(perfCounters.gameThreadBootstraps, 1, "整个回归过程运行期 ExecuteInGameThread 调用总数必须始终为 1")
    assertEq(hooksRegisteredOutsideGameThread, 0, "严禁任何 RegisterHook 在 GameThread 之外注册")
    local hookCount = 0
    for _ in pairs(capturedHooks) do hookCount = hookCount + 1 end
    assertTrue(hookCount >= 40, "主线程引导必须完整注册全部原生 UFunction Hook（当前=" .. tostring(hookCount) .. "）")
end)

runCase("L30: UE4SS 4.x TSoftObjectPtrUserdata 解析修复（BestiaryTable 与未加载 ULootBagLODActor 零 Userdata 泄漏）", function()
    local _, _, pHost30 = buildWorld({ worldTag = "T30_SoftPtr", isHost = true })
    stepTick(1.0)
    stepTick(3.0)

    -- 1. 验证 L16 使用 TSoftObjectPtrUserdata 构造的 BestiaryTable 产出干净目录，绝对不包含任何 "Userdata:" 指针条目
    local cat = readJsonFile(modDataDir .. "\\catalog.json")
    assertTrue(cat ~= nil and #cat > 0, "应正常生成 catalog.json")
    local hasBee, hasLarva, hasBlackAnt = false, false, false
    for _, e in ipairs(cat) do
        assertTrue(not tostring(e.id):find("Userdata:", 1, true) and not tostring(e.id):find("userdata:", 1, true),
            "catalog.json 严禁出现 TSoftObjectPtrUserdata 内存地址条目: " .. tostring(e.id))
        assertTrue(not tostring(e.name):find("Userdata:", 1, true),
            "catalog.json 显示名严禁包含 Userdata 内存地址: " .. tostring(e.name))
        if e.id == "creature:Bee" and e.name == "蜜蜂" then hasBee = true end
        if e.id == "creature:Larva" and e.name == "幼虫" then hasLarva = true end
        if e.id == "creature:Ant_Black" and e.name == "黑工蚁" then hasBlackAnt = true end
    end
    assertTrue(hasBee, "TSoftObjectPtrUserdata:GetObjectID():GetAssetPathName() 必须精准解析 creature:Bee -> 蜜蜂")
    assertTrue(hasLarva, "当 TSoftObjectPtrUserdata 路径为 None 时必须拒绝指针文本并安全回退 rowName -> creature:Larva(幼虫)")
    assertTrue(hasBlackAnt, "TSoftObjectPtrUserdata 必须精准解析 creature:Ant_Black -> 黑工蚁")

    -- 2. 验证远距未加载 ULootBagLODActor 在 GetActorClassHard() 为空、仅 GetActorClassSoft() 返回 TSoftObjectPtrUserdata 时：
    --    - 玩家背包(BP_Backpack_C)能被正确识别并唤醒找回；
    --    - Ominent 宝箱(BP_Ominent_Chest_C)与坏指针(None)均被严密拦截、0 唤醒！
    local softBackpack = makeLootBag({
        id = "SoftPtrHostBag", bagType = 1, itemCount = 2,
        ownerGuid = pHost30.PlayerGuid, ownerName = "HostAlice",
        x = 60000, y = -30000, z = 120,
    })
    local lodSoftBackpack = makeUnloadedLootBagLod(softBackpack, { actorClassName = "BP_Backpack_C" })
    lodSoftBackpack.GetActorClassHard = function() return nil end
    lodSoftBackpack.GetActorClassSoft = function()
        return makeSoftObjectPtrUserdata("/Game/Blueprints/Items/BP_Backpack.BP_Backpack_C", "000001D811112222")
    end
    lodSoftBackpack.IsFullActorType = function() return false end

    local softChest = makeLootBag({
        id = "SoftPtrOminentChest", bagType = 0, itemCount = 4,
        ownerGuid = pHost30.PlayerGuid, ownerName = "HostAlice",
        x = 61000, y = -31000, z = 120,
    })
    local lodSoftChest = makeUnloadedLootBagLod(softChest, { actorClassName = "BP_Ominent_Chest_C" })
    lodSoftChest.GetActorClassHard = function() return nil end
    lodSoftChest.GetActorClassSoft = function()
        return makeSoftObjectPtrUserdata("/Game/Blueprints/Props/BP_Ominent_Chest.BP_Ominent_Chest_C", "000001D833334444")
    end
    lodSoftChest.IsFullActorType = function() return false end

    world.lods = { lodSoftBackpack, lodSoftChest }
    world.gs.LODActorManagerComponent.LODActors = world.lods
    world.loadedBags = {}

    sendAction("recover_my_backpacks")
    stepTick(1.0)
    assertEq(lodSoftBackpack._convertCalled, 1, "仅通过 TSoftObjectPtrUserdata 暴露 BP_Backpack_C 的远距玩家背包应被正确识别并唤醒")
    assertEq(softBackpack._movedCount, 1, "远距软指针背包唤醒后应成功瞬移到房主脚边")
    assertEq(lodSoftChest._convertCalled, 0, "通过 TSoftObjectPtrUserdata 暴露 BP_Ominent_Chest_C 的未加载宝箱必须被黑名单拦死（0 唤醒）")
end)

runCase("L31: pollConfig() 自动清洗历史损坏 trackedIds（过滤 Userdata 指针项并保留正常追踪项）", function()
    buildWorld({ worldTag = "T31_SanitizeTracked", isHost = false })
    world.lods = {}
    world.gs.LODActorManagerComponent.LODActors = world.lods
    world.creatures = {
        makeUObject("BP_Bee_C", "AR:Bee31", { K2_GetActorLocation = function() return { X = 2100, Y = 3100, Z = 100 } end }),
    }
    world.harvestNodes = {
        makeUObject("BP_Rock_Clay_C", "AR:Clay31", { K2_GetActorLocation = function() return { X = 2200, Y = 3200, Z = 20 } end }),
    }

    local mapPanelMock = makeUObject("MapPanelWidget", "MapPanel31", {
        MinBounds = { X = -80000, Y = -80000 }, MaxBounds = { X = 80000, Y = 80000 },
        TextureSize = { X = 2048, Y = 2048 },
        CollectibleCanvas = makeUObject("CanvasPanel", "CC31"),
        MapBorder = makeUObject("Border", "MB31"),
        PlayerCanvas = makeUObject("CanvasPanel", "PC31", { GetChildrenCount = function() return 0 end }),
    })
    local rootWinMock = makeUObject("InGameMenuWidget", "UI_InGameMenu31", {
        Map = makeUObject("UI_Map", "UI_Map_C31", { Active = true, MapPanel = mapPanelMock }),
    })
    gameInstanceMock.WidgetManager = makeUObject("WidgetManager", "WM31", {
        GetTopWindow = function() return rootWinMock end,
        WindowStack = { rootWinMock },
    })

    writeJsonFile(modDataDir .. "\\config.json", {
        trackedIds = {
            "creature:TSoftObjectPtrUserdata: 000001D82641E4D8",
            "creature:Bee",
            "node:userdata: 0xdeadbeef",
            "node:Rock_Clay",
        },
    })
    stepTick(1.0)
    stepTick(3.0)
    stepTick(0.5)

    local ml = readJsonFile(modDataDir .. "\\map_live.json")
    assertTrue(ml ~= nil and ml.mapOpen == true and ml.pins ~= nil, "含脏 trackedIds 的 config.json 不得导致 M 地图渲染异常")
    local pinIds = {}
    for _, p in ipairs(ml.pins) do
        assertTrue(not tostring(p.id):find("Userdata:", 1, true) and not tostring(p.id):find("userdata:", 1, true),
            "M 地图标点严禁包含已清洗的 Userdata 脏 ID: " .. tostring(p.id))
        pinIds[p.id] = (pinIds[p.id] or 0) + 1
    end
    assertEq(pinIds["creature:Bee"], 1, "清洗脏 trackedIds 后正常追踪生物 creature:Bee 必须照常亮标")
    assertEq(pinIds["node:Rock_Clay"], 1, "清洗脏 trackedIds 后正常追踪矿点 node:Rock_Clay 必须照常亮标")

    rootWinMock.Map.Active = false
    stepTick(0.5)
    gameInstanceMock.WidgetManager = nil
end)

runCase("L32: 反作弊与植被地址缓存有界 TTL + 容量淘汰校验（超 TTL 不误拦复用地址，有效期内防刷严格不变）", function()
    local _, _, pHost32 = buildWorld({ worldTag = "T32_BoundedCache", isHost = true })
    pHost32.HasAuthority = function() return true end

    writeJsonFile(modDataDir .. "\\config.json", {
        harvestEnabled = true, harvestMultiplier = 3,
        harvestAffectHauling = true, harvestAffectPickup = true,
    })
    stepTick(1.0)
    stepTick(3.0)

    local dropHook = capturedHooks["/Script/Maine.InventoryComponent:ServerDropItem"]
    local notifySpawnHook = capturedHooks["/Script/Maine.SpawnedItem:NotifySpawned"]
    local swapHook = capturedHooks["/Script/Maine.SpawnedItem:NotifySwapped"]

    -- 1. 玩家丢弃物品 A（记录其地址），推进 25 秒（超过 20s 事件窗但远小于 600s 地址 TTL）-> 捡回仍必须严格 1 倍防刷
    local droppedA = makeInvItem("Sap", 1, 100, true)
    local addrA = droppedA:GetAddress()
    local actorA = makeSpawnedItemActor({ rowName = "Sap", itemObj = droppedA })
    dropHook.pre({ get = function() return pHost32.InventoryComponent end }, { get = function() return droppedA end }, { get = function() return 1 end })
    notifySpawnHook.pre({ get = function() return actorA end })
    dropHook.post()

    mockClock = mockClock + 25.0
    local pickupA = makeInvItem("Sap", 1, 100, true)
    pickupA._addr = addrA
    simulateAddItem(pHost32.InventoryComponent, pickupA, true)
    assertEq(getInvTotal(pHost32.InventoryComponent, "Sap"), 1, "600s TTL 内玩家自丢物地址仍必须严格保持 1 倍防刷")

    -- 2. 模拟超长时间游玩推进 605 秒（> EXCLUDED_ADDR_TTL=600s），引擎内存复用同一地址生成全新野生采集物 -> 过期条目自动释放，正常走 3 倍
    mockClock = mockClock + 605.0
    local reusedWildSap = makeInvItem("Sap", 1, 100, true)
    reusedWildSap._addr = addrA
    simulateAddItem(pHost32.InventoryComponent, reusedWildSap, true)
    assertEq(getInvTotal(pHost32.InventoryComponent, "Sap"), 4, "超过 600s TTL 后复用地址的新野生掉落应自动解除黑名单并走 3 倍(1+3=4)")

    -- 3. 批量注入 600 个不同丢弃地址触发 512 容量上限淘汰，验证最新丢弃物仍严格保持 1 倍且不会无限增长
    local newestDroppedAddr = nil
    for i = 1, 600 do
        mockClock = mockClock + 0.05
        local dummy = makeInvItem("AcornBits", 1, 100, true)
        local dAct = makeSpawnedItemActor({ rowName = "AcornBits", itemObj = dummy })
        dropHook.pre({ get = function() return pHost32.InventoryComponent end }, { get = function() return dummy end }, { get = function() return 1 end })
        notifySpawnHook.pre({ get = function() return dAct end })
        dropHook.post()
        newestDroppedAddr = dummy:GetAddress()
    end
    mockClock = mockClock + 25.0
    local newestPick = makeInvItem("AcornBits", 1, 100, true)
    newestPick._addr = newestDroppedAddr
    simulateAddItem(pHost32.InventoryComponent, newestPick, true)
    assertEq(getInvTotal(pHost32.InventoryComponent, "AcornBits"), 1, "容量淘汰仅清理最旧地址，最新丢弃物仍必须严格保持 1 倍")

    -- 4. 植被直拾地址缓存 TTL(120s)：关闭自然直拾时 5s 内严格 1 倍；超过 125s 后复用地址的非直拾掉落自动解封走 3 倍
    writeJsonFile(modDataDir .. "\\config.json", {
        harvestEnabled = true, harvestMultiplier = 3,
        harvestAffectHauling = true, harvestAffectPickup = false,
    })
    stepTick(1.0)

    local folActFresh, folItemFresh = makeSpawnedItemActor({ rowName = "PlantFiber", preplacedType = 0 })
    local folActExp, folItemExp = makeSpawnedItemActor({ rowName = "PlantFiber", preplacedType = 0 })
    local folExpAddr = folItemExp:GetAddress()
    swapHook.pre({ get = function() return folActFresh end }, nil, { get = function() return false end })
    swapHook.pre({ get = function() return folActExp end }, nil, { get = function() return false end })

    mockClock = mockClock + 5.0
    simulateAddItem(pHost32.InventoryComponent, folItemFresh, true)
    assertEq(getInvTotal(pHost32.InventoryComponent, "PlantFiber"), 1, "120s TTL 内且关闭自然直拾时，植被直拾物品必须保持 1 倍")

    mockClock = mockClock + 125.0
    local reusedWildFiber = makeInvItem("PlantFiber", 1, 100, true)
    reusedWildFiber._addr = folExpAddr
    simulateAddItem(pHost32.InventoryComponent, reusedWildFiber, true)
    assertEq(getInvTotal(pHost32.InventoryComponent, "PlantFiber"), 4, "超过 120s TTL 后复用地址的新采集物不得再被误判为自然直拾(1+3=4)")
end)

runCase("L33: scaleHaulingLootPre / restoreHaulingLootPost 关闭搬运开关时的纯 Lua 零 UObject 早退校验", function()
    buildWorld({ worldTag = "T33_HaulingEarlyExit", isHost = true })

    local spawnHook = capturedHooks["/Script/Maine.LootComponent:SpawnLoot"]
    local onDeathHook = capturedHooks["/Script/Maine.LootComponent:OnDeath"]
    local onDamagedHook = capturedHooks["/Script/Maine.LootComponent:OnDamaged"]
    local plankEntry = { Type = 0, Count = 4, ItemData = { RowName = makeFName("GrassPlank") } }
    local lcGrass = makeUObject("LootComponent", "LC_Grass_33", {
        GetOuter = function() return makeUObject("HarvestNode", "BP_GrassBlade_A_C_33") end,
        Items = { plankEntry },
    })

    local selfGetCalls = 0
    local trackedSelfParam = {
        get = function()
            selfGetCalls = selfGetCalls + 1
            return lcGrass
        end,
    }
    local killingBlowParam = { get = function() return true end }

    -- 1. harvestEnabled=true 但 harvestAffectHauling=false：全部搬运入口 Pre/Post 必须零 UObject 读取早退
    writeJsonFile(modDataDir .. "\\config.json", {
        harvestEnabled = true, harvestMultiplier = 4,
        harvestAffectHauling = false, harvestAffectPickup = true,
    })
    stepTick(1.0)
    selfGetCalls = 0
    spawnHook.pre(trackedSelfParam)
    spawnHook.post(trackedSelfParam)
    onDeathHook.pre(trackedSelfParam)
    onDeathHook.post(trackedSelfParam)
    onDamagedHook.pre(trackedSelfParam, nil, nil, nil, nil, killingBlowParam)
    onDamagedHook.post(trackedSelfParam)
    assertEq(selfGetCalls, 0, "关闭搬运物倍率子开关时，SpawnLoot/OnDeath/OnDamaged 必须纯 Lua 零 UObject(selfParam:get) 早退")
    assertEq(plankEntry.Count, 4, "关闭搬运物子开关时草板 Count 保持原版 4")

    -- 2. harvestEnabled=false 且 harvestAffectHauling=true：同样必须零 UObject 读取早退
    writeJsonFile(modDataDir .. "\\config.json", {
        harvestEnabled = false, harvestMultiplier = 4,
        harvestAffectHauling = true, harvestAffectPickup = true,
    })
    stepTick(1.0)
    selfGetCalls = 0
    spawnHook.pre(trackedSelfParam)
    spawnHook.post(trackedSelfParam)
    assertEq(selfGetCalls, 0, "关闭采集倍率总开关时，搬运 Hook 必须纯 Lua 零 UObject 早退")

    -- 3. 重新双开后正常瞬时放大封顶 12 并精确还原为 4（确认早退逻辑不影响正常功能）
    writeJsonFile(modDataDir .. "\\config.json", {
        harvestEnabled = true, harvestMultiplier = 4,
        harvestAffectHauling = true, harvestAffectPickup = true,
    })
    stepTick(1.0)
    selfGetCalls = 0
    spawnHook.pre(trackedSelfParam)
    assertEq(plankEntry.Count, 12, "重新开启搬运倍率后草板应瞬时放大封顶 12")
    spawnHook.post(trackedSelfParam)
    assertEq(plankEntry.Count, 4, "Post-Hook 必须精准还原草板原版 Count=4")
    assertTrue(selfGetCalls >= 2, "开启状态下应正常读取 LootComponent UObject")
end)

runCase("L34: 蓝图 CDO 跨多次读档/退回主菜单零复利（根治 17.16x Bug）与全部 7 个字段无损还原", function()
    -- 构造跨存档常驻内存的真实蓝图 CDO 模拟对象（与实机 Default__BP_NormalModeSettings_C 一致）
    local normalCdo = makeUObject(
        "BP_NormalModeSettings_C",
        "BP_NormalModeSettings_C /Game/Blueprints/GameModes/BP_NormalModeSettings.Default__BP_NormalModeSettings_C",
        {
            GameDifficulty = 1,
            PlayerDamageMultiplier = 1.0,
            EnemyDamageMultiplier = 1.0,
            bAutoCompleteBuildings = false,
            bRecipesRequireIngredients = true,
            bUnlockAllRecipes = false,
            DeathBehavior = 0,
            ItemDurabilityPenaltyOnDeathPercentage = 0.10,
        }
    )

    -- 第 1 次进图：模拟原故障复现起点（5.0x 玩家伤害 + 0.90x 怪物伤害 + 全部 5 个布尔/死亡开关打开）
    buildWorld({ worldTag = "T34_Reload1", isHost = true, gms = normalCdo })
    writeJsonFile(modDataDir .. "\\config.json", {
        damageEnabled = true, playerDamageMultiplier = 5.0, enemyDamageMultiplier = 0.9,
        instantBuildEnabled = true, freeCraftEnabled = true, unlockAllRecipes = true,
        keepInventoryOnDeath = true, noDeathDurabilityPenalty = true,
    })
    stepTick(1.0)
    assertNear(normalCdo.PlayerDamageMultiplier, 5.0, 0.0001, "第 1 次进图玩家伤害应为 5.00x")
    assertNear(normalCdo.EnemyDamageMultiplier, 0.9, 0.0001, "第 1 次进图怪物伤害应为 0.90x")
    assertEq(normalCdo.bAutoCompleteBuildings, true, "第 1 次进图无材料秒建应生效")
    assertEq(normalCdo.bRecipesRequireIngredients, false, "第 1 次进图免费制作应生效")
    assertEq(normalCdo.bUnlockAllRecipes, true, "第 1 次进图解锁配方应生效")
    assertEq(normalCdo.DeathBehavior, 1, "第 1 次进图死亡保留应生效")
    assertNear(normalCdo.ItemDurabilityPenaltyOnDeathPercentage, 0.0, 0.0001, "第 1 次进图免除耐久惩罚应生效")

    -- 退回主菜单：常驻 CDO 的全部 7 个字段必须立刻无损还原为原版基准，绝不残留串味
    world.inWorld = false
    stepTick(1.0)
    assertNear(normalCdo.PlayerDamageMultiplier, 1.0, 0.0001, "退回主菜单时玩家伤害 CDO 必须立即还原 1.0")
    assertNear(normalCdo.EnemyDamageMultiplier, 1.0, 0.0001, "退回主菜单时怪物伤害 CDO 必须立即还原 1.0")
    assertEq(normalCdo.bAutoCompleteBuildings, false, "退回主菜单时无材料秒建 CDO 必须立即还原 false")
    assertEq(normalCdo.bRecipesRequireIngredients, true, "退回主菜单时免费制作 CDO 必须立即还原 true")
    assertEq(normalCdo.bUnlockAllRecipes, false, "退回主菜单时解锁配方 CDO 必须立即还原 false")
    assertEq(normalCdo.DeathBehavior, 0, "退回主菜单时死亡保留 CDO 必须立即还原 0")
    assertNear(normalCdo.ItemDurabilityPenaltyOnDeathPercentage, 0.10, 0.0001, "退回主菜单时死亡耐久惩罚 CDO 必须立即还原 0.10")

    -- 第 2 次进图（2.62x / 1.00x）：必须以原始 1.0 基准计算，绝不能把上次 5.0/0.9 叠乘成 13.10/0.90
    buildWorld({ worldTag = "T34_Reload2", isHost = true, gms = normalCdo })
    writeJsonFile(modDataDir .. "\\config.json", {
        damageEnabled = true, playerDamageMultiplier = 2.62, enemyDamageMultiplier = 1.0,
        instantBuildEnabled = true, freeCraftEnabled = true, unlockAllRecipes = true,
        keepInventoryOnDeath = true, noDeathDurabilityPenalty = true,
    })
    stepTick(1.0)
    assertNear(normalCdo.PlayerDamageMultiplier, 2.62, 0.0001, "第 2 次进图玩家伤害必须精确为 2.62x（零复利）")
    assertNear(normalCdo.EnemyDamageMultiplier, 1.0, 0.0001, "第 2 次进图怪物伤害必须精确为 1.00x（不被历史 0.90 污染）")

    -- 第 3~4 次暂停菜单直接读档（不经过主菜单！连续更换世界句柄但复用同一常驻 CDO）
    buildWorld({ worldTag = "T34_Reload3", isHost = true, gms = normalCdo })
    stepTick(1.0)
    assertNear(normalCdo.PlayerDamageMultiplier, 2.62, 0.0001, "第 3 次直接读档玩家伤害必须仍为 2.62x（杜绝 6.8644x/34.322x）")

    buildWorld({ worldTag = "T34_Reload4", isHost = true, gms = normalCdo })
    writeJsonFile(modDataDir .. "\\config.json", {
        damageEnabled = true, playerDamageMultiplier = 0.5, enemyDamageMultiplier = 1.0,
        instantBuildEnabled = true, freeCraftEnabled = true, unlockAllRecipes = true,
        keepInventoryOnDeath = true, noDeathDurabilityPenalty = true,
    })
    stepTick(1.0)
    assertNear(normalCdo.PlayerDamageMultiplier, 0.5, 0.0001, "第 4 次读档拉到 0.50x 时必须精确为 0.50x（彻底根治 17.161x！）")
    assertNear(normalCdo.EnemyDamageMultiplier, 1.0, 0.0001, "第 4 次读档怪物伤害必须精确为 1.00x")
    local st4 = readJsonFile(modDataDir .. "\\status.json")
    assertNear(st4.basePlayerDamage, 1.0, 0.0001, "status.json 应正确回传玩家原版基准 1.00x")
    assertNear(st4.livePlayerDamage, 0.5, 0.0001, "status.json 应正确回传玩家实时倍率 0.50x")
    assertNear(st4.baseEnemyDamage, 1.0, 0.0001, "status.json 应正确回传怪物原版基准 1.00x")
    assertNear(st4.liveEnemyDamage, 1.0, 0.0001, "status.json 应正确回传怪物实时倍率 1.00x")

    -- 第 5 次读档后关闭全部开关：全部 7 个字段必须 100% 精确还原为原版基准（杜绝读档后开关粘滞失效）
    buildWorld({ worldTag = "T34_Reload5", isHost = true, gms = normalCdo })
    stepTick(1.0)
    writeJsonFile(modDataDir .. "\\config.json", {
        damageEnabled = false, playerDamageMultiplier = 0.5, enemyDamageMultiplier = 1.0,
        instantBuildEnabled = false, freeCraftEnabled = false, unlockAllRecipes = false,
        keepInventoryOnDeath = false, noDeathDurabilityPenalty = false,
    })
    stepTick(1.0)
    assertNear(normalCdo.PlayerDamageMultiplier, 1.0, 0.0001, "多次读档后关闭伤害开关必须精确还原 1.0")
    assertNear(normalCdo.EnemyDamageMultiplier, 1.0, 0.0001, "多次读档后关闭伤害开关怪物倍率必须精确还原 1.0")
    assertEq(normalCdo.bAutoCompleteBuildings, false, "多次读档后关闭秒建开关必须精确还原 false")
    assertEq(normalCdo.bRecipesRequireIngredients, true, "多次读档后关闭免费制作开关必须精确还原 true")
    assertEq(normalCdo.bUnlockAllRecipes, false, "多次读档后关闭解锁配方开关必须精确还原 false")
    assertEq(normalCdo.DeathBehavior, 0, "多次读档后关闭死亡保留开关必须精确还原 0")
    assertNear(normalCdo.ItemDurabilityPenaltyOnDeathPercentage, 0.10, 0.0001, "多次读档后关闭耐久保护开关必须精确还原 0.10")
end)

runCase("L35: 暂停菜单在线切换难度（中等 ↔ 简易 ↔ 哇哦）自动还原旧 CDO 并按新难度原版基准相对缩放", function()
    local medCdo = makeUObject(
        "BP_NormalModeSettings_C",
        "BP_NormalModeSettings_C /Game/Blueprints/GameModes/BP_NormalModeSettings.Default__BP_NormalModeSettings_C_L35",
        { GameDifficulty = 1, PlayerDamageMultiplier = 1.0, EnemyDamageMultiplier = 1.0, bAutoCompleteBuildings = false, bRecipesRequireIngredients = true, bUnlockAllRecipes = false, DeathBehavior = 0, ItemDurabilityPenaltyOnDeathPercentage = 0.10 }
    )
    local mildCdo = makeUObject(
        "BP_RelaxedModeSettings_C",
        "BP_RelaxedModeSettings_C /Game/Blueprints/GameModes/BP_RelaxedModeSettings.Default__BP_RelaxedModeSettings_C_L35",
        { GameDifficulty = 0, PlayerDamageMultiplier = 1.25, EnemyDamageMultiplier = 0.50, bAutoCompleteBuildings = false, bRecipesRequireIngredients = true, bUnlockAllRecipes = false, DeathBehavior = 0, ItemDurabilityPenaltyOnDeathPercentage = 0.05 }
    )
    local hardCdo = makeUObject(
        "BP_HardModeSettings_C",
        "BP_HardModeSettings_C /Game/Blueprints/GameModes/BP_HardModeSettings.Default__BP_HardModeSettings_C_L35",
        { GameDifficulty = 2, PlayerDamageMultiplier = 0.75, EnemyDamageMultiplier = 1.50, bAutoCompleteBuildings = false, bRecipesRequireIngredients = true, bUnlockAllRecipes = false, DeathBehavior = 0, ItemDurabilityPenaltyOnDeathPercentage = 0.25 }
    )

    buildWorld({ worldTag = "T35_DiffSwitch", isHost = true, gms = medCdo })
    writeJsonFile(modDataDir .. "\\config.json", {
        damageEnabled = true, playerDamageMultiplier = 2.0, enemyDamageMultiplier = 1.0,
        instantBuildEnabled = true, freeCraftEnabled = false, unlockAllRecipes = false,
        keepInventoryOnDeath = false, noDeathDurabilityPenalty = false,
    })
    stepTick(1.0)
    assertNear(medCdo.PlayerDamageMultiplier, 2.0, 0.0001, "中等难度 2.0x 应生效为 2.00x")
    assertEq(medCdo.bAutoCompleteBuildings, true, "中等难度无材料秒建应生效")

    -- 在线切到简易难度（Mild: 原版 1.25 / 0.50）
    world.gs.SurvivalModeManagerComponent.GameModeSettings = mildCdo
    stepTick(1.0)
    assertNear(medCdo.PlayerDamageMultiplier, 1.0, 0.0001, "切难度后旧中等 CDO 必须立即还原原版 1.00x")
    assertEq(medCdo.bAutoCompleteBuildings, false, "切难度后旧中等 CDO 秒建标志必须还原 false")
    assertNear(mildCdo.PlayerDamageMultiplier, 2.50, 0.0001, "简易难度相对缩放应为 1.25 * 2.0 = 2.50x")
    assertNear(mildCdo.EnemyDamageMultiplier, 0.50, 0.0001, "简易难度怪物倍率保持原版 0.50 * 1.0 = 0.50x")
    local stMild = readJsonFile(modDataDir .. "\\status.json")
    assertNear(stMild.basePlayerDamage, 1.25, 0.0001, "status.json 应回传简易玩家原版基准 1.25x")
    assertNear(stMild.livePlayerDamage, 2.50, 0.0001, "status.json 应回传简易玩家实时倍率 2.50x")
    assertNear(stMild.baseEnemyDamage, 0.50, 0.0001, "status.json 应回传简易怪物原版基准 0.50x")
    assertNear(stMild.liveEnemyDamage, 0.50, 0.0001, "status.json 应回传简易怪物实时倍率 0.50x")

    -- 再切到哇哦难度（Woah!: 原版 0.75 / 1.50）
    world.gs.SurvivalModeManagerComponent.GameModeSettings = hardCdo
    stepTick(1.0)
    assertNear(mildCdo.PlayerDamageMultiplier, 1.25, 0.0001, "切到哇哦后旧简易 CDO 必须还原原版 1.25x")
    assertNear(hardCdo.PlayerDamageMultiplier, 1.50, 0.0001, "哇哦难度相对缩放应为 0.75 * 2.0 = 1.50x")
    assertNear(hardCdo.EnemyDamageMultiplier, 1.50, 0.0001, "哇哦难度怪物倍率保持原版 1.50 * 1.0 = 1.50x")
end)

runCase("L36: CRAFT-01A 双向 v2 确认协议、延迟生效待同步、旧候选版本边界与按发起玩家隔离裁决（ADR-0001）", function()
    local clientCdo = makeUObject(
        "BP_NormalModeSettings_C",
        "BP_NormalModeSettings_C /Game/Blueprints/GameModes/BP_NormalModeSettings.Default__BP_NormalModeSettings_C_L36",
        {
            GameDifficulty = 1,
            PlayerDamageMultiplier = 1.0,
            EnemyDamageMultiplier = 1.0,
            bAutoCompleteBuildings = false,
            bRecipesRequireIngredients = true,
            bUnlockAllRecipes = false,
            DeathBehavior = 0,
            ItemDurabilityPenaltyOnDeathPercentage = 0.10,
        }
    )

    local function makeCallableUFunc(fn)
        -- 模拟 UE4SS 4.x UFunction userdata（type() 非 "function" 但支持 __call），防止回归 type(...) == "function" 陷阱
        return setmetatable({}, { __call = function(_, ...) return fn(...) end })
    end

    local _, _, hostPawn36, clientAPawn36 = buildWorld({ worldTag = "T36_ClientAuthority", isHost = false, gms = clientCdo })
    local clientBPawn36, clientBPs36 = makePlayer({
        name = "TeammateCharlie",
        guid = { A = 11, B = 12, C = 13, D = 14 },
        x = 8500, y = 8500, z = 500,
    })
    table.insert(world.teammates, clientBPawn36)
    table.insert(world.gs.PlayerArray, clientBPs36)

    local sentPrefCodes = {}
    local clientAPcLocal = makeUObject("SurvivalPlayerController", "PC_ClientBob_L36", {
        Pawn = clientAPawn36,
        PlayerState = world.mateBPs,
        IsLocalPlayerController = makeCallableUFunc(function() return true end),
        ServerUpdateConnectionGroupIndex = makeCallableUFunc(function(_self, connId, grpIdx)
            table.insert(sentPrefCodes, { id = connId, grp = grpIdx })
        end),
    })
    local hostPcLocal = makeUObject("SurvivalPlayerController", "PC_HostAlice_L36", {
        Pawn = hostPawn36,
        PlayerState = world.hostPs,
        IsLocalPlayerController = makeCallableUFunc(function() return true end),
    })
    local pcClientAOnHost = makeUObject("SurvivalPlayerController", "PC_ClientA_OnHost_L36", {
        Pawn = clientAPawn36,
        PlayerState = world.mateBPs,
        IsLocalPlayerController = makeCallableUFunc(function() return false end),
    })

    local prefHook = capturedHooks["/Script/Maine.SurvivalPlayerController:ServerUpdateConnectionGroupIndex"]
    local craftHook = capturedHooks["/Script/Maine.InventoryComponent:ServerCraftRecipe"]
    local repairHook = capturedHooks["/Script/Maine.SurvivalPlayerCharacter:ServerRepairItem"]
    local leaveHook = capturedHooks["/Script/Maine.SurvivalGameState:MulticastNotifyPlayerLeave"]
    assertTrue(prefHook ~= nil and craftHook ~= nil and repairHook ~= nil and leaveHook ~= nil,
        "必须注册客机偏好、制作/修理裁决与玩家离房 Hook")

    local function runHostTick(hostCfg, dt)
        world.isHost = true
        world.pc = hostPcLocal
        writeJsonFile(modDataDir .. "\\config.json", hostCfg)
        stepTick(dt or 1.0)
    end
    local function runClientATick(clientCfg, dt)
        world.isHost = false
        world.pc = clientAPcLocal
        writeJsonFile(modDataDir .. "\\config.json", clientCfg)
        stepTick(dt or 1.0)
    end

    -- 1) 原版房主未装兼容 Mod（PlayerArray 无魔数 Score）：7 项字段维持原版且零发包
    runClientATick({
        damageEnabled = true, playerDamageMultiplier = 5.0, enemyDamageMultiplier = 2.0,
        instantBuildEnabled = true, freeCraftEnabled = true, unlockAllRecipes = true,
        teamFreeCraftEnabled = true, teamUnlockAllRecipes = true,
        keepInventoryOnDeath = true, noDeathDurabilityPenalty = true,
    })
    assertNear(clientCdo.PlayerDamageMultiplier, 1.0, 0.0001, "客机严禁覆写本地 PlayerDamageMultiplier")
    assertNear(clientCdo.EnemyDamageMultiplier, 1.0, 0.0001, "客机严禁覆写本地 EnemyDamageMultiplier")
    assertEq(clientCdo.bAutoCompleteBuildings, false, "客机严禁覆写本地 bAutoCompleteBuildings")
    assertEq(clientCdo.DeathBehavior, 0, "客机严禁覆写本地 DeathBehavior")
    assertNear(clientCdo.ItemDurabilityPenaltyOnDeathPercentage, 0.10, 0.0001, "客机严禁覆写本地死亡耐久惩罚")
    assertEq(clientCdo.bRecipesRequireIngredients, true, "原版房主未装兼容 Mod 时，客机免费制作必须维持原版规则")
    assertEq(clientCdo.bUnlockAllRecipes, false, "原版房主未装兼容 Mod 时，客机解锁配方必须维持原版规则")
    assertEq(#sentPrefCodes, 0, "加入原版房主时严禁发送客机偏好 RPC")
    local stVanilla = readJsonFile(modDataDir .. "\\status.json")
    assertEq(stVanilla.hostCraftSynced, false, "加入原版房主时 hostCraftSynced 应为 false")
    assertEq(stVanilla.clientFreeCraftConfirmed, false, "原版房主下 clientFreeCraftConfirmed 应为 false")
    assertEq(stVanilla.clientFreeCraftPending, false, "原版房主下 clientFreeCraftPending 应为 false")

    -- 2) CRAFT-01A 版本边界：上一轮旧候选房主仅广播 7104000..7104003 且无客机确认槽 -> 绝不识别为支持个人免费制作
    world.hostPs.Score = 7104000.0
    world.mateBPs.Score = 0.0
    runClientATick({ freeCraftEnabled = true, unlockAllRecipes = false, teamFreeCraftEnabled = false, teamUnlockAllRecipes = false })
    assertEq(clientCdo.bRecipesRequireIngredients, true, "面对上一轮旧候选房主(7104000)，新客机严禁提前点亮个人免费制作")
    assertEq(#sentPrefCodes, 0, "面对上一轮旧候选房主，新客机不得发送个人偏好 RPC")
    local stLegacyHost = readJsonFile(modDataDir .. "\\status.json")
    assertEq(stLegacyHost.hostCraftSynced, false, "上一轮旧候选房主不得被识别为兼容个人免费制作")
    assertEq(stLegacyHost.liveFreeCraft, false, "上一轮旧候选房主下 liveFreeCraft 必须为 false")

    world.hostPs.Score = 7104001.0
    runClientATick({ freeCraftEnabled = true, unlockAllRecipes = false, teamFreeCraftEnabled = false, teamUnlockAllRecipes = false })
    assertEq(clientCdo.bRecipesRequireIngredients, true, "面对上一轮旧候选房主(7104001)同样保持原版不误认兼容")
    assertEq(#sentPrefCodes, 0, "面对上一轮旧候选房主(7104001)不得发送个人偏好 RPC")

    -- 3) CRAFT-01A 核心复现：同版 v2 房主全队关闭；客机开启个人开关后延迟房主处理 -> 必须显示待同步且不提前点亮！
    local hostOffCfg = {
        freeCraftEnabled = false, unlockAllRecipes = false,
        teamFreeCraftEnabled = false, teamUnlockAllRecipes = false,
    }
    runHostTick(hostOffCfg)
    assertTrue(world.hostPs.Score >= 10485760.0 and world.hostPs.Score <= 11534335.0,
        "v2 房主应向真房主 Score 写入 0xA00000 段房主信标")
    assertTrue(world.mateBPs.Score >= 11534336.0 and world.mateBPs.Score <= 12582911.0,
        "v2 房主应向客机 A Score 写入 0xB00000 段客机确认槽")
    assertTrue(clientBPs36.Score >= 11534336.0 and clientBPs36.Score <= 12582911.0,
        "v2 房主应向客机 B Score 写入 0xB00000 段客机确认槽")

    -- 客机 A 先以个人关闭入房 -> 已确认原版，0 发包
    runClientATick({ freeCraftEnabled = false, unlockAllRecipes = false, teamFreeCraftEnabled = false, teamUnlockAllRecipes = false })
    local stClientInit = readJsonFile(modDataDir .. "\\status.json")
    assertEq(stClientInit.hostCraftSynced, true, "v2 同版房主应被客机确认为兼容")
    assertEq(stClientInit.hostFreeCraft, false, "房主全队关闭时 hostFreeCraft 应为 false")
    assertEq(stClientInit.liveFreeCraft, false, "个人未勾时 liveFreeCraft 应为 false")
    assertEq(stClientInit.clientFreeCraftConfirmed, false, "个人未勾时 clientFreeCraftConfirmed 应为 false")
    assertEq(stClientInit.clientFreeCraftPending, false, "个人未勾且房主未开时 clientFreeCraftPending 应为 false")
    assertEq(#sentPrefCodes, 0, "个人开关与房主一致时无需发送偏好 RPC")

    -- 客机 A 勾选个人免费制作，但延迟房主处理 RPC
    runClientATick({ freeCraftEnabled = true, unlockAllRecipes = false, teamFreeCraftEnabled = false, teamUnlockAllRecipes = false })
    assertEq(#sentPrefCodes, 1, "客机勾选个人免费制作后应立即发送 1 次 v2 偏好 RPC")
    assertTrue(sentPrefCodes[1].id >= 12582912 and sentPrefCodes[1].id <= 13631487, "偏好 RPC 应使用 0xC00000 段 v2 编码")
    assertEq(sentPrefCodes[1].grp, 0, "GroupIndex 应固定传 0")
    assertEq(clientCdo.bRecipesRequireIngredients, true, "房主尚未确认前，客机本地制作不得提前点亮")
    local stPendingOn = readJsonFile(modDataDir .. "\\status.json")
    assertEq(stPendingOn.hostCraftSynced, true, "等待确认期间仍保持 hostCraftSynced=true")
    assertEq(stPendingOn.liveFreeCraft, false, "房主未确认前 liveFreeCraft 必须为 false")
    assertEq(stPendingOn.clientFreeCraftConfirmed, false, "房主未确认前 clientFreeCraftConfirmed 必须为 false")
    assertEq(stPendingOn.clientFreeCraftPending, true, "房主未确认前 clientFreeCraftPending 必须为 true（显示待同步）")

    -- 房主在未收到偏好 RPC 前仍严格要求材料
    world.isHost = true
    world.pc = hostPcLocal
    craftHook.pre({ get = function() return clientAPawn36.InventoryComponent end })
    assertEq(clientCdo.bRecipesRequireIngredients, true, "房主尚未处理客机偏好前，制作裁决必须仍要求材料")
    craftHook.post({ get = function() return clientAPawn36.InventoryComponent end })

    -- 超过退避重传窗口（2.0s）仍未确认时应自动补发 1 次
    runClientATick({ freeCraftEnabled = true, unlockAllRecipes = false, teamFreeCraftEnabled = false, teamUnlockAllRecipes = false }, 2.0)
    assertEq(#sentPrefCodes, 2, "延迟超 1.8s 未获房主确认时应自动退避重传偏好 RPC")
    assertEq(sentPrefCodes[2].id, sentPrefCodes[1].id, "同一待同步状态的重传应携带相同编码与序号")

    -- 4) 房主处理客机 A 的偏好 RPC -> 立即写回客机 A 确认槽并放行客机 A 缺料制作，且不影响客机 B 与房主
    runHostTick(hostOffCfg)
    local netUpdatesBeforeAck = world.mateBPs._netUpdates
    prefHook.pre({ get = function() return pcClientAOnHost end }, { get = function() return sentPrefCodes[2].id end })
    assertTrue(world.mateBPs._netUpdates > netUpdatesBeforeAck, "房主收到偏好后应立即写回确认槽并 ForceNetUpdate")

    craftHook.pre({ get = function() return clientAPawn36.InventoryComponent end })
    assertEq(clientCdo.bRecipesRequireIngredients, false, "房主确认后，缺料客机 A 制作必须放行无材料")
    assertEq(clientCdo.bUnlockAllRecipes, false, "客机 A 未开全配方时不得误开 bUnlockAllRecipes")
    craftHook.post({ get = function() return clientAPawn36.InventoryComponent end })
    assertEq(clientCdo.bRecipesRequireIngredients, true, "客机 A 制作 Post-Hook 必须立刻还原房主 bRecipesRequireIngredients=true")

    repairHook.pre({ get = function() return clientAPawn36 end })
    assertEq(clientCdo.bRecipesRequireIngredients, false, "客机 A 修理装备同样应享个人免费")
    repairHook.post({ get = function() return clientAPawn36 end })
    assertEq(clientCdo.bRecipesRequireIngredients, true, "客机 A 修理完毕后应立刻还原")

    craftHook.pre({ get = function() return clientBPawn36.InventoryComponent end })
    assertEq(clientCdo.bRecipesRequireIngredients, true, "未开启个人开关的客机 B 必须继续按原版材料规则")
    craftHook.post({ get = function() return clientBPawn36.InventoryComponent end })

    craftHook.pre({ get = function() return hostPawn36.InventoryComponent end })
    assertEq(clientCdo.bRecipesRequireIngredients, true, "全队与个人均关闭时房主本人必须继续按原版材料规则")
    craftHook.post({ get = function() return hostPawn36.InventoryComponent end })

    -- 客机 A 收到房主确认槽 -> 此时才正式点亮并清除待同步，且后续稳态不再重复发包
    runClientATick({ freeCraftEnabled = true, unlockAllRecipes = false, teamFreeCraftEnabled = false, teamUnlockAllRecipes = false })
    assertEq(clientCdo.bRecipesRequireIngredients, false, "收到房主确认后，客机 A 本地工作台应点亮免费制作")
    local stConfirmedOn = readJsonFile(modDataDir .. "\\status.json")
    assertEq(stConfirmedOn.liveFreeCraft, true, "收到房主确认后 liveFreeCraft 应为 true")
    assertEq(stConfirmedOn.clientFreeCraftConfirmed, true, "收到房主确认后 clientFreeCraftConfirmed 应为 true")
    assertEq(stConfirmedOn.clientFreeCraftPending, false, "收到房主确认后 clientFreeCraftPending 应为 false")

    runClientATick({ freeCraftEnabled = true, unlockAllRecipes = false, teamFreeCraftEnabled = false, teamUnlockAllRecipes = false }, 5.0)
    assertEq(#sentPrefCodes, 2, "房主确认收敛后稳态期间不得无谓重发偏好 RPC")

    -- 5) 客机 A 关闭个人开关并延迟房主处理 -> 同样等待房主确认（待同步关闭中），房主处理后彻底恢复材料要求
    runClientATick({ freeCraftEnabled = false, unlockAllRecipes = false, teamFreeCraftEnabled = false, teamUnlockAllRecipes = false })
    assertEq(#sentPrefCodes, 3, "客机关闭个人开关后应立即发送 v2 关闭 RPC")
    assertEq(clientCdo.bRecipesRequireIngredients, true, "客机关闭个人开关后本地不应继续点亮免费制作")
    local stPendingOff = readJsonFile(modDataDir .. "\\status.json")
    assertEq(stPendingOff.liveFreeCraft, false, "关闭待同步期间 liveFreeCraft 应为 false")
    assertEq(stPendingOff.clientFreeCraftConfirmed, true, "房主尚未处理关闭前 clientFreeCraftConfirmed 仍反映房主当前态 true")
    assertEq(stPendingOff.clientFreeCraftPending, true, "房主尚未处理关闭前 clientFreeCraftPending 必须为 true")

    world.isHost = true
    world.pc = hostPcLocal
    prefHook.pre({ get = function() return pcClientAOnHost end }, { get = function() return sentPrefCodes[3].id end })
    craftHook.pre({ get = function() return clientAPawn36.InventoryComponent end })
    assertEq(clientCdo.bRecipesRequireIngredients, true, "房主确认关闭后，客机 A 必须立即恢复材料要求")
    craftHook.post({ get = function() return clientAPawn36.InventoryComponent end })

    runClientATick({ freeCraftEnabled = false, unlockAllRecipes = false, teamFreeCraftEnabled = false, teamUnlockAllRecipes = false })
    local stConfirmedOff = readJsonFile(modDataDir .. "\\status.json")
    assertEq(stConfirmedOff.liveFreeCraft, false, "房主确认关闭后 liveFreeCraft 应为 false")
    assertEq(stConfirmedOff.clientFreeCraftConfirmed, false, "房主确认关闭后 clientFreeCraftConfirmed 应为 false")
    assertEq(stConfirmedOff.clientFreeCraftPending, false, "房主确认关闭后 clientFreeCraftPending 应为 false")

    -- 6) 房主仅开个人 vs 全队开关同步与离图清理
    runHostTick({ freeCraftEnabled = true, unlockAllRecipes = false, teamFreeCraftEnabled = false, teamUnlockAllRecipes = false })
    assertEq(clientCdo.bRecipesRequireIngredients, false, "房主仅开个人开关时房主本地 UI 应点亮")
    craftHook.pre({ get = function() return clientBPawn36.InventoryComponent end })
    assertEq(clientCdo.bRecipesRequireIngredients, true, "房主仅开个人开关时，未开启的客机 B 仍须按原版材料规则")
    craftHook.post({ get = function() return clientBPawn36.InventoryComponent end })
    assertEq(clientCdo.bRecipesRequireIngredients, false, "客机 B 制作结束后应恢复房主本地 UI 的个人状态")

    runHostTick({ freeCraftEnabled = false, unlockAllRecipes = false, teamFreeCraftEnabled = true, teamUnlockAllRecipes = true })
    craftHook.pre({ get = function() return clientBPawn36.InventoryComponent end })
    assertEq(clientCdo.bRecipesRequireIngredients, false, "房主全队开启时所有队友均享免费制作")
    assertEq(clientCdo.bUnlockAllRecipes, true, "房主全队开启时所有队友均享全配方解锁")
    craftHook.post({ get = function() return clientBPawn36.InventoryComponent end })

    runClientATick({ freeCraftEnabled = false, unlockAllRecipes = false, teamFreeCraftEnabled = false, teamUnlockAllRecipes = false })
    assertEq(clientCdo.bRecipesRequireIngredients, false, "房主全队双开时个人未勾的客机 A 也应自动生效免费制作")
    assertEq(clientCdo.bUnlockAllRecipes, true, "房主全队双开时个人未勾的客机 A 也应自动生效解锁全配方")
    local stTeamOn = readJsonFile(modDataDir .. "\\status.json")
    assertEq(stTeamOn.hostFreeCraft, true, "全队开启时 hostFreeCraft 应为 true")
    assertEq(stTeamOn.hostUnlockAllRecipes, true, "全队开启时 hostUnlockAllRecipes 应为 true")

    runHostTick(hostOffCfg)
    runClientATick({ freeCraftEnabled = false, unlockAllRecipes = false, teamFreeCraftEnabled = false, teamUnlockAllRecipes = false })
    assertEq(clientCdo.bRecipesRequireIngredients, true, "房主关闭全队开关后，个人未勾的客机必须立即还原 true")
    assertEq(clientCdo.bUnlockAllRecipes, false, "房主关闭全队开关后，个人未勾的客机必须立即还原 false")

    -- 房主离图还原：必须同时清空房主与全部客机 PlayerState.Score 为 0.0
    runHostTick(hostOffCfg)
    local savedHostPs = world.hostPs
    local savedClientAPs = world.mateBPs
    local savedClientBPs = clientBPs36
    world.inWorld = false
    stepTick(1.0)
    assertNear(savedHostPs.Score, 0.0, 0.01, "房主退回主菜单时必须将房主 PlayerState.Score 还原为 0.0")
    assertNear(savedClientAPs.Score, 0.0, 0.01, "房主退回主菜单时必须将客机 A PlayerState.Score 还原为 0.0")
    assertNear(savedClientBPs.Score, 0.0, 0.01, "房主退回主菜单时必须将客机 B PlayerState.Score 还原为 0.0")
end)

runCase("L36b: CRAFT-02 发送端与接收端双重房主核验（仅队友残留旧值/伪造信标绝不误认，真房主就绪后仅跟随真房主）", function()
    local cdo36b = makeUObject(
        "BP_NormalModeSettings_C",
        "BP_NormalModeSettings_C /Game/Blueprints/GameModes/BP_NormalModeSettings.Default__BP_NormalModeSettings_C_L36b",
        {
            GameDifficulty = 1,
            PlayerDamageMultiplier = 1.0,
            EnemyDamageMultiplier = 1.0,
            bAutoCompleteBuildings = false,
            bRecipesRequireIngredients = true,
            bUnlockAllRecipes = false,
            DeathBehavior = 0,
            ItemDurabilityPenaltyOnDeathPercentage = 0.10,
        }
    )

    local function makeCallableUFunc(fn)
        return setmetatable({}, { __call = function(_, ...) return fn(...) end })
    end

    -- 1) 发送端：房主本地 PlayerState 暂缺且队友排第一时，绝不写入队友 Score
    local _, _, hostPawn36b, mateBPawn36b = buildWorld({ worldTag = "T36b_HostVerify", isHost = true, gms = cdo36b })
    local realHostPs = world.hostPs
    local mateBPs = world.mateBPs
    local mateCPawn36b, mateCPs36b = makePlayer({
        name = "TeammateDave",
        guid = { A = 21, B = 22, C = 23, D = 24 },
        x = 7000, y = 7000, z = 500,
    })
    table.insert(world.teammates, mateCPawn36b)
    world.gs.PlayerArray = { mateBPs, realHostPs, mateCPs36b }
    world.pc.PlayerState = nil
    hostPawn36b.PlayerState = nil
    writeJsonFile(modDataDir .. "\\config.json", {
        freeCraftEnabled = false, unlockAllRecipes = false,
        teamFreeCraftEnabled = true, teamUnlockAllRecipes = false,
    })
    stepTick(1.0)
    assertNear(mateBPs.Score, 0.0, 0.01, "房主状态暂缺且队友排第一时，严禁写入队友 Score")
    assertNear(realHostPs.Score, 0.0, 0.01, "房主状态暂缺时应等待就绪，不误写任何玩家")

    -- 2) 房主端若错返远端客机控制器（IsLocalPlayerController 为 UFunction userdata 返回 false），同样绝不写入队友
    world.pc = makeUObject("SurvivalPlayerController", "PC_RemoteGuest_L36b", {
        Pawn = mateBPawn36b,
        PlayerState = mateBPs,
        IsLocalPlayerController = makeCallableUFunc(function() return false end),
    })
    stepTick(1.0)
    assertNear(mateBPs.Score, 0.0, 0.01, "远端客机控制器排第一时严禁写入队友 Score")

    -- 3) CRAFT-02 接收端精确复现：
    --    先借一次独立房主视角给队友 mateBPs 生成一枚合法的 v2 房主信标（模拟队友残留上一轮同步值），
    --    再回到真房主无信号(0.0)、客机 Dave(mateCPs36b)无信号(0.0)、仅队友 Bob(mateBPs)残留同步值的场景！
    world.isHost = true
    world.pc = makeUObject("SurvivalPlayerController", "PC_TempMateHost_L36b", {
        Pawn = mateBPawn36b,
        PlayerState = mateBPs,
        IsLocalPlayerController = makeCallableUFunc(function() return true end),
    })
    writeJsonFile(modDataDir .. "\\config.json", {
        freeCraftEnabled = false, unlockAllRecipes = false,
        teamFreeCraftEnabled = true, teamUnlockAllRecipes = true,
    })
    stepTick(1.0)
    local staleMateV2Beacon = mateBPs.Score
    assertTrue(staleMateV2Beacon >= 10485760.0 and staleMateV2Beacon <= 11534335.0, "应构造出真实的队友残留 v2 房主信标")

    -- 清除真房主与客机 Dave 的信号，仅保留队友 Bob 的残留值
    realHostPs.Score = 0.0
    mateCPs36b.Score = 0.0
    mateBPs.Score = staleMateV2Beacon
    local daveSentRpcs = {}
    local davePc = makeUObject("SurvivalPlayerController", "PC_ClientDave_L36b", {
        Pawn = mateCPawn36b,
        PlayerState = mateCPs36b,
        IsLocalPlayerController = makeCallableUFunc(function() return true end),
        ServerUpdateConnectionGroupIndex = makeCallableUFunc(function(_self, connId, grpIdx)
            table.insert(daveSentRpcs, { id = connId, grp = grpIdx })
        end),
    })
    world.isHost = false
    world.pc = davePc
    writeJsonFile(modDataDir .. "\\config.json", {
        freeCraftEnabled = true, unlockAllRecipes = true,
        teamFreeCraftEnabled = false, teamUnlockAllRecipes = false,
    })
    stepTick(1.0)
    local stStaleV2 = readJsonFile(modDataDir .. "\\status.json")
    assertEq(stStaleV2.hostCraftSynced, false, "仅队友残留 v2 同步值、真房主无信号时，客机绝不可标为 hostCraftSynced=true")
    assertEq(stStaleV2.hostFreeCraft, false, "仅队友残留 v2 同步值时，绝不可误报房主开了全队免费制作")
    assertEq(stStaleV2.liveFreeCraft, false, "仅队友残留 v2 同步值时，客机绝不可点亮免费制作")
    assertEq(cdo36b.bRecipesRequireIngredients, true, "仅队友残留 v2 同步值时，必须保持原版材料规则")
    assertEq(#daveSentRpcs, 0, "仅队友残留 v2 同步值时，客机严禁上报个人偏好 RPC")

    -- 同场景换成旧版 7104001.0 残留值，同样严格拒绝
    mateBPs.Score = 7104001.0
    stepTick(1.0)
    local stStaleLegacy = readJsonFile(modDataDir .. "\\status.json")
    assertEq(stStaleLegacy.hostCraftSynced, false, "仅队友残留旧版 7104001 时必须拒绝同步")
    assertEq(stStaleLegacy.liveFreeCraft, false, "仅队友残留旧版 7104001 时绝不点亮")
    assertEq(#daveSentRpcs, 0, "仅队友残留旧版 7104001 时绝不上报 RPC")

    -- 4) 真房主就绪并发布（全队关闭）：房主写真房主信标与全部客机确认槽，并覆写队友残留值
    world.isHost = true
    world.pc = makeUObject("SurvivalPlayerController", "PC_RealHost_L36b", {
        Pawn = hostPawn36b,
        PlayerState = realHostPs,
        IsLocalPlayerController = makeCallableUFunc(function() return true end),
    })
    hostPawn36b.PlayerState = realHostPs
    writeJsonFile(modDataDir .. "\\config.json", {
        freeCraftEnabled = false, unlockAllRecipes = false,
        teamFreeCraftEnabled = false, teamUnlockAllRecipes = false,
    })
    stepTick(1.0)
    local realHostBeaconOff = realHostPs.Score
    assertTrue(realHostBeaconOff >= 10485760.0 and realHostBeaconOff <= 11534335.0, "真房主应写入真房主信标")
    assertTrue(mateBPs.Score >= 11534336.0 and mateBPs.Score <= 12582911.0, "真房主心跳应将队友残留旧值覆写为客机确认槽")
    assertTrue(mateCPs36b.Score >= 11534336.0 and mateCPs36b.Score <= 12582911.0, "真房主应为客机 Dave 写入确认槽")

    -- 纵深防御：即使此时人为在队友 Bob 上再次注入另一名玩家的 v2 信标，客机 Dave 也只跟随绑定 hostTag 的真房主（全队关闭）
    mateBPs.Score = staleMateV2Beacon
    world.isHost = false
    world.pc = davePc
    writeJsonFile(modDataDir .. "\\config.json", {
        freeCraftEnabled = false, unlockAllRecipes = false,
        teamFreeCraftEnabled = false, teamUnlockAllRecipes = false,
    })
    stepTick(1.0)
    local stFollowReal = readJsonFile(modDataDir .. "\\status.json")
    assertEq(stFollowReal.hostCraftSynced, true, "真房主就绪后客机应精确绑定真房主")
    assertEq(stFollowReal.hostFreeCraft, false, "客机必须只跟随真房主（全队关闭），忽略队友残留的全队开启信标")
    assertEq(stFollowReal.liveFreeCraft, false, "真房主全队关闭且客机个人关闭时 liveFreeCraft 必须为 false")
    assertEq(cdo36b.bRecipesRequireIngredients, true, "客机本地必须保持原版材料规则")

    -- 纵深防御：若真房主信标消失且有人把真房主信标复制到队友 Bob（hostTag 与 Bob 自身身份不匹配），客机同样拒绝！
    realHostPs.Score = 0.0
    mateBPs.Score = realHostBeaconOff
    stepTick(1.0)
    local stCopiedReject = readJsonFile(modDataDir .. "\\status.json")
    assertEq(stCopiedReject.hostCraftSynced, false, "把真房主信标复制到非房主队友时，因身份指纹不匹配必须拒绝")
    assertEq(stCopiedReject.liveFreeCraft, false, "伪造复制信标下绝不点亮")

    world.inWorld = false
    stepTick(1.0)
end)

runCase("L36c: CRAFT-01B 房主同房重生保留已确认客机偏好，玩家离房与真正换房时及时清理", function()
    local cdo36c = makeUObject(
        "BP_NormalModeSettings_C",
        "BP_NormalModeSettings_C /Game/Blueprints/GameModes/BP_NormalModeSettings.Default__BP_NormalModeSettings_C_L36c",
        {
            GameDifficulty = 1,
            PlayerDamageMultiplier = 1.0,
            EnemyDamageMultiplier = 1.0,
            bAutoCompleteBuildings = false,
            bRecipesRequireIngredients = true,
            bUnlockAllRecipes = false,
            DeathBehavior = 0,
            ItemDurabilityPenaltyOnDeathPercentage = 0.10,
        }
    )

    local function makeCallableUFunc(fn)
        return setmetatable({}, { __call = function(_, ...) return fn(...) end })
    end

    local _, _, hostPawn1, clientAPawn1 = buildWorld({ worldTag = "T36c_Room1", isHost = true, gms = cdo36c })
    local hostPs1 = world.hostPs
    local clientAPs1 = world.mateBPs
    local clientBPawn1, clientBPs1 = makePlayer({
        name = "TeammateEve",
        guid = { A = 31, B = 32, C = 33, D = 34 },
        x = 7600, y = 7600, z = 500,
    })
    table.insert(world.teammates, clientBPawn1)
    table.insert(world.gs.PlayerArray, clientBPs1)

    local hostPc1 = makeUObject("SurvivalPlayerController", "PC_Host_L36c", {
        Pawn = hostPawn1,
        PlayerState = hostPs1,
        IsLocalPlayerController = makeCallableUFunc(function() return true end),
    })
    local sentCodes = {}
    local clientAPcLocal = makeUObject("SurvivalPlayerController", "PC_ClientA_Local_L36c", {
        Pawn = clientAPawn1,
        PlayerState = clientAPs1,
        IsLocalPlayerController = makeCallableUFunc(function() return true end),
        ServerUpdateConnectionGroupIndex = makeCallableUFunc(function(_self, connId, grpIdx)
            table.insert(sentCodes, { id = connId, grp = grpIdx })
        end),
    })
    local clientAPcOnHost = makeUObject("SurvivalPlayerController", "PC_ClientA_OnHost_L36c", {
        Pawn = clientAPawn1,
        PlayerState = clientAPs1,
        IsLocalPlayerController = makeCallableUFunc(function() return false end),
    })

    local prefHook = capturedHooks["/Script/Maine.SurvivalPlayerController:ServerUpdateConnectionGroupIndex"]
    local craftHook = capturedHooks["/Script/Maine.InventoryComponent:ServerCraftRecipe"]
    local leaveHook = capturedHooks["/Script/Maine.SurvivalGameState:MulticastNotifyPlayerLeave"]

    -- 1) 房主在 Room1 发布全队关闭，客机 A 提交个人免费制作并由房主确认
    world.isHost = true
    world.pc = hostPc1
    writeJsonFile(modDataDir .. "\\config.json", {
        freeCraftEnabled = false, unlockAllRecipes = false,
        teamFreeCraftEnabled = false, teamUnlockAllRecipes = false,
    })
    stepTick(1.0)

    world.isHost = false
    world.pc = clientAPcLocal
    writeJsonFile(modDataDir .. "\\config.json", {
        freeCraftEnabled = true, unlockAllRecipes = false,
        teamFreeCraftEnabled = false, teamUnlockAllRecipes = false,
    })
    stepTick(1.0)
    assertEq(#sentCodes, 1, "客机 A 应提交 1 次个人偏好 RPC")

    world.isHost = true
    world.pc = hostPc1
    writeJsonFile(modDataDir .. "\\config.json", {
        freeCraftEnabled = false, unlockAllRecipes = false,
        teamFreeCraftEnabled = false, teamUnlockAllRecipes = false,
    })
    prefHook.pre({ get = function() return clientAPcOnHost end }, { get = function() return sentCodes[1].id end })
    local ackScoreBeforeRespawn = clientAPs1.Score

    craftHook.pre({ get = function() return clientAPawn1.InventoryComponent end })
    assertEq(cdo36c.bRecipesRequireIngredients, false, "房主重生前，已确认的客机 A 应免材料制作")
    craftHook.post({ get = function() return clientAPawn1.InventoryComponent end })

    -- 2) CRAFT-01B 核心复现：保持同一个 GameState，让房主 Pawn 短暂失效（死亡/重生中）并跨过多轮设置轮询
    hostPc1.Pawn = nil
    hostPawn1._valid = false
    stepTick(1.0)
    stepTick(1.0)
    stepTick(1.0)

    local stDuringRespawn = readJsonFile(modDataDir .. "\\status.json")
    assertEq(stDuringRespawn.inWorld, true, "同房房主 Pawn 暂不可用时不得误判为离图")
    assertNear(clientAPs1.Score, ackScoreBeforeRespawn, 0.01, "同房重生期间不得清空客机 A 确认槽")

    -- 房主重生过程中，客机 A 无需重传仍可免材料制作
    craftHook.pre({ get = function() return clientAPawn1.InventoryComponent end })
    assertEq(cdo36c.bRecipesRequireIngredients, false, "房主同房死亡重生期间，客机 A 已确认偏好不得丢失")
    craftHook.post({ get = function() return clientAPawn1.InventoryComponent end })

    -- 3) 房主在同一房间以新 Pawn 实例重生恢复：不重勾、不等定时重传，客机 A 立刻继续免材料，客机 B 仍需材料
    local hostPawnRespawned = makeUObject("SurvivalPlayerCharacter", "Char_HostAlice_Respawned", {
        PlayerGuid = hostPs1.PlayerGuid,
        PlayerState = hostPs1,
        K2_GetActorLocation = function() return { X = 1200, Y = 2200, Z = 300 } end,
        GetActorForwardVector = function() return { X = 1, Y = 0, Z = 0 } end,
        InventoryComponent = hostPawn1.InventoryComponent,
    })
    hostPc1.Pawn = hostPawnRespawned
    world.hostPawn = hostPawnRespawned
    stepTick(1.0)

    craftHook.pre({ get = function() return clientAPawn1.InventoryComponent end })
    assertEq(cdo36c.bRecipesRequireIngredients, false, "房主同房重生后无需偏好重传，客机 A 必须立刻继续免材料制作")
    craftHook.post({ get = function() return clientAPawn1.InventoryComponent end })

    craftHook.pre({ get = function() return clientBPawn1.InventoryComponent end })
    assertEq(cdo36c.bRecipesRequireIngredients, true, "房主重生后未开启个人开关的客机 B 仍须按原版材料规则")
    craftHook.post({ get = function() return clientBPawn1.InventoryComponent end })

    -- 4) 客机 A 真正离房（MulticastNotifyPlayerLeave）：立即清理其偏好与同步魔数
    leaveHook.pre({ get = function() return world.gs end }, { get = function() return clientAPs1 end })
    assertNear(clientAPs1.Score, 0.0, 0.01, "玩家离房时应立即清空其 PlayerState.Score 同步魔数")
    craftHook.pre({ get = function() return clientAPawn1.InventoryComponent end })
    assertEq(cdo36c.bRecipesRequireIngredients, true, "客机 A 离房后已登记偏好必须立即清除")
    craftHook.post({ get = function() return clientAPawn1.InventoryComponent end })

    -- 5) 真正换房/切档（新的 SurvivalGameState）：绝不沿用上一房间偏好
    prefHook.pre({ get = function() return clientAPcOnHost end }, { get = function() return sentCodes[1].id end })
    craftHook.pre({ get = function() return clientAPawn1.InventoryComponent end })
    assertEq(cdo36c.bRecipesRequireIngredients, false, "换房前 Room1 客机 A 偏好已重新生效")
    craftHook.post({ get = function() return clientAPawn1.InventoryComponent end })

    local oldRoomClientAPawn = clientAPawn1
    buildWorld({ worldTag = "T36c_Room2", isHost = true, gms = cdo36c })
    -- 故意在 Room2 中复用旧客机地址对象，验证换房时 remoteClientPrefs 已彻底清空
    table.insert(world.gs.PlayerArray, clientAPs1)
    stepTick(1.0)

    craftHook.pre({ get = function() return oldRoomClientAPawn.InventoryComponent end })
    assertEq(cdo36c.bRecipesRequireIngredients, true, "真正切换房间(新 GameState)后绝不可沿用旧房间客机偏好")
    craftHook.post({ get = function() return oldRoomClientAPawn.InventoryComponent end })

    world.inWorld = false
    stepTick(1.0)
end)
runCase("L37: UE4SS 热重载（Ctrl+R）同进程会话基准快照双免疫（CDO 游戏模式 + GlobalItemData 堆叠）与重启自动作废", function()
    -- 1. 模拟进程 A 启动（C++ 悬浮层写出 session.json）
    os.remove(modDataDir .. "\\runtime_baselines.json")
    writeJsonFile(modDataDir .. "\\session.json", { session = "s_test_proc_A", pid = 12345 })

    local hotCdo = makeUObject(
        "BP_RelaxedModeSettings_C",
        "BP_RelaxedModeSettings_C /Game/Blueprints/GameModes/BP_RelaxedModeSettings.Default__BP_RelaxedModeSettings_C_L37",
        {
            GameDifficulty = 0,
            PlayerDamageMultiplier = 1.25,
            EnemyDamageMultiplier = 0.50,
            bAutoCompleteBuildings = false,
            bRecipesRequireIngredients = true,
            bUnlockAllRecipes = false,
            DeathBehavior = 0,
            ItemDurabilityPenaltyOnDeathPercentage = 0.05,
        }
    )
    local hotEntries = {
        { tag = "Item.Stack.Resource", val = 10 },
        { tag = "Item.Stack.Equipment", val = 1 },
    }
    local hotGid = makeUObject("GlobalItemData", "GlobalItemData", {
        ItemStackBonusPerTier = 5,
        MaxDropStackSize = 10,
        _entries = hotEntries,
        StackSizes = {
            ForEach = function(_, cb)
                for _, e in ipairs(hotEntries) do
                    cb(
                        { get = function() return { TagName = makeFName(e.tag) } end },
                        { get = function() return e.val end, set = function(_, v) e.val = v end }
                    )
                end
            end,
        },
    })

    -- 首次加载 main.lua（进程 A 首次启动）
    assert(loadfile(mainLuaPath))()
    buildWorld({ worldTag = "T37_ProcA_Run1", isHost = true, gms = hotCdo, globalItemData = hotGid })
    writeJsonFile(modDataDir .. "\\config.json", {
        stackEnabled = true, stackMultiplier = 10,
        damageEnabled = true, playerDamageMultiplier = 2.0, enemyDamageMultiplier = 1.5,
        instantBuildEnabled = true, freeCraftEnabled = true, unlockAllRecipes = false,
        keepInventoryOnDeath = true, noDeathDurabilityPenalty = true,
    })
    stepTick(1.0)
    assertNear(hotCdo.PlayerDamageMultiplier, 2.50, 0.0001, "进程 A 首次生效玩家伤害应为 1.25 * 2.0 = 2.50x")
    assertNear(hotCdo.EnemyDamageMultiplier, 0.75, 0.0001, "进程 A 首次生效怪物伤害应为 0.50 * 1.5 = 0.75x")
    assertEq(hotEntries[1].val, 100, "进程 A 首次生效普通资源堆叠应为 10 * 10 = 100")
    assertEq(hotGid.ItemStackBonusPerTier, 50, "进程 A 首次生效堆叠升级加成应为 50")
    assertEq(hotGid.MaxDropStackSize, 100, "进程 A 首次生效最大掉落堆叠应为 100")

    local snapA = readJsonFile(modDataDir .. "\\runtime_baselines.json")
    assertTrue(snapA ~= nil and snapA.session == "s_test_proc_A", "必须落盘绑定当前进程 session 的基准快照")

    -- 2. 模拟同进程 UE4SS Ctrl+R 热重载（Lua 内存全部清空，但 UE 内存中的 hotCdo 与 hotGid 仍保留着已放大的 2.50 / 0.75 / 100）
    assert(loadfile(mainLuaPath))()
    stepTick(1.0)
    assertNear(hotCdo.PlayerDamageMultiplier, 2.50, 0.0001, "热重载后玩家伤害必须仍为 2.50x，绝不能二次叠乘成 5.00x")
    assertNear(hotCdo.EnemyDamageMultiplier, 0.75, 0.0001, "热重载后怪物伤害必须仍为 0.75x，绝不能二次叠乘成 1.125x")
    assertEq(hotEntries[1].val, 100, "热重载后普通资源堆叠必须仍为 100，绝不能二次叠乘成 1000")
    assertEq(hotGid.ItemStackBonusPerTier, 50, "热重载后堆叠升级加成必须仍为 50")
    assertEq(hotGid.MaxDropStackSize, 100, "热重载后最大掉落堆叠必须仍为 100")

    -- 热重载后关闭全部开关：必须按会话快照中的首次原版基准精确还原！
    writeJsonFile(modDataDir .. "\\config.json", {
        stackEnabled = false, stackMultiplier = 10,
        damageEnabled = false, playerDamageMultiplier = 2.0, enemyDamageMultiplier = 1.5,
        instantBuildEnabled = false, freeCraftEnabled = false, unlockAllRecipes = false,
        keepInventoryOnDeath = false, noDeathDurabilityPenalty = false,
    })
    stepTick(1.0)
    assertNear(hotCdo.PlayerDamageMultiplier, 1.25, 0.0001, "热重载后关闭伤害调整必须还原首次原版 1.25x")
    assertNear(hotCdo.EnemyDamageMultiplier, 0.50, 0.0001, "热重载后关闭伤害调整怪物必须还原首次原版 0.50x")
    assertEq(hotCdo.bAutoCompleteBuildings, false, "热重载后关闭秒建必须还原 false")
    assertEq(hotCdo.bRecipesRequireIngredients, true, "热重载后关闭免费制作必须还原 true")
    assertEq(hotCdo.DeathBehavior, 0, "热重载后关闭死亡保留必须还原 0")
    assertNear(hotCdo.ItemDurabilityPenaltyOnDeathPercentage, 0.05, 0.0001, "热重载后关闭耐久保护必须还原 0.05")
    assertEq(hotEntries[1].val, 10, "热重载后关闭堆叠倍率必须还原原版 10")

    -- 3. 模拟重启游戏进程 B（session.json 更新为 s_test_proc_B，且假设游戏官方更新后原版基准变为 1.30 / 0.60 / 堆叠 15）
    writeJsonFile(modDataDir .. "\\session.json", { session = "s_test_proc_B", pid = 67890 })
    local patchedCdo = makeUObject(
        "BP_RelaxedModeSettings_C",
        "BP_RelaxedModeSettings_C /Game/Blueprints/GameModes/BP_RelaxedModeSettings.Default__BP_RelaxedModeSettings_C_L37",
        {
            GameDifficulty = 0,
            PlayerDamageMultiplier = 1.30,
            EnemyDamageMultiplier = 0.60,
            bAutoCompleteBuildings = false,
            bRecipesRequireIngredients = true,
            bUnlockAllRecipes = false,
            DeathBehavior = 0,
            ItemDurabilityPenaltyOnDeathPercentage = 0.05,
        }
    )
    local patchedEntries = {
        { tag = "Item.Stack.Resource", val = 15 },
        { tag = "Item.Stack.Equipment", val = 1 },
    }
    local patchedGid = makeUObject("GlobalItemData", "GlobalItemData", {
        ItemStackBonusPerTier = 6,
        MaxDropStackSize = 15,
        _entries = patchedEntries,
        StackSizes = {
            ForEach = function(_, cb)
                for _, e in ipairs(patchedEntries) do
                    cb(
                        { get = function() return { TagName = makeFName(e.tag) } end },
                        { get = function() return e.val end, set = function(_, v) e.val = v end }
                    )
                end
            end,
        },
    })
    assert(loadfile(mainLuaPath))()
    buildWorld({ worldTag = "T37_ProcB_Run1", isHost = true, gms = patchedCdo, globalItemData = patchedGid })
    writeJsonFile(modDataDir .. "\\config.json", {
        stackEnabled = true, stackMultiplier = 4,
        damageEnabled = true, playerDamageMultiplier = 2.0, enemyDamageMultiplier = 1.0,
        instantBuildEnabled = false, freeCraftEnabled = false, unlockAllRecipes = false,
        keepInventoryOnDeath = false, noDeathDurabilityPenalty = false,
    })
    stepTick(1.0)
    assertNear(patchedCdo.PlayerDamageMultiplier, 2.60, 0.0001, "重启新进程后旧 session 快照必须自动作废，按新原版 1.30 * 2.0 = 2.60x 计算")
    assertNear(patchedCdo.EnemyDamageMultiplier, 0.60, 0.0001, "重启新进程后怪物按新原版 0.60 * 1.0 = 0.60x 计算")
    assertEq(patchedEntries[1].val, 60, "重启新进程后堆叠按新原版 15 * 4 = 60 计算")
end)

do
    local function ueArray(entries)
        function entries:GetArrayNum() return #self end
        return entries
    end

    -- 构造真实 UE4SS 4.0.0（30afe5ff）中 UFunction 返回 TArray<UObject*> 时每个元素的 RemoteUnrealParam 包装：
    -- 仅暴露 get / Get / set / Set / type，不包含 IsValid / GetAddress / GetClass。
    local function makeRemoteUnrealParam(innerObj)
        local current = innerObj
        return {
            get = function() return current end,
            Get = function() return current end,
            set = function(_, v) current = v end,
            Set = function(_, v) current = v end,
            type = function() return "RemoteUnrealParam" end,
        }
    end

    local function mutationWorld()
        local gms = buildWorld({ worldTag = "MutationTest" })
        gms.bPerksUnlocked = false
        local ueWorld = makeUObject("World", "MutationWorld", { GameState = world.gs })
        world.mutationViewport = makeUObject("GameViewportClient", "Viewport", { GetWorld = function() return ueWorld end })
        world.mutationLocalPC = world.pc
        world.mutationLocalPC.GetWorld = function() return ueWorld end
        world.mutationLocalPC.IsLocalPlayerController = function() return true end
        world.mutationLocalPC.HasAuthority = function() return world.isHost end
        local host = world.mutationLocalPC.PlayerState
        host.HasAuthority = function() return world.isHost end
        local guestPawn = world.teammates[2]
        local guest = guestPawn.PlayerState
        guest.HasAuthority = function() return world.isHost end
        -- 模拟房主进程中远端客机排在通用 helper 返回值第一位，验证仍能精准识别本机房主。
        world.pc = makeUObject("SurvivalPlayerController", "PC_Guest", { Pawn = guestPawn, PlayerState = guest })

        local recipes = makeUObject("DataTable", "Table_CraftingRecipes")
        local function tier(reward)
            return { Reward = { Recipes = ueArray(reward and { reward } or {}) } }
        end
        local rows = {
            KillAxe = { Tiers = ueArray({ tier(), tier(), tier() }) },
            MaxHealth = { Tiers = ueArray({ tier() }) },
            DiscoverJuiceBoxes = { Tiers = ueArray({ tier({ DataTable = recipes, RowName = FName("SmoothieFiber") }) }) },
        }
        local names = { "KillAxe", "MaxHealth", "DiscoverJuiceBoxes" }
        local perkTable = makeUObject("DataTable", "Table_Perks", {
            GetRowNames = function() return names end,
            FindRow = function(_, name) return rows[name] end,
        })
        gameInstanceMock.GlobalTableData = makeUObject("GlobalTableData", "GlobalTableData", {
            PerksTable = perkTable,
        })
        local function status(name, rank, equipped)
            return { PerkName = { Name = FName(name) }, Tier = rank, bEquipped = equipped }
        end
        local function component(owner, perkStatuses)
            return makeUObject("PerkComponent", "PersonalPerks", {
                GetOwner = function() return owner end,
                Perks = ueArray(perkStatuses),
                calls = 0,
                ActiveLoadout = 1,
                MaxEquippedPerks = 3,
                UnlockPerkTier = function(self, handle, rank)
                    assertTrue(inGameThreadDepth > 0, "突变写入必须在 GameThread")
                    assertEq(handle.DataTable, perkTable, "原版接口应收到真实突变表的行句柄")
                    local name = handle.RowName:ToString()
                    assertEq(rank, #rows[name].Tiers - 1, "应一次授予 0 起算的原版最高阶")
                    self.calls = self.calls + 1
                    if self.reject == name then return end
                    for _, entry in ipairs(self.Perks) do
                        if entry.PerkName.Name:ToString() == name then entry.Tier = rank end
                    end
                end,
            })
        end
        host.PerkComponent = component(host, {
            status("KillAxe", 0, true), status("MaxHealth", -1, false), status("DiscoverJuiceBoxes", -1, false),
        })
        guest.PerkComponent = component(guest, {
            status("KillAxe", 1, true), status("MaxHealth", 0, false), status("DiscoverJuiceBoxes", -1, false),
        })
        world.gs.PlayerArray = ueArray({
            makeRemoteUnrealParam(guest),
            makeRemoteUnrealParam(host),
        })
        return host.PerkComponent, guest.PerkComponent, gms, component, status
    end

    local function feedback()
        return assert(readJsonFile(modDataDir .. "\\status.json"))
    end

    runCase("L38: 房主「解锁我的突变并满阶」直解全部突变、保留装备套装成就、不触碰队友且幂等", function()
        local host, guest, gms = mutationWorld()
        stepTick()
        sendAction("unlock_my_perks_max")
        stepTick()

        assertEq(host.Perks[1].Tier, 2, "三阶突变应一次升至原版最高阶索引 2")
        assertEq(host.Perks[2].Tier, 0, "未解锁的单阶突变应解锁至索引 0")
        assertEq(host.Perks[3].Tier, 0, "带配方奖励的果汁盒突变不再拦死，应一并解锁")
        assertEq(host.Perks[1].bEquipped, true, "已装备突变不能被卸下")
        assertEq(host.Perks[2].bEquipped, false, "不得自动装备新突变")
        assertEq(host.ActiveLoadout, 1, "不得切换突变套装")
        assertEq(host.MaxEquippedPerks, 3, "不得篡改最大槽位")
        assertEq(gms.bPerksUnlocked, false, "不得改写全局 bPerksUnlocked（保留原版生存模式与成就）")
        assertEq(guest.calls, 0, "解锁我的突变时绝不修改联机队友")
        assertEq(guest.Perks[1].Tier, 1, "队友原有突变阶数保持不变")
        assertContains(feedback().lastMessage, "全部 3 项突变并满阶", "顶部状态栏应清晰反馈解锁数量")
        assertContains(feedback().lastMessage, "本次更新 3 项", "应准确汇报本次更新项数")

        -- 重复点击应完全幂等（0 次额外原版调用）
        sendAction("unlock_my_perks_max")
        stepTick()
        assertEq(host.calls, 3, "重复点击不得重复触发 UnlockPerkTier")
        assertContains(feedback().lastMessage, "已是最高阶", "全部满阶后再次点击应提示无需更新")
    end)

    runCase("L39: 房主「解锁全队突变并满阶」同步全队在线玩家、跳过离线/旁观并支持新队友后进幂等补齐", function()
        local host, guest, _, component, status = mutationWorld()
        -- 构造离线玩家（bIsInactive=true）与旁观者（bOnlySpectator=true），确保不被写入
        local inactivePs = makeUObject("SurvivalPlayerState", "PS_Inactive", {
            HasAuthority = function() return true end,
            bIsInactive = true,
        })
        inactivePs.PerkComponent = component(inactivePs, { status("KillAxe", -1, false) })
        local specPs = makeUObject("SurvivalPlayerState", "PS_Spectator", {
            HasAuthority = function() return true end,
            bOnlySpectator = true,
        })
        specPs.PerkComponent = component(specPs, { status("KillAxe", -1, false) })
        world.gs.PlayerArray = ueArray({
            makeRemoteUnrealParam(world.mutationLocalPC.PlayerState),
            makeRemoteUnrealParam(world.teammates[2].PlayerState),
            makeRemoteUnrealParam(inactivePs),
            makeRemoteUnrealParam(specPs),
        })

        stepTick()
        sendAction("unlock_all_perks_max")
        stepTick()

        assertEq(host.Perks[1].Tier, 2, "房主全部突变满阶")
        assertEq(host.Perks[2].Tier, 0, "房主单阶突变满阶")
        assertEq(host.Perks[3].Tier, 0, "房主果汁盒突变满阶")
        assertEq(guest.Perks[1].Tier, 2, "在线队友 KillAxe 应升至满阶")
        assertEq(guest.Perks[2].Tier, 0, "在线队友已满阶项保持不变")
        assertEq(guest.Perks[3].Tier, 0, "在线队友果汁盒突变应升至满阶")
        assertEq(guest.Perks[1].bEquipped, true, "保留在线队友已装备突变")
        assertEq(guest.calls, 2, "队友仅更新 2 项未满突变（跳过已满的 MaxHealth）")
        assertEq(inactivePs.PerkComponent.calls, 0, "离线 bIsInactive 玩家不得被写入")
        assertEq(specPs.PerkComponent.calls, 0, "旁观者不得被写入")
        assertContains(feedback().lastMessage, "全队 2 名在线玩家", "应回报在线全队人数")
        assertContains(feedback().lastMessage, "共更新 5 项", "房主 3 项 + 队友 2 项 = 共更新 5 项")

        -- 模拟新朋友中途加入房间：房主再点一次全队按钮，老队友 0 写入，只补齐新队友
        local latePs = makeUObject("SurvivalPlayerState", "PS_LateJoiner", {
            HasAuthority = function() return true end,
        })
        latePs.PerkComponent = component(latePs, {
            status("KillAxe", -1, false), status("MaxHealth", -1, false), status("DiscoverJuiceBoxes", -1, false),
        })
        world.gs.PlayerArray = ueArray({
            makeRemoteUnrealParam(world.mutationLocalPC.PlayerState),
            makeRemoteUnrealParam(world.teammates[2].PlayerState),
            makeRemoteUnrealParam(latePs),
        })
        sendAction("unlock_all_perks_max")
        stepTick()

        assertEq(host.calls, 3, "老房主应保持 0 次额外写入")
        assertEq(guest.calls, 2, "老队友应保持 0 次额外写入")
        assertEq(latePs.PerkComponent.calls, 3, "新加入队友的 3 项突变应全部补至满阶")
        assertEq(latePs.PerkComponent.Perks[1].Tier, 2, "新队友三阶突变满阶")
        assertContains(feedback().lastMessage, "为 1 名玩家共更新 3 项", "应精准反馈仅更新新进队友")

        -- 全队都已满阶后再次点击
        sendAction("unlock_all_perks_max")
        stepTick()
        assertEq(latePs.PerkComponent.calls, 3, "全部满阶后再次点击应零写入")
        assertContains(feedback().lastMessage, "均已是最高阶", "应提示全队无需更新")
    end)

    runCase("L40: 客机、读档中、游乐场模式与主菜单均严格零写入", function()
        local host, guest = mutationWorld()
        stepTick()

        -- 1. 联机客机（HasAuthority == false）：无论点击我的还是全队都必须严格零写入
        world.isHost = false
        sendAction("unlock_my_perks_max")
        stepTick()
        assertEq(host.calls, 0, "客机点我的突变必须零写入")
        assertContains(feedback().lastMessage, "仅房主可执行", "客机应收到由房主操作的明确提示")

        sendAction("unlock_all_perks_max")
        stepTick()
        assertEq(host.calls, 0, "客机点全队突变必须零写入")
        assertEq(guest.calls, 0, "客机点全队突变不得触碰队友")
        assertContains(feedback().lastMessage, "仅房主可执行", "客机应收到由房主操作的明确提示")
        world.isHost = true

        -- 2. 读档中与游乐场模式必须零写入
        world.mutationLoading = true
        sendAction("unlock_my_perks_max")
        stepTick()
        assertEq(host.calls, 0, "读档中必须零写入")
        assertContains(feedback().lastMessage, "正在加载", "应提示存档正在加载")
        world.mutationLoading = false

        -- 3. 退回主菜单（未进入世界）必须零写入
        world.inWorld = false
        world.mutationViewport = makeUObject("GameViewportClient", "EmptyViewport", { GetWorld = function() return nil end })
        stepTick()
        sendAction("unlock_all_perks_max")
        stepTick()
        assertEq(host.calls, 0, "主菜单点击必须零写入")
        assertContains(feedback().lastMessage, "尚未进入生存存档", "主菜单应提示尚未进入存档")
    end)

    runCase("L41: 原版升阶未生效或运行异常时中止并如实报告，绝不谎报成功", function()
        local host = mutationWorld()
        host.reject = "MaxHealth"
        stepTick()
        sendAction("unlock_my_perks_max")
        stepTick()

        assertEq(host.Perks[1].Tier, 2, "失败前成功的项保持原版升阶结果")
        assertEq(host.Perks[2].Tier, -1, "被原版拒绝的项未改变")
        assertEq(host.calls, 2, "遇到失败项应立即中止，不继续写后续突变")
        assertContains(feedback().lastMessage, "部分中止", "应如实报告部分中止")
        assertContains(feedback().lastMessage, "UE4SS.log", "应引导查看 UE4SS.log 排查详情")
    end)

    runCase("L42: 联机全队冒烟边界（PartyMembers 兜底去重、未知词条容错、单客机未就绪隔离与零旧字段）", function()
        local host, guest, _, component, status = mutationWorld()
        -- 1. 故意让 PlayerArray 仅含房主，验证从 PartyMembers 兜底收集在线客机且不重复处理房主
        world.gs.PlayerArray = ueArray({ makeRemoteUnrealParam(world.mutationLocalPC.PlayerState) })
        -- 2. 给房主塞入一条 PerksTable 中不存在的未知词条，验证 pcall 容错跳过而不阻断有效突变
        table.insert(host.Perks, status("DeprecatedUnknownPerk", -1, false))
        -- 3. 构造一名尚在加载中的客机（Perks 为空），验证不会阻断房主与已就绪客机，并回报带玩家名的部分中止
        local loadingGuestPs = makeUObject("SurvivalPlayerState", "PS_LoadingGuest", {
            HasAuthority = function() return true end,
            GetPlayerName = function() return "FriendLoading" end,
        })
        loadingGuestPs.PerkComponent = component(loadingGuestPs, {})
        table.insert(world.gs.PlayerArray, makeRemoteUnrealParam(loadingGuestPs))

        stepTick()
        sendAction("unlock_all_perks_max")
        stepTick()

        assertEq(host.Perks[1].Tier, 2, "房主有效突变应全部满阶")
        assertEq(host.Perks[2].Tier, 0, "房主单阶突变应满阶")
        assertEq(host.Perks[3].Tier, 0, "房主果汁盒突变应满阶")
        assertEq(guest.Perks[1].Tier, 2, "经 PartyMembers 兜底发现的已就绪客机也应满阶")
        assertEq(guest.Perks[3].Tier, 0, "客机果汁盒突变应满阶")
        assertContains(feedback().lastMessage, "部分中止", "存在未就绪客机时应如实提示部分中止")
        assertContains(feedback().lastMessage, "已更新 2 名玩家", "房主与已就绪客机均已成功更新")

        -- 4. 验证客机态 status.json 干净无旧协议残留字段（mutationTarget/mutationBlockReason 等已彻底移除）
        world.isHost = false
        stepTick()
        local clientSt = feedback()
        assertEq(clientSt.inWorld, true, "客机在存档中应上报 inWorld=true")
        assertEq(clientSt.isHost, false, "客机应上报 isHost=false")
        assertEq(clientSt.mutationTarget, nil, "不应残留旧 mutationTarget 字段")
        assertEq(clientSt.mutationBlockReason, nil, "不应残留旧 mutationBlockReason 字段")
        assertEq(clientSt.mutationFeedback, nil, "不应残留旧 mutationFeedback 字段")
        world.isHost = true
    end)
end

-- 清理本次测试在 lua/GroundedQoL/data 下产生的临时 JSON 文件
os.remove(modDataDir .. "\\config.json")
os.remove(modDataDir .. "\\actions.json")
os.remove(modDataDir .. "\\status.json")
os.remove(modDataDir .. "\\catalog.json")
os.remove(modDataDir .. "\\map_live.json")
os.remove(modDataDir .. "\\session.json")
os.remove(modDataDir .. "\\runtime_baselines.json")
os.execute('rmdir "' .. modDataDir .. '" >nul 2>&1')

origPrint(string.format("\n=== ALL %d LUA REGRESSION CASES PASSED ===", passedCount))
