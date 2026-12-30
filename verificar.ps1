<#
================================================================================
 VERIFICAR - KIT DE INVENTARIO
 Executa as verificacoes obrigatorias do projeto antes de considerar qualquer
 alteracao pronta. Roda sem alterar nada no repositorio.

 Uso:
   powershell -NoProfile -ExecutionPolicy Bypass -File .\verificar.ps1
   .\verificar.ps1 -Caminho .\kit
   .\verificar.ps1 -SemTestes        pula o teste de comportamento das regras

 Codigo de saida: 0 = tudo certo, 1 = ha falhas.
================================================================================
#>

[CmdletBinding()]
param(
    [string] $Caminho = '',
    [switch] $SemTestes
)

$ErrorActionPreference = 'Continue'
$raiz = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
if (-not $Caminho) {
    $kit = Join-Path $raiz 'kit'
    $Caminho = if (Test-Path -LiteralPath $kit) { $kit } else { $raiz }
}
$Caminho = (Resolve-Path -LiteralPath $Caminho).Path
$ferramentas = Join-Path $raiz 'ferramentas'
$temFerramentas = Test-Path -LiteralPath $ferramentas

$esteArquivo = if ($PSCommandPath) { (Resolve-Path -LiteralPath $PSCommandPath).Path } else { '' }

$falhas = 0
$avisos = 0

function Res {
    param([string]$Estado, [string]$Arquivo, [string]$Detalhe)
    switch ($Estado) {
        'OK'    { $c='Green';  $t='[ OK ]' }
        'AVISO' { $c='Yellow'; $t='[AVISO]'; $script:avisos++ }
        'FALHA' { $c='Red';    $t='[FALHA]'; $script:falhas++ }
    }
    Write-Host ("  {0} {1,-34} {2}" -f $t, $Arquivo, $Detalhe) -ForegroundColor $c
}

Write-Host ""
Write-Host "  VERIFICACAO DO KIT - INVENTARIO DE EQUIPAMENTOS" -ForegroundColor Cyan
Write-Host "  Pasta: $Caminho" -ForegroundColor DarkGray
Write-Host "  ----------------------------------------------------------" -ForegroundColor DarkGray

# ------------------------------------------------------------------- .ps1
Write-Host ""
Write-Host "  Scripts PowerShell" -ForegroundColor White

$ps6 = @(
    @{ re='`u\x7B';                          msg='escape `u{...} exige PS 6+' }
    @{ re='\?\?';                            msg='operador ?? exige PS 7+' }
    @{ re='\$\w+\?\.';                       msg='operador ?. exige PS 7+' }
    @{ re='-AsHashtable';                    msg='ConvertFrom-Json -AsHashtable exige PS 6+' }
    @{ re='ForEach-Object\s+-Parallel';      msg='-Parallel exige PS 7+' }
    @{ re='Get-Content\s+.*-AsByteStream';   msg='-AsByteStream exige PS 6+' }
)

$ps1 = @(Get-ChildItem -LiteralPath $Caminho -Filter *.ps1 -Recurse -File | Sort-Object Name)
if ($temFerramentas) { $ps1 += @(Get-ChildItem -LiteralPath $ferramentas -Filter *.ps1 -Recurse -File | Sort-Object Name) }
if ($Caminho -ne $raiz) { $ps1 += @(Get-ChildItem -LiteralPath $raiz -Filter *.ps1 -File | Sort-Object Name) }
foreach ($f in $ps1) {
    if ($esteArquivo -and $f.FullName -eq $esteArquivo) { continue }
    $nome = if ($f.FullName.StartsWith($ferramentas + '\')) { 'ferramentas\' + $f.Name } else { $f.Name }
    $erros = $null; $tokens = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tokens, [ref]$erros)

    if ($erros -and $erros.Count) {
        Res 'FALHA' $nome "$($erros.Count) erro(s) de sintaxe; 1o: $($erros[0].Message)"
        continue
    }

    $bytes = [IO.File]::ReadAllBytes($f.FullName)
    $temBom = ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)

    $codigo = ($tokens | Where-Object { $_.Kind -ne 'Comment' } | ForEach-Object { $_.Text }) -join ' '

    $probl = @()
    if (-not $temBom) { $probl += 'sem BOM UTF-8 (PS 5.1 corrompe acentos)' }
    foreach ($p in $ps6) { if ($codigo -match $p.re) { $probl += $p.msg } }

    if ($probl.Count) { Res 'FALHA' $nome ($probl -join ' | ') }
    else              { Res 'OK'    $nome 'sintaxe, BOM e compatibilidade 5.1' }
}

