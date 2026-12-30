@echo off
title Preparar Kit - Inventario
cls
echo.
echo  ============================================================
echo    PREPARAR KIT DE INVENTARIO
echo  ============================================================
echo.
echo   Remove a marca de "arquivo baixado da internet" dos arquivos
echo   desta pasta. Sem isso o Windows bloqueia a execucao.
echo.
echo   Execute UMA VEZ, sempre que substituir arquivos do kit,
echo   e aguarde o OneDrive sincronizar antes de distribuir.
echo.
echo  ============================================================
echo.
pause
echo.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0PREPARAR_Kit.ps1"
echo.
pause
