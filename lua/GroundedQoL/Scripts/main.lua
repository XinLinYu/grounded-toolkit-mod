--[[
    文件：lua/GroundedQoL/Scripts/main.lua
    职责：GroundedQoL（禁闭求生体验增强工具箱）UE4SS v4.0.0 Lua 引擎逻辑层。
    核心架构：
      1. 纯游戏主线程单线程调度（启动期一次性 ExecuteInGameThread 统一安装 Hook 与 LoopInGameThreadWithDelay），
         彻底杜绝 UE4SS 4.x 后台 LoopAsync 调用 ExecuteInGameThread 并发踩踏 m_hook_lua 栈导致的闪退（见 ADR-0006）。
      2. 通过原子文件 IPC（data/*.json）与原生 C++ DX12/DX11 Dear ImGui 悬浮层解耦通信。
      3. 原地覆写运行时 USurvivalGameModeSettings（绝不切换为自定义模式），100% 保留 Steam 成就。
    核心功能：
      - 物品堆叠上限倍率（自动保护基础堆叠为 1 的装备）
      - 战斗伤害倍率、无材料秒建、免费制作、死亡背包保留与免除死亡耐久惩罚
      - 采集与掉落数量倍率（含草板搬运上限保护与自然拾取增量 Hook）
      - 一键找回掉落背包（唤醒远距 LOD、跳过空包与建筑战利品袋、前方扇形错开落地并同步联机坐标）
      - “M” 地图乳牙/高级乳牙/全游戏资源实时追踪、原版路标放置与全队资源扫描联动
]]

local UEHelpers = require("UEHelpers")
local json = require("json")
local Mutations = require("mutations")

-- ============================================================
-- 1. 路径初始化与原生 DX12/DX11 悬浮菜单 DLL 加载
-- ============================================================

--- 从当前脚本路径推导出 Mod 根目录（...\ue4ss\Mods\GroundedQoL），用于定位 DLL 与 data/ 通信目录。
local function getModRootDir()
    local src = debug.getinfo(1, "S").source or ""
    if src:sub(1, 1) == "@" then src = src:sub(2) end
    src = src:gsub("/", "\\")
    local dir = src:match("^(.*)\\Scripts\\[^\\]+$") or src:match("^(.*)\\[^\\]+$") or "."
    return dir
end

local MOD_DIR = getModRootDir()
local DATA_DIR = MOD_DIR .. "\\data"
local CONFIG_PATH = DATA_DIR .. "\\config.json"
local CATALOG_PATH = DATA_DIR .. "\\catalog.json"
local MAP_LIVE_PATH = DATA_DIR .. "\\map_live.json"
local STATUS_PATH = DATA_DIR .. "\\status.json"
local ACTIONS_PATH = DATA_DIR .. "\\actions.json"
local SESSION_PATH = DATA_DIR .. "\\session.json"
local BASELINES_PATH = DATA_DIR .. "\\runtime_baselines.json"

os.execute('mkdir "' .. DATA_DIR .. '" >nul 2>&1')

--- 统一带前缀的 UE4SS 控制台日志输出函数。
local function logInfo(msg)
    print("[GroundedQoL] " .. tostring(msg) .. "\n")
end

-- 加载原生 DX12/DX11 ImGui 悬浮菜单 DLL（仅通过 package.loadlib 触发 LoadLibraryA 与 DllMain 后台挂钩）
do
    local dllPath = MOD_DIR .. "\\GroundedQoLOverlay.dll"
    local f = io.open(dllPath, "rb")
    if f then
        f:close()
        local fn, err = package.loadlib(dllPath, "GroundedQoL_Bootstrap")
        if fn then
            logInfo("DX12/DX11 中文悬浮菜单 DLL 已加载: " .. dllPath)
        else
            logInfo("警告: 加载 GroundedQoLOverlay.dll 失败: " .. tostring(err))
        end
    else
        logInfo("未找到 GroundedQoLOverlay.dll: " .. dllPath)
    end
end

-- ============================================================
-- 2. 文件原子读写与默认配置
-- ============================================================

--- 以二进制模式读取文件全部内容，文件不存在或无法打开时返回 nil。
local function readAllText(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local content = f:read("*a")
    f:close()
    return content
end

--- 通过“写临时文件 + 替换重命名”原子写入文本，防止 C++ 悬浮层读到半截 JSON。
local function writeAtomicText(path, content)
    local tmp = path .. ".tmp"
    local f = io.open(tmp, "wb")
    if not f then return false end
    f:write(content)
    f:close()
    os.remove(path)
    local ok = os.rename(tmp, path)
    if not ok then
        -- 若目标文件瞬时被 C++ 端占用导致 rename 失败，降级为直接覆写
        local f2 = io.open(path, "wb")
        if f2 then
            f2:write(content)
            f2:close()
            os.remove(tmp)
            return true
        end
        return false
    end
    return true
end

--- 从同级或仓库根目录 VERSION 读取唯一版本号，文件不存在时回退至默认版本。
local function readModVersion()
    for _, p in ipairs({ MOD_DIR .. "\\VERSION", MOD_DIR .. "\\..\\..\\VERSION" }) do
        local raw = readAllText(p)
        if raw then
            local trimmed = raw:match("^%s*(.-)%s*$")
            if trimmed and trimmed ~= "" then
                return trimmed
            end
        end
    end
    return "1.1.2"
end

local MOD_VERSION = readModVersion()

--- 与 data/config.json 双向同步的运行时配置表（所有新开关默认偏向保守/不破坏原版规则）。
local cfg = {
    stackEnabled = true,
    stackMultiplier = 10,
    damageEnabled = true,
    playerDamageMultiplier = 1.5,
    enemyDamageMultiplier = 1.0,
    harvestEnabled = true,
    harvestMultiplier = 3,
    harvestAffectHauling = true,
    harvestAffectPickup = true,
    instantBuildEnabled = false,
    freeCraftEnabled = false,
    unlockAllRecipes = false,
    teamFreeCraftEnabled = false,
    teamUnlockAllRecipes = false,
    -- 死亡保护（默认关闭，按需开启；仅原地修改运行时设置，不影响 Steam 成就）
    keepInventoryOnDeath = false,
    noDeathDurabilityPenalty = false,
    showMilkMolars = true,
    showMegaMilkMolars = true,
    showScabColors = false,
    showCollectedMolars = false,
    showMapLabels = false,
    showMapLegend = true,
    mapIconScale = 1.0,
    imeCandidateMode = 0,
    autoCheckUpdate = true,
    ignoredUpdateVersion = "",
    trackedIds = {},
}

local lastConfigRaw = ""
local lastActionSession = ""
local lastActionSeq = 0
local lastStatusMessage = "插件已就绪，按 Insert 或 F8 打开中文菜单"
local lastStatusJson = ""
local lastMapLiveJson = ""
local lastCatalogJson = ""
local lastStackConfigKey = ""
local lastHarvestConfigKey = ""

-- ============================================================
-- 3. 缓存状态与辅助工具
-- ============================================================
-- 原版基准值缓存（见 ADR-0001）：
--   - GlobalItemData 与内置难度 USurvivalGameModeSettings 均为随进程常驻内存的单例/蓝图 CDO，
--     切存档或退回主菜单时引擎绝不会重置它们，因此其原版基准在进程内永不清空，并绑定进程 session 落盘以防 UE4SS 热重载复利；
--   - 仅非 CDO 的每局临时实例（如自定义模式实例）在切世界或离图时清理，避免 GC 地址复用。
local origStackSizes = {}
local origStackBonusPerTier = nil
local origMaxDropStackSize = nil
local lastStackSummary = ""

local cdoGameModeBaselines = {}          -- key=CDO 稳定完整对象名，进程内永不清空（免疫跨读档复利）
local transientGameModeBaselines = {}    -- key=非 CDO 实例完整对象名@地址，仅切世界/离图时清理
local activeModifiedGameModeHandles = {} -- key=baselineKey -> { obj, isCdo, key, base, touchedHostFields, touchedClientFields }
local baselineSessionId = nil            -- 当前游戏进程由常驻 C++ 悬浮层生成的唯一 session 标识
local baselineSnapshotLoaded = false     -- 是否已完成本轮脚本生命周期内的会话基准快照水合
local lastBaselineSnapshotJson = ""      -- 脏检查缓存，确保游玩稳态零无效写盘
local harvestBoostHits = 0 -- 当次进图实时生效的采集入包/搬运倍率计数（彻底替代旧的全图 LootComponent 扫表）
local spawnLootActiveDepth = {}       -- key=ULootComponent 地址 -> 当前并发调用深度（防 OnDeath->SpawnLoot 嵌套重复缩放）
local spawnLootRestoreMap = {}        -- key=ULootComponent 地址 -> 原版 Count 恢复记录（仅搬运物瞬时缩放）
local excludedSpawnedActorAddrs = {}  -- 本局内通过玩家丢弃/投掷/拆建生成的 ASpawnedItem 地址黑名单
local excludedItemObjAddrs = {}       -- 本局内被玩家丢弃/拆建返还的 UItem 对象地址黑名单
local recentExcludedDropEvents = {}   -- 近期玩家丢弃/拆建事件的空间兜底缓冲（防 C++ 内部新建 UItem 绕过地址表）
local inExcludedDropDepth = 0         -- 同步 Hook 深度：>0 时新生成的 ASpawnedItem 自动记入防刷黑名单
local inNonHarvestAddDepth = 0        -- 非采集入包调用深度（箱子转移/合并/制作/容器直取期间屏蔽入包倍率）
local inModExtraAddDepth = 0          -- 本插件溢出补发调用深度（防 ServerCreateAndAddItem 递归触发 AddItem 倍率）
local inAddItemDepth = 0              -- InventoryComponent:AddItem 同步执行深度（供 ClientOnItemAdded 精确识别 TryPickupItem 自动堆叠装备分支）
local foliagePickupActorAddrs = {}    -- 由 NotifySwapped(bFromDamage=false) 产生的天然植被直拾 ASpawnedItem 地址表
local foliagePickupItemAddrs = {}     -- 由 NotifySwapped(bFromDamage=false) 产生的天然植被直拾 UItem 地址表
local interactContextByPlayer = {}    -- 记录玩家当前/最近一次交互/触碰上下文（用于容器防护、直拾植被判定与装备栈增量溯源）
local pendingAddItemBoosts = {}       -- key=UInventoryComponent 地址 -> AddItem Pre/Post 共享待加倍栈
local pendingEquipBoosts = {}         -- key=UEquipmentComponent 地址 -> ServerEquipItem Pre/Post 共享待加倍栈
local recentEquipHandledByInv = {}    -- key=UInventoryComponent 地址 -> 刚由 ServerEquipItem 处理完的防重复记录
local recentlyBoostedItemAddrs = {}   -- key=UItem 地址 -> os.clock()（防止 TryPickupItem 分支 4 AddItem->ServerEquipItem 对同一物品二次倍增）
local cachedClassMap = {}             -- UClass 缓存表，供 obj:IsA(UClass) 正确校验类型

-- 引擎单件、高频世界对象与静态数据表句柄缓存（避免每帧/每秒重复 FindFirstOf 扫描 GObjects）
local cachedGlobalItemData = nil
local cachedGameState = nil
local cachedPawnAddr = nil
local cachedWidgetManager = nil
local cachedOEITextLib = nil
local cachedSlateLib = nil
local cachedLayoutLib = nil
local cachedStatics = nil
local cachedAllItemsTable = nil
local cachedHarvestNodesTable = nil
local cachedCharactersTable = nil
local cachedBestiaryTable = nil

-- 世界资源目录、本地化映射与乳牙统计缓存
local itemRowToZhName = {}
local surveyableRows = {}
local harvestTableByHint = {}
local charTableByHint = {}
local charTableRows = {}
local staticBestiaryCreatures = {}
local staticHarvestNodes = {}
local nodeClassToZhName = {}
local nodeClassToDropRows = {}
local creatureClassToZhName = {}
local catalogBuiltForWorld = nil
local worldEnterClock = 0
local worldInitialScanDone = false
local catalogList = {}
local catalogMetaById = {}
local worldPinBuckets = {}
local collectiblePins = {}
local molarStats = { unMilk = 0, totMilk = 0, unMega = 0, totMega = 0 }
local lastSurveyedName = ""
local foliagePinCache = {}

-- 常见未加载代理采集点的简体中文友好兜底名称（当远距离蓝图尚未流式加载时使用）
local NODE_FALLBACK_ZH = {
    food_mint = "薄荷糖",
    candy_spicy = "辛辣糖",
    candy_sour = "酸糖",
    candy_corn = "玉米糖",
    salt_cluster = "盐块矿点",
    acorn = "橡果",
    gum_node = "口香糖块",
    rock_clay = "黏土块",
    rock_pebble = "鹅卵石矿点",
    rock_armorstone1 = "脆性大理石矿点",
    rock_armorstone2 = "坚固大理石矿点",
    rock_armorstone3 = "至尊大理石矿点",
    rock_weaponstone1 = "脆性石英岩矿点",
    rock_weaponstone2 = "坚固石英岩矿点",
    rock_weaponstone3 = "至尊石英岩矿点",
    bombable_rock = "可炸裂岩石",
    spiderweb_sticky = "蜘蛛网",
    feather = "乌鸦羽毛",
    pinecone = "松果",
    burr = "毛刺球",
    berry = "树篱浆果",
    pupa = "虫蛹",
    splinter = "木刺",
    charcoal = "永燃木炭块",
    rust = "生锈螺丝/铁锈",
    toenail = "脚趾甲",
    lint = "棉絮/绒毛",
    cap_harvestable = "可采集蘑菇/菌盖",
    dst_hazeroot = "雾霾根茎",
    food_apple = "苹果核",
    food_hotdog = "热狗",
    food_donut = "甜甜圈",
    food_cookie = "曲奇饼干",
    muscle_sprout = "肌肉芽",
    pond_moss = "池塘苔藓",
    sunken_bone = "沉没骨头",
    scale_koi = "锦鲤鳞片",
    cattail = "香蒲",
    dandelion = "蒲公英",
    weed = "杂草/蒲公英茎",
}

--- 判断物品 RowName 是否属于需要肩扛的搬运物（草板、杂草茎等），用于采集倍率上限防卡顿控制。
local function isHaulingRowName(rowName)
    if not rowName then return false end
    local low = rowName:lower()
    return low:find("grassplank") ~= nil
        or low:find("stemweed") ~= nil
        or low:find("weedstem") ~= nil
        or low:find("plank") ~= nil
        or low == "log"
end

--- 安全检查 UE4SS UObject 代理是否仍然存活有效（避免 GC 回收后访问引发异常）。
local function safeValid(obj)
    if not obj then return false end
    local ok, v = pcall(function() return obj:IsValid() end)
    return ok and v == true
end

--- 安全解包 UE4SS FWeakObjectPtr / RemoteUnrealParam / UObject，返回存活的 UObject 或 nil。
local function unwrapWeakObject(val)
    if not val then return nil end
    if safeValid(val) then return val end
    local inner = nil
    pcall(function()
        if val.Get then
            local o = val:Get()
            if safeValid(o) then inner = o end
        elseif val.get then
            local o = val:get()
            if safeValid(o) then inner = o end
        end
    end)
    return inner
end

--- 缓存并获取指定 UE 脚本路径对应的 UClass 对象，用于兼容 UE4SS v4.0.0 的 obj:IsA(UClass)。
local function getCachedUClass(scriptClassPath)
    local cached = cachedClassMap[scriptClassPath]
    if safeValid(cached) then return cached end
    local ok, cls = pcall(StaticFindObject, scriptClassPath)
    if ok and safeValid(cls) then
        cachedClassMap[scriptClassPath] = cls
        return cls
    end
    return nil
end

--- 兼容 UE4SS v4.0.0 与离线单测的类型判定（优先传 UClass*，再兜底传字符串路径与短类名匹配）。
local function isAOf(obj, scriptClassPath, fallbackShortName)
    if not safeValid(obj) then return false end
    local clsObj = getCachedUClass(scriptClassPath)
    if safeValid(clsObj) then
        local ok, res = pcall(function() return obj.IsA and obj:IsA(clsObj) == true end)
        if ok and res then return true end
    end
    local okStr, resStr = pcall(function() return obj.IsA and obj:IsA(scriptClassPath) == true end)
    if okStr and resStr then return true end
    if fallbackShortName and fallbackShortName ~= "" then
        local cname = ""
        pcall(function() cname = obj:GetClass():GetFName():ToString() end)
        if cname == fallbackShortName then return true end
    end
    return false
end

--- 懒获取 AllItemsTable（供 Hook 回调内安全使用，不依赖后文函数定义顺序）。
local function ensureAllItemsTable()
    if safeValid(cachedAllItemsTable) then return cachedAllItemsTable end
    pcall(function()
        local gi = UEHelpers.GetGameInstance()
        if safeValid(gi) and safeValid(gi.GlobalTableData) and safeValid(gi.GlobalTableData.AllItemsTable) then
            cachedAllItemsTable = gi.GlobalTableData.AllItemsTable
        end
    end)
    if not safeValid(cachedAllItemsTable) then
        pcall(function()
            local gtd = FindFirstOf("GlobalTableData")
            if safeValid(gtd) and safeValid(gtd.AllItemsTable) then
                cachedAllItemsTable = gtd.AllItemsTable
            end
        end)
    end
    return cachedAllItemsTable
end

--- 将 UE4SS 返回的字符串/FString/FName/FText 统一安全转换为纯 Lua 字符串。
local function ueStringToLua(v)
    if not v then return "" end
    if type(v) == "string" then return v end
    local ok, s = pcall(function()
        if v.ToString then return v:ToString() end
        return tostring(v)
    end)
    if ok and type(s) == "string" then return s end
    return ""
end

--- 将 UE4 的 FGuid（A/B/C/D 四个 int32）归一化为可比较的字符串键；全零或无效返回空串。
local function guidToKey(g)
    if not g then return "" end
    local ok, a, b, c, d = pcall(function()
        return g.A or 0, g.B or 0, g.C or 0, g.D or 0
    end)
    if not ok then return "" end
    if a == 0 and b == 0 and c == 0 and d == 0 then return "" end
    return string.format("%d_%d_%d_%d", a, b, c, d)
end

--- 获取 OEITextLibrary 静态默认对象（用于把游戏内 FLocString 翻译为当前简体中文显示名）。
local function getOEITextLib()
    if safeValid(cachedOEITextLib) then return cachedOEITextLib end
    local ok, obj = pcall(StaticFindObject, "/Script/OEIText.Default__OEITextLibrary")
    if ok and safeValid(obj) then cachedOEITextLib = obj; return obj end
    return nil
end

--- 获取 SlateBlueprintLibrary 静态默认对象。
local function getSlateLib()
    if safeValid(cachedSlateLib) then return cachedSlateLib end
    local ok, obj = pcall(StaticFindObject, "/Script/UMG.Default__SlateBlueprintLibrary")
    if ok and safeValid(obj) then cachedSlateLib = obj; return obj end
    return nil
end

--- 获取 WidgetLayoutLibrary 静态默认对象（用于读取当前游戏视口分辨率）。
local function getWidgetLayoutLib()
    if safeValid(cachedLayoutLib) then return cachedLayoutLib end
    local ok, obj = pcall(StaticFindObject, "/Script/UMG.Default__WidgetLayoutLibrary")
    if ok and safeValid(obj) then cachedLayoutLib = obj; return obj end
    return nil
end

--- 获取 SurvivalGameplayStatics 静态默认对象（用于资源扫描判定、玩家 GUID 查表等）。
local function getSurvivalStatics()
    if safeValid(cachedStatics) then return cachedStatics end
    local ok, obj = pcall(StaticFindObject, "/Script/Maine.Default__SurvivalGameplayStatics")
    if ok and safeValid(obj) then cachedStatics = obj; return obj end
    return nil
end

--- 将 Grounded 的 FLocString 转为当前语言（简体中文）字符串；缺失词条返回空串。
local function locStringToZh(locStr)
    if not locStr then return "" end
    local lib = getOEITextLib()
    if not lib then return "" end
    local ok, txt = pcall(function()
        local ft = lib:GetLocStringText(locStr)
        if ft then return ft:ToString() end
        return ""
    end)
    if ok and type(txt) == "string" and txt ~= "" and not txt:find("Missing String") then
        return txt
    end
    return ""
end

--- 清洗蓝图类名（剥离包路径前缀、BP_ 前缀与 _C 后缀），便于展示和模糊匹配。
local function cleanClassName(fullOrShort)
    if not fullOrShort or fullOrShort == "" then return "" end
    local s = fullOrShort
    local afterDot = s:match("%.([^%.]+)$")
    if afterDot then s = afterDot end
    s = s:gsub("_C$", ""):gsub("^BP_", ""):gsub("^Default__", "")
    return s
end

--- 将英文名称归一为纯小写字母数字串，用于与 DataTable RowName 做容错匹配。
local function normalizeKey(s)
    return (s or ""):lower():gsub("[^a-z0-9]", "")
end

--- 为尚未流式加载完整实体的远距采集点提供简体中文兜底名称。
local function fallbackNodeZh(actorClsShort)
    local low = (actorClsShort or ""):lower()
    for pat, zh in pairs(NODE_FALLBACK_ZH) do
        if low:find(pat, 1, true) then
            return zh .. " (" .. actorClsShort .. ")"
        end
    end
    local nk = normalizeKey(actorClsShort)
    if harvestTableByHint[nk] then
        return harvestTableByHint[nk]
    end
    return actorClsShort
end

-- ============================================================
-- 4. 进程会话级原版基准快照 + 功能一：物品堆叠上限倍率（GlobalItemData.StackSizes）
-- ============================================================

--- 从 C++ 悬浮层启动时写入的 data/session.json 读取当前游戏进程唯一会话标识。
local function readProcessSessionId()
    local raw = readAllText(SESSION_PATH)
    if not raw or raw == "" then return nil end
    local ok, decoded = pcall(json.decode, raw)
    if ok and type(decoded) == "table" and type(decoded.session) == "string" and decoded.session ~= "" then
        return decoded.session
    end
    return nil
end

--- 将当前进程的 CDO 游戏模式原版基准与 GlobalItemData 堆叠原版基准原子写入会话快照（仅在首次采集新基准时触发）。
-- 目的：防止不重启游戏触发 UE4SS 热重载（Ctrl+R）时，Lua 内存清空导致已改写的 CDO / GlobalItemData 被再次当成原版基准复利叠乘。
local function saveRuntimeBaselineSnapshot()
    if not baselineSessionId or baselineSessionId == "" then
        baselineSessionId = readProcessSessionId()
    end
    if not baselineSessionId or baselineSessionId == "" then
        return
    end
    local payload = {
        session = baselineSessionId,
        gameModeCdo = cdoGameModeBaselines,
        stack = {
            sizes = origStackSizes,
            bonusPerTier = origStackBonusPerTier,
            maxDropStackSize = origMaxDropStackSize,
        },
    }
    local encoded = json.encode(payload)
    if encoded ~= lastBaselineSnapshotJson then
        lastBaselineSnapshotJson = encoded
        writeAtomicText(BASELINES_PATH, encoded)
    end
end

--- 在首次读取或写入任何常驻 UObject 基准前，按当前游戏进程 session 水合会话快照（重启进程后旧快照自动作废）。
local function ensureBaselineSessionSynced()
    if baselineSnapshotLoaded then return end
    baselineSnapshotLoaded = true

    local sid = readProcessSessionId()
    if not sid then
        return
    end
    baselineSessionId = sid

    local raw = readAllText(BASELINES_PATH)
    if not raw or raw == "" then
        return
    end
    local ok, snap = pcall(json.decode, raw)
    if not ok or type(snap) ~= "table" or snap.session ~= sid then
        -- 进程已重启或快照损坏：丢弃过期缓存，重新从干净的 UE 对象采集原版基准
        return
    end

    if type(snap.gameModeCdo) == "table" then
        for k, v in pairs(snap.gameModeCdo) do
            if type(k) == "string" and type(v) == "table" and cdoGameModeBaselines[k] == nil then
                local pVal = tonumber(v.player)
                local eVal = tonumber(v.enemy)
                if pVal and pVal > 0 and eVal and eVal > 0 then
                    cdoGameModeBaselines[k] = {
                        player = pVal,
                        enemy = eVal,
                        autoComplete = (v.autoComplete == true),
                        requireIngredients = (v.requireIngredients ~= false),
                        unlockAll = (v.unlockAll == true),
                        deathBehavior = tonumber(v.deathBehavior) or 0,
                        deathDurabilityPenalty = tonumber(v.deathDurabilityPenalty) or 0.1,
                    }
                end
            end
        end
    end

    if type(snap.stack) == "table" then
        if type(snap.stack.sizes) == "table" then
            for tagKey, baseSz in pairs(snap.stack.sizes) do
                local n = tonumber(baseSz)
                if type(tagKey) == "string" and n and n > 0 and origStackSizes[tagKey] == nil then
                    origStackSizes[tagKey] = n
                end
            end
        end
        if origStackBonusPerTier == nil and tonumber(snap.stack.bonusPerTier) ~= nil then
            origStackBonusPerTier = tonumber(snap.stack.bonusPerTier)
        end
        if origMaxDropStackSize == nil and tonumber(snap.stack.maxDropStackSize) ~= nil then
            origMaxDropStackSize = tonumber(snap.stack.maxDropStackSize)
        end
    end
    lastBaselineSnapshotJson = raw
end

--- 按配置倍率原地调整 GlobalItemData 的各类物品堆叠上限。
-- 自动跳过基础堆叠 <= 1 的武器/防具/工具，避免耐久或强化词条异常合并。
local function getStackConfigKey()
    return tostring(cfg.stackEnabled == true) .. ":" .. tostring(cfg.stackMultiplier or 1)
end

local function getHarvestConfigKey()
    return tostring(cfg.harvestEnabled == true)
        .. ":" .. tostring(cfg.harvestMultiplier or 1)
        .. ":" .. tostring(cfg.harvestAffectHauling == true)
        .. ":" .. tostring(cfg.harvestAffectPickup == true)
end

local function applyStackSizeMultiplier()
    ensureBaselineSessionSynced()

    local gid = cachedGlobalItemData
    if not safeValid(gid) then
        local ok, found = pcall(FindFirstOf, "GlobalItemData")
        if ok and safeValid(found) then
            gid = found
            cachedGlobalItemData = found
        else
            return
        end
    end

    local capturedNewBaseline = false
    if origStackBonusPerTier == nil then
        pcall(function()
            if gid.ItemStackBonusPerTier ~= nil then
                origStackBonusPerTier = gid.ItemStackBonusPerTier
                capturedNewBaseline = true
            end
        end)
    end
    if origMaxDropStackSize == nil then
        pcall(function()
            if gid.MaxDropStackSize ~= nil then
                origMaxDropStackSize = gid.MaxDropStackSize
                capturedNewBaseline = true
            end
        end)
    end

    local mult = (cfg.stackEnabled and cfg.stackMultiplier and cfg.stackMultiplier > 1) and cfg.stackMultiplier or 1
    local summaryParts = {}

    pcall(function()
        local idx = 0
        gid.StackSizes:ForEach(function(keyParam, valParam)
            idx = idx + 1
            local keyTag = "Tag_" .. tostring(idx)
            pcall(function()
                local k = keyParam:get()
                if k and k.TagName then
                    keyTag = k.TagName:ToString()
                end
            end)
            local curVal = valParam:get()
            if origStackSizes[keyTag] == nil then
                origStackSizes[keyTag] = curVal
                capturedNewBaseline = true
            end
            local baseVal = origStackSizes[keyTag]
            -- 保护基础堆叠 <= 1 的武器、防具、工具，防止耐久或强化异常合并
            if baseVal and baseVal > 1 then
                local target = math.min(9999, math.max(baseVal, math.floor(baseVal * mult + 0.5)))
                if curVal ~= target then
                    valParam:set(target)
                end
                local shortTag = keyTag:match("([^%.]+)$") or keyTag
                table.insert(summaryParts, string.format("%s:%d->%d", shortTag, baseVal, target))
            end
        end)
    end)

    if origStackBonusPerTier and origStackBonusPerTier > 0 then
        pcall(function()
            gid.ItemStackBonusPerTier = math.min(500, math.max(origStackBonusPerTier, math.floor(origStackBonusPerTier * mult + 0.5)))
        end)
    end
    if origMaxDropStackSize and origMaxDropStackSize > 0 then
        pcall(function()
            gid.MaxDropStackSize = math.min(9999, math.max(origMaxDropStackSize, math.floor(origMaxDropStackSize * mult + 0.5)))
        end)
    end

    if capturedNewBaseline then
        saveRuntimeBaselineSnapshot()
    end

    if #summaryParts > 0 then
        lastStackSummary = table.concat(summaryParts, " | ")
    end
end

-- ============================================================
-- 5. 功能二 & 功能五 & 死亡保护：原地覆写运行时 USurvivalGameModeSettings
-- ============================================================

--- 判断 USurvivalGameModeSettings 对象是否为随进程常驻内存的蓝图 CDO（如 Default__BP_NormalModeSettings_C）。
local function isGameModeSettingsCdo(gms, fullName)
    local fn = fullName or ""
    if fn == "" and safeValid(gms) then
        pcall(function() fn = gms:GetFullName() or "" end)
    end
    if fn:find("Default__", 1, true) ~= nil then
        return true
    end
    local low = fn:lower()
    if (low:find("bp_normalmodesettings", 1, true)
        or low:find("bp_relaxedmodesettings", 1, true)
        or low:find("bp_hardmodesettings", 1, true)
        or low:find("bp_creativemodesettings", 1, true)
        or low:find("bp_creativecreaturesmodesettings", 1, true)
        or low:find("bp_inventormodesettings", 1, true))
        and (not fn:match("_%d+$")) then
        return true
    end
    return false
end

--- 确保指定 USurvivalGameModeSettings 对象的原版基准已被安全锁定（常驻 CDO 进程内永不清空，非 CDO 临时实例按完整对象名独立管理）。
local function ensureGameModeBaseline(gms)
    if not safeValid(gms) then return nil, nil, false end
    ensureBaselineSessionSynced()

    local fullName = ""
    pcall(function() fullName = gms:GetFullName() or "" end)
    local addr = gms:GetAddress()
    local isCdo = isGameModeSettingsCdo(gms, fullName)
    local key = isCdo and ((fullName ~= "") and fullName or ("CDO@" .. tostring(addr)))
        or (fullName .. "@" .. tostring(addr))

    local store = isCdo and cdoGameModeBaselines or transientGameModeBaselines
    local base = store[key]
    if not base then
        local rawP = tonumber(gms.PlayerDamageMultiplier)
        if not rawP or rawP <= 0 then rawP = 1.0 end
        local rawE = tonumber(gms.EnemyDamageMultiplier)
        if not rawE or rawE <= 0 then rawE = 1.0 end
        local baseDeathBehavior = 0
        local baseDurPenalty = 0.1
        pcall(function() baseDeathBehavior = gms.DeathBehavior or 0 end)
        pcall(function() baseDurPenalty = gms.ItemDurabilityPenaltyOnDeathPercentage or 0.1 end)
        base = {
            player = rawP,
            enemy = rawE,
            autoComplete = (gms.bAutoCompleteBuildings == true),
            requireIngredients = (gms.bRecipesRequireIngredients ~= false),
            unlockAll = (gms.bUnlockAllRecipes == true),
            deathBehavior = baseDeathBehavior,
            deathDurabilityPenalty = baseDurPenalty,
        }
        store[key] = base
        if isCdo then
            saveRuntimeBaselineSnapshot()
        end
    end
    return key, base, isCdo
end

--- 将单个已改写的 USurvivalGameModeSettings 句柄按原版基准无损还原（仅还原对应角色曾改写过的权限分组字段）。
local function restoreGameModeSettingsEntry(entry)
    if not entry or not safeValid(entry.obj) or not entry.base then return end
    local gms = entry.obj
    local base = entry.base

    if entry.touchedHostFields then
        pcall(function()
            if math.abs((tonumber(gms.PlayerDamageMultiplier) or base.player) - base.player) > 0.0001 then
                gms.PlayerDamageMultiplier = base.player
            end
        end)
        pcall(function()
            if math.abs((tonumber(gms.EnemyDamageMultiplier) or base.enemy) - base.enemy) > 0.0001 then
                gms.EnemyDamageMultiplier = base.enemy
            end
        end)
        pcall(function()
            if gms.bAutoCompleteBuildings ~= base.autoComplete then
                gms.bAutoCompleteBuildings = base.autoComplete
            end
        end)
        pcall(function()
            if gms.DeathBehavior ~= base.deathBehavior then
                gms.DeathBehavior = base.deathBehavior
            end
        end)
        pcall(function()
            local curPen = gms.ItemDurabilityPenaltyOnDeathPercentage or 0.0
            if math.abs(curPen - base.deathDurabilityPenalty) > 0.0001 then
                gms.ItemDurabilityPenaltyOnDeathPercentage = base.deathDurabilityPenalty
            end
        end)
    end

    if entry.touchedClientFields then
        pcall(function()
            if gms.bRecipesRequireIngredients ~= base.requireIngredients then
                gms.bRecipesRequireIngredients = base.requireIngredients
            end
        end)
        pcall(function()
            if gms.bUnlockAllRecipes ~= base.unlockAll then
                gms.bUnlockAllRecipes = base.unlockAll
            end
        end)
    end
end

-- 房主↔客机双向纯内存状态同步模块（v2 协议，见 ADR-0001）：
-- 借用 UE4 原生服务端权威复制字段 APlayerState::Score（全游戏与 UI 蓝图均未使用且不写入存档），
-- 用 IEEE-754 float32 精确整数（< 2^24）划分互不重叠的三段编码：
--   1. 房主信标段 0xA00000..0xAFFFFF（仅写入当前房主 PlayerState::Score）：
--      编码 2-bit 全队开关 + 10-bit 房主身份指纹 hostTag + 8-bit 校验和；
--   2. 客机确认槽段 0xB00000..0xBFFFFF（由当前房主权威写入每位在线客机 PlayerState::Score）：
--      编码 2-bit 该客机已应用个人偏好 + 3-bit 确认序号 ackedSeq + 10-bit 当前房主 hostTag + 5-bit 校验和；
--   3. 客机偏好 RPC 段 0xC00000..0xCFFFFF（经 ServerUpdateConnectionGroupIndex 整型参数上行）：
--      编码 2-bit 期望个人偏好 + 3-bit 期望序号 prefSeq + 10-bit 目标房主 hostTag + 5-bit 校验和。
-- 历史旧版候选魔数（7104000..7104015）无客机确认槽，本轮客机严格拒绝识别为支持个人免费制作。
local HostCraftSync = {
    LEGACY_MAGIC_BASE = 7104000.0,
    LEGACY_MAGIC_MAX = 7104015.0,
    HOST_BEACON_BASE = 10485760.0, -- 0xA00000
    HOST_BEACON_MAX = 11534335.0,  -- 0xAFFFFF
    CLIENT_ACK_BASE = 11534336.0,  -- 0xB00000
    CLIENT_ACK_MAX = 12582911.0,   -- 0xBFFFFF
    CLIENT_RPC_BASE = 12582912.0,  -- 0xC00000
    CLIENT_RPC_MAX = 13631487.0,   -- 0xCFFFFF
    BIT_FREE_CRAFT = 1,
    BIT_UNLOCK_ALL = 2,
    CLIENT_RETRY_INTERVAL = 1.8,
    lastWrittenPs = nil,
    lastWrittenClientPs = {}, -- key=客机 PlayerState 地址 -> ps 对象（用于离图还原与离房清理）
    lastHostTag = nil,
    activeRoomKey = nil,
    clientSyncRoomKey = nil,
    clientDesiredSeq = 0,
    clientLastDesiredFree = false,
    clientLastDesiredUnlock = false,
    clientDirtyFree = false,
    clientDirtyUnlock = false,
    lastSentClientKey = nil,
    lastSentClientClock = 0,
    remoteClientPrefs = {},   -- key=远端客机 PlayerState 地址 -> { freeCraft = bool, unlockAll = bool, seq = int }
    craftOverrideStack = {},  -- 房主端按实际发起玩家临时切换 GameModeSettings 的重入栈
}

function HostCraftSync.unwrapObject(val)
    if val == nil then return nil end
    local okValid, hasIsValid = pcall(function() return type(val.IsValid) == "function" end)
    if okValid and hasIsValid then return val end
    local okGet, inner = pcall(function()
        if type(val.get) == "function" then return val:get() end
        if type(val.Get) == "function" then return val:Get() end
        return nil
    end)
    if okGet and inner ~= nil then return inner end
    return val
end

function HostCraftSync.arrayCount(list)
    if type(list) == "table" then return #list end
    if list == nil then return nil end
    local ok, count = pcall(function()
        if type(list.GetArrayNum) == "function" then return list:GetArrayNum() end
        return #list
    end)
    if ok and type(count) == "number" and count >= 0 and count % 1 == 0 then return count end
    return nil
end

function HostCraftSync.computeHostTag(ps)
    if not safeValid(ps) then return nil end
    local idKey = ""
    pcall(function() idKey = guidToKey(ps.PlayerGuid) end)
    if idKey == "" then
        pcall(function() idKey = guidToKey(ps:GetPlayerGuid()) end)
    end
    if idKey == "" then
        pcall(function()
            local pid = tonumber(ps.PlayerId)
            if pid and pid > 0 then idKey = "pid:" .. tostring(math.floor(pid)) end
        end)
    end
    if idKey == "" then
        pcall(function()
            local pn = ueStringToLua(ps:GetPlayerName())
            if pn ~= "" then idKey = "name:" .. pn:lower() end
        end)
    end
    if idKey == "" then return nil end
    local h = 2166136261 % 1021
    for i = 1, #idKey do
        h = (h * 131 + string.byte(idKey, i)) % 1021
    end
    return h + 1 -- 严格落在 [1..1021]（10-bit 非零稳定指纹）
end

function HostCraftSync.encodeHostBeacon(hostTag, teamMask)
    if type(hostTag) ~= "number" or hostTag < 1 or hostTag > 1023 then return nil end
    local mask = math.floor(tonumber(teamMask) or 0) % 4
    local tag = math.floor(hostTag)
    local csum = (tag * 37 + mask * 73 + 167) % 256
    return HostCraftSync.HOST_BEACON_BASE + csum * 4096 + tag * 4 + mask
end

function HostCraftSync.decodeHostBeacon(score)
    if type(score) ~= "number" then return nil end
    if score < HostCraftSync.HOST_BEACON_BASE - 0.25 or score > HostCraftSync.HOST_BEACON_MAX + 0.25 then
        return nil
    end
    local payload = math.floor(score - HostCraftSync.HOST_BEACON_BASE + 0.5)
    if math.abs((HostCraftSync.HOST_BEACON_BASE + payload) - score) > 0.25 then return nil end
    local mask = payload % 4
    local tag = math.floor(payload / 4) % 1024
    local csum = math.floor(payload / 4096)
    if tag < 1 or tag > 1023 then return nil end
    if csum ~= ((tag * 37 + mask * 73 + 167) % 256) then return nil end
    return {
        hostTag = tag,
        teamMask = mask,
        teamFree = (mask % 2) == 1,
        teamUnlock = (math.floor(mask / 2) % 2) == 1,
    }
end

function HostCraftSync.encodeClientAck(hostTag, personalMask, ackedSeq)
    if type(hostTag) ~= "number" or hostTag < 1 or hostTag > 1023 then return nil end
    local mask = math.floor(tonumber(personalMask) or 0) % 4
    local seq = math.floor(tonumber(ackedSeq) or 0) % 8
    local tag = math.floor(hostTag)
    local csum = (tag * 29 + mask * 13 + seq * 7 + 19) % 32
    return HostCraftSync.CLIENT_ACK_BASE + csum * 32768 + tag * 32 + seq * 4 + mask
end

function HostCraftSync.decodeClientAck(score)
    if type(score) ~= "number" then return nil end
    if score < HostCraftSync.CLIENT_ACK_BASE - 0.25 or score > HostCraftSync.CLIENT_ACK_MAX + 0.25 then
        return nil
    end
    local payload = math.floor(score - HostCraftSync.CLIENT_ACK_BASE + 0.5)
    if math.abs((HostCraftSync.CLIENT_ACK_BASE + payload) - score) > 0.25 then return nil end
    local mask = payload % 4
    local seq = math.floor(payload / 4) % 8
    local tag = math.floor(payload / 32) % 1024
    local csum = math.floor(payload / 32768)
    if tag < 1 or tag > 1023 then return nil end
    if csum ~= ((tag * 29 + mask * 13 + seq * 7 + 19) % 32) then return nil end
    return {
        hostTag = tag,
        personalMask = mask,
        ackedFree = (mask % 2) == 1,
        ackedUnlock = (math.floor(mask / 2) % 2) == 1,
        ackedSeq = seq,
    }
end

function HostCraftSync.encodeClientPrefRpc(hostTag, personalMask, prefSeq)
    if type(hostTag) ~= "number" or hostTag < 1 or hostTag > 1023 then return nil end
    local mask = math.floor(tonumber(personalMask) or 0) % 4
    local seq = math.floor(tonumber(prefSeq) or 0) % 8
    local tag = math.floor(hostTag)
    local csum = (tag * 31 + mask * 17 + seq * 11 + 23) % 32
    return math.floor(HostCraftSync.CLIENT_RPC_BASE) + csum * 32768 + tag * 32 + seq * 4 + mask
end

function HostCraftSync.decodeClientPrefRpc(connId)
    if type(connId) ~= "number" then return nil end
    if connId < HostCraftSync.CLIENT_RPC_BASE - 0.25 or connId > HostCraftSync.CLIENT_RPC_MAX + 0.25 then
        return nil
    end
    local payload = math.floor(connId - HostCraftSync.CLIENT_RPC_BASE + 0.5)
    if math.abs((HostCraftSync.CLIENT_RPC_BASE + payload) - connId) > 0.25 then return nil end
    local mask = payload % 4
    local seq = math.floor(payload / 4) % 8
    local tag = math.floor(payload / 32) % 1024
    local csum = math.floor(payload / 32768)
    if tag < 1 or tag > 1023 then return nil end
    if csum ~= ((tag * 31 + mask * 17 + seq * 11 + 23) % 32) then return nil end
    return {
        hostTag = tag,
        personalMask = mask,
        freeCraft = (mask % 2) == 1,
        unlockAll = (math.floor(mask / 2) % 2) == 1,
        prefSeq = seq,
    }
end

function HostCraftSync.isManagedScore(score)
    if type(score) ~= "number" then return false end
    if score >= HostCraftSync.LEGACY_MAGIC_BASE - 0.25 and score <= HostCraftSync.LEGACY_MAGIC_MAX + 0.25 then
        return true
    end
    if HostCraftSync.decodeHostBeacon(score) ~= nil then return true end
    if HostCraftSync.decodeClientAck(score) ~= nil then return true end
    return false
end

function HostCraftSync.resetClientSyncState()
    HostCraftSync.clientSyncRoomKey = nil
    HostCraftSync.clientDesiredSeq = 0
    HostCraftSync.clientLastDesiredFree = false
    HostCraftSync.clientLastDesiredUnlock = false
    HostCraftSync.clientDirtyFree = false
    HostCraftSync.clientDirtyUnlock = false
    HostCraftSync.lastSentClientKey = nil
    HostCraftSync.lastSentClientClock = 0
end

function HostCraftSync.isActivePlayerState(ps)
    if not safeValid(ps) then return false end
    local okSkip, skip = pcall(function()
        if ps.bIsInactive == true or ps.bIsInactive == 1 then return true end
        if ps.bOnlySpectator == true or ps.bOnlySpectator == 1 then return true end
        if ps.bIsABot == true or ps.bIsABot == 1 then return true end
        return false
    end)
    return not (okSkip and skip)
end

function HostCraftSync.isLocalController(pc)
    if not safeValid(pc) then return false end
    -- UE4SS 4.x 中 UFunction 为可调用 userdata（type ~= "function"），严禁用 type(...) == "function" 过滤
    local ok1, res1 = pcall(function() return pc:IsLocalPlayerController() end)
    if ok1 and res1 ~= nil then
        return res1 == true or res1 == 1
    end
    local ok2, res2 = pcall(function() return pc:IsLocalController() end)
    if ok2 and res2 ~= nil then
        return res2 == true or res2 == 1
    end
    local hasCheck = false
    pcall(function() hasCheck = (pc.IsLocalPlayerController ~= nil) or (pc.IsLocalController ~= nil) end)
    return not hasCheck
end

function HostCraftSync.collectGameStatePlayerStates(gs)
    local states = {}
    if not safeValid(gs) then return states end
    local seen = {}
    local function addRaw(rawPs)
        local ps = HostCraftSync.unwrapObject(rawPs)
        if not safeValid(ps) then return end
        local okAddr, addr = pcall(function() return ps:GetAddress() end)
        if not (okAddr and addr and addr ~= 0) then return end
        if seen[addr] then return end
        seen[addr] = true
        table.insert(states, { ps = ps, addr = addr })
    end
    pcall(function()
        local arr = gs.PlayerArray
        local count = HostCraftSync.arrayCount(arr)
        if type(count) == "number" then
            for i = 1, count do addRaw(arr[i]) end
        end
    end)
    pcall(function()
        local party = gs.PartyComponent
        local members = safeValid(party) and party.PartyMembers or nil
        local count = HostCraftSync.arrayCount(members)
        if type(count) == "number" then
            for i = 1, count do
                local pawn = HostCraftSync.unwrapObject(members[i])
                if safeValid(pawn) then addRaw(pawn.PlayerState) end
            end
        end
    end)
    return states
end

function HostCraftSync.isPlayerStateInList(ps, list)
    if not safeValid(ps) then return false end
    if #list == 0 then return true end
    local okAddr, addr = pcall(function() return ps:GetAddress() end)
    if not (okAddr and addr and addr ~= 0) then return false end
    for _, item in ipairs(list) do
        if item.addr == addr then return true end
    end
    return false
end

function HostCraftSync.readPlayerStateFromController(pc)
    if not HostCraftSync.isLocalController(pc) then return nil end
    local ps = nil
    pcall(function() ps = HostCraftSync.unwrapObject(pc.PlayerState) end)
    if HostCraftSync.isActivePlayerState(ps) then return ps end
    pcall(function()
        local pawn = HostCraftSync.unwrapObject(pc.Pawn)
        if safeValid(pawn) then ps = HostCraftSync.unwrapObject(pawn.PlayerState) end
    end)
    if HostCraftSync.isActivePlayerState(ps) then return ps end
    return nil
end

function HostCraftSync.getWorldContext(gs, pcIn)
    local worldObj = nil
    pcall(function()
        if UEHelpers.GetGameViewportClient then
            local vp = UEHelpers.GetGameViewportClient()
            if safeValid(vp) then
                local w = vp:GetWorld()
                if safeValid(w) then worldObj = w end
            end
        end
    end)
    if safeValid(worldObj) then return worldObj end
    pcall(function()
        if safeValid(gs) then
            local w = gs:GetWorld()
            if safeValid(w) then worldObj = w end
        end
    end)
    if safeValid(worldObj) then return worldObj end
    pcall(function()
        if safeValid(pcIn) then
            local w = pcIn:GetWorld()
            if safeValid(w) then worldObj = w end
        end
    end)
    if safeValid(worldObj) then return worldObj end
    return safeValid(gs) and gs or nil
end

function HostCraftSync.clearMagicScore(ps)
    if not safeValid(ps) then return end
    pcall(function()
        local cur = tonumber(ps.Score)
        if HostCraftSync.isManagedScore(cur) then
            ps.Score = 0.0
            pcall(function() ps:ForceNetUpdate() end)
        end
    end)
end

-- 严格解析本机玩家的活跃 PlayerState：优先原生 GetLocalSurvivalPlayerState / GetLocalSurvivalPlayerController，
-- 次选已验证为本机控制器的 pcIn，身份未就绪时返回 nil 等待，严禁回退到 PlayerArray[1] 或旧缓存。
function HostCraftSync.resolveHostPlayerState(gs, pcIn, gsStates)
    local states = gsStates or HostCraftSync.collectGameStatePlayerStates(gs)
    local statics = getSurvivalStatics()
    if safeValid(statics) then
        local worldCtx = HostCraftSync.getWorldContext(gs, pcIn)
        if safeValid(worldCtx) then
            local localPs = nil
            pcall(function()
                localPs = HostCraftSync.unwrapObject(statics:GetLocalSurvivalPlayerState(worldCtx))
            end)
            if HostCraftSync.isActivePlayerState(localPs) and HostCraftSync.isPlayerStateInList(localPs, states) then
                return localPs
            end
            local localPc = nil
            pcall(function()
                localPc = HostCraftSync.unwrapObject(statics:GetLocalSurvivalPlayerController(worldCtx))
            end)
            local pcPs = HostCraftSync.readPlayerStateFromController(localPc)
            if pcPs and HostCraftSync.isPlayerStateInList(pcPs, states) then
                return pcPs
            end
        end
    end
    if safeValid(pcIn) then
        local ps = HostCraftSync.readPlayerStateFromController(pcIn)
        if ps and HostCraftSync.isPlayerStateInList(ps, states) then
            return ps
        end
        return nil
    end
    local pc = UEHelpers.GetPlayerController()
    local ps = HostCraftSync.readPlayerStateFromController(pc)
    if ps and HostCraftSync.isPlayerStateInList(ps, states) then
        return ps
    end
    return nil
end

function HostCraftSync.resolveLocalPlayerController(gs, pcIn)
    local statics = getSurvivalStatics()
    if safeValid(statics) then
        local worldCtx = HostCraftSync.getWorldContext(gs, pcIn)
        if safeValid(worldCtx) then
            local lpc = nil
            pcall(function()
                lpc = HostCraftSync.unwrapObject(statics:GetLocalSurvivalPlayerController(worldCtx))
            end)
            if HostCraftSync.isLocalController(lpc) then
                local ps = HostCraftSync.readPlayerStateFromController(lpc)
                if ps and HostCraftSync.isPlayerStateInList(ps, HostCraftSync.collectGameStatePlayerStates(gs)) then
                    return lpc
                end
            end
        end
    end
    if HostCraftSync.isLocalController(pcIn) then
        return pcIn
    end
    if not safeValid(pcIn) then
        local pc = UEHelpers.GetPlayerController()
        if HostCraftSync.isLocalController(pc) then
            return pc
        end
    end
    return nil
end

function HostCraftSync.resolveInitiatorPlayerState(obj)
    local cur = HostCraftSync.unwrapObject(obj)
    if not safeValid(cur) then return nil end
    local function tryActor(actor)
        if not safeValid(actor) then return nil end
        local ps = nil
        pcall(function() ps = HostCraftSync.unwrapObject(actor.PlayerState) end)
        if HostCraftSync.isActivePlayerState(ps) then return ps end
        pcall(function() ps = HostCraftSync.unwrapObject(actor.LastValidPlayerState) end)
        if HostCraftSync.isActivePlayerState(ps) then return ps end
        local pawn = nil
        pcall(function() pawn = HostCraftSync.unwrapObject(actor.Pawn) end)
        if safeValid(pawn) then
            pcall(function() ps = HostCraftSync.unwrapObject(pawn.PlayerState) end)
            if HostCraftSync.isActivePlayerState(ps) then return ps end
            pcall(function() ps = HostCraftSync.unwrapObject(pawn.LastValidPlayerState) end)
            if HostCraftSync.isActivePlayerState(ps) then return ps end
        end
        local ctrl = nil
        pcall(function()
            ctrl = HostCraftSync.unwrapObject(actor:GetController())
        end)
        if safeValid(ctrl) then
            pcall(function() ps = HostCraftSync.unwrapObject(ctrl.PlayerState) end)
            if HostCraftSync.isActivePlayerState(ps) then return ps end
        end
        return nil
    end

    local direct = tryActor(cur)
    if direct then return direct end
    local owner = nil
    pcall(function() owner = HostCraftSync.unwrapObject(cur:GetOwner()) end)
    local fromOwner = tryActor(owner)
    if fromOwner then return fromOwner end
    local outer = nil
    pcall(function() outer = HostCraftSync.unwrapObject(cur:GetOuter()) end)
    return tryActor(outer)
end

function HostCraftSync.writeClientAckScore(ps, psAddr, hostTag, pref)
    if not safeValid(ps) or not hostTag then return false end
    local pMask = 0
    local pSeq = 0
    if pref then
        pMask = (pref.freeCraft and HostCraftSync.BIT_FREE_CRAFT or 0)
            + (pref.unlockAll and HostCraftSync.BIT_UNLOCK_ALL or 0)
        pSeq = math.floor(tonumber(pref.seq) or 0) % 8
    end
    local targetAck = HostCraftSync.encodeClientAck(hostTag, pMask, pSeq)
    if not targetAck then return false end
    local written = false
    pcall(function()
        local cur = tonumber(ps.Score)
        if cur == nil or math.abs(cur - targetAck) > 0.25 then
            ps.Score = targetAck
            pcall(function() ps:ForceNetUpdate() end)
        end
        if psAddr then
            HostCraftSync.lastWrittenClientPs[psAddr] = ps
        end
        written = true
    end)
    return written
end

function HostCraftSync.publish(gs, teamFreeCraftOn, teamUnlockAllOn, pcIn)
    local states = HostCraftSync.collectGameStatePlayerStates(gs)
    local ps = HostCraftSync.resolveHostPlayerState(gs, pcIn, states)
    if not safeValid(ps) then return false end
    local okAddr, psAddr = pcall(function() return ps:GetAddress() end)
    if not (okAddr and psAddr and psAddr ~= 0) then return false end
    local hostTag = HostCraftSync.computeHostTag(ps)
    if not hostTag then return false end

    local roomKey = nil
    if safeValid(gs) then
        pcall(function() roomKey = gs:GetAddress() end)
    end
    if roomKey ~= nil and HostCraftSync.activeRoomKey ~= nil and HostCraftSync.activeRoomKey ~= roomKey then
        HostCraftSync.remoteClientPrefs = {}
        HostCraftSync.lastWrittenClientPs = {}
    end
    HostCraftSync.activeRoomKey = roomKey
    HostCraftSync.lastHostTag = hostTag

    if safeValid(HostCraftSync.lastWrittenPs) then
        local okPrev, prevAddr = pcall(function() return HostCraftSync.lastWrittenPs:GetAddress() end)
        if okPrev and prevAddr ~= psAddr then
            HostCraftSync.clearMagicScore(HostCraftSync.lastWrittenPs)
        end
    end

    local activeAddrs = {}
    for _, item in ipairs(states) do
        if HostCraftSync.isActivePlayerState(item.ps) then
            activeAddrs[item.addr] = true
        end
    end
    for prefAddr, _ in pairs(HostCraftSync.remoteClientPrefs) do
        if not activeAddrs[prefAddr] or prefAddr == psAddr then
            HostCraftSync.remoteClientPrefs[prefAddr] = nil
        end
    end
    for trackedAddr, trackedPs in pairs(HostCraftSync.lastWrittenClientPs) do
        if not activeAddrs[trackedAddr] or trackedAddr == psAddr then
            HostCraftSync.clearMagicScore(trackedPs)
            HostCraftSync.lastWrittenClientPs[trackedAddr] = nil
        end
    end

    local mask = (teamFreeCraftOn and HostCraftSync.BIT_FREE_CRAFT or 0)
        + (teamUnlockAllOn and HostCraftSync.BIT_UNLOCK_ALL or 0)
    local targetScore = HostCraftSync.encodeHostBeacon(hostTag, mask)
    if not targetScore then return false end
    local published = false
    pcall(function()
        local cur = tonumber(ps.Score)
        if cur == nil or math.abs(cur - targetScore) > 0.25 then
            ps.Score = targetScore
            pcall(function() ps:ForceNetUpdate() end)
        end
        HostCraftSync.lastWrittenPs = ps
        published = true
    end)
    if not published then return false end

    -- 房主权威为每位在线客机的 PlayerState::Score 写入专属确认槽（绑定 hostTag 与已应用个人偏好），
    -- 既证明本房间由当前兼容房主权威托管，又向客机回传个人开关确认状态并自动覆写任何旧版残留值。
    for _, item in ipairs(states) do
        if item.addr ~= psAddr and activeAddrs[item.addr] then
            HostCraftSync.writeClientAckScore(item.ps, item.addr, hostTag, HostCraftSync.remoteClientPrefs[item.addr])
        end
        if item.addr ~= psAddr and not activeAddrs[item.addr] then
            HostCraftSync.clearMagicScore(item.ps)
        end
    end
    return true
end

function HostCraftSync.onPlayerLeave(gsObj, psObj)
    local gs = safeValid(gsObj) and gsObj or cachedGameState
    local isHost = false
    if safeValid(gs) then
        pcall(function() isHost = (gs:HasAuthority() == true) end)
    end
    if not isHost then return end

    local ps = HostCraftSync.unwrapObject(psObj)
    if not safeValid(ps) then return end
    local okAddr, psAddr = pcall(function() return ps:GetAddress() end)
    if okAddr and psAddr and psAddr ~= 0 then
        HostCraftSync.remoteClientPrefs[psAddr] = nil
        HostCraftSync.lastWrittenClientPs[psAddr] = nil
    end
    HostCraftSync.clearMagicScore(ps)
end

function HostCraftSync.restore()
    local ps = HostCraftSync.lastWrittenPs
    local clientPsMap = HostCraftSync.lastWrittenClientPs
    HostCraftSync.lastWrittenPs = nil
    HostCraftSync.lastWrittenClientPs = {}
    HostCraftSync.lastHostTag = nil
    HostCraftSync.activeRoomKey = nil
    HostCraftSync.remoteClientPrefs = {}
    HostCraftSync.craftOverrideStack = {}
    HostCraftSync.resetClientSyncState()
    HostCraftSync.clearMagicScore(ps)
    for _, cps in pairs(clientPsMap) do
        HostCraftSync.clearMagicScore(cps)
    end
end

-- 客机侧双向强验当前权威房主：
--   1. 本机活跃 PlayerState::Score 必须带有由当前服务端权威下发的 v2 客机确认槽（0xB00000，含 hostTag 与已应用个人偏好）；
--   2. 非本机活跃玩家中必须存在唯一一枚 v2 房主信标（0xA00000），其 hostTag 同时匹配该玩家自身身份指纹与本机确认槽的 hostTag。
-- 仅队友残留旧值、上一轮旧候选码（7104000..7104015）或无法核对来源时一律保守失败关闭，绝不点亮或上报。
function HostCraftSync.readFromGameState(gs, pcIn)
    if not safeValid(gs) then
        return false, false, false, false, false, 0, nil
    end
    local states = HostCraftSync.collectGameStatePlayerStates(gs)
    local localPs = HostCraftSync.resolveHostPlayerState(gs, pcIn, states)
    if not HostCraftSync.isActivePlayerState(localPs) then
        return false, false, false, false, false, 0, nil
    end
    local okLocalAddr, localAddr = pcall(function() return localPs:GetAddress() end)
    if not (okLocalAddr and localAddr and localAddr ~= 0) then
        return false, false, false, false, false, 0, nil
    end

    local localScore = nil
    pcall(function() localScore = tonumber(localPs.Score) end)
    local localAck = HostCraftSync.decodeClientAck(localScore)
    if not localAck then
        return false, false, false, false, false, 0, nil
    end

    local matchedBeacon = nil
    local matchedCount = 0
    for _, item in ipairs(states) do
        if item.addr ~= localAddr and HostCraftSync.isActivePlayerState(item.ps) then
            local s = nil
            pcall(function() s = tonumber(item.ps.Score) end)
            local beacon = HostCraftSync.decodeHostBeacon(s)
            if beacon then
                local itemTag = HostCraftSync.computeHostTag(item.ps)
                if itemTag ~= nil and itemTag == beacon.hostTag and beacon.hostTag == localAck.hostTag then
                    matchedCount = matchedCount + 1
                    matchedBeacon = beacon
                end
            end
        end
    end

    if matchedCount ~= 1 or not matchedBeacon then
        return false, false, false, false, false, 0, nil
    end

    return true,
        matchedBeacon.teamFree,
        matchedBeacon.teamUnlock,
        localAck.ackedFree,
        localAck.ackedUnlock,
        localAck.ackedSeq,
        localAck.hostTag
end

-- 客机向已确认的兼容房主上报本机个人免费制作/解锁配方偏好（带 hostTag 与 3-bit 序号；仅在待同步时按需发送与退避重试，零原版/旧版发包）。
function HostCraftSync.syncClientPrefToHost(gs, pcIn, hostTag, localFree, localUnlock, prefSeq)
    if not safeValid(gs) or not hostTag then return false end
    local targetPc = HostCraftSync.resolveLocalPlayerController(gs, pcIn)
    if not safeValid(targetPc) then return false end

    local mask = (localFree and HostCraftSync.BIT_FREE_CRAFT or 0)
        + (localUnlock and HostCraftSync.BIT_UNLOCK_ALL or 0)
    local seq = math.floor(tonumber(prefSeq) or 0) % 8
    local rpcCode = HostCraftSync.encodeClientPrefRpc(hostTag, mask, seq)
    if not rpcCode then return false end

    local gsAddr = 0
    local pcAddr = 0
    pcall(function() gsAddr = gs:GetAddress() or 0 end)
    pcall(function() pcAddr = targetPc:GetAddress() or 0 end)
    local syncKey = tostring(gsAddr) .. ":" .. tostring(pcAddr) .. ":" .. tostring(rpcCode)
    local now = os.clock()
    if HostCraftSync.lastSentClientKey == syncKey
        and (now - (HostCraftSync.lastSentClientClock or 0)) < HostCraftSync.CLIENT_RETRY_INTERVAL then
        return true
    end

    -- UE4SS 4.x 中 Server RPC 为可调用 UFunction userdata，必须直接 pcall 调用而非判断 type == "function"
    local okSent = pcall(function()
        targetPc:ServerUpdateConnectionGroupIndex(rpcCode, 0)
    end)
    if okSent then
        HostCraftSync.lastSentClientKey = syncKey
        HostCraftSync.lastSentClientClock = now
        return true
    end
    return false
end

-- 兼容房主接收客机 v2 个人制作偏好信号：核验 hostTag 后按客机 PlayerState 地址隔离记录，并立即回写该客机确认槽与强制网络同步。
function HostCraftSync.onServerReceiveClientPref(pcObj, connId)
    local rpc = HostCraftSync.decodeClientPrefRpc(connId)
    if not rpc then return end

    local gs = cachedGameState
    local isHost = false
    if safeValid(gs) then
        pcall(function() isHost = (gs:HasAuthority() == true) end)
    end
    if not isHost and safeValid(pcObj) then
        pcall(function() isHost = (pcObj:HasAuthority() == true) end)
    end
    if not isHost then return end

    local ps = HostCraftSync.resolveInitiatorPlayerState(pcObj)
    if not HostCraftSync.isActivePlayerState(ps) then return end
    local okAddr, psAddr = pcall(function() return ps:GetAddress() end)
    if not (okAddr and psAddr and psAddr ~= 0) then return end

    local hostPs = HostCraftSync.lastWrittenPs
    if not safeValid(hostPs) and safeValid(gs) then
        hostPs = HostCraftSync.resolveHostPlayerState(gs, nil)
    end
    local hostAddr = nil
    if safeValid(hostPs) then
        pcall(function() hostAddr = hostPs:GetAddress() end)
    end
    local hostTag = HostCraftSync.lastHostTag
    if not hostTag and safeValid(hostPs) then
        hostTag = HostCraftSync.computeHostTag(hostPs)
    end
    if not hostTag or not hostAddr or psAddr == hostAddr then return end
    if rpc.hostTag ~= hostTag then return end

    local pref = {
        freeCraft = rpc.freeCraft,
        unlockAll = rpc.unlockAll,
        seq = rpc.prefSeq,
    }
    HostCraftSync.remoteClientPrefs[psAddr] = pref
    HostCraftSync.writeClientAckScore(ps, psAddr, hostTag, pref)
end

-- 兼容房主在制作/修理/强化 Server RPC 入口按实际发起玩家动态切换 GameModeSettings，执行完毕立刻还原。
function HostCraftSync.beginServerCraftOverride(initiatorObj)
    local frame = { active = false }
    table.insert(HostCraftSync.craftOverrideStack, frame)

    local gs = cachedGameState
    if not safeValid(gs) then return end
    local isHost = false
    pcall(function() isHost = (gs:HasAuthority() == true) end)
    if not isHost then return end

    local gms = nil
    pcall(function()
        local sm = gs.SurvivalModeManagerComponent
        if safeValid(sm) then gms = sm.GameModeSettings end
    end)
    if not safeValid(gms) then return end

    local key, base = ensureGameModeBaseline(gms)
    if not (key and base) then return end

    local initPs = HostCraftSync.resolveInitiatorPlayerState(initiatorObj)
    local initAddr = nil
    if safeValid(initPs) then
        local okInitAddr, addrVal = pcall(function() return initPs:GetAddress() end)
        if okInitAddr and addrVal and addrVal ~= 0 then
            initAddr = addrVal
        end
    end

    local hostPs = nil
    if safeValid(HostCraftSync.lastWrittenPs) then
        hostPs = HostCraftSync.lastWrittenPs
    end
    if not safeValid(hostPs) then
        hostPs = HostCraftSync.resolveHostPlayerState(gs, nil)
    end
    local hostAddr = nil
    if safeValid(hostPs) then
        pcall(function() hostAddr = hostPs:GetAddress() end)
    end

    -- 发起者无法解析时保守失败关闭至全队规则，严禁将房主个人开关泄漏给未知调用者
    local allowFree = (cfg.teamFreeCraftEnabled == true)
    local allowUnlock = (cfg.teamUnlockAllRecipes == true)
    local isHostInitiator = (initAddr ~= nil and hostAddr ~= nil and initAddr == hostAddr)
    if isHostInitiator then
        allowFree = allowFree or (cfg.freeCraftEnabled == true)
        allowUnlock = allowUnlock or (cfg.unlockAllRecipes == true)
    end
    if (not isHostInitiator) and initAddr ~= nil then
        local pref = HostCraftSync.remoteClientPrefs[initAddr]
        if pref then
            allowFree = allowFree or (pref.freeCraft == true)
            allowUnlock = allowUnlock or (pref.unlockAll == true)
        end
    end

    local prevReq = true
    local prevUnlock = false
    pcall(function()
        prevReq = (gms.bRecipesRequireIngredients ~= false)
        prevUnlock = (gms.bUnlockAllRecipes == true)
    end)
    frame.active = true
    frame.gms = gms
    frame.prevReq = prevReq
    frame.prevUnlock = prevUnlock

    local targetReq = base.requireIngredients
    if allowFree then targetReq = false end
    local targetUnlock = base.unlockAll
    if allowUnlock then targetUnlock = true end
    pcall(function()
        if gms.bRecipesRequireIngredients ~= targetReq then
            gms.bRecipesRequireIngredients = targetReq
        end
        if gms.bUnlockAllRecipes ~= targetUnlock then
            gms.bUnlockAllRecipes = targetUnlock
        end
    end)
end

function HostCraftSync.endServerCraftOverride()
    local n = #HostCraftSync.craftOverrideStack
    if n == 0 then return end
    local frame = HostCraftSync.craftOverrideStack[n]
    HostCraftSync.craftOverrideStack[n] = nil
    if not (frame and frame.active and safeValid(frame.gms)) then return end
    pcall(function()
        if frame.gms.bRecipesRequireIngredients ~= frame.prevReq then
            frame.gms.bRecipesRequireIngredients = frame.prevReq
        end
        if frame.gms.bUnlockAllRecipes ~= frame.prevUnlock then
            frame.gms.bUnlockAllRecipes = frame.prevUnlock
        end
    end)
end

--- 还原全部（或除 keepKey 外其余全部）已改写的 USurvivalGameModeSettings 句柄，防止离图/切难度跨存档串味。
-- 注意：此函数只还原 UE 对象字段并移出活跃句柄表，绝不清空常驻 CDO 原版基准表 cdoGameModeBaselines。
local function restoreAllModifiedGameModeSettings(keepKey)
    local toRemove = {}
    for k, entry in pairs(activeModifiedGameModeHandles) do
        if keepKey == nil or k ~= keepKey then
            restoreGameModeSettingsEntry(entry)
            table.insert(toRemove, k)
        end
    end
    for _, k in ipairs(toRemove) do
        activeModifiedGameModeHandles[k] = nil
    end
    if keepKey == nil then
        HostCraftSync.restore()
    end
end

--- 原地覆写运行时游戏模式设置（伤害倍率、无材料建造/制作、死亡背包保留与免除死亡耐久惩罚）。
-- 设计约束（见 ADR-0001）：
--   1. 只直接修改活跃 USurvivalGameModeSettings 字段，绝不调用 SwapToCustom / SetGameMode / UpdateCustomSettings，100% 保留 Steam 成就；
--   2. 常驻蓝图 CDO 原版基准在进程内永不清空并写入会话快照，彻底杜绝跨读档与热重载复利叠乘；
--   3. 战斗伤害倍率、无材料秒建与死亡保护严格归房主权威（客机严禁覆写）；免费制作与解锁配方拆分「房主全队开关」与「个人开关」：
--      房主通过自身 APlayerState::Score 广播全队开关；兼容客机收到有效房主同步码后自动跟随全队开关，也可在全队关闭时独立开启本机开关并上报兼容房主按发起玩家裁决；原版房主保持原版规则。
-- @param isHost 当前端是否具备房主权威。
-- @param gsIn   调用方已缓存并校验有效的 SurvivalGameState，避免重复 FindFirstOf 扫描。
-- @return livePlayerDmg, liveEnemyDmg, basePlayerDmg, baseEnemyDmg, diffName, liveKeepInv, liveNoDurPenalty, liveFreeCraft, liveUnlockAll, hostCraftSynced, hostFreeCraft, hostUnlockAll, clientFreeConfirmed, clientUnlockConfirmed, clientFreePending, clientUnlockPending
local function applyGameModeSettings(isHost, gsIn, pcIn)
    local livePlayerDmg = 1.0
    local liveEnemyDmg = 1.0
    local basePlayerDmg = 1.0
    local baseEnemyDmg = 1.0
    local diffName = "未知"
    local liveKeepInv = false
    local liveNoDurPenalty = false
    local liveFreeCraft = false
    local liveUnlockAll = false
    local hostCraftSynced = false
    local hostFreeCraft = false
    local hostUnlockAll = false
    local clientFreeConfirmed = false
    local clientUnlockConfirmed = false
    local clientFreePending = false
    local clientUnlockPending = false
    local appliedAny = false
    local activeKey = nil

    -- 优先通过当前 SurvivalGameState 的模式管理器获取正在生效的设置实例（复用调用方缓存对象，零 GObjects 扫描）
    local gs = gsIn
    if not safeValid(gs) then
        local okGs, foundGs = pcall(FindFirstOf, "SurvivalGameState")
        if okGs and safeValid(foundGs) then gs = foundGs end
    end

    local wantFreeCraft = false
    local wantUnlockAll = false
    if isHost then
        hostFreeCraft = (cfg.teamFreeCraftEnabled == true)
        hostUnlockAll = (cfg.teamUnlockAllRecipes == true)
        wantFreeCraft = hostFreeCraft or (cfg.freeCraftEnabled == true)
        wantUnlockAll = hostUnlockAll or (cfg.unlockAllRecipes == true)
        hostCraftSynced = HostCraftSync.publish(gs, hostFreeCraft, hostUnlockAll, pcIn)
    end
    if not isHost then
        local ackedFree, ackedUnlock, ackedSeq, syncedHostTag
        hostCraftSynced, hostFreeCraft, hostUnlockAll, ackedFree, ackedUnlock, ackedSeq, syncedHostTag =
            HostCraftSync.readFromGameState(gs, pcIn)
        if not hostCraftSynced then
            HostCraftSync.resetClientSyncState()
        end
        if hostCraftSynced then
            local localFree = (cfg.freeCraftEnabled == true)
            local localUnlock = (cfg.unlockAllRecipes == true)
            local gsAddr = 0
            pcall(function() gsAddr = gs:GetAddress() or 0 end)
            local roomSyncKey = tostring(gsAddr) .. ":" .. tostring(syncedHostTag)

            if HostCraftSync.clientSyncRoomKey ~= roomSyncKey then
                HostCraftSync.clientSyncRoomKey = roomSyncKey
                HostCraftSync.lastSentClientKey = nil
                HostCraftSync.lastSentClientClock = 0
                HostCraftSync.clientLastDesiredFree = localFree
                HostCraftSync.clientLastDesiredUnlock = localUnlock
                local needInitialSync = (localFree ~= ackedFree) or (localUnlock ~= ackedUnlock)
                HostCraftSync.clientDesiredSeq = needInitialSync and ((ackedSeq % 7) + 1) or ackedSeq
                HostCraftSync.clientDirtyFree = (localFree ~= ackedFree)
                HostCraftSync.clientDirtyUnlock = (localUnlock ~= ackedUnlock)
            end

            local changedFree = (localFree ~= HostCraftSync.clientLastDesiredFree)
            local changedUnlock = (localUnlock ~= HostCraftSync.clientLastDesiredUnlock)
            if changedFree or changedUnlock then
                HostCraftSync.clientLastDesiredFree = localFree
                HostCraftSync.clientLastDesiredUnlock = localUnlock
                HostCraftSync.clientDesiredSeq = (HostCraftSync.clientDesiredSeq % 7) + 1
                if changedFree then HostCraftSync.clientDirtyFree = true end
                if changedUnlock then HostCraftSync.clientDirtyUnlock = true end
                HostCraftSync.lastSentClientKey = nil
            end

            if localFree ~= ackedFree then HostCraftSync.clientDirtyFree = true end
            if localUnlock ~= ackedUnlock then HostCraftSync.clientDirtyUnlock = true end

            if ackedSeq == HostCraftSync.clientDesiredSeq then
                if ackedFree == localFree then HostCraftSync.clientDirtyFree = false end
                if ackedUnlock == localUnlock then HostCraftSync.clientDirtyUnlock = false end
            end

            clientFreeConfirmed = ackedFree
            clientUnlockConfirmed = ackedUnlock
            clientFreePending = HostCraftSync.clientDirtyFree or (localFree ~= ackedFree)
            clientUnlockPending = HostCraftSync.clientDirtyUnlock or (localUnlock ~= ackedUnlock)

            -- 把「已勾选」与「房主已应用」严格分离：未获当前房主确认前不提前点亮客机个人制作
            wantFreeCraft = hostFreeCraft or (localFree and ackedFree and not clientFreePending)
            wantUnlockAll = hostUnlockAll or (localUnlock and ackedUnlock and not clientUnlockPending)

            if clientFreePending or clientUnlockPending then
                HostCraftSync.syncClientPrefToHost(
                    gs, pcIn, syncedHostTag, localFree, localUnlock, HostCraftSync.clientDesiredSeq
                )
            end
        end
    end

    local function applyToSettings(gms)
        if not safeValid(gms) then return end
        local key, base, isCdo = ensureGameModeBaseline(gms)
        if not key or not base then return end
        activeKey = key

        local handle = activeModifiedGameModeHandles[key]
        if not handle then
            handle = {
                obj = gms,
                isCdo = isCdo,
                key = key,
                base = base,
                touchedHostFields = false,
                touchedClientFields = false,
            }
            activeModifiedGameModeHandles[key] = handle
        else
            handle.obj = gms
            handle.base = base
        end

        -- 1. 房主权威字段：战斗伤害倍率、无材料秒建、死亡背包保留与死亡装备耐久惩罚
        --    客机端严禁覆写本地伤害/秒建/死亡 CDO，防止污染客机本地常驻 CDO 或显示误导数值。
        if isHost then
            handle.touchedHostFields = true

            local pMult = tonumber(cfg.playerDamageMultiplier) or 1.0
            local eMult = tonumber(cfg.enemyDamageMultiplier) or 1.0
            local targetP = cfg.damageEnabled and (base.player * pMult) or base.player
            local targetE = cfg.damageEnabled and (base.enemy * eMult) or base.enemy
            if math.abs((tonumber(gms.PlayerDamageMultiplier) or base.player) - targetP) > 0.0001 then
                gms.PlayerDamageMultiplier = targetP
            end
            if math.abs((tonumber(gms.EnemyDamageMultiplier) or base.enemy) - targetE) > 0.0001 then
                gms.EnemyDamageMultiplier = targetE
            end

            -- 注意：Lua 中 `cond and false or fallback` 会因 false 为假值而永远落回 fallback，必须显式用 if 分支赋值！
            local targetAutoBuild = base.autoComplete
            if cfg.instantBuildEnabled then
                targetAutoBuild = true
            end
            if gms.bAutoCompleteBuildings ~= targetAutoBuild then
                gms.bAutoCompleteBuildings = targetAutoBuild
            end

            -- EPlayerDeathBehavior 枚举：0=DropItemsOnDeath（原版掉落）, 1=KeepItemsOnDeath（保留全部物品）
            local targetDeathBehavior = cfg.keepInventoryOnDeath and 1 or base.deathBehavior
            local targetDurPenalty = cfg.noDeathDurabilityPenalty and 0.0 or base.deathDurabilityPenalty
            pcall(function()
                if gms.DeathBehavior ~= targetDeathBehavior then
                    gms.DeathBehavior = targetDeathBehavior
                end
            end)
            pcall(function()
                local curPen = gms.ItemDurabilityPenaltyOnDeathPercentage or 0.0
                if math.abs(curPen - targetDurPenalty) > 0.0001 then
                    gms.ItemDurabilityPenaltyOnDeathPercentage = targetDurPenalty
                end
            end)
        end

        -- 2. 制作与配方标志（房主端写入房主自身有效状态并在制作 RPC 按发起玩家动态切换；兼容客机端按「房主全队或本机个人」点亮工作台/背包按钮，原版房主或离图无损还原）
        handle.touchedClientFields = true
        local targetReqIngr = base.requireIngredients
        if wantFreeCraft then
            targetReqIngr = false
        end
        local targetUnlock = base.unlockAll
        if wantUnlockAll then
            targetUnlock = true
        end
        if gms.bRecipesRequireIngredients ~= targetReqIngr then
            gms.bRecipesRequireIngredients = targetReqIngr
        end
        if gms.bUnlockAllRecipes ~= targetUnlock then
            gms.bUnlockAllRecipes = targetUnlock
        end

        livePlayerDmg = tonumber(gms.PlayerDamageMultiplier) or base.player
        liveEnemyDmg = tonumber(gms.EnemyDamageMultiplier) or base.enemy
        basePlayerDmg = base.player
        baseEnemyDmg = base.enemy
        pcall(function() liveKeepInv = (gms.DeathBehavior == 1) end)
        pcall(function() liveNoDurPenalty = ((gms.ItemDurabilityPenaltyOnDeathPercentage or 0.0) <= 0.0001) end)
        pcall(function() liveFreeCraft = (gms.bRecipesRequireIngredients == false) end)
        pcall(function() liveUnlockAll = (gms.bUnlockAllRecipes == true) end)
        appliedAny = true

        local d = gms.GameDifficulty
        if d == 0 then diffName = "简易 (Mild)"
        elseif d == 1 then diffName = "中等 (Medium)"
        elseif d == 2 then diffName = "哇哦! (Woah!)"
        else diffName = "自定义" end
    end

    if safeValid(gs) then
        pcall(function()
            local sm = gs.SurvivalModeManagerComponent
            if safeValid(sm) and safeValid(sm.GameModeSettings) then
                applyToSettings(sm.GameModeSettings)
            end
        end)
    end

    -- 兜底遍历所有非 CDO 的 USurvivalGameModeSettings 实例（兼容极少数加载过渡帧）
    if not appliedAny then
        local okAll, list = pcall(FindAllOf, "SurvivalGameModeSettings")
        if okAll and list then
            for _, gms in ipairs(list) do
                local fn = safeValid(gms) and gms:GetFullName() or ""
                if not fn:find("Default__") then
                    applyToSettings(gms)
                end
            end
        end
    end

    -- 若玩家在暂停菜单在线切换了原版难度（例如中等 <-> 简易），立即把旧难度 CDO 无损还原为原版基准
    if activeKey ~= nil then
        restoreAllModifiedGameModeSettings(activeKey)
    end

    return livePlayerDmg, liveEnemyDmg, basePlayerDmg, baseEnemyDmg, diffName, liveKeepInv, liveNoDurPenalty, liveFreeCraft, liveUnlockAll, hostCraftSynced, hostFreeCraft, hostUnlockAll, clientFreeConfirmed, clientUnlockConfirmed, clientFreePending, clientUnlockPending
end

-- ============================================================
-- 6. 功能三：采集入包倍率与搬运物瞬时缩放（ADR-0005：零模板修改 + 四重防刷拦截）
-- ============================================================

--- 判断对象名是否属于蓝图 CDO、SCS 组件模板或骨架类（严禁对模板对象写入任何掉落数量）。
local function isTemplateOrCdoName(fullName)
    if not fullName or fullName == "" then return false end
    return fullName:find("Default__", 1, true) ~= nil
        or fullName:find("_GEN_VARIABLE", 1, true) ~= nil
        or fullName:find("SKEL_", 1, true) ~= nil
        or fullName:find("REINST_", 1, true) ~= nil
end

--- 判断掉落组件所属对象是否需要排除（玩家死亡背包、乳牙、宝箱、储物箱与玩家自身）。
local function shouldSkipLootOwner(ownerFullName)
    if not ownerFullName or ownerFullName == "" then return false end
    local low = ownerFullName:lower()
    return low:find("lootbag") ~= nil
        or low:find("backpack") ~= nil
        or low:find("milk_nugget") ~= nil
        or low:find("upgradecollectible") ~= nil
        or low:find("storage") ~= nil
        or low:find("survivalplayercharacter") ~= nil
        or low:find("chest") ~= nil
end

--- 判断一个 UObject 的类或名称是否属于储物箱/背包/建筑/工作台等非拾取容器。
local function isContainerOrBuildingObject(obj)
    if not safeValid(obj) then return false end
    if isAOf(obj, "/Script/Maine.Building", "Building")
        or isAOf(obj, "/Script/Maine.LootBag", "LootBag") then
        return true
    end
    local clsName = ""
    local fullName = ""
    pcall(function() clsName = obj:GetClass():GetFName():ToString():lower() end)
    pcall(function() fullName = obj:GetFullName():lower() end)
    return clsName:find("lootbag") ~= nil
        or clsName:find("storage") ~= nil
        or clsName:find("chest") ~= nil
        or clsName:find("building") ~= nil
        or fullName:find("lootbag") ~= nil
        or fullName:find("backpack") ~= nil
        or fullName:find("storage") ~= nil
        or fullName:find("chest") ~= nil
end

--- 判断一个 UObject 是否为玩家角色（ASurvivalPlayerCharacter）。
local function isSurvivalPlayerObject(obj)
    if not safeValid(obj) then return false end
    if isAOf(obj, "/Script/Maine.SurvivalPlayerCharacter", "SurvivalPlayerCharacter") then
        return true
    end
    local cname = ""
    pcall(function() cname = obj:GetClass():GetFName():ToString():lower() end)
    return cname:find("survivalplayercharacter") ~= nil or cname:find("player_male") ~= nil or cname:find("player_female") ~= nil
end

--- 安全解包 UE4SS 返回的 TScriptInterface<IInteractableInterface> 为实际 UObject。
local function unwrapInteractable(val)
    if not val then return nil end
    if safeValid(val) then return val end
    local inner = nil
    pcall(function()
        if val.ObjectPointer and safeValid(val.ObjectPointer) then
            inner = val.ObjectPointer
        elseif val.GetObject then
            local o = val:GetObject()
            if safeValid(o) then inner = o end
        end
    end)
    return inner
end

--- 判断 FFoliageKey 是否指向一个有效的世界植被实例（ISM），兼容 UE4SS FWeakObjectPtr 解包。
local function hasValidFoliageKey(fk)
    if not fk then return false end
    local valid = false
    pcall(function()
        local ism = unwrapWeakObject(fk.InstancedStaticMeshComponent)
        local idx = fk.MeshIndex
        if safeValid(ism) and (idx == nil or idx >= 0) then
            valid = true
        end
    end)
    return valid
end

local ADDR_CACHE_MAX_ENTRIES = 512
local EXCLUDED_ADDR_TTL = 600.0
local FOLIAGE_ADDR_TTL = 120.0

--- 向带 TTL 与容量上限的地址映射登记时间戳，防止同图长时游玩表无限增长或命中 UE4 GC 复用的旧对象地址。
local function markBoundedAddr(map, addr, ttlSeconds, maxEntries)
    if not addr then return end
    local now = os.clock()
    map[addr] = now
    local cap = maxEntries or ADDR_CACHE_MAX_ENTRIES
    local cnt = 0
    for _ in pairs(map) do
        cnt = cnt + 1
    end
    if cnt > cap then
        local oldestK, oldestTs = nil, now + 1.0
        local remain = 0
        for k, ts in pairs(map) do
            if type(ts) ~= "number" or (now - ts) > ttlSeconds then
                map[k] = nil
            else
                remain = remain + 1
                if k ~= addr and ts < oldestTs then
                    oldestTs = ts
                    oldestK = k
                end
            end
        end
        if remain > cap and oldestK ~= nil then
            map[oldestK] = nil
        end
    end
end

--- 查询带 TTL 的地址缓存是否仍在有效窗口内；已过期条目顺带惰性清理。
local function hasBoundedAddr(map, addr, ttlSeconds)
    if not addr then return false end
    local v = map[addr]
    if v == nil then return false end
    if v == true then return true end
    if type(v) == "number" then
        if (os.clock() - v) <= ttlSeconds then
            return true
        end
        map[addr] = nil
    end
    return false
end

--- 向防刷黑名单登记被玩家丢弃、投掷或拆建返还的 UItem 与空间事件（有界裁剪防内存增长）。
local function recordExcludedDrop(itemObj, rowNameHint, actorForPos, countHint, radiusOverride)
    if safeValid(itemObj) then
        pcall(function()
            markBoundedAddr(excludedItemObjAddrs, itemObj:GetAddress(), EXCLUDED_ADDR_TTL)
        end)
        if (not rowNameHint or rowNameHint == "" or rowNameHint == "None") then
            pcall(function() rowNameHint = itemObj.ItemDataRowHandle.RowName:ToString() end)
        end
    end

    local px, py, pz = nil, nil, nil
    if safeValid(actorForPos) then
        pcall(function()
            local loc = actorForPos:K2_GetActorLocation()
            if loc then px, py, pz = loc.X or 0, loc.Y or 0, loc.Z or 0 end
        end)
    end
    if px ~= nil then
        local rn = (rowNameHint and rowNameHint ~= "None") and rowNameHint or ""
        table.insert(recentExcludedDropEvents, {
            rowName = rn,
            x = px, y = py, z = pz,
            radius = radiusOverride or 450.0,
            remaining = math.max(1, tonumber(countHint) or 1),
            clock = os.clock(),
        })
        if #recentExcludedDropEvents > 128 then
            table.remove(recentExcludedDropEvents, 1)
        end
    end
end

--- 检查指定地面物品是否命中近期玩家丢弃/拆建返还的空间事件；命中则扣减配额并返回 true（强制 1 倍）。
local function consumeMatchingExcludedDropEvent(rowName, itemActor)
    if #recentExcludedDropEvents == 0 or not safeValid(itemActor) then return false end
    local loc = nil
    pcall(function() loc = itemActor:K2_GetActorLocation() end)
    if not loc then return false end
    local ix, iy, iz = loc.X or 0, loc.Y or 0, loc.Z or 0
    local now = os.clock()

    local matchedIdx = nil
    for i = #recentExcludedDropEvents, 1, -1 do
        local ev = recentExcludedDropEvents[i]
        local maxAge = (ev.rowName ~= "") and 180.0 or 15.0
        if (now - ev.clock) > maxAge or ev.remaining <= 0 then
            table.remove(recentExcludedDropEvents, i)
        else
            local rowOk = (ev.rowName == "" or ev.rowName == rowName)
            if rowOk then
                local dx = ix - ev.x
                local dy = iy - ev.y
                local dz = iz - ev.z
                local r = ev.radius or 450.0
                if (dx * dx + dy * dy + dz * dz) <= (r * r) then
                    matchedIdx = i
                    break
                end
            end
        end
    end

    if matchedIdx then
        local ev = recentExcludedDropEvents[matchedIdx]
        ev.remaining = ev.remaining - 1
        if ev.remaining <= 0 then
            table.remove(recentExcludedDropEvents, matchedIdx)
        end
        return true
    end
    return false
end

--- 搬运物（草板/杂草茎）瞬时缩放 Pre-Hook 共用实现：
-- 覆盖 ULootComponent:OnDeath / OnDamaged / SpawnLoot 三大入口，使用每对象嵌套深度防止重复缩放，
-- 按 ELootSpawnType 精确过滤对应阶段条目（避免未砍倒时的 OnDamaged 空计次），并在最外层 Post-Hook 立刻还原原版 Count（ADR-0005）。
local function scaleHaulingLootPre(selfParam, expectedSpawnType, skipThisCall)
    -- 纯 Lua 早退：关闭采集/搬运倍率且无在途缩放时，零 UObject 访问直接返回（避免全图 OnDamaged 高频开销）
    if (not (cfg.harvestEnabled and cfg.harvestAffectHauling and cfg.harvestMultiplier and cfg.harvestMultiplier > 1))
        and next(spawnLootActiveDepth) == nil then
        return
    end
    pcall(function()
        local lc = selfParam:get()
        if not safeValid(lc) then return end
        local addr = lc:GetAddress()
        local depth = (spawnLootActiveDepth[addr] or 0) + 1
        spawnLootActiveDepth[addr] = depth
        if depth > 1 or skipThisCall then
            -- 已被外层 OnDeath/OnDamaged 缩放过，或本次调用不产生物品（如 OnDamaged IsKillingBlow=true），跳过
            return
        end

        if not (cfg.harvestEnabled and cfg.harvestAffectHauling and cfg.harvestMultiplier and cfg.harvestMultiplier > 1) then
            return
        end
        local lcName = ""
        pcall(function() lcName = lc:GetFullName() end)
        if isTemplateOrCdoName(lcName) then return end

        local ownerName = ""
        pcall(function()
            local outer = lc:GetOuter()
            if safeValid(outer) then ownerName = outer:GetFullName() end
        end)
        if isTemplateOrCdoName(ownerName) or shouldSkipLootOwner(ownerName) then return end

        local items = nil
        pcall(function() items = lc.Items end)
        if not items then return end
        local len = 0
        pcall(function() len = #items end)
        if len <= 0 then return end

        local mult = cfg.harvestMultiplier
        local haulingEntries = {}
        local totalOrig = 0
        for i = 1, len do
            pcall(function()
                local entry = items[i]
                -- 仅统计 ELootType::Item (0) 且符合当前触发阶段（SpawnType）的肩扛搬运物条目，其余普通物品保持原版 1 倍爆出
                if entry and entry.Type == 0 then
                    local st = entry.SpawnType
                    if expectedSpawnType == nil or st == nil or st == expectedSpawnType then
                        local baseCnt = entry.Count or 0
                        if baseCnt > 0 then
                            local rowName = ""
                            pcall(function() rowName = entry.ItemData.RowName:ToString() end)
                            if isHaulingRowName(rowName) then
                                totalOrig = totalOrig + baseCnt
                                table.insert(haulingEntries, { idx = i, entry = entry, orig = baseCnt, rowName = rowName })
                            end
                        end
                    end
                end
            end)
        end

        -- 按「单株倍率放大上限 12 根，且不削减原版固有数量」分配总预算（而非每条各自封顶 12），
        -- 当原版单株 totalOrig < 12 时最高放大至 12；若原版单株本身已 >= 12 则保持原版数量不削减。
        local saved = nil
        if totalOrig > 0 and #haulingEntries > 0 then
            local plantTarget = math.max(totalOrig, math.min(12, math.floor(totalOrig * mult + 0.5)))
            local extraBudget = plantTarget - totalOrig
            if extraBudget > 0 then
                local allocs = {}
                local usedExtra = 0
                for k, rec in ipairs(haulingEntries) do
                    local wantExtra = math.max(0, math.floor(rec.orig * mult + 0.5) - rec.orig)
                    local share = math.min(wantExtra, math.floor(extraBudget * rec.orig / totalOrig))
                    allocs[k] = { extra = share, want = wantExtra }
                    usedExtra = usedExtra + share
                end
                -- 分配按比例取整后的剩余余数，确保整株总量严格贴合 plantTarget（<= 12）
                local rem = extraBudget - usedExtra
                for k = 1, #haulingEntries do
                    if rem <= 0 then break end
                    local a = allocs[k]
                    local room = a.want - a.extra
                    if room > 0 then
                        local give = math.min(rem, room)
                        a.extra = a.extra + give
                        rem = rem - give
                    end
                end
                for k, rec in ipairs(haulingEntries) do
                    local extra = allocs[k].extra
                    if extra > 0 then
                        if not saved then saved = {} end
                        table.insert(saved, { idx = rec.idx, orig = rec.orig })
                        rec.entry.Count = rec.orig + extra
                    end
                end
            end
        end

        if saved then
            spawnLootRestoreMap[addr] = saved
            harvestBoostHits = harvestBoostHits + 1
            if harvestBoostHits <= 15 then
                logInfo(string.format("搬运倍率生效(#%d): %s 原始=%d -> 放大后=%d (%dx)",
                    harvestBoostHits, haulingEntries[1].rowName or "Hauling", totalOrig, math.max(totalOrig, math.min(12, math.floor(totalOrig * mult + 0.5))), mult))
            end
        end
    end)
end

--- 搬运物瞬时缩放 Post-Hook 共用实现：在最外层调用退出时立即还原原版 Count。
local function restoreHaulingLootPost(selfParam)
    if next(spawnLootActiveDepth) == nil and next(spawnLootRestoreMap) == nil then
        return
    end
    pcall(function()
        local lc = selfParam:get()
        if not safeValid(lc) then return end
        local addr = lc:GetAddress()
        local depth = (spawnLootActiveDepth[addr] or 1) - 1
        if depth > 0 then
            spawnLootActiveDepth[addr] = depth
            return
        end
        spawnLootActiveDepth[addr] = nil

        local saved = spawnLootRestoreMap[addr]
        spawnLootRestoreMap[addr] = nil
        if not saved then return end

        local items = nil
        pcall(function() items = lc.Items end)
        if not items then return end
        for _, rec in ipairs(saved) do
            pcall(function()
                local entry = items[rec.idx]
                if entry then
                    entry.Count = rec.orig
                end
            end)
        end
    end)
end

--- 统一在游戏主线程安装搬运物缩放与全链路防刷钩子（见 ADR-0006）。
local function registerLootAndAntiExploitHooks()
    pcall(function()
        RegisterHook("/Script/Maine.LootComponent:SpawnLoot", function(selfParam, _looterParam, spawnTypeParam)
            local st = nil
            pcall(function() if spawnTypeParam then st = spawnTypeParam:get() end end)
            scaleHaulingLootPre(selfParam, st, false)
        end, restoreHaulingLootPost)
    end)

    pcall(function()
        RegisterHook("/Script/Maine.LootComponent:OnDeath", function(selfParam)
            -- ELootSpawnType::SpawnOnDeath == 2
            scaleHaulingLootPre(selfParam, 2, false)
        end, restoreHaulingLootPost)
    end)

    pcall(function()
        RegisterHook("/Script/Maine.LootComponent:OnDamaged", function(selfParam, _dmgParam, _infoParam, _instParam, _causerParam, isKillingBlowParam)
            local isKill = false
            pcall(function()
                if isKillingBlowParam then
                    local v = isKillingBlowParam:get()
                    isKill = (v == true or v == 1)
                end
            end)
            -- ELootSpawnType::SpawnOnHit == 1；致命一击由紧随其后的 OnDeath 统一掉落，此处跳过
            scaleHaulingLootPre(selfParam, 1, isKill)
        end, restoreHaulingLootPost)
    end)

    -- 防刷拦截钩子组 A：实时登记玩家丢弃、快捷丢弃、投掷、脱手以及拆毁建筑/取消蓝图返还的地面物品（始终保持 1 倍）。
    pcall(function()
        RegisterHook("/Script/Maine.InventoryComponent:ServerDropItem", function(selfParam, itemParam, countParam)
            inExcludedDropDepth = inExcludedDropDepth + 1
            pcall(function()
                local inv = selfParam:get()
                local owner = safeValid(inv) and inv:GetOuter() or nil
                local it = itemParam and itemParam:get() or nil
                local cnt = countParam and countParam:get() or 1
                recordExcludedDrop(it, "", owner, cnt, 400.0)
            end)
        end, function()
            inExcludedDropDepth = math.max(0, inExcludedDropDepth - 1)
        end)
    end)

    pcall(function()
        RegisterHook("/Script/Maine.EquipmentComponent:ServerDropItem", function(selfParam, itemParam, countParam)
            inExcludedDropDepth = inExcludedDropDepth + 1
            pcall(function()
                local eq = selfParam:get()
                local owner = safeValid(eq) and eq:GetOuter() or nil
                local it = itemParam and itemParam:get() or nil
                local cnt = countParam and countParam:get() or 1
                recordExcludedDrop(it, "", owner, cnt, 400.0)
            end)
        end, function()
            inExcludedDropDepth = math.max(0, inExcludedDropDepth - 1)
        end)
    end)

    pcall(function()
        RegisterHook("/Script/Maine.EquipmentComponent:ServerDumpItem", function(selfParam, itemParam)
            inExcludedDropDepth = inExcludedDropDepth + 1
            pcall(function()
                local eq = selfParam:get()
                local owner = safeValid(eq) and eq:GetOuter() or nil
                local it = itemParam and itemParam:get() or nil
                recordExcludedDrop(it, "", owner, 1, 400.0)
            end)
        end, function()
            inExcludedDropDepth = math.max(0, inExcludedDropDepth - 1)
        end)
    end)

    pcall(function()
        RegisterHook("/Script/Maine.SurvivalPlayerCharacter:ServerHotDrop", function(selfParam, itemParam)
            inExcludedDropDepth = inExcludedDropDepth + 1
            pcall(function()
                local player = selfParam:get()
                local it = itemParam and itemParam:get() or nil
                recordExcludedDrop(it, "", player, 1, 400.0)
            end)
        end, function()
            inExcludedDropDepth = math.max(0, inExcludedDropDepth - 1)
        end)
    end)

    pcall(function()
        RegisterHook("/Script/Maine.SurvivalPlayerCharacter:ServerHandleDrop", function(selfParam, objParam)
            inExcludedDropDepth = inExcludedDropDepth + 1
            pcall(function()
                local player = selfParam:get()
                local obj = objParam and objParam:get() or nil
                local it = nil
                local rn = ""
                if safeValid(obj) then
                    markBoundedAddr(excludedSpawnedActorAddrs, obj:GetAddress(), EXCLUDED_ADDR_TTL)
                    pcall(function()
                        if obj.GetItem then it = obj:GetItem() end
                    end)
                    if not safeValid(it) then
                        pcall(function()
                            if obj.ItemDataRowHandle and obj.ItemDataRowHandle.RowName then
                                it = obj
                            end
                        end)
                    end
                    if safeValid(it) then
                        pcall(function() rn = it.ItemDataRowHandle.RowName:ToString() end)
                    end
                end
                -- 仅在能明确物品 RowName 时写入空间兜底事件，避免通配符 "" 误伤附近击杀昆虫爆出的材料
                if safeValid(it) or (rn ~= "" and rn ~= "None") then
                    recordExcludedDrop(it, rn, player, 1, 400.0)
                end
            end)
        end, function()
            inExcludedDropDepth = math.max(0, inExcludedDropDepth - 1)
        end)
    end)

    pcall(function()
        RegisterHook("/Script/Maine.SurvivalPlayerCharacter:ServerReleaseThrow", function(selfParam)
            inExcludedDropDepth = inExcludedDropDepth + 1
            pcall(function()
                local player = selfParam:get()
                local weapon = nil
                local wRow = ""
                if safeValid(player) then
                    pcall(function()
                        local eq = player.EquipmentComponent
                        if safeValid(eq) then
                            if eq.GetWeapon then weapon = eq:GetWeapon()
                            elseif eq.GetItemInSlot then weapon = eq:GetItemInSlot(1) end
                            if safeValid(weapon) then
                                pcall(function() wRow = weapon.ItemDataRowHandle.RowName:ToString() end)
                            end
                        end
                    end)
                end
                -- 只登记实际被投掷武器的精确 RowName（严禁写通配符 ""，否则投掷长矛/石子击杀昆虫后 15 秒 6 米内的虫材料会被误拦！）
                if safeValid(weapon) or (wRow ~= "" and wRow ~= "None") then
                    recordExcludedDrop(weapon, wRow, player, 1, 600.0)
                end
            end)
        end, function()
            inExcludedDropDepth = math.max(0, inExcludedDropDepth - 1)
        end)
    end)

    pcall(function()
        RegisterHook("/Script/Maine.HaulingComponent:ServerDropItem", function()
            inExcludedDropDepth = inExcludedDropDepth + 1
        end, function()
            inExcludedDropDepth = math.max(0, inExcludedDropDepth - 1)
        end)
    end)

    pcall(function()
        RegisterHook("/Script/Maine.HaulingComponent:ServerDropAll", function()
            inExcludedDropDepth = inExcludedDropDepth + 1
        end, function()
            inExcludedDropDepth = math.max(0, inExcludedDropDepth - 1)
        end)
    end)

    pcall(function()
        RegisterHook("/Script/Maine.Building:DropItem", function(selfParam, itemParam)
            inExcludedDropDepth = inExcludedDropDepth + 1
            pcall(function()
                local bld = selfParam:get()
                local it = itemParam and itemParam:get() or nil
                recordExcludedDrop(it, "", bld, 4, 550.0)
            end)
        end, function()
            inExcludedDropDepth = math.max(0, inExcludedDropDepth - 1)
        end)
    end)

    pcall(function()
        RegisterHook("/Script/Maine.Building:DropNewItem", function(selfParam, rowParam)
            inExcludedDropDepth = inExcludedDropDepth + 1
            pcall(function()
                local bld = selfParam:get()
                local rn = ""
                pcall(function()
                    local h = rowParam and rowParam:get() or nil
                    if h and h.RowName then rn = h.RowName:ToString() end
                end)
                recordExcludedDrop(nil, rn, bld, 4, 550.0)
            end)
        end, function()
            inExcludedDropDepth = math.max(0, inExcludedDropDepth - 1)
        end)
    end)

    -- 注意：Building:BlueprintDropItems 是蓝图脚本函数（UE4SS 注册为 script hook (N, N)），
    -- 绝不可传第二个 Post-Hook 回调（否则 UE4SS 既不会触发 Post 导致 inExcludedDropDepth 永久泄漏拉黑全图掉落，
    -- 还会反复报 Lua::Registry::get_function_ref / attempt to call a RemoteUnrealParam value 错误）！
    pcall(function()
        RegisterHook("/Script/Maine.Building:BlueprintDropItems", function(selfParam)
            pcall(function()
                recordExcludedDrop(nil, "", selfParam:get(), 16, 600.0)
            end)
        end)
    end)

    pcall(function()
        RegisterHook("/Script/Maine.Building:CancelBuild", function(selfParam)
            inExcludedDropDepth = inExcludedDropDepth + 1
            pcall(function()
                recordExcludedDrop(nil, "", selfParam:get(), 16, 600.0)
            end)
        end, function()
            inExcludedDropDepth = math.max(0, inExcludedDropDepth - 1)
        end)
    end)

    pcall(function()
        RegisterHook("/Script/Maine.SpawnedItem:NotifySpawned", function(selfParam)
            if inExcludedDropDepth <= 0 then return end
            pcall(function()
                local actor = selfParam:get()
                if safeValid(actor) then
                    markBoundedAddr(excludedSpawnedActorAddrs, actor:GetAddress(), EXCLUDED_ADDR_TTL)
                    local it = nil
                    pcall(function() it = actor:GetItem() end)
                    if safeValid(it) then
                        markBoundedAddr(excludedItemObjAddrs, it:GetAddress(), EXCLUDED_ADDR_TTL)
                    end
                end
            end)
        end)
    end)

    -- 精准标记天然植被直拾（ISM -> ASpawnedItem，bFromDamage == false），与砍伐/破坏爆出（bFromDamage == true）彻底区分
    pcall(function()
        RegisterHook("/Script/Maine.SpawnedItem:NotifySwapped", function(selfParam, _fromKeyParam, fromDamageParam)
            pcall(function()
                local fromDmg = false
                if fromDamageParam then
                    local v = fromDamageParam:get()
                    fromDmg = (v == true or v == 1)
                end
                if not fromDmg then
                    local actor = selfParam:get()
                    if safeValid(actor) then
                        markBoundedAddr(foliagePickupActorAddrs, actor:GetAddress(), FOLIAGE_ADDR_TTL)
                        local it = nil
                        pcall(function() it = actor:GetItem() end)
                        if safeValid(it) then
                            markBoundedAddr(foliagePickupItemAddrs, it:GetAddress(), FOLIAGE_ADDR_TTL)
                        end
                    end
                end
            end)
        end)
    end)

    -- 防刷拦截钩子组 B：容器转移、堆叠合并、物品制作、卸下装备与内部创建 RPC 期间严格保持 1 倍，绝不误倍增。
    -- 关键注意：严禁把 /Script/Maine.InventoryComponent:ServerAddItem 加入此处！
    -- 经实机二进制验证，ASurvivalPlayerCharacter::TryPickupItem 常规拾取路径调用的就是 ServerAddItem(Item, true) -> 尾调用 AddItem(Item, true)，
    -- 其余 14 处 ServerAddItem 调用方要么传 bIsNewItem=false，要么已被下方 ServerTransfer*/ServerSwap* 拦截。
    local function hookNonHarvestDepth(funcPath)
        pcall(function()
            RegisterHook(funcPath, function()
                inNonHarvestAddDepth = inNonHarvestAddDepth + 1
            end, function()
                inNonHarvestAddDepth = math.max(0, inNonHarvestAddDepth - 1)
            end)
        end)
    end

    for _, nonHarvestRpc in ipairs({
        "/Script/Maine.InventoryComponent:ServerTransferItemTo",
        "/Script/Maine.InventoryComponent:ServerTransferItemFrom",
        "/Script/Maine.InventoryComponent:ServerTransferAllTo",
        "/Script/Maine.InventoryComponent:ServerTransferAllFrom",
        "/Script/Maine.InventoryComponent:ServerSwapItemSlots",
        "/Script/Maine.InventoryComponent:ServerSwapItemSlotsBetweenInventories",
        "/Script/Maine.InventoryComponent:ServerMergeItemStacks",
        "/Script/Maine.InventoryComponent:ServerCreateAndAddItem",
        "/Script/Maine.EquipmentComponent:ServerUnequipItem",
        "/Script/Maine.EquipmentComponent:ServerUnequipItemSlot",
    }) do
        hookNonHarvestDepth(nonHarvestRpc)
    end

    -- 制作类 Server RPC：同时维护防刷深度（1 倍产出）与兼容房主端按发起玩家裁决个人/全队免费制作与解锁配方
    local function hookCraftAndNonHarvestRpc(funcPath)
        pcall(function()
            RegisterHook(funcPath, function(selfParam)
                inNonHarvestAddDepth = inNonHarvestAddDepth + 1
                local selfObj = nil
                if selfParam then pcall(function() selfObj = selfParam:get() end) end
                HostCraftSync.beginServerCraftOverride(selfObj)
            end, function()
                HostCraftSync.endServerCraftOverride()
                inNonHarvestAddDepth = math.max(0, inNonHarvestAddDepth - 1)
            end)
        end)
    end

    for _, craftRpc in ipairs({
        "/Script/Maine.InventoryComponent:ServerCraftRecipe",
        "/Script/Maine.InventoryComponent:ServerCraftRecipeForInventory",
        "/Script/Maine.InventoryComponent:ServerCraftRecipeDataForInventory",
        "/Script/Maine.SurvivalPlayerController:ServerCraftRecipeAtBuilding",
        "/Script/Maine.SurvivalPlayerController:ServerCraftRecipeDataAtBuilding",
    }) do
        hookCraftAndNonHarvestRpc(craftRpc)
    end

    -- 修理与武器防具强化 Server RPC：同样按发起玩家隔离裁决个人/全队免费制作
    local function hookRepairOrEnhanceRpc(funcPath)
        pcall(function()
            RegisterHook(funcPath, function(selfParam)
                local selfObj = nil
                if selfParam then pcall(function() selfObj = selfParam:get() end) end
                HostCraftSync.beginServerCraftOverride(selfObj)
            end, function()
                HostCraftSync.endServerCraftOverride()
            end)
        end)
    end

    for _, upgradeRpc in ipairs({
        "/Script/Maine.SurvivalPlayerCharacter:ServerRepairItem",
        "/Script/Maine.SurvivalPlayerController:ServerEnhanceItem",
        "/Script/Maine.SurvivalPlayerController:ServerEnhanceItemBonus",
        "/Script/Maine.SurvivalPlayerController:ServerEnhanceLegendaryItem",
    }) do
        hookRepairOrEnhanceRpc(upgradeRpc)
    end

    -- 兼容房主接收客机个人免费制作/解锁配方偏好（使用纯整型 ConnectionId 魔数承载 v2 协议，零指针/零存档副作用）
    pcall(function()
        RegisterHook("/Script/Maine.SurvivalPlayerController:ServerUpdateConnectionGroupIndex", function(selfParam, connIdParam)
            local pcObj = nil
            local connId = nil
            if selfParam then pcall(function() pcObj = selfParam:get() end) end
            if connIdParam then pcall(function() connId = tonumber(connIdParam:get()) end) end
            HostCraftSync.onServerReceiveClientPref(pcObj, connId)
        end)
    end)

    -- 联机玩家实际离房时立即清理其已登记个人偏好与同步魔数（同房死亡重生不触发离房）
    pcall(function()
        RegisterHook("/Script/Maine.SurvivalGameState:MulticastNotifyPlayerLeave", function(selfParam, psParam)
            local gsObj = nil
            local psObj = nil
            if selfParam then pcall(function() gsObj = selfParam:get() end) end
            if psParam then pcall(function() psObj = psParam:get() end) end
            HostCraftSync.onPlayerLeave(gsObj, psObj)
        end)
    end)
end

--- 统计背包内指定 RowName 的当前总堆叠数量（单物品 O(N) 轻量计数）。
local function countRowInInventory(invComp, targetRowName)
    local total = 0
    if not safeValid(invComp) or not targetRowName or targetRowName == "" then return 0 end
    pcall(function()
        local items = invComp.Items
        if not items then return end
        for i = 1, #items do
            local it = items[i]
            if safeValid(it) then
                local rn = ""
                pcall(function() rn = it.ItemDataRowHandle.RowName:ToString() end)
                if rn == targetRowName then
                    total = total + (it.StackSize or 1)
                end
            end
        end
    end)
    return total
end

--- 判定对象是否为地面 ASpawnedItem 实例。
local function isSpawnedItemObject(obj)
    if not safeValid(obj) then return false end
    if isAOf(obj, "/Script/Maine.SpawnedItem", "SpawnedItem") then
        return true
    end
    local cname = ""
    pcall(function() cname = obj:GetClass():GetFName():ToString() end)
    return cname == "SpawnedItem" or cname:find("WorldItem", 1, true) ~= nil
end

--- 安全获取组件所属玩家角色（优先 GetOwner，兜底 GetOuter）。
local function getComponentOwnerPlayer(comp)
    if not safeValid(comp) then return nil end
    local owner = nil
    pcall(function() if comp.GetOwner then owner = comp:GetOwner() end end)
    if not safeValid(owner) then
        pcall(function() owner = comp:GetOuter() end)
    end
    if isSurvivalPlayerObject(owner) then
        return owner
    end
    return nil
end

--- 判断 ASpawnedItem.DroppedByActor / GetDroppedBySpawnedActor 是否来自玩家或建筑/容器（用于防刷拦截）。
-- 关键二进制实证：野生昆虫（ASurvivalCreature）与采集点（AHarvestNode）通过 ULootComponent 掉落地面材料时，
-- 引擎也会把 ASpawnedItem.DroppedByActor 设为死亡昆虫的 LODActor！因此严禁见非空就一刀切拦截，
-- 只拦截「玩家角色」与「建筑/储物箱/战利品袋」丢出的物品，放行昆虫与野生采集点掉落物。
local function isExcludedDropperObject(obj)
    if not safeValid(obj) then return false end
    if isSurvivalPlayerObject(obj) or isContainerOrBuildingObject(obj) then
        return true
    end
    -- 若为 UBaseLODActor（例如 UCharacterLODActor / UBuildingLODActor），解包 FullActor 与硬/软类名二次核验
    local fullActor = nil
    pcall(function() fullActor = obj.FullActor end)
    if not safeValid(fullActor) then
        pcall(function() if obj.K2_GetFullActor then fullActor = obj:K2_GetFullActor() end end)
    end
    if safeValid(fullActor) then
        if isSurvivalPlayerObject(fullActor) or isContainerOrBuildingObject(fullActor) then
            return true
        end
        if isAOf(fullActor, "/Script/Maine.SurvivalCreature", "SurvivalCreature")
            or isAOf(fullActor, "/Script/Maine.HarvestNode", "HarvestNode") then
            return false
        end
    end
    local clsHint = ""
    pcall(function()
        if obj.GetActorClassHard then
            local hc = obj:GetActorClassHard()
            if safeValid(hc) then clsHint = hc:GetFName():ToString():lower() end
        end
    end)
    if clsHint == "" then
        pcall(function()
            if obj.GetActorClassSoft then
                clsHint = ueStringToLua(obj:GetActorClassSoft()):lower()
            end
        end)
    end
    if clsHint ~= "" then
        if clsHint:find("survivalplayer", 1, true) ~= nil
            or clsHint:find("player_male", 1, true) ~= nil
            or clsHint:find("player_female", 1, true) ~= nil
            or clsHint:find("building", 1, true) ~= nil
            or clsHint:find("lootbag", 1, true) ~= nil
            or clsHint:find("storage", 1, true) ~= nil
            or clsHint:find("chest", 1, true) ~= nil
            or clsHint:find("backpack", 1, true) ~= nil then
            return true
        end
    end
    return false
end

--- 检查指定地面 ASpawnedItem 是否命中玩家丢弃/投掷/箭矢/玩家放置防刷规则，并返回 (blocked, preplaced, actorAddr)。
local function inspectSpawnedActorFlags(spawnedActor)
    if not safeValid(spawnedActor) then return false, 0, nil end
    local spawnedAddr = spawnedActor:GetAddress()
    if hasBoundedAddr(excludedSpawnedActorAddrs, spawnedAddr, EXCLUDED_ADDR_TTL) then
        return true, 0, spawnedAddr
    end
    local blocked = false
    local preplaced = 0
    pcall(function()
        local droppedBy = nil
        local droppedBySpawned = nil
        local attackOwner = nil
        pcall(function() droppedBy = spawnedActor:GetDroppedBy() end)
        pcall(function() droppedBySpawned = spawnedActor:GetDroppedBySpawnedActor() end)
        pcall(function() attackOwner = spawnedActor.AttackOwner end)
        if isExcludedDropperObject(droppedBy) or isExcludedDropperObject(droppedBySpawned) or safeValid(attackOwner) then
            blocked = true
            return
        end
        if spawnedActor.bWasThrown == true or spawnedActor.bWasThrown == 1
            or spawnedActor.bIsThrown == true or spawnedActor.bIsThrown == 1 then
            blocked = true
            return
        end
        pcall(function() preplaced = spawnedActor.PreplacedType or 0 end)
        if preplaced == 0 then
            pcall(function()
                if spawnedActor.GetPreplacedType then preplaced = spawnedActor:GetPreplacedType() or 0 end
            end)
        end
        if preplaced == 1 then
            -- EPreplacedType::PreplacedUser (1)：玩家手动放置物一律 1 倍
            blocked = true
        end
    end)
    return blocked, preplaced, spawnedAddr
end

--- 从地面 ASpawnedItem 抓取交互前快照（供 TryPickupItem 自动叠加装备分支在实体被销毁前溯源防刷与原始数量）。
local function snapshotSpawnedTarget(targetObj)
    local snap = {
        rowName = "",
        stackSize = 1,
        blocked = false,
        isNatural = false,
        actorAddr = nil,
        itemAddr = nil,
    }
    if not (safeValid(targetObj) and isSpawnedItemObject(targetObj)) then
        return snap
    end
    local blocked, preplaced, actorAddr = inspectSpawnedActorFlags(targetObj)
    snap.blocked = blocked
    snap.actorAddr = actorAddr
    snap.isNatural = (preplaced == 2 or preplaced == 3)
        or hasBoundedAddr(foliagePickupActorAddrs, actorAddr, FOLIAGE_ADDR_TTL)
    pcall(function()
        local it = targetObj:GetItem()
        if safeValid(it) then
            local ia = it:GetAddress()
            snap.itemAddr = ia
            if hasBoundedAddr(excludedItemObjAddrs, ia, EXCLUDED_ADDR_TTL) then
                snap.blocked = true
            end
            if hasBoundedAddr(foliagePickupItemAddrs, ia, FOLIAGE_ADDR_TTL) then
                snap.isNatural = true
            end
            local rn = ""
            pcall(function() rn = it.ItemDataRowHandle.RowName:ToString() end)
            snap.rowName = rn or ""
            snap.stackSize = math.max(1, tonumber(it.StackSize) or 1)
        end
    end)
    return snap
end

--- 读取玩家当前主手装备的 UItem、RowName 与当前堆叠数（用于 TryPickupItem 分支 2 叠加到主手鹅卵石/箭矢时的倍增与客机兜底）。
local function readEquippedMainWeapon(player)
    if not safeValid(player) then return nil, "", 0 end
    local weapon, rn, sz = nil, "", 0
    pcall(function()
        local eq = player.EquipmentComponent
        if not safeValid(eq) then return end
        if eq.GetWeapon then
            weapon = eq:GetWeapon()
        elseif eq.GetItemInSlot then
            weapon = eq:GetItemInSlot(1)
        end
        if safeValid(weapon) then
            pcall(function() rn = weapon.ItemDataRowHandle.RowName:ToString() end)
            sz = tonumber(weapon.StackSize) or 1
        end
    end)
    return weapon, rn or "", sz
end

--- 判定不可堆叠物品是否属于可倍增的「易腐昆虫生肉/食材」（CanSpoil=true 且不可装备、无耐久、非搬运物）。
-- 武器/防具/工具/饰品/火把等单件装备一律返回 false，严禁复制。
local function isPerishableNonEquipMaterial(item, rowName)
    if not safeValid(item) or isHaulingRowName(rowName) then return false end
    local canSpoil = false
    pcall(function()
        if item.CanSpoil then
            local v = item:CanSpoil()
            canSpoil = (v == true or v == 1)
        end
    end)
    if not canSpoil then
        pcall(function()
            if item.GetTotalSpoilTime and (tonumber(item:GetTotalSpoilTime()) or 0) > 0 then
                canSpoil = true
            end
        end)
    end
    if not canSpoil then return false end

    local canEquip = false
    pcall(function()
        if item.CanEquip then
            local v = item:CanEquip()
            canEquip = (v == true or v == 1)
        end
    end)
    if canEquip then return false end

    local eqSlot = 0
    pcall(function()
        if item.GetEquipmentSlot then eqSlot = tonumber(item:GetEquipmentSlot()) or 0 end
    end)
    if eqSlot ~= 0 then return false end

    local hasDur = false
    pcall(function()
        if item.HasDurability then
            local v = item:HasDurability()
            hasDur = (v == true or v == 1)
        end
    end)
    if hasDur then return false end

    local isHaul = false
    pcall(function()
        if item.IsAHaulingItem then
            local v = item:IsAHaulingItem()
            isHaul = (v == true or v == 1)
        end
    end)
    return not isHaul
end

--- 计算背包对指定 RowName 当前可额外容纳的总数量（已有未满堆叠余量 + 空槽 * maxStack），确保 Pre-Hook 加倍绝不撑爆背包槽数。
local function computeInventoryAvailableSpace(inv, rowName, maxStack, canStack)
    if not safeValid(inv) or not rowName or rowName == "" then return 0, 0 end
    local allowAdd = true
    pcall(function()
        if inv.bAllowAddItems == false or inv.bAllowAddItems == 0 then
            allowAdd = false
        end
    end)
    if not allowAdd then return 0, 0 end

    local emptySlots = 0
    local okEmp, emp = pcall(function() return inv:GetEmptySlots() end)
    if okEmp and type(emp) == "number" then
        emptySlots = math.max(0, emp)
    else
        pcall(function()
            local maxSz = inv.MaxSize or 0
            local curCnt = inv.Items and #inv.Items or 0
            emptySlots = math.max(0, maxSz - curCnt)
        end)
    end

    local mS = math.max(1, tonumber(maxStack) or 1)
    local partialRoom = 0
    if canStack and mS > 1 then
        pcall(function()
            local items = inv.Items
            if not items then return end
            for i = 1, #items do
                local it = items[i]
                if safeValid(it) then
                    local itRn = ""
                    pcall(function() itRn = it.ItemDataRowHandle.RowName:ToString() end)
                    if itRn == rowName then
                        local itCan = false
                        pcall(function()
                            local vCan = it:CanStack()
                            itCan = (vCan == true or vCan == 1)
                        end)
                        if itCan then
                            local itMax = mS
                            pcall(function() itMax = it:GetMaxStackSize() or mS end)
                            local itCur = tonumber(it.StackSize) or 1
                            if itMax > itCur then
                                partialRoom = partialRoom + (itMax - itCur)
                            end
                        end
                    end
                end
            end
        end)
    end

    return partialRoom + emptySlots * mS, emptySlots
end

--- 标记某个 UItem 对象已刚完成倍率结算（短时间窗防 TryPickupItem 分支 4 AddItem->ServerEquipItem 二次倍增）。
local function markItemRecentlyBoosted(itemAddr)
    if not itemAddr then return end
    local now = os.clock()
    recentlyBoostedItemAddrs[itemAddr] = now
    -- 轻量惰性清理，避免长局内存增长
    local count = 0
    for k, ts in pairs(recentlyBoostedItemAddrs) do
        count = count + 1
        if (now - ts) > 3.0 then
            recentlyBoostedItemAddrs[k] = nil
        end
    end
    if count > 256 then
        recentlyBoostedItemAddrs = { [itemAddr] = now }
    end
end

local function wasItemRecentlyBoosted(itemAddr)
    if not itemAddr then return false end
    local ts = recentlyBoostedItemAddrs[itemAddr]
    if not ts then return false end
    if (os.clock() - ts) <= 1.0 then
        return true
    end
    recentlyBoostedItemAddrs[itemAddr] = nil
    return false
end

--- 统一为刚入包或刚装备的可堆叠物品（或经校验的易腐昆虫生肉）补发额外倍率数量（先补主目标 UItem，再补背包已有堆叠，超堆叠自动溢出到空闲槽位）。
local function applyExtraStackAndOverflow(owner, inv, primaryItem, rowName, extraCount, maxStack, pathTag, allowSingleCopyOverflow, itemDataTable)
    local remaining = tonumber(extraCount) or 0
    if remaining <= 0 or not rowName or rowName == "" then return false end
    local boostedAny = false
    local mStack = math.max(1, tonumber(maxStack) or 1)

    -- 阶段 1：优先把新增数量叠加到本次刚入包/刚装备的主目标 UItem 本身（确保鹅卵石/箭矢等主手装备与新格优先拿到整组）
    local primaryAddr = nil
    if safeValid(primaryItem) and mStack > 1 then
        pcall(function()
            primaryAddr = primaryItem:GetAddress()
            local canS = false
            local vCan = primaryItem:CanStack()
            canS = (vCan == true or vCan == 1)
            if canS then
                local mS = mStack
                pcall(function() mS = primaryItem:GetMaxStackSize() or mStack end)
                local curS = tonumber(primaryItem.StackSize) or 1
                if mS > 1 then
                    local room = math.max(0, mS - curS)
                    local give = math.min(remaining, room)
                    if give > 0 then
                        primaryItem:AdjustStackSize(give)
                        remaining = remaining - give
                        boostedAny = true
                    end
                end
            end
        end)
    end

    -- 阶段 2：补满背包内同种已有堆叠
    if remaining > 0 and mStack > 1 and safeValid(inv) then
        pcall(function()
            local items = inv.Items
            if not items then return end
            for i = 1, #items do
                if remaining <= 0 then break end
                local it = items[i]
                if safeValid(it) and (primaryAddr == nil or it:GetAddress() ~= primaryAddr) then
                    local itRn = ""
                    pcall(function() itRn = it.ItemDataRowHandle.RowName:ToString() end)
                    if itRn == rowName then
                        local canS = false
                        pcall(function()
                            local vCan = it:CanStack()
                            canS = (vCan == true or vCan == 1)
                        end)
                        if canS then
                            local mS = mStack
                            pcall(function() mS = it:GetMaxStackSize() or mStack end)
                            local curS = tonumber(it.StackSize) or 1
                            if mS > 1 then
                                local room = math.max(0, mS - curS)
                                local give = math.min(remaining, room)
                                if give > 0 then
                                    it:AdjustStackSize(give)
                                    remaining = remaining - give
                                    boostedAny = true
                                end
                            end
                        end
                    end
                end
            end
        end)
    end

    -- 阶段 3：若当前堆叠已满且仍有溢出数量（或为易腐昆虫生肉补发单份副本），自动按空闲背包格补发（绝不强行塞爆）
    if remaining > 0 and (mStack > 1 or allowSingleCopyOverflow == true) and safeValid(inv) then
        local emptySlots = 0
        local okEmp, emp = pcall(function() return inv:GetEmptySlots() end)
        if okEmp and type(emp) == "number" then
            emptySlots = emp
        else
            pcall(function()
                local maxSz = inv.MaxSize or 0
                local curCnt = inv.Items and #inv.Items or 0
                emptySlots = math.max(0, maxSz - curCnt)
            end)
        end

        if emptySlots > 0 and inv.ServerCreateAndAddItem then
            local itemsTable = safeValid(itemDataTable) and itemDataTable or ensureAllItemsTable()
            local maxIter = (allowSingleCopyOverflow == true and mStack <= 1) and 8 or 32
            local guardIter = 0
            while remaining > 0 and emptySlots > 0 and guardIter < maxIter do
                guardIter = guardIter + 1
                local chunk = math.min(remaining, mStack)
                inModExtraAddDepth = inModExtraAddDepth + 1
                local okCreate = pcall(function()
                    inv:ServerCreateAndAddItem({ DataTable = itemsTable, RowName = FName(rowName) }, chunk)
                end)
                inModExtraAddDepth = math.max(0, inModExtraAddDepth - 1)
                if okCreate then
                    remaining = remaining - chunk
                    emptySlots = emptySlots - 1
                    boostedAny = true
                else
                    break
                end
            end
        end
    end

    if boostedAny then
        harvestBoostHits = harvestBoostHits + 1
        if safeValid(owner) then
            local ctx = interactContextByPlayer[owner:GetAddress()]
            if ctx then ctx.boostedDuringInteract = true end
        end
        if harvestBoostHits <= 15 then
            logInfo(string.format("采集入包倍率生效(#%d): %s +%d (路径=%s, 倍率=%dx)",
                harvestBoostHits, rowName, (tonumber(extraCount) or 0) - remaining, tostring(pathTag or "AddItem"), cfg.harvestMultiplier))
        end
    end
    return boostedAny
end

--- 评估某次新物品拾取/装备是否满足采集倍率资格与四重防刷规则；符合条件返回请求元数据，否则返回 nil。
local function evaluatePickupItemForBoost(owner, item)
    if not safeValid(owner) or not safeValid(item) then return nil end

    local hasAuth = true
    pcall(function()
        if owner.HasAuthority then hasAuth = (owner:HasAuthority() == true) end
    end)
    if not hasAuth then return nil end

    local itemAddr = item:GetAddress()
    if hasBoundedAddr(excludedItemObjAddrs, itemAddr, EXCLUDED_ADDR_TTL) or wasItemRecentlyBoosted(itemAddr) then
        return nil
    end

    local rn = ""
    local itemDataTable = nil
    pcall(function()
        local h = item.ItemDataRowHandle
        if h then
            if h.RowName then rn = h.RowName:ToString() end
            if h.DataTable and safeValid(h.DataTable) then itemDataTable = h.DataTable end
        end
    end)
    if rn == "" or rn == "None" or isHaulingRowName(rn) then
        return nil
    end

    local canStack = false
    local maxStack = 1
    pcall(function()
        local vCan = item:CanStack()
        canStack = (vCan == true or vCan == 1)
    end)
    pcall(function() maxStack = item:GetMaxStackSize() or 1 end)

    local isPerishableSingle = false
    if (not canStack) or maxStack <= 1 then
        if isPerishableNonEquipMaterial(item, rn) then
            isPerishableSingle = true
            canStack = false
            maxStack = 1
        else
            return nil
        end
    end

    -- 溯源地面 ASpawnedItem（依次检查 ItemVisuals.FullActor、item:GetOuter()，仅在目标确属该物品时兜底近期交互目标）
    local ownerAddr = owner:GetAddress()
    local spawnedActor = nil
    pcall(function()
        local visLod = unwrapWeakObject(item.ItemVisuals)
        if safeValid(visLod) then
            local fa = nil
            pcall(function() fa = visLod.FullActor end)
            if not safeValid(fa) then
                pcall(function() if visLod.K2_GetFullActor then fa = visLod:K2_GetFullActor() end end)
            end
            if safeValid(fa) and isSpawnedItemObject(fa) then
                spawnedActor = fa
            end
        end
    end)
    if not safeValid(spawnedActor) then
        pcall(function()
            local itemOuter = item:GetOuter()
            if safeValid(itemOuter) and isSpawnedItemObject(itemOuter) then
                spawnedActor = itemOuter
            end
        end)
    end
    local ctx = interactContextByPlayer[ownerAddr]
    local ctxFresh = (ctx ~= nil and (os.clock() - ctx.clock) <= 0.75)
    if (not safeValid(spawnedActor)) and ctxFresh then
        -- 防止摸死虫尸体（ULootComponent 新建 UItem）误套用 0.75 秒内残留的旧 ASpawnedItem（例如插在虫身上的投掷长矛/箭矢）
        if safeValid(ctx.target) and isSpawnedItemObject(ctx.target) then
            local targetMatchesItem = false
            pcall(function()
                local tIt = ctx.target.GetItem and ctx.target:GetItem() or nil
                if safeValid(tIt) and tIt:GetAddress() == itemAddr then
                    targetMatchesItem = true
                end
            end)
            if (not targetMatchesItem) and ctx.targetSnap then
                if ctx.targetSnap.itemAddr == itemAddr
                    or (ctx.targetSnap.rowName ~= "" and ctx.targetSnap.rowName == rn) then
                    targetMatchesItem = true
                end
            end
            if targetMatchesItem then
                spawnedActor = ctx.target
            end
        end
    end

    -- 四重防刷校验：拦截玩家丢弃物、投掷物、射出的箭矢(AttackOwner)、玩家放置物(PreplacedUser=1)与拆建返还物
    local preplaced = 0
    local spawnedAddr = nil
    if safeValid(spawnedActor) then
        local blocked
        blocked, preplaced, spawnedAddr = inspectSpawnedActorFlags(spawnedActor)
        if blocked then return nil end
        if consumeMatchingExcludedDropEvent(rn, spawnedActor) then
            return nil
        end
    elseif ctxFresh and ctx.targetSnap and ctx.targetSnap.rowName == rn and ctx.targetSnap.blocked then
        return nil
    end

    -- 区分「天然散落物直拾」(ISM 非破坏替换 / PreplacedDesign / 植被交互) 与「采集/击杀掉落及摸尸」
    local isNaturalDirectPickup = (preplaced == 2 or preplaced == 3)
        or hasBoundedAddr(foliagePickupActorAddrs, spawnedAddr, FOLIAGE_ADDR_TTL)
        or hasBoundedAddr(foliagePickupItemAddrs, itemAddr, FOLIAGE_ADDR_TTL)
    if (not isNaturalDirectPickup) and ctxFresh then
        if (not safeValid(spawnedActor)) and ctx.isFoliage then
            isNaturalDirectPickup = true
        elseif ctx.targetSnap and ctx.targetSnap.rowName == rn and ctx.targetSnap.isNatural then
            isNaturalDirectPickup = true
        end
    end
    if isNaturalDirectPickup and not cfg.harvestAffectPickup then
        return nil
    end

    return {
        owner = owner,
        item = item,
        itemAddr = itemAddr,
        spawnedAddr = spawnedAddr,
        rowName = rn,
        itemDataTable = itemDataTable,
        canStack = canStack,
        isPerishableSingle = isPerishableSingle,
        maxStack = maxStack,
        mult = cfg.harvestMultiplier,
        origStack = math.max(1, tonumber(item.StackSize) or 1),
    }
end

--- 轻量记录玩家交互上下文（在按 E / 长按交互容器、烤肉架、晾干架、掉落背包期间拉高 inNonHarvestAddDepth 防刷，同时快照地面目标与主手装备）。
local function enterInteractContext(player, explicitTarget, forceContainer, forceFoliage)
    if not safeValid(player) then return end
    local pAddr = player:GetAddress()
    local targetObj = explicitTarget
    local isFoliage = (forceFoliage == true)
    local isCont = (forceContainer == true)
    pcall(function()
        if not safeValid(targetObj) then
            targetObj = unwrapInteractable(player.InteractableInRange)
        end
        if not safeValid(targetObj) then
            targetObj = unwrapInteractable(player.InteractableInRangeOnClient)
        end
        if not safeValid(targetObj) then
            targetObj = unwrapInteractable(player.TemporarilyDeinstancedInteractableInRange)
        end
        if not isFoliage then
            isFoliage = hasValidFoliageKey(player.InteractableFoliageKeyInRange)
                or hasValidFoliageKey(player.InteractableFoliageKeyInRangeOnClient)
        end
        if (not isCont) and safeValid(targetObj) then
            isCont = isContainerOrBuildingObject(targetObj)
        end
    end)
    if isCont then
        inNonHarvestAddDepth = inNonHarvestAddDepth + 1
    end
    local targetSnap = snapshotSpawnedTarget(targetObj)
    local eqWeapon, eqRow, eqStack = readEquippedMainWeapon(player)
    local prev = interactContextByPlayer[pAddr]
    local prevStack = (prev and prev.depthStack) or {}
    table.insert(prevStack, isCont)
    interactContextByPlayer[pAddr] = {
        target = targetObj,
        targetSnap = targetSnap,
        isContainer = isCont,
        isFoliage = isFoliage,
        equipWeapon = eqWeapon,
        equipWeaponRow = eqRow,
        equipWeaponBefore = eqStack,
        boostedDuringInteract = false,
        depthStack = prevStack,
        clock = os.clock(),
    }
end

local function leaveInteractContext(player)
    if not safeValid(player) then return end
    local pAddr = player:GetAddress()
    local ctx = interactContextByPlayer[pAddr]
    if ctx then
        local wasBlocked = false
        if ctx.depthStack and #ctx.depthStack > 0 then
            wasBlocked = (table.remove(ctx.depthStack) == true)
            if wasBlocked then
                inNonHarvestAddDepth = math.max(0, inNonHarvestAddDepth - 1)
            end
        end

        -- 联机客机兜底（TryPickupItem 分支 2：客机玩家手持鹅卵石/箭矢再按 E 拾取同类物品时，ClientOnItemAdded 为发往客机的 Client RPC，
        -- 在房主端不触发本地 Native Hook，此处直接比对主手装备实际堆叠增量并在房主端补足倍率，同时防重复触发）
        if (not wasBlocked) and (not ctx.boostedDuringInteract) and inNonHarvestAddDepth == 0 and inModExtraAddDepth == 0
            and cfg.harvestEnabled and cfg.harvestMultiplier and cfg.harvestMultiplier > 1
            and ctx.equipWeaponRow and ctx.equipWeaponRow ~= "" then
            pcall(function()
                local hasAuth = true
                if player.HasAuthority then hasAuth = (player:HasAuthority() == true) end
                if not hasAuth then return end
                local curWeapon, curRow, curStack = readEquippedMainWeapon(player)
                if safeValid(curWeapon) and curRow == ctx.equipWeaponRow and curStack > (ctx.equipWeaponBefore or 0) then
                    local delta = curStack - (ctx.equipWeaponBefore or 0)
                    local snap = ctx.targetSnap
                    if snap and snap.rowName == curRow and snap.blocked then return end
                    if consumeMatchingExcludedDropEvent(curRow, player) then return end
                    local isNat = ctx.isFoliage or (snap and snap.rowName == curRow and snap.isNatural)
                    if isNat and not cfg.harvestAffectPickup then return end
                    local canS = false
                    local vCan = curWeapon:CanStack()
                    canS = (vCan == true or vCan == 1)
                    local maxS = curWeapon:GetMaxStackSize() or 1
                    if canS and maxS > 1 then
                        local extra = delta * (cfg.harvestMultiplier - 1)
                        applyExtraStackAndOverflow(player, player.InventoryComponent, curWeapon, curRow, extra, maxS, "InteractEquipFallback")
                    end
                end
            end)
        end

        -- 保留极短时间窗（0.75s）内的植被直拾标记供延迟动画入包判定，容器标记不跨调用残留
        ctx.isContainer = false
    end
end

--- 在 GameThread 统一注册交互、入包与自动装备倍率 Hook（见 ADR-0006）。
local function registerPickupMultiplierHooks()
-- 触碰自动拾取上下文快照（如踩过地上箭矢/鹅卵石触发 ASpawnedItem:HandleTouch）
pcall(function()
    RegisterHook("/Script/Maine.SpawnedItem:HandleTouch", function(selfParam, actorParam)
        pcall(function()
            local si = selfParam:get()
            local actor = actorParam and actorParam:get() or nil
            if not safeValid(si) or not isSurvivalPlayerObject(actor) then return end
            local pAddr = actor:GetAddress()
            local prev = interactContextByPlayer[pAddr]
            local snap = snapshotSpawnedTarget(si)
            local eqWeapon, eqRow, eqStack = readEquippedMainWeapon(actor)
            interactContextByPlayer[pAddr] = {
                target = si,
                targetSnap = snap,
                isContainer = false,
                isFoliage = snap.isNatural,
                equipWeapon = eqWeapon,
                equipWeaponRow = eqRow,
                equipWeaponBefore = eqStack,
                boostedDuringInteract = false,
                depthStack = (prev and prev.depthStack) or {},
                clock = os.clock(),
            }
        end)
    end)
end)

-- 按实机 SDK（Maine.hpp）精确挂接短按交互与全部长按交互入口（Actor / Building / Foliage 三分入口）：
pcall(function()
    RegisterHook("/Script/Maine.SurvivalPlayerCharacter:ServerHandleInteract", function(selfParam)
        enterInteractContext(selfParam:get(), nil, false, false)
    end, function(selfParam)
        leaveInteractContext(selfParam:get())
    end)
end)

for _, actorHoldPath in ipairs({
    "/Script/Maine.SurvivalPlayerCharacter:ServerHandleHoldInteractActor",
    "/Script/Maine.SurvivalPlayerCharacter:ServerEndHoldInteractActor",
}) do
    pcall(function()
        RegisterHook(actorHoldPath, function(selfParam, targetParam)
            local tObj = nil
            pcall(function() tObj = targetParam and targetParam:get() or nil end)
            enterInteractContext(selfParam:get(), unwrapInteractable(tObj), false, false)
        end, function(selfParam)
            leaveInteractContext(selfParam:get())
        end)
    end)
end

pcall(function()
    RegisterHook("/Script/Maine.SurvivalPlayerCharacter:ServerHoldInteractSecondaryActor", function(selfParam, _chanParam, targetParam)
        local tObj = nil
        pcall(function() tObj = targetParam and targetParam:get() or nil end)
        enterInteractContext(selfParam:get(), unwrapInteractable(tObj), false, false)
    end, function(selfParam)
        leaveInteractContext(selfParam:get())
    end)
end)

for _, bldHoldPath in ipairs({
    "/Script/Maine.SurvivalPlayerCharacter:ServerHandleHoldInteractBuilding",
    "/Script/Maine.SurvivalPlayerCharacter:ServerHoldInteractSecondaryBuilding",
    "/Script/Maine.SurvivalPlayerCharacter:ServerEndHoldInteractBuilding",
}) do
    pcall(function()
        RegisterHook(bldHoldPath, function(selfParam)
            enterInteractContext(selfParam:get(), nil, true, false)
        end, function(selfParam)
            leaveInteractContext(selfParam:get())
        end)
    end)
end

for _, folHoldPath in ipairs({
    "/Script/Maine.SurvivalPlayerCharacter:ServerHandleHoldInteractFoliage",
    "/Script/Maine.SurvivalPlayerCharacter:ServerHoldInteractSecondaryFoliage",
    "/Script/Maine.SurvivalPlayerCharacter:ServerEndHoldInteractFoliage",
}) do
    pcall(function()
        RegisterHook(folHoldPath, function(selfParam)
            enterInteractContext(selfParam:get(), nil, false, true)
        end, function(selfParam)
            leaveInteractContext(selfParam:get())
        end)
    end)
end

-- 统一全路径入包与自动装备倍率 Hook（ADR-0005 实机二进制全覆盖版）：
--   1. /Script/Maine.InventoryComponent:AddItem：覆盖 TryPickupItem 分支 4（经 ServerAddItem 尾调用 AddItem）与 ULootComponent 摸尸直入背包；
--   2. /Script/Maine.EquipmentComponent:ServerEquipItem（bCheckInventory=false）：覆盖 TryPickupItem 分支 1/3 空手自动装备鹅卵石/箭矢；
--   3. /Script/Maine.InventoryComponent:ClientOnItemAdded（inAddItemDepth==0）：覆盖 TryPickupItem 分支 2 手持鹅卵石/箭矢时继续拾取直接叠加主手。
pcall(function()
    RegisterHook("/Script/Maine.InventoryComponent:AddItem", function(selfParam, itemParam, isNewParam)
        inAddItemDepth = inAddItemDepth + 1
        if not (cfg.harvestEnabled and cfg.harvestMultiplier and cfg.harvestMultiplier > 1) then
            return
        end
        if inNonHarvestAddDepth > 0 or inModExtraAddDepth > 0 then
            return
        end

        local isNew = false
        if isNewParam then
            local v = isNewParam:get()
            isNew = (v == true or v == 1)
        end
        if not isNew then return end

        local inv = selfParam:get()
        local item = itemParam and itemParam:get() or nil
        if not safeValid(inv) or not safeValid(item) then return end

        local owner = getComponentOwnerPlayer(inv)
        if not owner then return end

        local eval = evaluatePickupItemForBoost(owner, item)
        if not eval then return end

        eval.beforeCount = countRowInInventory(inv, eval.rowName)
        eval.preAdded = 0
        eval.totalExtra = eval.origStack * math.max(0, (eval.mult or 1) - 1)

        -- 关键修复（首次采集即走倍率 + 原生 HUD 同步显示正确总数）：
        -- 原版 UInventoryComponent::AddItem 会先读取 item->StackSize、执行 AddItemInternal，
        -- 再在函数末尾触发 OnItemAdded 与 ClientOnItemAdded(TotalCount) 后才回到 Post-Hook。
        -- 在 Pre-Hook 核验背包安全余量后直接抬升 item.StackSize，确保首次采集入包、背包显示与左下角 HUD 播报 100% 同步走倍率！
        if eval.canStack and eval.maxStack > 1 and eval.totalExtra > 0 then
            local availSpace = computeInventoryAvailableSpace(inv, eval.rowName, eval.maxStack, true)
            if availSpace > 0 then
                local itemRoom = math.max(0, eval.maxStack - eval.origStack)
                local invExtraRoom = math.max(0, availSpace - eval.origStack)
                local preWant = math.min(eval.totalExtra, itemRoom, invExtraRoom)
                if preWant > 0 then
                    local beforeSz = tonumber(item.StackSize) or eval.origStack
                    pcall(function() item:AdjustStackSize(preWant) end)
                    local afterSz = tonumber(item.StackSize) or beforeSz
                    eval.preAdded = math.max(0, afterSz - beforeSz)
                end
            end
        end

        local invAddr = inv:GetAddress()
        local stk = pendingAddItemBoosts[invAddr]
        if not stk then
            stk = {}
            pendingAddItemBoosts[invAddr] = stk
        end
        table.insert(stk, eval)
    end, function(selfParam)
        inAddItemDepth = math.max(0, inAddItemDepth - 1)
        local inv = selfParam:get()
        if not safeValid(inv) then return end
        local invAddr = inv:GetAddress()
        local stk = pendingAddItemBoosts[invAddr]
        if not stk or #stk == 0 then return end
        local req = table.remove(stk)
        if #stk == 0 then
            pendingAddItemBoosts[invAddr] = nil
        end
        if not req then return end

        if req.itemAddr then foliagePickupItemAddrs[req.itemAddr] = nil end
        if req.spawnedAddr then foliagePickupActorAddrs[req.spawnedAddr] = nil end

        local extraMult = (req.mult or 1) - 1
        if extraMult <= 0 then return end

        -- 用前后精确增量确认物品确实入包；若背包已满被引擎拒绝（actualAdded <= 0），立刻回滚 Pre-Hook 预加量绝不污染地面物品
        local afterCount = countRowInInventory(inv, req.rowName)
        local actualAdded = afterCount - (req.beforeCount or 0)
        if actualAdded <= 0 then
            if (req.preAdded or 0) > 0 and safeValid(req.item) then
                pcall(function() req.item:AdjustStackSize(-req.preAdded) end)
            end
            return
        end

        -- 计算除 Pre-Hook 已随原版 AddItem 一起入包的增量外，是否还有超堆叠/易腐生肉副本需要 Post-Hook 补发
        local preAdded = req.preAdded or 0
        local baseAdded = math.max(0, actualAdded - preAdded)
        if preAdded > 0 then
            -- 若原版 AddItem 实际接纳量小于 origStack + preAdded（例如背包仅剩部分空间），以实际已入包 preAdded 计次
            harvestBoostHits = harvestBoostHits + 1
            markItemRecentlyBoosted(req.itemAddr)
            if safeValid(req.owner) then
                local ctx = interactContextByPlayer[req.owner:GetAddress()]
                if ctx then ctx.boostedDuringInteract = true end
            end
            if harvestBoostHits <= 15 then
                logInfo(string.format("采集入包倍率生效(#%d): %s +%d (路径=AddItem-Pre, 倍率=%dx)",
                    harvestBoostHits, req.rowName, preAdded, cfg.harvestMultiplier))
            end
        end

        local wantTotalExtra = (baseAdded > 0 and (baseAdded * extraMult)) or (req.totalExtra or 0)
        local remainingExtra = math.max(0, wantTotalExtra - preAdded)
        if remainingExtra <= 0 then return end

        -- 若刚入包的 UItem 仍在背包列表中，将其作为首选目标，确保紧随其后的自动装备拿到整组
        local primaryInInv = nil
        pcall(function()
            local items = inv.Items
            if items and req.itemAddr then
                for i = 1, #items do
                    local it = items[i]
                    if safeValid(it) and it:GetAddress() == req.itemAddr then
                        primaryInInv = it
                        break
                    end
                end
            end
        end)

        local boostedOverflow = applyExtraStackAndOverflow(
            req.owner, inv, primaryInInv, req.rowName, remainingExtra, req.maxStack,
            req.isPerishableSingle and "AddItem-PerishableMeat" or (preAdded > 0 and "AddItem-Overflow" or "AddItem"),
            req.isPerishableSingle == true, req.itemDataTable)
        if boostedOverflow then
            markItemRecentlyBoosted(req.itemAddr)
        end
    end)
end)

-- 路径 2：TryPickupItem 分支 1/3 空手自动装备可堆叠物（如空手捡鹅卵石/箭矢直接走 ServerEquipItem(Item, false) 绕过 AddItem）
pcall(function()
    RegisterHook("/Script/Maine.EquipmentComponent:ServerEquipItem", function(selfParam, itemParam, checkInvParam)
        if not (cfg.harvestEnabled and cfg.harvestMultiplier and cfg.harvestMultiplier > 1) then
            return
        end
        if inNonHarvestAddDepth > 0 or inModExtraAddDepth > 0 or inAddItemDepth > 0 then
            return
        end
        -- bCheckInventory=true 表示从背包/快捷栏切换装备，严禁倍增；仅地面直拾自动装备时 TryPickupItem 传入 false
        local checkInv = true
        if checkInvParam then
            local v = checkInvParam:get()
            checkInv = (v == true or v == 1)
        end
        if checkInv then return end

        local eq = selfParam:get()
        local item = itemParam and itemParam:get() or nil
        if not safeValid(eq) or not safeValid(item) then return end

        local owner = getComponentOwnerPlayer(eq)
        if not owner then return end

        local eval = evaluatePickupItemForBoost(owner, item)
        if not eval or eval.isPerishableSingle then return end

        local eqAddr = eq:GetAddress()
        local stk = pendingEquipBoosts[eqAddr]
        if not stk then
            stk = {}
            pendingEquipBoosts[eqAddr] = stk
        end
        table.insert(stk, eval)
    end, function(selfParam)
        local eq = selfParam:get()
        if not safeValid(eq) then return end
        local eqAddr = eq:GetAddress()
        local stk = pendingEquipBoosts[eqAddr]
        if not stk or #stk == 0 then return end
        local req = table.remove(stk)
        if #stk == 0 then
            pendingEquipBoosts[eqAddr] = nil
        end
        if not req then return end

        if req.itemAddr then foliagePickupItemAddrs[req.itemAddr] = nil end
        if req.spawnedAddr then foliagePickupActorAddrs[req.spawnedAddr] = nil end
        if wasItemRecentlyBoosted(req.itemAddr) then return end

        local extraMult = (req.mult or 1) - 1
        if extraMult <= 0 then return end

        local inv = nil
        pcall(function() inv = req.owner.InventoryComponent end)
        local boosted = applyExtraStackAndOverflow(
            req.owner, inv, req.item, req.rowName, (req.origStack or 1) * extraMult,
            req.maxStack, "ServerEquipItem", false, req.itemDataTable)
        if boosted then
            markItemRecentlyBoosted(req.itemAddr)
            if safeValid(inv) then
                -- 标记该物品刚由 ServerEquipItem 完成倍增，防止 5 条指令后的 ClientOnItemAdded 二次叠加
                recentEquipHandledByInv[inv:GetAddress()] = { rowName = req.rowName, clock = os.clock() }
            end
        end
    end)
end)

-- 路径 3：TryPickupItem 分支 2 手持同类可堆叠物继续拾取（如手持鹅卵石再捡鹅卵石，绕过 AddItem 与 ServerEquipItem 直调 ClientOnItemAdded）
pcall(function()
    RegisterHook("/Script/Maine.InventoryComponent:ClientOnItemAdded", function(selfParam, rowHandleParam, isNewParam)
        if inAddItemDepth > 0 or inNonHarvestAddDepth > 0 or inModExtraAddDepth > 0 then
            return
        end
        if not (cfg.harvestEnabled and cfg.harvestMultiplier and cfg.harvestMultiplier > 1) then
            return
        end
        local isNew = false
        if isNewParam then
            local v = isNewParam:get()
            isNew = (v == true or v == 1)
        end
        if not isNew then return end

        local inv = selfParam:get()
        if not safeValid(inv) then return end
        local owner = getComponentOwnerPlayer(inv)
        if not owner then return end
        local hasAuth = true
        pcall(function()
            if owner.HasAuthority then hasAuth = (owner:HasAuthority() == true) end
        end)
        if not hasAuth then return end

        local rn = ""
        pcall(function()
            local h = rowHandleParam and rowHandleParam:get() or nil
            if h and h.RowName then rn = h.RowName:ToString() end
        end)
        if rn == "" or rn == "None" or isHaulingRowName(rn) then return end

        -- 若刚由 ServerEquipItem（分支 1/3）倍增过，消费防重标记并直接返回
        local invAddr = inv:GetAddress()
        local recent = recentEquipHandledByInv[invAddr]
        if recent and recent.rowName == rn and (os.clock() - recent.clock) <= 0.1 then
            recentEquipHandledByInv[invAddr] = nil
            return
        end

        local weapon, wRn, _ = readEquippedMainWeapon(owner)
        if not safeValid(weapon) or wRn ~= rn then return end

        local canS = false
        local maxS = 1
        pcall(function()
            local vCan = weapon:CanStack()
            canS = (vCan == true or vCan == 1)
            maxS = weapon:GetMaxStackSize() or 1
        end)
        if (not canS) or maxS <= 1 then return end

        local ownerAddr = owner:GetAddress()
        local ctx = interactContextByPlayer[ownerAddr]
        local ctxFresh = (ctx ~= nil and (os.clock() - ctx.clock) <= 0.75)
        local snap = (ctxFresh and ctx.targetSnap and ctx.targetSnap.rowName == rn) and ctx.targetSnap or nil
        if snap and snap.blocked then return end
        if consumeMatchingExcludedDropEvent(rn, owner) then return end

        local isNaturalDirectPickup = (snap and snap.isNatural == true) or (ctxFresh and ctx.isFoliage == true)
        if isNaturalDirectPickup and not cfg.harvestAffectPickup then
            return
        end

        local delta = (snap and snap.stackSize) or 1
        if ctxFresh and ctx.equipWeaponRow == rn and (ctx.equipWeaponBefore or 0) > 0 then
            local curS = tonumber(weapon.StackSize) or 1
            if curS > ctx.equipWeaponBefore then
                delta = curS - ctx.equipWeaponBefore
            end
        end
        if snap and snap.itemAddr then foliagePickupItemAddrs[snap.itemAddr] = nil end
        if snap and snap.actorAddr then foliagePickupActorAddrs[snap.actorAddr] = nil end

        local extra = delta * (cfg.harvestMultiplier - 1)
        applyExtraStackAndOverflow(owner, inv, weapon, rn, extra, maxS, "ClientOnItemAdded-EquipStack")
    end)
end)
end

-- ============================================================
-- 6.5. 死亡保护扩展：一键找回掉落背包（唤醒远距 LOD + 瞬移到目标玩家脚边）
-- ============================================================

--- 提取指定玩家角色（及其 PlayerState）的归一化 GUID 键与小写玩家名，用于匹配掉落背包归属。
local function extractPlayerIdentity(pawn)
    local gKey = ""
    local nameLow = ""
    if not safeValid(pawn) then return gKey, nameLow end

    pcall(function()
        local ps = pawn.PlayerState
        if safeValid(ps) then
            gKey = guidToKey(ps.PlayerGuid)
            if gKey == "" then
                pcall(function() gKey = guidToKey(ps:GetPlayerGuid()) end)
            end
            pcall(function()
                local pn = ueStringToLua(ps:GetPlayerName())
                if pn ~= "" then nameLow = pn:lower() end
            end)
        end
    end)
    if gKey == "" then
        pcall(function() gKey = guidToKey(pawn.PlayerGuid) end)
    end
    return gKey, nameLow
end

--- 判断一个 ALootBag 内部是否已经没有物品（用于跳过已被捡空但尚未销毁的空背包）。
local function isLootBagEmpty(bag)
    if not safeValid(bag) then return true end
    local empty = false
    pcall(function()
        local inv = bag.InventoryComponent
        if not safeValid(inv) then
            empty = true
            return
        end
        local okEmpty, isEmp = pcall(function() return inv:IsInventoryEmpty() end)
        if okEmpty and isEmp == true then
            empty = true
            return
        end
        local items = inv.Items
        if items and #items == 0 then
            empty = true
        end
    end)
    return empty
end

--- 将 UE4SS TSoftClassPtr / TSoftObjectPtr / FSoftObjectPath 安全转换为资产路径字符串。
-- 优先走 UE4SS 4.x 原生 TSoftObjectPtrUserdata:GetObjectID():GetAssetPathName():ToString()，
-- 彻底过滤 "TSoftObjectPtrUserdata: 0x..." 指针文本，防止污染 catalog.json / config.json。
local function softClassToString(softCls)
    if not softCls then return "" end
    if type(softCls) == "string" then
        if softCls == "" or softCls == "None"
            or softCls:find("Userdata:", 1, true)
            or softCls:find("userdata:", 1, true) then
            return ""
        end
        return softCls
    end

    local softStr = ""
    -- 1. UE4SS 4.x TSoftObjectPtrUserdata -> GetObjectID() -> FSoftObjectPathUserdata -> GetAssetPathName()
    pcall(function()
        if softCls.GetObjectID then
            local oid = softCls:GetObjectID()
            if oid then
                if oid.GetAssetPathName then
                    local apn = oid:GetAssetPathName()
                    if type(apn) == "string" then
                        softStr = apn
                    elseif apn and apn.ToString then
                        softStr = apn:ToString()
                    end
                elseif oid.AssetPathName then
                    local apn = oid.AssetPathName
                    if type(apn) == "string" then
                        softStr = apn
                    elseif apn and apn.ToString then
                        softStr = apn:ToString()
                    end
                end
            end
        end
    end)

    -- 2. 直接 FSoftObjectPath 接口
    if softStr == "" or softStr == "None" then
        pcall(function()
            if softCls.GetAssetPathName then
                local apn = softCls:GetAssetPathName()
                if type(apn) == "string" then
                    softStr = apn
                elseif apn and apn.ToString then
                    softStr = apn:ToString()
                end
            end
        end)
    end
    if softStr == "" or softStr == "None" then
        pcall(function()
            local apn = softCls.AssetPathName
            if type(apn) == "string" then
                softStr = apn
            elseif apn and apn.ToString then
                softStr = apn:ToString()
            end
        end)
    end

    -- 3. ToString() 兜底
    if softStr == "" or softStr == "None" then
        pcall(function()
            if softCls.ToString then
                local s = softCls:ToString()
                if type(s) == "string" then softStr = s end
            end
        end)
    end

    -- 4. 若资产已在内存中，纯只读读取 GetWeakPtr():Get():GetFName()（不触发任何加载）
    if softStr == "" or softStr == "None"
        or softStr:find("Userdata:", 1, true)
        or softStr:find("userdata:", 1, true) then
        softStr = ""
        pcall(function()
            if softCls.GetWeakPtr then
                local wp = softCls:GetWeakPtr()
                local obj = wp and wp.Get and wp:Get() or nil
                if safeValid(obj) then
                    softStr = obj:GetFName():ToString()
                end
            end
        end)
    end

    if type(softStr) ~= "string" or softStr == "" or softStr == "None"
        or softStr:find("Userdata:", 1, true)
        or softStr:find("userdata:", 1, true)
        or softStr:find("table:", 1, true) then
        return ""
    end
    return softStr
end

--- 从 UBaseLODActor 提取未加载目标蓝图短类名（纯只读查询，绝不触发 LOD 唤醒）。
local function getLodActorClassShort(lod)
    local clsShort = ""
    if not safeValid(lod) then return clsShort end
    pcall(function()
        local hardCls = lod:GetActorClassHard()
        if safeValid(hardCls) then
            clsShort = cleanClassName(hardCls:GetFName():ToString())
        end
    end)
    if clsShort == "" then
        pcall(function()
            local softCls = lod:GetActorClassSoft()
            local softStr = softClassToString(softCls)
            if softStr ~= "" then
                clsShort = cleanClassName(softStr)
            end
        end)
    end
    return clsShort
end

--- 在不唤醒 LOD 的前提下，通过 InventoryLODComponent.ProxyComponent 判断远距未加载背包是否已空。
-- @return true=确认已空, false=确认非空或无法判定（交由唤醒后二次校验）
local function isUnloadedLodInventoryEmpty(lod)
    local empty = false
    if not safeValid(lod) then return false end
    pcall(function()
        local comps = lod.LODComponents
        if not comps then return end
        for i = 1, #comps do
            local comp = comps[i]
            if safeValid(comp) then
                local cname = ""
                pcall(function() cname = comp:GetClass():GetFName():ToString() end)
                if cname == "InventoryLODComponent" then
                    local proxyComp = nil
                    pcall(function() proxyComp = comp.ProxyComponent end)
                    if safeValid(proxyComp) then
                        local okEmp, isEmp = pcall(function() return proxyComp:IsInventoryEmpty() end)
                        if okEmp and isEmp == true then
                            empty = true
                            return
                        end
                        local items = nil
                        pcall(function() items = proxyComp.Items end)
                        if items and #items == 0 then
                            empty = true
                            return
                        end
                    end
                end
            end
        end
    end)
    return empty
end

-- 背包落点安全校验模块（收纳为单一局部表避免触碰 Lua 5.3 主块 200 local 上限；显式拆开“地面落差上限”与“传送微调容差”，见 ADR-0002）
local BagRecovery = {
    MAX_GROUND_DROP_UE = 120.0,         -- 候选点/实际落点下方允许的最大地面落差（防悬崖/深渊，绝不作传送容差）
    MAX_GROUND_STEP_UP_UE = 60.0,       -- 允许候选地面高于玩家脚底的最大台阶高度（防落到天花板/二楼）
    BAG_REST_Z_OFFSET_UE = 15.0,        -- 背包贴合已确认实体地面时的轻抬余量（约 0.15 cm）
    BAG_CLEARANCE_PAD_UE = 6.0,         -- 动态碰撞净空在背包底部之上的额外防穿模余量
    MAX_BAG_CLEARANCE_Z_UE = 60.0,      -- 动态背包碰撞净空上限（避免受非阻挡交互体积误抬过高）
    MAX_TELEPORT_DRIFT_XY_UE = 35.0,    -- K2_TeleportTo 水平微调允许上限（远小于 95 UE，杜绝滑到身后）
    MAX_TELEPORT_DRIFT_Z_UE = 40.0,     -- K2_TeleportTo 垂直微调允许上限（兼容石块平台等轻微凹凸表面）
    MAX_PICKUP_REACH_XY_UE = 220.0,     -- 玩家就地按 E 拾取的水平可达上限（约 2.20 cm）
    MAX_PICKUP_FLOOR_DELTA_Z_UE = 75.0, -- 背包实际落点与玩家脚底的最大高度差（防错层）
    MIN_BAG_SEPARATION_XY_UE = 40.0,    -- 多背包防重叠最小水平间距（多包回退绝不落到同一点）
    ROLLBACK_CONFIRM_EPS_UE = 15.0,     -- 复核失败回滚原位后的读回确认误差上限
    UNMOVED_EPS_UE = 5.0,               -- 判定背包未曾发生位移的阈值
    TRACE_ZERO_COLOR = { R = 0.0, G = 0.0, B = 0.0, A = 0.0 },
    cachedKismetSysLib = nil,
}

function BagRecovery.getKismetSystemLib()
    if safeValid(BagRecovery.cachedKismetSysLib) then return BagRecovery.cachedKismetSysLib end
    local ok, obj = pcall(function()
        if UEHelpers.GetKismetSystemLibrary then return UEHelpers.GetKismetSystemLibrary() end
        return StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
    end)
    if ok and safeValid(obj) then BagRecovery.cachedKismetSysLib = obj; return obj end
    return nil
end

function BagRecovery.isBitTrue(val)
    return val == true or val == 1
end

function BagRecovery.readVector3(v)
    if not v then return nil end
    local ok, x, y, z = pcall(function() return v.X, v.Y, v.Z end)
    if not (ok and type(x) == "number" and type(y) == "number" and type(z) == "number") then
        return nil
    end
    return { X = x, Y = y, Z = z }
end

function BagRecovery.distXY(a, b)
    local dx = a.X - b.X
    local dy = a.Y - b.Y
    return math.sqrt(dx * dx + dy * dy)
end

function BagRecovery.dist3D(a, b)
    local dx = a.X - b.X
    local dy = a.Y - b.Y
    local dz = a.Z - b.Z
    return math.sqrt(dx * dx + dy * dy + dz * dz)
end

function BagRecovery.isTooCloseToOccupied(x, y, occupiedSpots, minSep)
    local pt = { X = x, Y = y }
    for _, spot in ipairs(occupiedSpots) do
        if BagRecovery.distXY(pt, spot) < minSep then return true end
    end
    return false
end

function BagRecovery.extractHitPoint(hit)
    if not hit then return nil end
    local pt = nil
    pcall(function() pt = BagRecovery.readVector3(hit.ImpactPoint) end)
    if pt then return pt end
    pcall(function() pt = BagRecovery.readVector3(hit.Location) end)
    return pt
end

--- 判断射线是否真正起点穿透（规避 UE4SS GetNonTrivialLocal 对 FHitResult 位域漏掩码缺陷，见 ADR-0002）。
-- FHitResult 中 bBlockingHit(bit 0) 与 bStartPenetrating(bit 1) 共用字节 0x005D，UE4SS 输出 Lua 表时未按 field_mask 掩码，
-- 导致正常命中地面时 hit.bStartPenetrating 恒为 true；此处仅依据非位域数值字段 PenetrationDepth / Time / Distance 判定。
function BagRecovery.isHitStartPenetrating(hit)
    if not hit then return false end
    local penDepth = nil
    local hitTime = nil
    local hitDist = nil
    pcall(function()
        if type(hit.PenetrationDepth) == "number" then penDepth = hit.PenetrationDepth end
        if type(hit.Time) == "number" then hitTime = hit.Time end
        if type(hit.Distance) == "number" then hitDist = hit.Distance end
    end)
    if penDepth ~= nil and penDepth > 0.001 then
        return true
    end
    if hitTime ~= nil and hitDist ~= nil then
        return hitTime <= 0.0001 and hitDist <= 0.001
    end
    if hitTime ~= nil then
        return hitTime <= 0.0001
    end
    if hitDist ~= nil then
        return hitDist <= 0.001
    end
    return false
end

--- 读取背包当前世界空间 Up 单位向量（优先原生 GetActorUpVector，读不到时按 UE4 左手 Z-Up FRotator 约定推算）。
function BagRecovery.resolveActorUpVector(bag, origRot)
    local upVec = nil
    pcall(function()
        if safeValid(bag) then
            upVec = BagRecovery.readVector3(bag:GetActorUpVector())
        end
    end)
    if upVec then
        local len = math.sqrt(upVec.X * upVec.X + upVec.Y * upVec.Y + upVec.Z * upVec.Z)
        if len > 0.5 then
            return { X = upVec.X / len, Y = upVec.Y / len, Z = upVec.Z / len }
        end
    end
    local rot = origRot or { Pitch = 0, Yaw = 0, Roll = 0 }
    local p = math.rad(tonumber(rot.Pitch) or 0)
    local y = math.rad(tonumber(rot.Yaw) or 0)
    local r = math.rad(tonumber(rot.Roll) or 0)
    local sp, cp = math.sin(p), math.cos(p)
    local sy, cy = math.sin(y), math.cos(y)
    local sr, cr = math.sin(r), math.cos(r)
    return {
        X = -cr * sp * cy - sr * sy,
        Y = -cr * sp * sy + sr * cy,
        Z = cr * cp,
    }
end

--- 动态计算掉落背包的安全离地净空（同时给出原姿态净空与扶正姿态净空，见 ADR-0002）。
-- 传送优先保留背包原旋转 origRot，使落位姿态与当前 GetActorBounds(true) 测得的底部净空严格一致；
-- 若原旋转在狭窄位置被 K2_TeleportTo 拒绝，再按沿局部 Up 轴反投影计算的扶正净空回退尝试摆正落位。
-- @return currentPoseClearanceZ, uprightClearanceZ, boundsMaxClearanceZ
function BagRecovery.resolveBagClearanceZ(bag, origPos, origRot)
    local fallback = BagRecovery.BAG_REST_Z_OFFSET_UE
    if not (safeValid(bag) and origPos) then return fallback, fallback, fallback end
    local origin = {}
    local extent = {}
    local okBounds = pcall(function()
        bag:GetActorBounds(true, origin, extent, false)
    end)
    if not okBounds then return fallback, fallback, fallback end
    local oVec = BagRecovery.readVector3(origin)
    local eVec = BagRecovery.readVector3(extent)
    if not (oVec and eVec) then return fallback, fallback, fallback end
    local maxExtent = math.max(eVec.X, eVec.Y, eVec.Z)
    if maxExtent <= 0.5 then return fallback, fallback, fallback end

    local function clampClearance(pivotAboveBottom)
        if pivotAboveBottom < -5.0 or pivotAboveBottom > 200.0 then
            return fallback
        end
        local needed = pivotAboveBottom + BagRecovery.BAG_CLEARANCE_PAD_UE
        return math.max(fallback, math.min(BagRecovery.MAX_BAG_CLEARANCE_Z_UE, needed))
    end

    local dx = oVec.X - origPos.X
    local dy = oVec.Y - origPos.Y
    local dz = oVec.Z - origPos.Z

    -- 1. 与当前原旋转 origRot 严格匹配的世界底部净空（优先使用）
    local currentPoseClear = clampClearance(eVec.Z - dz)

    -- 2. 沿当前世界 Up 轴反投影，求摆正为 {0,0,0} 时的目标姿态净空（对任意 3D 旋转恒 >= hZ，0°/90°/180°/270° 严格精确）
    local up = BagRecovery.resolveActorUpVector(bag, origRot)
    local localCenterZ = up.X * dx + up.Y * dy + up.Z * dz
    local projExtentZ = math.abs(up.X) * eVec.X + math.abs(up.Y) * eVec.Y + math.abs(up.Z) * eVec.Z
    local uprightClear = clampClearance(projExtentZ - localCenterZ)

    -- 3. 轴无关保守上限净空（兼容子组件相对根节点旋转或缺失旋转信息时的回退）
    local maxOffset = math.max(math.abs(dx), math.abs(dy), math.abs(dz))
    local boundsMaxClear = math.max(uprightClear, clampClearance(maxExtent + maxOffset))

    return currentPoseClear, uprightClear, boundsMaxClear
end

--- 为单个已通过墙体/地面校验的候选落点生成姿态一致的分层传送尝试序列：
-- 1) 优先保留 origRot 搭配 currentPoseClear，确保净空与落位姿态严格一致；
-- 2) 仅当 K2_TeleportTo 拒放时，再尝试以扶正姿态 {0,0,0} 搭配目标姿态净空 uprightClear / boundsMaxClear 回退；
-- 全程禁用 bSweep=false 硬放，并保留完整碰撞检查、读回复核与失败回滚。
function BagRecovery.buildAttemptPlan(currentPoseClear, uprightClear, boundsMaxClear, origRot)
    local rotKeep = origRot or { Pitch = 0, Yaw = 0, Roll = 0 }
    local uprightRot = { Pitch = 0, Yaw = 0, Roll = 0 }
    local attempts = {}
    local function addAttempt(liftZ, rot, tag)
        local z = math.max(BagRecovery.BAG_REST_Z_OFFSET_UE, math.min(BagRecovery.MAX_BAG_CLEARANCE_Z_UE, liftZ))
        for _, prev in ipairs(attempts) do
            if prev.tag == tag and math.abs(prev.clearanceZ - z) < 2.0 then return end
        end
        table.insert(attempts, { clearanceZ = z, rot = rot, tag = tag })
    end

    local tilted = math.abs(tonumber(rotKeep.Pitch) or 0) > 2.0 or math.abs(tonumber(rotKeep.Roll) or 0) > 2.0
    addAttempt(currentPoseClear, rotKeep, tilted and "orig" or "upright")

    if tilted then
        addAttempt(uprightClear, uprightRot, "upright")
    end
    if boundsMaxClear and boundsMaxClear > uprightClear + 2.0 then
        addAttempt(boundsMaxClear, uprightRot, "upright")
    end
    if not tilted and boundsMaxClear and boundsMaxClear > currentPoseClear + 2.0 then
        addAttempt(boundsMaxClear, uprightRot, "upright")
    end
    return attempts
