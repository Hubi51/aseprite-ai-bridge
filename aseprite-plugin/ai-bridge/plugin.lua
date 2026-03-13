-- ============================================================
-- Aseprite AI Bridge Plugin
-- Verbindet Aseprite mit Claude AI über WebSocket
-- Installation: Diesen Ordner nach Aseprite/plugins/ kopieren
-- ============================================================

local SERVER_URL = "ws://localhost:8765"
local isConnected = false
local ws = nil
local statusText = "Nicht verbunden"
local chatHistory = {}
local MAX_HISTORY = 50

-- ─────────────────────────────────────────────
-- HILFSFUNKTIONEN
-- ─────────────────────────────────────────────

local function log(msg)
    print("[AI Bridge] " .. tostring(msg))
end

local function addToHistory(who, text)
    table.insert(chatHistory, { who = who, text = text })
    if #chatHistory > MAX_HISTORY then
        table.remove(chatHistory, 1)
    end
end

-- ─────────────────────────────────────────────
-- ZEICHEN-FUNKTIONEN
-- ─────────────────────────────────────────────

local function getActiveImage()
    if not app.sprite then
        log("Kein aktives Sprite!")
        return nil
    end
    local cel = app.sprite.cels[1]
    if not cel then
        log("Kein Cel gefunden!")
        return nil
    end
    return cel.image
end

local function doDrawPixel(cmd)
    local img = getActiveImage()
    if not img then return end
    local color = Color{ r = cmd.r or 0, g = cmd.g or 0, b = cmd.b or 0, a = cmd.a or 255 }
    img:drawPixel(cmd.x or 0, cmd.y or 0, color)
    app.refresh()
end

local function doDrawRect(cmd)
    local img = getActiveImage()
    if not img then return end
    local color = Color{ r = cmd.r or 0, g = cmd.g or 0, b = cmd.b or 0, a = cmd.a or 255 }
    local x, y, w, h = cmd.x or 0, cmd.y or 0, cmd.w or 10, cmd.h or 10
    for px = x, x + w - 1 do
        for py = y, y + h - 1 do
            img:drawPixel(px, py, color)
        end
    end
    app.refresh()
end

local function doDrawRectBorder(cmd)
    local img = getActiveImage()
    if not img then return end
    local color = Color{ r = cmd.r or 0, g = cmd.g or 0, b = cmd.b or 0, a = cmd.a or 255 }
    local x, y, w, h = cmd.x or 0, cmd.y or 0, cmd.w or 10, cmd.h or 10
    -- Obere & untere Kante
    for px = x, x + w - 1 do
        img:drawPixel(px, y, color)
        img:drawPixel(px, y + h - 1, color)
    end
    -- Linke & rechte Kante
    for py = y, y + h - 1 do
        img:drawPixel(x, py, color)
        img:drawPixel(x + w - 1, py, color)
    end
    app.refresh()
end

local function doDrawLine(cmd)
    local img = getActiveImage()
    if not img then return end
    local color = Color{ r = cmd.r or 0, g = cmd.g or 0, b = cmd.b or 0, a = cmd.a or 255 }
    local x1, y1, x2, y2 = cmd.x1 or 0, cmd.y1 or 0, cmd.x2 or 10, cmd.y2 or 10
    -- Bresenham Linie
    local dx = math.abs(x2 - x1)
    local dy = math.abs(y2 - y1)
    local sx = x1 < x2 and 1 or -1
    local sy = y1 < y2 and 1 or -1
    local err = dx - dy
    local x, y = x1, y1
    while true do
        img:drawPixel(x, y, color)
        if x == x2 and y == y2 then break end
        local e2 = 2 * err
        if e2 > -dy then err = err - dy; x = x + sx end
        if e2 < dx  then err = err + dx; y = y + sy end
    end
    app.refresh()
end

