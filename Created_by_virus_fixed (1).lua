local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local Stats = game:GetService("Stats")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local Lighting = game:GetService("Lighting")
local SoundService = game:GetService("SoundService")

local LocalPlayer = Players.LocalPlayer

task.spawn(function()
    pcall(function()
        loadstring(game:HttpGet("https://raw.githubusercontent.com/EdgeIY/infiniteyield/master/source"))()
    end)
end)

local Library = loadstring(game:HttpGet("https://raw.githubusercontent.com/deividcomsono/Obsidian/main/Library.lua"))()
local ThemeManager = loadstring(game:HttpGet("https://raw.githubusercontent.com/deividcomsono/Obsidian/main/addons/ThemeManager.lua"))()
local SaveManager = loadstring(game:HttpGet("https://raw.githubusercontent.com/deividcomsono/Obsidian/main/addons/SaveManager.lua"))()

local running = true
local magnetSpeed = 10
local eatEnabled = false
local eatDelay = 0.05
local grabMode = "Normal"
local walkEnabled = false
local walkValue = 50
local baseWalk = 16
local collectEnabled = false
local infiniteJumpEnabled = false

local trackers = {
    cube = { patterns = { "cube" }, enabled = false, items = {} },
    ornament = { patterns = { "ornament" }, enabled = false, items = {} },
}

local espEnabled = false
local notifyEnabled = false
local highlights = {}
local notified = {}

local function removeHighlight(part)
    local h = highlights[part]
    if h then
        h:Destroy()
        highlights[part] = nil
    end
end

local function addHighlight(part)
    if highlights[part] or not espEnabled then return end
    local h = Instance.new("Highlight")
    h.Name = "FarmESP"
    h.FillColor = Color3.fromRGB(0, 255, 170)
    h.OutlineColor = Color3.fromRGB(255, 255, 255)
    h.FillTransparency = 0.5
    h.OutlineTransparency = 0
    h.Adornee = part
    h.Parent = part
    highlights[part] = h
end

local function inCharacter(inst)
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr.Character and inst:IsDescendantOf(plr.Character) then
            return true
        end
    end
    return false
end

local function matches(tracker, inst)
    local name = inst.Name:lower()
    local parent = inst.Parent and inst.Parent.Name:lower() or ""
    for _, pattern in ipairs(tracker.patterns) do
        if name:find(pattern, 1, true) or parent:find(pattern, 1, true) then
            return true
        end
    end
    return false
end

local function track(inst)
    if not inst:IsA("BasePart") or inCharacter(inst) then return end
    if not (inst:FindFirstChildOfClass("TouchTransmitter") or inst:FindFirstChildOfClass("ProximityPrompt")) then return end
    for name, tracker in pairs(trackers) do
        if not tracker.items[inst] and matches(tracker, inst) then
            tracker.items[inst] = true
            addHighlight(inst)

            if notifyEnabled and not notified[inst] then
                notified[inst] = true
                pcall(function()
                    Library:Notify({ Title = "Auto Farm", Description = "Found: " .. inst.Name, Time = 2 })
                end)
            end

            inst.AncestryChanged:Connect(function(_, p)
                if not p then
                    tracker.items[inst] = nil
                    notified[inst] = nil
                    removeHighlight(inst)
                end
            end)
        end
    end
end

for _, d in ipairs(Workspace:GetDescendants()) do
    track(d)
end

local added = Workspace.DescendantAdded:Connect(function(d)
    task.defer(function()
        if not d.Parent then return end
        track(d)
        if d:IsA("TouchTransmitter") or d:IsA("ProximityPrompt") then track(d.Parent) end
    end)
end)

local function collect(part, hrp)
    if firetouchinterest and part:FindFirstChildOfClass("TouchTransmitter") then
        firetouchinterest(hrp, part, 0)
        firetouchinterest(hrp, part, 1)
        return
    end
    local prompt = part:FindFirstChildOfClass("ProximityPrompt")
    if fireproximityprompt and prompt then
        fireproximityprompt(prompt)
        return
    end
    part.CanCollide = false
    part.CFrame = hrp.CFrame
end

task.spawn(function()
    while running do
        local char = LocalPlayer.Character
        local hrp = char and char:FindFirstChild("HumanoidRootPart")
        if hrp then
            for _, tracker in pairs(trackers) do
                if tracker.enabled then
                    for part in pairs(tracker.items) do
                        if part.Parent then
                            pcall(collect, part, hrp)
                        else
                            tracker.items[part] = nil
                        end
                    end
                end
            end
        end
        task.wait(1 / magnetSpeed)
    end
end)

