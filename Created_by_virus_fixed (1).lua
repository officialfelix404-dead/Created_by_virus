local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local LocalPlayer = Players.LocalPlayer
local RS = ReplicatedStorage

-- загрузка оригинального Obsidian: 2 попытки на каждый адрес + запасной адрес (jsDelivr),
-- и понятные сообщения в консоль, если что-то не загрузилось
local function fetchLib(path)
    local urls = {
        "https://raw.githubusercontent.com/deividcomsono/Obsidian/main/" .. path,
        "https://cdn.jsdelivr.net/gh/deividcomsono/Obsidian@main/" .. path,
    }
    for _, url in ipairs(urls) do
        for _ = 1, 2 do
            local okGet, body = pcall(game.HttpGet, game, url)
            if okGet and type(body) == "string" and #body > 0 then
                local fn, err = loadstring(body)
                if fn then
                    local okRun, lib = pcall(fn)
                    if okRun and lib then return lib end
                    warn("[Script] library crashed on start: " .. url .. " | " .. tostring(lib))
                else
                    warn("[Script] library is not valid Lua: " .. url .. " | " .. tostring(err) .. " | response starts with: " .. body:sub(1, 60))
                end
            else
                warn("[Script] HttpGet failed: " .. url .. " | " .. tostring(body))
            end
            task.wait(0.5)
        end
    end
    error("[Script] could not load " .. path .. " (see warnings above)", 0)
end

local Library = fetchLib("Library.lua")
local ThemeManager = fetchLib("addons/ThemeManager.lua")
local SaveManager = fetchLib("addons/SaveManager.lua")

-- ждём нужные объекты игры не бесконечно, а до 15 сек, и говорим, какого не хватает
local function need(parent, name)
    local inst = parent:WaitForChild(name, 15)
    if not inst then
        error(("[Script] '%s' not found in %s (wrong game or it was renamed)"):format(name, parent:GetFullName()), 0)
    end
    return inst
end

local CharacterEvents = need(RS, "CharacterEvents")
local struggleEvent = need(CharacterEvents, "Struggle")
local ragdollRemote = need(CharacterEvents, "RagdollRemote")
local isHeld = need(LocalPlayer, "IsHeld")
local setOwnerRemote = need(need(RS, "GrabEvents"), "SetNetworkOwner")
local stickyEvent = need(need(RS, "PlayerEvents"), "StickyPartEvent")
local MenuToys = need(RS, "MenuToys")
local spawnRemote = need(MenuToys, "SpawnToyRemoteFunction")
local destroyRemote = need(MenuToys, "DestroyToy")
local GrabEvents = need(RS, "GrabEvents")
local SNO_New = need(GrabEvents, "SetNetworkOwner")
local DestroyLine_New = need(GrabEvents, "DestroyGrabLine")
local ExtendGrabLineRemote = need(GrabEvents, "ExtendGrabLine")
local PlayerScripts = need(LocalPlayer, "PlayerScripts")

local function getChar()
    local char = LocalPlayer.Character
    if not char then return end
    local hrp = char:FindFirstChild("HumanoidRootPart")
    local hum = char:FindFirstChildOfClass("Humanoid")
    if hrp and hum then return char, hrp, hum end
end

local function resetVel(part)
    if part and part:IsA("BasePart") then
        part.AssemblyLinearVelocity = Vector3.zero
        part.AssemblyAngularVelocity = Vector3.zero
    end
end

local function getToysFolder()
    local owned = LocalPlayer:FindFirstChild("InOwnedPlot")
    if owned and owned.Value then
        for _, plot in ipairs(Workspace.Plots:GetChildren()) do
            local sign = plot:FindFirstChild("PlotSign")
            local owners = sign and sign:FindFirstChild("ThisPlotsOwners")
            if owners then
                for _, v in ipairs(owners:GetChildren()) do
                    if v:IsA("StringValue") and v.Value == LocalPlayer.Name then
                        return Workspace.PlotItems:FindFirstChild(plot.Name)
                    end
                end
            end
        end
    end
    return Workspace:FindFirstChild(LocalPlayer.Name .. "SpawnedInToys")
end

local spawning = false

local function SpawnToy(name, cf)
    local _, hrp = getChar()
    if not hrp then return end
    local t0 = tick()
    while spawning and tick() - t0 < 3 do task.wait() end
    if spawning then return end
    spawning = true
    local canSpawn = LocalPlayer:FindFirstChild("CanSpawnToy")
    local t1 = tick()
    while canSpawn and not canSpawn.Value and tick() - t1 < 5 do task.wait() end
    local folder = getToysFolder()
    local toy
    if folder then
        local conn = folder.ChildAdded:Connect(function(c)
            if c.Name == name then toy = c end
        end)
        local pos = (cf or (hrp.CFrame + Vector3.new(0, 15, 0))).Position
        task.spawn(function()
            pcall(function()
                spawnRemote:InvokeServer(name, CFrame.new(pos) + Vector3.new(0, 0, 20), Vector3.zero)
            end)
        end)
        local t2 = tick()
        repeat task.wait() until toy or tick() - t2 > 1.3
        conn:Disconnect()
    end
    spawning = false
    return toy
end

local function DestroyToy(toy)
    if toy and toy:IsA("Model") then
        pcall(function() destroyRemote:FireServer(toy) end)
    end
end

local function IsPartOwner(part)
    local po = part:FindFirstChild("PartOwner")
    return po ~= nil and po.Value == LocalPlayer.Name
end

local function SNO(part)
    if IsPartOwner(part) then return true end
    pcall(function() setOwnerRemote:FireServer(part, part.CFrame) end)
    local t = tick()
    repeat task.wait() until IsPartOwner(part) or tick() - t > 0.5
    return IsPartOwner(part)
end

local limbOffsets = {
    Head = CFrame.new(0, 1.5, 0),
    ["Left Arm"] = CFrame.new(-1.5, 0, 0),
    ["Right Arm"] = CFrame.new(1.5, 0, 0),
    ["Left Leg"] = CFrame.new(-0.5, -2, 0),
    ["Right Leg"] = CFrame.new(0.5, -2, 0),
    Torso = CFrame.new(),
}

local function repositionLimbs(char, root)
    local look = root.CFrame.LookVector
    local flat = Vector3.new(look.X, 0, look.Z)
    if flat.Magnitude < 0.001 then return end
    local base = CFrame.lookAt(root.Position, root.Position + flat.Unit)
    for name, offset in pairs(limbOffsets) do
        local p = char:FindFirstChild(name)
        if p and p:IsA("BasePart") then
            p.CFrame = base * offset
            resetVel(p)
        end
    end
end

local antiGrabEnabled = false
local antiGrabType = "Normal"
local antiGrabActive = false
local antiGrabConn = nil

local function runAntiGrab()
    if not antiGrabEnabled or antiGrabActive or not isHeld.Value then return end
    local char, hrp, hum = getChar()
    local torso = char and char:FindFirstChild("Torso")
    if not torso then return end
    struggleEvent:FireServer()
    local neck = torso:FindFirstChild("Neck")
    local camera = Workspace.CurrentCamera
    hum.RequiresNeck = false
    hum.AutoRotate = false
    resetVel(hrp)
    local pos = torso.Position
    local look = torso.CFrame.LookVector
    local dir = Vector3.new(look.X, 0, look.Z).Unit
    local noRagdoll = antiGrabType == "No Ragdoll"
    local nextTick = tick() + 1 / 30
    antiGrabActive = true

    antiGrabConn = RunService.RenderStepped:Connect(function(dt)
        if not torso.Parent or hum.Health <= 0 then
            antiGrabActive = false
            antiGrabConn:Disconnect()
            antiGrabConn = nil
            return
        end

        local now = tick()
        if now >= nextTick then
            struggleEvent:FireServer()
            if not noRagdoll then
                ragdollRemote:FireServer(hrp, 0)
            end
            nextTick = now + 1 / 30
        end

        local move = hum.MoveDirection
        if move.Magnitude > 0 then
            pos += move * math.max(hum.WalkSpeed, 16) * dt
        end
        if (camera.CFrame.Position - camera.Focus.Position).Magnitude < 1 then
            move = camera.CFrame.LookVector
        end
        local flat = Vector3.new(move.X, 0, move.Z)
        if flat.Magnitude > 0 then
            local blend = dir:Lerp(flat.Unit, math.min(dt * 12, 1))
            if blend.Magnitude > 0.001 then dir = blend.Unit end
        end

        resetVel(hrp)
        torso.CFrame = CFrame.lookAt(pos, pos + dir)
        hum.Sit = false

        if not neck or not neck.Enabled then
            for _, p in ipairs(char:GetChildren()) do
                if p:IsA("BasePart") and p.CanCollide then p.CanCollide = false end
            end
            repositionLimbs(char, hrp)
        end

        for _, track in ipairs(hum:GetPlayingAnimationTracks()) do
            if track.Animation.AnimationId == "rbxassetid://7047322890" then
                track:Stop()
            end
        end

        local scream = hrp:FindFirstChild("Scream")
        if scream then scream.Playing = false end

        if not isHeld.Value or not antiGrabEnabled then
            antiGrabActive = false
            hum.AutoRotate = true
            antiGrabConn:Disconnect()
            antiGrabConn = nil
        end
    end)
