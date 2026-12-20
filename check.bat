@echo off
setlocal
set "GODOT=godot"
if defined GODOT_BIN set "GODOT=%GODOT_BIN%"

echo [1/3] Import progetto...
"%GODOT%" --headless --import
if errorlevel 1 (
    echo [FAIL] Import fallito.
    exit /b 1
)

echo [2/3] Test puri...
"%GODOT%" --headless -s res://tests/test_core_pure.gd
if errorlevel 1 (
    echo [FAIL] Test puri falliti.
    exit /b 1
)

echo [3/3] Chiusura headless...
"%GODOT%" --headless --quit
if errorlevel 1 (
    echo [FAIL] Chiusura headless fallita.
    exit /b 1
)

echo [OK] Verifica completa superata.
exit /b 0
