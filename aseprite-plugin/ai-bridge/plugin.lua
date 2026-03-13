-- ============================================================
-- Aseprite AI Bridge Plugin v3
-- Verbindet Aseprite mit Claude AI über WebSocket
-- Schnell-Buttons sind editierbar und werden in quickbuttons.json gespeichert
-- ============================================================

local SERVER_URL = "ws://localhost:8765"
local ws = nil
local isConnected = false
local statusText = "Nicht verbunden"
local chatLines = {}
local activeDialog = nil

-- Pfad zur quickbuttons.json (im selben Ordner wie plugin.lua)
local PLUGIN_DIR = app.fs.filePath(debug.getinfo(1,"S").source:sub(2))
local BUTTONS_FILE = PLUGIN_DIR .. "/quickbuttons.json"

-- Standard-Buttons falls keine Datei vorhanden
local DEFAULT_BUTTONS = {
    { label="Leeren",        prompt="clear" },
    { label="Roter Kreis",   prompt="Zeichne einen roten Kreis in der Mitte des 32x32 Sprites" },
    { label="Buntes Muster", prompt="Zeichne ein buntes Pixel-Art Muster mit mehreren Farben auf einem 32x32 Sprite" },
    { label="Pixel-Baum",   prompt="Zeichne einen einfachen gruenen Pixel-Art Baum auf einem 32x32 Sprite" },
    { label="Herz",          prompt="Zeichne ein rotes Pixel-Art Herz auf einem 32x32 Sprite" },
}

local quickButtons = {}

-- ─────────────────────────────────────────────
-- QUICKBUTTONS LADEN / SPEICHERN
-- ─────────────────────────────────────────────

local function loadButtons()
    local f = io.open(BUTTONS_FILE, "r")
    if f then
        local content = f:read("*all")
        f:close()
        local ok, data = pcall(json.decode, content)
        if ok and data and #data > 0 then
            quickButtons = data
            return
        end
    end
    -- Fallback: Defaults
    quickButtons = {}
    for _, b in ipairs(DEFAULT_BUTTONS) do
        table.insert(quickButtons, { label=b.label, prompt=b.prompt })
    end
end

local function saveButtons()
    local f = io.open(BUTTONS_FILE, "w")
    if f then
        f:write(json.encode(quickButtons))
        f:close()
    end
end

-- ─────────────────────────────────────────────
-- LOGGING & DIALOG UPDATE
-- ─────────────────────────────────────────────

local function log(msg)
    print("[AI Bridge] " .. tostring(msg))
end

local function updateDialog()
    if activeDialog == nil then return end
    pcall(function()
        activeDialog:modify{ id="lblStatus", text=statusText }
        activeDialog:modify{ id="txtChat",   text=table.concat(chatLines, "\n") }
    end)
end

local function addChat(who, text)
    local prefix = who == "Du" and "> Du: "
                or who == "KI" and "< KI: "
                or "  [" .. who .. "] "
    table.insert(chatLines, prefix .. text)
    if #chatLines > 40 then table.remove(chatLines, 1) end
    updateDialog()
end

-- ─────────────────────────────────────────────
-- ZEICHEN-FUNKTIONEN
-- ─────────────────────────────────────────────

local function getActiveImage()
    if not app.sprite then
        app.alert("Bitte zuerst ein Sprite oeffnen!")
        return nil
    end
    local cel = app.activeCel
    if not cel then
        if #app.sprite.cels > 0 then cel = app.sprite.cels[1]
        else app.alert("Kein Cel gefunden!"); return nil end
    end
    return cel.image
end

local function doDrawPixel(cmd)
    local img = getActiveImage(); if not img then return end
    img:drawPixel(cmd.x or 0, cmd.y or 0,
        Color{ r=cmd.r or 0, g=cmd.g or 0, b=cmd.b or 0, a=cmd.a or 255 })
    app.refresh()
end

local function doDrawRect(cmd)
    local img = getActiveImage(); if not img then return end
    local color = Color{ r=cmd.r or 0, g=cmd.g or 0, b=cmd.b or 0, a=cmd.a or 255 }
    for px = cmd.x or 0, (cmd.x or 0)+(cmd.w or 10)-1 do
        for py = cmd.y or 0, (cmd.y or 0)+(cmd.h or 10)-1 do
            img:drawPixel(px, py, color)
        end
    end
    app.refresh()
end

local function doDrawRectBorder(cmd)
    local img = getActiveImage(); if not img then return end
    local color = Color{ r=cmd.r or 0, g=cmd.g or 0, b=cmd.b or 0, a=cmd.a or 255 }
    local x, y, w, h = cmd.x or 0, cmd.y or 0, cmd.w or 10, cmd.h or 10
    for px = x, x+w-1 do img:drawPixel(px, y, color); img:drawPixel(px, y+h-1, color) end
    for py = y+1, y+h-2 do img:drawPixel(x, py, color); img:drawPixel(x+w-1, py, color) end
    app.refresh()
