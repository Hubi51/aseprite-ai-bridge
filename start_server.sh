#!/bin/bash
echo "============================================"
echo "  Aseprite AI Bridge Server"
echo "============================================"
echo ""

cd "$(dirname "$0")/server"

if ! command -v python3 &> /dev/null; then
    echo "FEHLER: Python3 nicht gefunden!"
    exit 1
fi

echo "Installiere/prüfe Abhängigkeiten..."
pip3 install -r requirements.txt --quiet

echo ""
echo "Starte Server..."
echo "(Strg+C zum Beenden)"
echo ""

python3 server.py
