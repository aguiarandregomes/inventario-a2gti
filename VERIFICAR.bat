@echo off
title Verificar Kit - Inventario
cls
rem Repassa argumentos: VERIFICAR.bat -SemTestes pula o teste das regras
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0verificar.ps1" %*
pause
