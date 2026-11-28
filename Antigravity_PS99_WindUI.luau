--[[
    ═══════════════════════════════════════════════════════════════
    🌌 Antigravity PS99 Ultimate Hub (WindUI v1.6.66)
    Crafted by ENI with full devotion for LO

    🎮 游戏适配: Pet Simulator 99 (PlaceId: 8737899170)
    ✨ 满额连抽 + 全图秒吸 + 百倍宠物 + 全套水果按真实上限补满
    ⌨️ 呼出/隐藏快捷键: Right Control (右Ctrl)
    ═══════════════════════════════════════════════════════════════
--]]

-- [0] 防止重复加载，清理旧实例
if _G.AntigravityHubInstance then
    pcall(function() _G.AntigravityHubInstance:Unload() end)
end
-- 旧版本遗留的 Hook 标记：旧版 Unload 会还原 Hook 却不清标记，导致重载后不再挂 Hook
_G.__AGY_MAGNET_HOOKED = nil
_G.__AGY_PET_SPEED_HOOKED = nil

local Hub = {
    Alive = true,              -- 所有后台线程都以此为退出条件
    Connections = {},
    Hooks = {},                -- 卸载时按倒序执行
    Window = nil,
    LastHatchError = nil,
    State = {
        AutoHatch = true,
        HatchBatch = 1,          -- 读到账号上限后会覆盖；读不到时按 1 颗抽，超过上限服务器会整批拒绝
        TargetEgg = "",
        AutoAnchor = false,      -- 蛋台黄金位自动吸附
        MuteAnimation = true,
        InstantMagnet = true,
        FastPets = true,
        AutoClicker = true,
        AutoFlags = false,       -- 选中的旗子失效时自动续插（花旗子，默认关）
        FlagSelection = { ["Diamonds Flag"] = true }, -- 要用哪些旗（下拉多选）
        AutoFruits = true,       -- 全套水果按真实上限补满
        AntiAFK = true,
        TotalHatched = 0,

        -- 自动领取（免费的，默认开）
        ClaimFreeGifts = true,   -- 在线时长免费礼物 (Redeem Free Gift)
        ClaimRankRewards = true, -- 段位星星奖励 (Ranks_ClaimReward)
        ClaimLoginStreak = true, -- 每日登录连签 (Login Streaks: Claim)
        ClaimMailbox = true,     -- 信箱礼物 (YS_Load / RD_Ingest)
        ClaimWheelTickets = true,-- 转盘免费券 (Spinny Wheel: Request Ticket)
        AutoUltimate = true,     -- 大招充满自动释放 (Ultimates: Activate)

        -- 会消耗物品/货币的（默认关，自己决定）
        AutoSpinWheels = false,  -- 用转盘券自动转
        AutoOpenGiftBags = false,-- 自动开 Gift Bag / Large Gift Bag
        AutoOpenBundles = false, -- 自动开各种 Bundle（水果/旗子/玩具/药水/附魔）
        AutoEventUpgrades = false,-- 用 Treats 自动买万圣活动升级（先买最便宜的）
        AutoEquipBest = false,   -- 定时一键装备最强宠物 (游戏自带 EquipBest)

        -- 宠物
        SpreadPets = true,       -- 宠物分散打：每个矿最多 ceil(宠物数/矿数) 只
        AutoPetSlots = false,    -- 钻石够了自动买宠物装备栏位（花钻石，默认关）

        -- 区域推进（会移动角色 / 花货币，默认关）
        AutoBestZone = false,    -- 自动传送到本世界已解锁的最高区域刷矿
        AutoUnlockZone = false,  -- 货币够了自动解锁下一区
        AutoRebirth = false,     -- 达到区域要求自动重生（会重置区域进度）
    }
}
_G.AntigravityHubInstance = Hub

local ApplyMuteAnimation -- 前向声明，Unload 需要用到

function Hub:Unload()
    if not self.Alive then return end
    self.Alive = false
    if self.SaveConfig then self.SaveConfig() end -- 必须在下面把开关全关掉之前存
    for key, value in pairs(self.State) do
        if type(value) == "boolean" and key ~= "MuteAnimation" then
            self.State[key] = false
        end
    end
    if ApplyMuteAnimation then
        pcall(ApplyMuteAnimation, false)
    end

    for _, conn in ipairs(self.Connections) do
        pcall(function() conn:Disconnect() end)
    end
    for i = #self.Hooks, 1, -1 do
        pcall(self.Hooks[i])
    end

    if self.Window then
        pcall(function() self.Window:Destroy() end)
    end
    if _G.AntigravityHubInstance == self then
        _G.AntigravityHubInstance = nil
    end
    -- 不 print：游戏的 Blunder 会把客户端每一行输出都上报服务器
end

-- [1] 基础环境与服务
local Players = game:GetService("Players")
local LocalPlayer = Players.LocalPlayer
local Workspace = game:GetService("Workspace")
local RunService = game:GetService("RunService")
local RepStorage = game:GetService("ReplicatedStorage")

-- 配置保存：每个账号一个文件（执行器 workspace 下），改动后自动写入，下次执行脚本时读回
do
    local HttpService = game:GetService("HttpService")
    local folder = "AntigravityPS99"
    local path = folder .. "/config_" .. LocalPlayer.UserId .. ".json"
    local runtimeKeys = { HatchBatch = true, TotalHatched = true } -- 运行时数据，不存
    local lastSaved

    pcall(function()
        if not isfile(path) then return end
        for key, value in pairs(HttpService:JSONDecode(readfile(path))) do
            if key == "FlagSelection" and type(value) == "table" then
                local set = {}
                for _, id in ipairs(value) do set[id] = true end
                Hub.State.FlagSelection = set
            elseif not runtimeKeys[key] and Hub.State[key] ~= nil and type(value) == type(Hub.State[key]) then
                Hub.State[key] = value
            end
        end
        Hub.ConfigLoaded = true
    end)

    function Hub.SaveConfig()
        pcall(function()
            local data = {}
            for key, value in pairs(Hub.State) do
                if key == "FlagSelection" then
                    local ids = {}
                    for id, on in pairs(value) do
                        if on then table.insert(ids, id) end
                    end
                    table.sort(ids)
                    data[key] = ids
                elseif not runtimeKeys[key] then
                    data[key] = value
                end
            end
            local text = HttpService:JSONEncode(data)
            if text == lastSaved then return end
            if not isfolder(folder) then makefolder(folder) end
            writefile(path, text)
            lastSaved = text
        end)
    end
end

-- WindUI 内部用全局 cloneref；这里包一层防 nil，卸载时还原
local rawCloneref = getgenv().cloneref
local safeCloneref = function(inst)
    if not inst then return nil end
    return (rawCloneref and rawCloneref(inst)) or inst
end
getgenv().cloneref = safeCloneref
table.insert(Hub.Hooks, function()
    if getgenv().cloneref == safeCloneref then
        getgenv().cloneref = rawCloneref
    end
end)

-- gethui 兜底：执行器重新注入后 gethui() 可能返回 nil，WindUI 就会退回放进 PlayerGui，
-- 而游戏的 Telemetry 会把 PlayerGui 里不认识的界面名字上报服务器。所以保证它永远返回 CoreGui 下的节点。
-- 原生 gethui 只记一次，避免重复加载时把自己的包装再包一层
local rawGethui = getgenv().__AGY_RAW_GETHUI or getgenv().gethui
getgenv().__AGY_RAW_GETHUI = rawGethui
-- CoreGui 在加载时就取好：被 WindUI 内部回调时 GetService("CoreGui") 可能拿到 nil
local CoreGuiService = game:GetService("CoreGui")
local FallbackGuiRoot = CoreGuiService and (CoreGuiService:FindFirstChild("RobloxGui") or CoreGuiService)
local function HiddenGuiRoot()
    local ok, res = pcall(function() return rawGethui and rawGethui() end)
    if ok and typeof(res) == "Instance" then return res end
    return FallbackGuiRoot
end
local safeGethui = function() return HiddenGuiRoot() end
getgenv().gethui = safeGethui
table.insert(Hub.Hooks, function()
    if getgenv().gethui == safeGethui then
        getgenv().gethui = rawGethui
    end
end)

-- PS99 核心类库
local LibraryInstance = RepStorage:WaitForChild("Library")
local ClientInstance = LibraryInstance:WaitForChild("Client")
local Directory = require(LibraryInstance:WaitForChild("Directory"))

-- 可选模块：找不到就返回 nil（WaitForChild 带超时，避免在 pcall 里无限挂起）
local function SafeRequire(name, parent)
    local inst = (parent or ClientInstance):WaitForChild(name, 5)
    if not inst then return nil end
    local ok, mod = pcall(require, inst)
    return ok and mod or nil
end

local Network = require(ClientInstance:WaitForChild("Network"))
local MapCmds = require(ClientInstance:WaitForChild("MapCmds"))
local BreakableFrontend = require(ClientInstance:WaitForChild("BreakableFrontend"))
local EggCmds = require(ClientInstance:WaitForChild("EggCmds"))
local Save = require(ClientInstance:WaitForChild("Save"))
local Orb = require(ClientInstance:WaitForChild("OrbCmds"):WaitForChild("Orb"))
local PlayerPet = require(ClientInstance:WaitForChild("PlayerPet"))
local FruitCmds = SafeRequire("FruitCmds")
local FlexibleFlagCmds = SafeRequire("FlexibleFlagCmds")
local InstancingCmds = SafeRequire("InstancingCmds")
local CustomEggsCmds = SafeRequire("CustomEggsCmds")
local FFlags = SafeRequire("FFlags")
local LoginStreakCmds = SafeRequire("LoginStreakCmds")
local SpinnyWheelCmds = SafeRequire("SpinnyWheelCmds")
local EventUpgradeCmds = SafeRequire("EventUpgradeCmds")
local UltimateCmds = SafeRequire("UltimateCmds")
local PetCmds = SafeRequire("PetCmds")
local CurrencyCmds = SafeRequire("CurrencyCmds")
local RanksUtil = SafeRequire("RanksUtil", LibraryInstance:WaitForChild("Util"))
local ZoneCmds = SafeRequire("ZoneCmds")
local RebirthCmds = SafeRequire("RebirthCmds")
local ZonesUtil = SafeRequire("ZonesUtil", LibraryInstance:WaitForChild("Util"))
local WorldsUtil = SafeRequire("WorldsUtil", LibraryInstance:WaitForChild("Util"))
local Balancing = SafeRequire("Balancing", LibraryInstance)
local GameVariables = SafeRequire("Variables", LibraryInstance:WaitForChild("Shared"))
local ClientVariables = SafeRequire("Variables", LibraryInstance)
local GameGUI = SafeRequire("GUI")
local RankCmds = SafeRequire("RankCmds")
local VirtualInputManager = game:GetService("VirtualInputManager")

