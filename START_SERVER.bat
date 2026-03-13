@echo off
echo ============================================
echo   Aseprite AI Bridge Server
echo ============================================
echo.

REM Prüfe ob Python installiert ist
python --version >nul 2>&1
if errorlevel 1 (
    echo FEHLER: Python nicht gefunden!
    echo Bitte Python 3.8+ von https://python.org installieren.
    pause
    exit /b 1
)

REM Wechsle ins server Verzeichnis
cd /d "%~dp0server"

REM Installiere Abhängigkeiten falls nötig
echo Installiere/prüfe Abhängigkeiten...
pip install -r requirements.txt --quiet

echo.
echo Starte Server...
echo (Strg+C zum Beenden)
echo.

python server.py
pause
