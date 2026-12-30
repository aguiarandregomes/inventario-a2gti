<#
================================================================================
 CONSOLIDADOR DE INVENTARIO DE EQUIPAMENTOS
 Le todos os arquivos INV_*.json de LOG (+ PAINEL\BKP) e gera uma planilha
 unica com o parque completo, abas de software, alertas e reconciliacao Entra.

 Uso:
   .\Consolidar_Inventario.ps1 -Pasta "C:\Inventario\LOG"
   .\Consolidar_Inventario.ps1 -Pasta "." -Saida "C:\Temp\Parque.xlsx"

 Requisito para .xlsx (opcional): Install-Module ImportExcel -Scope CurrentUser
 Sem o modulo, gera CSVs equivalentes.

 Regras de pendencia: Regras_Pendencia.json, OBRIGATORIO na mesma pasta deste
 script. E a mesma fonte que o painel usa.

 -SomentePendencias <arquivo.json>: grava so a lista de pendencias, sem
 planilha. Usado por ferramentas\testar_regras.ps1.

 Versao 2.0
================================================================================
#>

[CmdletBinding()]
param(
    [string] $Config            = '',
    [string] $Pasta             = '',
    [string] $Saida             = '',
    [string] $CsvEntra          = '',
    [string] $Marcador          = '',
    [string] $SomentePendencias = ''
)

$ErrorActionPreference = 'Stop'

$raizScript = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }

$arqComum = Join-Path $raizScript 'Comum.ps1'
if (-not (Test-Path -LiteralPath $arqComum)) {
    $arqComum = Join-Path (Split-Path $raizScript -Parent) 'Comum.ps1'
}
if (-not (Test-Path -LiteralPath $arqComum)) {
    throw "Comum.ps1 nao encontrado em $raizScript nem na pasta pai."
}
. $arqComum

$cfgInfo     = Get-ConfigInventario -BaseDir $raizScript -CaminhoConfig $Config
$cfg         = $cfgInfo.Config
$SlugEmpresa = ConvertTo-SlugArquivo -Texto "$($cfg.empresa.slug)" -Padrao 'Inventario'
$ModoEntrega = "$($cfg.entrega.modo)".Trim().ToLowerInvariant()
$CaminhoFixo = "$($cfg.entrega.caminho)".Trim()
$Biblioteca  = "$($cfg.entrega.biblioteca)".Trim()
$AvObrigTermos = @(Get-TermosAntivirusObrigatorio -Valor $(if ($cfg.seguranca) { $cfg.seguranca.antivirusObrigatorio } else { '' }))
$AvObrigRotulo = $AvObrigTermos -join ' / '
$CorHeader   = "$($cfg.marca.cores.primaria)".Trim()
if (-not $CorHeader) { $CorHeader = '#1F2937' }
if (-not $Marcador)  { $Marcador  = "$($cfg.entrega.marcador)".Trim() }

# ------------------------------------------------------ regras de pendencia
$arqRegras = Join-Path $raizScript 'Regras_Pendencia.json'
if (-not (Test-Path -LiteralPath $arqRegras)) {
    throw "Regras_Pendencia.json nao encontrado em $raizScript. Ele e obrigatorio e acompanha este script."
}
$Regras = Read-JsonUtf8 -Caminho $arqRegras
foreach ($r in @($Regras.regras)) {
    if (@($Regras.operadores) -notcontains $r.op) { throw "Regra '$($r.id)': operador desconhecido '$($r.op)'" }
    if (-not $Regras.campos.PSObject.Properties[$r.campo]) { throw "Regra '$($r.id)': campo desconhecido '$($r.campo)'" }
}

