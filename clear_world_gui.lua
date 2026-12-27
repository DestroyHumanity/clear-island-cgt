-- Clear World + GUI (Creative Growtopia Lua API)
-- Nyalakan /ghost dulu, lalu jalankan dari Developer Menu > Executor

local Delay = 300          -- ms antar pukulan

--[Area yang dibersihkan]
local StartY = 193
local MaxX = 199

--[Max pukulan per tile sebelum dilewati]
local MaxHits = 100

--[Movement][naikkan AntiSpeedMsPerTile ke 100-140 kalau masih rubberband]
local UseAntiSpeed = true
local AntiSpeedMsPerTile = 50
local AntiSpeedMaxStep = 2
local DelayStepPath = 100

local UseGhostFly = true   -- toggle Developer Menu > Misc > Ghost Fly

--[ID block yang TIDAK dihancurkan]
local Skip = {
    [6] = true, [8] = true, [242] = true, [5638] = true, [1796] = true,
    [5260] = true, [11550] = true, [4992] = true, [7188] = true
}

--[Main Script]
local WorldName
local Running, StartRequested = false, false

local function InWorld()
    if not Running then return false end
    local ok, w = pcall(GetWorld)
    return ok and w ~= nil and w.name == WorldName and GetLocal().netid ~= -1
end

local function CurTile()
    local me = GetLocal()
    if me.netid == -1 then return end
    return math.floor(me.pos.x / 32), math.floor(me.pos.y / 32)
end

local function sign(v)
    return (v > 0 and 1) or (v < 0 and -1) or 0
end

-- Pindah satu hop (maks AntiSpeedMaxStep tile), lalu cek posisi
local function Hop(cx, cy, nx, ny)
    local x, y = nx * 32, ny * 32
    SetLocalPos(x, y)
    SendPacketRaw(false, {type = 0, netid = GetLocal().netid, x = x, y = y})
    Sleep(math.max(math.abs(nx - cx) + math.abs(ny - cy), 1) * AntiSpeedMsPerTile)
    for _ = 1, 5 do
        Sleep(DelayStepPath)
        if not InWorld() then return false end
        local px, py = CurTile()
        if px == nx and py == ny then return true end
    end
    return false
end

local function Near(tx, ty)
    local x, y = CurTile()
    return x ~= nil and math.abs(x - tx) <= 1 and math.abs(y - ty) <= 1
end

-- FindPath tidak menunggu sampai tiba, jadi ditunggu di sini (maks 10 detik)
local function PathAndWait(tx, ty)
    if not InWorld() then return false end
    if Near(tx, ty) then return true end
    FindPath(tx, ty)
    for _ = 1, 100 do
        Sleep(100)
        if not InWorld() then return false end
        if Near(tx, ty) then return true end
    end
    return false
end

local function MoveTo(tx, ty)
    if not UseAntiSpeed then return PathAndWait(tx, ty) end
    local fails, steps = 0, 0
    while InWorld() and steps < 1000 do
        local cx, cy = CurTile()
        if cx == tx and cy == ty then return true end
        steps = steps + 1
        local dx, dy = tx - cx, ty - cy
        local nx, ny = cx, cy
        -- kalau hop gagal, coba sumbu yang satunya
        local horizontal = math.abs(dx) >= math.abs(dy)
        if fails == 1 and dx ~= 0 and dy ~= 0 then horizontal = not horizontal end
        if horizontal then
            nx = cx + sign(dx) * math.min(AntiSpeedMaxStep, math.abs(dx))
        else
            ny = cy + sign(dy) * math.min(AntiSpeedMaxStep, math.abs(dy))
        end
        if Hop(cx, cy, nx, ny) then
            fails = 0
        else
            fails = fails + 1
            if fails >= 3 then
                LogToConsole("`4[CLEAR] Stuck, pakai FindPath")
                return PathAndWait(tx, ty)
            end
        end
    end
    return false
end

local function HasBlock(x, y)
    local t = GetTile(x, y)
    return (t.fg ~= 0 or t.bg ~= 0) and not Skip[t.fg]
end

local function Punch(x, y)
    local me = GetLocal()
    SendPacketRaw(false, {
        type = 3, value = 18, netid = me.netid,
        x = me.pos.x, y = me.pos.y, px = x, py = y
    })