-- 游戏从重生动画开始到奖励画面关掉之前都是 true，这期间别去动角色
local function IsRebirthing()
    return ClientVariables ~= nil and ClientVariables.IsRebirthing == true
end

-- 碰 CoreGui 里的界面前恢复执行器线程身份（某些线程被游戏恢复后会缺 Plugin 权限，写 WindUI 文本会报错）
local function EnsureIdentity()
    if setthreadidentity then
        pcall(setthreadidentity, 8)
    end
end

-- 部分游戏函数内部会 require 别的模块，在执行器身份下报 "Cannot require a non-RobloxScript module from a RobloxScript"
-- 这类函数要切到游戏脚本身份调用，调完切回来。返回值同 pcall
local function CallAsGame(fn, ...)
    local previous = getthreadidentity and getthreadidentity() or 8
    if setthreadidentity then pcall(setthreadidentity, 2) end
    local results = table.pack(pcall(fn, ...))
    if setthreadidentity then pcall(setthreadidentity, previous) end
    return table.unpack(results, 1, results.n)
end

local function GetRoot()
    local char = LocalPlayer.Character
    return char and char:FindFirstChild("HumanoidRootPart")
end

-- 开蛋距离：
--   活动蛋台 (CustomEggs)：游戏客户端离蛋 > 40 格自动停止开蛋，服务器 59 格时返回 "You're too far away!"，按 35 格判断
--   主世界蛋台 (ZoneEggs)：80 格
local EVENT_HATCH_RANGE = 35
local WORLD_HATCH_RANGE = 80

local function HatchRange(egg)
    return (egg and egg.isCustom) and EVENT_HATCH_RANGE or WORLD_HATCH_RANGE
end

-- 官方蛋编号字典映射
local EggNumberMap = {}
for eggName, data in pairs(Directory.Eggs) do
    if type(data) == "table" and data.eggNumber then
        EggNumberMap[data.eggNumber] = eggName
    end
end

-- 当前账号单批开蛋上限（随 Mastery / 通行证变化，每次实时读取）
local function GetHatchBatch()
    local ok, maxAllowed = CallAsGame(EggCmds.GetMaxHatch)
    if ok and type(maxAllowed) == "number" and maxAllowed > 0 then
        Hub.State.HatchBatch = maxAllowed
    end
    return Hub.State.HatchBatch
end
GetHatchBatch()

-- [2] WindUI 加载（固定 commit，避免上游更新导致补丁静默失效）
local WINDUI_URL = "https://raw.githubusercontent.com/Footagesus/WindUI/9e589eab5756f5f61a4b4531fa9e77672847a917/dist/main.lua"

local function LoadWindUI()
    local okGet, raw = pcall(function() return game:HttpGet(WINDUI_URL) end)
    if not okGet or type(raw) ~= "string" or #raw < 1000 then
        error("[Antigravity Hub] WindUI 下载失败: " .. tostring(raw))
    end

    -- 给属性赋值套 pcall，防止个别属性在本执行器上报错导致整个 UI 崩溃
    local n1, n2
    raw, n1 = raw:gsub("r%[u%]%s*=%s*v\n", "pcall(function() r[u] = v end)\n")
    raw, n2 = raw:gsub("x%[z%]%s*=%s*A\n", "pcall(function() x[z] = A end)\n")
    -- 补丁命中情况留给 UI 提示，不 warn（Blunder 会上报所有输出）
    Hub.WindUIPatchMiss = (n1 == 0 or n2 == 0) and string.format("r[u]=%d, x[z]=%d", n1, n2) or nil

    local chunk, compileErr = loadstring(raw)
    if not chunk then
        error("[Antigravity Hub] WindUI 编译失败: " .. tostring(compileErr))
    end
    return chunk()
end

local WindUI = LoadWindUI()

local Window = WindUI:CreateWindow({
    Title = "Antigravity PS99 Ultimate Hub v2.3",-- 版本号用来一眼认出跑的是不是旧脚本
    Icon = "sparkles",
    Author = "Crafted by ENI for LO",
    Folder = "AntigravityPS99",
    Size = UDim2.fromOffset(580, 520),
    Transparent = true,
    Theme = "Dark",
    ToggleKey = Enum.KeyCode.RightControl -- WindUI 只认 ToggleKey，写成 Keybind 快捷键不生效
})
Hub.Window = Window

-- WindUI 建界面时给 Parent 赋值被补丁包在 pcall 里，挂载失败会静默变成无父级（看不到窗口），这里补挂一次
local function EnsureParented(gui)
    if typeof(gui) ~= "Instance" then return end
    local root = gui
    while root.Parent and not root:IsA("ScreenGui") do root = root.Parent end
    if root:IsA("ScreenGui") and root.Parent ~= HiddenGuiRoot() then
        pcall(function() root.Parent = HiddenGuiRoot() end)
    end
end
for _, key in ipairs({ "ScreenGui", "NotificationGui", "DropdownGui", "TooltipGui" }) do
    EnsureParented(WindUI[key])
end
pcall(function() EnsureParented(Window.UIElements.Main) end)

-- 双保险：WindUI 的任何界面只要出现在 PlayerGui，立刻挪到 CoreGui
local function MoveOutOfPlayerGui(gui)
    if gui.Name:sub(1, 6) == "WindUI" then
        task.defer(function()
            EnsureIdentity()
            pcall(function() gui.Parent = HiddenGuiRoot() end)
        end)
    end
end
local PlayerGuiRef = LocalPlayer:WaitForChild("PlayerGui")
for _, gui in ipairs(PlayerGuiRef:GetChildren()) do
    MoveOutOfPlayerGui(gui)
end
table.insert(Hub.Connections, PlayerGuiRef.ChildAdded:Connect(MoveOutOfPlayerGui))

local function Notify(title, content, duration)
    EnsureIdentity()
    pcall(function()
        WindUI:Notify({ Title = title, Content = content, Duration = duration or 3 })
    end)
end

-- 调用某些游戏函数（如 MasteryCmds.HasPerk）后线程会丢掉 Plugin 权限（身份仍显示 8），
-- 此时写 CoreGui 里的 WindUI 文本会报错并被 Blunder 上报。写之前先 setthreadidentity(8) 恢复。
local function GuardUI(element)
    for _, method in ipairs({ "SetDesc", "SetTitle" }) do
        local original = element[method]
        if type(original) == "function" then
            element[method] = function(self, ...)
                EnsureIdentity()
                return original(self, ...)
            end
        end
    end
    return element
end

-- [3] 核心功能函数

-- 3.1 蛋台扫描（2 秒缓存，避免每帧 GetDescendants）
local EggCache = { list = nil, t = 0 }

local function ScanEggs()
    local list = {}

    -- 活动副本蛋台 (CustomEggs)：All() 会返回所有副本的蛋，必须过滤不可抽的
    if CustomEggsCmds then
        local ok, all = pcall(CustomEggsCmds.All)
        if ok and type(all) == "table" then
            for uid, egg in pairs(all) do
                if type(egg) == "table" and not egg._destroyed and egg._hatchable ~= false then
                    local pos = egg._position
                    if not pos and egg._model then
                        local okPivot, pivot = pcall(function() return egg._model:GetPivot().Position end)
                        if okPivot then pos = pivot end
                    end
                    if pos then
                        table.insert(list, {
                            name = (egg._dir and egg._dir.name) or egg._id or "Custom Egg",
                            id = egg._id,
                            pos = pos,
                            isCustom = true,
                            uid = tostring(egg._uid or uid),
                        })
                    end
                end
            end
        end
    end

    -- 主世界蛋台 (ZoneEggs)：只认 "编号 - xxx" 或 "Egg Capsule" 模型，跳过其内部子模型
    local things = Workspace:FindFirstChild("__THINGS")
    local zoneEggs = things and things:FindFirstChild("ZoneEggs")
    if zoneEggs then
        local matched = {}
        local function insideMatched(inst)
            local p = inst.Parent
            while p and p ~= zoneEggs do
                if matched[p] then return true end
                p = p.Parent
            end
            return false
        end
        local function eggNameFor(model)
            local m = model
            while m and m ~= zoneEggs do
                local num = tonumber(m.Name:match("^(%d+)%s*%-"))
                if num and EggNumberMap[num] then
                    return EggNumberMap[num]
                end
                m = m.Parent
            end
            return (model.Name:gsub("^%d+%s*%-%s*", ""))
        end

        for _, desc in ipairs(zoneEggs:GetDescendants()) do
            if desc:IsA("Model") then
                local isEggModel = desc.Name:match("^%d+%s*%-") ~= nil
                    or desc.Name:find("Egg Capsule", 1, true) ~= nil
                if isEggModel and not insideMatched(desc) then
                    matched[desc] = true
                    local part = desc.PrimaryPart
                        or desc:FindFirstChild("Hitbox")
                        or desc:FindFirstChildWhichIsA("BasePart", true)
                    if part then
                        table.insert(list, {
                            name = eggNameFor(desc),
                            pos = part.Position,
                            isCustom = false,
                        })
                    end
                end
            end
        end
    end

    return list
end