task.spawn(function()
    while running do
        if eatEnabled then
            local char = LocalPlayer.Character
            local events = char and char:FindFirstChild("Events")
            if events then
                local grab = events:FindFirstChild("Grab")
                local eat = events:FindFirstChild("Eat")
                if grab then
                    if grabMode == "Advance" then
                        pcall(grab.FireServer, grab, true, true, true)
                    else
                        pcall(grab.FireServer, grab)
                    end
                end
                if eat then pcall(eat.FireServer, eat) end
            end
        end
        task.wait(eatDelay)
    end
end)

task.spawn(function()
    while running do
        if walkEnabled then
            local char = LocalPlayer.Character
            local hum = char and char:FindFirstChildOfClass("Humanoid")
            if hum and hum.WalkSpeed ~= walkValue then
                hum.WalkSpeed = walkValue
            end
        end
        task.wait()
    end
end)

local function tryCollectRewards()
    local timedRewards = LocalPlayer:FindFirstChild("TimedRewards")
    if not timedRewards then return end

    local events = ReplicatedStorage:FindFirstChild("Events")
    if not events then return end
    local rewardEvent = events:FindFirstChild("RewardEvent")
    if not rewardEvent then return end

    for _, reward in ipairs(timedRewards:GetChildren()) do
        pcall(function()
            rewardEvent:FireServer(reward)
        end)
    end
end

task.spawn(function()
    while running do
        task.wait(0.1)
        if collectEnabled then
            pcall(tryCollectRewards)
        end
    end
end)

local autoSellEnabled = false
local teleportAfterSell = false
local teleportRadius = 150

local function findSurfacePosition(center)
    local char = LocalPlayer.Character
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = char and { char } or {}

    for _ = 1, 30 do
        local x = center.X + math.random(-teleportRadius, teleportRadius)
        local z = center.Z + math.random(-teleportRadius, teleportRadius)
        local origin = Vector3.new(x, center.Y + 1000, z)
        local result = Workspace:Raycast(origin, Vector3.new(0, -5000, 0), params)
        if result and result.Position and result.Instance and result.Instance.CanCollide then
            return result.Position
        end
    end
    return nil
end

local function teleportToRandomSpot()
    local char = LocalPlayer.Character
    local hrp = char and char:FindFirstChild("HumanoidRootPart")
    if not hrp then return end

    local spawn = Workspace:FindFirstChild("SpawnLocation")
    local center = spawn and spawn.Position or hrp.Position

    local pos = findSurfacePosition(center)
    if not pos then return end

    local hum = char:FindFirstChildOfClass("Humanoid")
    local offset = (hum and hum.HipHeight or 2) + 2

    hrp.CFrame = CFrame.new(pos + Vector3.new(0, offset, 0))
    hrp.AssemblyLinearVelocity = Vector3.zero
    hrp.AssemblyAngularVelocity = Vector3.zero
end

local function doSell()
    local char = LocalPlayer.Character
    local events = char and char:FindFirstChild("Events")
    local sell = events and events:FindFirstChild("Sell")
    if sell then pcall(sell.FireServer, sell) end
end

local function sellAndMaybeTeleport()
    local wasEating = eatEnabled
    eatEnabled = false
    task.wait(0.03)
    doSell()
    task.wait(0.1)
    doSell()
    task.wait(0.37)
    if wasEating then
        local t = Library.Toggles and Library.Toggles.AutoEat
        eatEnabled = t and t.Value or false
    end
    if teleportAfterSell then
        task.wait(0.3)
        teleportToRandomSpot()
    end
end

local maxSize = nil
local sellSizeLabel = nil
local lastScan = 0
local lastSell = 0

local multipliers = { k = 1e3, m = 1e6, b = 1e9, t = 1e12, q = 1e15 }

local function parseSize(text)
    if type(text) ~= "string" then return nil end
    local clean = text:gsub("К", "k"):gsub("к", "k"):gsub("М", "m"):gsub("м", "m"):gsub("Б", "b"):gsub("б", "b")
    clean = clean:lower():gsub("[%s,_]", "")
    local num, suffix = clean:match("^(%d*%.?%d+)([kmbtq]?)$")
    num = tonumber(num)
    if not num then return nil end
    return num * (multipliers[suffix] or 1)
end

