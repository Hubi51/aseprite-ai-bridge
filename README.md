# 🎨 Aseprite AI Bridge

Verbindet **Aseprite** mit **Claude AI** – lass die KI direkt in Aseprite zeichnen!

---

## 📁 Projektstruktur

```
aseprite-ai-bridge/
├── server/
│   ├── server.py          ← Python Bridge Server (Claude ↔ Aseprite)
│   └── requirements.txt   ← Python Abhängigkeiten
├── aseprite-plugin/
│   └── ai-bridge/
│       ├── plugin.lua     ← Aseprite Lua Plugin
│       └── package.json   ← Plugin Metadaten
├── START_SERVER.bat       ← Windows: Server starten
├── start_server.sh        ← Mac/Linux: Server starten
└── README.md
```

---

## 🚀 Installation (3 Schritte)

### Schritt 1 – Python Server einrichten

**Windows:**
```bat
START_SERVER.bat
```

**Mac/Linux:**
```bash
chmod +x start_server.sh
./start_server.sh
```

Oder manuell:
```bash
cd server
pip install -r requirements.txt
set ANTHROPIC_API_KEY=sk-ant-dein-key-hier   # Windows
export ANTHROPIC_API_KEY=sk-ant-dein-key-hier # Mac/Linux
python server.py
```

> 🔑 **API Key holen:** https://console.anthropic.com/

---

### Schritt 2 – Aseprite Plugin installieren

1. Kopiere den ganzen Ordner `aseprite-plugin/ai-bridge/` nach:
   - **Windows:** `C:\Users\DEINNAME\AppData\Roaming\Aseprite\plugins\`
   - **Mac:** `~/Library/Application Support/Aseprite/plugins/`
   - **Linux:** `~/.config/aseprite/plugins/`

   *(Den genauen Pfad findest du in Aseprite unter Edit → Preferences → Extensions)*

2. Aseprite neu starten

3. Das Plugin erscheint unter **Edit → Claude AI Bridge öffnen**

---

### Schritt 3 – Verbinden und loslegen!

1. Server starten (Schritt 1)
2. In Aseprite: **Edit → Claude AI Bridge öffnen**
3. Auf **🔌 Verbinden** klicken
4. Befehl eingeben, z.B.:
   - *"Zeichne einen blauen Kreis in der Mitte"*
   - *"Erstelle ein Schachbrettmuster in schwarz-weiß"*
   - *"Zeichne ein einfaches Haus als Pixel Art"*
5. **🎨 An KI senden** – und zusehen!

---

## 💬 Beispiel-Befehle

| Was du tippst | Was passiert |
|---|---|
| `Zeichne einen roten Kreis` | Roter Kreis in der Mitte |
| `Mach das Canvas leer` | Alles wird gelöscht |
| `Zeichne ein Herz` | Pixel-Art Herz |
| `Buntes Muster mit 5 Farben` | Farbenfrohes Muster |
| `Pixel-Art Baum` | Einfacher Baum |
| `Regenbogen von links nach rechts` | Bunte Linien |

---

## 🏗️ Wie es funktioniert

```
Du tippst etwas
      ↓
Aseprite Plugin (Lua)
      ↓ WebSocket ws://localhost:8765
Python Bridge Server
      ↓ HTTPS
Claude AI (claude-sonnet-4)
      ↑ JSON Zeichenbefehle
Python Bridge Server
      ↑ WebSocket
Aseprite Plugin führt Befehle aus
      ↓
Dein Sprite wird geändert ✨
```

---

## ⚙️ Konfiguration

### Server Port ändern
In `server/server.py`:
```python
PORT = 8765  # ← hier ändern
```

In `aseprite-plugin/ai-bridge/plugin.lua`:
```lua
local SERVER_URL = "ws://localhost:8765"  # ← gleich ändern
```

### Sprite-Größe
Das Plugin geht von 32×32 Pixel aus. Für andere Größen: In `server/server.py` den System Prompt anpassen:
```python
# "Die Sprite-Größe ist standardmäßig 32x32 Pixel."
# ← Hier die gewünschte Größe eintragen
```

---

## ❓ Häufige Probleme

**"Nicht verbunden"**
→ Stelle sicher, dass `server.py` läuft (Konsole offen)

**"API Key fehlt"**
→ Hol dir einen Key auf https://console.anthropic.com/ und setze ihn als Umgebungsvariable

**Plugin erscheint nicht in Aseprite**
→ Prüfe den Plugin-Ordner und starte Aseprite neu

**Zeichnung sieht komisch aus**
→ Probiere genauere Beschreibungen, z.B. "32x32 Pixel Sprite, roter Kreis bei x=16,y=16 mit Radius 8"

---

## 🔧 Erweiterung

Du kannst neue Zeichenbefehle hinzufügen:

**In `server.py`** (System Prompt erweitern):
```python
# Neue Aktion beschreiben, z.B.:
# 9. Farbverlauf:
# {"action": "gradient", "x1": 0, "y1": 0, "x2": 32, ...}
```

**In `plugin.lua`** (Handler hinzufügen):
```lua
local function doGradient(cmd)
    -- Implementierung
end
actions["gradient"] = doGradient
```

---

## 📄 Lizenz

MIT – mach damit was du willst!
