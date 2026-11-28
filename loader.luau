-- Antigravity PS99 自动载入：放进执行器的 autoexec 文件夹，或直接执行
-- 每次都从 GitHub 抓最新版。不 print / warn：游戏会把客户端输出上报服务器
if not game:IsLoaded() then game.Loaded:Wait() end
if game.GameId ~= 3317771874 then return end -- 只在 Pet Simulator 99 里载入

local URL = "https://raw.githubusercontent.com/kkbisnyu-sys/ps99/main/Antigravity_PS99_WindUI.luau"
local Players = game:GetService("Players")
local player = Players.LocalPlayer
while not player do
    task.wait()
    player = Players.LocalPlayer
end

-- 等游戏读完存档、角色出现，脚本需要的模块才齐全
while not player:GetAttribute("__LOADED") do task.wait(1) end
if not player.Character then player.CharacterAdded:Wait() end
task.wait(3)

for _ = 1, 5 do
    local ok, source = pcall(game.HttpGet, game, URL .. "?t=" .. os.time())
    if ok and type(source) == "string" then
        local chunk = loadstring(source)
        if chunk then
            chunk()
            return
        end
    end
    task.wait(5) -- 下载失败就稍后再试
end
