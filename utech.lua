-- Kovak HUB V2 - utech (techs de uppercut / lethal / twisted, motor parametrizado)
-- Todas seguem a mesma ideia: sua animação de gatilho toca -> espera -> dash -> pulo (velocidade Y) -> câmera
-- gira/segue o alvo -> opcionalmente cola no inimigo. Cada tech é uma combinação desses passos com tempos editáveis.
-- Nada foi testado dentro do Roblox; os tempos iniciais vêm de testes de outros jogadores e podem precisar de ajuste.

local K = shared.Kovak
local S = {}
K.mods.utech = S

local CFG = K.CFG
local Players = game:GetService("Players")
local RS = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local WS = game:GetService("Workspace")
local LP = Players.LocalPlayer

local function L2(pt, en) return (K.getLang and K.getLang() == "en") and en or pt end

local LETHAL_ANIM = "12296113986"
local M4_ANIM = "13294471966"

S.PRESETS = {
    meow = {label = "Meow (grudar no alvo)", en = "Meow (stick to target)", trig = "upper", start = 0.3, dash = true, attach = 1, attachDur = 0.3},
    meow2 = {label = "Meow v2 (grudar por cima)", en = "Meow v2 (stick above)", trig = "upper", start = 0.3, dash = true, attach = 3, attachDur = 0.3},
    king = {home = 0.35, label = "King (pula e vira a câmera)", en = "King (jump and flip cam)", trig = "upper", start = 0.3, dash = true, jump = 50, flip = 0.2},
    oreo = {home = 0.35, label = "Oreo (pulo + câmera segue)", en = "Oreo (jump + cam follow)", trig = "upper", start = 0.3, dash = true, jump = 54, camAfter = 0.5, camSpeed = 1, camDur = 0.2},
    kakyo = {home = 0.35, label = "Kakyo (pulo + câmera rápida)", en = "Kakyo (jump + fast cam)", trig = "upper", start = 0.3, dash = false, jump = 40, camAfter = 0, camSpeed = 4, camDur = 0.3},
    kitty = {home = 0.35, label = "Kitty (pulo cedo + flip)", en = "Kitty (early jump + flip)", trig = "upper", start = 0.3, jumpAt = 0.1, dash = true, jump = 60, flip = 0, camAfter = 0.1, camSpeed = 1, camDur = 0.2},
    boomy = {home = 0.35, label = "Boomy (lethal: dash, flip e pulo)", en = "Boomy (lethal: dash, flip, jump)", trig = "lethal", start = 1.7, dash = true, jump = 65, flip = 0, camAfter = 0.1, camSpeed = 3, camDur = 0.3},
    lee = {label = "Lee (twisted: câmera gira)", en = "Lee (twisted: cam turns)", trig = "m4", start = 0.2, dash = true, turn = -90, turnWait = 0.2, turn2 = 115, turn2Wait = 0.05},
}
S.ORDER = {"meow", "meow2", "king", "oreo", "kakyo", "kitty", "boomy", "lee"}
S.FIELDS = {"start", "jumpAt", "jump", "flip", "camAfter", "camSpeed", "camDur", "attach", "attachDur", "turn", "turnWait", "turn2", "turn2Wait", "home"}

local DEFAULTS = {UT_Data = "", UT_Range = 10, UT_CharTurn = true}
for _, k in ipairs(S.ORDER) do DEFAULTS["UT_" .. k] = false end
for k, v in pairs(DEFAULTS) do if CFG[k] == nil then CFG[k] = v end end
pcall(K.loadConfig)

-- valores editados pelo usuário (sobrepõem os modelos)
local over = {}
do
    local ok, t = pcall(function() return HttpService:JSONDecode(CFG.UT_Data) end)
    if ok and type(t) == "table" then over = t end
end
local function P(key, field)
    local o = over[key]
    if o and o[field] ~= nil then return o[field] end
    return S.PRESETS[key][field]
end
function S.get(key, field) return P(key, field) end
function S.set(key, field, v)
    if not S.PRESETS[key] then return false end
    over[key] = over[key] or {}
    over[key][field] = tonumber(v)
    local ok, js = pcall(function() return HttpService:JSONEncode(over) end)
    if ok then CFG.UT_Data = js pcall(K.saveConfig) end
    return true