end

local function BreakTile(x, y)
    local hits = 0
    while hits < MaxHits do
        if not InWorld() or not HasBlock(x, y) then return end
        Punch(x, y)
        Sleep(Delay)
        hits = hits + 1
    end
    LogToConsole(string.format("`e[CLEAR] Tile %d,%d tidak bisa dipecah, dilewati", x, y))
end

-- Per blok 10 baris, arah kolom zig-zag
local function ClearIsland()
    local ok, w = pcall(GetWorld)
    if not ok or GetLocal().netid == -1 then
        LogToConsole("`4[CLEAR] Masuk ke world dulu")
        return false
    end
    WorldName = w.name
    local maxX = math.min(MaxX, w.width - 1)
    local startY = math.min(StartY, w.height - 1)
    if UseGhostFly then EditToggle("Ghost Fly", true) end

    local total = (math.floor(startY / 10) + 1) * (maxX + 1)
    local done = 0
    local flip = false
    for y2 = startY, 0, -10 do
        local y1 = math.max(y2 - 9, 0)
        local xs, xe, step = 0, maxX, 1
        if flip then xs, xe, step = maxX, 0, -1 end
        flip = not flip
        for x = xs, xe, step do
            for y = y1, y2 do
                if not InWorld() then
                    LogToConsole(Running and "`4[CLEAR] Keluar dari world" or "`e[CLEAR] Dihentikan")
                    return false
                end
                if HasBlock(x, y) then
                    if MoveTo(x, math.max(y - 1, 0)) then
                        BreakTile(x, y)
                    elseif InWorld() then
                        LogToConsole(string.format("`e[CLEAR] Tidak bisa ke tile %d,%d, dilewati", x, y))
                    end
                end
            end
            done = done + 1
            UI.Set("progress", {value = done / total, text = math.floor(done * 100 / total) .. "%"})
        end
    end
    return true
end

--[GUI]
UI.Window("clear", {title = "Clear World", width = 360, height = 300})
UI.Text("status", {parent = "clear", text = "Siap"})
UI.Progress("progress", {parent = "clear", value = 0, text = "0%"})
UI.Button("start", {parent = "clear", text = "Start"})
UI.SameLine("same", {parent = "clear"})
UI.Button("stop", {parent = "clear", text = "Stop", enabled = false})
UI.Separator("line", {parent = "clear"})
UI.Slider("delay", {parent = "clear", text = "Delay pukul (ms)", min = 100, max = 600, value = Delay})
UI.Slider("speed", {parent = "clear", text = "Ms per tile", min = 30, max = 200, value = AntiSpeedMsPerTile})
UI.Slider("starty", {parent = "clear", text = "Start Y", min = 0, max = StartY, value = StartY})
UI.Checkbox("ghost", {parent = "clear", text = "Ghost Fly", value = UseGhostFly})

local StartYMax = StartY

Script.On("OnUI", "clear_ui", function(id, event, value)
    if id == "start" and event == "click" and not Running then
        StartRequested = true
    elseif (id == "stop" and event == "click") or (id == "clear" and event == "close") then
        Running, StartRequested = false, false
        if event == "close" then KillMe() end
    elseif id == "delay" then
        Delay = math.floor(value)
    elseif id == "speed" then
        AntiSpeedMsPerTile = math.floor(value)
    elseif id == "starty" then
        StartY = math.min(math.floor(value), StartYMax)
    elseif id == "ghost" then
        UseGhostFly = value == 1
        EditToggle("Ghost Fly", UseGhostFly)
    end
end)

-- Loop utama: tombol hanya mengubah flag, kerja beratnya di sini
while true do
    if StartRequested then
        StartRequested, Running = false, true
        UI.Set("start", {enabled = false})
        UI.Set("stop", {enabled = true})
        UI.Set("status", {text = "Berjalan..."})
        local ok, result = pcall(ClearIsland)
        local status = "Berhenti"
        if not ok then
            status = "Error, cek tab Logs"
            Log(tostring(result))
        elseif result then
            status = "Selesai"
        end
        Running = false
        UI.Set("status", {text = status})
        UI.Set("start", {enabled = true})
        UI.Set("stop", {enabled = false})
    end
    Sleep(100)
end