end

--- 执行 UE4 Visibility 通道单射线检测；返回 (wasHit, hitOut, traceExecuted)。
function BagRecovery.lineTraceSingle(worldCtx, startPos, endPos, actorsToIgnore)
    local ksl = BagRecovery.getKismetSystemLib()
    if not (ksl and safeValid(worldCtx)) then return false, nil, false end
    local hitOut = {}
    local ok, wasHit = pcall(function()
        return ksl:LineTraceSingle(
            worldCtx,
            startPos,
            endPos,
            0, -- ETraceTypeQuery::TraceTypeQuery1 (Visibility)
            false,
            actorsToIgnore or {},
            0, -- EDrawDebugTrace::None
            hitOut,
            true,
            BagRecovery.TRACE_ZERO_COLOR,
            BagRecovery.TRACE_ZERO_COLOR,
            0.0
        )
    end)
    if not ok then return false, nil, false end
    return (wasHit == true), hitOut, true
end

--- 校验目标玩家是否切实站在实体地面上，并提取真实脚底高度与朝向基向量。
-- 仅当 CharacterMovement 确认处于着地行走态时才采用有效 CurrentFloor；
-- 读不到 CurrentFloor 时使用真实 CapsuleComponent 半高配合向下地面探测，绝不用固定数值猜测脚底。
function BagRecovery.resolveGroundedPlayerPose(pawn)
    if not safeValid(pawn) then return nil end

    local pLoc = nil
    pcall(function() pLoc = BagRecovery.readVector3(pawn:K2_GetActorLocation()) end)
    if not pLoc then return nil end

    local capsuleHalfH = nil
    pcall(function()
        local cap = pawn.CapsuleComponent
        if safeValid(cap) then
            local h = cap:GetScaledCapsuleHalfHeight()
            if type(h) == "number" and h > 1.0 then capsuleHalfH = h end
        end
    end)

    local cm = nil
    pcall(function() cm = pawn.CharacterMovement end)

    local confirmedWalking = false
    if safeValid(cm) then
        local airborneOrWater = false
        pcall(function()
            if cm.IsFalling and cm:IsFalling() == true then airborneOrWater = true end
            if cm.IsSwimming and cm:IsSwimming() == true then airborneOrWater = true end
            if cm.IsFlying and cm:IsFlying() == true then airborneOrWater = true end
        end)
        if airborneOrWater then return nil end

        local okGround, onGround = pcall(function()
            if cm.IsMovingOnGround then return cm:IsMovingOnGround() end
            return nil
        end)
        if okGround and onGround == false then return nil end
        if okGround and onGround == true then confirmedWalking = true end

        if not confirmedWalking then
            local okMode, mode = pcall(function() return cm.MovementMode end)
            if okMode and type(mode) == "number" then
                if mode ~= 1 and mode ~= 2 then return nil end -- 仅允许 MOVE_Walking(1) / MOVE_NavWalking(2)
                confirmedWalking = true
            end
        end
    end

    local feetZ = nil
    if confirmedWalking and safeValid(cm) then
        pcall(function()
            local floor = cm.CurrentFloor
            if not floor then return end
            if not (BagRecovery.isBitTrue(floor.bBlockingHit) and BagRecovery.isBitTrue(floor.bWalkableFloor)) then return end
            local pt = BagRecovery.extractHitPoint(floor.HitResult)
            if not pt then return end
            local maxCenterToFeet = capsuleHalfH and (capsuleHalfH + 60.0) or 250.0
            if pt.Z <= pLoc.Z and (pLoc.Z - pt.Z) <= maxCenterToFeet then
                feetZ = pt.Z
            end
        end)
    end

    if not feetZ and capsuleHalfH then
        local probeEnd = { X = pLoc.X, Y = pLoc.Y, Z = pLoc.Z - capsuleHalfH - 40.0 }
        local hitGnd, gndHit, okTrace = BagRecovery.lineTraceSingle(pawn, pLoc, probeEnd, { pawn })
        if okTrace and hitGnd and (not BagRecovery.isHitStartPenetrating(gndHit)) then
            local pt = BagRecovery.extractHitPoint(gndHit)
            if pt and pt.Z <= pLoc.Z - capsuleHalfH * 0.4 then
                feetZ = pt.Z
            end
        end
    end
    if not feetZ then return nil end

    local fwdX, fwdY = 1.0, 0.0
    local rightX, rightY = 0.0, 1.0
    pcall(function()
        local f = pawn:GetActorForwardVector()
        if f then
            local len2d = math.sqrt((f.X or 0) * (f.X or 0) + (f.Y or 0) * (f.Y or 0))
            if len2d > 0.001 then
                fwdX = f.X / len2d
                fwdY = f.Y / len2d
                rightX = -fwdY
                rightY = fwdX
            end
        end
    end)

    local waistZ = (pLoc.Z > feetZ + 15.0) and pLoc.Z or (feetZ + 45.0)
    return {
        X = pLoc.X,
        Y = pLoc.Y,
        Z = pLoc.Z,
        feetZ = feetZ,
        waistZ = waistZ,
        fwdX = fwdX,
        fwdY = fwdY,
        rightX = rightX,
        rightY = rightY,
    }
