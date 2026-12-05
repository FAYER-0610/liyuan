@echo off
setlocal
set "game=%~dp0."
set "godot=%~dp0..\..\tools\godot\Godot_v4.7.2-stable_win64.exe"
set "console=%~dp0..\..\tools\godot\Godot_v4.7.2-stable_win64_console.exe"
if not exist "%godot%" (
    echo Godot 4.7.2 was not found at "%godot%".
    pause
    exit /b 1
)
set "needs_import="
for %%U in (hero infantry wall_guard commander shield_spear horse crossbow light_cav steppe_pony) do (
    if not exist "%game%\.godot\imported\%%U.glb-*.scn" set "needs_import=1"
)
if defined needs_import (
    "%console%" --headless --path "%game%" --import
    if errorlevel 1 (
        pause
        exit /b 1
    )
)
start "" "%godot%" --path "%game%" -- --regiment=light_cav