end

local function doDrawLine(cmd)
    local img = getActiveImage(); if not img then return end
    local color = Color{ r=cmd.r or 0, g=cmd.g or 0, b=cmd.b or 0, a=cmd.a or 255 }
    local x1,y1,x2,y2 = cmd.x1 or 0, cmd.y1 or 0, cmd.x2 or 10, cmd.y2 or 10
    local dx,dy = math.abs(x2-x1), math.abs(y2-y1)
    local sx = x1<x2 and 1 or -1
    local sy = y1<y2 and 1 or -1
    local err = dx-dy
    local x,y = x1,y1
    for _ = 1,2000 do
        img:drawPixel(x,y,color)
        if x==x2 and y==y2 then break end
        local e2 = 2*err
        if e2>-dy then err=err-dy; x=x+sx end
        if e2< dx then err=err+dx; y=y+sy end
    end
    app.refresh()
end

local function doDrawCircle(cmd)
    local img = getActiveImage(); if not img then return end
    local color = Color{ r=cmd.r or 0, g=cmd.g or 0, b=cmd.b or 0, a=cmd.a or 255 }
    local cx,cy,r = cmd.cx or 16, cmd.cy or 16, cmd.radius or 8
    local x,y,e = r,0,0
    while x>=y do
        for _,p in ipairs({{cx+x,cy+y},{cx+y,cy+x},{cx-y,cy+x},{cx-x,cy+y},
                            {cx-x,cy-y},{cx-y,cy-x},{cx+y,cy-x},{cx+x,cy-y}}) do
            img:drawPixel(p[1],p[2],color)
        end
        y=y+1
        if e<=0 then e=e+2*y+1 end
        if e>0  then x=x-1; e=e-2*x+1 end
    end
    app.refresh()
end

local function doClear()
    local img = getActiveImage(); if not img then return end
    img:clear(Color{r=0,g=0,b=0,a=0})
    app.refresh()
end

local function doNewLayer(cmd)
    if not app.sprite then return end
    app.sprite:newLayer().name = cmd.name or "AI Layer"
    app.refresh()
end

local actionMap = {
    drawPixel=doDrawPixel, drawRect=doDrawRect, drawRectBorder=doDrawRectBorder,
    drawLine=doDrawLine, drawCircle=doDrawCircle, clear=doClear, newLayer=doNewLayer,
}
local drawActions = { drawPixel=true,drawRect=true,drawRectBorder=true,
                      drawLine=true,drawCircle=true,clear=true,newLayer=true }

local function executeCommand(cmd)
    if not cmd or not cmd.action then return end
    local fn = actionMap[cmd.action]
    if fn then
        local ok, err = pcall(fn, cmd)
        if not ok then log("Fehler: "..tostring(err)) end
    elseif cmd.action == "message" then
        addChat("KI", cmd.text or "")
    elseif cmd.action == "status" then
        isConnected = true
        statusText = "Verbunden"
        addChat("System", cmd.message or "Bereit")
    elseif cmd.action == "error" then
        addChat("Fehler", cmd.message or "?")
    end
end

local function handleMessage(raw)
    local ok, data = pcall(json.decode, raw)
    if not ok or not data then return end
    if data.action == "batch" and data.commands then
        app.transaction(function()
            for _, cmd in ipairs(data.commands) do executeCommand(cmd) end
        end)
    elseif drawActions[data.action] then
        app.transaction(function() executeCommand(data) end)
    else
        executeCommand(data)
    end
    updateDialog()
end

-- ─────────────────────────────────────────────
-- WEBSOCKET
-- ─────────────────────────────────────────────

local function doSend(prompt)
    if not ws then app.alert("Nicht verbunden!"); return end
    if not prompt or prompt == "" then return end
    addChat("Du", prompt)
    statusText = "Warte auf Claude..."
    updateDialog()
    ws:sendText(json.encode({ type="prompt", text=prompt }))
end

local function doConnect()
    if ws then pcall(function() ws:close() end); ws = nil end
    isConnected = false
    statusText = "Verbinde..."
    updateDialog()

    ws = WebSocket{
        url = SERVER_URL,
        onconnect = function()
            isConnected = true
            statusText = "Verbunden!"
            addChat("System", "Verbunden mit AI Bridge Server")
        end,
        ondisconnect = function()
            isConnected = false
            statusText = "Getrennt"
            addChat("System", "Verbindung getrennt")
        end,
        onmessage = function(_, msg, _) handleMessage(msg) end,
        onerror = function(_, err)
            isConnected = false
            statusText = "Fehler! Laeuft der Server?"
            addChat("Fehler", tostring(err))
            updateDialog()
        end,
    }
    ws:connect()
end

