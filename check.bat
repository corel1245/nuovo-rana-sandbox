@echo off
setlocal
set "GODOT=godot"
if defined GODOT_BIN set "GODOT=%GODOT_BIN%"

echo [1/4] Import progetto...
"%GODOT%" --headless --import
if errorlevel 1 (
    echo [FAIL] Import fallito.
    exit /b 1
)

echo [2/4] Test puri core...
"%GODOT%" --headless -s res://tests/test_core_pure.gd
if errorlevel 1 (
    echo [FAIL] Test puri core falliti.
    exit /b 1
)

echo [3/4] Test puri sistemi...
"%GODOT%" --headless -s res://tests/test_systems_pure.gd
if errorlevel 1 (
    echo [FAIL] Test puri sistemi falliti.
    exit /b 1
)

echo [4/4] Chiusura headless...
"%GODOT%" --headless --quit
if errorlevel 1 (
    echo [FAIL] Chiusura headless fallita.
    exit /b 1
)

echo [OK] Verifica completa superata.
exit /b 0
