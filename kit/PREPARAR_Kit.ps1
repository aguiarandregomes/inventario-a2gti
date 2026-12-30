<#
================================================================================
 PREPARAR KIT - INVENTARIO DE EQUIPAMENTOS
 Remove o Mark of the Web dos arquivos do kit e verifica o Smart App Control.

 Rode UMA VEZ, na sua maquina, depois de baixar os arquivos e ANTES de deixar
 sincronizar para o SharePoint. O OneDrive nao sincroniza fluxos de dados
 alternativos, entao os arquivos que chegam nos usuarios ja vem limpos.

 Uso:
   powershell -NoProfile -ExecutionPolicy Bypass -File .\PREPARAR_Kit.ps1
   powershell ... -File .\PREPARAR_Kit.ps1 -Pasta "C:\caminho\da\pasta"
================================================================================
#>

[CmdletBinding()]
param([string] $Pasta = '')

if (-not $Pasta) { $Pasta = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path } }

Write-Host ""
Write-Host "  PREPARAR KIT - INVENTARIO DE EQUIPAMENTOS" -ForegroundColor Cyan
Write-Host "  ----------------------------------------------------------" -ForegroundColor DarkGray
Write-Host "  Pasta: $Pasta"
Write-Host ""

if (-not (Test-Path -LiteralPath $Pasta)) { Write-Host "  Pasta nao encontrada." -ForegroundColor Red; return }

# 1 - remove o Mark of the Web
$arquivos = @(Get-ChildItem -LiteralPath $Pasta -Recurse -File -EA 0)
$antes = 0
foreach ($a in $arquivos) {
    try { $null = Get-Item -LiteralPath $a.FullName -Stream Zone.Identifier -EA Stop; $antes++ } catch {}
}

if ($antes -gt 0) {
    Write-Host "  $antes arquivo(s) marcado(s) como baixado da internet." -ForegroundColor Yellow
    $arquivos | Unblock-File -EA SilentlyContinue

    $depois = 0
    foreach ($a in $arquivos) {
        try { $null = Get-Item -LiteralPath $a.FullName -Stream Zone.Identifier -EA Stop; $depois++ } catch {}
    }
    if ($depois -eq 0) { Write-Host "  Todos desbloqueados com sucesso." -ForegroundColor Green }
    else { Write-Host "  Restaram $depois arquivo(s) bloqueado(s)." -ForegroundColor Red }
} else {
    Write-Host "  Nenhum arquivo bloqueado. Kit pronto para distribuir." -ForegroundColor Green
    Write-Host "  (se ja rodou Unblock-File antes, esta e a resposta esperada)" -ForegroundColor DarkGray
}

# 2 - Smart App Control
Write-Host ""
$sac = $null
try { $sac = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\CI\Policy' -EA Stop).VerifiedAndReputablePolicyState } catch {}
switch ("$sac") {
    '0' { Write-Host "  Smart App Control: desativado. Sem impedimento." -ForegroundColor Green }
    '1' { Write-Host "  Smart App Control: ATIVO (Imposicao)." -ForegroundColor Yellow
          Write-Host "  Com os arquivos SEM a marca de origem externa, o SAC" -ForegroundColor Gray
          Write-Host "  nao impede a execucao. Manter os arquivos limpos e" -ForegroundColor Gray
          Write-Host "  distribuir por sincronizacao e suficiente." -ForegroundColor Gray }
    '2' { Write-Host "  Smart App Control: modo Avaliacao." -ForegroundColor Yellow
          Write-Host "  Manter os arquivos sem a marca de origem externa." -ForegroundColor Gray }
    default { Write-Host "  Smart App Control: nao configurado nesta maquina." -ForegroundColor Green }
}

Write-Host ""
Write-Host "  Aguarde o OneDrive concluir a sincronizacao antes de distribuir." -ForegroundColor Gray
Write-Host ""