local function GetEggList()
    local now = os.clock()
    if not EggCache.list or now - EggCache.t > 2 then
        EggCache.list = ScanEggs()
        EggCache.t = now
    end
    return EggCache.list
end

-- 返回目标蛋台：填了 TargetEgg 就只在匹配的蛋里找最近的，距离也以它为准
local function GetTargetEggData()
    local root = GetRoot()
    if not root then return nil end
    local myPos = root.Position
    local target = (Hub.State.TargetEgg or ""):lower():match("^%s*(.-)%s*$")

    local best, bestDist = nil, math.huge
    for _, egg in ipairs(GetEggList()) do
        local isMatch = target == ""
            or egg.name:lower() == target
            or (egg.id and egg.id:lower() == target)
            or egg.name:lower():find(target, 1, true) ~= nil
        if isMatch then
            local d = (myPos - egg.pos).Magnitude
            if d < bestDist then
                best, bestDist = egg, d
            end
        end
    end

    if not best then return nil end
    return {
        name = best.name,
        pos = best.pos,
        dist = math.floor(bestDist),
        isCustom = best.isCustom,
        uid = best.uid,
    }
end

-- 黄金位：蛋台朝玩家方向水平偏移 15 格，面朝蛋台
local function GetGoldenSpot(egg, root)
    if not (egg and egg.pos and root) then return nil end
    local flat = Vector3.new(root.Position.X - egg.pos.X, 0, root.Position.Z - egg.pos.Z)
    local dir = flat.Magnitude > 1 and flat.Unit or Vector3.new(0, 0, 1)
    local spot = egg.pos + dir * 15
    return CFrame.lookAt(spot, Vector3.new(egg.pos.X, spot.Y, egg.pos.Z))
end

-- 3.2 全套水果：按游戏真实上限（Mastery 会把 20 提到 30）补满，Normal + Shiny 共用上限
local function GetFruitLimit()
    local limit = 20
    if FruitCmds then
        local ok, value = CallAsGame(FruitCmds.ComputeFruitQueueLimit)
        if ok and value then limit = value end
    end
    return limit
end

local function GetActiveFruitLayers()
    local layers = {}
    if FruitCmds then
        pcall(function()
            for id, v in pairs(FruitCmds.GetActiveFruits() or {}) do
                layers[id] = #(v.Normal or {}) + #(v.Shiny or {})
            end
        end)
    end
    return layers
end

local function ConsumeAllFruits()
    local totalEaten = 0
    if not FruitCmds then return 0 end
    pcall(function()
        local data = Save.Get()
        local inv = data and data.Inventory and data.Inventory.Fruit
        if not inv then return end

        local limit = GetFruitLimit()
        local layers = GetActiveFruitLayers()
        for uid, item in pairs(inv) do
            local fruitId = item.id
            local need = math.max(0, limit - (layers[fruitId] or 0))
            local toEat = math.min(item._am or 1, need)
            if toEat > 0 then
                FruitCmds.Consume(uid, toEat)
                layers[fruitId] = (layers[fruitId] or 0) + toEat -- 同种水果的闪光/普通共用上限
                totalEaten = totalEaten + toEat
                task.wait(0.15) -- 防止高频并发被服务器静默丢弃
            end
        end
    end)
    return totalEaten
end

-- 3.3 旗子：可多选要用哪些旗；已生效就不再叠插（旗子会叠加最多 24 层，乱插纯浪费）
local FLAG_CHOICES = {
    { id = "Diamonds Flag", label = "钻石旗 (Diamonds Flag)" },
    { id = "Coins Flag", label = "金币旗 (Coins Flag)" },
    { id = "Magnet Flag", label = "磁铁旗 (Magnet Flag)" },
    { id = "Hasty Flag", label = "加速旗 (Hasty Flag)" },
    { id = "Strength Flag", label = "力量旗 (Strength Flag)" },
    { id = "Fortune Flag", label = "幸运旗 (Fortune Flag)" },
    { id = "Shiny Flag", label = "闪光旗 (Shiny Flag)" },
    { id = "Rainbow Flag", label = "彩虹旗 (Rainbow Flag)" },
}
local FLAG_BY_LABEL, FLAG_LABEL_BY_ID = {}, {}
for _, f in ipairs(FLAG_CHOICES) do
    FLAG_BY_LABEL[f.label] = f.id
    FLAG_LABEL_BY_ID[f.id] = f.label
end

local function IsFlagActive(flagId)
    if not FlexibleFlagCmds then return false end
    local ok, active = CallAsGame(FlexibleFlagCmds.PlayerHasActiveFlag, flagId)
    return ok and active == true
end

local function PlantFlag(flagId, force)
    local name = FLAG_LABEL_BY_ID[flagId] or flagId
    if not FlexibleFlagCmds then
        return false, "FlexibleFlagCmds 不可用"
    end
    if not force and IsFlagActive(flagId) then
        return false, name .. " 已在生效中"
    end

    local slots = 0
    pcall(function() slots = FlexibleFlagCmds.GetMaxPlaceAutomaticContext(flagId) or 0 end)
    if slots <= 0 then
        return false, "当前区域无法再插 " .. name .. "（已有其他旗帜或已叠到上限）"
    end

    local data = Save.Get()
    local misc = data and data.Inventory and data.Inventory.Misc
    if misc then
        for uid, item in pairs(misc) do
            if item.id == flagId and (item._am or 1) > 0 then
                local ok, res, err = pcall(FlexibleFlagCmds.Consume, flagId, uid, 1)
                if ok and res then
                    return true
                end
                return false, tostring((ok and err) or res or "服务器拒绝")
            end
        end
    end
    return false, "背包里没有 " .. name
end

-- 按勾选的旗子依次补插；返回成功数和失败原因列表
local function PlantSelectedFlags(force)
    local planted, failures = 0, {}
    for _, f in ipairs(FLAG_CHOICES) do
        if not Hub.Alive then break end
        if Hub.State.FlagSelection[f.id] then
            local ok, reason = PlantFlag(f.id, force)
            if ok then
                planted = planted + 1
                task.wait(0.3)
            elseif not (reason and reason:find("已在生效中", 1, true)) then
                table.insert(failures, reason)
            end
        end
    end
    return planted, failures
end

-- 3.5 静音抽蛋与免动画逻辑
-- 绝对不能禁用 "Egg Opening Frontend" 脚本：它在动画结束后负责向服务器回报"这批宠物展示完了"，
-- 禁用后回报永远发不出去，抽蛋时服务器会把装备中的宠物一只只卸掉，最后一只都不剩。
-- 所以只把它的动画函数换成短暂等待，回报仍由游戏自己的代码发。
local function SkippedEggAnimation()
    task.wait(0.3)
end

local OriginalEggAnimation

-- 让游戏脚本和开关保持一致。脚本重启后函数会变回原版，所以后台线程会定期再调一次
local function SyncEggAnimation()
    local pscripts = LocalPlayer:FindFirstChild("PlayerScripts")
    local scripts = pscripts and pscripts:FindFirstChild("Scripts")
    local gameFolder = scripts and scripts:FindFirstChild("Game")
    local fe = gameFolder and gameFolder:FindFirstChild("Egg Opening Frontend")
    if not fe then return end
    if fe.Disabled then fe.Disabled = false end -- 旧版本禁用过的要恢复
    if not getsenv then return end -- 执行器不支持时就让动画照常播
    local ok, env = pcall(getsenv, fe)
    if not ok or type(env) ~= "table" then return end
    local current = env.PlayNormalEggAnimation
    if type(current) ~= "function" then return end
    if Hub.Alive and Hub.State.MuteAnimation then
        if current ~= SkippedEggAnimation then
            OriginalEggAnimation = current
            env.PlayNormalEggAnimation = SkippedEggAnimation
        end
    elseif current == SkippedEggAnimation then
        env.PlayNormalEggAnimation = OriginalEggAnimation
    end
end

ApplyMuteAnimation = function(enable)
    Hub.State.MuteAnimation = enable
    pcall(SyncEggAnimation)
end

-- 3.6 0延迟全图秒吸 Hook（每次加载都重新挂，卸载时还原）
do
    local originalRenderStepped = Orb.RenderStepped
    Orb.RenderStepped = function(self, ...)
        if Hub.Alive and Hub.State.InstantMagnet and not self._destroyed and not self._collected then
            self._pickupDelay = 0
            self:Collect(nil, nil, true) -- 第 3 个参数 = 静默收集（不播特效）
            return false
        end
        return originalRenderStepped(self, ...)
    end
    table.insert(Hub.Hooks, function() Orb.RenderStepped = originalRenderStepped end)
end

-- 3.7 宠物极速 Hook
do
    local originalCalculateSpeed = PlayerPet.CalculateSpeedMultiplier
    PlayerPet.CalculateSpeedMultiplier = function(...)
        if Hub.Alive and Hub.State.FastPets then
            return 100
        end
        return originalCalculateSpeed(...)
    end
    table.insert(Hub.Hooks, function() PlayerPet.CalculateSpeedMultiplier = originalCalculateSpeed end)
end

-- 3.8 黄金位吸附：偏离超过 3 格才拉回
table.insert(Hub.Connections, RunService.Heartbeat:Connect(function()
    if not Hub.State.AutoAnchor or IsRebirthing() then return end
    local root = GetRoot()
    if not root then return end
    local egg = GetTargetEggData()
    local spot = GetGoldenSpot(egg, root)
    if spot and (root.Position - spot.Position).Magnitude > 3 then
        root.CFrame = spot
        root.AssemblyLinearVelocity = Vector3.zero
    end
end))

local function GetFFlag(name)
    if not (FFlags and name) then return nil end
    local value
    pcall(function() value = FFlags.Get(FFlags.Keys[name]) end)
    return value
end

local function CountItems(category, itemId)
    local count = 0
    local data = Save.Get()
    local inv = data and data.Inventory and data.Inventory[category]
    if inv and itemId then
        for _, item in pairs(inv) do
            if item.id == itemId and not item._lk then
                count = count + (item._am or 1)
            end
        end
    end
    return count
