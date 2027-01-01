-- Garou Oreo / Lix tech, mobile + PC. Sequence and delays are a trial, not verified in-game.
-- Oreo: 3x M1 -> jump above their head -> uppercut -> camera 180 -> jump + dash (no shiftlock)
-- Skill 2 form: skill 2 -> wait for its animation to end -> Oreo dash (jump + dash, spin 180 mid dash, home in)
-- Lix: 3x M1 -> mini uppercut -> shiftlock off -> camera 180 -> jump + back dash -> shiftlock on mid dash
--      (shiftlock must be ON before it starts)
local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local VIM = game:GetService("VirtualInputManager")
local GuiService = game:GetService("GuiService")

local env = (getgenv and getgenv()) or _G
if env.TSBTechStop then env.TSBTechStop() end

local M1_GAP, TAP, HIT_RADIUS = 0.32, 0.05, 40
local autoMode = true
local skillWait = 2.0 -- skill 2: fixed wait, only used when no animation is seen
local s2Lead = 0 -- skill 2: dash this long before its animation ends; a shorter animation dashes as soon as it is seen
local S2_START_WINDOW, S2_SETTLE, S2_MAX = 0.6, 0.06, 4 -- seconds: to start, gap to a follow-up, cap; guesses
local upperWait = 0.25 -- after the 4th M1, so the uppercut comes out before the dash
local shiftWait = 0.05 -- Lix: dash seen to shiftlock on again, guess
local headTime = 0.35 -- Lix: longest time spent getting above their head before the uppercut, guess; 0 = off
local HEAD_HEIGHT, HEAD_RADIUS = 2, 2 -- studs above and beside their root; not measured in-game
local twistWait, TWIST_BACK = 0.15, 0.08 -- Twisted: 4th M1 to dash, step back inside it; guesses
local supaWait = 0.3 -- Supa: uppercut animation seen to dash
local supaTiles = 1.5 -- Supa: dash distance in "ô" before shiftlock goes back on
local OREO_TURN_AFTER, OREO_SPIN, OREO_STEER = 0.1, 0.12, 0.2 -- seconds: dash to turn, the 180, homing; guesses
local DASH_SPEED, DASH_TIMEOUT = 45, 0.8 -- studs/s and seconds, not measured in-game
local autoTech = "oreo" -- what 3 manual M1s start
local shiftOff = false
local DIRS = { { "Tới", 0, -1 }, { "Lùi", 0, 1 }, { "Trái", -1, 0 }, { "Phải", 1, 0 } }
local dirIndex = 1 -- Oreo dashes forward
local lixDir = 2 -- Lix dashes back
local lixDashWait = 0.1 -- Lix: jump to dash, guess
local player = Players.LocalPlayer
local STEPS = {
    { "M1", "nút đánh" }, { "Jump", "nút nhảy" }, { "Dash", "nút dash" },
    { "Stick", "TÂM cần di chuyển" }, { "Up", "MÉP TRÊN cần di chuyển" }, { "S2", "chiêu 2" },
    { "S1", "chiêu 1" }, { "S3", "chiêu 3" }, { "Shift", "nút shiftlock" },
}
local points, down, connections = {}, {}, {}
local generation, running, seen, nextId = 0, false, 0, 20
local chain, lastTap, ignoreUntil, calIndex = 0, 0, 0, 1
-- your own skill 3 cancels the running tech and pauses auto tech
local S3_HOLD = 1.5 -- seconds without auto tech after skill 3, guess
local interrupted, pressesS3, s3Until = false, false, 0
do
    -- ép chế độ khi cần: getgenv().MiruTechPC = true hoặc false (trước khi chạy script)
    local isPC = env.MiruTechPC
    if isPC == nil then
        isPC = UIS.KeyboardEnabled and UIS.MouseEnabled and not UIS.TouchEnabled
    end
    env.MiruTechIsPC = isPC

    if isPC then
        -- phím của game, chưa kiểm chứng trong TSB: đổi ở đây nếu bạn đặt khác
        local KEYS = {
            Jump = Enum.KeyCode.Space, Dash = Enum.KeyCode.Q, Shift = Enum.KeyCode.LeftShift,
            S1 = Enum.KeyCode.One, S2 = Enum.KeyCode.Two, S3 = Enum.KeyCode.Three,
        }
        local MOVE = { Enum.KeyCode.W, Enum.KeyCode.S, Enum.KeyCode.A, Enum.KeyCode.D }
        local input = VIM
        local active = {} -- touch id -> nút đang được giữ

        -- toạ độ giả: x chỉ để nhận ra nút; cần di chuyển có tâm (1000, 1000), bán kính 100
        local names = { "M1", "Jump", "Dash", "S1", "S2", "Shift", "S3" }
        for i, name in ipairs(names) do points[name] = { x = i, y = 0 } end
        points.Stick, points.Up = { x = 1000, y = 1000 }, { x = 1000, y = 900 }

        local function key(code, isDown) input:SendKeyEvent(isDown, code, false, game) end
        local function mouse(isDown)
            local size = workspace.CurrentCamera.ViewportSize
            input:SendMouseButtonEvent(size.X / 2, size.Y / 2, 0, isDown, game, 0)
        end
        -- nhả cả phím bạn đang giữ, để hướng dash không bị lệch
        local function releaseMove()
            for _, code in ipairs(MOVE) do key(code, false) end
        end

        -- thay dịch vụ cảm ứng: phần còn lại của script giữ nguyên
        VIM = {
            SendTouchEvent = function(_, id, state, x, y)
                if state == 0 then
                    local name = x == 1000 and "Stick" or names[x]
                    active[id] = name
                    if name == "Stick" then releaseMove()
                    elseif name == "M1" then mouse(true)
                    else key(KEYS[name], true) end
                elseif state == 1 and active[id] == "Stick" then
                    releaseMove()
                    if y < 1000 then key(Enum.KeyCode.W, true) end
                    if y > 1000 then key(Enum.KeyCode.S, true) end
                    if x < 1000 then key(Enum.KeyCode.A, true) end
                    if x > 1000 then key(Enum.KeyCode.D, true) end
                elseif state == 2 then
                    local name = active[id]
                    active[id] = nil
                    if name == "Stick" then releaseMove()
                    elseif name == "M1" then mouse(false)
                    elseif name then key(KEYS[name], false) end
                end
            end,
        }
    end
end

local RunService = game:GetService("RunService")
local LOCK_RANGE = 60 -- studs, untuned
local lockTarget, lockFlipped = nil, false
local showLock = function() end -- replaced once the buttons exist

local function unlock()
    lockTarget, lockFlipped = nil, false
    showLock()
    RunService:UnbindFromRenderStep("MiruTechLock")
end

local function ready()
    for _, s in ipairs(STEPS) do
        if not points[s[1]] then return false end
    end
    return true
end
local function inset() return GuiService:GetGuiInset().Y end

local function touchDown(name, x, y)
    nextId = nextId + 1
    down[name] = { id = nextId, x = x, y = y }
    VIM:SendTouchEvent(nextId, 0, x, y)
end
local function touchUp(name)
    local t = down[name]
    if not t then return end
    down[name] = nil
    VIM:SendTouchEvent(t.id, 2, t.x, t.y)
end
local function releaseAll()
    for _, name in ipairs({ "M1", "Jump", "Dash", "Stick", "S1", "S2", "S3", "Shift" }) do touchUp(name) end
end
-- turns shiftlock back on if a run was cut off while it was off
local function restoreShift()
    if not shiftOff then return end
    shiftOff = false
    touchDown("Shift", points.Shift.x, points.Shift.y)
    task.delay(TAP, touchUp, "Shift")
end
local function stop()
    generation = generation + 1
    running = false
    unlock()
    releaseAll()
    restoreShift()
end

local function sleep(seconds, id)
    local untilTime = os.clock() + seconds
    repeat
        task.wait()
        if id ~= generation or interrupted then error("cancelled", 0) end
    until os.clock() >= untilTime
end
local function press(name, id)
    touchDown(name, points[name].x, points[name].y)
    sleep(TAP, id)
    touchUp(name)
end
-- the stick stays held until released
local function pushStick(dir, id)
    local c, r = points.Stick, math.abs(points.Stick.y - points.Up.y)
    touchDown("Stick", c.x, c.y)
    sleep(0, id)
    down.Stick.x, down.Stick.y = c.x + dir[2] * r, c.y + dir[3] * r
    VIM:SendTouchEvent(down.Stick.id, 1, down.Stick.x, down.Stick.y)
