<#
================================================================================
 PUBLICAR - KIT DE INVENTARIO
 Copia o kit deste repositorio para a biblioteca sincronizada do SharePoint ou
 pasta de destino configurada. E o passo explicito de release: o repositorio e
 a copia master, o destino e so a copia publicada.

 Uso:
   PUBLICAR.bat                     mostra o plano e pede confirmacao
   PUBLICAR.bat -Simular            so lista o que faria; nao grava nada
   .\PUBLICAR.ps1 -Destino "<raiz da biblioteca>" -Simular

 Regras:
 - Copia SOMENTE os arquivos da lista explicita abaixo, todos de dentro de
   kit\: raiz do kit para a raiz do destino, kit\PAINEL para PAINEL. Nunca
   LOG nem o marcador, nunca PAINEL_*.html, nunca ferramentas\, docs\,
   exemplos\, node_modules\ ou arquivos da raiz do repositorio.
 - Destino localizado pelo marcador definido no config.json (exatamente um,
   numa pasta LOG); a raiz e a pasta acima da LOG. Ambiguidade ou ausencia
   => falha com lista de candidatos. Nunca adivinha.
 - Recusa publicar se o verificar.ps1 reprovar ou se Inventario.ps1 mudou sem
   incrementar $inv.ColetaVersao.

 Codigo de saida: 0 = publicado (ou simulacao OK), 1 = recusado/cancelado/erro.
================================================================================
#>

[CmdletBinding()]
param(
    [switch] $Simular,
    [string] $Destino  = '',
    [string] $Marcador = ''
)

$ErrorActionPreference = 'Stop'
$ProgressPreference    = 'SilentlyContinue'

function Escrever { param([string]$T, [string]$C = 'Gray') Write-Host $T -ForegroundColor $C }

$raiz = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
$kit  = Join-Path $raiz 'kit'

$arqComum = Join-Path $kit 'Comum.ps1'
if (-not (Test-Path -LiteralPath $arqComum)) {
    Escrever "  ERRO: kit\Comum.ps1 nao encontrado." 'Red'
    exit 1
}
. $arqComum

$cfgInfo = Get-ConfigInventario -BaseDir $kit
$cfg     = $cfgInfo.Config
$Equipe  = if ("$($cfg.empresa.equipe)".Trim()) { "$($cfg.empresa.equipe)".Trim() } else { "$($cfg.empresa.nome)".Trim() }
if (-not $Marcador) { $Marcador = "$($cfg.entrega.marcador)".Trim() }

# ------------------------------------------------------------ lista explicita
$LISTA = @(
    @{ Arq = 'COLETAR_INVENTARIO.bat';           Usuario = $true  }
    @{ Arq = 'Inventario.ps1';                   Usuario = $true  }
    @{ Arq = 'Comum.ps1';                        Usuario = $true  }
    @{ Arq = 'config.json';                      Usuario = $true  }
    @{ Arq = 'DIAGNOSTICAR.bat';                 Usuario = $true  }
    @{ Arq = 'Diagnostico_Ambiente.ps1';         Usuario = $true  }
    @{ Arq = 'PREPARAR_Kit.bat';                 Usuario = $false }
    @{ Arq = 'PREPARAR_Kit.ps1';                 Usuario = $false }
    @{ Arq = 'PAINEL\ATUALIZAR_Painel.bat';      Usuario = $false }
    @{ Arq = 'PAINEL\Atualizar_Painel.ps1';      Usuario = $false }
    @{ Arq = 'PAINEL\Dashboard_Inventario.html'; Usuario = $false }
    @{ Arq = 'PAINEL\CONSOLIDAR_Inventario.bat'; Usuario = $false }
    @{ Arq = 'PAINEL\Consolidar_Inventario.ps1'; Usuario = $false }
    @{ Arq = 'PAINEL\Regras_Pendencia.json';     Usuario = $false }
)