end

--- 按「正前方 → 较近或侧前方 → 脚边（多槽错开）」顺序生成去重候选落点表。
function BagRecovery.buildCandidateSpots(pose, idx, totalForPlayer)
    local primaryFwd = 95.0
    local primarySide = 0.0
    if totalForPlayer > 1 then
        local row = math.floor((idx - 1) / 5)
        local col = (idx - 1) % 5
        local rowCount = math.min(5, totalForPlayer - row * 5)
        local centered = col - (rowCount - 1) * 0.5
        primaryFwd = 95.0 + row * 55.0
        primarySide = centered * 55.0
    end

    local rawOffsets = {
        { primaryFwd, primarySide }, -- 1. 计划正前方（单包 95 UE / 多包扇形）
        { 65.0, 0.0 },               -- 2. 较近或侧前方
        { 85.0, 50.0 },
        { 85.0, -50.0 },
        { 55.0, 55.0 },
        { 55.0, -55.0 },
        { 95.0, 95.0 },
        { 95.0, -95.0 },
        { 45.0, 95.0 },
        { 45.0, -95.0 },
        { 35.0, 0.0 },               -- 3. 脚边多槽（配合 occupiedSpots 避免多包回退到同一点）
        { 0.0, 0.0 },
        { 0.0, 50.0 },
        { 0.0, -50.0 },
        { 35.0, 45.0 },
        { 35.0, -45.0 },
        { -45.0, 45.0 },
        { -45.0, -45.0 },
        { -50.0, 0.0 },
        { 0.0, 95.0 },
        { 0.0, -95.0 },
    }

    local spots = {}
    for _, pair in ipairs(rawOffsets) do
        local cx = pose.X + pose.fwdX * pair[1] + pose.rightX * pair[2]
        local cy = pose.Y + pose.fwdY * pair[1] + pose.rightY * pair[2]
        local dup = false
        for _, prev in ipairs(spots) do
            if math.abs(prev.X - cx) < 1.0 and math.abs(prev.Y - cy) < 1.0 then
                dup = true
                break
            end
        end
        if not dup then
            table.insert(spots, { X = cx, Y = cy })
        end
    end
    return spots
