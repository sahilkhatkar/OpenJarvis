@echo off
rem Double-click for a hands-free voice conversation with Jarvis (Hindi/English).
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Start-Jarvis.ps1" -Talk
pause
