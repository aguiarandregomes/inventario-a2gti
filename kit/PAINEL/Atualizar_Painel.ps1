<#
================================================================================
 ATUALIZAR PAINEL - INVENTARIO DE EQUIPAMENTOS
 Le todos os INV_*.json da pasta LOG (+ PAINEL\BKP), injeta dados, regras e
 configuracao de marca dentro de uma copia de Dashboard_Inventario.html e abre
 no navegador ja populado.

 Parametros opcionais:
   -Config "C:\caminho\config.json"  Arquivo de configuracao do cliente
   -Pasta "C:\caminho\LOG"           Origem dos arquivos (default: descoberta)
   -Saida "C:\caminho\p.html"        Onde gravar o painel gerado
   -NaoAbrir                         Gera sem abrir o navegador
   -SaidaNaBiblioteca                Grava em <pai da LOG>\PAINEL

 Codigo de saida 1 em qualquer falha (nao sobrescreve o painel anterior).

 Versao 2.0
================================================================================
#>

[CmdletBinding()]
param(
    [string] $Config     = '',
    [string] $Pasta      = '',
    [string] $Saida      = '',
    [string] $Biblioteca = '',
    [string] $Marcador   = '',
    [switch] $NaoAbrir,
    [switch] $SaidaNaBiblioteca
)

$ErrorActionPreference = 'Stop'
$ProgressPreference    = 'SilentlyContinue'

function Escrever { param([string]$T, [string]$C = 'Gray') Write-Host $T -ForegroundColor $C }

$raiz = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }

# Carrega Comum.ps1 da propria pasta ou da pasta pai (kit\)
$arqComum = Join-Path $raiz 'Comum.ps1'
if (-not (Test-Path -LiteralPath $arqComum)) {
    $arqComum = Join-Path (Split-Path $raiz -Parent) 'Comum.ps1'
}
if (-not (Test-Path -LiteralPath $arqComum)) {
    Escrever "  ERRO: Comum.ps1 nao encontrado em $raiz nem na pasta pai." 'Red'
    exit 1
}
. $arqComum

$cfg       = $null
$cfgPasta  = ''
$pastaLoc  = 'InventarioTI'

function Sair-SemPainel {
    $atual = ''
    if ($Saida) { $atual = $Saida }
    elseif ($SaidaNaBiblioteca) {
        if ($Pasta) { $atual = Join-Path (Join-Path (Split-Path $Pasta -Parent) 'PAINEL') 'PAINEL_Inventario.html' }
    }
    else { $atual = Join-Path (Get-PastaPainelLocal -PastaLocal $pastaLoc) 'PAINEL_Inventario.html' }

    Escrever ""
    Escrever "  O PAINEL NAO FOI ATUALIZADO." 'Red'
    if ($atual -and (Test-Path -LiteralPath $atual)) {
        $quando = (Get-Item -LiteralPath $atual).LastWriteTime.ToString('dd/MM/yyyy HH:mm')
        Escrever "  O painel existente continua com os dados de $($quando):" 'Yellow'
        Escrever "    $atual" 'DarkGray'
    }
    exit 1
}

try {
    $cfgInfo  = Get-ConfigInventario -BaseDir $raiz -CaminhoConfig $Config
    $cfg      = $cfgInfo.Config
    $cfgPasta = $cfgInfo.Pasta
    $pastaLoc = "$($cfg.produto.pastaLocal)".Trim()
} catch {
    Escrever "  ERRO: $($_.Exception.Message)" 'Red'
    Sair-SemPainel
}

$EmpresaNome = "$($cfg.empresa.nome)".Trim()
$EquipeNome  = if ("$($cfg.empresa.equipe)".Trim()) { "$($cfg.empresa.equipe)".Trim() } else { "TI $EmpresaNome" }
$ModoEntrega = "$($cfg.entrega.modo)".Trim().ToLowerInvariant()
$CaminhoFixo = "$($cfg.entrega.caminho)".Trim()
if (-not $Biblioteca) { $Biblioteca = "$($cfg.entrega.biblioteca)".Trim() }
if (-not $Marcador)   { $Marcador   = "$($cfg.entrega.marcador)".Trim() }

Escrever ""
Escrever "  ATUALIZAR PAINEL - $EquipeNome" 'Cyan'
Escrever "  ----------------------------------------------------------" 'DarkGray'

# ------------------------------------------------------------------- template
$template = Join-Path $raiz 'Dashboard_Inventario.html'
if (-not (Test-Path -LiteralPath $template)) {
    Escrever "  ERRO: Dashboard_Inventario.html nao encontrado em $raiz" 'Red'
    Escrever "  Ele e o modelo e precisa estar na mesma pasta deste script." 'Yellow'
    Sair-SemPainel
}