end

--- 探测单个水平候选点是否不隔墙且下方 MAX_GROUND_DROP_UE 落差内存在实体地面。
function BagRecovery.probeLandingSpot(worldCtx, pose, candX, candY, ignoreActors, clearanceZ)
    local cand2d = { X = candX, Y = candY }
    local candDist = BagRecovery.distXY(pose, cand2d)
    if candDist > BagRecovery.MAX_PICKUP_REACH_XY_UE then return nil, "out_of_reach" end
    if candDist > 8.0 then
        local startW = { X = pose.X, Y = pose.Y, Z = pose.waistZ }
        local endW = { X = candX, Y = candY, Z = pose.waistZ }
        local hitWall, _, okWall = BagRecovery.lineTraceSingle(worldCtx, startW, endW, ignoreActors)
        if not okWall then return nil, "trace_err" end
        if hitWall then return nil, "wall" end
    end

    local gndStart = { X = candX, Y = candY, Z = pose.waistZ }
    local gndEnd = { X = candX, Y = candY, Z = pose.feetZ - BagRecovery.MAX_GROUND_DROP_UE }
    local hitGnd, gndHit, okGnd = BagRecovery.lineTraceSingle(worldCtx, gndStart, gndEnd, ignoreActors)
    if not okGnd then return nil, "trace_err" end
    if not hitGnd then return nil, "no_ground" end
    if BagRecovery.isHitStartPenetrating(gndHit) then return nil, "penetrating" end

    local pt = BagRecovery.extractHitPoint(gndHit)
    if not pt then return nil, "no_ground" end
    if pt.Z > pose.feetZ + BagRecovery.MAX_GROUND_STEP_UP_UE or pt.Z < pose.feetZ - BagRecovery.MAX_GROUND_DROP_UE then
        return nil, "height_oob"
    end
    local liftZ = clearanceZ or BagRecovery.BAG_REST_Z_OFFSET_UE
    return { X = candX, Y = candY, Z = pt.Z + liftZ, groundZ = pt.Z, clearanceZ = liftZ }, nil