end
-- push the stick toward dir, then dash
local function dash(dir, id, after, lead)
    pushStick(dir, id)
    sleep(lead or 0, id) -- time for the game to read the stick before the dash
    press("Dash", id)
    sleep(after or 0.1, id)
end

local function turnCamera(degrees)
    local camera = workspace.CurrentCamera
    local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
    if not root then error("no character", 0) end
    local p = root.Position
    camera.CFrame = CFrame.new(p) * CFrame.Angles(0, math.rad(degrees), 0)
        * CFrame.new(-p) * camera.CFrame
end

-- true once the character moves sideways faster than walking, judged from its position
local function waitDash(id)
    local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
    if not root then error("no character", 0) end
    local flat = Vector3.new(1, 0, 1)
    local last, lastTime = root.Position, os.clock()
    local deadline = lastTime + DASH_TIMEOUT
    while os.clock() < deadline do
        sleep(0.03, id)
        local now = os.clock()
        local speed = ((root.Position - last) * flat).Magnitude / (now - lastTime)
        if speed >= DASH_SPEED then return true end
        last, lastTime = root.Position, now
    end
    return false
end

-- nearest living humanoid around the player, so training dummies count too
local function findTarget()
    local character = player.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if not root then return nil end
    local params = OverlapParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = { character }
    local best, bestDistance = nil, math.huge
    for _, part in ipairs(workspace:GetPartBoundsInRadius(root.Position, LOCK_RANGE, params)) do
        local model = part:FindFirstAncestorOfClass("Model")
        local humanoid = model and model:FindFirstChildOfClass("Humanoid")
        local other = model and model:FindFirstChild("HumanoidRootPart")
        if humanoid and other and humanoid.Health > 0 then
            local distance = (other.Position - root.Position).Magnitude
            if distance < bestDistance then
                best, bestDistance = model, distance
            end
        end
    end
    return best
end

local function yaw(v) return math.atan2(-v.X, -v.Z) end

-- faces the target until the camera flip, then keeps the camera turned away from it
local function aim()
    if not lockTarget then return end
    local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
    local other = lockTarget:FindFirstChild("HumanoidRootPart")
    local humanoid = lockTarget:FindFirstChildOfClass("Humanoid")
    if not (root and other and humanoid and humanoid.Health > 0 and lockTarget:IsDescendantOf(workspace)) then
        unlock()
        return
    end
    local offset = (other.Position - root.Position) * Vector3.new(1, 0, 1)
    if offset.Magnitude < 0.5 then return end
    local direction = lockFlipped and -offset.Unit or offset.Unit
    local look = workspace.CurrentCamera.CFrame.LookVector
    turnCamera(math.deg(yaw(direction) - yaw(look)))
    if not lockFlipped then
        root.CFrame = CFrame.lookAt(root.Position, root.Position + direction)
    end
end

local function lockOn(target)
    lockTarget = target
    RunService:BindToRenderStep("MiruTechLock", Enum.RenderPriority.Camera.Value + 1, aim)
    showLock()
end
-- returns false when there is nothing in range to lock onto
local function lockNearest()
    local target = findTarget()
    if not target then return false end
    lockOn(target)
    return true
end

local BG = Color3.fromRGB(96, 99, 108)
local IDLE, ACCENT = Color3.fromRGB(64, 66, 74), Color3.fromRGB(158, 163, 176)
local DANGER = Color3.fromRGB(150, 78, 86)
local WHITE = Color3.new(1, 1, 1)
local glassOn = env.MiruTechGlass ~= false
local glassed = {}

local gui = Instance.new("ScreenGui")
gui.Name, gui.ResetOnSpawn, gui.DisplayOrder = "MiruTech", false, 100
gui.Parent = (gethui and gethui()) or player:WaitForChild("PlayerGui")

local function glass(obj, transparency)
    local shade = Instance.new("UIGradient")
    shade.Rotation = 90
    shade.Color = ColorSequence.new(WHITE, Color3.fromRGB(185, 188, 198))
    shade.Parent = obj
    local rim = Instance.new("UIStroke")
    rim.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    rim.Color, rim.Transparency = WHITE, 0.6
    rim.Parent = obj
    local function redraw()
        obj.BackgroundTransparency = glassOn and transparency or 0
        shade.Enabled, rim.Enabled = glassOn, glassOn
    end
    redraw()
    table.insert(glassed, redraw)
end

local function make(class, parent, x, y, w, h, text, color)
    local o = Instance.new(class)
    o.Position, o.Size = UDim2.new(0, x, 0, y), UDim2.new(0, w, 0, h)
    o.BackgroundColor3, o.BorderSizePixel = color or IDLE, 0
    if text then
        o.Text, o.TextColor3, o.TextSize = text, WHITE, 13
        o.Font, o.TextWrapped = Enum.Font.GothamBold, true
    end
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 10)
    corner.Parent = o
    o.Parent = parent
    if class ~= "TextLabel" and class ~= "ImageLabel" then glass(o, 0.3) end
    return o
end

local panel = make("Frame", gui, 8, 68, 392, 338, nil, BG)
panel.Active = true
local title = make("TextLabel", panel, 12, 0, 120, 36, "miru tech")
title.BackgroundTransparency, title.TextSize, title.Active = 1, 15, true
title.TextXAlignment = Enum.TextXAlignment.Left
local glassBtn = make("TextButton", panel, 140, 6, 52, 26, "Kính")
local status = make("TextLabel", panel, 8, 272, 184, 22, "Vào tab Cài đặt, bấm Cài nút")
status.BackgroundTransparency, status.TextSize = 1, 11
local oreo = make("TextButton", panel, 8, 40, 84, 40, "OREO", ACCENT)
local lockBtn = make("TextButton", panel, 96, 40, 56, 40, "Lock TẮT")
local lockFloat = make("TextButton", gui, 408, 100, 52, 52, "LOCK", IDLE)
lockFloat:FindFirstChildOfClass("UICorner").CornerRadius = UDim.new(1, 0)
local minusH = make("TextButton", panel, 200, 212, 36, 26, "-")
local labelH = make("TextLabel", panel, 240, 212, 104, 26, "Lên đầu: 0.35s")
local plusH = make("TextButton", panel, 348, 212, 36, 26, "+")
local minusK = make("TextButton", panel, 200, 242, 36, 26, "-")
local labelK = make("TextLabel", panel, 240, 242, 104, 26, "Lethal: 1.50 ô")
local plusK = make("TextButton", panel, 348, 242, 36, 26, "+")
local supaBtn = make("TextButton", panel, 200, 272, 184, 22, "SUPA", ACCENT)
local lixFloat = make("TextButton", gui, 408, 160, 52, 52, "LIX", ACCENT)
lixFloat:FindFirstChildOfClass("UICorner").CornerRadius = UDim.new(1, 0)
local oreoFloat = make("TextButton", gui, 408, 160, 52, 52, "OREO", ACCENT)
oreoFloat:FindFirstChildOfClass("UICorner").CornerRadius = UDim.new(1, 0)
local supaFloat = make("TextButton", gui, 408, 220, 52, 52, "SUPA", ACCENT)
supaFloat:FindFirstChildOfClass("UICorner").CornerRadius = UDim.new(1, 0)
local autoBtn = make("TextButton", panel, 8, 86, 184, 26, "Tự bật: BẬT")
local calibrate = make("TextButton", panel, 8, 118, 89, 26, "Cài nút")
local stopBtn = make("TextButton", panel, 103, 118, 89, 26, "STOP", DANGER)
local dirBtn = make("TextButton", panel, 8, 150, 184, 26, "Hướng dash: Tới")
local oreo2 = make("TextButton", panel, 8, 182, 184, 26, "OREO chiêu 2", ACCENT)
local minus = make("TextButton", panel, 8, 212, 40, 26, "-")
local label = make("TextLabel", panel, 54, 212, 92, 26, "Dự phòng: 2.0s")
local plus = make("TextButton", panel, 152, 212, 40, 26, "+")
local minusU = make("TextButton", panel, 8, 242, 40, 26, "-")
local labelU = make("TextLabel", panel, 54, 242, 92, 26, "Uppercut: 0.25s")
local plusU = make("TextButton", panel, 152, 242, 40, 26, "+")
local hideBtn = make("TextButton", panel, 156, 40, 36, 40, "—")
local lixBtn = make("TextButton", panel, 200, 40, 184, 40, "LIX", ACCENT)
local lixDirBtn = make("TextButton", panel, 200, 86, 184, 26, "Dash Lix: Lùi")
local minusS = make("TextButton", panel, 200, 118, 36, 26, "-")
local labelS = make("TextLabel", panel, 240, 118, 104, 26, "Shift: 0.05s")
local plusS = make("TextButton", panel, 348, 118, 36, 26, "+")
local autoTechBtn = make("TextButton", panel, 200, 150, 184, 26, "3 M1 tự chạy: OREO")
local minusL = make("TextButton", panel, 200, 182, 36, 26, "-")
local labelL = make("TextLabel", panel, 240, 182, 104, 26, "Chờ dash: 0.10s")
local plusL = make("TextButton", panel, 348, 182, 36, 26, "+")

