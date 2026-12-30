@echo off
title Diagnostico de Ambiente - Inventario
cls
echo.
echo   Verificando se este equipamento esta apto para o coletor.
echo   Nada sera instalado ou alterado.
echo.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Diagnostico_Ambiente.ps1"