end

local heldConn = isHeld.Changed:Connect(function()
    if antiGrabEnabled then runAntiGrab() end
end)

local function ToggleAntiGrab(Value)
    antiGrabEnabled = Value
    if Value then
        runAntiGrab()
    else
        antiGrabActive = false
        if antiGrabConn then
            antiGrabConn:Disconnect()
            antiGrabConn = nil
        end
        local _, _, hum = getChar()
        if hum then hum.AutoRotate = true end
    end
end

local gucciType = "CreatureBlobman"
local gucciEnabled = false
local gucciTask = nil
local gucciState = nil

local function gucciFindRoot(model)
    local fallback
    for _, p in ipairs(model:GetDescendants()) do
        if p:IsA("BasePart") and p.CanQuery and not p.Anchored and p.Name ~= "Button" then
            fallback = fallback or p
            if (p.AssemblyRootPart or p) == p then return p end
        end
    end
    return fallback
end

local function gucciHide(d)
    if d:IsA("BasePart") then
        d.Transparency = 1
        d.CanCollide = false
    elseif d:IsA("Decal") or d:IsA("Texture") then
        d.Transparency = 1
    elseif d.Name == "ItemSpawnSound" then
        d:Destroy()
    end
end

local function GucciRelease()
    local st = gucciState
    if not st then return end

    for _, c in ipairs(st.Connections) do c:Disconnect() end
    table.clear(st.Connections)

    if st.BP then
        st.BP:Destroy()
        st.BP = nil
    end

    local hum, hrp = st.Hum, st.HRP
    if hum and hum.Parent then
        hum:SetStateEnabled(Enum.HumanoidStateType.Jumping, st.Jumping)
        if hum.SeatPart == st.Seat or not hum.SeatPart then
            hum.Sit = false
        end
    end

    if st.Ragdoll and hrp and hrp.Parent then
        pcall(function() ragdollRemote:FireServer(hrp, 0.15) end)
    end

    st.Hum, st.HRP, st.Ragdoll = nil, nil, nil
end

local function GucciCleanup()
    local st = gucciState
    if not st then return end
    GucciRelease()
    if st.InvConn then st.InvConn:Disconnect() end
    if st.Vehicle then DestroyToy(st.Vehicle) end
    gucciState = nil
end

local function GucciSitToggle(hum)
    if not hum.Parent or hum.Health <= 0 then return end
    hum.Sit = true
    task.wait(0.05)
    if hum.Parent then hum.Sit = false end
    task.wait(0.05)
end

local function RunGucciLoop()
    local character = LocalPlayer.Character
    local graceUntil = 0

    while gucciEnabled do
        task.wait()
        local char, hrp, hum = getChar()
        local gType = gucciType

        if char ~= character then
            character = char
            graceUntil = os.clock() + 1
        end

        if gucciState and (gucciState.Type ~= gType or not gucciState.Vehicle.Parent or not gucciState.Seat.Parent or gucciState.Char ~= char) then
            GucciCleanup()
        end

        if not gucciEnabled then break end

        local ragdolled = hum and hum:FindFirstChild("Ragdolled")
        if not (hrp and hum and hum.Health > 0 and ragdolled) or isHeld.Value or ragdolled.Value then
            continue
        end

        if not gucciState then
            local toy = SpawnToy(gType, CFrame.new(100000, 500000, 0))
            local seat = toy and toy:WaitForChild("VehicleSeat", 1.25)
            if not seat then
                if toy then DestroyToy(toy) end
                continue
            end

            if not gucciEnabled or gucciType ~= gType or LocalPlayer.Character ~= char or not toy.Parent or not seat.Parent then
                DestroyToy(toy)
                continue
            end

            gucciState = {
                Vehicle = toy,
                Seat = seat,
                Root = gucciFindRoot(toy),
                Char = char,
                Type = gType,
                Connections = {},
            }

            for _, d in ipairs(toy:GetDescendants()) do gucciHide(d) end
            gucciState.InvConn = toy.DescendantAdded:Connect(gucciHide)
        end

        local st = gucciState
        local vehicle, seat, root = st.Vehicle, st.Seat, st.Root

        if seat.Occupant and seat.Occupant ~= hum then
            GucciCleanup()
            continue
        end

        local ragdollEnd = nil

        local function valid()
            return gucciState == st
                and gucciEnabled
                and gucciType == gType
                and LocalPlayer.Character == char
                and vehicle.Parent ~= nil
                and seat.Parent ~= nil
                and hrp.Parent ~= nil
                and hum.Parent ~= nil
                and hum.Health > 0
                and not isHeld.Value
                and not ragdolled.Value
                and not (seat.Occupant and seat.Occupant ~= hum)
        end

        st.Hum = hum
        st.HRP = hrp
        st.Jumping = hum:GetStateEnabled(Enum.HumanoidStateType.Jumping)
        seat.Transparency = 1
        seat.CanCollide = false
        hum.Sit = false

        local sat = false

        table.insert(st.Connections, seat.ChildAdded:Connect(function(child)
            if gucciState == st and child.Name == "SeatWeld" then
                child.Enabled = false
                child:Destroy()
                sat = true
            end
        end))

        table.insert(st.Connections, char.ChildAdded:Connect(function(child)
            if gucciState == st and child:IsA("LocalScript") and child.Name:lower():find("control") then
                child.Enabled = false
                child:Destroy()
            end
        end))

        local startedAt = os.clock()
        local savedCF = hrp.CFrame
        st.Ragdoll = true

        local hb
        hb = RunService.Heartbeat:Connect(function()
            if not valid() then
                hb:Disconnect()
            elseif ragdollEnd and os.clock() >= ragdollEnd then
                st.Ragdoll = false
                ragdollRemote:FireServer(hrp, 0.15)
                hb:Disconnect()
            else
                ragdollRemote:FireServer(hrp, 0)
            end
        end)
        table.insert(st.Connections, hb)

        ragdollRemote:FireServer(hrp, 0)
        task.wait()

        if not valid() then
            if gucciState == st then GucciRelease() end
            GucciSitToggle(hum)
            continue
        end

        seat:Sit(hum)

        while valid() and not sat and os.clock() - startedAt <= 0.75 do
            task.wait()
        end

        if not valid() or not sat then
            local seated = hum.Sit and seat.Occupant == hum
            if gucciState == st then GucciCleanup() end
            if not seated then GucciSitToggle(hum) end
            continue
        end

        hum.Sit = false
        local now = os.clock()
        ragdollEnd = now + 0.15

        if now < graceUntil then
            hrp.CFrame = savedCF
            resetVel(hrp)
        end

        local ownsRoot = root and root.Parent and (root:IsDescendantOf(Workspace.PlotItems) or IsPartOwner(root) or SNO(root))

        if ownsRoot then
            if not valid() then
                if gucciState == st then GucciCleanup() end
                GucciSitToggle(hum)
                continue
            end

            local bp = Instance.new("BodyPosition")
            bp.Name = "GucciBP"
            bp.D = 200
            bp.MaxForce = Vector3.new(math.huge, math.huge, math.huge)
            bp.Position = Vector3.new(math.random(-100000, 100000), 100000, math.random(-100000, 100000))
            st.BP = bp
            vehicle.Name = "GucciRSC"
            bp.Parent = root
        end

        hum:SetStateEnabled(Enum.HumanoidStateType.Jumping, true)

        while valid() do
            task.wait()
        end

        if hum.Parent and hum.Health > 0 and hum.SeatPart and hum.SeatPart ~= seat then
            Library:Notify({ Title = "Gucci Anti-Grab", Description = "You can't sit on other Vehicles while in Gucci!", Time = 2 })
        end

        if gucciState == st then
            local occupant = seat.Occupant
            local other = occupant and occupant ~= hum and Players:GetPlayerFromCharacter(occupant.Parent)
            if other then
                Library:Notify({ Title = "Gucci Anti-Grab", Description = other.DisplayName .. " sat on your gucci!", Time = 2 })
            end

            GucciRelease()

            if other then
                GucciCleanup()
            end
        end

        GucciSitToggle(hum)
    end
end

local function ToggleGucciAntiGrab(Value)
    gucciEnabled = Value
    if not Value then
        GucciCleanup()
        return
    end

    if gucciTask then return end
    gucciTask = task.spawn(function()
        local ok, err = pcall(RunGucciLoop)
        GucciCleanup()
        gucciTask = nil
        if not ok then
            warn("[GUCCI Anti Grab] " .. tostring(err))
            gucciEnabled = false
            pcall(function() Library.Toggles.GucciAntiGrabEnabled:SetValue(false) end)
        end
    end)