local twistBtn = make("TextButton", panel, 0, 0, 52, 26, "TWIST", ACCENT)
local twistFloat = make("TextButton", gui, 408, 280, 52, 52, "TWIST", ACCENT)
twistFloat:FindFirstChildOfClass("UICorner").CornerRadius = UDim.new(1, 0)
local s2Float = make("TextButton", gui, 408, 340, 52, 52, "S2", ACCENT)
s2Float:FindFirstChildOfClass("UICorner").CornerRadius = UDim.new(1, 0)
local minusT = make("TextButton", panel, 0, 0, 36, 26, "-")
local labelT = make("TextLabel", panel, 0, 0, 104, 26, "Twisted: 0.15s")
local plusT = make("TextButton", panel, 0, 0, 36, 26, "+")

local minusE = make("TextButton", panel, 0, 0, 36, 26, "-")
local labelE = make("TextLabel", panel, 0, 0, 104, 26, "Dash sớm: 0.00s")
local plusE = make("TextButton", panel, 0, 0, 36, 26, "+")

-- the menu is scaled up, but never past the screen
local panelScale = Instance.new("UIScale")
panelScale.Parent = panel
do
    local screen = workspace.CurrentCamera.ViewportSize
    panelScale.Scale = math.max(0.5, math.min(1.3, (screen.X - 16) / 500, (screen.Y - 60) / 312))
end

local toggle = make("TextButton", gui, 408, 40, 52, 52, "miru", ACCENT)
toggle.Active = true
toggle:FindFirstChildOfClass("UICorner").CornerRadius = UDim.new(1, 0)
-- round buttons sit in a row at the top middle, away from the game's buttons
for i, button in ipairs({ lockFloat, oreoFloat, lixFloat, supaFloat, twistFloat, s2Float }) do
    button.Position = UDim2.new(0.5, -150 + i * 60, 0, 8)
end
toggle.Position = env.MiruTechPosition or UDim2.new(0.5, -150, 0, 8)

do
    -- Paste the base64 from the old file between the brackets to embed the icon again.
    -- Left empty, the image the old script already saved on the device is used.
    local ICON = [[]]
    local ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    pcall(function()
        if ICON ~= "" then
            local out, buffer, bits = {}, 0, 0
            for char in ICON:gmatch("[A-Za-z0-9+/]") do
                buffer = buffer * 64 + ALPHABET:find(char, 1, true) - 1
                bits += 6
                if bits >= 8 then
                    bits -= 8
                    table.insert(out, string.char(math.floor(buffer / 2 ^ bits)))
                    buffer %= 2 ^ bits
                end
            end
            writefile("miru_changes_icon.jpg", table.concat(out))
        end
        local asset = getcustomasset("miru_changes_icon.jpg") -- errors if the file is missing
        local image = make("ImageLabel", toggle, 0, 0, 52, 52)
        image.BackgroundTransparency = 1
        image.Image = asset
        image:FindFirstChildOfClass("UICorner").CornerRadius = UDim.new(1, 0)
        toggle.Text = ""
    end)
end

local overlay = make("TextButton", gui, 0, 0, 0, 0, "", Color3.new(0, 0, 0))
overlay.Size, overlay.Visible, overlay.ZIndex = UDim2.new(1, 0, 1, 0), false, 20
table.remove(glassed) -- the calibration overlay keeps its own transparency
overlay.BackgroundTransparency = 0.7
overlay:FindFirstChildOfClass("UIGradient"):Destroy()
overlay:FindFirstChildOfClass("UIStroke"):Destroy()

-- jumps with Jump held and walks forward until above the target, or until headTime runs out
local function jumpOnHead(target, id)
    touchDown("Jump", points.Jump.x, points.Jump.y)
    pushStick(DIRS[1], id)
    local deadline = os.clock() + headTime
    while target and os.clock() < deadline do
        local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
        local other = target:FindFirstChild("HumanoidRootPart")
        if not (root and other) then break end
        local offset = other.Position - root.Position
        local above = -offset.Y >= HEAD_HEIGHT
        local flat = offset * Vector3.new(1, 0, 1)
        local distance = flat.Magnitude
        if above and distance <= HEAD_RADIUS then break end
        -- keep "forward" pointing at them
        if distance > 0.5 then
            turnCamera(math.deg(yaw(flat) - yaw(workspace.CurrentCamera.CFrame.LookVector)))
        end
        sleep(0, id)
    end
    touchUp("Stick")
end

-- turns the camera and the character together, so the running dash changes direction with them
local function face(direction)
    local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
    if not root then error("no character", 0) end
    turnCamera(math.deg(yaw(direction) - yaw(workspace.CurrentCamera.CFrame.LookVector)))
    root.CFrame = CFrame.lookAt(root.Position, root.Position + direction.Unit)
end

-- Oreo: dash toward them, spin 180 during the dash, then home in on their body
local function oreoDash(startDir, target, id)
    local flat = Vector3.new(1, 0, 1)
    local from = (startDir or workspace.CurrentCamera.CFrame.LookVector * flat).Unit
    face(from)
    sleep(0, id)
    touchDown("Jump", points.Jump.x, points.Jump.y)
    sleep(lixDashWait, id)
    dash(DIRS[dirIndex], id, OREO_TURN_AFTER, 0.05)
    local started = os.clock()
    repeat
        local alpha = math.min(1, (os.clock() - started) / OREO_SPIN)
        face(CFrame.Angles(0, math.pi * alpha, 0):VectorToWorldSpace(from))
        sleep(0, id)
    until alpha >= 1
    started = os.clock()
    while os.clock() - started < OREO_STEER do
        local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
        local other = target and target:FindFirstChild("HumanoidRootPart")
        if root and other then
            local toThem = (other.Position - root.Position) * flat
            if toThem.Magnitude > 1 then face(toThem) end
        end
        sleep(0, id)
    end
end