# ------------------------------------------------------ regras de pendencia
$arqRegras = Join-Path $raiz 'Regras_Pendencia.json'
if (-not (Test-Path -LiteralPath $arqRegras)) {
    Escrever "  ERRO: Regras_Pendencia.json nao encontrado em $raiz" 'Red'
    Escrever "  Ele e obrigatorio e precisa estar na mesma pasta deste script." 'Yellow'
    Sair-SemPainel
}
try {
    $regrasBruto = [IO.File]::ReadAllText($arqRegras, [Text.UTF8Encoding]::new($false)).TrimStart([char]0xFEFF).Trim()
    $regrasObj = $regrasBruto | ConvertFrom-Json
    if (-not @($regrasObj.regras).Count) { throw 'lista de regras vazia' }
} catch {
    Escrever "  ERRO: Regras_Pendencia.json invalido: $($_.Exception.Message)" 'Red'
    Sair-SemPainel
}

# --------------------------------------------------------- origem dos arquivos
if (-not $Pasta) {
    $resDestino = Resolve-PastaEntrega -Modo $ModoEntrega -CaminhoFixo $CaminhoFixo `
                                       -Biblioteca $Biblioteca -Marcador $Marcador
    if ($resDestino.Caminho) {
        $Pasta = $resDestino.Caminho
        Escrever "  Origem localizada ($($resDestino.Origem)):" 'Gray'
        Escrever "    $Pasta" 'DarkGray'
    } else {
        Escrever "  ERRO: $($resDestino.MotivoFalha)" 'Red'
        foreach ($c in $resDestino.Candidatos) {
            Escrever "    [$($c.Origem)] $($c.Caminho)" 'DarkGray'
        }
        Escrever "  Informe manualmente: -Pasta `"C:\caminho\LOG`"" 'Yellow'
        Sair-SemPainel
    }
}

if (-not (Test-Path -LiteralPath $Pasta)) {
    Escrever "  ERRO: pasta inexistente: $Pasta" 'Red'
    Sair-SemPainel
}
$Pasta = (Resolve-Path -LiteralPath $Pasta).Path

# ------------------------------------------------------------ leitura do JSON
$pastaBkp = Join-Path (Join-Path (Split-Path $Pasta -Parent) 'PAINEL') 'BKP'
$fontes = @($Pasta)
if (Test-Path -LiteralPath $pastaBkp -PathType Container) { $fontes += $pastaBkp }

$achados = @(foreach ($f in $fontes) {
    Get-ChildItem -LiteralPath $f -Filter 'INV_*.json' -Recurse -File -ErrorAction SilentlyContinue
})
$arquivos = @($achados | Sort-Object Name -Unique)

if (-not $arquivos.Count) {
    Escrever ""
    Escrever "  ERRO: nenhum arquivo INV_*.json encontrado em:" 'Red'
    $fontes | ForEach-Object { Escrever "    $_" 'DarkGray' }
    Sair-SemPainel
}

Escrever ""
foreach ($f in $fontes) {
    $n = @($achados | Where-Object { Test-Subcaminho -Filho $_.FullName -Pai $f }).Count
    Escrever ("  {0,4} arquivo(s) em {1}" -f $n, $f) 'Gray'
}
if ($achados.Count -gt $arquivos.Count) {
    Escrever "  $($achados.Count - $arquivos.Count) arquivo(s) presente(s) nas duas pastas, lido(s) uma vez." 'Yellow'
}
Escrever "  $($arquivos.Count) arquivo(s) encontrado(s). Lendo..." 'Gray'

$blocos = New-Object Collections.Generic.List[string]
$nomes  = New-Object Collections.Generic.List[string]
$falhas = New-Object Collections.Generic.List[string]

foreach ($a in $arquivos) {
    try {
        $bruto = [IO.File]::ReadAllText($a.FullName, [Text.UTF8Encoding]::new($false))
        $bruto = $bruto.TrimStart([char]0xFEFF).Trim()
        $null = $bruto | ConvertFrom-Json
        $blocos.Add($bruto)
        $nomes.Add($a.Name)
    } catch {
        $falhas.Add("$($a.Name): $($_.Exception.Message)")
    }
}

if (-not $blocos.Count) {
    Escrever "  ERRO: nenhum arquivo pode ser lido." 'Red'
    $falhas | ForEach-Object { Escrever "    $_" 'DarkGray' }
    Sair-SemPainel
}

Escrever "  $($blocos.Count) arquivo(s) valido(s)." 'Green'
if ($falhas.Count) {
    Escrever "  $($falhas.Count) arquivo(s) com falha, ignorado(s):" 'Yellow'
    $falhas | ForEach-Object { Escrever "    $_" 'DarkGray' }
}

