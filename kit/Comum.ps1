<#
================================================================================
 COMUM - FUNCOES COMPARTILHADAS DO KIT DE INVENTARIO
 Biblioteca auxiliar (dot-sourced) usada pelo coletor, diagnostico, painel,
 consolidador e publicacao. Mantem logica unica de configuracao, caminhos e
 descoberta de pastas, compativel com PowerShell 5.1.

 Versao 1.0
================================================================================
#>

function Get-Safe {
    param([scriptblock] $Bloco, $Default = 'N/D')
    $anterior = $ErrorActionPreference
    $ErrorActionPreference = 'Stop'
    try {
        $r = & $Bloco 2>$null
        if ($null -eq $r -or "$r" -eq '') { return $Default }
        return $r
    }
    catch { return $Default }
    finally { $ErrorActionPreference = $anterior }
}

function Test-Admin {
    try {
        $id = [Security.Principal.WindowsIdentity]::GetCurrent()
        (New-Object Security.Principal.WindowsPrincipal $id).IsInRole(
            [Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch { $false }
}

function Remove-Acentos {
    param([string] $Texto)
    if (-not $Texto) { return '' }
    $d = $Texto.Normalize([Text.NormalizationForm]::FormD)
    $sb = New-Object Text.StringBuilder
    foreach ($c in $d.ToCharArray()) {
        if ([Globalization.CharUnicodeInfo]::GetUnicodeCategory($c) -ne 'NonSpacingMark') {
            [void]$sb.Append($c)
        }
    }
    return $sb.ToString().ToUpperInvariant()
}

function Read-JsonUtf8 {
    param([string] $Caminho)
    $bruto = [IO.File]::ReadAllText($Caminho, [Text.UTF8Encoding]::new($false))
    $bruto = $bruto.TrimStart([char]0xFEFF).Trim()
    return ($bruto | ConvertFrom-Json)
}

function Get-ConfigInventario {
    param(
        [string] $BaseDir,
        [string] $CaminhoConfig = ''
    )

    $candidatos = @()
    if ($CaminhoConfig) {
        $candidatos += $CaminhoConfig
    } else {
        if ($BaseDir) {
            $candidatos += (Join-Path $BaseDir 'config.json')
            $pai = Split-Path $BaseDir -Parent
            if ($pai) { $candidatos += (Join-Path $pai 'config.json') }
        }
    }

    $achado = $null
    foreach ($c in $candidatos) {
        if ($c -and (Test-Path -LiteralPath $c -PathType Leaf)) {
            $achado = (Resolve-Path -LiteralPath $c).Path
            break
        }
    }

    if (-not $achado) {
        throw "Arquivo config.json nao encontrado. Procurado em: $($candidatos -join ' ; ')"
    }

    $cfg = Read-JsonUtf8 -Caminho $achado
    if (-not $cfg.empresa -or -not "$($cfg.empresa.nome)".Trim()) {
        throw "config.json invalido: campo empresa.nome obrigatorio ($achado)"
    }
    if (-not $cfg.produto -or -not "$($cfg.produto.pastaLocal)".Trim()) {
        throw "config.json invalido: campo produto.pastaLocal obrigatorio ($achado)"
    }
    if (-not $cfg.entrega -or "$($cfg.entrega.modo)" -notin @('onedrive', 'pasta')) {
        throw "config.json invalido: campo entrega.modo deve ser 'onedrive' ou 'pasta' ($achado)"
    }
    if (-not $cfg.marca -or -not $cfg.marca.cores -or -not "$($cfg.marca.cores.primaria)".Trim()) {
        throw "config.json invalido: campo marca.cores.primaria obrigatorio ($achado)"
    }

    return [pscustomobject]@{
        Config  = $cfg
        Caminho = $achado
        Pasta   = (Split-Path $achado -Parent)
    }
}

function Get-PastaTrabalhoLocal {
    param(
        [string] $PastaLocal = 'InventarioTI',
        [switch] $ParaTarefa
    )
    $limpo = ($PastaLocal -replace '[\\/:*?"<>|]', '').Trim()
    if (-not $limpo) { $limpo = 'InventarioTI' }

    # Coleta interativa usa %LOCALAPPDATA% para funcionar para qualquer usuario
    # sem conflito de permissao em maquinas compartilhadas. Apenas tarefa
    # elevada / contexto administrativo usa %ProgramData%.
    if ($ParaTarefa -or ((Test-Admin) -and $env:USERNAME -eq 'SYSTEM')) {
        return (Join-Path $env:ProgramData "$limpo\Inventario")
    }
    return (Join-Path $env:LOCALAPPDATA "$limpo\Inventario")
}

function Get-FilasInventario {
    param([string] $PastaLocal = 'InventarioTI')
    $limpo = ($PastaLocal -replace '[\\/:*?"<>|]', '').Trim()
    if (-not $limpo) { $limpo = 'InventarioTI' }

    $filas = New-Object Collections.Generic.List[string]
    if ($env:LOCALAPPDATA) { $filas.Add((Join-Path $env:LOCALAPPDATA "$limpo\Inventario\Fila")) }
    if ($env:ProgramData)  { $filas.Add((Join-Path $env:ProgramData  "$limpo\Inventario\Fila")) }
    return @($filas | Sort-Object -Unique)
}

function Get-PastaPainelLocal {
    param([string] $PastaLocal = 'InventarioTI')
    $limpo = ($PastaLocal -replace '[\\/:*?"<>|]', '').Trim()
    if (-not $limpo) { $limpo = 'InventarioTI' }
    return (Join-Path $env:LOCALAPPDATA "$limpo\Painel")
}

function Get-LogoDataUri {
    param(
        [string] $PastaConfig,
        [string] $LogoArquivo
    )
    if (-not $LogoArquivo -or -not "$LogoArquivo".Trim()) { return '' }

    $caminho = if ([IO.Path]::IsPathRooted($LogoArquivo)) {
        $LogoArquivo
    } else {
        Join-Path $PastaConfig $LogoArquivo
    }
    if (-not (Test-Path -LiteralPath $caminho -PathType Leaf)) { return '' }

    $ext = [IO.Path]::GetExtension($caminho).ToLowerInvariant()
    $mime = switch ($ext) {
        '.png'  { 'image/png' }
        '.jpg'  { 'image/jpeg' }
        '.jpeg' { 'image/jpeg' }
        '.webp' { 'image/webp' }
        '.svg'  { 'image/svg+xml' }
        default { '' }
    }
    if (-not $mime) { return '' }

    $bytes = [IO.File]::ReadAllBytes($caminho)
    return ("data:{0};base64,{1}" -f $mime, [Convert]::ToBase64String($bytes))
}

# Raizes de busca do OneDrive/SharePoint.
# Bibliotecas sincronizadas pelo botao "Sincronizar" ficam FORA da pasta
# OneDrive (como pasta irma), com MountPoint no registro. Atalhos criados por
# "Adicionar atalho ao OneDrive" ficam dentro de $env:OneDriveCommercial.
# Percorre Business1..4 para suportar maquinas com multiplas contas M365.
function Get-RaizesOneDrive {
    $r = New-Object Collections.Generic.List[string]

    foreach ($v in @($env:OneDriveCommercial, $env:OneDrive)) {
        if ($v) { $r.Add($v) }
    }

    # bibliotecas sincronizadas: o registro guarda o caminho local real
    try {
        Get-ChildItem 'HKCU:\Software\SyncEngines\Providers\OneDrive' -ErrorAction Stop |
        ForEach-Object {
            $p = Get-ItemProperty $_.PSPath -ErrorAction SilentlyContinue
            if ($p.MountPoint) { $r.Add($p.MountPoint) }
        }
    } catch {}

    # fallback do registro por tenant (contas Business1..4)
    foreach ($n in 1..4) {
        try {
            $chave = "HKCU:\Software\Microsoft\OneDrive\Accounts\Business$n\Tenants"
            Get-ChildItem $chave -ErrorAction Stop |
            ForEach-Object {
                $k = Get-Item $_.PSPath
                foreach ($nomeVal in $k.GetValueNames()) {
                    if ($nomeVal -like '?:\*') { $r.Add($nomeVal) }
                }
            }
        } catch {}
    }

    # remove caminhos contidos em outros, para nao varrer a mesma arvore duas vezes
    $val = @($r | Where-Object { $_ -and (Test-Path -LiteralPath $_) } |
             ForEach-Object { $_.TrimEnd('\') } | Sort-Object -Unique)

    $final = @()
    foreach ($c in $val) {
        $dentro = $false
        foreach ($o in $val) {
            if ($c -ne $o -and $c.ToUpperInvariant().StartsWith($o.ToUpperInvariant() + '\')) {
                $dentro = $true
                break
            }
        }
        if (-not $dentro) { $final += $c }
    }
    return $final
}

function Resolve-PastaEntrega {
    param(
        [string] $Modo = 'onedrive',
        [string] $CaminhoFixo = '',
        [string] $Biblioteca = 'INVENTARIO',
        [string] $Marcador = '_DESTINO_INVENTARIO.txt'
    )

    $res = [pscustomobject]@{
        Caminho     = $null
        Origem      = ''
        MotivoFalha = ''
        Candidatos  = @()
    }

    if ($Modo -eq 'pasta') {
        if (-not $CaminhoFixo -or -not "$CaminhoFixo".Trim()) {
            $res.MotivoFalha = 'entrega.modo = pasta, mas entrega.caminho esta vazio no config.json.'
            return $res
        }
        $alvo = $CaminhoFixo.Trim().TrimEnd('\')
        if (Test-Path -LiteralPath $alvo -PathType Container) {
            $res.Caminho = $alvo
            $res.Origem  = 'PastaConfigurada'
            return $res
        }
        $res.MotivoFalha = "Pasta de entrega configurada nao esta acessivel: $alvo"
        return $res
    }

    $raizes = @(Get-RaizesOneDrive)
    if (-not $raizes.Count) {
        $res.MotivoFalha = 'Nenhuma pasta do OneDrive corporativo encontrada nesta maquina.'
        return $res
    }

    # Estrategia 1 (preferida): arquivo marcador unico
    if ($Marcador) {
        $marcadores = @()
        foreach ($raiz in $raizes) {
            $marcadores += @(Get-ChildItem -Path $raiz -Filter $Marcador `
                             -Recurse -Depth 5 -File -ErrorAction SilentlyContinue)
        }
        $pastas = @($marcadores | ForEach-Object { $_.DirectoryName } | Sort-Object -Unique)

        if ($pastas.Count -eq 1) {
            $res.Caminho = $pastas[0]
            $res.Origem  = 'Marcador'
            return $res
        }
        if ($pastas.Count -gt 1) {
            $res.Candidatos = @($pastas | ForEach-Object {
                [pscustomobject]@{ Origem = 'Marcador'; Caminho = $_ }
            })
            $res.MotivoFalha = "Encontrados $($pastas.Count) arquivos marcador. Deve existir apenas um."
            return $res
        }
    }

    # Estrategia 2 (fallback): nome da pasta, exigindo unicidade
    $filtroN = Remove-Acentos $Biblioteca
    $todas = New-Object Collections.Generic.List[object]
    foreach ($raiz in $raizes) {
        try {
            Get-ChildItem -Path $raiz -Directory -Depth 4 -ErrorAction SilentlyContinue |
            ForEach-Object { $todas.Add([pscustomobject]@{ Origem = 'Pasta'; Caminho = $_.FullName }) }
        } catch {}
    }

    # nunca entregar na raiz do OneDrive
    $proibidas = @($env:OneDrive, $env:OneDriveCommercial, $env:OneDriveConsumer) |
                 Where-Object { $_ } | ForEach-Object { $_.TrimEnd('\').ToUpperInvariant() }
    $todasFiltradas = @($todas | Where-Object {
        $_.Caminho.TrimEnd('\').ToUpperInvariant() -notin $proibidas
    })

    $casam = @($todasFiltradas | Where-Object {
        (Remove-Acentos (Split-Path $_.Caminho -Leaf)) -eq $filtroN
    })

    if ($casam.Count -eq 1) {
        $res.Caminho = $casam[0].Caminho
        $res.Origem  = 'NomePasta'
        return $res
    }
    if ($casam.Count -gt 1) {
        $res.Candidatos = $casam
        $res.MotivoFalha = "$($casam.Count) pastas com o nome '$Biblioteca'. Use o arquivo marcador para desambiguar."
        return $res
    }

    $res.Candidatos = @($todasFiltradas | Select-Object -First 40)
    $res.MotivoFalha = "Nenhuma pasta chamada '$Biblioteca' foi encontrada."
    return $res
}

function Test-ValorND {
    param($V)
    return ($null -eq $V) -or ($V -is [string] -and ($V.Trim() -eq '' -or $V.Trim() -match '^N/D'))
}

function ConvertTo-NumeroSeguro {
    param($V)
    if ((Test-ValorND $V) -or $V -is [bool]) { return $null }
    $inv = [Globalization.CultureInfo]::InvariantCulture
    $t = [Convert]::ToString($V, $inv).Trim().Replace(',', '.')
    $d = 0.0
    if ([double]::TryParse($t, [Globalization.NumberStyles]::Float, $inv, [ref]$d)) { return $d }
    return $null
}

function Test-Subcaminho {
    param([string] $Filho, [string] $Pai)
    if (-not $Filho -or -not $Pai) { return $false }
    $p = $Pai.TrimEnd('\') + '\'
    return $Filho.StartsWith($p, [StringComparison]::OrdinalIgnoreCase)
}

function Get-TermosAntivirusObrigatorio {
    param($Valor)
    $termos = New-Object Collections.Generic.List[string]
    if ($null -eq $Valor) { return @() }
    foreach ($v in @($Valor)) {
        if ($null -eq $v) { continue }
        $t = "$v".Trim()
        if ($t -and -not $termos.Contains($t)) { $termos.Add($t) }
    }
    return @($termos)
}

function Format-AntivirusLista {
    param($AntivirusLista)
    if ($null -eq $AntivirusLista) { return 'N/D' }
    if ($AntivirusLista -is [string]) {
        if (Test-ValorND $AntivirusLista) { return 'N/D' }
        $t = $AntivirusLista.Trim()
        return $(if ($t) { $t } else { 'Nenhum detectado' })
    }
    $lista = @($AntivirusLista | Where-Object { $_ })
    if (-not $lista.Count) { return 'Nenhum detectado' }

    $partes = New-Object Collections.Generic.List[string]
    foreach ($av in $lista) {
        $nome = "$($av.Produto)".Trim()
        if (-not $nome) { $nome = '(sem nome)' }
        $estado = if ($av.Ativo -eq $true) { 'ativo' } elseif ($av.Ativo -eq $false) { 'inativo' } else { 'estado N/D' }
        if ($av.Atualizado -eq $false) { $estado += ', desatualizado' }
        $partes.Add("$nome ($estado)")
    }
    return ($partes -join '; ')
}

function Test-AntivirusOk {
    param(
        $Item,
        $Obrigatorio = ''
    )

    if (-not $Item -or -not $Item.Seguranca) { return $null }
    $termos = @(Get-TermosAntivirusObrigatorio -Valor $Obrigatorio)
    $temPropAv = ($null -ne $Item.Seguranca.PSObject.Properties['Antivirus'])
    $temPropAg = ($null -ne $Item.Seguranca.PSObject.Properties['AgentesEndpoint'])
    $temPropSw = ($null -ne $Item.Software -and $null -ne $Item.Software.PSObject.Properties['Lista'])

    if ($termos.Count -gt 0) {
        foreach ($termo in $termos) {
            if ($temPropAv -and $null -ne $Item.Seguranca.Antivirus -and -not ($Item.Seguranca.Antivirus -is [string])) {
                foreach ($av in @($Item.Seguranca.Antivirus)) {
                    if ($av -and "$($av.Produto)".IndexOf($termo, [StringComparison]::OrdinalIgnoreCase) -ge 0) {
                        return $true
                    }
                }
            }
            if ($temPropAg -and $null -ne $Item.Seguranca.AgentesEndpoint) {
                foreach ($ag in @($Item.Seguranca.AgentesEndpoint)) {
                    if ($ag -and "$ag".IndexOf($termo, [StringComparison]::OrdinalIgnoreCase) -ge 0) {
                        return $true
                    }
                }
            }
            if ($temPropSw -and $null -ne $Item.Software.Lista) {
                foreach ($sw in @($Item.Software.Lista)) {
                    if ($sw -and "$($sw.Nome)".IndexOf($termo, [StringComparison]::OrdinalIgnoreCase) -ge 0) {
                        return $true
                    }
                }
            }
        }
        if (-not $temPropAv -and -not $temPropAg -and -not $temPropSw) { return $null }
        return $false
    }

    if (-not $temPropAv -or $null -eq $Item.Seguranca.Antivirus) { return $null }
    if ($Item.Seguranca.Antivirus -is [string]) {
        if (Test-ValorND $Item.Seguranca.Antivirus) { return $null }
        return $false
    }

    $lista = @($Item.Seguranca.Antivirus | Where-Object { $_ })
    if (-not $lista.Count) { return $false }

    foreach ($av in $lista) {
        if ($av.Ativo -eq $true -and $av.Atualizado -eq $true) { return $true }
    }
    return $false
}

function ConvertTo-SlugArquivo {
    param([string] $Texto, [string] $Padrao = 'Inventario')
    $s = Remove-Acentos $Texto
    $s = ($s -replace '[^A-Z0-9_-]', '_').Trim('_')
    if (-not $s) { return $Padrao }
    return $s
}
