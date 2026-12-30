<#
================================================================================
 DIAGNOSTICO DE AMBIENTE - INVENTARIO DE EQUIPAMENTOS
 Verifica se a maquina esta apta a rodar o coletor ANTES de distribuir.
 Nao altera nada. Nao instala nada. Somente leitura + 1 teste de escrita.

 Uso:
   powershell -NoProfile -ExecutionPolicy Bypass -File .\Diagnostico_Ambiente.ps1
   powershell ... -File .\Diagnostico_Ambiente.ps1 -Biblioteca "INVENTARIO"

 Versao 2.0
================================================================================
#>

[CmdletBinding()]
param(
    [string] $Config     = '',
    [string] $Biblioteca = '',
    [string] $Marcador   = ''
)

$ErrorActionPreference = 'Continue'
$ProgressPreference    = 'SilentlyContinue'

$raizScript = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
$arqComum = Join-Path $raizScript 'Comum.ps1'
if (-not (Test-Path -LiteralPath $arqComum)) {
    throw "Comum.ps1 nao encontrado em $raizScript. Ele deve ficar junto ao diagnostico."
}
. $arqComum

$cfgInfo = Get-ConfigInventario -BaseDir $raizScript -CaminhoConfig $Config
$cfg     = $cfgInfo.Config

$EmpresaNome = "$($cfg.empresa.nome)".Trim()
$EquipeNome  = if ("$($cfg.empresa.equipe)".Trim()) { "$($cfg.empresa.equipe)".Trim() } else { "TI $EmpresaNome" }
$PastaLocal  = "$($cfg.produto.pastaLocal)".Trim()
$NomeTarefa  = if ("$($cfg.produto.nomeTarefa)".Trim()) { "$($cfg.produto.nomeTarefa)".Trim() } else { "$PastaLocal - Coleta" }
$ModoEntrega = "$($cfg.entrega.modo)".Trim().ToLowerInvariant()
$CaminhoFixo = "$($cfg.entrega.caminho)".Trim()
$AvObrigTermos = @(Get-TermosAntivirusObrigatorio -Valor $(if ($cfg.seguranca) { $cfg.seguranca.antivirusObrigatorio } else { '' }))
$AvObrigRotulo = $AvObrigTermos -join ' / '
if (-not $Biblioteca) { $Biblioteca = "$($cfg.entrega.biblioteca)".Trim() }
if (-not $Marcador)   { $Marcador   = "$($cfg.entrega.marcador)".Trim() }

$resultados = New-Object Collections.Generic.List[object]
$bloqueios  = 0
$avisos     = 0

function Checar {
    param([string] $Item, [string] $Estado, [string] $Detalhe)
    $script:resultados.Add([pscustomobject]@{ Item=$Item; Estado=$Estado; Detalhe=$Detalhe })
    switch ($Estado) {
        'OK'       { $cor='Green';  $tag='[ OK ]' }
        'AVISO'    { $cor='Yellow'; $tag='[AVISO]'; $script:avisos++ }
        'BLOQUEIO' { $cor='Red';    $tag='[BLOQ ]'; $script:bloqueios++ }
        default    { $cor='Gray';   $tag='[INFO]' }
    }
    Write-Host ("  {0} {1,-34} {2}" -f $tag, $Item, $Detalhe) -ForegroundColor $cor
}

Write-Host ""
Write-Host "  DIAGNOSTICO DE AMBIENTE - $EquipeNome" -ForegroundColor Cyan
Write-Host "  ==========================================================" -ForegroundColor DarkGray
Write-Host "  Maquina: $env:COMPUTERNAME    Usuario: $env:USERNAME    Entrega: $ModoEntrega"
Write-Host "  ----------------------------------------------------------" -ForegroundColor DarkGray

# 1 - versao do PowerShell
$psv = $PSVersionTable.PSVersion
if ($psv.Major -ge 5) { Checar 'Versao do PowerShell' 'OK' "$psv" }
else { Checar 'Versao do PowerShell' 'BLOQUEIO' "$psv - requer 5.0 ou superior" }