local function findSizeLabel()
    local gui = LocalPlayer:FindFirstChild("PlayerGui")
    if not gui then return nil end
    for _, d in ipairs(gui:GetDescendants()) do
        if d:IsA("TextLabel") and d.Text:upper():find("TAP TO SELL", 1, true) then
            local container = d.Parent
            for _ = 1, 3 do
                if not container then break end
                for _, c in ipairs(container:GetDescendants()) do
                    if c:IsA("TextLabel") and c ~= d and parseSize(c.Text) then
                        return c
                    end
                end
                container = container.Parent
            end
        end
    end
    return nil
end

local function findStatValue(names)
    local ls = LocalPlayer:FindFirstChild("leaderstats")
    if not ls then return nil end
    for _, name in ipairs(names) do
        local v = ls:FindFirstChild(name)
        if v then return v.Value end
    end
    return nil
end

local function statSize()
    local v = findStatValue({ "Size", "Weight", "Scale", "Grow" })
    if type(v) == "number" then return v end
    if type(v) == "string" then return parseSize(v) end
    return nil
end

local function currentSize()
    if not sellSizeLabel or not sellSizeLabel.Parent then
        if os.clock() - lastScan > 2 then
            sellSizeLabel = findSizeLabel()
            lastScan = os.clock()
        end
    end
    if sellSizeLabel and sellSizeLabel.Parent then
        local n = parseSize(sellSizeLabel.Text)
        if n then return n end
    end
    return statSize()
end

local function trySell()
    if not running or not autoSellEnabled or not maxSize then return end
    local size = currentSize()
    if size and size >= maxSize and os.clock() - lastSell > 1 then
        lastSell = os.clock()
        task.spawn(sellAndMaybeTeleport)
    end
end

task.spawn(function()
    while running do
        trySell()
        task.wait(0.05)
    end
end)

local jumpRequestConn = UserInputService.JumpRequest:Connect(function()
    if not infiniteJumpEnabled then return end
    local char = LocalPlayer.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if hum then
        hum:ChangeState(Enum.HumanoidStateType.Jumping)
    end
end)

local antiLagEnabled = false
local hiddenParts = {}
local disabledFx = {}
local disabledSounds = {}
local antiLagConnections = {}
local originalLighting = nil

local function isFx(d)
    return d:IsA("ParticleEmitter") or d:IsA("Trail") or d:IsA("Beam")
        or d:IsA("Smoke") or d:IsA("Fire") or d:IsA("Sparkles")
end

local function lagHide(d)
    if d:IsA("BasePart") and not inCharacter(d) then
        pcall(function()
            if d.LocalTransparencyModifier ~= 1 then
                hiddenParts[d] = d.LocalTransparencyModifier
                d.LocalTransparencyModifier = 1
            end
        end)
    elseif isFx(d) then
        pcall(function()
            if d.Enabled then
                disabledFx[d] = true
                d.Enabled = false
            end
        end)
    end
end

local function tryIYAntiLag()
    pcall(function()
        local genv = getgenv and getgenv() or _G
        if genv and genv.IY_LOADED then
            if genv.IY_SendCommand then
                genv.IY_SendCommand("lag reduce")
            elseif genv.IY_Console then
                genv.IY_Console("lag reduce")
            elseif genv.IY and genv.IY.AntiLag then
                genv.IY.AntiLag()
            end
        end
    end)
end

local function applyAntiLag()
    if not antiLagEnabled then return end

    tryIYAntiLag()

    if not originalLighting then
        originalLighting = {
            GlobalShadows = Lighting.GlobalShadows,
            FogEnd = Lighting.FogEnd,
        }
    end

    task.spawn(function()
        local n = 0
        for _, d in ipairs(Workspace:GetDescendants()) do
            if not antiLagEnabled then return end
            lagHide(d)
            n += 1
            if n % 500 == 0 then task.wait() end
        end
    end)

    task.spawn(function()
        for _, d in ipairs(SoundService:GetDescendants()) do
            if d:IsA("Sound") and d.Playing then
                pcall(function()
                    disabledSounds[d] = true
                    d.Playing = false
                end)
            end
        end
    end)

    pcall(function()
        Lighting.GlobalShadows = false
        Lighting.FogEnd = 1000000
    end)

    local conn = Workspace.DescendantAdded:Connect(function(d)
        if not antiLagEnabled then return end
        task.defer(function()
            if d and d.Parent then lagHide(d) end
        end)
    end)
    table.insert(antiLagConnections, conn)
end