-- ─────────────────────────────────────────────
-- SCHNELL-BUTTON EDITOR
-- ─────────────────────────────────────────────

local function showButtonEditor(onSaved)
    local editorDlg = Dialog{ title="Schnell-Buttons verwalten" }

    editorDlg:label{ label="", text="Deine Schnell-Buttons (Label | Prompt):" }
    editorDlg:newrow()

    -- Bestehende Buttons als editierbare Felder anzeigen
    for i, btn in ipairs(quickButtons) do
        editorDlg:entry{ id="lbl_"..i, label="#"..i.." Label:", text=btn.label }
        editorDlg:entry{ id="prm_"..i, label="Prompt:", text=btn.prompt }
        editorDlg:button{
            text="X Loeschen",
            onclick=function()
                table.remove(quickButtons, i)
                saveButtons()
                editorDlg:close()
                showButtonEditor(onSaved) -- Editor neu öffnen
            end
        }
        editorDlg:separator{}
    end

    -- Neuen Button hinzufügen
    editorDlg:label{ label="", text="Neuen Button hinzufuegen:" }
    editorDlg:newrow()
    editorDlg:entry{ id="new_lbl", label="Label:", text="" }
    editorDlg:entry{ id="new_prm", label="Prompt:", text="" }
    editorDlg:button{
        text="+ Hinzufuegen",
        onclick=function()
            local lbl = editorDlg.data.new_lbl
            local prm = editorDlg.data.new_prm
            if lbl ~= "" and prm ~= "" then
                table.insert(quickButtons, { label=lbl, prompt=prm })
                saveButtons()
                editorDlg:close()
                showButtonEditor(onSaved)
            else
                app.alert("Bitte Label und Prompt ausfuellen!")
            end
        end
    }

    editorDlg:separator{}

    editorDlg:button{
        text="Speichern & Schliessen",
        onclick=function()
            -- Alle geänderten Labels/Prompts speichern
            for i = 1, #quickButtons do
                local lbl = editorDlg.data["lbl_"..i]
                local prm = editorDlg.data["prm_"..i]
                if lbl and lbl ~= "" then quickButtons[i].label = lbl end
                if prm and prm ~= "" then quickButtons[i].prompt = prm end
            end
            saveButtons()
            editorDlg:close()
            if onSaved then onSaved() end
        end
    }
    editorDlg:button{ text="Abbrechen", onclick=function() editorDlg:close() end }

    editorDlg:show{ wait=true }
end

-- ─────────────────────────────────────────────
-- HAUPT-DIALOG
-- ─────────────────────────────────────────────

local function showDialog()
    if activeDialog then
        pcall(function() activeDialog:close() end)
        activeDialog = nil
    end

    loadButtons()

    local dlg = Dialog{ title="Claude AI Bridge", onclose=function()
        activeDialog = nil
    end }

    -- Status
    dlg:label{ id="lblStatus", label="Status:", text=statusText }
    dlg:newrow()

    -- Verbindung
    dlg:button{ text="Verbinden", onclick=function() doConnect() end }
    dlg:button{ text="Trennen", onclick=function()
        if ws then pcall(function() ws:close() end) end
        ws = nil; isConnected = false; statusText = "Getrennt"
        updateDialog()
    end }

    -- Prompt
    dlg:separator{ text="Prompt" }
    dlg:entry{ id="txtPrompt", label="Befehl:", text="Zeichne einen roten Kreis in der Mitte" }
    dlg:newrow()
    dlg:button{ text="Senden", onclick=function() doSend(dlg.data.txtPrompt) end }

    -- Schnell-Buttons
    dlg:separator{ text="Schnell-Buttons" }

    for _, btn in ipairs(quickButtons) do
        local capturedPrompt = btn.prompt
        dlg:button{ text=btn.label, onclick=function() doSend(capturedPrompt) end }
    end
    dlg:newrow()

    dlg:button{
        text="Bearbeiten...",
        onclick=function()
            showButtonEditor(function()
                -- Dialog neu öffnen damit neue Buttons sichtbar sind
                showDialog()
            end)
        end
    }

    -- Verlauf
    dlg:separator{ text="Verlauf" }
    dlg:entry{ id="txtChat", label="", text="" }

    dlg:show{ wait=false }
    activeDialog = dlg
end

-- ─────────────────────────────────────────────
-- PLUGIN REGISTRIERUNG
-- ─────────────────────────────────────────────

function init(plugin)
    log("AI Bridge v3 geladen")
    loadButtons()
    plugin:newCommand{
        id="AIBridgeOpen",
        title="Claude AI Bridge",
        group="edit_fill",
        onclick=function() showDialog() end
    }
end

function exit(plugin)
    if ws then pcall(function() ws:close() end) end
    if activeDialog then pcall(function() activeDialog:close() end) end
    log("AI Bridge entladen")
end