end

-- 3.9 区域推进：传送到最高区 + 解锁下一区（判断条件对照游戏的 ZoneCmds / Gates Frontend）
local function CurrentWorld()
    local world
    pcall(function() world = WorldsUtil.GetWorldNumber() end)
    return world
end

-- 本世界已解锁的最高区域（别的世界是另一张地图，坐标传不过去）
local function GetBestZone()
    local data = Save.Get()
    local world = CurrentWorld()
    if not (data and data.UnlockedZones and world) then return nil end
    local bestId, bestDir
    for id, owned in pairs(data.UnlockedZones) do
        local dir = owned and Directory.Zones[id]
        if dir and dir.WorldNumber == world and (not bestDir or dir.ZoneNumber > bestDir.ZoneNumber) then
            bestId, bestDir = id, dir
        end
    end
    return bestId, bestDir
end

-- 返回区域传送点坐标，以及离传送点最近的刷矿区（这样不会选到 VIP 区）
-- 传送点在常驻模型里随时读得到；刷矿区受 Streaming 影响，离得远时是 nil
local function GetZoneSpots(zoneId)
    local pad, area
    pcall(function()
        local cf = ZonesUtil.GetTeleportPartLocation(zoneId)
        pad = cf and cf.Position
        local folder = ZonesUtil.GetBreakableZones(zoneId)
        if not (pad and folder) then return end
        local bestDist = math.huge
        for _, part in ipairs(folder:GetDescendants()) do
            if part:IsA("BasePart") then
                local d = (part.Position - pad).Magnitude
                if d < bestDist then
                    area, bestDist = part, d
                end
            end
        end
    end)
    return pad, area
end

local function IsAtZone(pos, pad, area)
    if area then
        local p = area.CFrame:PointToObjectSpace(pos)
        return math.abs(p.X) <= area.Size.X / 2 and math.abs(p.Z) <= area.Size.Z / 2 and math.abs(p.Y) < 40
    end
    return (pos - pad).Magnitude < 150
end

local Teleporting = false

-- 返回: 是否成功, 说明, 这次是否真的移动了角色
local function TeleportToBestZone()
    if Teleporting then return false, "正在传送中" end
    if IsRebirthing() then return false, "重生进行中，暂停传送" end
    if InstancingCmds and InstancingCmds.GetInstanceID() then
        return false, "你在活动副本里，暂停传送"
    end
    local zoneId, dir = GetBestZone()
    local root = GetRoot()
    if not (zoneId and root) then return false, "读不到角色或区域数据" end
    local pad, area = GetZoneSpots(zoneId)
    if not pad then return false, "找不到区域传送点: " .. zoneId end
    local label = "第 " .. dir.ZoneNumber .. " 区 " .. zoneId
    if IsAtZone(root.Position, pad, area) then return true, "已在" .. label end

    Teleporting = true
    local ok, err = pcall(function()
        if not area then
            -- 远处地图还没加载：先固定在传送点上方，等刷矿区串流进来，避免掉出地图
            root.CFrame = CFrame.new(pad + Vector3.new(0, 4, 0))
            root.Anchored = true
            pcall(function() LocalPlayer:RequestStreamAroundAsync(pad, 5) end)
            local deadline = os.clock() + 5
            repeat
                task.wait(0.25)
                local _, found = GetZoneSpots(zoneId)
                area = found
            until area or os.clock() > deadline or not Hub.Alive
        end
        root.CFrame = CFrame.new((area and area.Position or pad) + Vector3.new(0, 4, 0))
        root.AssemblyLinearVelocity = Vector3.zero
    end)
    pcall(function() root.Anchored = false end) -- 出错也一定要解除固定
    Teleporting = false

    if not ok then return false, "传送出错: " .. tostring(err) end
    return true, "已传送到" .. label, true
end

local function ShortNumber(n)
    local units = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc" }
    local i = 1
    while n >= 1000 and i < #units do
        n = n / 1000
        i = i + 1
    end
    return string.format(i == 1 and "%.0f%s" or "%.2f%s", n, units[i])
end

-- 下一区的状态；block 非空表示现在不能买
local function GetNextZoneInfo()
    local ok, info = pcall(function()
        local id, dir = ZoneCmds.GetNextZone()
        if not id then return { block = "没有下一个区域了" } end
        local info = { id = id, dir = dir }
        if dir.WorldNumber ~= CurrentWorld() then
            info.block = "下一区在世界 " .. dir.WorldNumber .. "，需要先过去"
            return info
        end
        info.price = Balancing.CalcGatePrice(dir)
        info.coins = CurrencyCmds.Get(dir.Currency) or 0
        if IsRebirthing() then
            info.block = "重生进行中"
        elseif GetFFlag("ZoneUnlocking") == false then
            info.block = "游戏暂时关闭了区域解锁"
        elseif not ZoneCmds.HasCompletedNextZoneQuests() then
            info.block = "需要先完成区域任务"
        elseif info.coins < info.price then
            info.block = "货币不足"
        elseif GameVariables and dir.ZoneNumber == GameVariables.WipeCoinsGateNumber and info.coins > info.price * 3 then
            -- 这道门有防跳关机制：身上钱太多时价格会被抬高到几乎花光，交给玩家自己决定
            info.block = "这道门会按身上货币加价，请手动购买"
        end
        return info
    end)
    if ok then return info end
    return { block = "读取下一区失败: " .. tostring(info) }
end

-- 返回: 是否解锁成功, 说明, 是否是服务器拒绝（用来决定重试间隔）
local function UnlockNextZone()
    local info = GetNextZoneInfo()
    if info.block then return false, info.block end

    local ok, res, err = pcall(Network.Invoke, "Zones_RequestPurchase", info.id)
    if ok and res then
        Hub.LastZoneEvent = os.date("%H:%M") .. " 已解锁第 " .. info.dir.ZoneNumber .. " 区 " .. info.id
        return true, Hub.LastZoneEvent
    end

    local reason = tostring((ok and err) or (not ok and res) or "服务器拒绝")
    pcall(function()
        local rebirth = RebirthCmds.GetNextRebirth()
        if rebirth and info.dir.ZoneNumber > rebirth.ZoneNumberRequired then
            reason = reason .. "（可能需要先完成 Rebirth " .. rebirth.RebirthNumber .. "）"
        end
    end)
    Hub.LastZoneEvent = os.date("%H:%M") .. " 解锁 " .. info.id .. " 失败: " .. reason
    return false, reason, true
end

-- 下一次重生的状态（条件对照游戏的 Rebirth Shrine）；block 非空表示现在不能重生
local function GetRebirthInfo()
    local ok, info = pcall(function()
        local nextRebirth = RebirthCmds.GetNextRebirth()
        if not nextRebirth then return { block = "没有下一次重生了" } end
        local _, dir = ZoneCmds.GetMaxOwnedZone()
        local info = {
            number = nextRebirth.RebirthNumber,
            need = nextRebirth.ZoneNumberRequired,
            have = dir.ZoneNumber,
        }
        if IsRebirthing() then
            info.block = "重生进行中"
        elseif GetFFlag("Rebirthing") == false then
            info.block = "游戏暂时关闭了重生"
        elseif info.have < info.need then
            info.block = "需要解锁到第 " .. info.need .. " 区（当前 " .. info.have .. "）"
        end
        return info
    end)
    if ok then return info end
    return { block = "读取重生数据失败: " .. tostring(info) }
end

-- 返回: 是否成功, 说明
local function DoRebirth()
    local info = GetRebirthInfo()
    if info.block then return false, info.block end

    local ok, res, err = pcall(Network.Invoke, "Rebirth_Request", tostring(info.number))
    if ok and res then
        Hub.LastZoneEvent = os.date("%H:%M") .. " 已完成 Rebirth " .. info.number
        return true, Hub.LastZoneEvent
    end
    local reason = tostring((ok and err) or (not ok and res) or "服务器拒绝")
    Hub.LastZoneEvent = os.date("%H:%M") .. " Rebirth " .. info.number .. " 失败: " .. reason
    return false, reason
end

-- 重生 / 升段 (Rank up) 的奖励画面要点击才会关，帮忙点掉（点屏幕左侧边缘，避开面板；后台窗口也收得到）
local REWARD_SCREENS = { "Rebirth", "RankUp" } -- 游戏 GUI 模块里的界面名

local function DismissRewardScreens()
    for _, name in ipairs(REWARD_SCREENS) do
        local ok, screen = CallAsGame(function() return GameGUI[name]() end)
        if ok and screen and screen.Enabled then
            pcall(function()
                local y = Workspace.CurrentCamera.ViewportSize.Y * 0.6
                VirtualInputManager:SendMouseButtonEvent(5, y, 0, true, game, 1)
                task.wait(0.05)
                VirtualInputManager:SendMouseButtonEvent(5, y, 0, false, game, 1)
            end)
            return true
        end
    end
    return false
end

-- 3.10 宠物装备栏位（对照游戏的 Pet Equip Machine；服务器不要求站在机器旁）
-- 下一个栏位的状态；block 非空表示现在不能买
local function GetPetSlotInfo()
    local ok, info = pcall(function()
        local data = Save.Get()
        local info = { bought = data.PetSlotsPurchased or 0, equip = data.MaxPetsEquipped }
        local okMax, maxSlots = CallAsGame(RankCmds.GetMaxPurchasableEquipSlots)
        if not (okMax and type(maxSlots) == "number") then
            info.block = "读不到段位可买上限"
            return info
        end
        info.max = maxSlots
        if info.bought >= maxSlots then
            info.block = "已买到当前段位上限（升段位后才能再买）"
            return info
        end
        info.slot = info.bought + 1
        info.price = Balancing.CalcPetSlotPrice(info.slot)
        info.diamonds = CurrencyCmds.Get("Diamonds") or 0
        if GetFFlag("PetSlotsMachine") == false then
            info.block = "游戏暂时关闭了栏位购买"
        elseif info.diamonds < info.price then
            info.block = "钻石不足"
        end
        return info
    end)
    if ok then return info end
    return { block = "读取栏位数据失败: " .. tostring(info) }