end

--- 复核背包实际读回坐标：确认紧贴候选点、同层就地可拾取、不隔墙、下方有地面且不与已落位背包重叠。
function BagRecovery.verifyActualLanding(worldCtx, pose, candPos, actualPos, occupiedSpots, ignoreActors)
    if not actualPos then return false, "nil_pos" end
    local liftZ = candPos.clearanceZ or BagRecovery.BAG_REST_Z_OFFSET_UE
    if BagRecovery.distXY(actualPos, candPos) > BagRecovery.MAX_TELEPORT_DRIFT_XY_UE then return false, "drift_xy" end
    if math.abs(actualPos.Z - candPos.Z) > BagRecovery.MAX_TELEPORT_DRIFT_Z_UE then return false, "drift_z" end

    if BagRecovery.distXY(actualPos, pose) > BagRecovery.MAX_PICKUP_REACH_XY_UE then return false, "reach_xy" end
    local maxFloorDeltaZ = math.max(BagRecovery.MAX_PICKUP_FLOOR_DELTA_Z_UE, liftZ + BagRecovery.MAX_GROUND_STEP_UP_UE)
    if math.abs(actualPos.Z - pose.feetZ) > maxFloorDeltaZ then return false, "floor_delta_z" end
    if BagRecovery.isTooCloseToOccupied(actualPos.X, actualPos.Y, occupiedSpots, 35.0) then return false, "occupied" end

    if BagRecovery.distXY(actualPos, pose) > 8.0 then
        local losStart = { X = pose.X, Y = pose.Y, Z = pose.waistZ }
        local losEnd = { X = actualPos.X, Y = actualPos.Y, Z = math.max(pose.waistZ, actualPos.Z + 10.0) }
        local hitWall, _, okWall = BagRecovery.lineTraceSingle(worldCtx, losStart, losEnd, ignoreActors)
        if (not okWall) or hitWall then return false, "verify_wall" end
    end

    local gndStart = { X = actualPos.X, Y = actualPos.Y, Z = actualPos.Z + 25.0 }
    local gndEnd = { X = actualPos.X, Y = actualPos.Y, Z = pose.feetZ - BagRecovery.MAX_GROUND_DROP_UE }
    local hitGnd, gndHit, okGnd = BagRecovery.lineTraceSingle(worldCtx, gndStart, gndEnd, ignoreActors)
    if not okGnd then return false, "verify_trace_err" end
    if not hitGnd then return false, "verify_no_ground" end
    if BagRecovery.isHitStartPenetrating(gndHit) then return false, "verify_penetrating" end

    local pt = BagRecovery.extractHitPoint(gndHit)
    if not pt then return false, "verify_no_ground" end
    if pt.Z > pose.feetZ + BagRecovery.MAX_GROUND_STEP_UP_UE or pt.Z < pose.feetZ - BagRecovery.MAX_GROUND_DROP_UE then
        return false, "verify_height_oob"
    end
    local maxHoverZ = math.max(55.0, liftZ + 30.0)
    if actualPos.Z < pt.Z - 15.0 or actualPos.Z > pt.Z + maxHoverZ then return false, "verify_hover" end
    return true, nil
