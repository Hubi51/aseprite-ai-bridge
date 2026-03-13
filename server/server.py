#!/usr/bin/env python3
"""
Aseprite AI Bridge Server
Verbindet Claude AI mit Aseprite über WebSocket
"""

import asyncio
import json
import websockets
import anthropic
import os
import sys
from datetime import datetime
from pathlib import Path

# ─────────────────────────────────────────────
# KONFIGURATION – wird in config.json gespeichert
# ─────────────────────────────────────────────
PORT = 8765
HOST = "localhost"
CONFIG_FILE = Path(__file__).parent / "config.json"

def load_config() -> dict:
    """Lädt Konfiguration aus config.json"""
    if CONFIG_FILE.exists():
        try:
            with open(CONFIG_FILE, "r") as f:
                return json.load(f)
        except Exception:
            pass
    return {}

def save_config(config: dict):
    """Speichert Konfiguration in config.json"""
    with open(CONFIG_FILE, "w") as f:
        json.dump(config, f, indent=2)
    print(f"✅ Konfiguration gespeichert in: {CONFIG_FILE}")

def get_api_key() -> str:
    """Gibt API Key zurück – aus config.json, Umgebungsvariable oder fragt den Nutzer"""
    # 1. Aus config.json
    config = load_config()
    if config.get("api_key") and config["api_key"] != "":
        return config["api_key"]

    # 2. Aus Umgebungsvariable
    env_key = os.environ.get("ANTHROPIC_API_KEY", "")
    if env_key:
        # Gleich speichern für nächstes Mal
        config["api_key"] = env_key
        save_config(config)
        return env_key

    # 3. Nutzer fragen und speichern
    print("")
    print("=" * 50)
    print("  🔑 Claude API Key benötigt")
    print("=" * 50)
    print("  Hol dir einen Key auf: https://console.anthropic.com/")
    print("")
    key = input("  Gib deinen Anthropic API Key ein: ").strip()
    if key:
        config["api_key"] = key
        save_config(config)
        print("  ✅ Key gespeichert – wird beim nächsten Start automatisch verwendet!")
        print("")
        return key

    print("  ❌ Kein API Key eingegeben. Server wird ohne KI-Funktion gestartet.")
    return ""

ANTHROPIC_API_KEY = get_api_key()

# ─────────────────────────────────────────────
# SYSTEM PROMPT – erklärt der KI was sie tun soll
# ─────────────────────────────────────────────
SYSTEM_PROMPT = """Du bist ein Pixel-Art-Assistent, der Aseprite über Lua-Befehle steuert.

Wenn der Nutzer etwas zeichnen möchte, antworte NUR mit einem JSON-Objekt (kein Text davor/danach).

Verfügbare Aktionen:

1. Pixel setzen:
{"action": "drawPixel", "x": 10, "y": 10, "r": 255, "g": 0, "b": 0, "a": 255}

2. Rechteck zeichnen (ausgefüllt):
{"action": "drawRect", "x": 5, "y": 5, "w": 20, "h": 10, "r": 255, "g": 100, "b": 0, "a": 255}

3. Rechteck (nur Umriss):
{"action": "drawRectBorder", "x": 5, "y": 5, "w": 20, "h": 10, "r": 255, "g": 100, "b": 0, "a": 255}

4. Linie zeichnen:
{"action": "drawLine", "x1": 0, "y1": 0, "x2": 30, "y2": 30, "r": 0, "g": 255, "b": 0, "a": 255}

5. Kreis zeichnen:
{"action": "drawCircle", "cx": 16, "cy": 16, "radius": 10, "r": 0, "g": 100, "b": 255, "a": 255}

6. Alles löschen (weißer Hintergrund):
{"action": "clear"}

7. Neuen Layer erstellen:
{"action": "newLayer", "name": "Mein Layer"}

8. Mehrere Aktionen auf einmal (als Array):
[
  {"action": "clear"},
  {"action": "drawRect", "x": 5, "y": 5, "w": 20, "h": 20, "r": 255, "g": 0, "b": 0, "a": 255},
  {"action": "drawCircle", "cx": 16, "cy": 16, "radius": 8, "r": 255, "g": 255, "b": 0, "a": 255}
]

Koordinaten: Die Sprite-Größe ist standardmäßig 32x32 Pixel.
Farben: r, g, b = 0-255, a = 255 für komplett opak.

Wenn der Nutzer eine Frage stellt oder kein Zeichenbefehl gewünscht ist, antworte normal als Text (kein JSON).
"""