end

local antiBlobEnabled = false
local antiBlobTask = nil
local blobAttachment = nil
local blobMarker = nil
local blobHrp = nil

local function RestoreAntiBlobman()
    if blobAttachment then
        if blobAttachment.Parent then
            if blobHrp and blobHrp.Parent then
                blobAttachment.Parent = blobHrp
            else
                blobAttachment:Destroy()
            end
        end
        blobAttachment = nil
    end
    if blobMarker then
        if blobMarker.Parent then blobMarker:Destroy() end
        blobMarker = nil
    end
    blobHrp = nil
end

local function RunAntiBlobman()
    if antiBlobTask then return end
    antiBlobTask = task.spawn(function()
        while antiBlobEnabled do
            task.wait()
            local _, hrp = getChar()

            if blobHrp and blobHrp ~= hrp then
                RestoreAntiBlobman()
            end

            if hrp then
                if not (blobAttachment and blobAttachment.Parent) then
                    local att = hrp:FindFirstChild("RootAttachment")
                    if att then
                        task.wait(0.5)
                        if antiBlobEnabled and att.Parent == hrp then
                            blobHrp = hrp
                            blobAttachment = att
                            att.Parent = ReplicatedStorage
                            blobMarker = Instance.new("BoolValue")
                            blobMarker.Name = "RootAttachment"
                            blobMarker.Parent = hrp
                        end
                    end
                end
                if hrp.Massless then hrp.Massless = false end
            end
        end
        RestoreAntiBlobman()
        antiBlobTask = nil
    end)
end

local function ToggleAntiBlobman(Value)
    antiBlobEnabled = Value
    if Value then
        RunAntiBlobman()
    else
        if antiBlobTask then
            pcall(task.cancel, antiBlobTask)
            antiBlobTask = nil
        end
        RestoreAntiBlobman()
    end
end

local antiExplosionEnabled = false
local antiExplosionConn = nil

local function ToggleAntiExplosion(Value)
    antiExplosionEnabled = Value
    if antiExplosionConn then
        antiExplosionConn:Disconnect()
        antiExplosionConn = nil
    end
    if not Value then return end

    antiExplosionConn = Workspace.ChildAdded:Connect(function(child)
        if child.Name ~= "Part" or not child:IsA("BasePart") then return end
        local char, hrp, hum = getChar()
        if not hrp then return end
        if (child.Position - hrp.Position).Magnitude > 20 then return end

        hrp.Anchored = true
        task.wait(0.02)

        if not hum.SeatPart then
            hum.Sit = false
        end

        for _, d in ipairs(char:GetDescendants()) do
            if d.Name == "RagdollLimbPart" and d:IsA("BasePart") then
                d.CanCollide = false
            end
        end

        resetVel(hrp)
        hrp.Anchored = false
    end)
end

local KICK_TOY = "NinjaShuriken"
local KICK_OFFSET = CFrame.new(0, -0.3, 0) * CFrame.Angles(math.rad(90), 0, 0)
local antiKickToy = nil
local antiKickActive = false
local antiKickTask = nil

local function DetectPCLD(hrp)
    for _, v in ipairs(Workspace:GetChildren()) do
        if v.Name == "PlayerCharacterLocationDetector" and v:IsA("BasePart") and v.Position ~= Vector3.zero and (v.Position - hrp.Position).Magnitude <= 2 then
            return v
        end
    end
end

local function toyStuck(toy, hitbox)
    local sp = toy and toy.Parent and toy:FindFirstChild("StickyPart")
    local sw = sp and sp:FindFirstChild("StickyWeld")
    return sw ~= nil and sw.Part1 == hitbox
end

local function clearAntiKickToy()
    DestroyToy(antiKickToy)
    antiKickToy = nil
    local inv = getToysFolder()
    if inv then
        for _, v in ipairs(inv:GetChildren()) do
            if v:IsA("Model") and v.Name == "AntiKickToy" then
                DestroyToy(v)
            end
        end
    end
end

local function StartAntiKick()
    if antiKickActive then return end
    antiKickActive = true
    if antiKickTask then task.cancel(antiKickTask) end
    antiKickTask = task.spawn(function()
        while antiKickActive do
            task.wait(0.03)
            local char, hrp, hum = getChar()
            local hitbox = char and (hrp:FindFirstChild("RagdollTouchedHitbox") or char:FindFirstChild("RagdollTouchedHitbox"))
            if hitbox and hum.Health > 0 then
                local inPlot = LocalPlayer:FindFirstChild("InPlot")
                local owned = LocalPlayer:FindFirstChild("InOwnedPlot")
                while antiKickActive and inPlot and inPlot.Value and not (owned and owned.Value) do
                    task.wait()
                end

                if not toyStuck(antiKickToy, hitbox) then
                    if not antiKickToy or not antiKickToy.Parent then
                        local base = DetectPCLD(hrp) or hrp
                        antiKickToy = SpawnToy(KICK_TOY, base.CFrame + Vector3.new(0, 15, 0))
                    end
                    local toy = antiKickToy
                    if toy then
                        local sp = toy:WaitForChild("StickyPart", 1.5)
                        local sw = sp and sp:WaitForChild("StickyWeld", 1.5)
                        if sp and sw and SNO(sp) then
                            toy.Name = "AntiKickToy"
                            task.spawn(function()
                                local ti = sp:WaitForChild("TouchInterest", 2.5)
                                if ti then ti:Destroy() end
                            end)
                            stickyEvent:FireServer(sp, hitbox, KICK_OFFSET)
                            local t = tick()
                            repeat task.wait() until sw.Part1 == hitbox or not sw.Parent or hum.Health <= 0 or tick() - t > 0.5
                        else
                            DestroyToy(toy)
                            antiKickToy = nil
                            task.wait(0.2)
                        end
                    else
                        task.wait(0.2)
                    end
                end

                if antiKickToy and antiKickToy.Parent then
                    for _, p in ipairs(antiKickToy:GetChildren()) do
                        if p:IsA("BasePart") then
                            if p.CanCollide then p.CanCollide = false end
                            if p.CanQuery then p.CanQuery = false end
                        end
                    end
                end
            end
        end
        clearAntiKickToy()
    end)
end

local function StopAntiKick()
    antiKickActive = false
    if antiKickTask then
        task.cancel(antiKickTask)
        antiKickTask = nil
    end
    clearAntiKickToy()
end

local camera = Workspace.CurrentCamera
local fovEnabled = false
local originalFOV = camera.FieldOfView
local thirdPersonEnabled = false
local originalCam = {
    Mode = LocalPlayer.CameraMode,
    Max = LocalPlayer.CameraMaxZoomDistance,
    Min = LocalPlayer.CameraMinZoomDistance,
}

local function SetThirdPerson(Value)
    thirdPersonEnabled = Value
    if Value then
        LocalPlayer.CameraMode = Enum.CameraMode.Classic
        LocalPlayer.CameraMaxZoomDistance = 1000
        LocalPlayer.CameraMinZoomDistance = 0.5
    else
        LocalPlayer.CameraMode = originalCam.Mode
        LocalPlayer.CameraMaxZoomDistance = originalCam.Max
        LocalPlayer.CameraMinZoomDistance = originalCam.Min
    end
end

local function SetFOV(Value)
    fovEnabled = Value
    if not Value then
        Workspace.CurrentCamera.FieldOfView = originalFOV
    end
end

local fovConn = RunService.RenderStepped:Connect(function()
    local cam = Workspace.CurrentCamera
    if fovEnabled and cam and cam.FieldOfView ~= 120 then
        cam.FieldOfView = 120
    end
end)

local pcldEnabled = false
local pcldAdornments = {}

local function clearPCLD()
    for part, data in pairs(pcldAdornments) do
        data.box:Destroy()
        data.outline:Destroy()
        pcldAdornments[part] = nil
    end
end

local function createPCLD(part)
    local box = Instance.new("BoxHandleAdornment")
    box.Size = part.Size
    box.AlwaysOnTop = true
    box.ZIndex = 5
    box.Transparency = 0.5
    box.Color3 = Color3.fromRGB(138, 43, 226)
    box.Adornee = part
    box.Parent = part

    local outline = Instance.new("SelectionBox")
    outline.LineThickness = 0.02
    outline.Color3 = Color3.new(0, 0, 0)
    outline.Transparency = 0.3
    outline.Adornee = part
    outline.Parent = part

    pcldAdornments[part] = { box = box, outline = outline }
end