end
function S.describe(key)
    local t = {}
    for _, f in ipairs(S.FIELDS) do
        local v = P(key, f)
        if v ~= nil and type(v) ~= "boolean" then t[#t + 1] = f .. "=" .. tostring(v) end
    end
    return table.concat(t, ", ")
end

-- ===================== passos =====================
local function root() return K.getRoot() end

local function jump(h)
    local r = root()
    local hum = K.getHum()
    if hum then pcall(function() hum:ChangeState(Enum.HumanoidStateType.Jumping) end) end
    if r then
        local v = r.AssemblyLinearVelocity
        r.AssemblyLinearVelocity = Vector3.new(v.X, h, v.Z)
        -- o jogo reaplica velocidade por alguns frames: reforça o impulso curto
        task.spawn(function()
            for _ = 1, 3 do
                RS.Heartbeat:Wait()
                local rr = root()
                if rr and rr.AssemblyLinearVelocity.Y < h * 0.6 then
                    local vv = rr.AssemblyLinearVelocity
                    rr.AssemblyLinearVelocity = Vector3.new(vv.X, h, vv.Z)
                end
            end
        end)
    end
end

-- vira o personagem para o alvo (o dash do jogo vai para onde você está olhando)
local function faceTarget(er)
    local r = root()
    if not r or not er or not er.Parent then return end
    local p = er.Position + er.AssemblyLinearVelocity * 0.08
    local flat = Vector3.new(p.X, r.Position.Y, p.Z)
    if (flat - r.Position).Magnitude > 0.5 then r.CFrame = CFrame.lookAt(r.Position, flat) end
end

-- puxa o personagem para o alvo por alguns instantes (cola nele mesmo no ar)
local function homeTo(er, dur, speed)
    local t0 = tick()
    local c
    c = RS.Heartbeat:Connect(function()
        local r = root()
        if not r or not er or not er.Parent or tick() - t0 >= dur then c:Disconnect() return end
        local d = er.Position - r.Position
        if d.Magnitude > 3 then r.AssemblyLinearVelocity = d.Unit * speed end
    end)
end

-- giro só do personagem (sem câmera e sem Shift Lock): usado no lugar do giro de tela
local function rotChar(deg)
    local r = root()
    if r then r.CFrame = r.CFrame * CFrame.Angles(0, math.rad(-deg), 0) end
end

local function faceFollow(targetRoot, speed, dur)
    local t0 = tick()
    local c
    c = RS.Heartbeat:Connect(function()
        local r = root()
        if not r or not targetRoot or not targetRoot.Parent or tick() - t0 >= dur then c:Disconnect() return end
        local goal = Vector3.new(targetRoot.Position.X, r.Position.Y, targetRoot.Position.Z)
        if (goal - r.Position).Magnitude < 0.5 then return end
        local want = CFrame.lookAt(r.Position, goal)
        r.CFrame = r.CFrame:Lerp(want, math.clamp(speed * 0.5, 0.1, 1))
    end)
end

-- câmera depois do script de câmera do Roblox (RenderStepped solto é sobrescrito)
local camBindId = 0
local function camStepFor(fn)
    camBindId = camBindId + 1
    local name = "KovakUT" .. camBindId
    RS:BindToRenderStep(name, Enum.RenderPriority.Camera.Value + 2, function()
        local ok, done = pcall(fn)
        if not ok or done then pcall(function() RS:UnbindFromRenderStep(name) end) end
    end)
end

local function flipCam()
    if CFG.UT_CharTurn ~= false then rotChar(180) return end
    local cam = WS.CurrentCamera
    if not cam then return end
    local n = 0
    camStepFor(function()
        n = n + 1
        local cf = cam.CFrame
        if n == 1 then
            local l = cf.LookVector
            cam.CFrame = CFrame.new(cf.Position, cf.Position + Vector3.new(-l.X, l.Y, -l.Z))
        end
        return n >= 1
    end)
end

local function camFollow(targetRoot, speed, dur)
    if CFG.UT_CharTurn ~= false then faceFollow(targetRoot, speed, dur) return end
    local cam = WS.CurrentCamera
    if not cam or not targetRoot then return end
    local part = targetRoot.Parent and targetRoot.Parent:FindFirstChild("Right Arm") or targetRoot
    local t0 = tick()
    camStepFor(function()
        if not part or not part.Parent or tick() - t0 >= dur then return true end
        local cf = cam.CFrame
        local d = Vector3.new(part.Position.X - cf.Position.X, 0, part.Position.Z - cf.Position.Z)
        if d.Magnitude < 0.01 then return end
        d = d.Unit
        local ty = math.atan2(d.Z, d.X)
        local cy = math.atan2(cf.LookVector.Z, cf.LookVector.X)
        local diff = math.atan2(math.sin(ty - cy), math.cos(ty - cy)) -- menor caminho
        local ny = cy + diff * math.min(1, speed)
        local pitch = math.asin(math.clamp(cf.LookVector.Y, -1, 1))
        cam.CFrame = CFrame.new(cf.Position, cf.Position + Vector3.new(math.cos(ny) * math.cos(pitch), math.sin(pitch), math.sin(ny) * math.cos(pitch)))
    end)
end

local function attach(targetRoot, up, dur)
    local t0 = tick()
    local c
    c = RS.Heartbeat:Connect(function()
        local r = root()
        if not r or not targetRoot or not targetRoot.Parent or tick() - t0 >= dur then c:Disconnect() return end
        r.CFrame = CFrame.new(targetRoot.Position + Vector3.new(0, up, 0)) * CFrame.Angles(math.rad(90), 0, 0)
        r.AssemblyLinearVelocity = Vector3.zero
    end)
end

local lastRun = 0
local function run(key)
    if tick() - lastRun < 1.2 then return end
    local e = K.closestEnemy(CFG.UT_Range or 10)
    if not e or not e.root then return end
    if P(key, "dash") and CFG.DashGate ~= false and K.dashGate and not K.dashGate(CFG.DashWait) then
        K.debugPrint("utech", key .. ": dash em recarga")
        return
    end
    lastRun = tick()
    local er = e.root
    if CFG.UT_CharTurn ~= false and K.noShiftlock then
        K.noShiftlock(true)
        task.delay(math.max(1.2, (P(key, "start") or 0) + 1.2), function() K.noShiftlock(false) end)
    end
    local function after(t, fn) task.delay(math.max(0, t), fn) end
    local start = P(key, "start") or 0
    if P(key, "jumpAt") then after(P(key, "jumpAt"), function() jump(P(key, "jump") or 50) end) end
    after(start, function()
        faceTarget(er)
        if P(key, "dash") then K.dash("fwd") end
        if P(key, "home") then homeTo(er, P(key, "home"), 70) end
        if P(key, "jump") and not P(key, "jumpAt") then jump(P(key, "jump")) end
        if P(key, "flip") ~= nil then
            after(P(key, "flip"), flipCam)
        end
        if P(key, "camSpeed") then
            after(P(key, "camAfter") or 0, function() camFollow(er, P(key, "camSpeed"), P(key, "camDur") or 0.2) end)
        end
        if P(key, "attach") then attach(er, P(key, "attach"), P(key, "attachDur") or 0.3) end
        if P(key, "turn") then
            task.spawn(function()
                task.wait(P(key, "turnWait") or 0.2)
                local cam = WS.CurrentCamera
                if CFG.UT_CharTurn ~= false then
                    rotChar(P(key, "turn"))
                    task.wait(P(key, "turn2Wait") or 0.05)
                    rotChar(P(key, "turn2") or 0)
                    return
                end
                if not cam then return end
                local function turnBy(deg)
                    local n = 0
                    camStepFor(function()
                        n = n + 1
                        if n == 1 then cam.CFrame = cam.CFrame * CFrame.Angles(0, math.rad(deg), 0) end
                        return true
                    end)
                end
                turnBy(P(key, "turn"))
                task.wait(P(key, "turn2Wait") or 0.05)
                turnBy(P(key, "turn2") or 0)
            end)
        end
    end)
end

-- ===================== gatilhos =====================
local conns = {}
local function unbind(n) if conns[n] then conns[n]:Disconnect() conns[n] = nil end end

local function anyOn()
    for _, k in ipairs(S.ORDER) do if CFG["UT_" .. k] then return true end end
    return false
end

local function hook(c)
    local h = c:WaitForChild("Humanoid", 5)
    if not h then return end
    unbind("anim")
    conns.anim = h.AnimationPlayed:Connect(function(track)
        local id = K.animIdOf(track)
        if not id then return end
        local kind
        if K.UPPERCUT_ANIMS[id] then kind = "upper"
        elseif id == LETHAL_ANIM then kind = "lethal"
        elseif id == M4_ANIM then kind = "m4" end
        if not kind then return end
        for _, k in ipairs(S.ORDER) do
            if CFG["UT_" .. k] and S.PRESETS[k].trig == kind then
                task.spawn(run, k)
                break -- uma tech por golpe, a primeira ligada
            end
        end
    end)
end

local function refresh()
    unbind("anim") unbind("char")
    if not anyOn() then return end
    if LP.Character then task.spawn(hook, LP.Character) end
    conns.char = LP.CharacterAdded:Connect(function(c) task.wait(0.5) hook(c) end)
end

function S.panelFields(k)
    local fields = {}
    local labels = {
        start = {"Espera após o golpe (s)", 0, 2.5, 0.01}, jumpAt = {"Pular em (s)", 0, 1.5, 0.01}, jump = {"Força do pulo", 20, 90, 1},
        flip = {"Virar para trás em (s)", 0, 1, 0.01}, camAfter = {"Seguir alvo depois de (s)", 0, 1.5, 0.01}, camSpeed = {"Velocidade do giro", 0.2, 6, 0.1},
        camDur = {"Duração do giro (s)", 0.05, 1, 0.01}, attach = {"Altura ao colar", 0.5, 6, 0.1}, attachDur = {"Tempo colado (s)", 0.05, 1.2, 0.01},
        turn = {"Giro 1 (graus)", -180, 180, 1}, turnWait = {"Espera do giro 1 (s)", 0, 0.8, 0.01}, turn2 = {"Giro 2 (graus)", -180, 180, 1},
        turn2Wait = {"Espera do giro 2 (s)", 0, 0.8, 0.01}, home = {"Puxar até o alvo (s)", 0, 1, 0.01},
    }
    local en = {
        start = "Wait after the move (s)", jumpAt = "Jump at (s)", jump = "Jump power", flip = "Turn around at (s)", camAfter = "Follow target after (s)",
        camSpeed = "Turn speed", camDur = "Turn duration (s)", attach = "Stick height", attachDur = "Stick time (s)", turn = "Turn 1 (deg)",
        turnWait = "Turn 1 wait (s)", turn2 = "Turn 2 (deg)", turn2Wait = "Turn 2 wait (s)", home = "Pull to target (s)",
    }
    for _, f in ipairs(S.FIELDS) do
        local v = P(k, f)
        local meta = labels[f]
        if type(v) == "number" and meta then
            fields[#fields + 1] = {label = L2(meta[1], en[f] or f), min = meta[2], max = meta[3], step = meta[4],
                get = function() return P(k, f) end, set = function(x) S.set(k, f, x) end}
        end
    end
    fields[#fields + 1] = {label = L2("Alcance do inimigo", "Enemy range"), min = 4, max = 30, step = 1,
        get = function() return CFG.UT_Range end, set = function(x) CFG.UT_Range = x end}
    fields[#fields + 1] = {label = L2("Girar só o personagem", "Turn character only"), list = {"sim", "não"},
        get = function() return (CFG.UT_CharTurn ~= false) and "sim" or "não" end,
        set = function(x) CFG.UT_CharTurn = (x == "sim") end}
    fields[#fields + 1] = {note = L2("Girar só o personagem desliga o Shift Lock durante a tech e não mexe na câmera.", "Character-only turn disables Shift Lock during the tech and never moves the camera.")}
    return fields
end

S.FEATURES = {}
for _, k in ipairs(S.ORDER) do
    local p = S.PRESETS[k]
    S.FEATURES[#S.FEATURES + 1] = {"UT_" .. k, p.label, p.en, function(on)
        CFG["UT_" .. k] = on
        refresh()
        if K.panel then
            if on then K.panel("ut_" .. k, L2(p.label, p.en), S.panelFields(k), {onClose = function()
                CFG["UT_" .. k] = false
                refresh()
                if K.uiToggle then pcall(K.uiToggle, {key = "UT_" .. k}, false) end
            end})
            else K.closePanel("ut_" .. k) end
        end
    end,
        L2("Gatilho: ", "Trigger: ") .. (p.trig == "upper" and L2("uppercut calibrado", "calibrated uppercut") or (p.trig == "lethal" and "Lethal Whirlwind" or "Twisted/M4")) .. L2(". Abre um mini painel para ajustar.", ". Opens a mini panel to tune it.")}
end

function S.reapply() refresh() end
function S.stopAll()
    for _, k in ipairs(S.ORDER) do CFG["UT_" .. k] = false end
    refresh()
end