connected_clients = set()
log_buffer = []

def log(msg):
    timestamp = datetime.now().strftime("%H:%M:%S")
    entry = f"[{timestamp}] {msg}"
    print(entry, flush=True)
    log_buffer.append(entry)

async def send_to_aseprite(websocket, data):
    """Sendet JSON-Befehl an Aseprite"""
    try:
        await websocket.send(json.dumps(data))
        log(f"→ Aseprite: {json.dumps(data)[:80]}...")
    except Exception as e:
        log(f"Fehler beim Senden: {e}")

async def ask_claude(user_message: str) -> str:
    """Sendet Nachricht an Claude und gibt Antwort zurück"""
    try:
        client = anthropic.Anthropic(api_key=ANTHROPIC_API_KEY)
        response = client.messages.create(
            model="claude-sonnet-4-20250514",
            max_tokens=1024,
            system=SYSTEM_PROMPT,
            messages=[{"role": "user", "content": user_message}]
        )
        return response.content[0].text.strip()
    except Exception as e:
        log(f"Claude API Fehler: {e}")
        return json.dumps({"action": "error", "message": str(e)})

async def handle_aseprite(websocket):
    """Verarbeitet Verbindungen von Aseprite"""
    client_addr = websocket.remote_address
    log(f"✅ Aseprite verbunden von {client_addr}")
    connected_clients.add(websocket)

    # Willkommensnachricht
    await websocket.send(json.dumps({
        "action": "status",
        "message": "Bridge Server bereit! Claude AI ist verbunden."
    }))

    try:
        async for message in websocket:
            log(f"← Aseprite: {message[:100]}")
            try:
                data = json.loads(message)
                msg_type = data.get("type", "")

                if msg_type == "prompt":
                    user_prompt = data.get("text", "")
                    log(f"🤖 Claude verarbeitet: '{user_prompt}'")

                    # Claude befragen
                    claude_response = await ask_claude(user_prompt)
                    log(f"🎨 Claude antwortet: {claude_response[:100]}")

                    # Versuche JSON zu parsen (Zeichenbefehl)
                    try:
                        parsed = json.loads(claude_response)
                        # Ist es ein Array oder einzelne Aktion?
                        if isinstance(parsed, list):
                            await websocket.send(json.dumps({
                                "action": "batch",
                                "commands": parsed
                            }))
                        else:
                            await websocket.send(json.dumps(parsed))
                    except json.JSONDecodeError:
                        # Kein JSON → Text-Antwort
                        await websocket.send(json.dumps({
                            "action": "message",
                            "text": claude_response
                        }))

                elif msg_type == "ping":
                    await websocket.send(json.dumps({"action": "pong"}))

            except json.JSONDecodeError:
                log(f"Ungültiges JSON empfangen: {message}")

    except websockets.exceptions.ConnectionClosed:
        log(f"❌ Aseprite getrennt ({client_addr})")
    finally:
        connected_clients.discard(websocket)

async def main():
    log("=" * 50)
    log("🚀 Aseprite AI Bridge Server startet...")
    log(f"   Port: {PORT}")
    log(f"   API Key: {'✅ gesetzt' if ANTHROPIC_API_KEY else '❌ fehlt'}")
    log(f"   Config:  {CONFIG_FILE}")
    log("=" * 50)

    if not ANTHROPIC_API_KEY:
        log("⚠️  WARNUNG: Kein API Key – KI-Funktion deaktiviert.")

    async with websockets.serve(handle_aseprite, HOST, PORT):
        log(f"✅ Server läuft auf ws://{HOST}:{PORT}")
        log("   Warte auf Aseprite-Verbindung...")
        await asyncio.Future()  # läuft ewig

if __name__ == "__main__":
    try:
        asyncio.run(main())
    except KeyboardInterrupt:
        log("Server gestoppt.")