-- Supa: after 3 M1 -> jump + M1 (uppercut) -> wait for the uppercut animation -> forward dash through the
-- game's Communicate remote -> tilt the body and stick to the target. Method and values (animation ids,
-- remote arguments, tilt, 0.3 studs, 0.4 s) come from Merebennie's stick dash script; not verified in-game.
local UPPERCUT_IDS = { "10503381238", "13379003796" }
local function supa(target, id)
    local RANGE, STICK_TIME = 20, 0.4 -- studs, seconds
    local character = player.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    local root = character and character:FindFirstChild("HumanoidRootPart")
    local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
    local other = target and target:FindFirstChild("HumanoidRootPart")
    if not (animator and root) then error("no character", 0) end
    if not (other and (other.Position - root.Position).Magnitude < RANGE) then error("không có mục tiêu gần", 0) end

    local seenUppercut = false
    local link = animator.AnimationPlayed:Connect(function(track)
        local animation = track.Animation
        for _, wanted in ipairs(UPPERCUT_IDS) do
            if animation and string.find(tostring(animation.AnimationId), wanted, 1, true) then seenUppercut = true end
        end
    end)
    local ok, err = pcall(function()
        touchDown("Jump", points.Jump.x, points.Jump.y)
        sleep(0.03, id) -- the game must see jump held before the M1, or no uppercut
        press("M1", id)
        local giveUp = os.clock() + 1
        while not seenUppercut and os.clock() < giveUp do sleep(0, id) end
        touchUp("Jump")
        if not seenUppercut then error("không ra uppercut", 0) end
        sleep(supaWait, id)
    end)
    link:Disconnect()
    if not ok then error(err, 0) end

    local speed, power = humanoid.WalkSpeed, humanoid.JumpPower
    local stand, rotate = humanoid.PlatformStand, humanoid.AutoRotate
    ok, err = pcall(function()
        humanoid.WalkSpeed, humanoid.JumpPower = 0, 0
        humanoid.PlatformStand, humanoid.AutoRotate = true, false
        for _, object in ipairs(character:GetDescendants()) do
            if object:IsA("BodyMover") or object:IsA("VectorForce") or object:IsA("AlignPosition")
                or object:IsA("AlignOrientation") or object:IsA("LinearVelocity") or object:IsA("AngularVelocity") then
                object:Destroy()
            end
        end
        local remote = character:FindFirstChild("Communicate")
        if not remote then error("không thấy Communicate", 0) end
        remote:FireServer({ Dash = Enum.KeyCode.W, Key = Enum.KeyCode.Q, Goal = "KeyPress" })
        if getnilinstances then
            for _, object in ipairs(getnilinstances()) do
                if object.ClassName == "BodyVelocity" and object.Name == "moveme" then
                    remote:FireServer({ Goal = "delete bv", BV = object })
                    break
                end
            end
        end
        humanoid:ChangeState(Enum.HumanoidStateType.Physics)
        local tilt = CFrame.Angles(math.rad(env.MiruTechSupaTilt or 85), 0, 0)
        root.CFrame = root.CFrame * tilt
        local started = os.clock()
        while os.clock() - started < STICK_TIME do
            if env.MiruTechStick and other.Parent then
                root.CFrame = CFrame.new(other.Position - other.CFrame.LookVector * (env.MiruTechPinDist or 0.3)) * tilt
            end
            root.AssemblyLinearVelocity, root.AssemblyAngularVelocity = Vector3.zero, Vector3.zero
            RunService.Heartbeat:Wait()
            if id ~= generation or interrupted then error("cancelled", 0) end
        end
    end)
    -- always give the character back, also when the run was cancelled
    pcall(function()
        humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
        humanoid.WalkSpeed, humanoid.JumpPower = speed, power
        humanoid.PlatformStand, humanoid.AutoRotate = stand, rotate
    end)
    if not ok then error(err, 0) end
    return "Supa xong"
end

-- collects the action animations your character starts from now on; the game's ids are not needed
local function watchSkill()
    local character = player.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
    if not animator then return nil end
    local tracks = {}
    local function add(track)
        local priority = track.Priority
        if not track.Looped and priority ~= Enum.AnimationPriority.Core
            and priority ~= Enum.AnimationPriority.Idle and priority ~= Enum.AnimationPriority.Movement then
            table.insert(tracks, track)
        end
    end
    local connection = animator.AnimationPlayed:Connect(add)
    for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
        if track.TimePosition < 0.1 then add(track) end -- started just before the watch
    end
    return tracks, connection
end

-- true once the watched animations ended or are within s2Lead of their end, false when none started
local function waitSkill(tracks, id, extraLead)
    local lead = s2Lead + (extraLead or 0)
    local started, lastPlaying = os.clock(), nil
    while os.clock() - started < S2_MAX do
        local playing = false
        for _, track in ipairs(tracks) do
            if track.IsPlaying then
                local early = lead > 0 and track.Length > 0 and track.Speed > 0
                    and (track.Length - track.TimePosition) / track.Speed <= lead
                if early then return true end
                playing = true
            end
        end
        if playing then
            lastPlaying = os.clock()
        elseif lastPlaying then
            if lead > 0 or os.clock() - lastPlaying >= S2_SETTLE then return true end
        elseif os.clock() - started >= S2_START_WINDOW then
            return false
        end
        sleep(0, id)
    end
    return lastPlaying ~= nil
end

-- Lethal unshiftlock: skill 2 -> shiftlock off + hold back (S) -> when skill 2 ends, jump + dash
-- -> shiftlock on after the dash has covered supaTiles. Shiftlock must be ON before it starts.
local function lethal(id)
    local S2_TO_SHIFT = env.MiruTechShiftDelay or 0.15 -- seconds: skill 2 press to shiftlock off, set in the menu
    local TILE = 4 -- studs in one "ô", guess
    local SUPA_LEAD = 0 -- seconds before skill 2 ends to jump + dash; 0 = after it ends
    local tracks, connection = watchSkill() -- before the press, so the start is not missed
    local ok, result = pcall(function()
        -- the game can swallow the skill while an M1 is still playing: press again until it shows
        local started
        for _ = 1, 6 do
            started = os.clock()
            press("S2", id)
            sleep(S2_TO_SHIFT, id)
            if not tracks or #tracks > 0 then break end
            sleep(0.1, id)
            if #tracks > 0 then break end
        end
        if tracks and #tracks == 0 then error("chiêu 2 không ra (đang hồi hoặc sai nút)", 0) end
        shiftOff = true
        press("Shift", id)
        pushStick(DIRS[2], id) -- S stays held until the end
        local note = "Lethal theo animation"
        if not (tracks and waitSkill(tracks, id, SUPA_LEAD)) then
            sleep(math.max(0, skillWait - (os.clock() - started)), id)
            note = "Lethal chờ cố định, không thấy animation"
        end
        local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
        if not root then error("no character", 0) end
        -- keep the camera heading fixed, so turning shiftlock on cannot bend the dash
        local heading = yaw(workspace.CurrentCamera.CFrame.LookVector)
        RunService:BindToRenderStep("MiruTechSupa", Enum.RenderPriority.Camera.Value + 2, function()
            pcall(function()
                turnCamera(math.deg(heading - yaw(workspace.CurrentCamera.CFrame.LookVector)))
            end)
        end)
        local from = root.Position
        touchDown("Jump", points.Jump.x, points.Jump.y)
        press("Dash", id)
        local deadline, again = os.clock() + DASH_TIMEOUT, os.clock() + 0.1
        while true do
            local moved = ((root.Position - from) * Vector3.new(1, 0, 1)).Magnitude
            if moved >= supaTiles * TILE then break end
            if os.clock() > deadline then error("không thấy dash", 0) end
            -- an early dash can be swallowed while skill 2 still locks you: press again
            if moved < 2 and os.clock() >= again then
                press("Dash", id)
                again = os.clock() + 0.1
            end
            sleep(0, id)
        end
        shiftOff = false
        press("Shift", id)
        sleep(0.3, id) -- let the dash finish on the same heading
        touchUp("Jump")
        touchUp("Stick")
        return note
    end)
    RunService:UnbindFromRenderStep("MiruTechSupa")
    if connection then connection:Disconnect() end
    if not ok then error(result, 0) end
    return result
end

