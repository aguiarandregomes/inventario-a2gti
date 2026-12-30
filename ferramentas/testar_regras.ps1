<#
================================================================================
 TESTAR REGRAS - KIT DE INVENTARIO
 Roda os dois avaliadores de pendencia sobre os fixtures de exemplos\ e falha
 se as listas divergirem entre si ou do esperado.json (escrito a mao).

 Tambem testa o modo com seguranca.antivirusObrigatorio preenchido, usando um
 config temporario, para validar paridade entre consolidador e painel nos dois
 modos de avaliacao de antivirus.

 Codigo de saida: 0 = passou, 1 = falhou, 2 = sem Node.js.
================================================================================
#>

[CmdletBinding()]
param(
    [string] $Exemplos = '',
    [string] $Painel   = ''
)

$ErrorActionPreference = 'Stop'
$raiz = Split-Path $PSScriptRoot -Parent
if (-not $Exemplos) { $Exemplos = Join-Path $raiz 'exemplos' }
if (-not $Painel)   { $Painel   = Join-Path $raiz 'kit\PAINEL' }

$falhas = New-Object Collections.Generic.List[string]
function Ok    { param([string]$T) Write-Host "    [ OK ] $T" -ForegroundColor Green }
function Falha { param([string]$T) Write-Host "    [FALHA] $T" -ForegroundColor Red; $script:falhas.Add($T) }

if (-not (Get-Command node -ErrorAction SilentlyContinue)) {
    Write-Host "    Node.js ausente: teste de regras nao executado." -ForegroundColor Yellow
    exit 2
}