# 2 - modo de linguagem (AppLocker / WDAC restringem)
$modo = $ExecutionContext.SessionState.LanguageMode
if ($modo -eq 'FullLanguage') { Checar 'Modo de linguagem' 'OK' "$modo" }
else { Checar 'Modo de linguagem' 'BLOQUEIO' "$modo - AppLocker ou WDAC vai impedir a coleta" }

# 3 - politica de execucao
$politicas = Get-ExecutionPolicy -List
$viaPolitica = $politicas | Where-Object { $_.Scope -in 'MachinePolicy','UserPolicy' -and
                                           $_.ExecutionPolicy -notin 'Undefined','Bypass' }
if ($viaPolitica) {
    Checar 'Politica de execucao' 'AVISO' "Definida por politica: $($viaPolitica.ExecutionPolicy) - testar se -Bypass e respeitado"
} else {
    Checar 'Politica de execucao' 'OK' 'Sem politica restritiva - -Bypass funciona'
}

# 4 - privilegio administrativo
if (Test-Admin) { Checar 'Privilegio de administrador' 'OK' 'Elevado - coleta completa' }
else { Checar 'Privilegio de administrador' 'AVISO' 'Padrao - BitLocker, bateria e TPM ficarao N/D' }

# 5 - Agendador de Tarefas acessivel
try {
    Get-ScheduledTask -TaskName 'NaoExisteEsseNome_TesteInventario' -ErrorAction SilentlyContinue | Out-Null
    Get-ScheduledTask -ErrorAction Stop | Select-Object -First 1 | Out-Null
    Checar 'Agendador de Tarefas' 'OK' 'Modulo ScheduledTasks disponivel'
} catch {
    Checar 'Agendador de Tarefas' 'BLOQUEIO' 'Sem acesso - tarefa agendada nao podera ser registrada'
}

# 6 - WMI / CIM respondendo
try {
    $null = Get-CimInstance Win32_ComputerSystem -ErrorAction Stop
    $null = Get-CimInstance Win32_BIOS -ErrorAction Stop
    Checar 'WMI / CIM' 'OK' 'Respondendo normalmente'
} catch {
    Checar 'WMI / CIM' 'BLOQUEIO' "Falha: $($_.Exception.Message)"
}