local function scanPCLD()
    for part, data in pairs(pcldAdornments) do
        if not part.Parent then
            data.box:Destroy()
            data.outline:Destroy()
            pcldAdornments[part] = nil
        else
            data.box.Size = part.Size
        end
    end
    for _, v in ipairs(Workspace:GetDescendants()) do
        if v:IsA("BasePart") and v.Name:lower() == "playercharacterlocationdetector" and not pcldAdornments[v] then
            createPCLD(v)
        end
    end
end

task.spawn(function()
    while true do
        task.wait(1)
        if pcldEnabled then scanPCLD() end
    end
end)

local stickyEspEnabled = false
local stickyEspData = {}

local function clearStickyESP()
    for model, data in pairs(stickyEspData) do
        if data.highlight then data.highlight:Destroy() end
        if data.conn then data.conn:Disconnect() end
        stickyEspData[model] = nil
    end
end

local function removeStickyESP(model)
    local data = stickyEspData[model]
    if not data then return end
    if data.conn then data.conn:Disconnect() end
    if data.highlight then data.highlight:Destroy() end
    stickyEspData[model] = nil
end

local function createStickyESP(model)
    if not stickyEspEnabled or stickyEspData[model] or not model or not model.Parent then return end
    local stickyPart = model:FindFirstChild("StickyPart")
    if not stickyPart then return end

    local highlight = Instance.new("Highlight")
    highlight.Name = "StickyESP"
    highlight.FillColor = Color3.fromRGB(255, 60, 60)
    highlight.OutlineColor = Color3.fromRGB(255, 255, 255)
    highlight.FillTransparency = 0.5
    highlight.OutlineTransparency = 0
    highlight.Adornee = model
    highlight.Parent = model

    local conn = model.AncestryChanged:Connect(function(_, parent2)
        if not parent2 then removeStickyESP(model) end
    end)

    stickyEspData[model] = { highlight = highlight, conn = conn }
end

local function scanStickyESP()
    for _, part in ipairs(Workspace:GetDescendants()) do
        if part.Name == "StickyPart" and part.Parent then
            createStickyESP(part.Parent)
        end
    end
end

local stickyAddedConn = nil

local function ToggleStickyESP(Value)
    stickyEspEnabled = Value
    if Value then
        scanStickyESP()
        if not stickyAddedConn then
            stickyAddedConn = Workspace.DescendantAdded:Connect(function(d)
                if d.Name == "StickyPart" and d.Parent then
                    createStickyESP(d.Parent)
                end
            end)
        end
    else
        if stickyAddedConn then
            stickyAddedConn:Disconnect()
            stickyAddedConn = nil
        end
        clearStickyESP()
    end
end

local endGrabEnabled = false
local endGrabDummy = nil

local function AddEndGrab()
    local ge = RS:FindFirstChild("GrabEvents")
    if not ge then return end
    local cur = ge:FindFirstChild("EndGrabEarly")
    if cur and cur == endGrabDummy then return end
    if cur then cur:Destroy() end
    endGrabDummy = Instance.new("RemoteEvent")
    endGrabDummy.Name = "EndGrabEarly"
    endGrabDummy.Parent = ge
end

local antiNetItems = {
    "FoodHamburger", "InstrumentDrumBongos", "InstrumentBrassTrumpet", "InstrumentBrassBugle",
    "InstrumentVoiceMicrophone", "InstrumentWoodwindOcarina", "InstrumentGuitarUkulele",
    "InstrumentGuitarLyre", "InstrumentGuitarBanjo", "InstrumentGuitarAcoustic", "CupMugBrown",
    "CupMugWhite", "FoodBanana", "FoodBread", "FoodBroccoli", "FoodCakePink", "FoodCoconut",
    "FoodDippyEgg", "FoodDonut", "FoodFrenchFries", "FoodHotdog", "FoodMayonnaise", "FoodMeatStick",
    "FoodMushroomPoison", "FoodPizzaCheese", "FoodPizzaPepperoni", "FoodSodaCan", "PoopPile",
    "PoopPileSparkle",
}

local antiNetActive = false
local antiNetTask = nil
local antiNetToy = nil
local antiNetToyName = "FoodHamburger"
local antiNetDelay = 0.05
local antiNetTransparency = 1
local antiNetMode = "Hold Drop"

local function StartAntiNet()
    if antiNetTask then task.cancel(antiNetTask) end
    antiNetTask = task.spawn(function()
        while antiNetActive do
            task.wait(antiNetDelay)

            if endGrabEnabled then AddEndGrab() end

            local char, hrp, hum = getChar()

            if not antiNetToy or not antiNetToy.Parent then
                antiNetToy = SpawnToy(antiNetToyName, CFrame.new(0, 1e20, 0))
                if not antiNetToy then continue end
            end

            local toy = antiNetToy
            local holdPart = toy:WaitForChild("HoldPart", 2)
            local hold = holdPart and holdPart:WaitForChild("HoldItemRemoteFunction", 2)
            local drop = hold and holdPart:WaitForChild("DropItemRemoteFunction", 2)

            if toy.Name ~= antiNetToyName then
                DestroyToy(toy)
                antiNetToy = nil
                continue
            end

            if char then
                pcall(function()
                    local a1 = holdPart.RigidConstraint.Attachment1
                    if a1 ~= char["Left Arm"].LeftGripAttachment and a1 ~= nil and a1 ~= char["Right Arm"].RightGripAttachment then
                        DestroyToy(toy)
                        antiNetToy = nil
                    end
                end)
                if not antiNetToy then continue end
            end

            task.spawn(function()
                for _, p in ipairs(toy:GetDescendants()) do
                    if p:IsA("BasePart") then
                        p.CanCollide = false
                        if p:IsA("MeshPart") or p.Name == "Part" then
                            p.Transparency = antiNetTransparency
                        end
                    end
                end
            end)

            if char and hum and hum.Health ~= 0 and hold and drop then
                if antiNetMode == "Hold Drop" then
                    task.spawn(function()
                        pcall(hold.InvokeServer, hold, toy, char)
                    end)
                    task.wait(0.02)
                    task.spawn(function()
                        pcall(drop.InvokeServer, drop, toy, CFrame.new(0, 1e20, 0), Vector3.new())
                    end)
                else
                    task.spawn(function()
                        pcall(drop.InvokeServer, drop, toy, CFrame.new(0, 1e20, 0), Vector3.new())
                    end)
                    task.spawn(function()
                        pcall(hold.InvokeServer, hold, toy, char)
                    end)
                end
            elseif not hold or not drop then
                DestroyToy(toy)
                antiNetToy = nil
            end
        end
    end)
end

local function StopAntiNet()
    antiNetActive = false
    if antiNetTask then
        task.cancel(antiNetTask)
        antiNetTask = nil
    end
    DestroyToy(antiNetToy)
    antiNetToy = nil
end

local antiLagEnabled = false
local autoAntiLagEnabled = true

local function ApplyAntiLag(Value)
    local cm = PlayerScripts:FindFirstChild("CharacterAndBeamMove")
    if cm then cm.Enabled = not Value end

    if Value then
        for _, p in ipairs(Players:GetPlayers()) do
            if p ~= LocalPlayer and p.Character then
                local gp = p.Character:FindFirstChild("GrabParts")
                if gp then gp:Destroy() end
            end
        end
    end
end

local function ToggleAntiLag(Value)
    antiLagEnabled = Value
    ApplyAntiLag(Value)
end

local autoAntiLagConn = GrabEvents.CreateGrabLine.OnClientEvent:Connect(function(who, _, cf)
    if not autoAntiLagEnabled or antiLagEnabled then return end
    if typeof(cf) ~= "CFrame" then return end
    if (Workspace.SpawnLocation.Position - cf.Position).Magnitude <= 100000 then return end

    local target = Players:FindFirstChild(tostring(who))
    if not target or target == LocalPlayer then return end

    antiLagEnabled = true
    ApplyAntiLag(true)
    pcall(function()
        if Library.Toggles and Library.Toggles.AntiLagEnabled then
            Library.Toggles.AntiLagEnabled:SetValue(true)
        end
    end)
    Library:Notify({ Title = "Auto Anti-Lag", Description = "Anti Lag On", Time = 1.5 })
end)

local function StopAutoAntiLag()
    autoAntiLagEnabled = false
end

local lineLagEnabled = false
local lineLagTask = nil
local lineLagStrength = 11

local function StartLineLag()
    if lineLagTask then return end
    lineLagTask = task.spawn(function()
        local spawnLocation = Workspace:FindFirstChild("SpawnLocation")
        while lineLagEnabled do
            if spawnLocation then
                local n = -2 ^ (20 + lineLagStrength)
                pcall(function()
                    GrabEvents.CreateGrabLine:FireServer(spawnLocation, CFrame.new(n, 0, n))
                end)
            end
            task.wait()
        end
        lineLagTask = nil
    end)
end

local function StopLineLag()
    lineLagEnabled = false
    task.defer(function()
        pcall(function() GrabEvents.CreateGrabLine:FireServer() end)
    end)