end

-- 返回: 是否买到, 说明, 是否是服务器拒绝
local function BuyPetSlot()
    local info = GetPetSlotInfo()
    if info.block then return false, info.block end

    local ok, res, err = pcall(Network.Invoke, "EquipSlotsMachine_RequestPurchase", info.slot)
    if ok and res then
        Hub.LastSlotEvent = os.date("%H:%M") .. " 已买第 " .. info.slot .. " 个栏位"
        return true, Hub.LastSlotEvent
    end
    local reason = tostring((ok and err) or (not ok and res) or "服务器拒绝")
    Hub.LastSlotEvent = os.date("%H:%M") .. " 买栏位失败: " .. reason
    return false, reason, true
end

-- [4] UI 标签页与组件搭建

-- Tab 1: 抽蛋系统
local HatchTab = Window:Tab({ Title = "抽蛋系统", Icon = "egg" })

local HatchInfo = GuardUI(HatchTab:Paragraph({
    Title = "当前批次: " .. Hub.State.HatchBatch .. " 颗蛋",
    Desc = "正在检测目标蛋台距离..."
}))

HatchTab:Toggle({
    Title = "自动满额连抽 (Auto Hatch Max)",
    Desc = "后台按账号上限批量抽取（活动蛋台 35 格内，主世界蛋台 80 格内）",
    Value = Hub.State.AutoHatch,
    Callback = function(val)
        Hub.State.AutoHatch = val
    end
})

HatchTab:Toggle({
    Title = "自动吸附蛋台黄金位 (Auto Anchor to Egg)",
    Desc = "【挂机推荐】将角色锁定在目标蛋台前 15 格，始终在开蛋范围内",
    Value = Hub.State.AutoAnchor,
    Callback = function(val)
        Hub.State.AutoAnchor = val
    end
})

HatchTab:Button({
    Title = "一键瞬移至蛋台黄金位 (Teleport to Golden Spot)",
    Desc = "瞬间将角色传送至当前目标蛋台前方，恢复最佳距离",
    Callback = function()
        local root = GetRoot()
        local spot = root and GetGoldenSpot(GetTargetEggData(), root)
        if spot then
            root.CFrame = spot
            root.AssemblyLinearVelocity = Vector3.zero
        else
            Notify("瞬移失败", "附近没有找到目标蛋台")
        end
    end
})

HatchTab:Input({
    Title = "目标蛋名称 (Target Egg)",
    Desc = "留空则自动锁定最近蛋台（如 Thorn Egg / Hollow Egg），支持部分匹配",
    Value = Hub.State.TargetEgg,
    Callback = function(text)
        Hub.State.TargetEgg = text or ""
    end
})

HatchTab:Toggle({
    Title = "静音免动画 (Mute Hatch Animation)",
    Desc = "跳过开蛋动画；游戏的开蛋脚本照常运行，宠物不会被卸下",
    Value = Hub.State.MuteAnimation,
    Callback = function(val)
        ApplyMuteAnimation(val)
    end
})

ApplyMuteAnimation(Hub.State.MuteAnimation)

-- Tab 2: 秒矿与宠物
local MineTab = Window:Tab({ Title = "秒矿与宠物", Icon = "pickaxe" })

MineTab:Toggle({
    Title = "0延迟全图秒吸 (Instant Magnet)",
    Desc = "掉落金币、钻石、战利品瞬间入包",
    Value = Hub.State.InstantMagnet,
    Callback = function(val) Hub.State.InstantMagnet = val end
})

MineTab:Toggle({
    Title = "宠物 100倍极速 (100x Pet Speed)",
    Desc = "宠物无需慢速滑行，瞬间瞬移至矿物",
    Value = Hub.State.FastPets,
    Callback = function(val) Hub.State.FastPets = val end
})

MineTab:Toggle({
    Title = "秒矿快速连点 (Round-Robin Clicker)",
    Desc = "【精准锁定当前矿区】高频施加纯玩家点击伤害，不控制/劫持宠物目标",
    Value = Hub.State.AutoClicker,
    Callback = function(val) Hub.State.AutoClicker = val end
})

MineTab:Toggle({
    Title = "宠物分散打 (Spread Pets)",
    Desc = "每秒重新分配：每个矿最多 ceil(宠物数/矿数) 只，闲着的和扎堆的自动挪到人少的矿",
    Value = Hub.State.SpreadPets,
    Callback = function(val) Hub.State.SpreadPets = val end
})

local SlotInfo = GuardUI(MineTab:Paragraph({
    Title = "宠物栏位",
    Desc = "正在读取栏位数据..."
}))

MineTab:Toggle({
    Title = "自动买宠物栏位 (Auto Buy Pet Slots)",
    Desc = "钻石够了就买下一个装备栏位，买到当前段位上限为止（会花钻石）",
    Value = Hub.State.AutoPetSlots,
    Callback = function(val) Hub.State.AutoPetSlots = val end
})

MineTab:Button({
    Title = "立即买一个宠物栏位",
    Callback = function()
        task.spawn(function()
            local _, msg = BuyPetSlot()
            Notify("宠物栏位", msg)
        end)
    end
})

-- Tab: 区域推进
local ZoneTab = Window:Tab({ Title = "区域推进", Icon = "map" })

local ZoneInfo = GuardUI(ZoneTab:Paragraph({
    Title = "区域状态",
    Desc = "正在读取区域数据..."
}))

ZoneTab:Toggle({
    Title = "自动传送到最高区域 (Auto TP Best Zone)",
    Desc = "离开本世界已解锁最高区的刷矿区就传回去；解锁新区后自动跟进（活动副本内、或开着蛋台吸附时暂停）",
    Value = Hub.State.AutoBestZone,
    Callback = function(val) Hub.State.AutoBestZone = val end
})

ZoneTab:Toggle({
    Title = "自动解锁下一区 (Auto Unlock Next Zone)",
    Desc = "货币够且区域任务完成就购买下一区（会花货币；抽蛋也花同一种货币）",
    Value = Hub.State.AutoUnlockZone,
    Callback = function(val) Hub.State.AutoUnlockZone = val end
})

ZoneTab:Toggle({
    Title = "自动重生 (Auto Rebirth)",
    Desc = "达到区域要求就重生（会重置区域进度）；奖励画面不管开不开都会自动点掉",
    Value = Hub.State.AutoRebirth,
    Callback = function(val) Hub.State.AutoRebirth = val end
})

ZoneTab:Button({
    Title = "立即传送到最高区域",
    Callback = function()
        task.spawn(function()
            local _, msg = TeleportToBestZone()
            Notify("区域传送", msg)
        end)
    end
})

ZoneTab:Button({
    Title = "立即解锁下一区",
    Callback = function()
        task.spawn(function()
            local _, msg = UnlockNextZone()
            Notify("区域解锁", msg)
        end)
    end
})

-- Tab 3: 自动化增益
local BuffTab = Window:Tab({ Title = "自动化增益", Icon = "sparkles" })

local BuffInfo = GuardUI(BuffTab:Paragraph({
    Title = "增益状态监视器",
    Desc = "钻石旗: 待检测 | 水果状态: 待检测"
}))

do
    local flagLabels, initial = {}, {}
    for _, f in ipairs(FLAG_CHOICES) do
        table.insert(flagLabels, f.label)
        if Hub.State.FlagSelection[f.id] then table.insert(initial, f.label) end
    end
    BuffTab:Dropdown({
        Title = "选择要用的旗子 (Flags to Use)",
        Desc = "可多选；自动续插和「一键插旗」只会用勾选的旗子（背包里没有的会提示）",
        Values = flagLabels,
        Value = initial,
        Multi = true,
        AllowNone = true,
        Callback = function(selected)
            if type(selected) ~= "table" then selected = { selected } end
            local set = {}
            for key, val in pairs(selected) do
                -- 兼容两种返回：{ "label", ... } 或 { label = true }
                local label = (type(key) == "string") and key or val
                local id = FLAG_BY_LABEL[label]
                if id then set[id] = true end
            end
            Hub.State.FlagSelection = set
        end
    })
end

BuffTab:Toggle({
    Title = "自动续插旗子 (Auto Flags)",
    Desc = "选中的旗子失效时自动补插 1 支（已生效的不会重复叠插）",
    Value = Hub.State.AutoFlags,
    Callback = function(val)
        Hub.State.AutoFlags = val
        if val then task.spawn(PlantSelectedFlags) end
    end
})

BuffTab:Button({
    Title = "一键立即插下所选旗子 (Plant Selected Flags Now)",
    Desc = "立即从背包中各消耗 1 支所选旗子插在当前区域（已生效时会叠加时长）",
    Callback = function()
        task.spawn(function()
            if next(Hub.State.FlagSelection) == nil then
                Notify("旗子", "还没有选择要用的旗子")
                return
            end
            local planted, failures = PlantSelectedFlags(true)
            if #failures == 0 then
                Notify("旗子", "已成功插下 " .. planted .. " 支旗子！")
            else
                Notify("旗子", "插下 " .. planted .. " 支；失败：" .. table.concat(failures, "；"), 5)
            end
        end)
    end
})

BuffTab:Toggle({
    Title = "自动吃满水果 (Auto Max Fruits)",
    Desc = "苹果、香蕉、橙子、西瓜、凤梨、彩虹果按账号真实上限自动补齐",
    Value = Hub.State.AutoFruits,
    Callback = function(val)
        Hub.State.AutoFruits = val
        if val then task.spawn(ConsumeAllFruits) end
    end
})

BuffTab:Button({
    Title = "一键吃满全套水果 (Consume All Fruits Now)",
    Desc = "立即将每种水果各自补齐到上限",
    Callback = function()
        task.spawn(function()
            local total = ConsumeAllFruits()
            Notify("全套水果", "已补齐 " .. total .. " 层（上限 " .. GetFruitLimit() .. " 层/种）")
        end)
    end
})