local function doDrawCircle(cmd)
    local img = getActiveImage()
    if not img then return end
    local color = Color{ r = cmd.r or 0, g = cmd.g or 0, b = cmd.b or 0, a = cmd.a or 255 }
    local cx, cy, radius = cmd.cx or 16, cmd.cy or 16, cmd.radius or 8
    -- Midpoint Kreis Algorithmus
    local x, y = radius, 0
    local err = 0
    while x >= y do
        -- 8 Oktanten
        local pts = {
            {cx+x, cy+y}, {cx+y, cy+x}, {cx-y, cy+x}, {cx-x, cy+y},
            {cx-x, cy-y}, {cx-y, cy-x}, {cx+y, cy-x}, {cx+x, cy-y}
        }
        for _, p in ipairs(pts) do
            img:drawPixel(p[1], p[2], color)
        end
        y = y + 1
        if err <= 0 then
            err = err + 2*y + 1
        end
        if err > 0 then
            x = x - 1
            err = err - 2*x + 1
        end
    end
    app.refresh()
end

local function doClear()
    local img = getActiveImage()
    if not img then return end
    local white = Color{ r = 255, g = 255, b = 255, a = 0 }
    img:clear(white)
    app.refresh()
end

local function doNewLayer(cmd)
    if not app.sprite then return end
    app.sprite:newLayer().name = cmd.name or "AI Layer"
    app.refresh()
end

-- ─────────────────────────────────────────────
-- BEFEHLS-DISPATCHER
-- ─────────────────────────────────────────────

local actions = {
    drawPixel     = doDrawPixel,
    drawRect      = doDrawRect,
    drawRectBorder= doDrawRectBorder,
    drawLine      = doDrawLine,
    drawCircle    = doDrawCircle,
    clear         = doClear,
    newLayer      = doNewLayer,
}

local function executeCommand(cmd)
    if not cmd or not cmd.action then return end
    local fn = actions[cmd.action]
    if fn then
        log("Führe aus: " .. cmd.action)
        fn(cmd)
    elseif cmd.action == "message" then
        addToHistory("KI", cmd.text or "")
    elseif cmd.action == "status" then
        statusText = cmd.message or "Verbunden"
        addToHistory("System", statusText)
    elseif cmd.action == "error" then
        addToHistory("Fehler", cmd.message or "Unbekannter Fehler")
    elseif cmd.action == "pong" then
        -- Heartbeat ok
    end
end

local function executeMessage(rawMsg)
    local ok, data = pcall(function() return json.decode(rawMsg) end)
    if not ok or not data then
        log("JSON Parse Fehler: " .. tostring(rawMsg))
        return
    end

    -- Batch-Befehle (Array)
    if data.action == "batch" and data.commands then
        app.transaction(function()
            for _, cmd in ipairs(data.commands) do
                executeCommand(cmd)
            end
        end)
        return
    end

    -- Einzelner Befehl
    if data.action ~= "message" and data.action ~= "status" and data.action ~= "error" then
        app.transaction(function()
            executeCommand(data)
        end)
    else
        executeCommand(data)
    end
end

-- ─────────────────────────────────────────────
-- WEBSOCKET VERBINDUNG
-- ─────────────────────────────────────────────

local function connectToServer(dlg)
    if ws then
        ws:close()
        ws = nil
    end

    log("Verbinde mit " .. SERVER_URL)
    statusText = "Verbinde..."

    ws = WebSocket{
        url = SERVER_URL,
        onconnect = function()
            isConnected = true
            statusText = "✅ Verbunden mit AI Bridge"
            log("Verbunden!")
            addToHistory("System", "Mit AI Bridge verbunden")
        end,
        ondisconnect = function()
            isConnected = false
            statusText = "❌ Verbindung getrennt"
            log("Getrennt.")
            addToHistory("System", "Verbindung getrennt")
        end,
        onmessage = function(ws_obj, msg, msgtype)
            log("Nachricht: " .. tostring(msg):sub(1, 80))
            executeMessage(msg)
        end,
        onerror = function(ws_obj, err)
            isConnected = false
            statusText = "Fehler: " .. tostring(err)
            log("WebSocket Fehler: " .. tostring(err))
        end
    }

    ws:connect()