# ------------------------------------------------------------------- injecao
$geradoEm = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
$listaNomes = ($nomes | ForEach-Object { '"' + ($_.Replace('\','\\').Replace('"','\"')) + '"' }) -join ','

$avObrigTermos = @(Get-TermosAntivirusObrigatorio -Valor $(if ($cfg.seguranca) { $cfg.seguranca.antivirusObrigatorio } else { '' }))
$avObrigValor  = if ($avObrigTermos.Count -eq 0) { '' } elseif ($avObrigTermos.Count -eq 1) { $avObrigTermos[0] } else { [string[]]$avObrigTermos }

$logoDataUri = Get-LogoDataUri -PastaConfig $cfgPasta -LogoArquivo "$($cfg.marca.logoArquivo)"
$cfgPublico = [ordered]@{
    empresa = [ordered]@{
        nome   = $EmpresaNome
        equipe = $EquipeNome
        slug   = (ConvertTo-SlugArquivo -Texto "$($cfg.empresa.slug)" -Padrao 'Inventario')
    }
    produto = [ordered]@{
        nome      = "$($cfg.produto.nome)".Trim()
        subtitulo = "$($cfg.produto.subtitulo)".Trim()
    }
    entrega = [ordered]@{
        biblioteca = $Biblioteca
    }
    seguranca = [ordered]@{
        antivirusObrigatorio = $avObrigValor
    }
    marca = [ordered]@{
        logoDataUri = $logoDataUri
        cores       = [ordered]@{
            primaria   = "$($cfg.marca.cores.primaria)".Trim()
            secundaria = "$($cfg.marca.cores.secundaria)".Trim()
            destaque   = "$($cfg.marca.cores.destaque)".Trim()
            sucesso    = "$($cfg.marca.cores.sucesso)".Trim()
            alertaAlta = "$($cfg.marca.cores.alertaAlta)".Trim()
            fundoClaro = "$($cfg.marca.cores.fundoClaro)".Trim()
        }
    }
}
$cfgJson = $cfgPublico | ConvertTo-Json -Depth 6 -Compress

$payload = '{"geradoEm":"' + $geradoEm + '",' +
           '"origem":"' + ($Pasta.Replace('\','\\').Replace('"','\"')) + '",' +
           '"arquivos":[' + $listaNomes + '],' +
           '"config":' + $cfgJson + ',' +
           '"regras":' + $regrasBruto + ',' +
           '"itens":[' + ($blocos -join ',') + ']}'

# '<' escapado para que nenhum conteudo possa fechar a tag <script> do payload
$payload = $payload.Replace('<', '\u003c')
$payload = $payload.Replace([string][char]0x2028, '\u2028')
$payload = $payload.Replace([string][char]0x2029, '\u2029')

$html = [IO.File]::ReadAllText($template, [Text.UTF8Encoding]::new($false))

$ini = '/*__DADOS_INICIO__*/'
$fim = '/*__DADOS_FIM__*/'
$pi = $html.IndexOf($ini)
$pf = $html.IndexOf($fim)
if ($pi -lt 0 -or $pf -lt 0) {
    Escrever "  ERRO: marcadores de injecao nao encontrados no template." 'Red'
    Escrever "  O Dashboard_Inventario.html parece ser de uma versao antiga." 'Yellow'
    Sair-SemPainel
}

$html = $html.Substring(0, $pi + $ini.Length) + "`r`n" + $payload + "`r`n" + $html.Substring($pf)

# --------------------------------------------------------------------- saida
if (-not $Saida -and $SaidaNaBiblioteca) {
    $paiDaOrigem = Split-Path $Pasta -Parent
    $destino = Join-Path $paiDaOrigem 'PAINEL'

    if (-not (Test-Path -LiteralPath $destino)) {
        New-Item -ItemType Directory -Path $destino -Force | Out-Null
        Escrever ""
        Escrever "  Pasta PAINEL criada em:" 'Yellow'
        Escrever "    $destino" 'Gray'
    }

    $Saida = Join-Path $destino 'PAINEL_Inventario.html'

    Escrever ""
    Escrever "  ATENCAO - permissoes" 'Yellow'
    Escrever "  Este arquivo reune os dados de TODA a frota: nome, e-mail," 'Gray'
    Escrever "  equipamento e software de cada pessoa (dado pessoal, LGPD)." 'Gray'
    Escrever "  Confirme que a pasta PAINEL tem acesso restrito ao TI." 'Gray'
} elseif (-not $Saida) {
    $destino = Get-PastaPainelLocal -PastaLocal $pastaLoc
    New-Item -ItemType Directory -Path $destino -Force | Out-Null
    $Saida = Join-Path $destino 'PAINEL_Inventario.html'
} else {
    $pd = Split-Path $Saida -Parent
    if ($pd -and -not (Test-Path -LiteralPath $pd)) { New-Item -ItemType Directory -Path $pd -Force | Out-Null }
}

[IO.File]::WriteAllText($Saida, $html, [Text.UTF8Encoding]::new($false))

$tam = [math]::Round((Get-Item -LiteralPath $Saida).Length / 1MB, 2)
Escrever ""
Escrever "  Painel gerado ($tam MB):" 'Green'
Escrever "    $Saida" 'White'
Escrever "  Dados de: $geradoEm" 'Gray'

if (-not $NaoAbrir) {
    Escrever ""
    Escrever "  Abrindo no navegador..." 'Gray'
    try { Start-Process $Saida }
    catch { Escrever "  Nao foi possivel abrir automaticamente. Abra o arquivo acima." 'Yellow' }
}

Escrever ""