end

--- 将指定掉落背包安全瞬移到已通过墙体/地面校验的候选落点，并进行移动后读回复核与失败回滚确认。
-- 彻底禁用 bSweep=false 无碰撞硬放；仅使用 K2_TeleportTo，引擎返回 true 且读回坐标通过全部检查才计为成功。
-- 若所有候选点均未通过但背包已经移动，则尝试回滚原位并读回确认；无法确认原位时返回 "failed_unconfirmed"。
-- 严禁调用 ALootBag:ResyncReplicationTransform()：该客户端回拉方法内部直调 PostNetReceiveLocationAndRotation，
-- 会用旧的 ReplicatedMovement.Location（未同步/刚唤醒 LOD 往往为 (0,0,0) 越界）覆写新坐标并触发送回开局手提箱。
function BagRecovery.teleportLootBagSafely(worldCtx, pawn, bag, pose, candidates, occupiedSpots)
    local diag = {
        occupied = 0, out_of_reach = 0, wall = 0, no_ground = 0, penetrating = 0,
        height_oob = 0, trace_err = 0, teleport_false = 0, verify_fail = 0, lastVerifyReason = "",
    }
    if not safeValid(bag) then return "failed_stayed", diag end

    local origPos = nil
    pcall(function() origPos = BagRecovery.readVector3(bag:K2_GetActorLocation()) end)
    if not origPos then return "failed_stayed", diag end

    local origRot = { Pitch = 0, Yaw = 0, Roll = 0 }
    pcall(function()
        if bag.K2_GetActorRotation then
            local r = bag:K2_GetActorRotation()
            if r and type(r.Pitch) == "number" and type(r.Yaw) == "number" and type(r.Roll) == "number" then
                origRot = { Pitch = r.Pitch, Yaw = r.Yaw, Roll = r.Roll }
            end
        end
    end)

    local clearanceZ, uprightClearanceZ, boundsMaxClearanceZ = BagRecovery.resolveBagClearanceZ(bag, origPos, origRot)
    diag.clearanceZ = clearanceZ
    local attemptPlan = BagRecovery.buildAttemptPlan(clearanceZ, uprightClearanceZ, boundsMaxClearanceZ, origRot)
    local clearedVel = false
    local ignoreActors = { pawn, bag }
    for _, cand in ipairs(candidates) do
        local isOcc = BagRecovery.isTooCloseToOccupied(cand.X, cand.Y, occupiedSpots, BagRecovery.MIN_BAG_SEPARATION_XY_UE)
        if isOcc then
            diag.occupied = diag.occupied + 1
        end
        if not isOcc then
            local probed, probeFail = BagRecovery.probeLandingSpot(worldCtx, pose, cand.X, cand.Y, ignoreActors, clearanceZ)
            if not probed and probeFail and diag[probeFail] ~= nil then
                diag[probeFail] = diag[probeFail] + 1
            end
            if probed then
                if not clearedVel then
                    clearedVel = true
                    -- 清除可能存在的下落/翻滚物理速度，防止悬崖或水下找回的背包落地后弹飞
                    pcall(function()
                        local root = bag.RootComponent
                        if safeValid(root) then
                            pcall(function() root:SetPhysicsLinearVelocity({ X = 0, Y = 0, Z = 0 }, false, FName("None")) end)
                            pcall(function() root:SetPhysicsAngularVelocityInDegrees({ X = 0, Y = 0, Z = 0 }, false, FName("None")) end)
                        end
                    end)
                end

                local candRejectedByTeleport = true
                for _, attempt in ipairs(attemptPlan) do
                    local attemptProbed = {
                        X = probed.X,
                        Y = probed.Y,
                        Z = probed.groundZ + attempt.clearanceZ,
                        groundZ = probed.groundZ,
                        clearanceZ = attempt.clearanceZ,
                    }
                    local dest = { X = attemptProbed.X, Y = attemptProbed.Y, Z = attemptProbed.Z }
                    local okMove, resMove = pcall(function()
                        return bag:K2_TeleportTo(dest, attempt.rot)
                    end)
                    if okMove and resMove == true then
                        candRejectedByTeleport = false
                        local actualPos = nil
                        pcall(function() actualPos = BagRecovery.readVector3(bag:K2_GetActorLocation()) end)
                        local okVerify, verifyReason = BagRecovery.verifyActualLanding(worldCtx, pose, attemptProbed, actualPos, occupiedSpots, ignoreActors)
                        if okVerify then
                            -- 使用 UE4 标准服务端网络复制刷新，将权威新坐标推送到全队客机
                            pcall(function() bag:FlushNetDormancy() end)
                            pcall(function() bag:ForceNetUpdate() end)
                            table.insert(occupiedSpots, actualPos)
                            return "ok", diag
                        end
                        diag.verify_fail = diag.verify_fail + 1
                        if verifyReason then
                            diag.lastVerifyReason = verifyReason
                        end
                        break
                    end
                end
                if candRejectedByTeleport then
                    diag.teleport_false = diag.teleport_false + 1
                end
            end
        end
    end

    -- 全部候选点均未通过：检查背包是否仍停留在原位；若已位移则尝试迁回原位并读回确认
    local curPos = nil
    pcall(function() curPos = BagRecovery.readVector3(bag:K2_GetActorLocation()) end)
    if curPos and BagRecovery.dist3D(curPos, origPos) <= BagRecovery.UNMOVED_EPS_UE then
        return "failed_stayed", diag
    end

    pcall(function() bag:K2_TeleportTo(origPos, origRot) end)
    pcall(function() bag:FlushNetDormancy() end)
    pcall(function() bag:ForceNetUpdate() end)

    local restoredPos = nil
    pcall(function() restoredPos = BagRecovery.readVector3(bag:K2_GetActorLocation()) end)
    if restoredPos and BagRecovery.dist3D(restoredPos, origPos) <= BagRecovery.ROLLBACK_CONFIRM_EPS_UE then
        return "failed_restored", diag
    end
    return "failed_unconfirmed", diag
end

--- 按实际送达、留在原位与未能确认回滚原位的计数，生成清晰无歧义的中文状态栏提示。
function BagRecovery.formatStatusMessage(recoverAllParty, matchedBagCount, totalRecovered, offlineRecoveredToHostCount,
                                         failedStayedCount, failedUnconfirmedCount, notGroundedBagCount,
                                         skippedEmpty, otherPlayerBagCount)
    if matchedBagCount == 0 then
        if recoverAllParty and skippedEmpty > 0 then
            return string.format("未发现非空玩家掉落背包（已自动跳过 %d 个空背包）", skippedEmpty)
        end
        if recoverAllParty then
            return "当前世界未检测到任何可找回的玩家掉落背包"
        end
        if otherPlayerBagCount > 0 then
            return string.format("未检测到属于你的掉落背包（另有 %d 个队友背包，可点“找回全队背包”）", otherPlayerBagCount)
        end
        if skippedEmpty > 0 then
            return string.format("未发现属于你的非空掉落背包（已自动跳过 %d 个空背包）", skippedEmpty)
        end
        return "当前未检测到属于你的掉落背包"
    end

    local totalFailed = failedStayedCount + failedUnconfirmedCount
    if totalRecovered == 0 then
        if failedUnconfirmedCount > 0 and failedStayedCount > 0 then
            return string.format("未能安全找回 %d 个掉落背包（%d 个已留在原位，另有 %d 个移动后复核未通过且未能确认回到原位）",
                matchedBagCount, failedStayedCount, failedUnconfirmedCount)
        end
        if failedUnconfirmedCount > 0 then
            return string.format("未能安全找回 %d 个掉落背包（移动后复核未通过且未能确认回到原位，请检查原位置或移步开阔平地后重试）",
                failedUnconfirmedCount)
        end
        if notGroundedBagCount == matchedBagCount then
            return string.format("未能将 %d 个掉落背包安全落到地面（目标玩家当前未站稳实体地面，请站到平地后重试）", matchedBagCount)
        end
        return string.format("未能将 %d 个掉落背包安全落到地面（落点受阻或下方无实体地面，请移步开阔平地后重试）", matchedBagCount)
    end

    local offlinePart = (recoverAllParty and offlineRecoveredToHostCount > 0)
        and string.format("（其中 %d 个离线玩家背包已送至房主脚边）", offlineRecoveredToHostCount)
        or ""

    if totalFailed > 0 then
        local prefix = recoverAllParty and "全队 " or ""
        if failedUnconfirmedCount > 0 then
            return string.format("已找回%s%d 个掉落背包%s，另有 %d 个未能安全落位（其中 %d 个移动后复核未通过且未能确认回到原位）",
                prefix, totalRecovered, offlinePart, totalFailed, failedUnconfirmedCount)
        end
        return string.format("已找回%s%d 个掉落背包%s，另有 %d 个因落点受阻或未站稳地面未能移动（请移步开阔平地后重试）",
            prefix, totalRecovered, offlinePart, totalFailed)
    end

    if recoverAllParty and offlineRecoveredToHostCount > 0 then
        return string.format("已找回全队 %d 个掉落背包（其中 %d 个离线玩家背包已送至房主脚边）！",
            totalRecovered, offlineRecoveredToHostCount)
    end
    if recoverAllParty then
        return string.format("已将全队 %d 个掉落背包各自安全落到对应玩家身边地面！", totalRecovered)
    end
    return string.format("已将你的 %d 个掉落背包安全落到身边地面，按 E 即可拾取！", totalRecovered)
end