end

local packetLagEnabled = false
local packetLagTask = nil
local packetLagPrefix = "RSC | "
local packetLagSizeMB = 0.35
local packetLagDelay = 0.1

local function buildPacketPayload()
    local n = #packetLagPrefix
    local size = math.floor(packetLagSizeMB * 1000000) - n
    if size < 0 then size = 0 end
    return packetLagPrefix .. string.rep("0", size)
end

local function StartPacketLag()
    if packetLagTask then return end
    packetLagTask = task.spawn(function()
        while packetLagEnabled do
            pcall(function()
                ExtendGrabLineRemote:FireServer(buildPacketPayload())
            end)
            task.wait(packetLagDelay)
        end
        packetLagTask = nil
    end)
end

local function StopPacketLag()
    packetLagEnabled = false
end

local Window = Library:CreateWindow({
    Title = "Anti-Grab / Anti-Kick",
    Footer = "Mini Script",
    Icon = "shield",
    Center = true,
    AutoShow = true,
})

local TargetTab = Window:AddTab("Target", "crosshair")
local DefenseTab = Window:AddTab("Defense", "shield")
local ServerTab = Window:AddTab("Server", "server-cog")
local VisualTab = Window:AddTab("Visual", "eye")
local SettingsTab = Window:AddTab("Settings", "settings")

local AntiGrabBox = DefenseTab:AddLeftGroupbox("Anti-Grab", "shield")
local AntiKickBox = DefenseTab:AddRightGroupbox("Anti-Kick", "pickaxe")
local NetBox = DefenseTab:AddLeftGroupbox("Anti Network Ownership", "network")
local AntiLagBox = DefenseTab:AddRightGroupbox("Anti-Lag", "shield-cog-corner")

AntiGrabBox:AddDropdown("AntiGrabType", {
    Text = "Anti-Grab Type",
    Values = {"Normal", "No Ragdoll"},
    Default = "Normal",
    Callback = function(Value)
        antiGrabType = Value
    end
})

AntiGrabBox:AddToggle("AntiGrabEnabled", {
    Text = "Anti-Grab",
    Default = false,
    Callback = ToggleAntiGrab
})

AntiGrabBox:AddToggle("AntiExplosionEnabled", {
    Text = "Anti Explosion",
    Default = false,
    Callback = ToggleAntiExplosion
})

AntiGrabBox:AddToggle("GucciAntiGrabEnabled", {
    Text = "Gucci Anti-Grab",
    Default = false,
    Callback = ToggleGucciAntiGrab
})

AntiGrabBox:AddToggle("AntiBlobmanEnabled", {
    Text = "Anti Blobman",
    Default = false,
    Callback = ToggleAntiBlobman
})

AntiKickBox:AddToggle("AntiKickEnabled", {
    Text = "Anti-Kick",
    Default = false,
    Callback = function(Value)
        if Value then
            StartAntiKick()
        else
            StopAntiKick()
        end
    end
})

NetBox:AddDropdown("AntiNetItem", {
    Text = "Type",
    Values = antiNetItems,
    Default = 1,
    Callback = function(Value)
        antiNetToyName = Value
        if antiNetToy then
            DestroyToy(antiNetToy)
            antiNetToy = nil
        end
    end
})

NetBox:AddSlider("AntiNetDelay", {
    Text = "Grab & Drop Delay",
    Min = 0,
    Max = 0.3,
    Default = 0.05,
    Rounding = 2,
    Suffix = "s",
    Callback = function(Value)
        antiNetDelay = Value
    end
})

NetBox:AddLabel("Below 0.05 can cause high ping")

NetBox:AddSlider("AntiNetTransparency", {
    Text = "Item Transparency",
    Min = 0,
    Max = 1,
    Default = 1,
    Rounding = 2,
    Callback = function(Value)
        antiNetTransparency = Value
    end
})

NetBox:AddDropdown("AntiNetMode", {
    Text = "Mode",
    Values = {"Hold Drop", "Drop Hold"},
    Default = "Hold Drop",
    Callback = function(Value)
        antiNetMode = Value
        if antiNetToy then
            DestroyToy(antiNetToy)
            antiNetToy = nil
        end
    end
})

NetBox:AddToggle("AntiNetEndGrab", {
    Text = "End Grab",
    Default = false,
    Callback = function(Value)
        endGrabEnabled = Value
        if Value then AddEndGrab() end
    end
})

NetBox:AddToggle("AntiNetEnabled", {
    Text = "Anti Network Ownership",
    Default = false,
    Callback = function(Value)
        antiNetActive = Value
        if Value then
            StartAntiNet()
        else
            StopAntiNet()
        end
    end
})

AntiLagBox:AddToggle("AntiLagEnabled", {
    Text = "Anti-Lag",
    Tooltip = "Off Other Lines",
    Default = false,
    Callback = ToggleAntiLag,
})

AntiLagBox:AddToggle("AutoAntiLagEnabled", {
    Text = "Auto Anti-Lag",
    Default = true,
    Callback = function(Value)
        autoAntiLagEnabled = Value
    end,
})

local LineLagBox = ServerTab:AddLeftGroupbox("Line Lag", "spline")
local PacketLagBox = ServerTab:AddRightGroupbox("Packet Lag", "package")

LineLagBox:AddToggle("LineLagEnabled", {
    Text = "Line-Lag Server",
    Default = false,
    Callback = function(Value)
        lineLagEnabled = Value
        if Value then
            StartLineLag()
        else
            StopLineLag()
        end
    end,
})

LineLagBox:AddSlider("LineLagStrength", {
    Text = "Lag Strength",
    Min = 1,
    Max = 11,
    Default = 11,
    Rounding = 0,
    Callback = function(Value)
        lineLagStrength = Value
    end,
})

LineLagBox:AddLabel("Lags the server for everyone, not just you")

PacketLagBox:AddToggle("PacketLagEnabled", {
    Text = "Packet-Lag Server",
    Default = false,
    Callback = function(Value)
        packetLagEnabled = Value
        if Value then
            StartPacketLag()
        else
            StopPacketLag()
        end
    end,
})

PacketLagBox:AddSlider("PacketLagSize", {
    Text = "Packet Size",
    Min = 0.05,
    Max = 9.8,
    Default = 0.35,
    Rounding = 2,
    Suffix = " MB",
    Callback = function(Value)
        packetLagSizeMB = Value
    end,
})

PacketLagBox:AddSlider("PacketLagDelay", {
    Text = "Sending Delay",
    Min = 0,
    Max = 5,
    Default = 0.1,
    Rounding = 2,
    Suffix = "s",
    Callback = function(Value)
        packetLagDelay = Value
    end,
})

PacketLagBox:AddLabel("Risky: can crash the server for everyone")

local AutoResetBox = DefenseTab:AddLeftGroupbox("Auto Reset", "shield-alert")
local AutoLeaveBox = DefenseTab:AddRightGroupbox("Auto Leave", "shield-x")

local autoResetEnabled = false
local autoLeaveEnabled = false
local autoLeaveSensitivity = 3
local warnTimestamps = {}
local gameCorrectionConn = nil

local function getGameCorrectionsEvent()
    local gce = RS:FindFirstChild("GameCorrectionEvents")
    if not gce then gce = RS:WaitForChild("GameCorrectionEvents", 5) end
    return gce and gce:FindFirstChild("GameCorrectionsNotify")
end

local function startGameCorrectionListener()
    if gameCorrectionConn then gameCorrectionConn:Disconnect(); gameCorrectionConn = nil end
    local notifyEvent = getGameCorrectionsEvent()
    if not notifyEvent then return end
    gameCorrectionConn = notifyEvent.OnClientEvent:Connect(function(reason)
        if reason ~= "Flying" then return end
        if autoResetEnabled then
            local char = LocalPlayer.Character
            local hum = char and char:FindFirstChild("Humanoid")
            if hum then
                pcall(function() char:BreakJoints() end)
                pcall(function() hum.Health = 0 end)
            end
            Library:Notify({ Title = "Auto Reset", Description = "Flying detected, reset.", Time = 3 })
        end
        if autoLeaveEnabled then
            local now = tick()
            table.insert(warnTimestamps, now)
            for i = #warnTimestamps, 1, -1 do
                if now - warnTimestamps[i] > 1.5 then table.remove(warnTimestamps, i) end
            end
            if #warnTimestamps >= autoLeaveSensitivity then
                LocalPlayer:Kick("Auto Leave")
            end
        end
    end)
end

AutoResetBox:AddToggle("AutoReset", {
    Text = "Auto Reset (Flying)",
    Default = false,
    Callback = function(v)
        autoResetEnabled = v
        if v then startGameCorrectionListener() end
    end
})

