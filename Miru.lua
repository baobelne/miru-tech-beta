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
local supaWait = 0.1 -- extra seconds between the uppercut press and the Supa dash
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

-- Supa: after 3 M1 -> small step back -> jump + M1 (uppercut) -> dash and shiftlock off together
-- -> steer at them -> shiftlock on when the dash is over. Shiftlock must be ON before it starts.
local function supa(target, id)
    local SUPA_BACK_TIME = 0.12 -- seconds of stepping back, guess
    local SUPA_STEER, SUPA_STOP = 0.3, 3 -- seconds of homing, studs at which it stops; guesses
    local function toThem()
        local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
        local other = target and target:FindFirstChild("HumanoidRootPart")
        if not (root and other) then return nil end
        return (other.Position - root.Position) * Vector3.new(1, 0, 1)
    end
    -- turns only the character; the camera is left where the player put it
    local function face(flat)
        local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
        if root then root.CFrame = CFrame.lookAt(root.Position, root.Position + flat.Unit) end
    end
    -- turns toward them, then tilts the character upward by the menu angle
    local function aimAt(flat)
        face(flat)
        local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
        local other = target and target:FindFirstChild("HumanoidRootPart")
        if not (root and other) then return end
        local p = root.Position
        local pitch = math.rad(env.MiruTechSupaAngle or 45)
        root.CFrame = CFrame.lookAt(p, p + flat.Unit * math.cos(pitch) + Vector3.new(0, math.sin(pitch), 0))
    end
    local direction = toThem()
    if not direction then error("không có mục tiêu", 0) end
    if direction.Magnitude > 0.5 then face(direction) end
    pushStick(DIRS[2], id) -- step back
    sleep(SUPA_BACK_TIME, id)
    touchUp("Stick")
    sleep(0, id)
    direction = toThem()
    if direction and direction.Magnitude > 0.5 then face(direction) end
    touchDown("Jump", points.Jump.x, points.Jump.y)
    sleep(0.03, id) -- the game must see jump held before the M1, or no uppercut
    press("M1", id) -- uppercut
    sleep(upperWait + supaWait, id) -- let the uppercut come out before the dash
    pushStick(DIRS[1], id)
    direction = toThem()
    if direction and direction.Magnitude > 0.5 then aimAt(direction) end
    -- dash and shiftlock off in the same frame
    shiftOff = true
    touchDown("Dash", points.Dash.x, points.Dash.y)
    touchDown("Shift", points.Shift.x, points.Shift.y)
    sleep(TAP, id)
    touchUp("Dash")
    touchUp("Shift")
    touchUp("Jump")
    -- the dash can be swallowed while the uppercut still locks you: press again until it shows
    do
        local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
        if not root then error("no character", 0) end
        local flat = Vector3.new(1, 0, 1)
        local last, lastTime = root.Position, os.clock()
        local deadline, again = lastTime + DASH_TIMEOUT, lastTime + 0.12 -- retry gap, guess
        local dashed, retries = false, 0
        while os.clock() < deadline do
            sleep(0.03, id)
            local now = os.clock()
            if ((root.Position - last) * flat).Magnitude / (now - lastTime) >= DASH_SPEED then
                dashed = true
                break
            end
            last, lastTime = root.Position, now
            if now >= again then
                press("Dash", id)
                retries = retries + 1
                again = os.clock() + 0.12
            end
        end
        if not dashed then error("Supa không thấy dash sau " .. retries .. " lần bấm lại", 0) end
    end
    local started = os.clock()
    -- body lock: pin yourself next to them, following their height too
    local STICK_TIME, STICK_RANGE = 0.45, 30 -- seconds, studs; never pulls from farther than the range
    local PIN_ANGLE = 45 -- degrees the body faces off the target, measured from one recording
    local pinDirection = nil
    local closest, final, frames = math.huge, nil, 0 -- measured distance, shown in the status line
    while env.MiruTechStick and os.clock() - started < STICK_TIME do
        local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
        local other = target and target:FindFirstChild("HumanoidRootPart")
        local humanoid = target and target:FindFirstChildOfClass("Humanoid")
        if not (root and other and humanoid and humanoid.Health > 0) then break end
        local gap = (other.Position - root.Position).Magnitude
        if gap > STICK_RANGE then break end
        -- read before moving, so it shows where the last physics step left you
        if frames > 0 then closest, final = math.min(closest, gap), gap end
        frames = frames + 1
        if not pinDirection then
            local flat = (other.Position - root.Position) * Vector3.new(1, 0, 1)
            pinDirection = flat.Magnitude > 0.1 and flat.Unit or root.CFrame.LookVector
        end
        local spot = other.Position - pinDirection * (env.MiruTechPinDistance or 1)
        local look = CFrame.Angles(0, math.rad(PIN_ANGLE), 0):VectorToWorldSpace(pinDirection)
        root.CFrame = CFrame.lookAt(spot, spot + look)
        root.AssemblyLinearVelocity = Vector3.zero
        RunService.PreSimulation:Wait() -- move right before physics runs
        if id ~= generation or interrupted then error("cancelled", 0) end
    end
    while not env.MiruTechStick and os.clock() - started < SUPA_STEER do
        direction = toThem()
        -- stop up close, or passing them would turn the dash around
        if not direction or direction.Magnitude < SUPA_STOP then break end
        aimAt(direction)
        sleep(0, id)
    end
    sleep(math.max(0, 0.5 - (os.clock() - started)), id)
    touchUp("Stick")
    shiftOff = false
    press("Shift", id)
    if final then
        return string.format("Supa: gần nhất %.1f, cuối %.1f stud (đặt %.1f)", closest, final, env.MiruTechPinDistance or 1)
    end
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
    for i, name in ipairs({ "Oreo", "Lix", "Supa", "Lethal", "Twist", "1-3", "Tự động", "Chung", "Màu", "Nhạc" }) do
        tabs[i] = make("TextButton", panel, 8, 40 + (i - 1) * 24, 96, 22, name)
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
    slider(supaPage, 2, 15, 0, 75, function() return env.MiruTechSupaAngle or 45 end,
        function(v) env.MiruTechSupaAngle = v end, "Supa chéo lên: %d°")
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
    slider(supaPage, 4, 0.5, 0.5, 6, function() return env.MiruTechPinDistance or 1 end,
        function(v) env.MiruTechPinDistance = v end, "Cách thân: %.1f stud")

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

    -- background music: a Roblox audio id, or MUSIC_FILE in the executor's workspace when the box is empty
    do
        local MUSIC_FILE = "miru_klyn.mp3" -- written from MUSIC_DATA on the first run
        local page = pages[10]
        local sound = Instance.new("Sound")
        sound.Looped = true
        sound.Volume = env.MiruTechVolume or 0.15
        sound.Parent = gui -- destroyed with the menu

        local box = make("TextBox", page, 0, 0, 380, 36, env.MiruTechMusicId or "")
        box.PlaceholderText = "Dán ID nhạc Roblox vào đây"
        box.ClearTextOnFocus = false
        full(box, page, 0)
        local button = make("TextButton", page, 0, 0, 380, 36, "Phát nhạc")
        full(button, page, 1)

        local function show(playing)
            button.Text = playing and "Tắt nhạc" or "Phát nhạc"
            button.BackgroundColor3 = playing and DANGER or IDLE
        end
        local function play()
            local id = box.Text:match("%d+")
            env.MiruTechMusicId = id or ""
            local source = id and ("rbxassetid://" .. id)
            if not source then
                local ok, asset = pcall(function() return getcustomasset(MUSIC_FILE) end)
                if not ok then status.Text = "Chưa có ID nhạc hoặc file " .. MUSIC_FILE return false end
                source = asset
            end
            sound.SoundId = source
            sound:Play()
            show(true)
            task.delay(5, function()
                if sound.Parent and sound.SoundId == source and not sound.IsLoaded then
                    sound:Stop()
                    show(false)
                    status.Text = "Không tải được nhạc (ID riêng tư hoặc sai)"
                end
            end)
            return true
        end
        connect(button.Activated, function()
            if sound.IsPlaying then
                sound:Stop()
                env.MiruTechMusic = false
                show(false)
            elseif play() then
                env.MiruTechMusic = true
            end
        end)
        slider(page, 2, 0.05, 0, 1, function() return sound.Volume end,
            function(v) sound.Volume = v env.MiruTechVolume = v end, "Âm lượng: %.2f")
        show(false)

        -- the built-in song (base64 MP3)
        local MUSIC_DATA = [[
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
