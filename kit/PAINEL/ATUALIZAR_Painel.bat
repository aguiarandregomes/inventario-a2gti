@echo off
title Painel de Inventario
cls
echo.
echo  ============================================================
echo    PAINEL DE INVENTARIO
echo  ============================================================
echo.
echo   Lendo os inventarios recebidos e montando o painel.
echo   O navegador vai abrir com os dados ja carregados.
echo.
rem ------------------------------------------------------------------
rem  Onde gravar o painel gerado:
rem    LOCAL       = pasta local, so nesta maquina
rem    BIBLIOTECA  = subpasta PAINEL no SharePoint, sincronizada (padrao)
rem
rem  O arquivo reune nome, e-mail e equipamento de TODA a frota.
rem  Ao abrir a biblioteca para os usuarios, a pasta PAINEL deve ficar
rem  com a heranca de permissoes quebrada e acesso restrito ao TI.
rem ------------------------------------------------------------------
set DESTINO=BIBLIOTECA

rem remove espacos acidentais: "BIBLIOTECA " nao casaria na comparacao
set DESTINO=%DESTINO: =%

if /I "%DESTINO%"=="BIBLIOTECA" (
  echo   Destino: biblioteca sincronizada ^(subpasta PAINEL^)
  echo.
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Atualizar_Painel.ps1" -SaidaNaBiblioteca
) else (
  echo   Destino: pasta local desta maquina
  echo.
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Atualizar_Painel.ps1"
)
echo.
echo  ============================================================
echo   Se o navegador nao abriu, leia as mensagens acima.
echo  ============================================================
echo.
pause