# -------------------------------------------------------------------- .bat
Write-Host ""
Write-Host "  Arquivos .bat" -ForegroundColor White

$bats = @(Get-ChildItem -LiteralPath $Caminho -Filter *.bat -Recurse -File | Sort-Object Name)
if ($Caminho -ne $raiz) { $bats += @(Get-ChildItem -LiteralPath $raiz -Filter *.bat -File | Sort-Object Name) }
foreach ($f in $bats) {
    $bytes = [IO.File]::ReadAllBytes($f.FullName)
    $probl = @()

    if ($bytes | Where-Object { $_ -gt 127 }) {
        $probl += 'contem caractere nao-ASCII (sai corrompido no console)'
    }
    for ($i = 0; $i -lt $bytes.Length; $i++) {
        if ($bytes[$i] -eq 0x0A -and ($i -eq 0 -or $bytes[$i-1] -ne 0x0D)) {
            $probl += 'quebra de linha LF; o cmd.exe exige CRLF'
            break
        }
    }

    if ($probl.Count) { Res 'FALHA' $f.Name ($probl -join ' | ') }
    else              { Res 'OK'    $f.Name 'ASCII puro e CRLF' }
}

# ---------------------------------------------------------------- config.json
Write-Host ""
Write-Host "  Configuracao do cliente (config.json)" -ForegroundColor White

$arqCfg = Join-Path $Caminho 'config.json'
if (-not (Test-Path -LiteralPath $arqCfg)) {
    Res 'FALHA' 'config.json' "ausente em $Caminho"
} else {
    try {
        $cfgRaw = [IO.File]::ReadAllText($arqCfg, [Text.UTF8Encoding]::new($false)).TrimStart([char]0xFEFF).Trim()
        $cfg = $cfgRaw | ConvertFrom-Json
        $probl = @()
        if (-not $cfg.empresa -or -not "$($cfg.empresa.nome)".Trim()) { $probl += 'empresa.nome vazio' }
        if (-not $cfg.produto -or -not "$($cfg.produto.pastaLocal)".Trim()) { $probl += 'produto.pastaLocal vazio' }
        if (-not $cfg.entrega -or "$($cfg.entrega.modo)" -notin @('onedrive', 'pasta')) { $probl += 'entrega.modo invalido' }
        if (-not $cfg.marca -or -not $cfg.marca.cores -or -not "$($cfg.marca.cores.primaria)".Trim()) { $probl += 'marca.cores.primaria vazio' }
        if ($probl.Count) { Res 'FALHA' 'config.json' ($probl -join ' | ') }
        else { Res 'OK' 'config.json' "empresa '$($cfg.empresa.nome)', entrega '$($cfg.entrega.modo)', estrutura valida" }
    } catch {
        Res 'FALHA' 'config.json' "JSON invalido: $($_.Exception.Message)"
    }
}

# -------------------------------------------------------------------- .html
Write-Host ""
Write-Host "  Paineis HTML" -ForegroundColor White

$node = Get-Command node -ErrorAction SilentlyContinue

foreach ($f in @(Get-ChildItem -LiteralPath $Caminho -Filter *.html -Recurse -File |
                 Where-Object { $_.Name -notlike 'PAINEL_*.html' } | Sort-Object Name)) {
    $html = [IO.File]::ReadAllText($f.FullName)
    $probl = @()

    $ehModelo = ($f.Name -eq 'Dashboard_Inventario.html')
    if ($ehModelo) {
        if ($html -notmatch [regex]::Escape('/*__DADOS_INICIO__*/') -or
            $html -notmatch [regex]::Escape('/*__DADOS_FIM__*/')) {
            $probl += 'marcadores de injecao ausentes'
        }
    }

    $m = [regex]::Match($html, "(?s)<script>\s*'use strict';(.*?)</script>")
    if (-not $m.Success) {
        $probl += 'bloco <script> principal nao localizado'
    } elseif ($node) {
        $tmp = Join-Path $env:TEMP ("verif_{0}.js" -f [guid]::NewGuid().ToString('N'))
        [IO.File]::WriteAllText($tmp, "'use strict';" + $m.Groups[1].Value, [Text.UTF8Encoding]::new($false))
        $saida = & node --check $tmp 2>&1
        if ($LASTEXITCODE -ne 0) {
            $probl += ("erro de sintaxe JS: " + (($saida | Select-Object -First 3) -join ' '))
        }
        Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
    }

    $okMarc = if ($ehModelo) { 'marcadores presentes' } else { '' }
    if ($probl.Count)   { Res 'FALHA' $f.Name ($probl -join ' | ') }
    elseif (-not $node) { Res 'AVISO' $f.Name ((@($okMarc, 'Node.js ausente: sintaxe JS nao verificada') | Where-Object { $_ }) -join '; ') }
    else                { Res 'OK'    $f.Name ((@($okMarc, 'JS valido') | Where-Object { $_ }) -join ' e ') }
}