# campos derivados: unico codigo duplicado com o painel (camposRegra())
function Get-CamposRegra {
    param($I)
    $volC = @($I.Hardware.Volumes) | Where-Object { $_ -and "$($_.Letra)".Trim() -ieq 'C:' } | Select-Object -First 1
    $d1   = @($I.Hardware.Discos)  | Select-Object -First 1
    $blC  = if ($I.Seguranca.BitLocker -is [string]) { $null }
            else { (@($I.Seguranca.BitLocker) | Where-Object { $_ -and "$($_.Volume)".Trim() -ieq 'C:' } | Select-Object -First 1).Protecao }
    $usr  = "$($I.Identidade.UsuarioProvavel)".Trim()
    @{
        antivirusOk     = (Test-AntivirusOk -Item $I -Obrigatorio $AvObrigTermos)
        bitlockerC      = $blC
        discoSaude      = $d1.Saude
        diasPatch       = $I.Atualizacoes.DiasSemPatch
        livrePctC       = $volC.LivrePct
        bateriaPct      = if ($I.Hardware.Bateria.Presente -eq $true) { $I.Hardware.Bateria.SaudePct } else { $null }
        ramGB           = $I.Hardware.MemoriaTotalGB
        ativacao        = $I.SistemaOperacional.Ativacao
        usuario         = if ($usr) { $usr } else { 'NAO IDENTIFICADO' }
        oneDrivePessoal = $I.Identidade.OneDrivePessoal
        uptimeDias      = $I.Usuario.UptimeDias
        tpm             = if ($I.Seguranca.TPMPresente -is [bool]) { $I.Seguranca.TPMPresente } else { $null }
    }
}

function Test-Regra {
    param($R, $V)
    if (Test-ValorND $V) { return $false }
    switch ($R.op) {
        'maior'     { $n = ConvertTo-NumeroSeguro $V; return ($null -ne $n -and $n -gt [double]$R.valor) }
        'menor'     { $n = ConvertTo-NumeroSeguro $V; return ($null -ne $n -and $n -lt [double]$R.valor) }
        'igual'     {
            if ($R.valor -is [bool]) { return ($V -is [bool] -and $V -eq $R.valor) }
            return ("$V".Trim() -ieq "$($R.valor)".Trim())
        }
        'diferente' { return ("$V".Trim() -ine "$($R.valor)".Trim()) }
        'em'        { return (@($R.valor | ForEach-Object { "$_".Trim().ToUpperInvariant() }) -contains "$V".Trim().ToUpperInvariant()) }
        'contem'    { return ("$V".IndexOf("$($R.valor)", [StringComparison]::OrdinalIgnoreCase) -ge 0) }
    }
    throw "operador nao tratado: $($R.op)"
}

if (-not $Pasta) {
    $resDestino = Resolve-PastaEntrega -Modo $ModoEntrega -CaminhoFixo $CaminhoFixo `
                                       -Biblioteca $Biblioteca -Marcador $Marcador
    if ($resDestino.Caminho) {
        $Pasta = $resDestino.Caminho
        Write-Host "  Origem localizada ($($resDestino.Origem)):" -ForegroundColor Gray
        Write-Host "    $Pasta" -ForegroundColor DarkGray
    } else {
        foreach ($c in $resDestino.Candidatos) {
            Write-Host "    [$($c.Origem)] $($c.Caminho)" -ForegroundColor DarkGray
        }
        throw "$($resDestino.MotivoFalha) Informe com -Pasta `"C:\caminho\LOG`""
    }
}

if (-not (Test-Path -LiteralPath $Pasta)) { throw "Pasta nao encontrada: $Pasta" }
$Pasta = (Resolve-Path -LiteralPath $Pasta).Path