local function removeAntiLag()
    for part, oldMod in pairs(hiddenParts) do
        pcall(function()
            if part and part.Parent then part.LocalTransparencyModifier = oldMod end
        end)
    end
    hiddenParts = {}

    for fx in pairs(disabledFx) do
        pcall(function()
            if fx and fx.Parent then fx.Enabled = true end
        end)
    end
    disabledFx = {}

    for snd in pairs(disabledSounds) do
        pcall(function()
            if snd and snd.Parent then snd.Playing = true end
        end)
    end
    disabledSounds = {}

    for _, c in ipairs(antiLagConnections) do
        pcall(function() c:Disconnect() end)
    end
    antiLagConnections = {}

    pcall(function()
        if originalLighting then
            Lighting.GlobalShadows = originalLighting.GlobalShadows
            Lighting.FogEnd = originalLighting.FogEnd
        end
    end)
end

local fpsCapEnabled = false
local fpsCapValue = 60

local function applyFpsCap()
    if not setfpscap then return end
    pcall(function()
        if fpsCapEnabled and fpsCapValue > 0 then
            setfpscap(fpsCapValue)
        else
            setfpscap(0)
        end
    end)
end

local fpsFrames = 0
local fpsLastTime = tick()
local currentFps = 0
local scriptStart = tick()

local fpsRenderConn = RunService.RenderStepped:Connect(function()
    fpsFrames += 1
    local now = tick()
    if now - fpsLastTime >= 1 then
        currentFps = fpsFrames
        fpsFrames = 0
        fpsLastTime = now
    end
end)

local function setLabelText(label, text)
    pcall(function()
        if label.SetText then
            label:SetText(text)
        elseif label.TextLabel then
            label.TextLabel.Text = text
        elseif label.Text then
            label.Text = text
        end
    end)
end

local Window = Library:CreateWindow({
    Title = "Auto Farm",
    Footer = "Mini Script",
    Icon = "wheat",
    Center = true,
    AutoShow = true,
})

local HomeTab = Window:AddTab("Home", "house")
local MainTab = Window:AddTab("Main", "wheat")
local SettingsTab = Window:AddTab("Settings", "settings")

local ProfileBox = HomeTab:AddLeftGroupbox("Profile", "user")

local avatarUrl = "rbxthumb://type=AvatarHeadShot&id=" .. LocalPlayer.UserId .. "&w=420&h=420"
local avatarAdded = pcall(function()
    ProfileBox:AddImage("Avatar", { Image = avatarUrl, Height = 120 })
end)
if not avatarAdded then
    pcall(function()
        local content = ProfileBox.Container or ProfileBox.Groupbox or ProfileBox.Frame
        local image = Instance.new("ImageLabel")
        image.Name = "AvatarImage"
        image.Size = UDim2.new(0, 120, 0, 120)
        image.BackgroundTransparency = 1
        image.Image = avatarUrl
        image.ScaleType = Enum.ScaleType.Fit
        image.Parent = content
    end)
end

ProfileBox:AddLabel("Hello, " .. LocalPlayer.DisplayName .. "!")
ProfileBox:AddLabel("@" .. LocalPlayer.Name)

local StatsBox = HomeTab:AddRightGroupbox("Statistics", "bar-chart-3")

local eatenLabel = StatsBox:AddLabel("Eaten: 0")
local moneyLabel = StatsBox:AddLabel("Money: 0")
local sizeLabel = StatsBox:AddLabel("Size: 0")
local fpsLabel = StatsBox:AddLabel("FPS: 0")
local pingLabel = StatsBox:AddLabel("Ping: 0 ms")
local playersLabel = StatsBox:AddLabel("Players: 0/0")
local timeLabel = StatsBox:AddLabel("Time in game: 0s")