-- done = inputs you already made yourself (M1 count, or 1 for a skill press)
-- tech = nil (M1 form), "s2", "supa", "lethal" or "lix"
local function run(done, tech)
    if running then return end
    if not ready() then status.Text = "Chưa cài nút" return end
    local wait = (env.MiruTechReadyAt or 0) - os.clock()
    if wait > 0 then status.Text = string.format("Đang hồi: %.1fs", wait) return end
    running, seen, interrupted, pressesS3 = true, 0, false, false
    local id = generation
    -- the wide panel can sit over the stick or skill buttons and swallow the virtual touches
    local hidPanel = panel.Visible
    if hidPanel then panel.Visible = false end
    local target = lockTarget or findTarget()
    -- the per-frame lock breaks the dash, so it is off for the run and restored afterwards;
    -- skill 2 keeps it until its dash starts
    local resume = tech ~= "s2" and lockTarget or nil
    if resume then unlock() end
    local startDir, watch, note
    if tech == "s2" then
        env.MiruTechS2Count = (env.MiruTechS2Count or 0) + 1
        status.Text = "Chiêu 2 lần " .. env.MiruTechS2Count .. ": đang chờ"
    end

    local function directionToTarget()
        local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
        local other = target and target:FindFirstChild("HumanoidRootPart")
        if not (root and other) then return nil end
        local flat = (other.Position - root.Position) * Vector3.new(1, 0, 1)
        if flat.Magnitude > 0.5 then return flat end
        return nil
    end

    task.spawn(function()
        local ok, err = pcall(function()
            -- skill 2 -> wait for it to end -> the menu's Oreo dash (jump, dash, spin 180, home in)
            if tech == "s2" then
                local tracks, connection = watchSkill() -- before the press, so the start is not missed
                watch = connection
                local started = os.clock()
                if done == 0 then press("S2", id) end
                if tracks and waitSkill(tracks, id) then
                    note = string.format("dash chiêu 2 sau %.2fs", os.clock() - started)
                else
                    sleep(math.max(0, skillWait - (os.clock() - started)), id)
                    note = "không thấy animation, chờ cố định"
                end
                resume = lockTarget
                if resume then unlock() end
                local humanoid = target and target:FindFirstChildOfClass("Humanoid")
                if not (humanoid and humanoid.Health > 0 and target:IsDescendantOf(workspace)) then
                    target = findTarget()
                end
                note = "lần " .. env.MiruTechS2Count .. ", " .. note
                oreoDash(directionToTarget(), target, id)
                return
            end

            if tech == "lethal" then
                note = lethal(id)
                return
            end

            for _ = done + 1, 3 do
                press("M1", id)
                sleep(M1_GAP, id)
            end
            if done > 0 then sleep(M1_GAP, id) end
            if tech == "supa" then
                note = supa(target, id)
                return
            end
            -- direction to them before the approach: overshooting their head turns the camera around
            if tech == nil then startDir = directionToTarget() end
            if headTime > 0 then
                jumpOnHead(target, id) -- Jump stays held for the uppercut
            else
                touchDown("Jump", points.Jump.x, points.Jump.y)
                sleep(0.03, id)
            end
            press("M1", id)
            sleep(upperWait, id)
            touchUp("Jump")
            if tech == nil then
                oreoDash(startDir, target, id)
                return
            end

            -- only Lix gets here
            shiftOff = true
            press("Shift", id)
            if lockTarget then
                lockFlipped = true
                aim()
            else
                turnCamera(180)
            end
            sleep(0, id) -- one frame so the game sees the new camera
            touchDown("Jump", points.Jump.x, points.Jump.y)
            sleep(lixDashWait, id)
            dash(DIRS[lixDir], id, 0, 0.05)
            if not waitDash(id) then error("không thấy dash", 0) end
            sleep(shiftWait, id)
            shiftOff = false
            press("Shift", id)
            touchUp("Jump")
            touchUp("Stick")
            sleep(0.4, id) -- keep facing away before the lock turns back
        end)
        if watch then watch:Disconnect() end
        if hidPanel then panel.Visible = true end
        if id == generation then
            lockFlipped = false -- face the target again
            if resume and resume.Parent and not lockTarget then lockOn(resume) end
            releaseAll()
            restoreShift()
            running, ignoreUntil = false, os.clock() + 0.3
            env.MiruTechReadyAt = os.clock() + (env.MiruTechCooldown or 1)
            status.Text = ok and ("Xong, " .. (note or ("game nhận " .. seen .. " chạm"))) or ("Lỗi: " .. tostring(err))
        end
    end)
end

-- Twisted (Garou): 3x M1 -> 4th M1 -> small step back -> forward dash
local function twisted(done)
    if running then return end
    if not ready() then status.Text = "Chưa cài nút" return end
    local wait = (env.MiruTechReadyAt or 0) - os.clock()
    if wait > 0 then status.Text = string.format("Đang hồi: %.1fs", wait) return end
    running, seen, interrupted, pressesS3 = true, 0, false, false
    local id = generation
    local hidPanel = panel.Visible
    panel.Visible = false
    local resume = lockTarget
    if resume then unlock() end
    local target = resume or findTarget()

    local function faceTarget()
        local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
        local other = target and target:FindFirstChild("HumanoidRootPart")
        if not (root and other) then return end
        local offset = (other.Position - root.Position) * Vector3.new(1, 0, 1)
        if offset.Magnitude > 0.5 then face(offset) end
    end

    task.spawn(function()
        local ok, err = pcall(function()
            for _ = done + 1, 3 do
                faceTarget()
                press("M1", id)
                sleep(M1_GAP, id)
            end
            if done > 0 then sleep(M1_GAP, id) end
            faceTarget()
            press("M1", id)
            sleep(twistWait - TWIST_BACK, id)
            pushStick(DIRS[2], id) -- step back
            sleep(TWIST_BACK, id)
            touchUp("Stick")
            sleep(0, id)
            faceTarget()
            dash(DIRS[1], id, 0.4, 0.02)
            touchUp("Stick")
        end)
        if hidPanel then panel.Visible = true end
        if id == generation then
            if resume and resume.Parent then lockOn(resume) end
            releaseAll()
            running, ignoreUntil = false, os.clock() + 0.3
            env.MiruTechReadyAt = os.clock() + (env.MiruTechCooldown or 1)
            status.Text = ok and ("Xong, game nhận " .. seen .. " chạm") or ("Lỗi: " .. tostring(err))
        end
    end)
end