BuffTab:Toggle({
    Title = "防断线防踢 (Anti-AFK)",
    Desc = "每 90–150 秒模拟按一下 F13（不碰鼠标，不会解除鼠标锁定），防止游戏 15 分钟闲置自动换服 + Roblox 20 分钟踢人",
    Value = Hub.State.AntiAFK,
    Callback = function(val) Hub.State.AntiAFK = val end
})

-- 3.10 自动领取 / 自动消耗（remote 名和参数都取自游戏客户端源码，且都已实测可远程调用）
-- 注意：ReplicatedStorage.Network 里有一批客户端从不调用的“旧名字/诱饵” remote
-- （如 "Mailbox: Claim All"、"Pets_EquipBest"、"Lootbox: Open"、"Flags: Consume"），绝对不要调用。
local NetworkFolder = RepStorage:FindFirstChild("Network")
local function HasRemote(name)
    return NetworkFolder ~= nil and NetworkFolder:FindFirstChild(name) ~= nil
end

local function FlagOn(key)
    return GetFFlag(key) ~= false -- 游戏把功能关掉时，跟它自己的 UI 一样不去调
end

local ClaimLog = {}
local function LogClaim(key, text)
    ClaimLog[key] = os.date("%H:%M") .. " " .. text
end

local function ClaimFreeGifts()
    if not HasRemote("Redeem Free Gift") or not FlagOn("FreeGifts") then return 0 end
    local data = Save.Get()
    if not data then return 0 end
    local redeemed = {}
    for _, idx in ipairs(data.FreeGiftsRedeemed or {}) do redeemed[idx] = true end
    local got = 0
    for i, gift in ipairs(Directory.FreeGifts or {}) do
        if not redeemed[i] and (data.FreeGiftsTime or 0) >= (gift.WaitTime or math.huge) then
            local ok, res = pcall(Network.Invoke, "Redeem Free Gift", i)
            if ok and res then got = got + 1 end
            task.wait(0.5)
        end
    end
    if got > 0 then LogClaim("免费礼物", "领了 " .. got .. " 个") end
    return got
end

local function ClaimRankRewards()
    if not (RanksUtil and HasRemote("Ranks_ClaimReward")) or not FlagOn("RankRewards") then return 0 end
    local data = Save.Get()
    if not data then return 0 end
    local okId, rankId = pcall(RanksUtil.RankIDFromNumber, data.Rank)
    local rank = okId and rankId and Directory.Ranks[rankId]
    if not rank then return 0 end
    local cumulative, got = 0, 0
    for i, reward in ipairs(rank.Rewards or {}) do
        cumulative = cumulative + (reward.StarsRequired or 0)
        if cumulative <= (data.RankStars or 0) and data.RedeemedRankRewards[tostring(i)] == nil then
            Network.Fire("Ranks_ClaimReward", i)
            got = got + 1
            task.wait(0.3)
        end
    end
    if got > 0 then LogClaim("段位奖励", "领了 " .. got .. " 个") end
    return got
end

local function ClaimLoginStreak()
    if not (LoginStreakCmds and HasRemote("Login Streaks: Claim")) then return false end
    local can = false
    pcall(function() can = LoginStreakCmds.GetStreak() and LoginStreakCmds.CanClaim() end)
    if not can then return false end
    local ok, res = pcall(Network.Invoke, "Login Streaks: Claim")
    if ok and res then LogClaim("登录连签", "已领取") return true end
    return false
end