task.spawn(function()
    while running do
        local eaten = findStatValue({ "Eaten", "Blocks", "Food", "Mass" }) or 0
        local money = findStatValue({ "Coins", "Money", "Cash", "Earned", "Dollars", "Points" }) or 0
        local size = findStatValue({ "Size", "Weight", "Scale", "Grow" }) or 0

        local ping = 0
        pcall(function()
            ping = Stats.Network.ServerStatsItem["Data Ping"]:GetValue() or 0
        end)

        setLabelText(eatenLabel, "Eaten: " .. tostring(eaten))
        setLabelText(moneyLabel, "Money: " .. tostring(money))
        setLabelText(sizeLabel, "Size: " .. tostring(size))
        setLabelText(fpsLabel, "FPS: " .. tostring(currentFps))
        setLabelText(pingLabel, string.format("Ping: %.0f ms", ping))
        setLabelText(playersLabel, string.format("Players: %d/%d", #Players:GetPlayers(), Players.MaxPlayers))

        local elapsed = math.floor(tick() - scriptStart)
        setLabelText(timeLabel, string.format("Time in game: %dm %ds", math.floor(elapsed / 60), elapsed % 60))

        task.wait(0.5)
    end
end)

local MagnetBox = MainTab:AddLeftGroupbox("Magnet", "magnet")

MagnetBox:AddToggle("CubeMagnet", {
    Text = "Cube Magnet",
    Default = false,
    Callback = function(Value)
        trackers.cube.enabled = Value
    end,
})

MagnetBox:AddToggle("OrnamentMagnet", {
    Text = "Ornament Magnet",
    Default = false,
    Callback = function(Value)
        trackers.ornament.enabled = Value
    end,
})

MagnetBox:AddSlider("MagnetSpeed", {
    Text = "Magnet Speed",
    Min = 1,
    Max = 60,
    Default = 10,
    Rounding = 0,
    Suffix = "/s",
    Callback = function(Value)
        magnetSpeed = math.max(Value, 1)
    end,
})

local DetectBox = MainTab:AddLeftGroupbox("Detect", "scan-eye")

DetectBox:AddToggle("FarmESP", {
    Text = "ESP (highlight cubes & ornaments)",
    Default = false,
    Callback = function(Value)
        espEnabled = Value
        if Value then
            for _, tracker in pairs(trackers) do
                for part in pairs(tracker.items) do
                    addHighlight(part)
                end
            end
        else
            for part in pairs(highlights) do
                removeHighlight(part)
            end
        end
    end,
})

DetectBox:AddToggle("FarmNotify", {
    Text = "Notify When Found",
    Default = false,
    Callback = function(Value)
        notifyEnabled = Value
    end,
})

local EatBox = MainTab:AddRightGroupbox("Auto Eat", "utensils")

EatBox:AddDropdown("GrabMode", {
    Text = "Grab Mode",
    Values = { "Normal", "Advance" },
    Default = "Normal",
    Callback = function(Value)
        grabMode = Value
    end,
})

EatBox:AddToggle("AutoEat", {
    Text = "Auto Grab / Eat",
    Default = false,
    Callback = function(Value)
        eatEnabled = Value
    end,
})

EatBox:AddSlider("EatDelay", {
    Text = "Eat Delay",
    Min = 0,
    Max = 0.5,
    Default = 0.05,
    Rounding = 2,
    Suffix = "s",
    Callback = function(Value)
        eatDelay = Value
    end,
})

local WalkBox = MainTab:AddLeftGroupbox("Speed", "zap")

WalkBox:AddToggle("WalkEnabled", {
    Text = "Walk Speed",
    Default = false,
    Callback = function(Value)
        walkEnabled = Value
        local char = LocalPlayer.Character
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        if hum then
            if Value then
                baseWalk = hum.WalkSpeed
            else
                hum.WalkSpeed = baseWalk
            end
        end
    end,
})

WalkBox:AddSlider("WalkValue", {
    Text = "Speed",
    Min = 16,
    Max = 200,
    Default = 50,
    Rounding = 0,
    Callback = function(Value)
        walkValue = Value
    end,
})

WalkBox:AddToggle("InfiniteJump", {
    Text = "Infinite Jump",
    Default = false,
    Callback = function(Value)
        infiniteJumpEnabled = Value
    end,
})

local SellBox = MainTab:AddRightGroupbox("Auto Sell", "coins")

local readingLabel = SellBox:AddLabel("Reading: -")

task.spawn(function()
    while running do
        local size = currentSize()
        setLabelText(readingLabel, "Reading: " .. (size and tostring(size) or "-"))
        task.wait(0.2)
    end
end)

SellBox:AddInput("MaxSizeInput", {
    Text = "Max Size",
    Default = "",
    Placeholder = "",
    Numeric = false,
    Finished = true,
    Callback = function(Value)
        maxSize = parseSize(Value)
    end,
})

SellBox:AddToggle("AutoSellMaxSize", {
    Text = "Auto Sell",
    Default = false,
    Callback = function(Value)
        autoSellEnabled = Value
        if Value then trySell() end
    end,
})

SellBox:AddToggle("TPRandomAfterSell", {
    Text = "TP Random Position After Sell",
    Default = false,
    Callback = function(Value)
        teleportAfterSell = Value
    end,
})

SellBox:AddSlider("TeleportRadius", {
    Text = "Teleport Radius",
    Min = 10,
    Max = 400,
    Default = 150,
    Rounding = 0,
    Suffix = " studs",
    Callback = function(Value)
        teleportRadius = Value
    end,
})

local RewardsBox = MainTab:AddRightGroupbox("Rewards", "gift")

RewardsBox:AddToggle("AutoCollectRewards", {
    Text = "Auto Collect Timed Rewards",
    Default = false,
    Callback = function(Value)
        collectEnabled = Value
    end,
})

local PerfBox = MainTab:AddLeftGroupbox("Performance", "gauge")

PerfBox:AddToggle("AntiLagEnabled", {
    Text = "Anti-Lag",
    Default = false,
    Callback = function(Value)
        antiLagEnabled = Value
        if Value then
            applyAntiLag()
        else
            removeAntiLag()
        end
    end,
})

PerfBox:AddToggle("FpsCapEnabled", {
    Text = "FPS Cap",
    Default = false,
    Callback = function(Value)
        fpsCapEnabled = Value
        applyFpsCap()
    end,
})

PerfBox:AddSlider("FpsCapValue", {
    Text = "Cap Value",
    Min = 5,
    Max = 1000,
    Default = 60,
    Rounding = 0,
    Suffix = " FPS",
    Callback = function(Value)
        fpsCapValue = math.clamp(Value, 5, 1000)
        applyFpsCap()
    end,
})

local MenuBox = SettingsTab:AddLeftGroupbox("Menu", "wrench")

MenuBox:AddButton("Unload", function()
    Library:Unload()
end)

local WatermarkBox = SettingsTab:AddRightGroupbox("Watermark", "pin")

local watermarkEnabled = true
local watermarkRunning = false
local Watermark = Library:AddDraggableLabel("Auto Farm")
Watermark:SetVisible(watermarkEnabled)

local function startWatermark()
    if watermarkRunning then return end
    watermarkRunning = true

    task.spawn(function()
        local smoothedFPS = 60
        local smoothedPing = 0
        local smoothing = 0.2
        local startedAt = os.clock()
        local lastText = nil

        while watermarkRunning and Watermark and Watermark.Label and Watermark.Label.Parent do
            local dataPing = Stats.Network.ServerStatsItem["Data Ping"]
            smoothedFPS = Stats.Workspace.Heartbeat:GetValue() * (1 - smoothing) + smoothedFPS * smoothing
            smoothedPing = dataPing:GetValue() * (1 - smoothing) + smoothedPing * smoothing

            local elapsed = os.clock() - startedAt
            local h = math.floor(elapsed / 3600)
            local m = math.floor((elapsed % 3600) / 60)
            local s = math.floor(elapsed % 60)

            local text = ("%d fps | %d ms | %02d:%02d:%02d"):format(
                math.floor(smoothedFPS + 0.5),
                math.floor(smoothedPing + 0.5),
                h, m, s
            )

            if text ~= lastText then
                lastText = text
                Watermark:SetText(text)
            end

            task.wait(0.2)
        end
    end)
end

local function stopWatermark()
    watermarkRunning = false
end

WatermarkBox:AddToggle("WatermarkEnabled", {
    Text = "Watermark",
    Default = true,
    Callback = function(Value)
        watermarkEnabled = Value
        Watermark:SetVisible(Value)
        if Value then
            startWatermark()
        else
            stopWatermark()
        end
    end,
})

startWatermark()

ThemeManager:SetLibrary(Library)
SaveManager:SetLibrary(Library)
SaveManager:IgnoreThemeSettings()
ThemeManager:SetFolder("AutoFarm")
SaveManager:SetFolder("AutoFarm/Configs")
SaveManager:BuildConfigSection(SettingsTab)
ThemeManager:ApplyToTab(SettingsTab)

Library:OnUnload(function()
    running = false
    eatEnabled = false
    collectEnabled = false
    espEnabled = false
    infiniteJumpEnabled = false
    autoSellEnabled = false
    antiLagEnabled = false
    removeAntiLag()
    if setfpscap then pcall(setfpscap, 0) end
    if fpsRenderConn then fpsRenderConn:Disconnect() end
    stopWatermark()
    for _, tracker in pairs(trackers) do
        tracker.enabled = false
    end
    for part in pairs(highlights) do
        removeHighlight(part)
    end
    if walkEnabled then
        local char = LocalPlayer.Character
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        if hum then hum.WalkSpeed = baseWalk end
    end
    walkEnabled = false
    added:Disconnect()
    jumpRequestConn:Disconnect()
end)

Library.ToggleKeybind = Enum.KeyCode.RightShift
