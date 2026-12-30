@echo off
title Consolidar Inventario
cls
echo.
echo  ============================================================
echo    CONSOLIDAR INVENTARIO
echo  ============================================================
echo.
echo   Gera a planilha Excel a partir dos inventarios recebidos.
echo   A pasta de origem e localizada automaticamente.
echo.
echo  ------------------------------------------------------------
echo   Opcional: reconciliacao com o Entra ID
echo.
echo   Para saber quem existe no Entra mas ainda nao coletou,
echo   exporte em: Entra admin center ^> Devices ^> All devices
echo   ^> Download devices, e informe o caminho do CSV abaixo.
echo.
echo   Deixe em branco e pressione ENTER para pular.
echo  ------------------------------------------------------------
echo.
set "CSV="
set /p CSV=Caminho do CSV do Entra (ou ENTER para pular): 
echo.

if defined CSV (
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Consolidar_Inventario.ps1" -CsvEntra "%CSV%"
) else (
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Consolidar_Inventario.ps1"
)

echo.
pause