AutoLeaveBox:AddToggle("AutoLeave", {
    Text = "Auto Leave (Flying)",
    Default = false,
    Callback = function(v)
        autoLeaveEnabled = v
        if v then
            startGameCorrectionListener()
        else
            warnTimestamps = {}
        end
    end
})

AutoLeaveBox:AddSlider("AutoLeaveSensitivity", {
    Text = "Warns before leave (1-4)",
    Min = 1, Max = 4, Default = 3, Rounding = 0,
    Callback = function(v)
        autoLeaveSensitivity = v
    end
})

local VisualBox = VisualTab:AddLeftGroupbox("Camera", "camera")
local EspBox = VisualTab:AddRightGroupbox("ESP", "scan-eye")

VisualBox:AddToggle("ThirdPerson", {
    Text = "Third Person",
    Default = false,
    Callback = SetThirdPerson
})

VisualBox:AddToggle("FOV120", {
    Text = "FOV 120",
    Default = false,
    Callback = SetFOV
})

EspBox:AddToggle("PCLDESP", {
    Text = "PCLD ESP",
    Default = false,
    Callback = function(Value)
        pcldEnabled = Value
        if Value then
            scanPCLD()
        else
            clearPCLD()
        end
    end
})

EspBox:AddToggle("StickyESP", {
    Text = "Sticky ESP",
    Default = false,
    Callback = ToggleStickyESP
})

local selected = { kickPlayer = nil }
local kickEnabled = false
local kickThreads = {}
local destroyLineWait = 0.01
local offsetX, offsetY, offsetZ = 0, 15, 5
local fallenPartsDestroyHeight = workspace.FallenPartsDestroyHeight
local cFrame = nil
local MainToggle
local LoopRagdollToggle
local RemoveAntiKick
local removeAntiKickEnabled = true

local function getPlayerList()
    local t = {}
    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= LocalPlayer then
            table.insert(t, p.DisplayName .. " | " .. p.Name)
        end
    end
    table.sort(t)
    return t
end

local function playerFromString(s)
    if not s or s == "" then return nil end
    local name = s:match("%|%s*(.+)$")
    if not name then return nil end
    return Players:FindFirstChild(name)
end

local function zeroPart(p)
    if p then
        p.Velocity = Vector3.zero
        p.AssemblyLinearVelocity = Vector3.zero
        p.RotVelocity = Vector3.zero
        p.AssemblyAngularVelocity = Vector3.zero
    end
end

local function applyGyro(char)
    local hrp = char and char:FindFirstChild("HumanoidRootPart")
    if not hrp then return end
    local gyro = hrp:FindFirstChild("KickHoldGyro")
    if not gyro then
        gyro = Instance.new("BodyGyro")
        gyro.Name = "KickHoldGyro"
        gyro.MaxTorque = Vector3.new(math.huge, math.huge, math.huge)
        gyro.P = 50000
        gyro.D = 100
        gyro.Parent = hrp
    end
    gyro.CFrame = CFrame.new(hrp.Position, hrp.Position + Vector3.new(1, 0, 0))
end

local function toggleParts(char, on)
    if not char then return end
    for _, name in ipairs({"Head","Torso","UpperTorso","LowerTorso","Left Arm","Right Arm","Left Leg","Right Leg"}) do
        local p = char:FindFirstChild(name)
        if p then
            if on then
                zeroPart(p)
                p.CanCollide = false
                p.CanTouch = false
            else
                p.CanCollide = true
                p.CanTouch = true
            end
        end
    end
end

local function applyBody(parent, pos, look)
    local bp = parent:FindFirstChild("KickHoldBP")
    if not bp then
        bp = Instance.new("BodyPosition")
        bp.Name = "KickHoldBP"
        bp.Parent = parent
    end
    bp.MaxForce = Vector3.new(math.huge, math.huge, math.huge)
    bp.P = 50000
    bp.D = 100
    bp.Position = pos
    local bg = parent:FindFirstChild("KickHoldBG")
    if not bg then
        bg = Instance.new("BodyGyro")
        bg.Name = "KickHoldBG"
        bg.MaxTorque = Vector3.new(math.huge, math.huge, math.huge)
        bg.P = 50000
        bg.D = 100
        bg.Parent = parent
    end
    bg.CFrame = CFrame.new(parent.Position, parent.Position + look)
end

local function stopKick()
    kickEnabled = false
    for _, t in ipairs(kickThreads) do
        if t then pcall(task.cancel, t) end
    end
    kickThreads = {}
    for _, player in ipairs(Players:GetPlayers()) do
        local char = player.Character
        if char then
            for _, d in ipairs(char:GetDescendants()) do
                if d.Name:find("KickHold") then pcall(function() d:Destroy() end) end
            end
            for _, partName in ipairs({"Head","Torso","UpperTorso","LowerTorso","HumanoidRootPart","Left Arm","Right Arm","Left Leg","Right Leg"}) do
                local p = char:FindFirstChild(partName)
                if p then p.CanCollide = true; p.CanTouch = true; zeroPart(p) end
            end
        end
    end
    if cFrame then
        local char = LocalPlayer.Character
        if char then
            local hrp = char:FindFirstChild("HumanoidRootPart")
            if hrp then hrp.CFrame = cFrame; zeroPart(hrp) end
        end
        cFrame = nil
    end
    workspace.FallenPartsDestroyHeight = fallenPartsDestroyHeight
end

local function kickLoop(target)
    local locked = false
    local saved = nil
    local lastRemove = 0
    local t1 = task.spawn(function()
        while kickEnabled and target and target.Parent do
            local myChar = LocalPlayer.Character
            local myRoot = myChar and myChar:FindFirstChild("HumanoidRootPart")
            if not myRoot then task.wait() continue end
            local tChar = target.Character
            local tHum = tChar and tChar:FindFirstChild("Humanoid")
            local tRoot = tChar and tChar:FindFirstChild("HumanoidRootPart")
            if not tChar or not tHum or tHum.Health <= 0 or not tRoot then
                if saved then myRoot.CFrame = saved; zeroPart(myRoot); saved = nil; cFrame = nil end
                locked = false
                task.wait()
                continue
            end
            toggleParts(tChar, true)
            applyGyro(tChar)
            if removeAntiKickEnabled and RemoveAntiKick and tick() - lastRemove > 0.6 then
                lastRemove = tick()
                task.spawn(RemoveAntiKick, tChar)
            end
            local owned = false
            for _, d in ipairs(tChar:GetDescendants()) do
                if d.Name == "PartOwner" and d:IsA("StringValue") and d.Value == LocalPlayer.Name then owned = true; break end
            end
            if owned then
                if locked then
                    locked = false
                    if saved then myRoot.CFrame = saved; zeroPart(myRoot); saved = nil; cFrame = nil end
                end
            elseif (tRoot.Position - (locked and saved and saved.Position or myRoot.Position)).Magnitude > 30 then
                if not locked then locked = true; saved = myRoot.CFrame; cFrame = myRoot.CFrame end
                myRoot.CFrame = CFrame.new(tRoot.Position) * CFrame.new(0, -15, 0)
                zeroPart(myRoot)
            elseif locked then
                locked = false
                if saved then myRoot.CFrame = saved; zeroPart(myRoot); saved = nil; cFrame = nil end
            end
            local basePos = (locked and saved and saved.Position or myRoot.Position) + Vector3.new(offsetX, offsetY, offsetZ)
            applyBody(tRoot, basePos, myRoot.CFrame.LookVector)
            task.wait()
        end
    end)
    table.insert(kickThreads, t1)

    local t2 = task.spawn(function()
        while kickEnabled and target and target.Parent do
            local tRoot = target.Character and target.Character:FindFirstChild("HumanoidRootPart")
            if tRoot then pcall(function() SNO_New:FireServer(tRoot, tRoot.CFrame) end) end
            task.wait()
        end
    end)
    table.insert(kickThreads, t2)

    local t3 = task.spawn(function()
        while kickEnabled and target and target.Parent do
            local myRoot = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
            local tRoot = target.Character and target.Character:FindFirstChild("HumanoidRootPart")
            if myRoot and tRoot then
                local lockPos = (myRoot.Position + Vector3.new(offsetX, offsetY, offsetZ))
                if (tRoot.Position - lockPos).Magnitude <= 1.5 then
                    if (tRoot.Position - myRoot.Position).Magnitude < 30 then pcall(function() DestroyLine_New:FireServer(tRoot) end) end
                end
            end
            if destroyLineWait > 0 then task.wait(destroyLineWait) else task.wait() end
        end
    end)
    table.insert(kickThreads, t3)
end

local function startKick(target)
    if not target or not target.Parent then return end
    pcall(function()
        stopKick()
        kickEnabled = true
        kickLoop(target)
    end)
end

local loopRagdollEnabled = false
local loopRagdollTask = nil
local ragdollBusy = false