# ---------------------------------------------------------- .js avulsos
$semDeps = { $_.FullName -notmatch '\\node_modules\\' }
$js = @()
if ($temFerramentas) { $js += @(Get-ChildItem -LiteralPath $ferramentas -Filter *.js -Recurse -File | Where-Object $semDeps | Sort-Object Name) }
$docs = Join-Path $raiz 'docs'
if (Test-Path -LiteralPath $docs) { $js += @(Get-ChildItem -LiteralPath $docs -Filter *.js -Recurse -File | Where-Object $semDeps | Sort-Object Name) }
if ($js.Count) {
    Write-Host ""
    Write-Host "  JavaScript (ferramentas e docs)" -ForegroundColor White
    foreach ($f in $js) {
        $rot = (Split-Path (Split-Path $f.FullName -Parent) -Leaf) + '\' + $f.Name
        if (-not $node) { Res 'AVISO' $rot 'Node.js ausente: sintaxe nao verificada'; continue }
        $saida = & node --check $f.FullName 2>&1
        if ($LASTEXITCODE -ne 0) { Res 'FALHA' $rot ("erro de sintaxe JS: " + (($saida | Select-Object -First 3) -join ' ')) }
        else                     { Res 'OK'    $rot 'JS valido' }
    }
}

# ------------------------------------------------------ regras de pendencia
Write-Host ""
Write-Host "  Regras de pendencia" -ForegroundColor White
foreach ($dir in @(Get-ChildItem -LiteralPath $Caminho -Filter 'Consolidar_Inventario.ps1' -Recurse -File | ForEach-Object DirectoryName | Sort-Object -Unique)) {
    $arq = Join-Path $dir 'Regras_Pendencia.json'
    if (-not (Test-Path -LiteralPath $arq)) { Res 'FALHA' 'Regras_Pendencia.json' "ausente em $($dir.Replace($Caminho,'.')): consolidador e painel nao funcionam sem ele"; continue }
    try   { $rg = [IO.File]::ReadAllText($arq) | ConvertFrom-Json }
    catch { Res 'FALHA' 'Regras_Pendencia.json' "JSON invalido: $($_.Exception.Message)"; continue }
    $probl = @()
    $lista = @($rg.regras)
    if (-not $lista.Count) { $probl += 'lista de regras vazia' }
    $ids = @($lista | ForEach-Object { $_.id })
    $dup = @($ids | Group-Object | Where-Object Count -gt 1 | ForEach-Object Name)
    if ($dup.Count) { $probl += "id repetido: $($dup -join ', ')" }
    foreach ($r in $lista) {
        if (@($rg.operadores)  -notcontains $r.op)  { $probl += "$($r.id): operador '$($r.op)' desconhecido" }
        if (@($rg.severidades) -notcontains $r.sev) { $probl += "$($r.id): severidade '$($r.sev)' desconhecida" }
        if (-not ($rg.campos -and $rg.campos.PSObject.Properties[$r.campo])) { $probl += "$($r.id): campo '$($r.campo)' nao declarado" }
        foreach ($k in 'id','tipo','msg','rotulo') { if (-not "$($r.$k)".Trim()) { $probl += "$($r.id): '$k' vazio" } }
    }
    if ($probl.Count) { Res 'FALHA' 'Regras_Pendencia.json' ($probl -join ' | ') }
    else              { Res 'OK'    'Regras_Pendencia.json' "$($lista.Count) regras, v$($rg.versao), estrutura valida" }
}

# ------------------------------------------------------- todo .ps1 tem .bat
Write-Host ""
Write-Host "  Pares .ps1 / .bat" -ForegroundColor White

