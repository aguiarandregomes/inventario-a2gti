@echo off
title Publicar Kit - Inventario
cls
rem Copia o kit para a biblioteca do SharePoint. Use -Simular para so listar.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0PUBLICAR.ps1" %*
pause