local function RagdollPlayer(char)
    if not char or not char.Parent or ragdollBusy then return end
    local head = char:FindFirstChild("Head")
    local torso = char:FindFirstChild("Torso")
    local hum = char:FindFirstChild("Humanoid")
    local ragdolled = hum and hum:FindFirstChild("Ragdolled")
    if not (head and torso and ragdolled) or ragdolled.Value then return end

    ragdollBusy = true

    local folder = getToysFolder()
    local rsc = (folder and folder:FindFirstChild("RagdollRSC")) or SpawnToy("PalletLightBrown")
    local soundPart = rsc and rsc:WaitForChild("SoundPart", 0.5)
    local main = soundPart and rsc:WaitForChild("Main", 0.5)

    if not main or not SNO(soundPart) then
        ragdollBusy = false
        DestroyToy(rsc)
        return
    end

    rsc.Name = "RagdollRSC"
    for _, p in ipairs(rsc:GetChildren()) do
        if p:IsA("BasePart") then p.CanCollide = false end
    end

    if not main:FindFirstChild("RagdollBP") then
        local bp = Instance.new("BodyPosition")
        bp.Name = "RagdollBP"
        bp.D = 1500
        bp.MaxForce = Vector3.new(math.huge, math.huge, math.huge)
        bp.Position = Vector3.new(0, 100000, 0)
        bp.Parent = main
    end

    local t0 = tick()
    while true do
        soundPart.Position = torso.Position
        soundPart.AssemblyLinearVelocity = Vector3.new(0, -10, 0)
        task.wait(0.1)
        if ragdolled.Value or not main.Parent or not char.Parent
            or not head:FindFirstChild("PartOwner") or tick() - t0 > 0.5 then
            break
        end
    end

    ragdollBusy = false
end

local function StopLoopRagdoll()
    loopRagdollEnabled = false
    if loopRagdollTask then
        pcall(task.cancel, loopRagdollTask)
        loopRagdollTask = nil
    end
    ragdollBusy = false
    local folder = getToysFolder()
    if folder then
        local rsc = folder:FindFirstChild("RagdollRSC")
        if rsc then DestroyToy(rsc) end
    end
end

local function StartLoopRagdoll()
    StopLoopRagdoll()
    loopRagdollEnabled = true
    loopRagdollTask = task.spawn(function()
        while loopRagdollEnabled do
            local target = selected.kickPlayer
            local tChar = target and target.Parent and target.Character
            if tChar then
                pcall(RagdollPlayer, tChar)
            end
            task.wait(0.1)
        end
    end)
end

local function findNicePart(model)
    local fallback
    for _, p in ipairs(model:GetDescendants()) do
        if p:IsA("BasePart") and p.CanQuery and not p.Anchored and p.Name ~= "Button" then
            fallback = fallback or p
            if (p.AssemblyRootPart or p) == p then return p end
        end
    end
    return fallback
end

RemoveAntiKick = function(char, onlySticky)
    if not char or not char.Parent then return 0 end
    local removed = 0
    local seen = {}

    for _, part in ipairs(char:GetDescendants()) do
        if part:IsA("BasePart") then
            local ok, connected = pcall(part.GetConnectedParts, part)
            if ok then
                for _, cp in ipairs(connected) do
                    if cp.Name == "StickyPart" and not seen[cp] then
                        seen[cp] = true
                        for _, c in ipairs(cp:GetChildren()) do
                            if c:IsA("TouchInterest") then c:Destroy() end
                        end
                        local toy = cp.Parent
                        local nice = toy and toy:IsA("Model") and findNicePart(toy)
                        if nice and not toy:IsDescendantOf(Workspace.PlotItems) then
                            pcall(function() setOwnerRemote:FireServer(nice, nice.CFrame) end)
                        end
                        removed += 1
                    end
                end
            end
        end
    end

    if onlySticky then return removed end

    local pl = Players:GetPlayerFromCharacter(char)
    local inv = pl and Workspace:FindFirstChild(pl.Name .. "SpawnedInToys")
    local root = char:FindFirstChild("HumanoidRootPart") or char:FindFirstChild("Torso")
    if inv and root then
        for _, toy in ipairs(inv:GetChildren()) do
            if toy:IsA("Model") and (toy:GetPivot().Position - root.Position).Magnitude < 10 then
                local nice = findNicePart(toy)
                if nice then
                    for _, p in ipairs(toy:GetDescendants()) do
                        if p:IsA("BasePart") then p.CanCollide = false end
                    end
                    pcall(function() setOwnerRemote:FireServer(nice, nice.CFrame) end)
                    if not toy:FindFirstChild("StickyPart") then
                        if not nice:FindFirstChild("RscBV") then
                            local bv = Instance.new("BodyVelocity")
                            bv.Name = "RscBV"
                            bv.Velocity = Vector3.new(0, -50000, 0)
                            bv.MaxForce = Vector3.new(math.huge, math.huge, math.huge)
                            bv.Parent = nice
                        end
                        toy:PivotTo(CFrame.new(0, -50000, 0))
                        task.delay(1, function()
                            pcall(function() DestroyLine_New:FireServer(nice) end)
                        end)
                    end
                end
            end
        end
    end
    return removed
end

local TargetBox = TargetTab:AddLeftGroupbox("Target", "crosshair")
local KickBox = TargetTab:AddLeftGroupbox("Action", "swords")
local KickSettingsBox = TargetTab:AddRightGroupbox("Kick Settings", "settings")

local dropdown = TargetBox:AddDropdown("TargetPlayer", {
    Text = "Select Target",
    Values = getPlayerList(),
    Default = 1,
    Callback = function(v) selected.kickPlayer = playerFromString(v) end,
})

local notifySettings = {
    TargetLeft = true,
    TargetKicked = true,
    AllLeft = false,
    AllKicked = false,
}

local NotifyBox = SettingsTab:AddRightGroupbox("Notifications", "bell")

NotifyBox:AddToggle("TargetLeftNotify", {
    Text = "Target Left The Game",
    Default = true,
    Callback = function(v) notifySettings.TargetLeft = v end
})

NotifyBox:AddToggle("TargetKickedNotify", {
    Text = "Target Has Been Kicked",
    Default = true,
    Callback = function(v) notifySettings.TargetKicked = v end
})

NotifyBox:AddDivider()

NotifyBox:AddToggle("AllLeftNotify", {
    Text = "All Players Left The Game",
    Default = false,
    Callback = function(v) notifySettings.AllLeft = v end
})

NotifyBox:AddToggle("AllKickedNotify", {
    Text = "All Players Has Been Kicked",
    Default = false,
    Callback = function(v) notifySettings.AllKicked = v end
})

Players.PlayerRemoving:Connect(function(player)
    task.wait(0.2)
    local kicked = Workspace:FindFirstChild("BlackHoleKick") ~= nil
    local isTarget = (selected.kickPlayer == player)

    if isTarget then
        if kicked and notifySettings.TargetKicked then
            Library:Notify({
                Title = "Target",
                Description = player.DisplayName .. " (" .. player.Name .. ") has been kicked",
                Time = 3,
            })
        elseif not kicked and notifySettings.TargetLeft then
            Library:Notify({
                Title = "Target",
                Description = player.DisplayName .. " (" .. player.Name .. ") left the game",
                Time = 3,
            })
        end
    else
        if kicked and notifySettings.AllKicked then
            Library:Notify({
                Title = "Kick Notify",
                Description = player.DisplayName .. " (" .. player.Name .. ") has been kicked",
                Time = 3,
            })
        elseif not kicked and notifySettings.AllLeft then
            Library:Notify({
                Title = "Leave Notify",
                Description = player.DisplayName .. " (" .. player.Name .. ") left the game",
                Time = 3,
            })
        end
    end

    if isTarget then
        selected.kickPlayer = nil
    end
end)

MainToggle = KickBox:AddToggle("EnableKick", {
    Text = "Enable Kick",
    Default = false,
    Callback = function(state)
        if state then
            if not selected.kickPlayer or not selected.kickPlayer.Parent then
                Library:Notify({ Title = "Error", Description = "Pick target first", Time = 2 })
                MainToggle:SetValue(false)
                return
            end
            startKick(selected.kickPlayer)
        else
            stopKick()
        end
    end,
})

LoopRagdollToggle = KickSettingsBox:AddToggle("LoopRagdoll", {
    Text = "Loop Ragdoll Target",
    Default = false,
    Callback = function(state)
        if state then
            if not selected.kickPlayer or not selected.kickPlayer.Parent then
                Library:Notify({ Title = "Error", Description = "Pick target first", Time = 2 })
                if LoopRagdollToggle then LoopRagdollToggle:SetValue(false) end
                return
            end
            StartLoopRagdoll()
        else
            StopLoopRagdoll()
        end
    end,
})

KickSettingsBox:AddToggle("RemoveAntiKick", {
    Text = "Remove Anti-Kick",
    Default = true,
    Callback = function(state)
        removeAntiKickEnabled = state
    end,
})