local function connect(signal, fn) connections[#connections + 1] = signal:Connect(fn) end

-- one switch per tech; its round button only shows while the switch is on
env.MiruTechShown = env.MiruTechShown or {}
local enabled = env.MiruTechShown
local floats = { OREO = oreoFloat, LIX = lixFloat, SUPA = supaFloat, TWIST = twistFloat, S2 = s2Float, LOCK = lockFloat, LETHAL = make("TextButton", gui, 0, 0, 52, 52, "LETHAL", ACCENT) }
local floatsShown = false
floats.LETHAL.Name, floats.LETHAL.TextSize = "Lethal", 11
floats.LETHAL.Position = UDim2.new(0.5, -90, 0, 68)
floats.LETHAL:FindFirstChildOfClass("UICorner").CornerRadius = UDim.new(1, 0)
local function showFloats(shown)
    floatsShown = shown
    for name, button in pairs(floats) do button.Visible = shown and enabled[name] == true end
end
local switches = {}
for i, name in ipairs({ "OREO", "LIX", "SUPA", "TWIST", "S2", "LETHAL", "SIDE", "LOCK" }) do
    local switch = make("TextButton", panel, 8 + (i - 1) * 128, 302, 120, 28)
    local function redraw()
        switch.Text = "Nút " .. name .. (enabled[name] and ": BẬT" or ": TẮT")
        switch.BackgroundColor3 = enabled[name] and DANGER or IDLE
    end
    switch.TextColor3, switch.TextSize, switch.Font = WHITE, 13, Enum.Font.GothamBold
    redraw()
    switches[i] = switch
    connect(switch.Activated, function()
        enabled[name] = not enabled[name]
        redraw()
        showFloats(floatsShown)
    end)
end
connect(oreo.Activated, function() run(0) end)
showLock = function()
    local on = lockTarget ~= nil
    lockBtn.Text = "Lock " .. (on and "BẬT" or "TẮT")
    lockBtn.BackgroundColor3 = on and DANGER or IDLE
    lockFloat.BackgroundColor3 = on and DANGER or IDLE
end
local function toggleLock()
    if lockTarget then
        unlock()
        status.Text = "Đã tắt lock"
    elseif lockNearest() then
        status.Text = "Lock: " .. lockTarget.Name
    else
        status.Text = "Không có mục tiêu"
    end
end
connect(stopBtn.Activated, function() stop(); status.Text = "Đã dừng" end)
connect(autoBtn.Activated, function()
    autoMode = not autoMode
    autoBtn.Text = "Tự bật: " .. (autoMode and "BẬT" or "TẮT")
end)
connect(dirBtn.Activated, function()
    dirIndex = dirIndex % #DIRS + 1
    dirBtn.Text = "Hướng dash: " .. DIRS[dirIndex][1]
end)
connect(oreo2.Activated, function() run(0, "s2") end)
connect(lixBtn.Activated, function() run(0, "lix") end)
connect(lixDirBtn.Activated, function()
    lixDir = lixDir % #DIRS + 1
    lixDirBtn.Text = "Dash Lix: " .. DIRS[lixDir][1]
end)
local function adjustShift(delta)
    shiftWait = math.max(0, math.min(1, shiftWait + delta))
    labelS.Text = string.format("Shift: %.2fs", shiftWait)
end
connect(minusS.Activated, function() adjustShift(-0.05) end)
connect(plusS.Activated, function() adjustShift(0.05) end)
local function adjustLixDash(delta)
    lixDashWait = math.max(0, math.min(1, lixDashWait + delta))
    labelL.Text = string.format("Chờ dash: %.2fs", lixDashWait)
end
connect(minusL.Activated, function() adjustLixDash(-0.05) end)
connect(plusL.Activated, function() adjustLixDash(0.05) end)
local function adjustHead(delta)
    headTime = math.max(0, math.min(1.5, headTime + delta))
    labelH.Text = string.format("Lên đầu: %.2fs", headTime)
end
connect(minusH.Activated, function() adjustHead(-0.05) end)
connect(plusH.Activated, function() adjustHead(0.05) end)
connect(supaBtn.Activated, function() run(0, "supa") end)
local function adjustSupa(delta)
    supaTiles = math.max(0, math.min(6, supaTiles + delta))
    labelK.Text = string.format("Lethal: %.2f ô", supaTiles)
end
connect(minusK.Activated, function() adjustSupa(-0.25) end)
connect(plusK.Activated, function() adjustSupa(0.25) end)
local function adjustTwist(delta)
    twistWait = math.max(TWIST_BACK, math.min(0.8, twistWait + delta))
    labelT.Text = string.format("Twisted: %.2fs", twistWait)
end
connect(minusT.Activated, function() adjustTwist(-0.01) end)
connect(plusT.Activated, function() adjustTwist(0.01) end)
connect(twistBtn.Activated, function() twisted(0) end)
connect(autoTechBtn.Activated, function()
    autoTech = ({ oreo = "lix", lix = "supa", supa = "lethal", lethal = "twist", twist = "oreo" })[autoTech]
    autoTechBtn.Text = "3 M1 tự chạy: " .. autoTech:upper()
end)
local function adjust(delta)
    skillWait = math.max(0, math.min(4, skillWait + delta))
    label.Text = string.format("Dự phòng: %.1fs", skillWait)
end
connect(minus.Activated, function() adjust(-0.1) end)
connect(plus.Activated, function() adjust(0.1) end)
local function adjustLead(delta)
    s2Lead = math.max(0, math.min(4, s2Lead + delta))
    labelE.Text = string.format("Dash sớm: %.2fs", s2Lead)
end
connect(minusE.Activated, function() adjustLead(-0.05) end)
connect(plusE.Activated, function() adjustLead(0.05) end)
connect(hideBtn.Activated, function() panel.Visible = false end)
connect(glassBtn.Activated, function()
    glassOn = not glassOn
    env.MiruTechGlass = glassOn
    for _, redraw in ipairs(glassed) do redraw() end
end)

-- menu: title bar (drag), one tab per tech on the left, its page on the right
do
    local function place(widget, parent, x, y, w, h)
        widget.Parent = parent
        widget.Position, widget.Size = UDim2.fromOffset(x, y), UDim2.fromOffset(w, h)
    end
    panel.Size = UDim2.fromOffset(500, 312)
    panel.AnchorPoint, panel.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
    title.Text = "miru tech"
    place(title, panel, 12, 0, 240, 36)
    place(stopBtn, panel, 268, 4, 110, 30)
    place(glassBtn, panel, 384, 4, 60, 30)
    place(hideBtn, panel, 450, 4, 42, 30)
    place(status, panel, 8, 288, 484, 20)

    local tabs, pages = {}, {}
    local function show(index)
        env.MiruTechTab = index
        for i, page in ipairs(pages) do
            page.Visible = i == index
            tabs[i].BackgroundColor3 = i == index and ACCENT or IDLE
        end
    end
    for i, name in ipairs({ "Oreo", "Lix", "Supa", "Lethal", "Twist", "1-3", "Tự động", "Chung", "Màu" }) do
        tabs[i] = make("TextButton", panel, 8, 40 + (i - 1) * 27, 96, 25, name)
        pages[i] = Instance.new("Frame") -- not make(): a page has no background of its own
        pages[i].BackgroundTransparency = 1
        place(pages[i], panel, 112, 40, 380, 246)
        connect(tabs[i].Activated, function() show(i) end)
    end

    -- rows are numbered from 0
    local function full(widget, page, row) place(widget, page, 0, row * 41, 380, 36) end
    local function pair(left, right, page, row)
        place(left, page, 0, row * 41, 186, 36)
        place(right, page, 194, row * 41, 186, 36)
    end
    local function stepper(minusB, text, plusB, page, row)
        place(minusB, page, 0, row * 41, 70, 36)
        place(text, page, 78, row * 41, 224, 36)
        place(plusB, page, 310, row * 41, 70, 36)
    end
    local function slider(page, row, step, low, high, get, set, format)
        local minusB = make("TextButton", page, 0, 0, 70, 36, "-")
        local text = make("TextLabel", page, 0, 0, 224, 36, "")
        local plusB = make("TextButton", page, 0, 0, 70, 36, "+")
        stepper(minusB, text, plusB, page, row)
        local function change(delta)
            set(math.max(low, math.min(high, get() + delta)))
            text.Text = string.format(format, get())
        end
        change(0)
        connect(minusB.Activated, function() change(-step) end)
        connect(plusB.Activated, function() change(step) end)
        return function() change(0) end
    end

    local oreoPage, lixPage, supaPage, lethalPage = pages[1], pages[2], pages[3], pages[4]
    local twistPage, sidePage, autoPage, common = pages[5], pages[6], pages[7], pages[8]

    pair(oreo, switches[1], oreoPage, 0)
    pair(oreo2, switches[5], oreoPage, 1)
    full(dirBtn, oreoPage, 2)
    stepper(minusE, labelE, plusE, oreoPage, 3)

    pair(lixBtn, switches[2], lixPage, 0)
    full(lixDirBtn, lixPage, 1)
    stepper(minusS, labelS, plusS, lixPage, 2)

    pair(supaBtn, switches[3], supaPage, 0)
    slider(supaPage, 1, 0.05, 0, 1, function() return supaWait end,
        function(v) supaWait = v end, "Uppercut > dash: %.2fs")
    slider(supaPage, 2, 5, 0, 90, function() return env.MiruTechSupaTilt or 85 end,
        function(v) env.MiruTechSupaTilt = v end, "Nghiêng người: %d°")
    local stickBtn = make("TextButton", supaPage, 0, 0, 380, 36, "")
    full(stickBtn, supaPage, 3)
    local function redrawStick()
        stickBtn.Text = "Bám thân: " .. (env.MiruTechStick and "BẬT" or "TẮT")
        stickBtn.BackgroundColor3 = env.MiruTechStick and DANGER or IDLE
    end
    if env.MiruTechStick == nil then env.MiruTechStick = true end
    redrawStick()
    connect(stickBtn.Activated, function()
        env.MiruTechStick = not env.MiruTechStick
        redrawStick()
    end)
    slider(supaPage, 4, 0.1, 0.1, 6, function() return env.MiruTechPinDist or 0.3 end,
        function(v) env.MiruTechPinDist = v end, "Cách thân: %.1f stud")

    local lethalBtn = make("TextButton", lethalPage, 0, 0, 186, 36, "Lethal unshiftlock", ACCENT)
    connect(lethalBtn.Activated, function() run(0, "lethal") end)
    pair(lethalBtn, switches[6], lethalPage, 0)
    stepper(minusK, labelK, plusK, lethalPage, 1)
    slider(lethalPage, 2, 0.05, 0, 2, function() return env.MiruTechShiftDelay or 0.15 end,
        function(v) env.MiruTechShiftDelay = v end, "Lethal tắt shift: %.2fs")

    pair(twistBtn, switches[4], twistPage, 0)
    stepper(minusT, labelT, plusT, twistPage, 1)

    full(lockBtn, autoPage, 0)
    full(autoBtn, autoPage, 1)
    full(autoTechBtn, autoPage, 2)
    full(switches[8], autoPage, 3)
    full(switches[7], sidePage, 2)

    full(calibrate, common, 0)
    slider(common, 1, 0.5, 0, 10, function() return env.MiruTechCooldown or 1 end,
        function(v) env.MiruTechCooldown = v end, "Hồi tech: %.1fs")
    stepper(minusH, labelH, plusH, common, 2)
    stepper(minusU, labelU, plusU, common, 3)
    stepper(minusL, labelL, plusL, common, 4)
    stepper(minus, label, plus, common, 5)

    -- skill colour: recolours effects that appear near you right after your own action animations.
    -- Only you see it. The game's effect names are not used, so a nearby player's effect can be caught too.
    do
        local TINT_TIME, TINT_RANGE = 3, 30 -- seconds after your animation starts, studs; guesses
        local page, tintUntil = pages[9], 0
        local rgb = env.MiruTechTintRGB or { 150, 60, 255 }
        env.MiruTechTintRGB = rgb
        local function colour() return Color3.fromRGB(rgb[1], rgb[2], rgb[3]) end

        local function mine(object)
            local character = player.Character
            local root = character and character:FindFirstChild("HumanoidRootPart")
            if not root then return false end
            if object:IsDescendantOf(character) then return true end
            local model = object:FindFirstAncestorOfClass("Model")
            while model do -- never recolour someone else's body
                if model:FindFirstChildOfClass("Humanoid") then return false end
                model = model:FindFirstAncestorOfClass("Model")
            end
            local holder = object:IsA("BasePart") and object or object.Parent
            local position
            if holder and holder:IsA("Attachment") then position = holder.WorldPosition
            elseif holder and holder:IsA("BasePart") then position = holder.Position end
            return position ~= nil and (position - root.Position).Magnitude <= TINT_RANGE
        end

        local function tint(object)
            if not env.MiruTechTint or os.clock() > tintUntil or not object.Parent then return end
            local c = colour()
            if object:IsA("ParticleEmitter") or object:IsA("Trail") or object:IsA("Beam") then
                if mine(object) then object.Color = ColorSequence.new(c) end
            elseif object:IsA("PointLight") or object:IsA("SpotLight") then
                if mine(object) then object.Color = c end
            elseif object:IsA("Fire") then
                if mine(object) then object.Color, object.SecondaryColor = c, c end
            elseif object:IsA("BasePart") and object.Material == Enum.Material.Neon then
                if mine(object) then object.Color = c end
            end
        end
        connect(workspace.DescendantAdded, function(object)
            task.defer(tint, object) -- after the game has finished setting it up
        end)

        local function watch(character)
            task.spawn(function()
                local humanoid = character:WaitForChild("Humanoid", 10)
                local animator = humanoid and humanoid:WaitForChild("Animator", 10)
                if not animator then return end
                connect(animator.AnimationPlayed, function(track)
                    local priority = track.Priority
                    if not track.Looped and priority ~= Enum.AnimationPriority.Core
                        and priority ~= Enum.AnimationPriority.Idle and priority ~= Enum.AnimationPriority.Movement then
                        tintUntil = os.clock() + TINT_TIME
                    end
                end)
            end)
        end
        if player.Character then watch(player.Character) end
        connect(player.CharacterAdded, watch)

        local onBtn = make("TextButton", page, 0, 0, 380, 36, "")
        full(onBtn, page, 0)
        local function redraw()
            onBtn.Text = "Đổi màu skill: " .. (env.MiruTechTint and "BẬT" or "TẮT")
            onBtn.BackgroundColor3 = colour() -- preview of the chosen colour
            onBtn.TextStrokeTransparency = 0
        end
        connect(onBtn.Activated, function()
            env.MiruTechTint = not env.MiruTechTint
            redraw()
        end)
        local refresh = {}
        for i, name in ipairs({ "Đỏ", "Lá", "Xanh" }) do
            refresh[i] = slider(page, i, 15, 0, 255, function() return rgb[i] end,
                function(v) rgb[i] = v redraw() end, name .. ": %d")
        end
        local presets = {
            { "Đỏ", 255, 30, 30 }, { "Tím", 150, 60, 255 }, { "Xanh", 40, 140, 255 },
            { "Vàng", 255, 200, 40 }, { "Đen", 10, 10, 10 }, { "Trắng", 255, 255, 255 },
        }
        for i, preset in ipairs(presets) do
            local button = make("TextButton", page, (i - 1) * 64, 164, 60, 36, preset[1])
            connect(button.Activated, function()
                rgb[1], rgb[2], rgb[3] = preset[2], preset[3], preset[4]
                for _, update in ipairs(refresh) do update() end
            end)
        end
        redraw()
    end

    env.MiruTechSidePage = sidePage
    for _, object in ipairs(panel:GetDescendants()) do
        if object:IsA("TextButton") or object:IsA("TextLabel") then object.TextSize = 14 end
    end
    title.TextSize, status.TextSize = 17, 12
    show(env.MiruTechTab or 1)
end

-- one handler for tap and drag, without Activated (some executors do not fire it on small buttons)
local held -- { input, target, origin, start, moved }
local function grab(handle, target)
    connect(handle.InputBegan, function(input)
        local kind = input.UserInputType
        if kind ~= Enum.UserInputType.Touch and kind ~= Enum.UserInputType.MouseButton1 then return end
        held = { input = input, target = target, origin = input.Position, start = target.Position, moved = false }
    end)
end
grab(toggle, toggle)
grab(title, panel)
grab(lockBtn, lockBtn)
grab(lockFloat, lockFloat)
grab(lixFloat, lixFloat)
grab(supaFloat, supaFloat)
grab(oreoFloat, oreoFloat)
grab(twistFloat, twistFloat)
grab(s2Float, s2Float)
grab(floats.LETHAL, floats.LETHAL)

-- 1-3: skill 1 -> when it ends, side dash -> skill 3
do
    local side = 4 -- DIRS index: 3 = left, 4 = right
    local page = env.MiruTechSidePage
    local start = make("TextButton", page, 0, 0, 186, 36, "1 > SIDE > 3", ACCENT)
    local sideBtn = make("TextButton", page, 194, 0, 186, 36, "Side: Phải")
    local less = make("TextButton", page, 0, 41, 70, 36, "-")
    local text = make("TextLabel", page, 78, 41, 224, 36, "")
    local more = make("TextButton", page, 310, 41, 70, 36, "+")
    local float = make("TextButton", gui, 0, 0, 52, 52, "1-3", ACCENT)
    float.Name = "Side3"
    float.Position = UDim2.new(0.5, 270, 0, 8)
    float:FindFirstChildOfClass("UICorner").CornerRadius = UDim.new(1, 0)
    floats.SIDE = float

    local function change(delta)
        env.MiruTechSide3Wait = math.max(0, math.min(2, (env.MiruTechSide3Wait or 0.3) + delta))
        text.Text = string.format("Dash > chiêu 3: %.2fs", env.MiruTechSide3Wait)
    end

    env.MiruTechSide3 = function()
        if running then return end
        if not ready() then status.Text = "Chưa cài nút" return end
        local wait = (env.MiruTechReadyAt or 0) - os.clock()
        if wait > 0 then status.Text = string.format("Đang hồi: %.1fs", wait) return end
        running, seen, interrupted, pressesS3 = true, 0, false, true
        local id = generation
        local hidPanel = panel.Visible
        panel.Visible = false
        local resume = lockTarget
        if resume then unlock() end

        task.spawn(function()
            local tracks, connection = watchSkill()
            local thirdLink
            local ok, err = pcall(function()
                -- skill 1: press until its animation shows (an M1 still playing can swallow it)
                local started = os.clock()
                for _ = 1, 6 do
                    started = os.clock()
                    press("S1", id)
                    sleep(0.2, id)
                    if not tracks or #tracks > 0 then break end
                end
                if tracks and #tracks == 0 then error("chiêu 1 không ra", 0) end
                if not (tracks and waitSkill(tracks, id)) then
                    sleep(math.max(0, skillWait - (os.clock() - started)), id)
                end

                -- side dash: the stick stays held, Dash is pressed until the character really moves
                local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
                if not root then error("no character", 0) end
                pushStick(DIRS[side], id)
                sleep(0.05, id)
                local flat = Vector3.new(1, 0, 1)
                local deadline, dashed = os.clock() + DASH_TIMEOUT, false
                while not dashed and os.clock() < deadline do
                    press("Dash", id)
                    local last, lastTime = root.Position, os.clock()
                    local retryAt = lastTime + 0.1 -- retry gap, guess
                    while not dashed and os.clock() < retryAt do
                        sleep(0.03, id)
                        local now = os.clock()
                        dashed = ((root.Position - last) * flat).Magnitude / (now - lastTime) >= DASH_SPEED
                        last, lastTime = root.Position, now
                    end
                end
                if not dashed then error("không thấy side dash (đang hồi?)", 0) end
                sleep(env.MiruTechSide3Wait, id)
                touchUp("Stick")

                -- skill 3: the dash's end lag swallows it, so press until a new animation shows
                local newTracks, link = watchSkill()
                thirdLink = link
                local giveUp = os.clock() + 2 -- seconds, guess
                repeat
                    press("S3", id)
                    sleep(0.12, id)
                until (newTracks and #newTracks > 0) or os.clock() >= giveUp
                if newTracks and #newTracks == 0 then error("chiêu 3 không ra (đang hồi hoặc sai nút)", 0) end
            end)
            if thirdLink then thirdLink:Disconnect() end
            if connection then connection:Disconnect() end
            if hidPanel then panel.Visible = true end
            if id == generation then
                if resume and resume.Parent then lockOn(resume) end
                releaseAll()
                running, ignoreUntil = false, os.clock() + 0.3
                env.MiruTechReadyAt = os.clock() + (env.MiruTechCooldown or 1)
                status.Text = ok and "Xong 1-3" or ("Lỗi: " .. tostring(err))
            end
        end)
    end

    change(0)
    connect(less.Activated, function() change(-0.05) end)
    connect(more.Activated, function() change(0.05) end)
    connect(start.Activated, function() env.MiruTechSide3() end)
    connect(sideBtn.Activated, function()
        side = side == 4 and 3 or 4
        sideBtn.Text = "Side: " .. DIRS[side][1]
    end)
    grab(float, float)
end
connect(UIS.InputChanged, function(input)
    if not held then return end
    local same = input == held.input
        or (held.input.UserInputType == Enum.UserInputType.MouseButton1 and input.UserInputType == Enum.UserInputType.MouseMovement)
    if not same then return end
    local delta = input.Position - held.origin
    if held.target ~= lockBtn and (held.moved or delta.Magnitude > 8) then
        held.moved = true
        held.target.Position = held.start + UDim2.fromOffset(delta.X, delta.Y)
        if held.target == toggle then env.MiruTechPosition = toggle.Position end
        if held.target == panel then env.MiruTechPanel = panel.Position end
    end
end)
connect(UIS.InputEnded, function(input)
    if not held or input.UserInputType ~= held.input.UserInputType then return end
    if held.input.UserInputType == Enum.UserInputType.Touch and input ~= held.input then return end
    if not held.moved then
        if held.target == toggle then
            panel.Visible = not panel.Visible
        elseif held.target == lockBtn or held.target == lockFloat then
            toggleLock()
        elseif held.target == lixFloat then
            run(0, "lix")
        elseif held.target == supaFloat then
            run(0, "supa")
        elseif held.target == oreoFloat then
            run(0)
        elseif held.target == twistFloat then
            twisted(0)
        elseif held.target == s2Float then
            run(0, "s2")
        elseif held.target.Name == "Lethal" then
            run(0, "lethal")
        elseif held.target.Name == "Side3" then
            env.MiruTechSide3()
        end
    end
    held = nil
end)
local function adjustUpper(delta)
    upperWait = math.max(0, math.min(1, upperWait + delta))
    labelU.Text = string.format("Uppercut: %.2fs", upperWait)
end
connect(minusU.Activated, function() adjustUpper(-0.05) end)
connect(plusU.Activated, function() adjustUpper(0.05) end)
connect(calibrate.Activated, function()
    stop()
    points, calIndex = {}, 1
    showFloats(false)
    panel.Visible, toggle.Visible, overlay.Visible = false, false, true
    overlay.Text = "Chạm vào " .. STEPS[1][2]
end)
connect(overlay.InputBegan, function(input)
    if input.UserInputType ~= Enum.UserInputType.Touch then return end
    points[STEPS[calIndex][1]] = { x = input.Position.X, y = input.Position.Y + inset() }
    calIndex = calIndex + 1
    if STEPS[calIndex] then overlay.Text = "Chạm vào " .. STEPS[calIndex][2] return end
    showFloats(true)
    overlay.Visible, panel.Visible, toggle.Visible = false, true, true
    ignoreUntil = os.clock() + 0.3
    status.Text = "Sẵn sàng"
end)
connect(UIS.InputBegan, function(input)
    if input.UserInputType ~= Enum.UserInputType.Touch then return end
    -- the closest calibrated button to this touch is skill 3 (the 1-3 tech presses it itself)
    if ready() and not overlay.Visible and not (running and pressesS3) then
        local x, y = input.Position.X, input.Position.Y + inset()
        local best, bestDistance = nil, HIT_RADIUS
        for name, point in pairs(points) do
            local d = math.sqrt((x - point.x) ^ 2 + (y - point.y) ^ 2)
            if d <= bestDistance then best, bestDistance = name, d end
        end
        if best == "S3" then
            interrupted, chain, s3Until = running, 0, os.clock() + S3_HOLD
            return
        end
    end
    if running then seen = seen + 1 return end
    if os.clock() < s3Until then return end
    if not autoMode or overlay.Visible or os.clock() < ignoreUntil or not ready() then return end
    local function distance(point)
        local x = input.Position.X - point.x
        local y = input.Position.Y + inset() - point.y
        return math.sqrt(x * x + y * y)
    end
    -- skill buttons sit close together, so the nearest one wins
    local d1, d2, d3 = distance(points.S1), distance(points.S2), distance(points.S3)
    local nearest = math.min(d1, d2, d3)
    if nearest <= HIT_RADIUS then
        chain = 0
        if d2 == nearest and d2 < d3 then run(1, "s2") end -- you already pressed the skill
        return
    end
    if distance(points.M1) > HIT_RADIUS then return end
    chain = (os.clock() - lastTap <= 0.8) and chain + 1 or 1
    lastTap = os.clock()
    if chain == 3 then
        chain = 0
        if autoTech == "twist" then
            twisted(3)
        else
            run(3, autoTech ~= "oreo" and autoTech or nil)
        end
    end
end)
connect(player.CharacterRemoving, stop)
connect(UIS.WindowFocusReleased, stop)

env.TSBTechStop = function()
    stop()
    for _, c in ipairs(connections) do c:Disconnect() end
    gui:Destroy()
end

if env.MiruTechIsPC then
    calibrate.Visible = false -- PC không cần cài nút
    status.Text = "Z Oreo X Lix C Supa V Twist B S2 N 1-3 M Lethal T Lock P Stop"

    connect(UIS.InputBegan, function(input, processed)
        local kind, code = input.UserInputType, input.KeyCode
        local click = kind == Enum.UserInputType.MouseButton1
        if kind ~= Enum.UserInputType.Keyboard and not click then return end
        if UIS:GetFocusedTextBox() then return end

        if code == Enum.KeyCode.P then stop() status.Text = "Đã dừng" return end
        if code == Enum.KeyCode.Three and not (running and pressesS3) then
            interrupted, chain, s3Until = running, 0, os.clock() + S3_HOLD
            return
        end
        if running then seen = seen + 1 return end
        if code == Enum.KeyCode.RightControl then panel.Visible = not panel.Visible return end
        if code == Enum.KeyCode.T then toggleLock() return end
        if code == Enum.KeyCode.Z then run(0) return end
        if code == Enum.KeyCode.X then run(0, "lix") return end
        if code == Enum.KeyCode.C then run(0, "supa") return end
        if code == Enum.KeyCode.V then twisted(0) return end
        if code == Enum.KeyCode.B then run(0, "s2") return end
        if code == Enum.KeyCode.M then run(0, "lethal") return end
        if code == Enum.KeyCode.N then env.MiruTechSide3() return end

        if not autoMode or os.clock() < ignoreUntil or os.clock() < s3Until then return end
        if code == Enum.KeyCode.Two then chain = 0 run(1, "s2") return end
        if code == Enum.KeyCode.One then chain = 0 return end
        if not click or processed then return end -- click vào menu không tính là M1
        chain = (os.clock() - lastTap <= 0.8) and chain + 1 or 1
        lastTap = os.clock()
        if chain == 3 then
            chain = 0
            if autoTech == "twist" then
                twisted(3)
            else
                run(3, autoTech ~= "oreo" and autoTech or nil)
            end
        end
    end)
end

-- loading screen
do
    local TweenService = game:GetService("TweenService")
    panel.Visible, toggle.Visible = false, false
    showFloats(false)
    local splash = make("Frame", gui, 0, 0, 220, 100, nil, BG)
    splash.AnchorPoint, splash.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
    local name = make("TextLabel", splash, 0, 14, 220, 30, "miru tech")
    name.BackgroundTransparency, name.TextSize = 1, 18
    local note = make("TextLabel", splash, 0, 46, 220, 18, "Loading...")
    note.BackgroundTransparency, note.TextSize = 1, 12
    local track = make("Frame", splash, 20, 76, 180, 8)
    local bar = make("Frame", track, 0, 0, 0, 8, nil, WHITE)
    TweenService:Create(bar, TweenInfo.new(1.5), { Size = UDim2.new(1, 0, 1, 0) }):Play()
    task.wait(1.6)
    splash:Destroy()
    panel.Visible, toggle.Visible = true, true
    showFloats(true)
end