# 7 e 8 - transporte conforme entrega.modo
$sincronizadas = New-Object Collections.Generic.List[object]
if ($ModoEntrega -eq 'onedrive') {
    $odProc = Get-Process OneDrive -ErrorAction SilentlyContinue
    if ($odProc) { Checar 'Processo do OneDrive' 'OK' "PID $($odProc[0].Id)" }
    else { Checar 'Processo do OneDrive' 'BLOQUEIO' 'Nao esta em execucao - sem sincronizacao nao ha entrega' }

    try {
        Get-ChildItem 'HKCU:\Software\SyncEngines\Providers\OneDrive' -ErrorAction Stop | ForEach-Object {
            $p = Get-ItemProperty $_.PSPath -ErrorAction SilentlyContinue
            if ($p.MountPoint) {
                $sincronizadas.Add([pscustomobject]@{
                    Caminho = $p.MountPoint; Url = "$($p.UrlNamespace)"
                    Tipo = "$($p.LibraryType)"; Origem = 'Sincronizada' })
            }
        }
    } catch {}

    $raizes = @(Get-RaizesOneDrive)
    foreach ($raiz in $raizes) {
        $sincronizadas.Add([pscustomobject]@{ Caminho = $raiz; Url = ''; Tipo = ''; Origem = 'Sincronizada' })
        try {
            Get-ChildItem -Path $raiz -Directory -Depth 2 -ErrorAction SilentlyContinue | ForEach-Object {
                $sincronizadas.Add([pscustomobject]@{ Caminho = $_.FullName; Url = ''; Tipo = ''; Origem = 'Pasta' })
            }
        } catch {}
    }

    $raizesProibidas = @($env:OneDrive, $env:OneDriveCommercial, $env:OneDriveConsumer) |
                       Where-Object { $_ } | ForEach-Object { $_.TrimEnd('\').ToUpperInvariant() }
    $sincronizadas = [Collections.Generic.List[object]]@(
        $sincronizadas |
        Where-Object { Test-Path -LiteralPath $_.Caminho } |
        Where-Object { $_.Caminho.TrimEnd('\').ToUpperInvariant() -notin $raizesProibidas } |
        Sort-Object Caminho -Unique)

    $qtdSync   = @($sincronizadas | Where-Object Origem -eq 'Sincronizada').Count
    $qtdAtalho = @($sincronizadas | Where-Object Origem -eq 'Pasta').Count
    if ($sincronizadas.Count) {
        Checar 'Pastas do OneDrive detectadas' 'OK' "$qtdSync biblioteca(s) + $qtdAtalho subpasta(s)"
    } else {
        Checar 'Pastas do OneDrive detectadas' 'BLOQUEIO' 'Nenhuma pasta corporativa encontrada'
    }
} else {
    Checar 'Modo de entrega' 'OK' "Pasta configurada (SMB/local)"
    if ($CaminhoFixo -and (Test-Path -LiteralPath $CaminhoFixo -PathType Container)) {
        Checar 'Acesso a pasta configurada' 'OK' $CaminhoFixo
    } else {
        Checar 'Acesso a pasta configurada' 'BLOQUEIO' "Inacessivel ou vazia: $CaminhoFixo"
    }
}

# 9 - destino final
$resDestino = Resolve-PastaEntrega -Modo $ModoEntrega -CaminhoFixo $CaminhoFixo `
                                   -Biblioteca $Biblioteca -Marcador $Marcador
$alvo = $resDestino.Caminho
if ($alvo) {
    $estadoDest = if ($resDestino.Origem -eq 'NomePasta') { 'AVISO' } else { 'OK' }
    $sufixo = if ($resDestino.Origem -eq 'NomePasta') { ' - crie o marcador para maior seguranca' } else { '' }
    Checar "Destino ($($resDestino.Origem))" $estadoDest "$alvo$sufixo"
} else {
    Checar 'Destino' 'BLOQUEIO' $resDestino.MotivoFalha
    foreach ($c in $resDestino.Candidatos) {
        Write-Host "         -> [$($c.Origem)] $($c.Caminho)" -ForegroundColor DarkGray
    }
}

# 10 - teste real de escrita no destino
if ($alvo -and (Test-Path -LiteralPath $alvo -PathType Container)) {
    $teste = Join-Path $alvo ("_teste_inventario_{0}.txt" -f (Get-Date -Format 'HHmmss'))
    try {
        "teste de escrita - $(Get-Date)" | Out-File -LiteralPath $teste -Encoding UTF8 -ErrorAction Stop
        Start-Sleep -Milliseconds 500
        if (Test-Path -LiteralPath $teste) {
            Remove-Item -LiteralPath $teste -Force -ErrorAction SilentlyContinue
            Checar 'Escrita no destino' 'OK' 'Arquivo criado e removido com sucesso'
        } else {
            Checar 'Escrita no destino' 'BLOQUEIO' 'Arquivo nao persistiu'
        }
    } catch {
        Checar 'Escrita no destino' 'BLOQUEIO' "Sem permissao de escrita: $($_.Exception.Message)"
    }
}

# 11 - pasta local de trabalho (independente do usuario)
$pastaBase = Get-PastaTrabalhoLocal -PastaLocal $PastaLocal
try {
    New-Item -ItemType Directory -Path $pastaBase -Force -ErrorAction Stop | Out-Null
    $t2 = Join-Path $pastaBase '_teste.txt'
    'x' | Out-File -LiteralPath $t2 -ErrorAction Stop
    Remove-Item -LiteralPath $t2 -Force
    Checar 'Escrita na pasta local' 'OK' $pastaBase
} catch {
    Checar 'Escrita na pasta local' 'BLOQUEIO' "Sem permissao: $($_.Exception.Message)"
}

# 12 - antivirus presente (exibe todos os instalados e valida o obrigatorio)
$avsRaw = @(Get-CimInstance -Namespace root\SecurityCenter2 -ClassName AntiVirusProduct -EA 0)
$avsLista = @($avsRaw | ForEach-Object {
    $estado = $_.productState
    [pscustomobject]@{
        Produto    = "$($_.displayName)"
        Ativo      = (($estado -band 0x1000) -eq 0x1000)
        Atualizado = (($estado -band 0x10) -eq 0)
    }
})
$avResumo = Format-AntivirusLista -AntivirusLista $avsLista

if ($AvObrigTermos.Count -gt 0) {
    $achadoEm = ''
    foreach ($termo in $AvObrigTermos) {
        $matchSc = $avsLista | Where-Object { $_.Produto -like "*$termo*" } | Select-Object -First 1
        if ($matchSc) { $achadoEm = "$($matchSc.Produto) (SecurityCenter2)"; break }
    }
    if (-not $achadoEm) {
        $uninstNomes = @(Get-Safe {
            Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
                             'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*' -EA 0 |
            Where-Object { $_.DisplayName } |
            ForEach-Object { "$($_.DisplayName)" }
        } @())
        foreach ($termo in $AvObrigTermos) {
            $matchUn = $uninstNomes | Where-Object { $_ -like "*$termo*" } | Select-Object -First 1
            if ($matchUn) { $achadoEm = "$matchUn (programas instalados)"; break }
        }
    }
    if ($achadoEm) {
        Checar "Antivirus ($AvObrigRotulo)" 'OK' "Encontrado: $achadoEm | Instalados: $avResumo"
    } else {
        Checar "Antivirus ($AvObrigRotulo)" 'AVISO' "$AvObrigRotulo nao encontrado | Instalados: $avResumo"
    }
} else {
    if ($avsLista.Count) {
        $emDia = @($avsLista | Where-Object { $_.Ativo -eq $true -and $_.Atualizado -eq $true })
        if ($emDia.Count) { Checar 'Antivirus' 'OK' $avResumo }
        else { Checar 'Antivirus' 'AVISO' "$avResumo - nenhum ativo e atualizado" }
    } else {
        Checar 'Antivirus' 'AVISO' 'Nenhum antivirus detectado nesta maquina'
    }
}

# 13 - tarefa ja instalada
$tarefa = Get-ScheduledTask -TaskName $NomeTarefa -ErrorAction SilentlyContinue
if ($tarefa) {
    $info = $tarefa | Get-ScheduledTaskInfo
    Checar 'Tarefa ja instalada' 'INFO' "Estado: $($tarefa.State) | Ultima exec: $($info.LastRunTime) | Resultado: $($info.LastTaskResult)"
} else {
    Checar 'Tarefa ja instalada' 'INFO' 'Nao - coleta pontual / instalacao nova'
}

# 14 - fila pendente de coletas anteriores (LOCALAPPDATA e ProgramData)
$qtdFila = 0
foreach ($fdir in (Get-FilasInventario -PastaLocal $PastaLocal)) {
    if (Test-Path -LiteralPath $fdir) {
        $qtdFila += @(Get-ChildItem -LiteralPath $fdir -Filter 'INV_*' -EA 0).Count
    }
}
if ($qtdFila -gt 0) { Checar 'Fila de reenvio' 'AVISO' "$qtdFila arquivo(s) pendente(s) de entrega" }
else { Checar 'Fila de reenvio' 'OK' 'Vazia' }

# 15 - Smart App Control (Windows 11)
$sac = Get-Safe { (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\CI\Policy' -EA Stop).VerifiedAndReputablePolicyState } $null
switch ("$sac") {
    '0' { Checar 'Smart App Control' 'OK' 'Desativado' }
    '1' { Checar 'Smart App Control' 'AVISO' 'ATIVO (Imposicao) - manter os arquivos sem MOTW' }
    '2' { Checar 'Smart App Control' 'AVISO' 'Modo Avaliacao - manter os arquivos sem MOTW' }
    default { Checar 'Smart App Control' 'OK' 'Nao configurado nesta maquina' }
}

# 16 - Mark of the Web nos arquivos do kit
$marcados = @()
foreach ($arq in (@(Get-ChildItem -LiteralPath $raizScript -File -Filter *.ps1 -EA 0) +
                  @(Get-ChildItem -LiteralPath $raizScript -File -Filter *.bat -EA 0))) {
    $z = Get-Safe { Get-Item -LiteralPath $arq.FullName -Stream Zone.Identifier -EA Stop } $null
    if ($z) { $marcados += $arq.Name }
}
$marcados = @($marcados | Sort-Object -Unique)
if ($marcados.Count) {
    Checar 'Mark of the Web' 'BLOQUEIO' "$($marcados.Count) arquivo(s) marcado(s) como baixado da internet"
    Write-Host "         -> $($marcados -join ', ')" -ForegroundColor DarkGray
    Write-Host "         -> Corrigir com: PREPARAR_Kit.bat" -ForegroundColor DarkGray
} else {
    Checar 'Mark of the Web' 'OK' 'Nenhum arquivo bloqueado nesta pasta'
}

# ------------------------------------------------------------------ veredito
Write-Host "  ----------------------------------------------------------" -ForegroundColor DarkGray
Write-Host ""
if ($bloqueios -gt 0) {
    Write-Host "  VEREDITO: NAO EXECUTAR" -ForegroundColor Red
    Write-Host "  $bloqueios bloqueio(s) e $avisos aviso(s). Resolva os itens [BLOQ] acima." -ForegroundColor Red
} elseif ($avisos -gt 0) {
    Write-Host "  VEREDITO: APTO COM RESSALVAS" -ForegroundColor Yellow
    Write-Host "  $avisos aviso(s). A coleta funciona, com as limitacoes indicadas." -ForegroundColor Yellow
} else {
    Write-Host "  VEREDITO: APTO" -ForegroundColor Green
    Write-Host "  Nenhum impedimento. Pode executar o coletor." -ForegroundColor Green
}
Write-Host ""

$paraListar = @($sincronizadas | Where-Object Origem -eq 'Sincronizada')
if (-not $paraListar.Count) { $paraListar = @($sincronizadas | Select-Object -First 10) }

if ($paraListar.Count) {
    Write-Host "  Bibliotecas sincronizadas:" -ForegroundColor Gray
    $paraListar | ForEach-Object {
        Write-Host ("    {0}" -f $_.Caminho) -ForegroundColor DarkGray
        if ($_.Url) { Write-Host ("      {0}" -f $_.Url) -ForegroundColor DarkGray }
    }
    $extras = $sincronizadas.Count - $paraListar.Count
    if ($extras -gt 0) { Write-Host "    (+ $extras subpastas nao listadas)" -ForegroundColor DarkGray }
    Write-Host ""
}

$log = Join-Path ([Environment]::GetFolderPath('Desktop')) ("DIAG_{0}_{1}.txt" -f $env:COMPUTERNAME, (Get-Date -Format 'yyyyMMdd_HHmm'))
$cab = @(
    "DIAGNOSTICO DE AMBIENTE - $EquipeNome"
    "Maquina: $env:COMPUTERNAME"
    "Usuario: $env:USERNAME"
    "Data...: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
    "Entrega: $ModoEntrega"
    "Bloqueios: $bloqueios | Avisos: $avisos"
    ('-' * 70)
)
$corpo = $resultados | ForEach-Object { "{0,-9} {1,-34} {2}" -f $_.Estado, $_.Item, $_.Detalhe }
$rodape = @(('-' * 70), 'Bibliotecas sincronizadas:') +
          ($paraListar | ForEach-Object { "  $($_.Caminho)  |  $($_.Url)" }) +
          @("  (total de $($sincronizadas.Count) pastas mapeadas, incluindo subpastas)")

[IO.File]::WriteAllLines($log, ($cab + $corpo + $rodape))
Write-Host "  Log salvo em: $log" -ForegroundColor Gray
Write-Host ""

if ($Host.UI.RawUI) {
    Write-Host "  Pressione qualquer tecla para fechar." -ForegroundColor Cyan
    try { $null = $Host.UI.RawUI.ReadKey('NoEcho,IncludeKeyDown') } catch {}
}