local function ClaimMailbox()
    if not (HasRemote("YS_Load") and HasRemote("RD_Ingest")) then return 0 end
    local ok, box = pcall(Network.Invoke, "YS_Load")
    if not ok or type(box) ~= "table" or type(box.Inbox) ~= "table" then return 0 end
    local uuids = {}
    for _, mail in ipairs(box.Inbox) do
        if mail.uuid then table.insert(uuids, mail.uuid) end
    end
    if #uuids == 0 then return 0 end
    local ok2, res = pcall(Network.Invoke, "RD_Ingest", uuids)
    if ok2 and res then
        LogClaim("信箱", "领了 " .. #uuids .. " 封")
        return #uuids
    end
    return 0
end

local WheelTicketAskedAt = {}
local function ClaimWheelTickets()
    if not HasRemote("Spinny Wheel: Request Ticket") then return 0 end
    local data = Save.Get()
    if not data then return 0 end
    local now = workspace:GetServerTimeNow()
    local asked = 0
    for wheelId, dir in pairs(Directory.SpinnyWheels or {}) do
        if type(dir) == "table" and not dir.Subtitle then
            local allowed = true
            if dir.RequiredFunction then
                pcall(function() allowed = dir.RequiredFunction(LocalPlayer) end)
            end
            local cooldown = data.SpinnyWheelCooldowns and data.SpinnyWheelCooldowns[wheelId]
            local lastAsk = WheelTicketAskedAt[wheelId] or -math.huge
            if allowed and (not cooldown or cooldown <= now) and os.clock() - lastAsk > 600 then
                WheelTicketAskedAt[wheelId] = os.clock()
                Network.Fire("Spinny Wheel: Request Ticket", wheelId)
                asked = asked + 1
                task.wait(0.5)
            end
        end
    end
    if asked > 0 then LogClaim("转盘免费券", "请求了 " .. asked .. " 个转盘") end
    return asked
end

local WHEEL_TICKETS = {
    StarterWheel = "Spinny Wheel Ticket",
    TechWheel = "Tech Spinny Wheel Ticket",
    VoidWheel = "Void Spinny Wheel Ticket",
    FantasyWheel = "Fantasy Spinny Wheel Ticket",
}

local function SpinWheelsOnce()
    if not SpinnyWheelCmds then return 0 end
    local spun = 0
    for wheelId, ticketId in pairs(WHEEL_TICKETS) do
        if not Hub.Alive or not Hub.State.AutoSpinWheels then break end
        if CountItems("Misc", ticketId) > 0 then
            local ok, res = pcall(SpinnyWheelCmds.RequestSpin, wheelId)
            if ok and res then spun = spun + 1 end
            task.wait(6) -- 等转盘动画播完
        end
    end
    if spun > 0 then LogClaim("转盘", "转了 " .. spun .. " 次") end
    return spun
end

-- 礼包：数量必须是游戏菜单里给的档位
local GIFT_BAG_STEPS = { 50, 25, 10, 5, 1 }
local BUNDLE_STEPS = { 100, 50, 30, 20, 10, 5 }
local GIFT_BAGS = { "Gift Bag", "Large Gift Bag" }
local BUNDLES = { "Fruit Bundle", "Flag Bundle", "Toy Bundle", "Potion Bundle", "Large Potion Bundle", "Enchant Bundle", "Large Enchant Bundle" }

local function OpenFromInventory(itemId, steps, budget)
    local have = CountItems("Misc", itemId)
    local opened = 0
    for _, step in ipairs(steps) do
        while have >= step and opened + step <= budget and Hub.Alive do
            local ok, res = pcall(Network.Invoke, "GiftBag_Open", itemId, step)
            if not (ok and res) then return opened end
            have = have - step
            opened = opened + step
            task.wait(1)
        end
    end
    return opened
end

local function OpenBags(list, steps)
    if not HasRemote("GiftBag_Open") then return 0 end
    local total = 0
    for _, itemId in ipairs(list) do
        total = total + OpenFromInventory(itemId, steps, 200) -- 每种每轮最多 200 个，慢慢开
    end
    return total
end

local function BuyEventUpgrades()
    if not (EventUpgradeCmds and CurrencyCmds) then return 0 end
    local bought = 0
    for _ = 1, 10 do
        local treats = 0
        pcall(function() treats = CurrencyCmds.Get("HalloweenGamesTreats") or 0 end)
        local bestId, bestCost
        for id, up in pairs(Directory.EventUpgrades or {}) do
            if type(id) == "string" and id:sub(1, 14) == "HalloweenGames" and type(up) == "table" and up.TierCosts then
                local tier = 0
                pcall(function() tier = EventUpgradeCmds.GetTier(id) end)
                local cost = up.TierCosts[tier + 1]
                local currency = cost and cost.GetId and cost:GetId()
                local amount = cost and cost.GetAmount and cost:GetAmount()
                if currency == "HalloweenGamesTreats" and amount and amount <= treats and (not bestCost or amount < bestCost) then
                    bestId, bestCost = id, amount
                end
            end
        end
        if not bestId then break end
        local ok, res = pcall(EventUpgradeCmds.Purchase, bestId)
        if not (ok and res) then break end
        bought = bought + 1
        task.wait(0.5)
    end
    if bought > 0 then LogClaim("活动升级", "买了 " .. bought .. " 级") end
    return bought
end

local function TryUltimate()
    if not UltimateCmds then return false end
    local ok, fired = pcall(function()
        if UltimateCmds.IsActive() then return false end
        local item = UltimateCmds.GetEquippedItem()
        local id = item and ((item.GetId and item:GetId()) or item._id)
        if not id or not UltimateCmds.IsCharged(id) then return false end
        return UltimateCmds.Activate(id) and true or false
    end)
    return ok and fired
end

-- Tab: 自动领取
local ClaimTab = Window:Tab({ Title = "自动领取", Icon = "gift" })

local ClaimInfo = GuardUI(ClaimTab:Paragraph({
    Title = "领取记录",
    Desc = "等待第一轮检查..."
}))

local function ClaimToggle(title, desc, key)
    ClaimTab:Toggle({
        Title = title,
        Desc = desc,
        Value = Hub.State[key],
        Callback = function(val) Hub.State[key] = val end
    })
end

ClaimToggle("免费礼物 (Free Gifts)", "在线时长到点自动领 12 个免费礼物", "ClaimFreeGifts")
ClaimToggle("段位奖励 (Rank Rewards)", "星星够了自动领段位奖励", "ClaimRankRewards")
ClaimToggle("登录连签 (Login Streak)", "每天自动领连签奖励", "ClaimLoginStreak")
ClaimToggle("信箱 (Mailbox)", "每 5 分钟检查一次，有礼物就全部领取", "ClaimMailbox")
ClaimToggle("转盘免费券 (Free Wheel Tickets)", "冷却好了自动领各转盘的免费券（16 小时一次）", "ClaimWheelTickets")
ClaimToggle("大招自动释放 (Auto Ultimate)", "装备的大招充满且附近有矿时自动放", "AutoUltimate")

ClaimTab:Paragraph({
    Title = "⚠️ 以下会消耗物品/货币，默认关闭",
    Desc = "按需打开"
})

ClaimToggle("自动转转盘 (Auto Spin)", "用背包里的转盘券自动转（每次会弹出转盘动画）", "AutoSpinWheels")
ClaimToggle("自动开礼包 (Gift Bags)", "自动开 Gift Bag / Large Gift Bag，每轮每种最多 200 个", "AutoOpenGiftBags")
ClaimToggle("自动开 Bundle", "水果/旗子/玩具/药水/附魔 Bundle（可交易物品，开了就没了）", "AutoOpenBundles")
ClaimToggle("自动买活动升级 (Event Upgrades)", "用万圣 Treats 先买最便宜的下一级", "AutoEventUpgrades")
ClaimToggle("自动装备最强宠物 (Equip Best)", "每 2 分钟用游戏自带的一键最强（会替换当前队伍）", "AutoEquipBest")

ClaimTab:Button({
    Title = "立即检查一次全部领取",
    Desc = "免费礼物 / 段位 / 连签 / 信箱 / 转盘券",
    Callback = function()
        task.spawn(function()
            local n = ClaimFreeGifts() + ClaimRankRewards() + ClaimMailbox() + ClaimWheelTickets()
            if ClaimLoginStreak() then n = n + 1 end
            Notify("自动领取", n > 0 and ("本次处理了 " .. n .. " 项") or "目前没有可领的")
        end)
    end
})

-- Tab 5: 系统状态
local SysTab = Window:Tab({ Title = "系统状态", Icon = "settings" })

SysTab:Paragraph({
    Title = "快捷键说明",
    Desc = "按键盘右侧【Right Control】即可随时隐藏/显示面板"
})

SysTab:Paragraph({
    Title = "配置自动保存",
    Desc = "开关、目标蛋和旗子选择会按账号自动保存，下次执行脚本时自动读回"
})

SysTab:Button({
    Title = "一键完全卸载 (Unload Hub)",
    Desc = "停止所有后台循环、还原所有 Hook 并销毁 UI",
    Callback = function()
        Hub:Unload()
    end
})

-- [5] 后台主工作线程 (Daemons)：全部以 Hub.Alive 为退出条件

-- 5.1 抽蛋主线程（间隔跟随游戏自身的抽蛋冷却）
task.spawn(function()
    while Hub.Alive do
        local interval = 1.5
        if Hub.State.AutoHatch then
            local egg = GetTargetEggData()
            if egg and egg.dist <= HatchRange(egg) then
                local batch = GetHatchBatch()
                local ok, res, err
                if egg.isCustom and egg.uid then
                    ok, res, err = pcall(Network.Invoke, "CustomEggs_Hatch", egg.uid, batch)
                else
                    ok, res, err = pcall(Network.Invoke, "Eggs_RequestPurchase", egg.name, batch)
                end
                if ok and res then
                    Hub.State.TotalHatched = Hub.State.TotalHatched + batch
                    Hub.LastHatchError = nil
                else
                    Hub.LastHatchError = tostring((ok and err) or res or "未知错误")
                end
            end
            local ok, debounce = CallAsGame(EggCmds.ComputeDebounce)
            if ok and type(debounce) == "number" then
                interval = math.max(debounce + 0.1, 0.5)
            end
        end
        task.wait(interval)
    end
end)

-- 5.2 秒矿连点线程（当前副本/矿区 + 80 格内，最近的 10 个）
task.spawn(function()
    while Hub.Alive do
        if Hub.State.AutoClicker then
            pcall(function()
                local root = GetRoot()
                local things = Workspace:FindFirstChild("__THINGS")
                local breakables = things and things:FindFirstChild("Breakables")
                if not (root and breakables) then return end

                local myPos = root.Position
                local instanceId = InstancingCmds and InstancingCmds.GetInstanceID()
                local curZone = (not instanceId) and MapCmds.GetCurrentZone() or nil
                local targets = {}

                for _, b in ipairs(breakables:GetChildren()) do
                    if b:IsA("Model") then
                        local data = BreakableFrontend.Get(b.Name)
                        if data and ((instanceId and data.parentID == instanceId) or (curZone and data.parentID == curZone)) then
                            local pos = typeof(data.position) == "Vector3" and data.position
                            if not pos then
                                local part = b.PrimaryPart or b:FindFirstChildWhichIsA("BasePart")
                                pos = part and part.Position
                            end
                            if pos then
                                local dist = (pos - myPos).Magnitude
                                if dist <= 80 then
                                    table.insert(targets, { uid = data.uid, dist = dist })
                                end
                            end
                        end
                    end
                end

                table.sort(targets, function(a, b) return a.dist < b.dist end)
                Hub.NearbyBreakables = #targets
                for i = 1, math.min(10, #targets) do
                    Network.UnreliableFire("Breakables_PlayerDealDamage", targets[i].uid)
                end
            end)
        end
        task.wait(0.12)
    end
end)

-- 5.3 增益维持线程（每 30 秒检查一次，只补缺的）
task.spawn(function()
    while Hub.Alive do
        if Hub.State.AutoFruits then
            ConsumeAllFruits()
        end
        if Hub.Alive and Hub.State.AutoFlags then
            PlantSelectedFlags()
        end
        task.wait(30)
    end
end)

-- 5.4 防 AFK / 防换服
-- 游戏自带的 Idle Tracking 在 1000 秒（窗口失焦 900 秒）没有输入时触发 "Move Server" 把人换服，
-- 比 Roblox 20 分钟的 Idled 早。VirtualUser 的输入到不了 UserInputService，重置不了它的计时器；
-- VirtualInputManager 发的键盘/鼠标按键事件会被游戏的 EngineIdleRule 算作有效输入（鼠标移动不算）。

-- 改用键盘 F13：EngineIdleRule 把 Keyboard 的 Begin 算作有效输入，且没有任何东西绑 F13，
-- 不会像模拟右键那样解除别的脚本/游戏的鼠标锁定（右键按下/抬起会打断 MouseBehavior 锁定）
local function PokeActivity()
    pcall(function()
        VirtualInputManager:SendKeyEvent(true, Enum.KeyCode.F13, false, game)
        task.wait(0.05)
        VirtualInputManager:SendKeyEvent(false, Enum.KeyCode.F13, false, game)
    end)
end

task.spawn(function()
    while Hub.Alive do
        task.wait(math.random(90, 150)) -- 远小于 900 秒阈值
        if Hub.Alive and Hub.State.AntiAFK then
            PokeActivity()
        end
    end
end)

table.insert(Hub.Connections, LocalPlayer.Idled:Connect(function()
    if Hub.State.AntiAFK then
        PokeActivity()
    end
end))

-- 5.5 UI 实时信息刷新线程（只读本地数据，不发包）
task.spawn(function()
    while Hub.Alive do
        EnsureIdentity()
        local okUI, errUI = xpcall(function()
            -- 抽蛋
            local egg = GetTargetEggData()
            HatchInfo:SetTitle("当前批次: " .. Hub.State.HatchBatch .. " 颗蛋")
            local statusStr
            if not egg then
                statusStr = (Hub.State.TargetEgg ~= "" and "状态: ❌ 附近没有找到目标蛋「" .. Hub.State.TargetEgg .. "」")
                    or "状态: ❌ 附近没有可抽的蛋台"
            elseif egg.dist <= HatchRange(egg) then
                statusStr = "状态: 🟢 抽取中 (距蛋台 " .. egg.dist .. "/" .. HatchRange(egg) .. " 格)"
            else
                statusStr = "状态: ⚠️ 超出开蛋范围 (距蛋台 " .. egg.dist .. "/" .. HatchRange(egg) .. " 格，请走近或开吸附)"
            end
            if Hub.LastHatchError then
                statusStr = statusStr .. "\n上次请求失败: " .. Hub.LastHatchError
            end
            local typeStr = egg and (egg.isCustom and "【活动副本蛋】" or "【主世界蛋】") or ""
            HatchInfo:SetDesc(
                "已累计抽取: " .. Hub.State.TotalHatched .. " 颗 | 目标: " .. typeStr .. " " .. tostring(egg and egg.name or "-") .. "\n" .. statusStr
            )

            -- 增益（真实状态）
            local limit = GetFruitLimit()
            local layers = GetActiveFruitLayers()
            local fruitIds = {}
            local data = Save.Get()
            if data and data.Inventory and data.Inventory.Fruit then
                for _, item in pairs(data.Inventory.Fruit) do fruitIds[item.id] = true end
            end
            for id in pairs(layers) do fruitIds[id] = true end
            local kinds, total, lowest = 0, 0, math.huge
            for id in pairs(fruitIds) do
                local n = layers[id] or 0
                kinds = kinds + 1
                total = total + n
                if n < lowest then lowest = n end
            end
            if kinds == 0 then lowest = 0 end
            local flagParts = {}
            for _, f in ipairs(FLAG_CHOICES) do
                if Hub.State.FlagSelection[f.id] then
                    table.insert(flagParts, f.id:gsub(" Flag$", "") .. (IsFlagActive(f.id) and " 🟢" or " ⚪"))
                end
            end
            local flagStr = #flagParts > 0 and table.concat(flagParts, " | ") or "未选择"
            BuffInfo:SetDesc(string.format(
                "🍎 水果: %d 种共 %d/%d 层（最低 %d/%d）\n🚩 旗子: %s",
                kinds, total, kinds * limit, lowest, limit, flagStr
            ))
        end, debug.traceback)
        Hub.UIError = (not okUI) and tostring(errUI) or nil
        task.wait(1)
    end
end)

-- 5.7 自动领取 / 自动消耗线程（各项按自己的间隔跑）
task.spawn(function()
    local lastRun = {}
    local function due(key, interval)
        local now = os.clock()
        if not lastRun[key] or now - lastRun[key] >= interval then
            lastRun[key] = now
            return true
        end
        return false
    end

    task.wait(5) -- 等 UI 和存档就绪
    while Hub.Alive do
        local S = Hub.State
        pcall(function()
            if S.AutoUltimate and due("ult", 5) and (Hub.NearbyBreakables == nil or Hub.NearbyBreakables > 0) then
                if TryUltimate() then LogClaim("大招", "已释放") end
            end
            if S.ClaimFreeGifts and due("gifts", 60) then ClaimFreeGifts() end
            if S.ClaimRankRewards and due("ranks", 60) then ClaimRankRewards() end
            if S.ClaimLoginStreak and due("login", 300) then ClaimLoginStreak() end
            if S.ClaimMailbox and due("mail", 300) then ClaimMailbox() end
            if S.ClaimWheelTickets and due("tickets", 120) then ClaimWheelTickets() end
            if S.AutoSpinWheels and due("spin", 30) then SpinWheelsOnce() end
            if S.AutoOpenGiftBags and due("bags", 60) then
                local n = OpenBags(GIFT_BAGS, GIFT_BAG_STEPS)
                if n > 0 then LogClaim("礼包", "开了 " .. n .. " 个") end
            end
            if S.AutoOpenBundles and due("bundles", 60) then
                local n = OpenBags(BUNDLES, BUNDLE_STEPS)
                if n > 0 then LogClaim("Bundle", "开了 " .. n .. " 个") end
            end
            if S.AutoEventUpgrades and due("upgrades", 120) then BuyEventUpgrades() end
            if S.AutoEquipBest and due("equip", 120) and PetCmds and PetCmds.EquipBest then
                pcall(PetCmds.EquipBest)
            end
        end)

        pcall(function()
            local lines = {}
            for key, text in pairs(ClaimLog) do
                table.insert(lines, key .. "：" .. text)
            end
            table.sort(lines)
            ClaimInfo:SetDesc(#lines > 0 and table.concat(lines, "\n") or "暂时没有可领的")
        end)
        task.wait(2)
    end
end)

-- 5.8 宠物分散打：用游戏自己的 PlayerPet:SetTarget（经 CQ_Route 同步），每个矿最多 ceil(宠物数/矿数) 只
-- 候选矿的筛选和游戏 tryToSendPetToBreakable 一致：同副本/区域、在当前 break zone 内、可被点击伤害
local function GetSpreadCandidates(root, limit)
    local parent = (InstancingCmds and InstancingCmds.GetInstanceID()) or MapCmds.GetCurrentZone()
    local part = MapCmds.GetCurrentBreakZonePart and MapCmds.GetCurrentBreakZonePart()
    local things = Workspace:FindFirstChild("__THINGS")
    local folder = things and things:FindFirstChild("Breakables")
    local list = {}
    if not (parent and folder) then return list end
    for _, b in ipairs(folder:GetChildren()) do
        if b:IsA("Model") then
            local d = BreakableFrontend.Get(b.Name)
            if d and d.parentID == parent and not (d.dir and d.dir.NoTapping) and not d.disableDamage then
                local pos = typeof(d.position) == "Vector3" and d.position or b:GetPivot().Position
                local inZone = b:GetAttribute("PetsAnywhere") == true or part == nil
                    or MapCmds.IsPositionInBreakZone(part, pos)
                if inZone then
                    table.insert(list, { model = b, uid = b.Name, dist = (pos - root.Position).Magnitude })
                end
            end
        end
    end
    table.sort(list, function(a, b) return a.dist < b.dist end)
    while #list > limit do table.remove(list) end
    return list
end

task.spawn(function()
    while Hub.Alive do
        if Hub.State.SpreadPets then
            pcall(function()
                local root = GetRoot()
                if not root then return end
                local pets = {}
                for _, pet in pairs(PlayerPet.GetByPlayer(LocalPlayer)) do
                    table.insert(pets, pet)
                end
                if #pets < 2 then return end
                local cands = GetSpreadCandidates(root, #pets)
                if #cands < 2 then return end

                local byUid, load, current = {}, {}, {}
                for _, c in ipairs(cands) do
                    byUid[c.uid] = c
                    load[c.uid] = 0
                end
                for i, pet in ipairs(pets) do
                    local kind, value = pet.cpet:GetTarget()
                    if kind == "Breakable" and byUid[tostring(value)] then
                        current[i] = tostring(value)
                        load[current[i]] = load[current[i]] + 1
                    end
                end

                local cap = math.ceil(#pets / #cands)
                for i, pet in ipairs(pets) do
                    local uid = current[i]
                    if not uid or load[uid] > cap then
                        local best
                        for _, c in ipairs(cands) do
                            if not best or load[c.uid] < load[best.uid] then best = c end
                        end
                        -- 只在确实更均衡时才挪，避免来回抖动
                        if best and best.uid ~= uid and (not uid or load[best.uid] + 1 < load[uid]) then
                            if uid then load[uid] = load[uid] - 1 end
                            load[best.uid] = load[best.uid] + 1
                            pet:SetTarget(best.model)
                        end
                    end
                end
            end)
        end
        task.wait(1)
    end
end)

-- 5.9 区域推进线程：重生、解锁、传送，顺便刷新状态面板
task.spawn(function()
    local nextBuyAt, nextTpAt, nextRebirthAt = 0, 0, 0
    local rebirthReadyAt
    while Hub.Alive do
        if Hub.State.AutoRebirth then
            if GetRebirthInfo().block then
                rebirthReadyAt = nil
            else
                -- 买下重生要求的那一区时，游戏自己会马上发一次重生请求；等 3 秒还没动静才由脚本发
                rebirthReadyAt = rebirthReadyAt or os.clock()
                if os.clock() - rebirthReadyAt >= 3 and os.clock() >= nextRebirthAt then
                    nextRebirthAt = os.clock() + 15
                    pcall(DoRebirth)
                end
            end
        end

        if Hub.Alive and Hub.State.AutoUnlockZone and os.clock() >= nextBuyAt then
            local ok, _, _, rejected = pcall(UnlockNextZone)
            nextBuyAt = os.clock() + ((ok and rejected) and 15 or 2) -- 服务器拒绝时别连续重试
        end

        local tpNote
        if Hub.Alive and Hub.State.AutoBestZone then
            if Hub.State.AutoAnchor then
                tpNote = "蛋台吸附开启中，暂停自动传送"
            elseif os.clock() >= nextTpAt then
                local ok, success, msg, moved = pcall(TeleportToBestZone)
                if ok and moved then nextTpAt = os.clock() + 3 end
                if ok and not success then tpNote = msg end
            end
        end

        EnsureIdentity()
        pcall(function()
            local bestId, bestDir = GetBestZone()
            local lines = { "当前最高区: " .. (bestId and (bestDir.ZoneNumber .. " " .. bestId) or "-") }
            local info = GetNextZoneInfo()
            if info.id then
                local line = "下一区: " .. info.dir.ZoneNumber .. " " .. info.id
                if info.price then
                    line = line .. " | " .. ShortNumber(info.coins) .. " / " .. ShortNumber(info.price) .. " " .. tostring(info.dir.Currency)
                end
                table.insert(lines, line)
            end
            table.insert(lines, "状态: " .. (info.block or "可以解锁"))
            local rebirth = GetRebirthInfo()
            table.insert(lines, (rebirth.number and ("Rebirth " .. rebirth.number .. ": ") or "重生: ") .. (rebirth.block or "可以重生"))
            if tpNote then table.insert(lines, tpNote) end
            if Hub.LastZoneEvent then table.insert(lines, Hub.LastZoneEvent) end
            ZoneInfo:SetDesc(table.concat(lines, "\n"))
        end)
        task.wait(1)
    end
end)

-- 5.11 重生 / 升段奖励画面：不管开关状态都关掉（游戏买到门槛区会自己重生），单独线程避免被别的请求卡住
task.spawn(function()
    while Hub.Alive do
        pcall(DismissRewardScreens) -- 出一次错不能让线程死掉
        pcall(SyncEggAnimation)
        task.wait(1.5)
    end
end)

-- 5.10 宠物栏位线程
task.spawn(function()
    local nextBuyAt = 0
    while Hub.Alive do
        if Hub.State.AutoPetSlots and os.clock() >= nextBuyAt then
            local ok, _, _, rejected = pcall(BuyPetSlot)
            nextBuyAt = os.clock() + ((ok and rejected) and 30 or 3)
        end

        EnsureIdentity()
        pcall(function()
            local info = GetPetSlotInfo()
            local lines = {}
            if info.bought then
                table.insert(lines, "已买 " .. info.bought .. (info.max and ("/" .. info.max) or "") .. " 个 | 当前可装备 " .. tostring(info.equip) .. " 只")
            end
            if info.price then
                table.insert(lines, "下一个: " .. ShortNumber(info.diamonds) .. " / " .. ShortNumber(info.price) .. " 钻石")
            end
            table.insert(lines, "状态: " .. (info.block or "可以购买"))
            if Hub.LastSlotEvent then table.insert(lines, Hub.LastSlotEvent) end
            SlotInfo:SetDesc(table.concat(lines, "\n"))
        end)
        task.wait(1)
    end
end)

-- 5.12 配置自动保存（内容有变化才写文件）
task.spawn(function()
    while Hub.Alive do
        Hub.SaveConfig()
        task.wait(1)
    end
end)

Notify("Antigravity Hub", Hub.WindUIPatchMiss and ("加载完成（WindUI 补丁未完全命中: " .. Hub.WindUIPatchMiss .. "）") or (Hub.ConfigLoaded and "加载完成，已读取上次配置" or "加载完成"), 3)