KickSettingsBox:AddDivider()

KickSettingsBox:AddLabel("Destroy Line Delay", true)
KickSettingsBox:AddSlider("DestroyLineDelay", {
    Text = "Delay (0 = fastest | 0.02 = slowest)",
    Min = 0, Max = 0.02, Default = 0.01, Rounding = 3,
    Callback = function(v) destroyLineWait = v end,
})

KickSettingsBox:AddDivider()

KickSettingsBox:AddLabel("Position Offset", true)
KickSettingsBox:AddSlider("OffX", { Text = "X Offset", Min = -10, Max = 10, Default = 0, Rounding = 0, Callback = function(v) offsetX = v end })
KickSettingsBox:AddSlider("OffY", { Text = "Y Offset", Min = -20, Max = 20, Default = 15, Rounding = 0, Callback = function(v) offsetY = v end })
KickSettingsBox:AddSlider("OffZ", { Text = "Z Offset", Min = -10, Max = 10, Default = 5, Rounding = 0, Callback = function(v) offsetZ = v end })

local function updateTargetDropdown()
    local currentVal = dropdown.Value
    local newList = getPlayerList()
    if #newList > 0 then
        dropdown:SetValues(newList)
        if currentVal and table.find(newList, currentVal) then
            dropdown:SetValue(currentVal)
        end
    end
end

Players.PlayerAdded:Connect(updateTargetDropdown)
Players.PlayerRemoving:Connect(updateTargetDropdown)

local MenuBox = SettingsTab:AddLeftGroupbox("Menu", "wrench")
MenuBox:AddButton("Unload", function()
    Library:Unload()
end)

local WatermarkBox = SettingsTab:AddLeftGroupbox("Watermark", "monitor")
local WatermarkFrame

WatermarkBox:AddToggle("WatermarkEnabled", {
    Text = "Show Watermark",
    Default = true,
    Callback = function(v)
        if WatermarkFrame then
            WatermarkFrame.Visible = v
        end
    end
})

ThemeManager:SetLibrary(Library)
SaveManager:SetLibrary(Library)
SaveManager:IgnoreThemeSettings()
ThemeManager:SetFolder("MiniScript")
SaveManager:SetFolder("MiniScript/Configs")
SaveManager:BuildConfigSection(SettingsTab)
ThemeManager:ApplyToTab(SettingsTab)

local charConn = LocalPlayer.CharacterAdded:Connect(function()
    task.wait(0.5)
    antiGrabActive = false
    if antiGrabEnabled then runAntiGrab() end
end)

local teleportConn = LocalPlayer.OnTeleport:Connect(function()
    ToggleAntiGrab(false)
    ToggleAntiExplosion(false)
    ToggleGucciAntiGrab(false)
    ToggleAntiBlobman(false)
    StopAntiKick()
    StopAntiNet()
    StopLoopRagdoll()
    ToggleStickyESP(false)
    stopKick()
    ToggleAntiLag(false)
    StopAutoAntiLag()
    StopLineLag()
    StopPacketLag()
end)

Library:OnUnload(function()
    SetThirdPerson(false)
    SetFOV(false)
    fovConn:Disconnect()
    pcldEnabled = false
    clearPCLD()
    ToggleAntiGrab(false)
    ToggleAntiExplosion(false)
    ToggleGucciAntiGrab(false)
    ToggleAntiBlobman(false)
    StopAntiKick()
    StopAntiNet()
    StopLoopRagdoll()
    ToggleStickyESP(false)
    stopKick()
    ToggleAntiLag(false)
    StopAutoAntiLag()
    StopLineLag()
    StopPacketLag()
    autoAntiLagConn:Disconnect()
    heldConn:Disconnect()
    charConn:Disconnect()
    teleportConn:Disconnect()
end)

Library.ToggleKeybind = Enum.KeyCode.RightShift

local Stats = game:GetService("Stats")
local TweenService = game:GetService("TweenService")
local UserInputServiceWM = game:GetService("UserInputService")

local WatermarkGui = Instance.new("ScreenGui")
WatermarkGui.Name = "WatermarkGui"
WatermarkGui.ResetOnSpawn = false
WatermarkGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
WatermarkGui.Parent = LocalPlayer:WaitForChild("PlayerGui")

WatermarkFrame = Instance.new("Frame")
WatermarkFrame.Name = "WatermarkFrame"
WatermarkFrame.Size = UDim2.new(0, 0, 0, 26)
WatermarkFrame.Position = UDim2.new(0, 840, 0, 0)
WatermarkFrame.BackgroundColor3 = Color3.fromRGB(18, 18, 18)
WatermarkFrame.BackgroundTransparency = 0
WatermarkFrame.BorderSizePixel = 0
WatermarkFrame.AutomaticSize = Enum.AutomaticSize.X
WatermarkFrame.Parent = WatermarkGui

local WMCorner = Instance.new("UICorner")
WMCorner.CornerRadius = UDim.new(1, 0)
WMCorner.Parent = WatermarkFrame

local WMStroke = Instance.new("UIStroke")
WMStroke.Color = Color3.fromRGB(255, 215, 0)
WMStroke.Thickness = 1
WMStroke.Transparency = 0.4
WMStroke.Parent = WatermarkFrame

local WMList = Instance.new("UIListLayout")
WMList.FillDirection = Enum.FillDirection.Horizontal
WMList.VerticalAlignment = Enum.VerticalAlignment.Center
WMList.SortOrder = Enum.SortOrder.LayoutOrder
WMList.Padding = UDim.new(0, 6)
WMList.Parent = WatermarkFrame

local WMPadding = Instance.new("UIPadding")
WMPadding.PaddingLeft = UDim.new(0, 8)
WMPadding.PaddingRight = UDim.new(0, 10)
WMPadding.Parent = WatermarkFrame

local WMIcon = Instance.new("ImageLabel")
WMIcon.Name = "Icon"
WMIcon.Size = UDim2.new(0, 14, 0, 14)
WMIcon.BackgroundTransparency = 1
WMIcon.Image = "rbxassetid://10723416652"
WMIcon.ImageColor3 = Color3.fromRGB(255, 215, 0)
WMIcon.LayoutOrder = 1
WMIcon.Parent = WatermarkFrame

local WMLabel = Instance.new("TextLabel")
WMLabel.Name = "InfoLabel"
WMLabel.Size = UDim2.new(0, 0, 1, 0)
WMLabel.AutomaticSize = Enum.AutomaticSize.X
WMLabel.BackgroundTransparency = 1
WMLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
WMLabel.TextSize = 13
WMLabel.FontFace = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Bold)
WMLabel.LayoutOrder = 2
WMLabel.Parent = WatermarkFrame

local wmDragging, wmDragInput, wmDragStart, wmStartPos
local wmTweenInfo = TweenInfo.new(0.08, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local function wmUpdateDrag(input)
    local delta = input.Position - wmDragStart
    local targetPos = UDim2.new(wmStartPos.X.Scale, wmStartPos.X.Offset + delta.X, wmStartPos.Y.Scale, wmStartPos.Y.Offset + delta.Y)
    TweenService:Create(WatermarkFrame, wmTweenInfo, {Position = targetPos}):Play()
end

WatermarkFrame.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
        wmDragging = true
        wmDragStart = input.Position
        wmStartPos = WatermarkFrame.Position
        input.Changed:Connect(function()
            if input.UserInputState == Enum.UserInputState.End then
                wmDragging = false
            end
        end)
    end
end)

WatermarkFrame.InputChanged:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
        wmDragInput = input
    end
end)

UserInputServiceWM.InputChanged:Connect(function(input)
    if input == wmDragInput and wmDragging then
        wmUpdateDrag(input)
    end
end)

task.spawn(function()
    local frames = 0
    local lastTime = os.clock()
    local ping = 0
    local sessionStart = os.clock()

    while WatermarkFrame and WatermarkFrame.Parent do
        RunService.RenderStepped:Wait()
        frames = frames + 1
        local now = os.clock()

        if now - lastTime >= 0.2 then
            local fps = math.round(frames / (now - lastTime))
            frames = 0
            lastTime = now

            pcall(function()
                ping = math.round(Stats.Network.ServerStatsItem["Data Ping"]:GetValue())
            end)

            local elapsed = math.floor(now - sessionStart)
            local minutes = math.floor(elapsed / 60)
            local seconds = elapsed % 60
            local hours = math.floor(minutes / 60)
            minutes = minutes % 60

            local timeStr
            if hours > 0 then
                timeStr = string.format("%02d:%02d:%02d", hours, minutes, seconds)
            else
                timeStr = string.format("%02d:%02d", minutes, seconds)
            end

            WMLabel.Text = string.format("%d ms | %d fps | %s", ping, fps, timeStr)
        end
    end
end)