# inclui o logo configurado, se estiver dentro de kit\
$logoRel = "$($cfg.marca.logoArquivo)".Trim()
if ($logoRel -and -not [IO.Path]::IsPathRooted($logoRel)) {
    $logoAbs = [IO.Path]::GetFullPath((Join-Path $kit $logoRel))
    if ($logoAbs.ToUpperInvariant().StartsWith(($kit.TrimEnd('\') + '\').ToUpperInvariant()) -and
        (Test-Path -LiteralPath $logoAbs -PathType Leaf)) {
        $LISTA += @{ Arq = $logoRel.Replace('/', '\'); Usuario = $false }
    }
}

Escrever ""
Escrever "  PUBLICAR KIT - $Equipe" 'Cyan'
if ($Simular) { Escrever "  MODO SIMULACAO: nada sera gravado" 'Yellow' }
Escrever "  ----------------------------------------------------------" 'DarkGray'

$baseMarc = [IO.Path]::GetFileNameWithoutExtension($Marcador)
foreach ($i in $LISTA) {
    $a = $i.Arq
    if ($a -match '(^|\\)LOG(\\|$)' -or $a -like '*PAINEL_*.html' -or
        ($baseMarc -and $a -like "*$baseMarc*") -or
        $a -match '(^|\\)(ferramentas|docs|exemplos|node_modules)(\\|$)' -or
        $a -match '\.\.' -or [IO.Path]::IsPathRooted($a)) {
        Escrever "  ERRO: item proibido na lista de publicacao: $a" 'Red'; exit 1
    }
    $real = [IO.Path]::GetFullPath((Join-Path $kit $a))
    if (-not $real.ToUpperInvariant().StartsWith(($kit.TrimEnd('\') + '\').ToUpperInvariant())) {
        Escrever "  ERRO: item fora de kit\ na lista de publicacao: $a" 'Red'; exit 1
    }
}

# ------------------------------------------------------------- origem
$faltam = @($LISTA | Where-Object { -not (Test-Path -LiteralPath (Join-Path $kit $_.Arq) -PathType Leaf) } | ForEach-Object { $_.Arq })
if ($faltam.Count) {
    Escrever "  ERRO: arquivo(s) da lista ausente(s) no kit:" 'Red'
    $faltam | ForEach-Object { Escrever "    $_" 'DarkGray' }
    exit 1
}

$comMotw = @($LISTA | Where-Object {
    Get-Item -LiteralPath (Join-Path $kit $_.Arq) -Stream 'Zone.Identifier' -ErrorAction SilentlyContinue
} | ForEach-Object { $_.Arq })

# --------------------------------------------------------- portao: verificar
Escrever ""
Escrever "  Rodando verificar.ps1 (portao de qualidade)..." 'Gray'
$verif = Join-Path $raiz 'verificar.ps1'
if (-not (Test-Path -LiteralPath $verif)) { Escrever "  ERRO: verificar.ps1 nao encontrado em $raiz" 'Red'; exit 1 }
$eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
$saidaVerif = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $verif 2>&1 | ForEach-Object { "$_" }
$codVerif = $LASTEXITCODE
$ErrorActionPreference = $eap
$saidaVerif | Where-Object { $_ -match '\[FALHA\]|\[AVISO\]|APROVADO|REPROVADO' } | ForEach-Object {
    $cor = if ($_ -match 'FALHA|REPROVADO') { 'Red' } elseif ($_ -match 'AVISO|RESSALVAS') { 'Yellow' } else { 'Green' }
    Escrever "  $($_.Trim())" $cor
}
$verifOk = ($codVerif -eq 0)

# ------------------------------------------------------------ destino
Escrever ""
if ($Destino) {
    $Destino = $Destino.TrimEnd('\')
    $marcLog = Join-Path (Join-Path $Destino 'LOG') $Marcador
    if (-not (Test-Path -LiteralPath $marcLog)) {
        Escrever "  ERRO: -Destino informado nao tem LOG\$Marcador. Nao e a biblioteca do kit:" 'Red'
        Escrever "    $Destino" 'DarkGray'
        exit 1
    }
    Escrever "  Destino informado e confirmado pelo marcador:" 'Gray'
} else {
    $achados = @()
    foreach ($r in (Get-RaizesOneDrive)) {
        $achados += @(Get-ChildItem -Path $r -Filter $Marcador -Recurse -Depth 5 -File -ErrorAction SilentlyContinue |
                      ForEach-Object { $_.DirectoryName })
    }
    $achados = @($achados | Where-Object { -not (Test-Subcaminho -Filho $_ -Pai $raiz) } | Sort-Object -Unique)

    if ($achados.Count -ne 1) {
        if ($achados.Count -eq 0) { Escrever "  ERRO: nenhum $Marcador encontrado nas pastas do OneDrive." 'Red' }
        else {
            Escrever "  ERRO: $($achados.Count) marcadores encontrados. Deve haver exatamente um:" 'Red'
            $achados | ForEach-Object { Escrever "    $_" 'DarkGray' }
        }
        Escrever "  Nada foi copiado. Informe com -Destino `"<raiz da biblioteca>`" se necessario." 'Yellow'
        exit 1
    }
    if ((Split-Path $achados[0] -Leaf) -ne 'LOG') {
        Escrever "  ERRO: o marcador nao esta numa pasta LOG; estrutura inesperada:" 'Red'
        Escrever "    $($achados[0])" 'DarkGray'
        exit 1
    }
    $Destino = Split-Path $achados[0] -Parent
    Escrever "  Destino localizado pelo marcador:" 'Gray'
}
Escrever "    $Destino" 'White'

$up = { param($p) $p.TrimEnd('\').ToUpperInvariant() + '\' }
if ((& $up $Destino).StartsWith((& $up $raiz)) -or (& $up $raiz).StartsWith((& $up $Destino))) {
    Escrever "  ERRO: destino e repositorio se sobrepoem. Recusado." 'Red'; exit 1
}

# ------------------------------------------------------------ plano
$plano = foreach ($i in $LISTA) {
    $src = Join-Path $kit $i.Arq
    $dst = Join-Path $Destino $i.Arq
    $hs  = (Get-FileHash -LiteralPath $src -Algorithm SHA256).Hash
    $st  = if (-not (Test-Path -LiteralPath $dst)) { 'NOVO' }
           elseif ((Get-FileHash -LiteralPath $dst -Algorithm SHA256).Hash -ne $hs) { 'ALTERADO' }
           else { 'igual' }
    [pscustomobject]@{ Arq = $i.Arq; Estado = $st; Usuario = $i.Usuario; Origem = $src; Alvo = $dst; Hash = $hs }
}
$copiar = @($plano | Where-Object { $_.Estado -ne 'igual' })

Escrever ""
Escrever "  Arquivos da lista ($($plano.Count))" 'White'
foreach ($p in $plano) {
    $cor = switch ($p.Estado) { 'NOVO' { 'Cyan' } 'ALTERADO' { 'Yellow' } default { 'DarkGray' } }
    $marca = if ($p.Usuario) { '  [maquina do usuario]' } else { '' }
    Escrever ("    {0,-9} {1}{2}" -f $p.Estado, $p.Arq, $marca) $cor
}

$conhecidos = @($LISTA | ForEach-Object { $_.Arq.ToUpperInvariant() })
$extras = @()
foreach ($sub in @('', 'PAINEL')) {
    $d = if ($sub) { Join-Path $Destino $sub } else { $Destino }
    if (-not (Test-Path -LiteralPath $d)) { continue }
    $extras += @(Get-ChildItem -LiteralPath $d -File -Force -ErrorAction SilentlyContinue | Where-Object {
        $rel = if ($sub) { "$sub\$($_.Name)" } else { $_.Name }
        ($conhecidos -notcontains $rel.ToUpperInvariant()) -and $_.Name -notlike 'PAINEL_*.html' -and $_.Name -notlike '~$*'
    } | ForEach-Object { if ($sub) { "$sub\$($_.Name)" } else { $_.Name } })
}
if ($extras.Count) {
    Escrever ""
    Escrever "  No destino e fora da lista (nao serao tocados):" 'White'
    $extras | ForEach-Object { Escrever "    $_" 'DarkGray' }
}

# -------------------------------------------- aviso: arquivo do usuario mudou
$versaoParada = ''
$doUsuario = @($copiar | Where-Object Usuario)
if ($doUsuario.Count) {
    Escrever ""
    Escrever "  ==========================================================" 'Yellow'
    Escrever "  ATENCAO: muda arquivo executado nas maquinas dos usuarios" 'Yellow'
    Escrever "  ==========================================================" 'Yellow'
    $doUsuario | ForEach-Object { Escrever "    $($_.Estado.PadRight(9)) $($_.Arq)" 'Yellow' }
    Escrever "  Chega a todos na proxima execucao. Copias de tarefa agendada" 'Gray'
    Escrever "  nao se atualizam sozinhas." 'Gray'

    $col = $doUsuario | Where-Object Arq -eq 'Inventario.ps1'
    if ($col) {
        $re = "\`$inv\.ColetaVersao\s*=\s*'([^']+)'"
        $vNova = [regex]::Match([IO.File]::ReadAllText($col.Origem), $re).Groups[1].Value
        $vAtual = if (Test-Path -LiteralPath $col.Alvo) { [regex]::Match([IO.File]::ReadAllText($col.Alvo), $re).Groups[1].Value } else { '' }
        if ($vAtual -and $vNova -eq $vAtual) {
            $versaoParada = $vNova
            Escrever "  PROBLEMA: o coletor mudou mas ColetaVersao continua '$vNova'." 'Red'
            Escrever "  Sem incrementar, nao da para saber quem roda codigo antigo." 'Red'
        } else {
            Escrever "  Coletor: ColetaVersao $(if ($vAtual) { $vAtual } else { '(novo)' }) -> $vNova" 'Gray'
        }
    }
} elseif ($copiar.Count) {
    Escrever ""
    Escrever "  Publicacao toca APENAS ferramentas do TI:" 'Green'
    Escrever "  nenhum arquivo executado nas maquinas dos usuarios muda; a frota nao e afetada." 'Gray'
}

if ($comMotw.Count) {
    Escrever ""
    Escrever "  Marca de arquivo baixado (MOTW) na copia master:" 'Yellow'
    $comMotw | ForEach-Object { Escrever "    $_" 'DarkGray' }
    Escrever "  Sera removida dos arquivos copiados (Unblock-File)." 'Gray'
}

# ------------------------------------------------------------ veredito
Escrever ""
Escrever "  ----------------------------------------------------------" 'DarkGray'
if (-not $verifOk) {
    Escrever "  RECUSADO: verificar.ps1 reprovou (codigo $codVerif). Nada sera publicado." 'Red'
    Escrever ""
    exit 1
}
if ($versaoParada) {
    Escrever "  RECUSADO: incremente `$inv.ColetaVersao (hoje '$versaoParada') no coletor." 'Red'
    Escrever ""
    exit 1
}
if (-not $copiar.Count) {
    Escrever "  Destino ja esta atualizado: nada a copiar." 'Green'
    Escrever ""
    exit 0
}
if ($Simular) {
    Escrever "  SIMULACAO: copiaria $($copiar.Count) arquivo(s). Nada foi gravado." 'Cyan'
    Escrever "  Para publicar, rode PUBLICAR.bat sem -Simular." 'Gray'
    Escrever ""
    exit 0
}

# ------------------------------------------------------------ publicacao
Escrever "  Serao copiados $($copiar.Count) arquivo(s) para a biblioteca." 'White'
$resp = ''
try { $resp = Read-Host "  Digite PUBLICAR para confirmar" } catch { $resp = '' }
if ($resp -cne 'PUBLICAR') { Escrever "  Cancelado. Nada foi copiado." 'Yellow'; Escrever ""; exit 1 }

$falhas = 0
foreach ($p in $copiar) {
    try {
        $pd = Split-Path $p.Alvo -Parent
        if (-not (Test-Path -LiteralPath $pd)) { New-Item -ItemType Directory -Path $pd -Force | Out-Null }
        Copy-Item -LiteralPath $p.Origem -Destination $p.Alvo -Force
        Unblock-File -LiteralPath $p.Alvo
        if ((Get-FileHash -LiteralPath $p.Alvo -Algorithm SHA256).Hash -ne $p.Hash) { throw 'hash da copia nao confere' }
        Escrever "    copiado   $($p.Arq)" 'Green'
    } catch {
        $falhas++; Escrever "    FALHOU    $($p.Arq): $($_.Exception.Message)" 'Red'
    }
}

Escrever ""
if ($falhas) { Escrever "  PUBLICACAO INCOMPLETA: $falhas falha(s). Conferir o destino." 'Red'; Escrever ""; exit 1 }
Escrever "  Publicado. Aguarde a sincronizacao antes de avisar os usuarios." 'Green'
Escrever "  Depois, rode PREPARAR_Kit.bat no destino (Mark of the Web)." 'Gray'
Escrever ""
exit 0