# Comum.ps1 e biblioteca auxiliar dot-sourced pelos demais scripts.
$bibliotecas = @('Comum.ps1')
$semBat = @()
foreach ($f in @(Get-ChildItem -LiteralPath $Caminho -Filter *.ps1 -Recurse -File)) {
    if ($esteArquivo -and $f.FullName -eq $esteArquivo) { continue }
    if ($bibliotecas -contains $f.Name) { continue }
    $chamado = $false
    foreach ($b in @(Get-ChildItem -LiteralPath $f.DirectoryName -Filter *.bat -File)) {
        if ([IO.File]::ReadAllText($b.FullName) -match [regex]::Escape($f.Name)) { $chamado = $true; break }
    }
    if (-not $chamado) { $semBat += $f.Name }
}
if ($semBat.Count) { Res 'AVISO' 'launchers' ("nao invocado por nenhum .bat: " + ($semBat -join ', ')) }
else               { Res 'OK'    'launchers' 'todo .ps1 executavel e invocado por um .bat' }

# ----------------------------------------------------------------- marcador
Write-Host ""
Write-Host "  Arquivo marcador" -ForegroundColor White

$nomeMarcador = '_DESTINO_INVENTARIO.txt'
if (Test-Path -LiteralPath $arqCfg) {
    try {
        $cTmp = [IO.File]::ReadAllText($arqCfg, [Text.UTF8Encoding]::new($false)).TrimStart([char]0xFEFF).Trim() | ConvertFrom-Json
        if ($cTmp.entrega -and "$($cTmp.entrega.marcador)".Trim()) { $nomeMarcador = "$($cTmp.entrega.marcador)".Trim() }
    } catch {}
}
$marc = @(Get-ChildItem -LiteralPath $Caminho -Filter $nomeMarcador -Recurse -File)
if ($marc.Count -eq 1)     { Res 'OK'    $nomeMarcador $marc[0].FullName.Replace($Caminho,'.') }
elseif ($marc.Count -gt 1) { Res 'FALHA' $nomeMarcador "$($marc.Count) copias; a descoberta falha com duplicata" }
else                       { Res 'AVISO' $nomeMarcador 'ausente no repositorio' }

# ------------------------------------------- comportamento: regras de pendencia
Write-Host ""
Write-Host "  Teste das regras (consolidador x painel x esperado)" -ForegroundColor White
$teste = Join-Path $ferramentas 'testar_regras.ps1'
if ($SemTestes) {
    Res 'AVISO' 'testar_regras.ps1' 'PULADO a pedido (-SemTestes): comportamento NAO verificado'
} elseif (-not (Test-Path -LiteralPath $teste)) {
    Res 'FALHA' 'testar_regras.ps1' 'nao encontrado em ferramentas\'
} elseif (-not $node) {
    Res 'AVISO' 'testar_regras.ps1' 'PULADO: Node.js ausente, o painel nao pode ser executado. Comportamento NAO verificado'
} else {
    $saida = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $teste 2>&1 | ForEach-Object { "$_" }
    $cod = $LASTEXITCODE
    $saida | Where-Object { $_ -match '\[(FALHA| OK )\]|so em|\.\.\. e mais' } | ForEach-Object { Write-Host "    $_" -ForegroundColor DarkGray }
    switch ($cod) {
        0       { Res 'OK'    'testar_regras.ps1' 'listas iguais entre si e ao esperado.json' }
        2       { Res 'AVISO' 'testar_regras.ps1' 'PULADO: Node.js ausente. Comportamento NAO verificado' }
        default { Res 'FALHA' 'testar_regras.ps1' "reprovado (codigo $cod); detalhes acima" }
    }
}

# ----------------------------------------------------------------- veredito
Write-Host ""
Write-Host "  ----------------------------------------------------------" -ForegroundColor DarkGray
if ($falhas -gt 0) {
    Write-Host "  REPROVADO: $falhas falha(s), $avisos aviso(s)." -ForegroundColor Red
    Write-Host ""
    exit 1
}
if ($avisos -gt 0) {
    Write-Host "  APROVADO COM RESSALVAS: $avisos aviso(s)." -ForegroundColor Yellow
    Write-Host ""
    exit 0
}
Write-Host "  APROVADO: nenhuma pendencia." -ForegroundColor Green
Write-Host ""
exit 0