$tmp = Join-Path $env:TEMP ('Inventario_TesteRegras_' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp -Force | Out-Null
$harness = Join-Path $PSScriptRoot 'rodar_painel_node.js'

function Externo {
    param([string]$Exe, [string[]]$Argumentos)
    $ErrorActionPreference = 'Continue'
    $saida = & $Exe @Argumentos 2>&1 | ForEach-Object { "$_" }
    return [pscustomobject]@{ Codigo = $LASTEXITCODE; Saida = @($saida) }
}
function Script51 { param([string]$Arquivo, [string[]]$Argumentos)
    Externo 'powershell.exe' (@('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $Arquivo) + $Argumentos)
}
function Harness { param([string[]]$Argumentos)
    $r = Externo 'node' (@($harness) + $Argumentos)
    if ($r.Codigo -ne 0) { throw "harness falhou: $($r.Saida -join ' ')" }
    return ($r.Saida -join "`n") | ConvertFrom-Json
}

function Chaves { param($Lista) @($Lista | ForEach-Object { '{0}|{1}|{2}' -f "$($_.serie)".ToUpper(), $_.id, $_.sev } | Sort-Object) }
function Comparar {
    param([string]$Nome, [string[]]$A, [string]$NomeA, [string[]]$B, [string]$NomeB)
    $dif = @(Compare-Object @($A) @($B) -SyncWindow ([int]::MaxValue))
    if (-not $dif.Count) { Ok "$Nome ($($A.Count) pendencias)"; return }
    Falha "$Nome ($NomeA $($A.Count) x $NomeB $($B.Count))"
    foreach ($lado in @(@('<=', $NomeA), @('=>', $NomeB))) {
        $itens = @($dif | Where-Object SideIndicator -eq $lado[0] | ForEach-Object InputObject)
        $itens | Select-Object -First 12 | ForEach-Object { Write-Host "           so em $($lado[1]): $_" -ForegroundColor DarkGray }
        if ($itens.Count -gt 12) { Write-Host "           ... e mais $($itens.Count - 12) so em $($lado[1])" -ForegroundColor DarkGray }
    }
}

try {
    $esp = Get-Content (Join-Path $Exemplos 'esperado.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $sevDe = @{}
    $regras = Get-Content (Join-Path $Painel 'Regras_Pendencia.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($r in $regras.regras) { $sevDe[$r.id] = $r.sev }
    $listaEsp = foreach ($p in $esp.porSerie.PSObject.Properties) {
        foreach ($id in @($p.Value)) { [pscustomobject]@{ serie = $p.Name; id = $id; sev = $sevDe[$id] } }
    }
    $chEsp = Chaves $listaEsp

    # ---------------------------------------------------------- consolidador
    $saidaPs = Join-Path $tmp 'pendencias_ps.json'
    $r = Script51 (Join-Path $Painel 'Consolidar_Inventario.ps1') @('-Pasta', $Exemplos, '-SomentePendencias', $saidaPs)
    if ($r.Codigo -ne 0 -or -not (Test-Path $saidaPs)) {
        Falha "consolidador nao gerou a lista de pendencias (codigo $($r.Codigo))"
        $r.Saida | Where-Object { $_.Trim() } | Select-Object -First 3 | ForEach-Object { Write-Host "           $_" -ForegroundColor DarkGray }
        $ps = $null
    } else {
        $ps = Get-Content $saidaPs -Raw -Encoding UTF8 | ConvertFrom-Json
    }

    # ---------------------------------------------------------------- painel
    $html = Join-Path $tmp 'PAINEL_teste.html'
    $r = Script51 (Join-Path $Painel 'Atualizar_Painel.ps1') @('-Pasta', $Exemplos, '-Saida', $html, '-NaoAbrir')
    if (-not (Test-Path $html)) { Falha "Atualizar_Painel.ps1 nao gerou o painel (codigo $($r.Codigo))"; $js = $null }
    else { $js = Harness @($html) }

    Write-Host ""
    Write-Host "    Listas de pendencias (modo padrao: qualquer antivirus em dia)" -ForegroundColor White
    if ($js) {
        if ($js.erroScript) { Falha "painel gerado: erro de script: $($js.erroScript)" }
        if ($js.erroNaTela) { Falha "painel gerado: erro na tela: $($js.erroNaTela)" }
    }
    if ($ps -and $js) { Comparar 'consolidador = painel' (Chaves $ps.pendencias) 'consolidador' (Chaves $js.pendencias) 'painel' }
    if ($ps) { Comparar 'consolidador = esperado.json' (Chaves $ps.pendencias) 'consolidador' $chEsp 'esperado' }
    if ($js) { Comparar 'painel = esperado.json'       (Chaves $js.pendencias) 'painel'       $chEsp 'esperado' }

    if ($ps) {
        if ($ps.equipamentos -eq $esp.equipamentos) { Ok "consolidador: $($ps.equipamentos) equipamentos" }
        else { Falha "consolidador: $($ps.equipamentos) equipamentos, esperado $($esp.equipamentos)" }
        if ($ps.recoletasDescartadas -eq $esp.recoletasDescartadas) { Ok "consolidador: $($ps.recoletasDescartadas) recoleta descartada" }
        else { Falha "consolidador: $($ps.recoletasDescartadas) recoletas descartadas, esperado $($esp.recoletasDescartadas)" }
    }
    if ($js) {
        if ($js.equipamentos -eq $esp.equipamentos) { Ok "painel: $($js.equipamentos) equipamentos" }
        else { Falha "painel: $($js.equipamentos) equipamentos, esperado $($esp.equipamentos)" }
    }

    # ------------------------------------------ modo antivirusObrigatorio
    Write-Host ""
    Write-Host "    Modo antivirus obrigatorio (config customizado)" -ForegroundColor White
    $cfgOrigRaw = Get-Content (Join-Path (Split-Path $Painel -Parent) 'config.json') -Raw -Encoding UTF8

    $casosAv = @(
        @{ Nome = 'kaspersky'; Valor = 'Kaspersky';                 Rotulo = 'sem Kaspersky';             EsperadoSemAv = 8 }
        @{ Nome = 'defender';  Valor = 'Defender';                  Rotulo = 'sem Defender';              EsperadoSemAv = -1 }
        @{ Nome = 'aliases';   Valor = @('Kaspersky', 'Defender');  Rotulo = 'sem Kaspersky / Defender';  EsperadoSemAv = 1 }
    )
    foreach ($caso in $casosAv) {
        $cfgBase = $cfgOrigRaw | ConvertFrom-Json
        $cfgBase.seguranca.antivirusObrigatorio = $caso.Valor
        $cfgTmp    = Join-Path $tmp ("config_av_$($caso.Nome).json")
        $saidaPsAv = Join-Path $tmp ("pendencias_ps_av_$($caso.Nome).json")
        $htmlAv    = Join-Path $tmp ("PAINEL_teste_av_$($caso.Nome).html")
        [IO.File]::WriteAllText($cfgTmp, (ConvertTo-Json $cfgBase -Depth 8), [Text.UTF8Encoding]::new($false))

        $r1 = Script51 (Join-Path $Painel 'Consolidar_Inventario.ps1') @('-Config', $cfgTmp, '-Pasta', $Exemplos, '-SomentePendencias', $saidaPsAv)
        $r2 = Script51 (Join-Path $Painel 'Atualizar_Painel.ps1') @('-Config', $cfgTmp, '-Pasta', $Exemplos, '-Saida', $htmlAv, '-NaoAbrir')
        if ($r1.Codigo -ne 0 -or $r2.Codigo -ne 0 -or -not (Test-Path $saidaPsAv) -or -not (Test-Path $htmlAv)) {
            Falha "av obrigatorio ($($caso.Nome)): falha ao executar avaliadores"
            continue
        }
        $psAv = Get-Content $saidaPsAv -Raw -Encoding UTF8 | ConvertFrom-Json
        $jsAv = Harness @($htmlAv)
        if ($jsAv.erroScript -or $jsAv.erroNaTela) {
            Falha "av obrigatorio ($($caso.Nome)): erro no painel: $($jsAv.erroScript)$($jsAv.erroNaTela)"
            continue
        }
        Comparar "av obrigatorio ($($caso.Nome)): consolidador = painel" (Chaves $psAv.pendencias) 'consolidador' (Chaves $jsAv.pendencias) 'painel'
        if ($jsAv.kpis.kSemAvLbl -eq $caso.Rotulo) { Ok "rotulo KPI dinamico ($($caso.Nome)): '$($caso.Rotulo)'" }
        else { Falha "rotulo KPI dinamico inesperado ($($caso.Nome)): '$($jsAv.kpis.kSemAvLbl)', esperado '$($caso.Rotulo)'" }
        if ($caso.EsperadoSemAv -ge 0) {
            $qtdSemAv = @($psAv.pendencias | Where-Object { $_.id -eq 'sem-antivirus' }).Count
            if ($qtdSemAv -eq $caso.EsperadoSemAv) { Ok "av obrigatorio ($($caso.Nome)): $qtdSemAv alerta(s) sem-antivirus" }
            else { Falha "av obrigatorio ($($caso.Nome)): $qtdSemAv alerta(s) sem-antivirus, esperado $($caso.EsperadoSemAv)" }
            if ($caso.Nome -eq 'aliases') {
                $seriesSemAv = @($psAv.pendencias | Where-Object { $_.id -eq 'sem-antivirus' } | ForEach-Object { $_.serie })
                if ($seriesSemAv.Count -eq 1 -and $seriesSemAv[0] -eq 'SINTETICO12') { Ok "av obrigatorio (aliases): somente SINTETICO12 sem antivirus" }
                else { Falha "av obrigatorio (aliases): series inesperadas: $($seriesSemAv -join ', ')" }
            }
        }
    }

    # ----------------------------------------- carregamento manual e modelo
    Write-Host ""
    Write-Host "    Carregamento do painel" -ForegroundColor White
    if (Test-Path $html) {
        $man = Harness @($html, '--carregar', $Exemplos)
        if ($man.erroScript -or $man.erroNaTela) { Falha "painel gerado, carga manual: $($man.erroScript)$($man.erroNaTela)" }
        else { Comparar 'painel gerado, carga manual = esperado.json' (Chaves $man.pendencias) 'carga manual' $chEsp 'esperado' }
    }

    $modelo = Join-Path $Painel 'Dashboard_Inventario.html'
    foreach ($caso in @(@{ n = 'modelo aberto direto'; a = @() }, @{ n = 'modelo + carga manual'; a = @('--carregar', $Exemplos) })) {
        $r = Harness (@($modelo) + $caso.a)
        if ($r.erroScript)          { Falha "$($caso.n): erro de script: $($r.erroScript)" }
        elseif (-not $r.erroNaTela) { Falha "$($caso.n): nenhum erro visivel sem regras embutidas" }
        elseif ($r.appVisivel -or $r.equipamentos -gt 0) { Falha "$($caso.n): exibiu $($r.equipamentos) equipamento(s) sem regras" }
        else { Ok "$($caso.n): erro visivel e nenhum equipamento exibido" }
    }
}
catch {
    Falha "erro inesperado no teste: $($_.Exception.Message)"
}
finally {
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host ""
if ($falhas.Count) { Write-Host "    TESTE DE REGRAS REPROVADO: $($falhas.Count) falha(s)." -ForegroundColor Red; exit 1 }
Write-Host "    TESTE DE REGRAS APROVADO." -ForegroundColor Green
exit 0
