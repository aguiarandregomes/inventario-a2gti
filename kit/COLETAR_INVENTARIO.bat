@echo off
title Inventario de Equipamento
cls
echo.
echo  ============================================================
echo    INVENTARIO DE EQUIPAMENTO
echo  ============================================================
echo.
echo   Levantamento unico dos equipamentos da empresa.
echo   Leva menos de um minuto e nao exige nada de voce depois.
echo.
echo   O QUE ELE FAZ:
echo     - Le informacoes tecnicas do equipamento: modelo, numero
echo       de serie, memoria, disco, versao do Windows e a lista
echo       de programas instalados
echo     - Salva um arquivo na pasta do TI
echo.
echo   O QUE ELE NAO FAZ:
echo     - Nao instala nada
echo     - Nao altera nenhuma configuracao
echo     - Nao acessa seus arquivos, e-mails, senhas ou documentos
echo     - Nao monitora o que voce faz no computador
echo     - Nao fica rodando depois: executa uma vez e encerra
echo.
echo  ============================================================
echo.
echo   Pressione qualquer tecla para iniciar...
pause >nul
cls
echo.
echo   Coletando. Aguarde cerca de 30 segundos...
echo.

powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Inventario.ps1" -SomenteBiblioteca

echo.
echo  ============================================================
echo   Concluido. Obrigado!
echo.
echo   Se apareceu alguma mensagem em amarelo ou vermelho acima,
echo   tire um print da tela e envie para o TI.
echo  ============================================================
echo.
pause