if (-not $Saida -and -not $SomentePendencias) {
    # Nunca gravar na pasta de origem (LOG): padrao e a pasta PAINEL irma.
    $destino = Join-Path (Split-Path $Pasta -Parent) 'PAINEL'
    if (-not (Test-Path -LiteralPath $destino -PathType Container)) {
        throw "Pasta PAINEL nao encontrada ao lado da origem ($destino). Informe o destino com -Saida `"C:\caminho\Parque.xlsx`""
    }
    $Saida = Join-Path $destino ("Parque_{0}_{1}.xlsx" -f $SlugEmpresa, (Get-Date -Format 'yyyyMMdd'))

    Write-Host ""
    Write-Host "  ATENCAO - permissoes" -ForegroundColor Yellow
    Write-Host "  A planilha reune os dados de TODA a frota: nome, e-mail," -ForegroundColor Gray
    Write-Host "  equipamento e software de cada pessoa (dado pessoal, LGPD)." -ForegroundColor Gray
    Write-Host "  Confirme que a pasta PAINEL tem acesso restrito ao TI." -ForegroundColor Gray
}

$pastaBkp = Join-Path (Join-Path (Split-Path $Pasta -Parent) 'PAINEL') 'BKP'
$fontes = @($Pasta)
if (Test-Path -LiteralPath $pastaBkp -PathType Container) { $fontes += $pastaBkp }

$achados = @(foreach ($f in $fontes) { Get-ChildItem -LiteralPath $f -Filter 'INV_*.json' -Recurse -File })
$arquivos = @($achados | Sort-Object Name -Unique)
if (-not $arquivos.Count) { throw "Nenhum arquivo INV_*.json encontrado em: $($fontes -join ' ; ')" }

Write-Host ""
foreach ($f in $fontes) {
    $n = @($achados | Where-Object { Test-Subcaminho -Filho $_.FullName -Pai $f }).Count
    Write-Host ("  {0,4} arquivo(s) em {1}" -f $n, $f) -ForegroundColor Gray
}
if ($achados.Count -gt $arquivos.Count) {
    Write-Host "  $($achados.Count - $arquivos.Count) arquivo(s) presente(s) nas duas pastas, lido(s) uma vez." -ForegroundColor Yellow
}
Write-Host "  Lendo $($arquivos.Count) arquivo(s) de inventario..." -ForegroundColor Cyan

$parque    = New-Object Collections.Generic.List[object]
$softwares = New-Object Collections.Generic.List[object]
$alertas   = New-Object Collections.Generic.List[object]

function Alerta {
    param($Host_, $Serie, $Usuario, $Sev, $Tipo, $Detalhe, $Regra)
    $alertas.Add([pscustomobject][ordered]@{
        Hostname   = $Host_
        Serie      = $Serie
        Usuario    = $Usuario
        Severidade = $Sev
        Tipo       = $Tipo
        Detalhe    = $Detalhe
        Regra      = $Regra
    })
}

# --------------------------------------------------- deduplicacao de recoletas
$lidos = New-Object Collections.Generic.List[object]

foreach ($a in $arquivos) {
    try { $j = Read-JsonUtf8 -Caminho $a.FullName }
    catch { Write-Warning "Falha ao ler $($a.Name): $($_.Exception.Message)"; continue }
    if (-not $j.Equipamento) { Write-Warning "Estrutura inesperada em $($a.Name), ignorado."; continue }

    $chave = if ($j.Equipamento.NumeroSerie) { "$($j.Equipamento.NumeroSerie)" }
             else { "$($j.Equipamento.Hostname)" }

    $lidos.Add([pscustomobject]@{
        Arquivo = $a.Name
        Json    = $j
        Chave   = $chave.Trim().ToUpper()
        Coleta  = "$($j.ColetaData)"
    })
}

if (-not $lidos.Count) { throw "Nenhum arquivo pode ser lido em $Pasta" }

$selecionados = @($lidos | Group-Object Chave | ForEach-Object {
    $_.Group | Sort-Object Coleta -Descending | Select-Object -First 1
})

$descartados = $lidos.Count - $selecionados.Count
if ($descartados -gt 0) {
    Write-Host "  $descartados recoleta(s) anterior(es) ignorada(s)." -ForegroundColor Yellow
    Write-Host "  Mantida a leitura mais recente de cada equipamento." -ForegroundColor Gray
}

$colAvNome = if ($AvObrigRotulo) { "AV ($AvObrigRotulo)" } else { 'Antivirus OK' }

foreach ($sel in $selecionados) {
    $i = $sel.Json

    $hn     = $i.Equipamento.Hostname
    $serie  = $i.Equipamento.NumeroSerie
    $usr    = $i.Usuario.UsuarioLogado
    $pessoa = if ($i.Identidade.UsuarioProvavel) { $i.Identidade.UsuarioProvavel } else { $usr }

    $volC    = @($i.Hardware.Volumes) | Where-Object { $_ -and "$($_.Letra)".Trim() -ieq 'C:' } | Select-Object -First 1
    $disco1  = @($i.Hardware.Discos)  | Select-Object -First 1
    $avInst  = Format-AntivirusLista -AntivirusLista $i.Seguranca.Antivirus
    $avAtivo = (@($i.Seguranca.Antivirus) | Where-Object { $_ -and $_.Ativo } | ForEach-Object { $_.Produto }) -join '; '
    $avOk    = Test-AntivirusOk -Item $i -Obrigatorio $AvObrigTermos
    $avOkTxt = if ($null -eq $avOk) { 'N/D' } elseif ($avOk) { 'Sim' } else { 'NAO' }

    $blStatus = 'N/D'
    if ($i.Seguranca.BitLocker -is [string]) { $blStatus = $i.Seguranca.BitLocker }
    else {
        $blC = @($i.Seguranca.BitLocker) | Where-Object { $_ -and "$($_.Volume)".Trim() -ieq 'C:' } | Select-Object -First 1
        if ($blC) { $blStatus = $blC.Protecao }
    }

    $linha = [ordered]@{
        'Hostname'          = $hn
        'Numero de Serie'   = $serie
        'Fabricante'        = $i.Equipamento.Fabricante
        'Modelo'            = $i.Equipamento.Modelo
        'Tipo'              = $i.Equipamento.TipoChassi
        'Patrimonio BIOS'   = $i.Equipamento.PatrimonioBIOS
        'USUARIO PROVAVEL'  = $i.Identidade.UsuarioProvavel
        'Nome'              = $i.Identidade.NomeProvavel
        'Origem Identidade' = $i.Identidade.OrigemIdentidade
        'Login Windows'     = $usr
        'OneDrive Pessoal'  = $i.Identidade.OneDrivePessoal
        'SO'                = $i.SistemaOperacional.Nome
        'Versao SO'         = $i.SistemaOperacional.Versao
        'Build'             = $i.SistemaOperacional.Build
        'Ativacao Windows'  = $i.SistemaOperacional.Ativacao
        'CPU'               = $i.Hardware.CPU
        'RAM (GB)'          = $i.Hardware.MemoriaTotalGB
        'Slots Usados'      = "$($i.Hardware.MemoriaSlotsUsados)/$($i.Hardware.MemoriaSlots)"
        'Disco Modelo'      = $disco1.Modelo
        'Disco (GB)'        = $disco1.TamanhoGB
        'Disco Tipo'        = $disco1.Tipo
        'Disco Saude'       = $disco1.Saude
        'C: Livre (GB)'     = $volC.LivreGB
        'C: Livre (%)'      = $volC.LivrePct
        'Bateria Saude (%)' = if ($i.Hardware.Bateria.Presente) { $i.Hardware.Bateria.SaudePct } else { '' }
        'Antivirus Instalados' = $avInst
        'Antivirus Ativo'      = $avAtivo
        "$colAvNome"           = $avOkTxt
        'Agentes Endpoint'  = (@($i.Seguranca.AgentesEndpoint) -join '; ')
        'BitLocker C:'      = $blStatus
        'TPM'               = $i.Seguranca.TPMPresente
        'Secure Boot'       = $i.Seguranca.SecureBoot
        'Device ID (Entra)' = $i.Rede.IngressoEntra.DeviceId
        'Tipo de Ingresso'  = $i.Rede.IngressoEntra.TipoIngresso
        'Entra ID Joined'   = $i.Rede.IngressoEntra.AzureADJoined
        'Workplace Joined'  = $i.Rede.IngressoEntra.WorkplaceJoined
        'Dominio'           = $i.Rede.Dominio
        'Ultimo Patch'      = $i.Atualizacoes.UltimoPatchData
        'Dias sem Patch'    = $i.Atualizacoes.DiasSemPatch
        'Reboot Pendente'   = $i.Atualizacoes.RebootPendente
        'Uptime (dias)'     = $i.Usuario.UptimeDias
        'Qtd Programas'     = $i.Software.Total
        'Arquivo'           = $sel.Arquivo
        'Data da Coleta'    = $i.ColetaData
        'Versao Coletor'    = $i.ColetaVersao
        'Versao Regras'     = $Regras.versao
        'Coleta como Admin' = $i.ColetaAdmin
    }
    $parque.Add([pscustomobject]$linha)

    foreach ($s in @($i.Software.Lista)) {
        if (-not $s -or -not $s.Nome) { continue }
        $softwares.Add([pscustomobject][ordered]@{
            'Hostname'     = $hn
            'Usuario'      = $pessoa
            'Programa'     = $s.Nome
            'Versao'       = $s.Versao
            'Fabricante'   = $s.Fabricante
            'Instalado em' = $s.DataInstalacao
        })
    }

    # ---- regras de pendencia: Regras_Pendencia.json
    $campos = Get-CamposRegra $i
    foreach ($r in @($Regras.regras)) {
        $v = $campos[$r.campo]
        if (Test-Regra $r $v) {
            $msg = if ($r.id -eq 'sem-antivirus' -and $AvObrigRotulo) {
                "Antivírus/EDR obrigatório não encontrado: $AvObrigRotulo"
            } else {
                $r.msg.Replace('{valor}', "$v")
            }
            Alerta $hn $serie $pessoa $r.sev $r.tipo $msg $r.id
        }
    }
}

if ($SomentePendencias) {
    $pd = Split-Path $SomentePendencias -Parent
    if ($pd -and -not (Test-Path -LiteralPath $pd)) { New-Item -ItemType Directory -Path $pd -Force | Out-Null }
    $saidaTeste = [ordered]@{
        regrasVersao         = $Regras.versao
        antivirusObrigatorio = $AvObrigRotulo
        equipamentos         = $parque.Count
        recoletasDescartadas = $descartados
        pendencias           = @($alertas | ForEach-Object {
            [ordered]@{ serie = $_.Serie; host = $_.Hostname; id = $_.Regra; sev = $_.Severidade; tipo = $_.Tipo; msg = $_.Detalhe }
        })
    }
    [IO.File]::WriteAllText($SomentePendencias, (ConvertTo-Json $saidaTeste -Depth 5), [Text.UTF8Encoding]::new($false))
    Write-Host "  Pendencias gravadas em: $SomentePendencias" -ForegroundColor Green
    exit 0
}

$resumoSw = $softwares | Group-Object Programa |
    Sort-Object Count -Descending |
    ForEach-Object {
        [pscustomobject][ordered]@{
            'Programa'    = $_.Name
            'Instalacoes' = $_.Count
            'Versoes'     = (($_.Group.Versao | Where-Object { $_ } | Sort-Object -Unique) -join ', ')
            'Maquinas'    = (($_.Group.Hostname | Sort-Object -Unique) -join ', ')
        }
    }

Write-Host "  Equipamentos: $($parque.Count) | Programas: $($softwares.Count) | Pendencias: $($alertas.Count)" -ForegroundColor Gray

# --------------------------------------------- reconciliacao com Entra ID
$reconciliacao = $null
if ($CsvEntra) {
    if (-not (Test-Path -LiteralPath $CsvEntra)) { throw "CSV do Entra nao encontrado: $CsvEntra" }

    $entraRaw = Import-Csv -LiteralPath $CsvEntra
    $props = $entraRaw[0].PSObject.Properties.Name
    function Achar-Col {
        param([string[]] $Nomes)
        ($Nomes | Where-Object { $props -contains $_ } | Select-Object -First 1)
    }

    $colNome = Achar-Col @('displayName','Name','Nome','deviceName')
    if (-not $colNome) {
        throw "Nao foi possivel identificar a coluna de nome no CSV do Entra. Colunas: $($props -join ', ')"
    }

    $colDono   = Achar-Col @('owner','registeredOwners','Owner','userDisplayName','Proprietario')
    $colTipo   = Achar-Col @('joinType','trustType','profileType','deviceTrustType')
    $colAcesso = Achar-Col @('approximateLastSignInDateTime','activityDateTime','lastSignIn')
    $colSO     = Achar-Col @('operatingSystem','os')
    $colDevId  = Achar-Col @('deviceId','DeviceId','deviceID')

    $entraPorId = @{}
    if ($colDevId) {
        foreach ($r in $entraRaw) {
            $id = "$($r.$colDevId)".Trim().ToUpper()
            if ($id) { $entraPorId[$id] = $true }
        }
    }

    $mapaEntra = @{}
    foreach ($grupo in ($entraRaw | Group-Object { "$($_.$colNome)".Trim().ToUpper() })) {
        if (-not $grupo.Name) { continue }
        $donos = if ($colDono) {
            @($grupo.Group.$colDono | Where-Object { $_ } | Sort-Object -Unique)
        } else { @() }
        $mapaEntra[$grupo.Name] = [pscustomobject]@{
            Registros = $grupo.Count
            Donos     = ($donos -join '; ')
            Tipo      = if ($colTipo)   { ($grupo.Group.$colTipo   | Select-Object -First 1) } else { '' }
            Acesso    = if ($colAcesso) { ($grupo.Group.$colAcesso | Sort-Object -Descending | Select-Object -First 1) } else { '' }
            SO        = if ($colSO)     { ($grupo.Group.$colSO     | Select-Object -First 1) } else { '' }
            DevIds    = if ($colDevId)  { (@($grupo.Group.$colDevId | Where-Object { $_ }) -join '; ') } else { '' }
        }
    }

    $mapaScript = @{}
    foreach ($p in $parque) { $mapaScript["$($p.Hostname)".Trim().ToUpper()] = $p }

    $todos = @($mapaEntra.Keys) + @($mapaScript.Keys) | Sort-Object -Unique
    $reconciliacao = New-Object Collections.Generic.List[object]

    foreach ($h in $todos) {
        $noEntra  = $mapaEntra.ContainsKey($h)
        $noScript = $mapaScript.ContainsKey($h)
        $e = if ($noEntra)  { $mapaEntra[$h] }  else { $null }
        $s = if ($noScript) { $mapaScript[$h] } else { $null }

        $situacao = if ($noEntra -and $noScript) { 'OK - nos dois' }
                    elseif ($noEntra)            { 'Só no Entra - inventário não coletado' }
                    else                         { 'Só no script - fora do Entra ID' }

        $acao = switch ($situacao) {
            'OK - nos dois' { '' }
            'Só no Entra - inventário não coletado' { 'Executar o coletor neste equipamento' }
            default { 'INVESTIGAR - equipamento fora do Entra ID' }
        }

        $idConfere = '-'
        if ($noScript -and $colDevId) {
            $idLocal = "$($s.'Device ID (Entra)')".Trim().ToUpper()
            if ($idLocal) { $idConfere = if ($entraPorId.ContainsKey($idLocal)) { 'Sim' } else { 'NAO' } }
        }

        $confere = '-'
        if ($noEntra -and $noScript -and $e.Donos -and $s.'USUARIO PROVAVEL') {
            $usr = "$($s.'USUARIO PROVAVEL')"
            $local = ($usr -split '@')[0]
            $confere = if ($e.Donos -match [regex]::Escape($usr) -or
                           ($local -and $e.Donos -match [regex]::Escape($local))) { 'Sim' } else { 'NAO CONFERE' }
        }

        $rec = [ordered]@{
            'Hostname'           = $h
            'No Entra'           = if ($noEntra)  { 'Sim' } else { 'Nao' }
            'No Script'          = if ($noScript) { 'Sim' } else { 'Nao' }
            'Situacao'           = $situacao
            'Acao'               = $acao
            'Proprietario Entra' = if ($e) { $e.Donos } else { '' }
            'Usuario (script)'   = if ($s) { $s.'USUARIO PROVAVEL' } else { '' }
            'Identidade Confere' = $confere
            'Device ID no Entra' = $idConfere
            'Registros no Entra' = if ($e) { $e.Registros } else { '' }
            'Tipo (Entra)'       = if ($e) { $e.Tipo } else { '' }
            'Ultimo Acesso'      = if ($e) { $e.Acesso } else { '' }
            'Serie'              = if ($s) { $s.'Numero de Serie' } else { '' }
            'SO'                 = if ($s) { $s.'SO' } elseif ($e) { $e.SO } else { '' }
            'Antivirus Instalados' = if ($s) { $s.'Antivirus Instalados' } else { '' }
            "$colAvNome"           = if ($s) { $s.$colAvNome } else { '' }
        }
        $reconciliacao.Add([pscustomobject]$rec)
    }

    $soEntra  = @($reconciliacao | Where-Object { $_.'No Script' -eq 'Nao' }).Count
    $soScript = @($reconciliacao | Where-Object { $_.'No Entra'  -eq 'Nao' }).Count
    $divergentes = @($reconciliacao | Where-Object { $_.'Identidade Confere' -eq 'NAO CONFERE' }).Count
    Write-Host "  Reconciliacao: $soEntra sem inventario | $soScript fora do Entra | $divergentes identidades divergentes" -ForegroundColor Yellow
    if (-not $colDono) { Write-Host "  (coluna de proprietario nao encontrada no CSV do Entra)" -ForegroundColor DarkGray }
}

# ------------------------------------------------------------------- export
$temImportExcel = [bool](Get-Module -ListAvailable -Name ImportExcel)

if ($temImportExcel) {
    Import-Module ImportExcel
    if (Test-Path -LiteralPath $Saida) { Remove-Item -LiteralPath $Saida -Force }

    $estilo = @{ AutoSize = $true; FreezeTopRow = $true; AutoFilter = $true; BoldTopRow = $true }

    $parque | Export-Excel -Path $Saida -WorksheetName 'Parque' @estilo
    if ($reconciliacao) {
        $reconciliacao | Sort-Object Situacao, Hostname |
            Export-Excel -Path $Saida -WorksheetName 'Reconciliacao Entra' @estilo
    }
    $alertas | Sort-Object @{e={switch($_.Severidade){'ALTA'{1}'MEDIA'{2}default{3}}}}, Hostname |
        Export-Excel -Path $Saida -WorksheetName 'Alertas' @estilo
    $resumoSw  | Export-Excel -Path $Saida -WorksheetName 'Software Resumo'  @estilo
    $softwares | Export-Excel -Path $Saida -WorksheetName 'Software Detalhe' @estilo

    # estilo visual vindo do config.json
    $pkg = Open-ExcelPackage -Path $Saida
    foreach ($ws in $pkg.Workbook.Worksheets) {
        $ws.Cells.Style.Font.Name = 'Arial'
        $ws.Cells.Style.Font.Size = 10
        $ult = $ws.Dimension.End.Column
        $hdr = $ws.Cells[1, 1, 1, $ult]
        $hdr.Style.Fill.PatternType = 'Solid'
        $hdr.Style.Fill.BackgroundColor.SetColor([Drawing.ColorTranslator]::FromHtml($CorHeader))
        $hdr.Style.Font.Color.SetColor([Drawing.Color]::White)
        $hdr.Style.Font.Bold = $true
        $ws.Row(1).Height = 22
    }

    # destaque de alertas de severidade ALTA procurando a coluna pelo nome
    $wsA = $pkg.Workbook.Worksheets['Alertas']
    if ($wsA -and $wsA.Dimension) {
        $colSev = 0
        for ($c = 1; $c -le $wsA.Dimension.End.Column; $c++) {
            if ($wsA.Cells[1, $c].Text -eq 'Severidade') { $colSev = $c; break }
        }
        if ($colSev -gt 0) {
            for ($r = 2; $r -le $wsA.Dimension.End.Row; $r++) {
                if ($wsA.Cells[$r, $colSev].Text -eq 'ALTA') {
                    $rng = $wsA.Cells[$r, 1, $r, $wsA.Dimension.End.Column]
                    $rng.Style.Fill.PatternType = 'Solid'
                    $rng.Style.Fill.BackgroundColor.SetColor([Drawing.ColorTranslator]::FromHtml('#FFF2CC'))
                }
            }
        }
    }
    Close-ExcelPackage $pkg
    Write-Host "`n  Planilha gerada: $Saida" -ForegroundColor Green
} else {
    $dir = Split-Path $Saida -Parent
    $pre = [IO.Path]::GetFileNameWithoutExtension($Saida)
    $parque | Export-Csv (Join-Path $dir "${pre}_Parque.csv") -NoTypeInformation -Encoding UTF8
    if ($reconciliacao) {
        $reconciliacao | Export-Csv (Join-Path $dir "${pre}_Reconciliacao_Entra.csv") -NoTypeInformation -Encoding UTF8
    }
    $alertas   | Export-Csv (Join-Path $dir "${pre}_Alertas.csv")          -NoTypeInformation -Encoding UTF8
    $resumoSw  | Export-Csv (Join-Path $dir "${pre}_Software_Resumo.csv")  -NoTypeInformation -Encoding UTF8
    $softwares | Export-Csv (Join-Path $dir "${pre}_Software_Detalhe.csv") -NoTypeInformation -Encoding UTF8
    Write-Host "`n  Modulo ImportExcel nao encontrado - gerados CSVs em: $dir" -ForegroundColor Yellow
    Write-Host "  Para gerar .xlsx formatado: Install-Module ImportExcel -Scope CurrentUser" -ForegroundColor Yellow
}

Write-Host ""