--- 一键找回玩家死亡掉落的非空背包（见 ADR-0002）。
-- 仅在房主权威端执行；采用“零唤醒前置过滤”机制：
--   1. 先从 HUDMarkerManagerComponent 收集游戏原生登记的 DroppedBackpack(7) 标记与对应 Actor/LOD；
--   2. 扫描已加载的 ALootBag（无需唤醒）；
--   3. 对未加载的 ULootBagLODActor，在调用 ConvertToFullActorBlocking() 前必须通过四重只读前置校验：
--      类型白名单(BP_Backpack/HUD标记) + 宝箱/建筑袋黑名单 + UProxyLootBagActor 归属校验 + ProxyInventory 非空校验，
--      彻底杜绝误唤醒未加载实验室子关卡中的 Ominent 宝箱引发引擎空指针闪退。
-- @param recoverAllParty false=仅找回房主/单人自己的掉落背包；true=找回全队所有玩家背包（在线送至本人脚边，离线归房主）
local function recoverDroppedBackpacks(recoverAllParty)
    local okGs, gs = pcall(FindFirstOf, "SurvivalGameState")
    local pc = UEHelpers.GetPlayerController()
    local hostPawn = safeValid(pc) and pc.Pawn or nil

    if not (okGs and safeValid(gs) and safeValid(hostPawn)) then
        lastStatusMessage = "当前尚未进入存档，无法找回掉落背包"
        logInfo(lastStatusMessage)
        return
    end

    local isHost = true
    pcall(function() isHost = gs:HasAuthority() end)
    if not isHost then
        lastStatusMessage = "仅房主可执行一键找回背包（请由房主点击找回全队背包）"
        logInfo(lastStatusMessage)
        return
    end

    -- 1. 收集房主及全部在线队友的角色与身份映射（GUID 与玩家名双索引）
    local hostGuidKey, hostNameLow = extractPlayerIdentity(hostPawn)
    local backpackClass = nil
    pcall(function() backpackClass = hostPawn.Backpack end)

    local guidToPawn = {}
    local nameToPawn = {}
    local onlinePawnsByAddr = {}
    local onlineCount = 0

    local function registerOnlinePawn(p)
        if not safeValid(p) then return end
        local addr = p:GetAddress()
        if onlinePawnsByAddr[addr] then return end
        onlinePawnsByAddr[addr] = p
        onlineCount = onlineCount + 1
        local gk, nl = extractPlayerIdentity(p)
        if gk ~= "" then guidToPawn[gk] = p end
        if nl ~= "" then nameToPawn[nl] = p end
    end

    registerOnlinePawn(hostPawn)
    pcall(function()
        if safeValid(gs.PartyComponent) and gs.PartyComponent.PartyMembers then
            local members = gs.PartyComponent.PartyMembers
            for i = 1, #members do
                registerOnlinePawn(members[i])
            end
        end
    end)
    pcall(function()
        local allChars = FindAllOf("SurvivalPlayerCharacter")
        if allChars then
            for _, ch in ipairs(allChars) do
                registerOnlinePawn(ch)
            end
        end
    end)

    -- 2. 收集游戏原生 HUDMarkerManagerComponent 中已确认的 DroppedBackpack(7) 标记（零唤醒）
    local bagsByAddr = {}
    local candidateBags = {}
    local markerConfirmedLod = {}   -- key=LODActor 地址 -> true
    local markerLodOwnerGuid = {}   -- key=LODActor 地址 -> RestrictedToPlayer GUID 字符串键
    local skippedEmpty = 0
    local otherPlayerBagCount = 0
    local wokeLodCount = 0

    local function pushCandidateBag(bag)
        if not safeValid(bag) then return end
        local fullName = ""
        pcall(function() fullName = bag:GetFullName() end)
        if fullName:find("Default__") then return end
        local destroying = false
        pcall(function() destroying = (bag:IsActorBeingDestroyed() == true) end)
        if destroying then return end

        local addr = bag:GetAddress()
        if not bagsByAddr[addr] then
            bagsByAddr[addr] = true
            table.insert(candidateBags, bag)
        end
    end

    local function collectDroppedBackpackMarkers(markerArr)
        if not markerArr then return end
        local n = 0
        pcall(function() n = #markerArr end)
        for i = 1, n do
            pcall(function()
                local md = markerArr[i]
                if not safeValid(md) then return end
                local mType = -1
                pcall(function() mType = md:GetMarkerType() end)
                if mType == -1 then
                    pcall(function() mType = md.MarkerType or -1 end)
                end
                if mType ~= 7 then return end -- EHUDMarkerType::DroppedBackpack == 7

                local ownerGk = ""
                pcall(function() ownerGk = guidToKey(md:GetRestrictedToPlayer()) end)
                if ownerGk == "" then
                    pcall(function() ownerGk = guidToKey(md.RestrictedToPlayer) end)
                end

                local refAct = nil
                pcall(function() refAct = md:GetReferencedActor() end)
                if safeValid(refAct) then
                    pushCandidateBag(refAct)
                end

                local refLod = nil
                pcall(function() refLod = md:GetReferencedLODActor() end)
                if safeValid(refLod) then
                    local lAddr = refLod:GetAddress()
                    markerConfirmedLod[lAddr] = true
                    if ownerGk ~= "" then
                        markerLodOwnerGuid[lAddr] = ownerGk
                    end
                end
            end)
        end
    end

    pcall(function()
        local hm = nil
        pcall(function() hm = gs.HUDMarkerManagerComponent end)
        if not safeValid(hm) then
            pcall(function() hm = FindFirstOf("HUDMarkerManagerComponent") end)
        end
        if safeValid(hm) then
            pcall(function()
                if hm.RegisteredActorMarkerData then
                    collectDroppedBackpackMarkers(hm.RegisteredActorMarkerData.MarkerArray)
                end
            end)
            pcall(function()
                if hm.RegisteredLODActorMarkerData then
                    collectDroppedBackpackMarkers(hm.RegisteredLODActorMarkerData.MarkerArray)
                end
            end)
            pcall(function()
                collectDroppedBackpackMarkers(hm.ReplicatedMarkerList)
            end)
        end
    end)

    -- 3. 先收集所有已加载的 ALootBag（纯只读，无任何 LOD 唤醒风险）
    pcall(function()
        local loadedBags = FindAllOf("LootBag")
        if loadedBags then
            for _, bag in ipairs(loadedBags) do
                pushCandidateBag(bag)
            end
        end
    end)

    -- 4. 仅对严格通过“玩家掉落背包 + 归属匹配 + 非空”前置校验的远距未加载 LOD 执行按需唤醒（上限 16 个）
    local MAX_WAKE_PER_CLICK = 16
    local lodsToWake = {}
    local seenLodAddr = {}

    local function considerLootBagLod(lod)
        if not safeValid(lod) then return end
        local lAddr = lod:GetAddress()
        if seenLodAddr[lAddr] then return end
        seenLodAddr[lAddr] = true

        local fullActor = nil
        pcall(function() fullActor = lod.FullActor end)
        if safeValid(fullActor) then
            pushCandidateBag(fullActor)
            return
        end

        local confirmedByMarker = (markerConfirmedLod[lAddr] == true)
        local clsShort = getLodActorClassShort(lod)
        local lowCls = clsShort:lower()

        -- 黑名单硬拦截：绝不唤醒任何 Ominent 宝箱、补给箱、储物箱或建筑战利品袋
        if lowCls:find("chest") or lowCls:find("ominent") or lowCls:find("treasure")
            or lowCls:find("storage") or lowCls:find("building") or lowCls:find("supply") then
            return
        end

        -- 白名单校验：必须匹配玩家背包蓝图类型、类名含 backpack，或经 HUD DroppedBackpack 标记确认
        local isBackpackType = confirmedByMarker or (lowCls:find("backpack") ~= nil)
        if (not isBackpackType) and safeValid(backpackClass) then
            pcall(function()
                if lod:IsFullActorType(backpackClass) == true then
                    isBackpackType = true
                end
            end)
        end
        if not isBackpackType then
            return
        end

        -- 读取 UProxyLootBagActor 归属信息（无需唤醒 FullActor），并在 ProxyActor 为空时兜底调用 lod:GetOwnerPlayerGuid()
        local proxyGuidKey = markerLodOwnerGuid[lAddr] or ""
        local proxyOwnerNameLow = ""
        pcall(function()
            local proxy = lod.ProxyActor
            if safeValid(proxy) then
                if proxyGuidKey == "" then
                    proxyGuidKey = guidToKey(proxy.OwnerPlayerGuid)
                end
                local pn = ueStringToLua(proxy.OwnerName)
                if pn ~= "" then proxyOwnerNameLow = pn:lower() end
            end
        end)
        if proxyGuidKey == "" then
            pcall(function()
                if lod.GetOwnerPlayerGuid then
                    proxyGuidKey = guidToKey(lod:GetOwnerPlayerGuid())
                end
            end)
        end

        -- 无主且无 DroppedBackpack 标记的容器属于场景预摆物体，禁止唤醒
        if (not confirmedByMarker) and proxyGuidKey == "" and proxyOwnerNameLow == "" then
            return
        end

        -- 未加载代理中已可判定为空背包时，直接跳过不唤醒
        if isUnloadedLodInventoryEmpty(lod) then
            skippedEmpty = skippedEmpty + 1
            return
        end

        -- 仅找回自己的背包时，先在未加载层排除明确属于其他队友的远距背包
        if not recoverAllParty then
            local matchesHost = false
            if hostGuidKey ~= "" and proxyGuidKey ~= "" then
                matchesHost = (proxyGuidKey == hostGuidKey)
            elseif hostNameLow ~= "" and proxyOwnerNameLow ~= "" then
                matchesHost = (proxyOwnerNameLow == hostNameLow)
            elseif onlineCount <= 1 and confirmedByMarker then
                matchesHost = true
            end
            if not matchesHost then
                otherPlayerBagCount = otherPlayerBagCount + 1
                return
            end
        end

        if #lodsToWake < MAX_WAKE_PER_CLICK then
            table.insert(lodsToWake, lod)
        end
    end

    pcall(function()
        local mgr = gs.LODActorManagerComponent
        if not safeValid(mgr) or not mgr.LODActors then return end
        local lods = mgr.LODActors
        for i = 1, #lods do
            local lod = lods[i]
            if safeValid(lod) then
                pcall(function()
                    local lAddr = lod:GetAddress()
                    if markerConfirmedLod[lAddr] or lod:GetClass():GetFName():ToString() == "LootBagLODActor" then
                        considerLootBagLod(lod)
                    end
                end)
            end
        end
    end)

    -- 仅在遍历 LODActors 结束后再逐一唤醒少量已确认的远距玩家背包（避免迭代期间修改数组）
    for _, lod in ipairs(lodsToWake) do
        pcall(function()
            lod:ConvertToFullActorBlocking()
            local fullActor = nil
            pcall(function() fullActor = lod.FullActor end)
            if not safeValid(fullActor) then
                pcall(function() fullActor = lod:K2_GetFullActor() end)
            end
            if safeValid(fullActor) then
                wokeLodCount = wokeLodCount + 1
                pushCandidateBag(fullActor)
            end
        end)
    end

    -- 5. 严格筛选玩家死亡掉落背包（ELootBagType::PlayerBackpack = 1）、跳过空包，并按目标玩家分组
    local statics = getSurvivalStatics()
    local targetGroups = {}      -- key=targetPawn 地址 -> { pawn=targetPawn, bags={...} }
    local targetGroupOrder = {}
    local matchedBagCount = 0

    for _, bag in ipairs(candidateBags) do
        pcall(function()
            -- 严格排除建筑拆毁/储物箱损坏产生的战利品袋（ELootBagType::Undefined = 0）
            local bagType = bag.LootBagType
            if bagType ~= 1 then return end

            -- 跳过已空背包
            if isLootBagEmpty(bag) then
                skippedEmpty = skippedEmpty + 1
                return
            end

            local ownerGuidRaw = nil
            pcall(function() ownerGuidRaw = bag.OwnerPlayerGuid end)
            local ownerGuidKey = guidToKey(ownerGuidRaw)
            local ownerNameLow = ueStringToLua(bag.OwnerName):lower()

            -- 判定该背包是否属于当前房主本人
            local isMine = false
            if hostGuidKey ~= "" and ownerGuidKey ~= "" then
                isMine = (ownerGuidKey == hostGuidKey)
            elseif hostNameLow ~= "" and ownerNameLow ~= "" then
                isMine = (ownerNameLow == hostNameLow)
            elseif onlineCount <= 1 then
                -- 单人存档若历史旧包未写入 GUID，兜底归属当前单人玩家
                isMine = true
            end

            local targetPawn = nil
            local isOfflineToHost = false
            if not recoverAllParty then
                if not isMine then
                    otherPlayerBagCount = otherPlayerBagCount + 1
                    return
                end
                targetPawn = hostPawn
            end
            if recoverAllParty and isMine then
                targetPawn = hostPawn
            end
            if recoverAllParty and (not isMine) then
                if ownerGuidKey ~= "" and guidToPawn[ownerGuidKey] then
                    targetPawn = guidToPawn[ownerGuidKey]
                end
                if (not safeValid(targetPawn)) and statics and ownerGuidKey ~= "" and ownerGuidRaw then
                    pcall(function()
                        local found = statics:GetPlayerCharacterFromPlayerGuid(gs, ownerGuidRaw)
                        if safeValid(found) then targetPawn = found end
                    end)
                end
                if (not safeValid(targetPawn)) and ownerNameLow ~= "" and nameToPawn[ownerNameLow] then
                    targetPawn = nameToPawn[ownerNameLow]
                end
                if not safeValid(targetPawn) then
                    targetPawn = hostPawn
                    isOfflineToHost = true
                end
            end

            local tAddr = targetPawn:GetAddress()
            if not targetGroups[tAddr] then
                targetGroups[tAddr] = { pawn = targetPawn, bags = {} }
                table.insert(targetGroupOrder, tAddr)
            end
            table.insert(targetGroups[tAddr].bags, { bag = bag, isOfflineToHost = isOfflineToHost })
            matchedBagCount = matchedBagCount + 1
        end)
    end

    -- 6. 对每位目标玩家的匹配背包，确认玩家站稳地面后按候选顺序安全落位并复核实际坐标
    local totalRecovered = 0
    local offlineRecoveredToHostCount = 0
    local failedStayedCount = 0
    local failedUnconfirmedCount = 0
    local notGroundedBagCount = 0

    for _, tAddr in ipairs(targetGroupOrder) do
        local grp = targetGroups[tAddr]
        local pawn = grp.pawn
        local entries = grp.bags
        if safeValid(pawn) and #entries > 0 then
            local pose = BagRecovery.resolveGroundedPlayerPose(pawn)
            if not pose then
                failedStayedCount = failedStayedCount + #entries
                notGroundedBagCount = notGroundedBagCount + #entries
            end
            if pose then
                local occupiedSpots = {}
                local totalForPlayer = #entries
                for idx, entry in ipairs(entries) do
                    local candidates = BagRecovery.buildCandidateSpots(pose, idx, totalForPlayer)
                    local status, diag = BagRecovery.teleportLootBagSafely(pawn, pawn, entry.bag, pose, candidates, occupiedSpots)
                    if status == "ok" then
                        totalRecovered = totalRecovered + 1
                        if entry.isOfflineToHost then
                            offlineRecoveredToHostCount = offlineRecoveredToHostCount + 1
                        end
                    end
                    if status == "failed_stayed" or status == "failed_restored" then
                        failedStayedCount = failedStayedCount + 1
                    end
                    if status == "failed_unconfirmed" then
                        failedUnconfirmedCount = failedUnconfirmedCount + 1
                    end
                    if status ~= "ok" and diag then
                        logInfo(string.format(
                            "背包落位失败诊断: status=%s feetZ=%.1f waistZ=%.1f clearanceZ=%.1f wall=%d noGround=%d pen=%d heightOob=%d traceErr=%d tpFalse=%d verifyFail=%d(%s) occ=%d",
                            tostring(status), pose.feetZ, pose.waistZ, diag.clearanceZ or BagRecovery.BAG_REST_Z_OFFSET_UE,
                            diag.wall, diag.no_ground, diag.penetrating, diag.height_oob, diag.trace_err,
                            diag.teleport_false, diag.verify_fail, tostring(diag.lastVerifyReason or ""), diag.occupied
                        ))
                    end
                end
            end
        end
    end

    -- 7. 按实际送达/留在原位/未确认回滚计数生成清晰中文状态反馈（写入顶部状态栏与 UE4SS 控制台）
    lastStatusMessage = BagRecovery.formatStatusMessage(
        recoverAllParty, matchedBagCount, totalRecovered, offlineRecoveredToHostCount,
        failedStayedCount, failedUnconfirmedCount, notGroundedBagCount, skippedEmpty, otherPlayerBagCount)

    logInfo(string.format(
        "一键找回背包完成: mode=%s matched=%d recovered=%d offlineDelivered=%d failedStayed=%d failedUnconfirmed=%d notGrounded=%d wokeLod=%d skippedEmpty=%d -> %s",
        recoverAllParty and "all_party" or "self", matchedBagCount, totalRecovered, offlineRecoveredToHostCount,
        failedStayedCount, failedUnconfirmedCount, notGroundedBagCount, wokeLodCount, skippedEmpty, lastStatusMessage))
end

-- ============================================================
-- 7. 功能四：“M” 地图乳牙、高级乳牙与全游戏资源目录扫描
-- ============================================================

--- 懒加载并缓存游戏核心 DataTable（AllItemsTable / HarvestNodesTable / CharactersTable / BestiaryTable）。
local function loadDataTables()
    local gi = UEHelpers.GetGameInstance()
    if safeValid(gi) and safeValid(gi.GlobalTableData) then
        local gtd = gi.GlobalTableData
        if safeValid(gtd.AllItemsTable) then cachedAllItemsTable = gtd.AllItemsTable end
        if safeValid(gtd.HarvestNodesTable) then cachedHarvestNodesTable = gtd.HarvestNodesTable end
        if safeValid(gtd.CharactersTable) then cachedCharactersTable = gtd.CharactersTable end
        if safeValid(gtd.BestiaryTable) then cachedBestiaryTable = gtd.BestiaryTable end
    end
    if not safeValid(cachedAllItemsTable) or not safeValid(cachedBestiaryTable) then
        local ok, gtd = pcall(FindFirstOf, "GlobalTableData")
        if ok and safeValid(gtd) then
            if safeValid(gtd.AllItemsTable) then cachedAllItemsTable = gtd.AllItemsTable end
            if safeValid(gtd.HarvestNodesTable) then cachedHarvestNodesTable = gtd.HarvestNodesTable end
            if safeValid(gtd.CharactersTable) then cachedCharactersTable = gtd.CharactersTable end
            if safeValid(gtd.BestiaryTable) then cachedBestiaryTable = gtd.BestiaryTable end
        end
    end
end

--- 从 TSoftClassPtr 提取干净的蓝图短类名（如 "/Game/.../BP_Bee.BP_Bee_C" -> "Bee"）。
local function extractSoftClassShortName(softCls)
    local softStr = softClassToString(softCls)
    if softStr == "" then return "" end
    return cleanClassName(softStr)
end

--- 将蓝图/行名拆分为小写词元集合（支持下划线与驼峰拆分，如 Ant_HillWorker_Black -> {ant, hill, worker, black}）。
local function splitIdentTokens(s)
    local set = {}
    local list = {}
    if not s or s == "" then return set, list end
    local spaced = s:gsub("([a-z0-9])([A-Z])", "%1_%2"):lower()
    for tok in spaced:gmatch("[a-z0-9]+") do
        if not set[tok] then
            set[tok] = true
            table.insert(list, tok)
        end
    end
    return set, list
end

--- 剥离兜底显示名末尾的 " (ClassName)" 后缀，便于跨变体比对纯中文物种/采集点名。
local function stripClassFallbackSuffix(name)
    if not name or name == "" then return "" end
    local stripped = name:match("^(.-)%s*%([^%(%)]+%)$")
    if stripped and stripped ~= "" then
        return stripped
    end
    return name
end

--- 按生物蓝图类名从 CharactersTable 索引解析官方简体中文名（支持精确匹配、词元子集匹配与最长子串兜底）。
local function resolveCreatureZhName(actorClsShort, rowNameHint)
    local nk = normalizeKey(actorClsShort)
    if nk ~= "" and charTableByHint[nk] then
        return charTableByHint[nk]
    end
    if rowNameHint and rowNameHint ~= "" then
        local rnk = normalizeKey(rowNameHint)
        if rnk ~= "" and charTableByHint[rnk] then
            return charTableByHint[rnk]
        end
    end
    if actorClsShort and actorClsShort ~= "" and #charTableRows > 0 then
        -- 优先词元全包含匹配（如 Ant_HillWorker_Black 包含 {ant, black} -> 精准命中黑工蚁而非红工蚁）
        local clsTokSet = splitIdentTokens(actorClsShort)
        local bestTokCount = 0
        local bestNormLen = 0
        local bestZh = nil
        for _, row in ipairs(charTableRows) do
            if #row.tokens > 0 then
                local allMatch = true
                for _, tok in ipairs(row.tokens) do
                    if not clsTokSet[tok] then
                        allMatch = false
                        break
                    end
                end
                if allMatch then
                    if (#row.tokens > bestTokCount) or (#row.tokens == bestTokCount and #row.norm > bestNormLen) then
                        bestTokCount = #row.tokens
                        bestNormLen = #row.norm
                        bestZh = row.zh
                    end
                end
            end
        end
        if bestZh then
            return bestZh
        end
    end
    if nk ~= "" then
        -- 兜底选择最长连续子串匹配键
        local bestKeyLen = 0
        local bestVal = nil
        for k, v in pairs(charTableByHint) do
            if #k > bestKeyLen and (nk == k or nk:find(k, 1, true)) then
                bestKeyLen = #k
                bestVal = v
            end
        end
        if bestVal then
            return bestVal .. " (" .. actorClsShort .. ")"
        end
    end
    return actorClsShort
end

--- 统一计算某个目录/追踪词条（creature:/node:）对应的全部实时标点桶 ID（供目录计数汇总与 M 地图出点共用，保证列表计数与地图标点严格一致）。
-- @param tid        待匹配的词条 ID（如 creature:Ant_Black / creature:Bee / node:Rock_Clay）
-- @param trackedSet 若传入（M 地图渲染期），跳过已被玩家单独勾选的变体 ID 防止重复叠点；目录计数汇总期传 nil
-- @param buckets    世界实时标点桶（worldPinBuckets 或 refresh 期 newBuckets）
-- @param metaMap    目录元数据表（metaById 或 catalogMetaById）
local function collectMatchingBucketIds(tid, trackedSet, buckets, metaMap)
    local matched = {}
    if not tid or not buckets then return matched end
    if buckets[tid] and #buckets[tid] > 0 then
        table.insert(matched, tid)
    end

    if tid:sub(1, 9) == "creature:" then
        local baseCls = tid:sub(10)
        local baseClsLow = baseCls:lower()
        local baseMeta = metaMap and metaMap[tid] or nil
        local rawBaseName = (baseMeta and baseMeta.name)
            or (staticBestiaryCreatures[baseCls] and staticBestiaryCreatures[baseCls].zh)
            or resolveCreatureZhName(baseCls)
        local baseZh = stripClassFallbackSuffix(rawBaseName)
        local hasRealBaseZh = (baseZh ~= "" and baseZh ~= baseCls)
        local prefixLow = baseClsLow .. "_"
        -- 仅图鉴基础物种词条（如 creature:Ant_Black）按同种中文名汇总全部变体；
        -- 具体变体词条（如 creature:Ant_Black_UpperDeck）仅匹配自身及更细子前缀，避免拉入同种其他变体导致重复标点与重复计数。
        local isBaseCreature = (staticBestiaryCreatures[baseCls] ~= nil) or (next(staticBestiaryCreatures) == nil)

        for bId, bList in pairs(buckets) do
            if bId ~= tid and (not (trackedSet and trackedSet[bId])) and bId:sub(1, 9) == "creature:" and #bList > 0 then
                local liveCls = bId:sub(10)
                local liveClsLow = liveCls:lower()
                local liveZh = stripClassFallbackSuffix(bList[1].n or "")
                local hasRealLiveZh = (liveZh ~= "" and liveZh ~= liveCls)

                local sameSpeciesZh = isBaseCreature and hasRealBaseZh and hasRealLiveZh and (liveZh == baseZh)
                local samePrefix = (liveClsLow:sub(1, #prefixLow) == prefixLow)
                    and ((not hasRealBaseZh) or (not hasRealLiveZh) or (liveZh == baseZh))
                if sameSpeciesZh or samePrefix then
                    table.insert(matched, bId)
                end
            end
        end
    elseif tid:sub(1, 5) == "node:" then
        local baseKey = tid:sub(6)
        local baseKeyLow = baseKey:lower()
        local baseNorm = normalizeKey(baseKey)
        local baseMeta = metaMap and metaMap[tid] or nil
        local rawBaseName = (baseMeta and baseMeta.name)
            or (staticHarvestNodes[baseKey] and staticHarvestNodes[baseKey].zh)
            or fallbackNodeZh(baseKey)
        local baseZh = stripClassFallbackSuffix(rawBaseName)
        local hasRealBaseZh = (baseZh ~= "" and baseZh ~= baseKey)
        local prefixLow = baseKeyLow .. "_"
        -- 仅数据表基础采集点词条（如 node:Rock_Clay）按中文名/归一化键汇总同族变体；具体变体仅匹配自身及子前缀。
        local isBaseNode = (staticHarvestNodes[baseKey] ~= nil) or (next(staticHarvestNodes) == nil)

        for bId, bList in pairs(buckets) do
            if bId ~= tid and (not (trackedSet and trackedSet[bId])) and bId:sub(1, 5) == "node:" and #bList > 0 then
                local liveKey = bId:sub(6)
                local liveKeyLow = liveKey:lower()
                local liveNorm = normalizeKey(liveKey)
                local liveZh = stripClassFallbackSuffix(bList[1].n or "")
                local hasRealLiveZh = (liveZh ~= "" and liveZh ~= liveKey)

                local samePrefix = (liveKeyLow:sub(1, #prefixLow) == prefixLow)
                local normHit = isBaseNode and (baseNorm ~= "" and (liveNorm == baseNorm or liveNorm:find(baseNorm, 1, true) ~= nil))
                local zhHit = isBaseNode and hasRealBaseZh and hasRealLiveZh and (liveZh == baseZh)
                if samePrefix or normHit or zhHit then
                    table.insert(matched, bId)
                end
            end
        end
    end
    return matched
end

--- 从游戏数据表一次性构建简体中文译名索引、真实原版资源扫描仪支持列表，以及客机可用的全图鉴静态生物/采集点索引。
local function loadTableTranslations()
    loadDataTables()
    local statics = getSurvivalStatics()

    -- 1. AllItemsTable -> 官方简体中文物品名 + 真实自然资源可扫描标记（仅限真正带有 Resource.Natural 标签的自然物品，绝不再用 itemType == 0 误标武器/护甲/食谱）
    if next(itemRowToZhName) == nil and safeValid(cachedAllItemsTable) then
        pcall(function()
            cachedAllItemsTable:ForEachRow(function(rowName, rowData)
                local wasCut = 0
                pcall(function() wasCut = rowData.bWasCut or 0 end)
                if wasCut ~= 0 then return end

                local zh = ""
                pcall(function() zh = locStringToZh(rowData.LocalizedDisplayName) end)
                -- 过滤引擎内部占位/无效词条（如 Invalid -1 / ???? / Debug）
                if zh == "" or zh:find("Invalid %-1") or zh:find("%?%?%?") or rowName:find("^Debug") or rowName == "UnknownItem" then
                    return
                end
                itemRowToZhName[rowName] = zh

                -- 仅真正属于自然资源的物品才支持游戏原版资源扫描仪热区（与 UResourceSurveyComponent::GetSurveyableItems 一致）
                local isNat = false
                if statics then
                    pcall(function()
                        isNat = (statics:IsNaturalResource({ DataTable = cachedAllItemsTable, RowName = FName(rowName) }) == true)
                    end)
                end
                if isNat then
                    surveyableRows[rowName] = true
                end
            end)
        end)
    end

    -- 2. HarvestNodesTable -> 官方简体中文采集点名索引 + 静态采集点目录（供客机预勾选）
    if next(harvestTableByHint) == nil and safeValid(cachedHarvestNodesTable) then
        pcall(function()
            cachedHarvestNodesTable:ForEachRow(function(rowName, rowData)
                if not rowName or rowName == "" or rowName:find("^Debug") or rowName:find("^Test") then return end
                local zh = ""
                pcall(function() zh = locStringToZh(rowData.DisplayName) end)
                if zh ~= "" and not zh:find("Invalid %-1") and not zh:find("%?%?%?") then
                    harvestTableByHint[normalizeKey(rowName)] = zh
                    staticHarvestNodes[rowName] = { rowName = rowName, zh = zh }
                end
            end)
        end)
    end

    -- 3. CharactersTable -> 官方简体中文生物名索引（同时建立词元表用于跨命名变体精准匹配，如 Ant_HillWorker_Black -> 黑工蚁）
    if next(charTableByHint) == nil and safeValid(cachedCharactersTable) then
        pcall(function()
            cachedCharactersTable:ForEachRow(function(rowName, rowData)
                local zh = ""
                pcall(function() zh = locStringToZh(rowData.CharacterName) end)
                if zh ~= "" and not zh:find("Invalid %-1") and not zh:find("%?%?%?") then
                    local nk = normalizeKey(rowName)
                    charTableByHint[nk] = zh
                    local _, tokList = splitIdentTokens(rowName)
                    table.insert(charTableRows, { norm = nk, tokens = tokList, zh = zh })
                end
            end)
        end)
    end

    -- 4. BestiaryTable -> 全游戏生物图鉴静态类名与中文名（保证联机客机列表完整包含蜜蜂、幼虫、黑工蚁等全部生物）
    if next(staticBestiaryCreatures) == nil and safeValid(cachedBestiaryTable) then
        pcall(function()
            cachedBestiaryTable:ForEachRow(function(rowName, rowData)
                if not rowName or rowName == "" or rowName:find("^Debug") or rowName:find("^Test") then return end
                local clsShort = extractSoftClassShortName(rowData.Creature)
                if clsShort == "" then
                    clsShort = cleanClassName(rowName)
                end
                if clsShort == "" or clsShort == "None" then return end
                local low = clsShort:lower()
                if low:find("debug") or low:find("test") or low:find("player") then return end
                local zh = resolveCreatureZhName(clsShort, rowName)
                staticBestiaryCreatures[clsShort] = {
                    clsShort = clsShort,
                    zh = zh,
                    rowName = rowName,
                }
            end)
        end)
    end
end

local cachedHealthLodClass = nil
local knownCatalogMeta = {}
local noFoliageRows = {}
local cachedWorldIsms = nil
local lastCatalogWriteClock = 0
local lastCatalogRefreshClock = -100.0

--- 判断 LODActor 或其实体是否已死亡、被摧毁或正在销毁（确保击杀昆虫/挖掉矿点后标点立刻消失）。
local function isLodDeadOrInvalid(lod, fullActor, healthLodCls)
    local isDead = false
    -- 1. LOD 层检测（即使玩家在地图另一端未加载 FullActor，也能准确识别死亡/已摧毁状态）
    if safeValid(healthLodCls) then
        pcall(function()
            local hLod = lod:GetComponentByClass(healthLodCls)
            if safeValid(hLod) and hLod:IsDead() then
                isDead = true
            end
        end)
    else
        pcall(function()
            local comps = lod.LODComponents
            if comps then
                for k = 1, #comps do
                    local c = comps[k]
                    if safeValid(c) and c:GetClass():GetFName():ToString() == "HealthLODComponent" then
                        if c:IsDead() then
                            isDead = true
                        end
                        break
                    end
                end
            end
        end)
    end
    if isDead then return true end

    -- 2. FullActor 实体层检测（近处已加载时，拦截刚死亡尸体、已打碎采集点与待销毁对象）
    if safeValid(fullActor) then
        pcall(function()
            if fullActor:IsActorBeingDestroyed() then
                isDead = true
            end
        end)
        if isDead then return true end

        pcall(function()
            local hc = fullActor.HealthComponent
            if safeValid(hc) then
                if hc:IsDead() or hc:GetHealthState() == 2 then
                    isDead = true
                end
            end
        end)
    end
    return isDead
end

--- 扫描全图固定收集品（乳牙/高级乳牙/SCA.B）与全部存活 LOD 实体，更新内存标点桶并按需写出 catalog.json。
-- @param writeCatalogFile 是否将排序后的资源目录原子写入 data/catalog.json 供 C++ 菜单展示
-- @param quietLog         是否静默日志（定时增量刷新时设为 true 避免刷屏）
local function refreshWorldCatalogAndPins(writeCatalogFile, quietLog)
    local gs = cachedGameState
    if not safeValid(gs) then
        local okGs, found = pcall(FindFirstOf, "SurvivalGameState")
        if okGs and safeValid(found) then
            gs = found
            cachedGameState = found
        end
    end
    if not safeValid(gs) then return false end
    lastCatalogRefreshClock = os.clock()

    loadTableTranslations()
    -- 合并原版 ResourceSurveyComponent:GetSurveyableItems() 返回的官方可扫描集合，确保与游戏扫描仪严格对齐
    pcall(function()
        local rsc = gs.ResourceSurveyComponent
        if safeValid(rsc) and rsc.GetSurveyableItems then
            local survList = rsc:GetSurveyableItems()
            if survList then
                for i = 1, #survList do
                    local h = survList[i]
                    local rn = ""
                    pcall(function()
                        if h and h.RowName then rn = h.RowName:ToString() end
                    end)
                    if rn ~= "" and rn ~= "None" and itemRowToZhName[rn] then
                        surveyableRows[rn] = true
                    end
                end
            end
        end
    end)
    if not safeValid(cachedHealthLodClass) then
        pcall(function()
            local cls = StaticFindObject("/Script/Maine.HealthLODComponent")
            if safeValid(cls) then cachedHealthLodClass = cls end
        end)
    end

    -- A. 刷新全部乳牙、高级乳牙、SCA.B 收集品（SurvivalGameState.TrackedCollectibles）
    local newCollectibles = {}
    local unMilk, totMilk, unMega, totMega = 0, 0, 0, 0
    local seenMolarPos = {}

    local function addCollectibleEntry(cType, cState, x, y, z)
        local key = string.format("%d_%d_%d", cType, math.floor(x / 200 + 0.5), math.floor(y / 200 + 0.5))
        if seenMolarPos[key] then return end
        seenMolarPos[key] = true

        local isCollected = (cState == 2)
        if cType == 2 then
            totMilk = totMilk + 1
            if not isCollected then unMilk = unMilk + 1 end
        elseif cType == 3 then
            totMega = totMega + 1
            if not isCollected then unMega = unMega + 1 end
        end

        table.insert(newCollectibles, {
            type = cType,
            collected = isCollected,
            x = x, y = y, z = z,
        })
    end

    pcall(function()
        local tc = gs.TrackedCollectibles
        if tc then
            local n = #tc
            for i = 1, n do
                local item = tc[i]
                if item and (item.bHiddenForThisNewGameLoop or 0) == 0 then
                    local t = item.Type or 0
                    if t == 1 or t == 2 or t == 3 then
                        local pos = item.WorldPos
                        if pos then
                            addCollectibleEntry(t, item.State or 0, pos.X or 0, pos.Y or 0, pos.Z or 0)
                        end
                    end
                end
            end
        end
    end)

    -- B. 遍历全图 LODActorManagerComponent.LODActors
    local newBuckets = {}
    local metaById = {}

    local function pushPin(id, name, rawName, category, x, y, z, surveyable, rowName)
        local b = newBuckets[id]
        if not b then
            b = {}
            newBuckets[id] = b
            metaById[id] = {
                id = id,
                name = name,
                rawName = rawName,
                category = category,
                count = 0,
                surveyable = surveyable or false,
                rowName = rowName or "",
            }
        end
        table.insert(b, { x = x, y = y, z = z, n = name, cat = category })
        metaById[id].count = #b
    end

    pcall(function()
        local mgr = gs.LODActorManagerComponent
        if not safeValid(mgr) then return end
        local lods = mgr.LODActors
        if not lods then return end
        local n = #lods

        for i = 1, n do
            local lod = lods[i]
            if safeValid(lod) then
                pcall(function()
                    local loc = lod:GetActorLocation()
                    if not loc then return end
                    local x, y, z = loc.X or 0, loc.Y or 0, loc.Z or 0
                    if x == 0 and y == 0 and z == 0 then return end

                    local lodClassName = lod:GetClass():GetFName():ToString()
                    local actorClsShort = ""
                    local fullActor = nil
                    pcall(function() fullActor = lod.FullActor end)

                    -- 过滤已死亡的生物尸体、已挖碎的采集点与正在销毁的实体，确保击杀/采集后标点立刻消失
                    if isLodDeadOrInvalid(lod, fullActor, cachedHealthLodClass) then
                        return
                    end

                    if safeValid(fullActor) then
                        actorClsShort = cleanClassName(fullActor:GetClass():GetFName():ToString())
                    else
                        pcall(function()
                            local hardCls = lod:GetActorClassHard()
                            if safeValid(hardCls) then
                                actorClsShort = cleanClassName(hardCls:GetFName():ToString())
                            end
                        end)
                        if actorClsShort == "" then
                            pcall(function()
                                local softCls = lod:GetActorClassSoft()
                                if softCls then
                                    local softStr = ""
                                    if type(softCls) == "string" then
                                        softStr = softCls
                                    elseif softCls.AssetPathName then
                                        softStr = softCls.AssetPathName:ToString()
                                    elseif softCls.ToString then
                                        softStr = softCls:ToString()
                                    else
                                        softStr = tostring(softCls)
                                    end
                                    if softStr and softStr ~= "" and softStr ~= "None" then
                                        actorClsShort = cleanClassName(softStr)
                                    end
                                end
                            end)
                        end
                    end
                    local lowCls = actorClsShort:lower()

                    -- 1. 乳牙 / 高级乳牙 / SCA.B 兜底补充
                    if lowCls:find("milk_nugget_party") then
                        addCollectibleEntry(3, 0, x, y, z)
                        return
                    elseif lowCls:find("milk_nugget_personal") or lodClassName == "UpgradeCollectibleLODActor" then
                        addCollectibleEntry(2, 0, x, y, z)
                        return
                    elseif lodClassName == "ColorCollectibleLODActor" then
                        addCollectibleEntry(1, 0, x, y, z)
                        return
                    end

                    -- 2. 原始科学点
                    if lodClassName == "ScienceCollectableLODActor" then
                        pushPin("special:RawScience", "原始科学点 (Raw Science)", "RawScience", "special", x, y, z, false, "")
                        return
                    end

                    -- 3. 散落世界物品（官方中文名，排除已被拾取/拿在手里的装备与隐藏对象）
                    if lodClassName == "SpawnedItemLODActor" or lodClassName == "SpawnedItemDropletLODActor" then
                        if safeValid(fullActor) then
                            local skipItem = false
                            pcall(function()
                                if safeValid(fullActor.EquippedOwner) or fullActor:IsHidden() then
                                    skipItem = true
                                end
                            end)
                            if skipItem then return end
                        end
                        local itemObj = nil
                        pcall(function() itemObj = lod:GetItem() end)
                        if safeValid(itemObj) then
                            local stackCnt = 1
                            pcall(function() stackCnt = itemObj.StackSize or 1 end)
                            if stackCnt <= 0 then return end
                            local rn = ""
                            pcall(function() rn = itemObj.ItemDataRowHandle.RowName:ToString() end)
                            if rn ~= "" and rn ~= "None" then
                                local zh = itemRowToZhName[rn]
                                if not zh or zh == "" then
                                    pcall(function() zh = itemObj:GetDisplayName():ToString() end)
                                end
                                if not zh or zh == "" then zh = rn end
                                pushPin("item:" .. rn, zh, rn, "item", x, y, z, surveyableRows[rn] == true, rn)
                            end
                        end
                        return
                    end

                    -- 4. 生物 / 昆虫（GetCharacterTypeName 返回 FLocString，转为官方简体中文名）
                    if lodClassName == "CreatureLODActor" then
                        if actorClsShort == "" then actorClsShort = "Creature" end
                        local zh = creatureClassToZhName[actorClsShort]
                        if not zh then
                            pcall(function()
                                local ls = lod:GetCharacterTypeName()
                                local s = locStringToZh(ls)
                                if s ~= "" then zh = s end
                            end)
                            if (not zh or zh == "") then
                                zh = resolveCreatureZhName(actorClsShort)
                            end
                            if not zh or zh == "" then zh = actorClsShort end
                            creatureClassToZhName[actorClsShort] = zh
                        end
                        pushPin("creature:" .. actorClsShort, zh, actorClsShort, "creature", x, y, z, false, "")
                        return
                    end

                    -- 5. 采集点 / 矿石 / 糖果 / 浆果 / 橡果
                    if lodClassName == "HarvestNodeLODActor" then
                        if actorClsShort == "" then return end
                        local zh = nodeClassToZhName[actorClsShort]
                        local dropRows = nodeClassToDropRows[actorClsShort]
                        if not zh then
                            if safeValid(fullActor) then
                                pcall(function()
                                    local d = locStringToZh(fullActor.DisplayName)
                                    if d ~= "" then zh = d end
                                end)
                                pcall(function()
                                    local lc = fullActor.LootComponent
                                    if safeValid(lc) and lc.Items then
                                        dropRows = {}
                                        for k = 1, #lc.Items do
                                            local it = lc.Items[k]
                                            if it and it.Type == 0 then
                                                local drn = it.ItemData.RowName:ToString()
                                                if drn and drn ~= "None" then
                                                    table.insert(dropRows, drn)
                                                end
                                            end
                                        end
                                        nodeClassToDropRows[actorClsShort] = dropRows
                                    end
                                end)
                            end
                            if (not zh or zh == "") and dropRows and #dropRows > 0 then
                                local dzh = itemRowToZhName[dropRows[1]]
                                if dzh and dzh ~= "" then zh = dzh .. " (采集点)" end
                            end
                            if not zh or zh == "" then
                                zh = fallbackNodeZh(actorClsShort)
                            end
                            nodeClassToZhName[actorClsShort] = zh
                        end
                        local primaryRow = (dropRows and dropRows[1]) or ""
                        local isSurv = (primaryRow ~= "" and surveyableRows[primaryRow] == true)
                        pushPin("node:" .. actorClsShort, zh, actorClsShort, "node", x, y, z, isSurv, primaryRow)

                        if dropRows then
                            for _, drn in ipairs(dropRows) do
                                local dzh = itemRowToZhName[drn] or drn
                                pushPin("item:" .. drn, dzh, drn, "item", x, y, z, surveyableRows[drn] == true, drn)
                            end
                        end
                        return
                    end

                    -- 6. 实验室宝箱 / 补给箱（若近处已加载且已被搬空则自动隐藏）
                    if lowCls:find("ominent_chest") or lowCls:find("treasure") then
                        if safeValid(fullActor) then
                            local isEmpty = false
                            pcall(function()
                                local inv = fullActor.InventoryComponent
                                if safeValid(inv) and inv.Items and #inv.Items == 0 then
                                    isEmpty = true
                                end
                            end)
                            if isEmpty then return end
                        end
                        pushPin("special:OminentChest", "Ominent 宝箱 / 补给箱", actorClsShort, "special", x, y, z, false, "")
                        return
                    end
                end)
            end
        end
    end)

    -- B2. 多人联机客机本地多源兜底扫描（ADR-0004 / Q8）：
    -- Grounded 的 LODActorManagerComponent.LODActors 为房主独占、客机端为空；
    -- 当检测到客机（HasAuthority()==false）或 LODActors 未产出任何标点时，直接扫描客机本地已加载/网络同步范围内的
    -- 真实世界实体与全图原生同步植被（ISM），与房主使用完全一致的 ID 规范（node:/creature:/item:/special:），
    -- 保持主客机独立追踪互不共享、乳牙全队共享且零联机协议风险。
    local isHostNow = true
    pcall(function() isHostNow = (gs:HasAuthority() == true) end)
    local hasAnyLodBucket = (next(newBuckets) ~= nil)
    if (not isHostNow) or (not hasAnyLodBucket) then
        local seenClientActors = {}
        local function isLiveWorldActor(act)
            if not safeValid(act) then return false end
            local addr = act:GetAddress()
            if seenClientActors[addr] then return false end
            local fullName = ""
            pcall(function() fullName = act:GetFullName() end)
            if isTemplateOrCdoName(fullName) then return false end
            local bad = false
            pcall(function()
                if act.IsActorBeingDestroyed and act:IsActorBeingDestroyed() == true then bad = true end
                if (not bad) and act.IsHidden and act:IsHidden() == true then bad = true end
            end)
            if bad then return false end
            pcall(function()
                local hc = act.HealthComponent
                if safeValid(hc) then
                    if (hc.IsDead and hc:IsDead() == true) or (hc.GetHealthState and hc:GetHealthState() == 2) then
                        bad = true
                    end
                end
            end)
            if bad then return false end
            seenClientActors[addr] = true
            return true
        end

        local function getActorPosSafe(act)
            local loc = nil
            pcall(function() loc = act:K2_GetActorLocation() end)
            if not loc then return nil end
            local x, y, z = loc.X or 0, loc.Y or 0, loc.Z or 0
            if x == 0 and y == 0 and z == 0 then return nil end
            return x, y, z
        end

        -- 1) 客机可见采集点 / 矿石 / 橡果 / 糖果 / 浆果
        pcall(function()
            local nodes = FindAllOf("HarvestNode")
            if not nodes then return end
            for _, node in ipairs(nodes) do
                if isLiveWorldActor(node) then
                    pcall(function()
                        local x, y, z = getActorPosSafe(node)
                        if not x then return end
                        local actorClsShort = cleanClassName(node:GetClass():GetFName():ToString())
                        if actorClsShort == "" then return end
                        local lowCls = actorClsShort:lower()
                        if lowCls:find("milk_nugget_party") then
                            addCollectibleEntry(3, 0, x, y, z)
                            return
                        elseif lowCls:find("milk_nugget_personal") then
                            addCollectibleEntry(2, 0, x, y, z)
                            return
                        end

                        local zh = nodeClassToZhName[actorClsShort]
                        local dropRows = nodeClassToDropRows[actorClsShort]
                        if not zh then
                            pcall(function()
                                local d = locStringToZh(node.DisplayName)
                                if d ~= "" then zh = d end
                            end)
                            pcall(function()
                                local lc = node.LootComponent
                                if safeValid(lc) and lc.Items then
                                    dropRows = {}
                                    for k = 1, #lc.Items do
                                        local it = lc.Items[k]
                                        if it and it.Type == 0 then
                                            local drn = it.ItemData.RowName:ToString()
                                            if drn and drn ~= "None" then
                                                table.insert(dropRows, drn)
                                            end
                                        end
                                    end
                                    nodeClassToDropRows[actorClsShort] = dropRows
                                end
                            end)
                            if (not zh or zh == "") and dropRows and #dropRows > 0 then
                                local dzh = itemRowToZhName[dropRows[1]]
                                if dzh and dzh ~= "" then zh = dzh .. " (采集点)" end
                            end
                            if not zh or zh == "" then
                                zh = fallbackNodeZh(actorClsShort)
                            end
                            nodeClassToZhName[actorClsShort] = zh
                        end
                        local primaryRow = (dropRows and dropRows[1]) or ""
                        local isSurv = (primaryRow ~= "" and surveyableRows[primaryRow] == true)
                        pushPin("node:" .. actorClsShort, zh, actorClsShort, "node", x, y, z, isSurv, primaryRow)
                        if dropRows then
                            for _, drn in ipairs(dropRows) do
                                local dzh = itemRowToZhName[drn] or drn
                                pushPin("item:" .. drn, dzh, drn, "item", x, y, z, surveyableRows[drn] == true, drn)
                            end
                        end
                    end)
                end
            end
        end)

        -- 2) 客机可见生物 / 昆虫（存活）
        pcall(function()
            local creatures = FindAllOf("SurvivalCreature")
            if not creatures then return end
            for _, cr in ipairs(creatures) do
                if isLiveWorldActor(cr) then
                    pcall(function()
                        local x, y, z = getActorPosSafe(cr)
                        if not x then return end
                        local actorClsShort = cleanClassName(cr:GetClass():GetFName():ToString())
                        if actorClsShort == "" then actorClsShort = "Creature" end
                        local zh = creatureClassToZhName[actorClsShort]
                        if not zh then
                            pcall(function()
                                if cr.GetCharacterTypeName then
                                    local s = locStringToZh(cr:GetCharacterTypeName())
                                    if s ~= "" then zh = s end
                                end
                            end)
                            if not zh or zh == "" then
                                zh = resolveCreatureZhName(actorClsShort)
                            end
                            if not zh or zh == "" then zh = actorClsShort end
                            creatureClassToZhName[actorClsShort] = zh
                        end
                        pushPin("creature:" .. actorClsShort, zh, actorClsShort, "creature", x, y, z, false, "")
                    end)
                end
            end
        end)

        -- 3) 客机可见散落世界物品（排除拿在手里的装备）
        pcall(function()
            local spawned = FindAllOf("SpawnedItem")
            if not spawned then return end
            for _, si in ipairs(spawned) do
                if isLiveWorldActor(si) then
                    pcall(function()
                        if safeValid(si.EquippedOwner) then return end
                        local x, y, z = getActorPosSafe(si)
                        if not x then return end
                        local itemObj = nil
                        pcall(function() itemObj = si:GetItem() end)
                        if not safeValid(itemObj) then return end
                        local stackCnt = 1
                        pcall(function() stackCnt = itemObj.StackSize or 1 end)
                        if stackCnt <= 0 then return end
                        local rn = ""
                        pcall(function() rn = itemObj.ItemDataRowHandle.RowName:ToString() end)
                        if rn ~= "" and rn ~= "None" then
                            local zh = itemRowToZhName[rn]
                            if not zh or zh == "" then
                                pcall(function() zh = itemObj:GetDisplayName():ToString() end)
                            end
                            if not zh or zh == "" then zh = rn end
                            pushPin("item:" .. rn, zh, rn, "item", x, y, z, surveyableRows[rn] == true, rn)
                        end
                    end)
                end
            end
        end)

        -- 4) 客机可见原始科学点
        pcall(function()
            local scis = FindAllOf("ScienceCollectable")
            if not scis then return end
            for _, sc in ipairs(scis) do
                if isLiveWorldActor(sc) then
                    pcall(function()
                        local x, y, z = getActorPosSafe(sc)
                        if x then
                            pushPin("special:RawScience", "原始科学点 (Raw Science)", "RawScience", "special", x, y, z, false, "")
                        end
                    end)
                end
            end
        end)

        -- 5) 客机可见非空 Ominent 宝箱 / 补给箱
        pcall(function()
            local bags = FindAllOf("LootBag")
            if not bags then return end
            for _, bag in ipairs(bags) do
                if isLiveWorldActor(bag) then
                    pcall(function()
                        local actorClsShort = cleanClassName(bag:GetClass():GetFName():ToString())
                        local lowCls = actorClsShort:lower()
                        if not (lowCls:find("ominent_chest") or lowCls:find("treasure")) then return end
                        local inv = bag.InventoryComponent
                        if safeValid(inv) and inv.Items and #inv.Items == 0 then return end
                        local x, y, z = getActorPosSafe(bag)
                        if x then
                            pushPin("special:OminentChest", "Ominent 宝箱 / 补给箱", actorClsShort, "special", x, y, z, false, "")
                        end
                    end)
                end
            end
        end)

        -- 6) 客机全图植被资源目录充实（只读查询，绝不修改 FoliageMappings；让全图植被在目录中显示真实可用状态）
        pcall(function()
            local gi = UEHelpers.GetGameInstance()
            if not safeValid(gi) then return end
            if not cachedWorldIsms then
                cachedWorldIsms = FindAllOf("InstancedStaticMeshComponent") or {}
            end
            local meshAliveCounts = {}
            for _, ism in ipairs(cachedWorldIsms) do
                if safeValid(ism) and ism.StaticMesh and safeValid(ism.StaticMesh) then
                    local vis = true
                    pcall(function() vis = ism:IsVisible() end)
                    if vis then
                        local ic = 0
                        pcall(function() ic = ism:GetInstanceCount() end)
                        if ic > 0 then
                            local ma = ism.StaticMesh:GetAddress()
                            meshAliveCounts[ma] = (meshAliveCounts[ma] or 0) + ic
                        end
                    end
                end
            end
            if next(meshAliveCounts) ~= nil and safeValid(cachedAllItemsTable) and gi.GetFoliageMeshesFromItemHandle then
                for rn, _ in pairs(surveyableRows) do
                    if not noFoliageRows[rn] then
                        pcall(function()
                            local meshes = gi:GetFoliageMeshesFromItemHandle({ DataTable = cachedAllItemsTable, RowName = FName(rn) }, false)
                            if meshes and #meshes > 0 then
                                local totalInst = 0
                                for k = 1, #meshes do
                                    local m = meshes[k]
                                    if safeValid(m) then
                                        totalInst = totalInst + (meshAliveCounts[m:GetAddress()] or 0)
                                    end
                                end
                                if totalInst > 0 then
                                    local itemId = "item:" .. rn
                                    local zh = itemRowToZhName[rn] or rn
                                    local approxDisplay = math.min(240, totalInst)
                                    if not metaById[itemId] then
                                        metaById[itemId] = {
                                            id = itemId,
                                            name = zh,
                                            rawName = rn,
                                            category = "item",
                                            count = approxDisplay,
                                            surveyable = true,
                                            rowName = rn,
                                        }
                                    elseif metaById[itemId].count < approxDisplay then
                                        metaById[itemId].count = approxDisplay
                                        if metaById[itemId].category == "survey" then
                                            metaById[itemId].category = "item"
                                        end
                                    end
                                end
                            else
                                noFoliageRows[rn] = true
                            end
                        end)
                    end
                end
            end
        end)
    end

    -- B3. 静态全图鉴目录补全（修复联机客机缺少蜜蜂、幼虫、黑工蚁等远距生物/采集点的问题）：
    -- 房主的 LODActors 覆盖全图，而客机端仅能感知网络同步半径（约 50~150m）内的实体；
    -- 从客机本地静态 DataTable（BestiaryTable / HarvestNodesTable）补全全游戏生物与采集点词条（初始 count=0），
    -- 客机随时可搜索并预勾选，靠近同步范围后实时标点会自动出现，零联机协议修改。
    for clsShort, info in pairs(staticBestiaryCreatures) do
        local cid = "creature:" .. clsShort
        if not metaById[cid] then
            metaById[cid] = {
                id = cid,
                name = info.zh,
                rawName = clsShort,
                category = "creature",
                count = 0,
                surveyable = false,
                rowName = "",
            }
        end
    end

    if (not isHostNow) or (not hasAnyLodBucket) then
        -- 客机端补充静态采集点词条（去重：若已有同名或同归一化键的实时 node: 词条则不重复生成）
        local existingNodeZh = {}
        local existingNodeNorm = {}
        for id, m in pairs(metaById) do
            if m.category == "node" then
                existingNodeZh[m.name] = true
                existingNodeNorm[normalizeKey(m.rawName)] = true
            end
        end
        for rowName, info in pairs(staticHarvestNodes) do
            local nk = normalizeKey(rowName)
            local nid = "node:" .. rowName
            if (not metaById[nid]) and (not existingNodeZh[info.zh]) and (not existingNodeNorm[nk]) then
                metaById[nid] = {
                    id = nid,
                    name = info.zh,
                    rawName = rowName,
                    category = "node",
                    count = 0,
                    surveyable = false,
                    rowName = "",
                }
            end
        end
    end

    -- 记录本存档已知的全部词条：即使某生物/资源暂时被全部清光（count=0 等待重生），
    -- 仍保留在菜单列表中供取消勾选，且重生后会立刻自动恢复标点与数量。
    for id, m in pairs(metaById) do
        knownCatalogMeta[id] = {
            id = m.id,
            name = m.name,
            rawName = m.rawName,
            category = m.category,
            surveyable = m.surveyable,
            rowName = m.rowName,
        }
    end
    for id, km in pairs(knownCatalogMeta) do
        if not metaById[id] then
            metaById[id] = {
                id = km.id,
                name = km.name,
                rawName = km.rawName,
                category = km.category,
                count = 0,
                surveyable = km.surveyable,
                rowName = km.rowName,
            }
        end
    end

    -- C. 将所有真实支持原版扫描仪的自然资源物品补全到目录（确保全游戏所有自然资源都能中文搜索并安全联动原版扫描热区）
    for rn, _ in pairs(surveyableRows) do
        local itemId = "item:" .. rn
        local zh = itemRowToZhName[rn] or rn
        if not metaById[itemId] then
            metaById[itemId] = {
                id = itemId,
                name = zh,
                rawName = rn,
                category = "survey",
                count = 0,
                surveyable = true,
                rowName = rn,
            }
        else
            metaById[itemId].surveyable = true
            metaById[itemId].rowName = rn
        end
    end

    -- D. 统一用 collectMatchingBucketIds 汇总生物与采集点词条的真实匹配标点数，
    -- 确保如预勾选「蜜蜂(creature:Bee)」时若周边存在 Bee_HiveWorker，目录计数同步更新为 1 处而非继续显示“范围内 0 处”。
    for id, m in pairs(metaById) do
        if m.category == "creature" or m.category == "node" then
            local matchedIds = collectMatchingBucketIds(id, nil, newBuckets, metaById)
            local totalMatched = 0
            for _, bId in ipairs(matchedIds) do
                local bList = newBuckets[bId]
                if bList then totalMatched = totalMatched + #bList end
            end
            m.count = totalMatched
        end
    end

    -- 检测目录条目集或任意实时计数是否相对上次发生变化：
    -- 当 M 地图持续开启且生物/采集点进出客机同步范围时，仅在计数或词条实际变更时自动同步写出 catalog.json，
    -- 既保持零无意义磁盘写入，又彻底消除“地图已有标点但列表仍显示 0”的同步滞后。
    local catalogChanged = false
    for id, m in pairs(metaById) do
        local prev = catalogMetaById[id]
        if (not prev) or prev.count ~= m.count or prev.name ~= m.name
            or prev.surveyable ~= m.surveyable or prev.category ~= m.category then
            catalogChanged = true
            break
        end
    end
    if not catalogChanged then
        for id, _ in pairs(catalogMetaById) do
            if not metaById[id] then
                catalogChanged = true
                break
            end
        end
    end

    collectiblePins = newCollectibles
    worldPinBuckets = newBuckets
    catalogMetaById = metaById
    molarStats = { unMilk = unMilk, totMilk = totMilk, unMega = unMega, totMega = totMega }

    if writeCatalogFile or catalogChanged then
        local list = {}
        for _, m in pairs(metaById) do
            table.insert(list, m)
        end
        local catOrder = { special = 1, node = 2, item = 3, creature = 4, survey = 5 }
        table.sort(list, function(a, b)
            local oa = catOrder[a.category] or 9
            local ob = catOrder[b.category] or 9
            if oa ~= ob then return oa < ob end
            if a.count ~= b.count then return a.count > b.count end
            return a.name < b.name
        end)
        catalogList = list
        local encodedCatalog = json.encode(json.array(list))
        if writeCatalogFile or encodedCatalog ~= lastCatalogJson then
            lastCatalogWriteClock = os.clock()
            lastCatalogJson = encodedCatalog
            writeAtomicText(CATALOG_PATH, encodedCatalog)
        end
        if not quietLog then
            logInfo(string.format("已生成全图资源目录: %d 项 | 未采普通乳牙 %d/%d, 未采高级乳牙 %d/%d",
                #list, unMilk, totMilk, unMega, totMega))
        end
    end
    return true
end

--- 动态查询存活的植被实例（草、三叶草、蒲公英、树枝、植物纤维、鹅卵石、树液等），自动过滤已采集项并在重生后自动恢复。
local function getFoliagePinsForRow(rowName, now, forceRefresh)
    if noFoliageRows[rowName] then return {} end
    local cached = foliagePinCache[rowName]
    if cached and (not forceRefresh) and ((now - cached.clock) < 6.0) then
        return cached.pins
    end

    local pins = {}
    if not safeValid(cachedAllItemsTable) then return pins end

    pcall(function()
        local gi = UEHelpers.GetGameInstance()
        if not safeValid(gi) then return end
        local handle = { DataTable = cachedAllItemsTable, RowName = FName(rowName) }
        local meshes = gi:GetFoliageMeshesFromItemHandle(handle, false)
        if not meshes or #meshes == 0 then
            noFoliageRows[rowName] = true
            return
        end

        local targetMeshSet = {}
        for i = 1, #meshes do
            local m = meshes[i]
            if safeValid(m) then targetMeshSet[m:GetAddress()] = true end
        end

        -- 获取 FoliageManagerComponent 以精准剔除已采集/已砍伐/默认移除的植被实例（复用缓存 GameState）
        local fm = nil
        local removedIsmSet = {}
        pcall(function()
            local gs = cachedGameState
            if not safeValid(gs) then gs = FindFirstOf("SurvivalGameState") end
            if safeValid(gs) and safeValid(gs.FoliageManagerComponent) then
                fm = gs.FoliageManagerComponent
                if fm.DefaultRemovedISMs then
                    for k = 1, #fm.DefaultRemovedISMs do
                        local rism = fm.DefaultRemovedISMs[k]
                        if safeValid(rism) then removedIsmSet[rism:GetAddress()] = true end
                    end
                end
            end
        end)

        if not cachedWorldIsms then
            cachedWorldIsms = FindAllOf("InstancedStaticMeshComponent") or {}
        end

        local cellSeen = {}
        local fmCheckSupported = safeValid(fm)
        for _, ism in ipairs(cachedWorldIsms) do
            if safeValid(ism) and (not removedIsmSet[ism:GetAddress()]) and ism.StaticMesh and safeValid(ism.StaticMesh) and targetMeshSet[ism.StaticMesh:GetAddress()] then
                local ismVisible = true
                pcall(function() ismVisible = ism:IsVisible() end)
                if ismVisible then
                    local instCount = 0
                    pcall(function() instCount = ism:GetInstanceCount() end)
                    local step = math.max(1, math.floor(instCount / 260))
                    for idx = 0, instCount - 1, step do
                        local tr = {}
                        local okTr = ism:GetInstanceTransform(idx, tr, true)
                        if okTr and tr.Translation then
                            -- Grounded 采集植被后会将其缩放归零或登记到 FoliageManager.RemovedFoliageItems
                            local alive = true
                            if tr.Scale3D then
                                local sx = math.abs(tr.Scale3D.X or 1)
                                local sy = math.abs(tr.Scale3D.Y or 1)
                                local sz = math.abs(tr.Scale3D.Z or 1)
                                if sx < 0.01 or sy < 0.01 or sz < 0.01 then
                                    alive = false
                                end
                            end
                            if alive and fmCheckSupported then
                                local okRem, isRem = pcall(function()
                                    return fm:IsRemovedFoliageInstance({ InstancedStaticMeshComponent = ism, MeshIndex = idx })
                                end)
                                if not okRem then
                                    fmCheckSupported = false
                                elseif isRem == true then
                                    alive = false
                                end
                            end

                            if alive then
                                local tx, ty, tz = tr.Translation.X or 0, tr.Translation.Y or 0, tr.Translation.Z or 0
                                local ck = string.format("%d_%d", math.floor(tx / 800), math.floor(ty / 800))
                                if not cellSeen[ck] then
                                    cellSeen[ck] = true
                                    table.insert(pins, { x = tx, y = ty, z = tz })
                                    if #pins >= 240 then break end
                                end
                            end
                        end
                    end
                    if #pins >= 240 then break end
                end
            end
        end
    end)

    foliagePinCache[rowName] = { pins = pins, clock = now }
    return pins
end

-- ============================================================
-- 8. 实时检测 “M” 地图打开状态并向 C++ 上报控件指针与地图边界
-- ============================================================
local lastMapOpen = false
local lastLivePinRefreshClock = 0
local lastMapWriteClock = 0
local lastValidVpW, lastValidVpH = 1920, 1080

--- 将 64 位对象地址格式化为十六进制字符串，避免 JSON double 精度或科学计数法丢失。
local function addrToHex(obj)
    if not safeValid(obj) then return "" end
    local ok, addr = pcall(function() return obj:GetAddress() end)
    if ok and addr and addr ~= 0 then
        return string.format("0x%X", addr)
    end
    return ""
end

--- 通过 Grounded 原生 UWidgetManager.WindowStack 精准获取当前正在显示的 M 地图面板与顶层全屏窗口（缓存 WidgetManager 避免重复 FindFirstOf）。
local function findActiveMapPanel()
    local wm = cachedWidgetManager
    if not safeValid(wm) then
        pcall(function()
            local gi = UEHelpers.GetGameInstance()
            if safeValid(gi) and safeValid(gi.WidgetManager) then
                wm = gi.WidgetManager
            end
        end)
    end
    if not safeValid(wm) then
        pcall(function()
            local pc = UEHelpers.GetPlayerController()
            if safeValid(pc) and safeValid(pc.Pawn) and safeValid(pc.Pawn.WidgetMan) then
                wm = pc.Pawn.WidgetMan
            end
        end)
    end
    if not safeValid(wm) then
        pcall(function()
            local found = FindFirstOf("WidgetManager")
            if safeValid(found) then wm = found end
        end)
    end
    if safeValid(wm) then
        cachedWidgetManager = wm
    end

    if safeValid(wm) then
        local foundPanel, foundWin = nil, nil
        pcall(function()
            local topWin = wm:GetTopWindow()
            local candidates = {}
            if safeValid(topWin) then table.insert(candidates, topWin) end
            if wm.WindowStack then
                for i = #wm.WindowStack, 1, -1 do
                    local w = wm.WindowStack[i]
                    if safeValid(w) and w ~= topWin then
                        table.insert(candidates, w)
                    end
                end
            end

            for _, win in ipairs(candidates) do
                local uiMap = nil
                pcall(function() uiMap = win.Map end)
                if safeValid(uiMap) then
                    local mapActive = false
                    local okAct, actVal = pcall(function() return uiMap.Active end)
                    if okAct and type(actVal) == "boolean" then
                        -- UI_Map_C.Active 精准反映当前是否在“地图”标签页，避免切到背包/制作页时误绘制
                        mapActive = actVal
                    else
                        pcall(function()
                            local vis = uiMap:GetVisibility()
                            if vis == 0 or vis == 3 or vis == 4 then
                                mapActive = true
                            end
                        end)
                    end
                    if mapActive and safeValid(uiMap.MapPanel) then
                        foundPanel = uiMap.MapPanel
                        foundWin = win
                        return
                    end
                end
            end
        end)
        if safeValid(foundPanel) then
            return foundPanel, foundWin
        end
    end

    return nil, nil
end

--- 在每帧/定时轮询中检测 M 地图开关状态，并将最新控件内存指针、地图边界及筛选后的标点写入 map_live.json。
-- @return true 表示 M 地图当前处于打开状态
local function updateMapLiveFrame(now)
    local panel, rootWin = findActiveMapPanel()
    if not safeValid(panel) then
        if lastMapOpen then
            lastMapOpen = false
            lastMapLiveJson = ""
            writeAtomicText(MAP_LIVE_PATH, json.encode({ mapOpen = false }))
            logInfo("M 地图已关闭")
        end
        return false
    end

    local justOpened = not lastMapOpen
    -- M 地图刚打开瞬间立即刷新一次，保持打开期间放宽至每 1.8 秒刷新生物位置与采集状态（拖拽缩放仍由 C++ 满帧直读 Slate 内存）
    if justOpened or (now - lastLivePinRefreshClock >= 1.8) then
        lastLivePinRefreshClock = now
        local shouldSyncCatalog = justOpened and ((now - lastCatalogWriteClock) >= 6.0)
        refreshWorldCatalogAndPins(shouldSyncCatalog, true)
    end
    lastMapOpen = true

    -- 仅在刚打开或每 0.5 秒同步最新坐标，并做脏检查避免无变化重复落盘
    if (not justOpened) and (now - lastMapWriteClock < 0.5) then
        return true
    end
    lastMapWriteClock = now

    local pc = UEHelpers.GetPlayerController()
    if not safeValid(pc) then return true end

    pcall(function()
        local layoutLib = getWidgetLayoutLib()
        if layoutLib then
            local sz = layoutLib:GetViewportSize(pc)
            if sz and sz.X and sz.X > 100 and sz.Y and sz.Y > 100 then
                lastValidVpW, lastValidVpH = sz.X, sz.Y
            end
        end
    end)

    -- 直接读取 UMapPanelWidget 反射边界与贴图尺寸（与 Grounded 原生 AddWidgetToCanvas 公式一致）
    local minX, minY, maxX, maxY, texW, texH = 0, 0, 0, 0, 0, 0
    pcall(function()
        if panel.MinBounds then minX, minY = panel.MinBounds.X or 0, panel.MinBounds.Y or 0 end
        if panel.MaxBounds then maxX, maxY = panel.MaxBounds.X or 0, panel.MaxBounds.Y or 0 end
        if panel.TextureSize then texW, texH = panel.TextureSize.X or 0, panel.TextureSize.Y or 0 end
    end)

    local primaryCanvas = panel.CollectibleCanvas or panel.PlayerCanvas or panel.ImageCanvas
    local fallbackCanvas = panel.ImageCanvas or panel.PlayerCanvas or panel.MapSizeBox
    local borderWidget = panel.MapBorder or panel.OuterCanvas or panel

    -- 提取原版玩家图标控件地址，供 C++ 在首次打开时进行 0 像素误差自检
    local playerIconHex = ""
    pcall(function()
        local pCanvas = panel.PlayerCanvas
        if safeValid(pCanvas) and pCanvas:GetChildrenCount() > 0 then
            playerIconHex = addrToHex(pCanvas:GetChildAt(0))
        end
    end)

    local panelHex = addrToHex(panel)
    local canvasHex = addrToHex(primaryCanvas)
    local fallbackHex = addrToHex(fallbackCanvas)
    local borderHex = addrToHex(borderWidget)
    local rootWinHex = addrToHex(rootWin)

    local hasPlayerPos = false
    local plX, plY, plZ = 0, 0, 0
    pcall(function()
        local pawn = pc.Pawn
        if safeValid(pawn) then
            local loc = pawn:K2_GetActorLocation()
            if loc then
                plX, plY, plZ = loc.X or 0, loc.Y or 0, loc.Z or 0
                hasPlayerPos = true
            end
        end
    end)

    local pins = {}
    for _, c in ipairs(collectiblePins) do
        if c.type == 2 then
            if (not c.collected) and cfg.showMilkMolars then
                table.insert(pins, { id = "__molar", n = "普通乳牙", cat = "collectible", x = c.x, y = c.y, z = c.z, c = -1, col = false })
            elseif c.collected and cfg.showCollectedMolars then
                table.insert(pins, { id = "__molar_c", n = "普通乳牙 (已采集)", cat = "collectible", x = c.x, y = c.y, z = c.z, c = -4, col = true })
            end
        elseif c.type == 3 then
            if (not c.collected) and cfg.showMegaMilkMolars then
                table.insert(pins, { id = "__megamolar", n = "高级乳牙 (巨型)", cat = "collectible", x = c.x, y = c.y, z = c.z, c = -2, col = false })
            elseif c.collected and cfg.showCollectedMolars then
                table.insert(pins, { id = "__megamolar_c", n = "高级乳牙 (已采集)", cat = "collectible", x = c.x, y = c.y, z = c.z, c = -4, col = true })
            end
        elseif c.type == 1 then
            if (not c.collected) and cfg.showScabColors then
                table.insert(pins, { id = "__scab", n = "SCA.B 配色", cat = "collectible", x = c.x, y = c.y, z = c.z, c = -3, col = false })
            end
        end
    end

    if cfg.trackedIds then
        local trackedSet = {}
        for _, tid in ipairs(cfg.trackedIds) do
            trackedSet[tid] = true
        end
        -- 跨勾选词条全局去重桶集合：无论勾选顺序如何，同一个实时标点桶每帧最多绘制一次，杜绝基础物种与变体同选时重复叠标
        local emittedBuckets = {}
        for idx, tid in ipairs(cfg.trackedIds) do
            local colorIdx = (idx - 1) % 12
            local bucketCells = nil
            local function appendBucketPins(bList)
                if not bList or #bList == 0 then return end
                if not bucketCells then bucketCells = {} end
                for _, p in ipairs(bList) do
                    table.insert(pins, {
                        id = tid, n = p.n, cat = p.cat,
                        x = p.x, y = p.y, z = p.z, c = colorIdx, col = false,
                    })
                    local ck = string.format("%d_%d", math.floor(p.x / 300), math.floor(p.y / 300))
                    bucketCells[ck] = true
                end
            end
            local matchedIds = collectMatchingBucketIds(tid, trackedSet, worldPinBuckets, catalogMetaById)
            for _, bId in ipairs(matchedIds) do
                if not emittedBuckets[bId] then
                    emittedBuckets[bId] = true
                    appendBucketPins(worldPinBuckets[bId])
                end
            end

            -- 对于自然物品，同时合并实时存活的植被点（草/鹅卵石/树枝/三叶草/树液/蘑菇等），已采集自动消失、重生自动恢复
            if tid:sub(1, 5) == "item:" then
                local rn = tid:sub(6)
                local zh = itemRowToZhName[rn] or rn
                local fpins = getFoliagePinsForRow(rn, now, justOpened)
                for _, fp in ipairs(fpins) do
                    local ck = string.format("%d_%d", math.floor(fp.x / 300), math.floor(fp.y / 300))
                    if not (bucketCells and bucketCells[ck]) then
                        table.insert(pins, {
                            id = tid, n = zh, cat = "survey",
                            x = fp.x, y = fp.y, z = fp.z, c = colorIdx, col = false,
                        })
                    end
                end
            end
        end
    end

    if justOpened then
        logInfo(string.format("M 地图已打开! panel=%s canvas=%s border=%s win=%s bounds=[%.0f..%.0f, %.0f..%.0f] tex=%.0fx%.0f vp=%.0fx%.0f pins=%d",
            panelHex, canvasHex, borderHex, rootWinHex, minX, maxX, minY, maxY, texW, texH, lastValidVpW, lastValidVpH, #pins))
    end

    local encodedMap = json.encode({
        mapOpen = true,
        hasTransform = false,
        vpW = lastValidVpW,
        vpH = lastValidVpH,
        panelAddr = panelHex,
        canvasAddr = canvasHex,
        fallbackCanvasAddr = fallbackHex,
        borderAddr = borderHex,
        rootWinAddr = rootWinHex,
        playerIconAddr = playerIconHex,
        minBoundsX = minX,
        minBoundsY = minY,
        maxBoundsX = maxX,
        maxBoundsY = maxY,
        texSizeX = texW,
        texSizeY = texH,
        hasPlayerPos = hasPlayerPos,
        playerX = plX, playerY = plY, playerZ = plZ,
        pins = json.array(pins),
    })
    if justOpened or encodedMap ~= lastMapLiveJson then
        lastMapLiveJson = encodedMap
        writeAtomicText(MAP_LIVE_PATH, encodedMap)
    end
    return true
end

-- ============================================================
-- 9. 处理菜单一次性操作指令（通过 data/actions.json 序列号去重）
-- ============================================================

--- 房主端真正一键建成当前世界中所有未完工的建筑蓝图（替代在 Shipping 版中被编译为空操作的 ServerCheatBuildAllBuildings）。
local function buildAllUnderConstructionBlueprints()
    local gs = cachedGameState
    if not safeValid(gs) then
        local okGs, found = pcall(FindFirstOf, "SurvivalGameState")
        if okGs and safeValid(found) then gs = found end
    end
    if not safeValid(gs) then
        lastStatusMessage = "当前尚未进入存档，无法一键建成蓝图"
        logInfo(lastStatusMessage)
        return
    end

    local isHost = true
    pcall(function() isHost = (gs:HasAuthority() == true) end)
    if not isHost then
        lastStatusMessage = "仅房主可执行一键建成已放置的未完工蓝图"
        logInfo(lastStatusMessage)
        return
    end

    -- 获取当前活跃 USurvivalGameModeSettings，临时确保 bAutoCompleteBuildings = true，完成后按 cfg.instantBuildEnabled 精确还原
    local gms = nil
    local prevAutoComplete = nil
    pcall(function()
        local sm = gs.SurvivalModeManagerComponent
        if safeValid(sm) and safeValid(sm.GameModeSettings) then
            gms = sm.GameModeSettings
            ensureGameModeBaseline(gms)
            prevAutoComplete = (gms.bAutoCompleteBuildings == true)
            if not prevAutoComplete then
                gms.bAutoCompleteBuildings = true
            end
        end
    end)

    local builtCount = 0
    local foundBlueprints = 0
    pcall(function()
        local allBuildings = FindAllOf("Building")
        if not allBuildings then return end
        for _, bld in ipairs(allBuildings) do
            if safeValid(bld) then
                pcall(function()
                    local fullName = bld:GetFullName() or ""
                    if isTemplateOrCdoName(fullName) then return end
                    if bld.IsActorBeingDestroyed and bld:IsActorBeingDestroyed() == true then return end

                    -- EBuildingState::UnderConstruction == 4, Built == 1
                    local isUnder = false
                    pcall(function() isUnder = (bld.BuildingState == 4) end)
                    if not isUnder then
                        pcall(function()
                            if bld.IsUnderConstruction and bld:IsUnderConstruction() == true then
                                isUnder = true
                            end
                        end)
                    end
                    if not isUnder then return end

                    foundBlueprints = foundBlueprints + 1
                    -- 若蓝图尚未缓存 GameModeManagerComponent，先触发 OnGameModeChanged 刷新引用
                    pcall(function()
                        if not safeValid(bld.GameModeManagerComponent) and bld.OnGameModeChanged then
                            bld:OnGameModeChanged()
                        end
                    end)
                    -- ABuilding::SetUnderConstruction 内部检查 bAutoCompleteBuildings 并直接触发原生建成状态机与联机同步
                    bld:SetUnderConstruction()

                    local nowBuilt = false
                    pcall(function() nowBuilt = (bld.BuildingState == 1) end)
                    if not nowBuilt then
                        pcall(function()
                            if bld.IsBuilt and bld:IsBuilt() == true then nowBuilt = true end
                        end)
                    end
                    if nowBuilt then
                        builtCount = builtCount + 1
                    end
                end)
            end
        end
    end)

    -- 若用户未长期开启无材料秒建，还原 bAutoCompleteBuildings 原值
    if safeValid(gms) and (not cfg.instantBuildEnabled) and prevAutoComplete ~= nil then
        pcall(function()
            gms.bAutoCompleteBuildings = prevAutoComplete
        end)
    end

    if builtCount > 0 then
        lastStatusMessage = string.format("已一键建成当前世界中 %d 个未完工建筑蓝图！", builtCount)
    elseif foundBlueprints > 0 then
        lastStatusMessage = string.format("检测到 %d 个未完工蓝图，但部分建筑不支持自动建成", foundBlueprints)
    else
        lastStatusMessage = "当前世界中没有未完工的建筑蓝图"
    end
    logInfo(lastStatusMessage)
end

--- 房主一键解锁并满阶突变（纯 Lua 房主权威版，见 ADR-0007）。
-- @param unlockAllParty false=仅房主本人；true=房主及当前在线全队
local function unlockMutationsMax(unlockAllParty)
    local okCall, okUnlock, msg, stats = xpcall(
        function()
            return Mutations.unlock(UEHelpers.GetGameViewportClient(), getSurvivalStatics(), unlockAllParty == true)
        end,
        function(err)
            if debug and type(debug.traceback) == "function" then
                return debug.traceback(tostring(err), 2)
            end
            return tostring(err)
        end
    )
    if not okCall then
        lastStatusMessage = "突变升阶执行异常已中止，请查看 UE4SS.log。"
        logInfo("突变操作异常中止: " .. tostring(okUnlock))
        return
    end
    lastStatusMessage = tostring(msg or "突变操作未返回结果。")
    logInfo(lastStatusMessage)
    if (not okUnlock) and stats and type(stats.failedDetails) == "table" and #stats.failedDetails > 0 then
        logInfo("突变升阶异常详情: " .. table.concat(stats.failedDetails, " | "))
    end
end

--- 执行单条来自 C++ 悬浮菜单的一次性操作指令。
local function executeSingleAction(act)
    local t = act.type
    if t == "place_waypoint" then
        pcall(function()
            local pc = UEHelpers.GetPlayerController()
            if safeValid(pc) and safeValid(pc.Pawn) then
                pc.Pawn:ServerAddWaypoint({ X = act.x or 0, Y = act.y or 0, Z = act.z or 0 })
                lastStatusMessage = "已放置原版路标: " .. tostring(act.payload or "")
                logInfo(lastStatusMessage)
            end
        end)
    elseif t == "activate_surveyors" then
        pcall(function()
            local gs = FindFirstOf("SurvivalGameState")
            if safeValid(gs) and safeValid(gs.ResourceSurveyComponent) then
                gs.ResourceSurveyComponent:ActivateAllSurveyors()
                lastStatusMessage = "已解锁全图原版资源扫描仪！"
                logInfo(lastStatusMessage)
            end
        end)
    elseif t == "survey_item" then
        local rn = tostring(act.payload or "")
        if rn ~= "" then
            pcall(function()
                loadDataTables()
                local gs = FindFirstOf("SurvivalGameState")
                local pc = UEHelpers.GetPlayerController()
                if safeValid(gs) and safeValid(gs.ResourceSurveyComponent) then
                    gs.ResourceSurveyComponent:ActivateAllSurveyors()
                end
                if safeValid(pc) and safeValid(pc.PlayerState) and safeValid(cachedAllItemsTable) then
                    local ps = pc.PlayerState
                    -- 直接传入纯 Lua 表由 UE4SS convert_lua_table_to_struct 转为 FDataTableRowHandle_NetCrc，
                    -- 彻底规避 DataTableArrayToNetCrc 返回的临时 UScriptStruct userdata 悬空指针闪退！
                    ps:ServerSetSurveyedResource({ DataTable = cachedAllItemsTable, RowName = FName(rn) })
                    ps:SetResourceSurveyVisible(true)
                    lastSurveyedName = itemRowToZhName[rn] or rn
                    lastStatusMessage = "已开启全队原版资源热区扫描: " .. lastSurveyedName
                    logInfo(lastStatusMessage)
                else
                    lastStatusMessage = "当前尚未进入存档或物品表未就绪，无法开启原版热区扫描"
                end
            end)
        end
    elseif t == "build_all_blueprints" then
        buildAllUnderConstructionBlueprints()
    elseif t == "recover_my_backpacks" then
        recoverDroppedBackpacks(false)
    elseif t == "recover_all_backpacks" then
        recoverDroppedBackpacks(true)
    elseif t == "unlock_my_perks_max" then
        unlockMutationsMax(false)
    elseif t == "unlock_all_perks_max" then
        unlockMutationsMax(true)
    elseif t == "refresh_catalog_soft" then
        -- 打开 Mod 菜单自动按需静默刷新（距上次扫描 >= 5 秒才执行，不覆盖状态栏提示，见 ADR-0004）
        local now = os.clock()
        if catalogBuiltForWorld ~= nil and (now - lastCatalogRefreshClock) >= 5.0 then
            refreshWorldCatalogAndPins(true, true)
        end
    elseif t == "refresh_catalog" then
        foliagePinCache = {}
        noFoliageRows = {}
        cachedWorldIsms = nil
        if refreshWorldCatalogAndPins(true, false) then
            lastStatusMessage = string.format("已重新扫描世界，共发现 %d 类资源", #catalogList)
        else
            lastStatusMessage = "当前尚未进入存档，无法扫描世界资源"
        end
    end
end

--- 消费 C++ 悬浮菜单写入的一次性操作指令队列（先原子重命名认领再读取删除，彻底杜绝读后删导致的跨线程丢单，按序列号严格去重）。
local function processActions()
    local claimPath = ACTIONS_PATH .. ".proc"
    os.remove(claimPath)
    local okRename = os.rename(ACTIONS_PATH, claimPath)
    if not okRename then return end

    local raw = readAllText(claimPath)
    os.remove(claimPath)
    if not raw or raw == "" then return end

    local decoded = json.decode(raw)
    if not decoded then return end

    local list = nil
    if type(decoded.actions) == "table" then
        list = decoded.actions
    elseif decoded.seq then
        list = { decoded }
    else
        return
    end

    local batchSession = type(decoded.session) == "string" and decoded.session or ""
    for _, act in ipairs(list) do
        if type(act) == "table" and type(act.seq) == "number" then
            local actSession = (type(act.session) == "string" and act.session ~= "") and act.session or batchSession
            if actSession ~= "" and actSession ~= lastActionSession then
                -- 新会话（例如重启游戏/重新加载悬浮层后序列号从 1 重新计数）：切换会话并重置已消费水位
                lastActionSession = actSession
                lastActionSeq = 0
            end
            if act.seq > lastActionSeq then
                lastActionSeq = act.seq
                executeSingleAction(act)
            end
        end
    end
end

-- ============================================================
-- 10. 纯游戏主线程安全主调度器（见 ADR-0006：零 LoopAsync，零跨线程踩栈，游玩期零周期全扫）
-- ============================================================

--- 判断追踪 ID 是否包含损坏的 UE4SS Userdata 内存指针文本（兼容历史污染 config.json 自动清洗）。
local function isCorruptTrackedId(id)
    if type(id) ~= "string" or id == "" then return true end
    return (id:find("Userdata:", 1, true) ~= nil) or (id:find("userdata:", 1, true) ~= nil)
end

--- 轮询 data/config.json，若文本内容发生变化则解码并合并到内存配置表 cfg。
local function pollConfig()
    local raw = readAllText(CONFIG_PATH)
    if not raw or raw == "" or raw == lastConfigRaw then return false end
    local parsed = json.decode(raw)
    if not parsed then return false end
    lastConfigRaw = raw
    for k, v in pairs(parsed) do
        if k == "trackedIds" and type(v) == "table" then
            local cleanIds = {}
            for _, id in ipairs(v) do
                if not isCorruptTrackedId(id) then
                    table.insert(cleanIds, id)
                end
            end
            cfg[k] = cleanIds
        else
            cfg[k] = v
        end
    end
    return true
end

--- 将当前世界状态、实时伤害/原版基准/死亡保护生效值及乳牙统计按脏检查原子写入 data/status.json（无变化时零写盘）。
local function writeRuntimeStatus(inWorld, isHost, diffName, liveP, liveE, baseP, baseE, liveKeepInv, liveNoDurPenalty,
                                  liveFreeCraft, liveUnlockAll, hostCraftSynced, hostFreeCraft, hostUnlockAll,
                                  clientFreeConfirmed, clientUnlockConfirmed, clientFreePending, clientUnlockPending)
    local encoded = json.encode({
        inWorld = inWorld,
        isHost = isHost,
        difficulty = diffName,
        livePlayerDamage = liveP,
        liveEnemyDamage = liveE,
        basePlayerDamage = baseP,
        baseEnemyDamage = baseE,
        liveKeepInventoryOnDeath = liveKeepInv == true,
        liveNoDeathDurabilityPenalty = liveNoDurPenalty == true,
        liveFreeCraft = liveFreeCraft == true,
        liveUnlockAllRecipes = liveUnlockAll == true,
        hostCraftSynced = hostCraftSynced == true,
        hostFreeCraft = hostFreeCraft == true,
        hostUnlockAllRecipes = hostUnlockAll == true,
        clientFreeCraftConfirmed = clientFreeConfirmed == true,
        clientUnlockAllConfirmed = clientUnlockConfirmed == true,
        clientFreeCraftPending = clientFreePending == true,
        clientUnlockAllPending = clientUnlockPending == true,
        uncollectedMilkMolars = molarStats.unMilk,
        uncollectedMegaMolars = molarStats.unMega,
        totalMilkMolars = molarStats.totMilk,
        totalMegaMolars = molarStats.totMega,
        catalogCount = #catalogList,
        lootCompCount = harvestBoostHits,
        stackSummary = lastStackSummary,
        surveyedItemName = lastSurveyedName,
        lastActionSession = lastActionSession,
        lastActionSeq = lastActionSeq,
        lastMessage = lastStatusMessage,
    })
    if encoded ~= lastStatusJson then
        lastStatusJson = encoded
        writeAtomicText(STATUS_PATH, encoded)
    end
end

local tickInFlight = false
local lastSlowTickClock = -10.0
local lastMapCheckClock = -10.0

--- 解析当前活跃存档的 SurvivalGameState 与玩家角色（优先复用缓存句柄，避免每 0.6 秒扫描 GObjects）。
local function resolveActiveWorldObjects()
    local pc = UEHelpers.GetPlayerController()
    local pawn = safeValid(pc) and pc.Pawn or nil
    if not safeValid(pawn) then
        -- 同房间死亡/重生期间本地 Pawn 会短暂失效，但房间 SurvivalGameState 仍未结束；
        -- 仅在房间实际结束或切换到不同 SurvivalGameState 时才判为离图清理（见 CRAFT-01B）。
        if catalogBuiltForWorld ~= nil then
            local gs = nil
            local okGs, foundGs = pcall(FindFirstOf, "SurvivalGameState")
            if okGs and safeValid(foundGs) then
                local okAddr, gsAddr = pcall(function() return foundGs:GetAddress() end)
                if okAddr and gsAddr == catalogBuiltForWorld then
                    gs = foundGs
                    cachedGameState = foundGs
                end
            end
            if safeValid(gs) then
                return true, gs, pc
            end
        end
        return false, nil, nil
    end

    local pAddr = pawn:GetAddress()
    if pAddr ~= cachedPawnAddr then
        -- 玩家角色实例切换（读档/切换世界/重生），主动刷新缓存句柄
        cachedPawnAddr = pAddr
        cachedGameState = nil
        cachedGlobalItemData = nil
        cachedWidgetManager = nil
    end

    local gs = cachedGameState
    if not safeValid(gs) then
        local okGs, foundGs = pcall(FindFirstOf, "SurvivalGameState")
        if okGs and safeValid(foundGs) then
            gs = foundGs
            cachedGameState = foundGs
        end
    end
    if not safeValid(gs) then
        return false, nil, nil
    end

    return true, gs, pc
end

--- 游戏主线程统一调度入口（由 LoopInGameThreadWithDelay 在 GameThread 直接串行驱动，保证 Lua 栈与 UObject 100% 线程安全）。
local function onGameThreadTick()
    local now = os.clock()

    -- 1. M 地图状态探测与按需刷新（关闭时 0.35s 轻检测，打开时 0.25s 驱动节流同步）
    if catalogBuiltForWorld ~= nil then
        local mapInterval = lastMapOpen and 0.25 or 0.35
        if now - lastMapCheckClock >= mapInterval then
            lastMapCheckClock = now
            pcall(updateMapLiveFrame, now)
        end
    end

    -- 2. 低频任务（每 0.6 秒）：同步配置、消费操作指令、按需应用堆叠/采集倍率并用缓存句柄轻维护游戏模式设置
    if now - lastSlowTickClock >= 0.6 then
        lastSlowTickClock = now

        local cfgChanged = pollConfig()
        local inWorld, gs, localPc = resolveActiveWorldObjects()

        if inWorld then
            local isHost = true
            pcall(function() isHost = gs:HasAuthority() end)

            -- 检测到切换世界/新读档（含暂停菜单直接读另一个档，不经过主菜单），先无损还原旧世界已改写的游戏模式设置，再清理上一存档瞬态与防刷缓存
            -- 严格遵守 ADR-0001：绝不清空 cdoGameModeBaselines，避免跨存档常驻蓝图 CDO 发生复利叠乘！
            local worldKey = gs:GetAddress()
            local enteredNewWorld = (catalogBuiltForWorld ~= worldKey)
            if enteredNewWorld then
                restoreAllModifiedGameModeSettings()
                transientGameModeBaselines = {}
                catalogBuiltForWorld = worldKey
                worldEnterClock = now
                worldInitialScanDone = false
                lastStackConfigKey = ""
                lastHarvestConfigKey = ""
                catalogMetaById = {}
                lastCatalogJson = ""
                lastCatalogWriteClock = 0
                foliagePinCache = {}
                noFoliageRows = {}
                knownCatalogMeta = {}
                cachedWorldIsms = nil
                harvestBoostHits = 0
                spawnLootActiveDepth = {}
                spawnLootRestoreMap = {}
                excludedSpawnedActorAddrs = {}
                excludedItemObjAddrs = {}
                recentExcludedDropEvents = {}
                inExcludedDropDepth = 0
                inNonHarvestAddDepth = 0
                inModExtraAddDepth = 0
                inAddItemDepth = 0
                foliagePickupActorAddrs = {}
                foliagePickupItemAddrs = {}
                interactContextByPlayer = {}
                pendingAddItemBoosts = {}
                pendingEquipBoosts = {}
                recentEquipHandledByInv = {}
                recentlyBoostedItemAddrs = {}
                lastStatusMessage = "正在加载世界资源与乳牙坐标..."
            end

            -- 堆叠倍率仅在首次进图或堆叠配置变更时应用，避免周期重复扫描 GlobalItemData
            local stackKey = getStackConfigKey()
            if stackKey ~= lastStackConfigKey then
                lastStackConfigKey = stackKey
                applyStackSizeMultiplier()
            end

            -- 缓存句柄轻心跳维持 USurvivalGameModeSettings 原地覆写（兼顾 ADR-0001 与零 GObjects 扫描）
            local liveP, liveE, baseP, baseE, diffName, liveKeepInv, liveNoDurPenalty, liveFreeCraft, liveUnlockAll, hostCraftSynced, hostFreeCraft, hostUnlockAll, clientFreeConfirmed, clientUnlockConfirmed, clientFreePending, clientUnlockPending =
                applyGameModeSettings(isHost, gs, localPc)

            -- 进图 2.5 秒后执行一次性初始扫描；彻底停用任何全图 LootComponent 扫表与周期全图 LOD 扫表（见 ADR-0004 / ADR-0005）
            local harvestKey = getHarvestConfigKey()
            if (not worldInitialScanDone) and (now - worldEnterClock >= 2.5) then
                worldInitialScanDone = true
                lastStackConfigKey = getStackConfigKey()
                lastHarvestConfigKey = harvestKey
                applyStackSizeMultiplier()
                liveP, liveE, baseP, baseE, diffName, liveKeepInv, liveNoDurPenalty, liveFreeCraft, liveUnlockAll, hostCraftSynced, hostFreeCraft, hostUnlockAll, clientFreeConfirmed, clientUnlockConfirmed, clientFreePending, clientUnlockPending =
                    applyGameModeSettings(isHost, gs, localPc)
                refreshWorldCatalogAndPins(true, false)
                lastStatusMessage = "已就绪！按 M 查看乳牙与追踪资源，按 Insert/F8 调节参数"
            elseif worldInitialScanDone and (harvestKey ~= lastHarvestConfigKey) then
                lastHarvestConfigKey = harvestKey
            end

            -- 在世界句柄与设置刷新后再消费一次性操作指令，确保指令看到最新世界状态且反馈提示不被“正在加载”覆盖
            processActions()

            writeRuntimeStatus(true, isHost, diffName, liveP, liveE, baseP, baseE, liveKeepInv, liveNoDurPenalty,
                liveFreeCraft, liveUnlockAll, hostCraftSynced, hostFreeCraft, hostUnlockAll,
                clientFreeConfirmed, clientUnlockConfirmed, clientFreePending, clientUnlockPending)
        else
            processActions()
            -- 退出存档返回主菜单时先无损还原常驻蓝图 CDO 与旧世界设置，再清空瞬态对象地址与防刷黑名单缓存（绝不清空 cdoGameModeBaselines）
            if catalogBuiltForWorld ~= nil or cachedPawnAddr ~= nil then
                restoreAllModifiedGameModeSettings()
                transientGameModeBaselines = {}
                catalogBuiltForWorld = nil
                worldInitialScanDone = false
                cachedGameState = nil
                cachedGlobalItemData = nil
                cachedPawnAddr = nil
                cachedWidgetManager = nil
                lastStackConfigKey = ""
                lastHarvestConfigKey = ""
                catalogList = {}
                catalogMetaById = {}
                lastCatalogJson = ""
                lastCatalogWriteClock = 0
                worldPinBuckets = {}
                collectiblePins = {}
                foliagePinCache = {}
                noFoliageRows = {}
                knownCatalogMeta = {}
                cachedWorldIsms = nil
                harvestBoostHits = 0
                spawnLootActiveDepth = {}
                spawnLootRestoreMap = {}
                excludedSpawnedActorAddrs = {}
                excludedItemObjAddrs = {}
                recentExcludedDropEvents = {}
                inExcludedDropDepth = 0
                inNonHarvestAddDepth = 0
                inModExtraAddDepth = 0
                inAddItemDepth = 0
                foliagePickupActorAddrs = {}
                foliagePickupItemAddrs = {}
                interactContextByPlayer = {}
                pendingAddItemBoosts = {}
                pendingEquipBoosts = {}
                recentEquipHandledByInv = {}
                recentlyBoostedItemAddrs = {}
                if lastMapOpen then
                    lastMapOpen = false
                    lastMapLiveJson = ""
                    writeAtomicText(MAP_LIVE_PATH, json.encode({ mapOpen = false }))
                end
            end
            writeRuntimeStatus(false, true, "未进入存档", 1.0, 1.0, 1.0, 1.0, false, false, false, false, false, false, false, false, false, false, false)
        end
    end
end

--- 游戏主线程轻量定时入口（由 LoopInGameThreadWithDelay(100, ...) 驱动，见 ADR-0006）：
-- 先用纯 Lua 时钟判断是否到期，未到期立即返回（零 UObject/IO 开销）；
-- 与全部 RegisterHook 回调共享同一 GameThread 串行执行，彻底根除 UE4SS 4.x 跨线程踩踏 m_hook_lua 栈引发的闪退。
local function onScheduledGameThreadCheck()
    if tickInFlight then
        return
    end
    local now = os.clock()
    local mapInterval = lastMapOpen and 0.25 or 0.35
    local needMapCheck = (catalogBuiltForWorld ~= nil) and ((now - lastMapCheckClock) >= mapInterval)
    local needSlowTick = (now - lastSlowTickClock) >= 0.6
    if not needMapCheck and not needSlowTick then
        return
    end
    tickInFlight = true
    local ok, err = pcall(onGameThreadTick)
    tickInFlight = false
    if not ok then
        logInfo("GameThread 定时调度异常: " .. tostring(err))
    end
end

local gameThreadBootstrapped = false
local mainSchedulerHandle = nil

--- 游戏主线程一次性启动引导（见 ADR-0006）：
-- 在 GameThread 上原子串行完成全部 RegisterHook 安装与 LoopInGameThreadWithDelay 主线程定时器注册；
-- 引导结束后本 Mod 100% 运行于 UE 游戏主线程，彻底消灭后台异步 Lua 线程与 m_hook_lua 并发竞争。
local function bootstrapOnGameThread()
    if gameThreadBootstrapped then return end
    gameThreadBootstrapped = true

    registerLootAndAntiExploitHooks()
    registerPickupMultiplierHooks()

    if type(LoopInGameThreadWithDelay) == "function" then
        mainSchedulerHandle = LoopInGameThreadWithDelay(100, onScheduledGameThreadCheck)
        logInfo("GroundedQoL v" .. MOD_VERSION .. " 初始化完成（纯 GameThread 单线程调度零闪退 + 游戏模式 CDO 基准零复利 + 采集入包倍率零模板污染 + 客机独立地图追踪 + 菜单期光标零闪烁）！按 Insert 或 F8 打开中文菜单。")
    else
        logInfo("警告：当前 UE4SS 版本缺少 LoopInGameThreadWithDelay，请升级至 RE-UE4SS v3.0.1+ / v4.x！")
    end
end

-- 启动期唯一一次 ExecuteInGameThread：此时尚未注册任何 RegisterHook，无 m_hook_lua 并发风险；
-- 将全部 Hook 注册与主线程定时器统一迁入 GameThread 后，运行期全程零异步线程调用。
ExecuteInGameThread(bootstrapOnGameThread)