end

-- ─────────────────────────────────────────────
-- DIALOG (Chat-Fenster)
-- ─────────────────────────────────────────────

local function buildChatText()
    local lines = {}
    for _, entry in ipairs(chatHistory) do
        local prefix = entry.who == "Du" and "👤 Du: "
                    or entry.who == "KI" and "🤖 KI: "
                    or "ℹ️  "
        table.insert(lines, prefix .. entry.text)
    end
    return table.concat(lines, "\n")
end

local function showDialog()
    local dlg = Dialog("Claude AI für Aseprite")

    -- Status
    dlg:label{ id="status", label="Status:", text=statusText }

    dlg:separator{}

    -- Verbinden / Trennen
    dlg:button{
        id="connect",
        text="🔌 Verbinden",
        onclick=function()
            connectToServer(dlg)
            dlg:modify{ id="status", text=statusText }
        end
    }
    dlg:button{
        id="disconnect",
        text="Trennen",
        onclick=function()
            if ws then ws:close() end
            isConnected = false
            statusText = "Getrennt"
            dlg:modify{ id="status", text=statusText }
        end
    }

    dlg:separator{ text="Chat" }

    -- Eingabefeld
    dlg:entry{
        id="prompt",
        label="Dein Befehl:",
        text="Zeichne einen roten Kreis in der Mitte",
        focus=true
    }

    -- Senden Button
    dlg:button{
        id="send",
        text="🎨 An KI senden",
        onclick=function()
            if not isConnected or not ws then
                app.alert("Nicht verbunden! Bitte zuerst verbinden.")
                return
            end
            local prompt = dlg.data.prompt
            if prompt and prompt ~= "" then
                addToHistory("Du", prompt)
                ws:sendText(json.encode({
                    type = "prompt",
                    text = prompt
                }))
                dlg:modify{ id="chat", text=buildChatText() }
                dlg:modify{ id="status", text="Warte auf KI..." }
            end
        end
    }

    dlg:separator{ text="Schnell-Befehle" }

    -- Schnell-Buttons
    dlg:button{
        text="🗑️ Alles löschen",
        onclick=function()
            if isConnected and ws then
                ws:sendText(json.encode({ type="prompt", text="Lösche alles" }))
            end
        end
    }
    dlg:button{
        text="🌈 Farbiges Muster",
        onclick=function()
            if isConnected and ws then
                ws:sendText(json.encode({ type="prompt", text="Zeichne ein buntes Muster mit verschiedenen Farben" }))
            end
        end
    }
    dlg:button{
        text="🏠 Einfaches Haus",
        onclick=function()
            if isConnected and ws then
                ws:sendText(json.encode({ type="prompt", text="Zeichne ein einfaches Haus als Pixel Art" }))
            end
        end
    }

    dlg:separator{ text="Verlauf" }

    -- Chat-Verlauf (read-only)
    dlg:entry{
        id="chat",
        text="",
        focus=false
    }

    dlg:button{
        text="❌ Schließen",
        onclick=function() dlg:close() end
    }

    dlg:show{ wait=false }
end

-- ─────────────────────────────────────────────
-- PLUGIN REGISTRIERUNG
-- ─────────────────────────────────────────────

function init(plugin)
    log("AI Bridge Plugin geladen!")

    plugin:newCommand{
        id = "AIBridgeOpen",
        title = "Claude AI Bridge öffnen",
        group = "edit_fill",
        onclick = function()
            showDialog()
        end
    }

    plugin:newCommand{
        id = "AIBridgeConnect",
        title = "AI Bridge: Verbinden",
        group = "edit_fill",
        onclick = function()
            connectToServer(nil)
            app.alert("Verbindungsversuch gestartet!\nÖffne 'Claude AI Bridge' für den Chat.")
        end
    }
end

function exit(plugin)
    if ws then
        ws:close()
    end
    log("AI Bridge Plugin entladen.")
end
