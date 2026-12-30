<#
================================================================================
 COLETOR DE INVENTARIO DE EQUIPAMENTOS
 Coleta informacoes de hardware, software e seguranca da estacao de trabalho.
 Nao altera nenhuma configuracao do computador - apenas leitura.

 Uso basico (duplo clique no COLETAR_INVENTARIO.bat) ou:
   powershell -NoProfile -ExecutionPolicy Bypass -File .\Inventario.ps1

 Parametros opcionais:
   -Config "C:\caminho\config.json"   Arquivo de configuracao do cliente
   -Destino "C:\Temp"                 Onde salvar os arquivos locais
   -CopiarPara "\\servidor\inv"       Copia tambem para rede/pasta sincronizada
   -UploadUrl "https://..."           Envia o JSON via POST (ex.: webhook)
   -AbrirEmail                        Cria rascunho no Outlook classico com anexo
   -Silencioso                        Sem interacao / sem janela de resumo

 Versao 2.0
================================================================================
#>

[CmdletBinding()]
param(
    [string] $Config      = '',
    [string] $Destino     = '',
    [string] $Biblioteca  = '',
    [string] $Marcador    = '',
    [string] $CopiarPara  = '',
    [string] $UploadUrl   = '',
    [string] $EmailPara   = '',
    [int]    $DiaDoMes    = 5,
    [switch] $AbrirEmail,
    [switch] $SomenteBiblioteca,
    [switch] $InstalarTarefa,
    [switch] $RemoverTarefa,
    [switch] $Silencioso
)

$ErrorActionPreference = 'SilentlyContinue'
$ProgressPreference    = 'SilentlyContinue'

$raizScript = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
$arqComum = Join-Path $raizScript 'Comum.ps1'
if (-not (Test-Path -LiteralPath $arqComum)) {
    throw "Comum.ps1 nao encontrado em $raizScript. Ele deve ficar junto ao coletor."
}
. $arqComum

$cfgInfo = Get-ConfigInventario -BaseDir $raizScript -CaminhoConfig $Config
$cfg     = $cfgInfo.Config

$EmpresaNome  = "$($cfg.empresa.nome)".Trim()
$EquipeNome   = if ("$($cfg.empresa.equipe)".Trim()) { "$($cfg.empresa.equipe)".Trim() } else { "TI $EmpresaNome" }
$PastaLocal   = "$($cfg.produto.pastaLocal)".Trim()
$NomeTarefa   = if ("$($cfg.produto.nomeTarefa)".Trim()) { "$($cfg.produto.nomeTarefa)".Trim() } else { "$PastaLocal - Coleta" }
$ModoEntrega  = "$($cfg.entrega.modo)".Trim().ToLowerInvariant()
$CaminhoFixo  = "$($cfg.entrega.caminho)".Trim()
if (-not $Biblioteca) { $Biblioteca = "$($cfg.entrega.biblioteca)".Trim() }
if (-not $Marcador)   { $Marcador   = "$($cfg.entrega.marcador)".Trim() }
if (-not $EmailPara)  { $EmailPara  = "$($cfg.empresa.emailSuporte)".Trim() }
$AvObrigTermos = @(Get-TermosAntivirusObrigatorio -Valor $(if ($cfg.seguranca) { $cfg.seguranca.antivirusObrigatorio } else { '' }))

$EhAdmin = Test-Admin

# pasta de trabalho local (fila de reenvio e saida temporaria):
# %LOCALAPPDATA% na coleta interativa (funciona para qualquer usuario sem conflito
# em maquinas compartilhadas); %ProgramData% apenas em contexto de tarefa/sistema.
$PastaBase = Get-PastaTrabalhoLocal -PastaLocal $PastaLocal
$PastaFila = Join-Path $PastaBase 'Fila'
if (-not $Destino) {
    $Destino = if ($Silencioso -or $InstalarTarefa -or $SomenteBiblioteca) {
        Join-Path $PastaBase 'Saida'
    } else {
        [Environment]::GetFolderPath('Desktop')
    }
}

function Escrever {
    param([string]$Txt, [string]$Cor = 'Gray')
    if (-not $Silencioso) { Write-Host $Txt -ForegroundColor $Cor }
}

# --------------------------------------------------- tarefa agendada
function Install-TarefaInventario {
    $pastaTarefa = Get-PastaTrabalhoLocal -PastaLocal $PastaLocal -ParaTarefa
    try {
        New-Item -ItemType Directory -Path $pastaTarefa, (Join-Path $pastaTarefa 'Fila') -Force -ErrorAction Stop | Out-Null
    } catch {
        # Fallback para perfil do usuario quando nao ha permissao em ProgramData
        $pastaTarefa = Get-PastaTrabalhoLocal -PastaLocal $PastaLocal
        New-Item -ItemType Directory -Path $pastaTarefa, (Join-Path $pastaTarefa 'Fila') -Force -ErrorAction Stop | Out-Null
    }

    $destinoScript = Join-Path $pastaTarefa 'Inventario.ps1'
    $origem = $PSCommandPath
    if (-not $origem) { $origem = $MyInvocation.MyCommand.Definition }

    if ($origem -and (Resolve-Path -LiteralPath $origem).Path -ne $destinoScript) {
        Copy-Item -LiteralPath $origem -Destination $destinoScript -Force
        Copy-Item -LiteralPath $arqComum -Destination (Join-Path $pastaTarefa 'Comum.ps1') -Force
        Copy-Item -LiteralPath $cfgInfo.Caminho -Destination (Join-Path $pastaTarefa 'config.json') -Force
    }

    $argumentos = '-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass ' +
                  "-File `"$destinoScript`" -Silencioso -Config `"$(Join-Path $pastaTarefa 'config.json')`""

    $acao = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument $argumentos

    $gatilhoSemanal = New-ScheduledTaskTrigger -Weekly -DaysOfWeek Monday -At '09:00'
    $gatilhoLogon   = New-ScheduledTaskTrigger -AtLogOn
    $gatilhoLogon.Delay = 'PT10M'

    $config = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries `
                                           -DontStopIfGoingOnBatteries `
                                           -StartWhenAvailable `
                                           -ExecutionTimeLimit (New-TimeSpan -Minutes 20) `
                                           -MultipleInstances IgnoreNew

    try {
        $principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" `
                                                -LogonType InteractiveToken -RunLevel Highest
        Register-ScheduledTask -TaskName $NomeTarefa `
                               -Action $acao `
                               -Trigger $gatilhoSemanal, $gatilhoLogon `
                               -Settings $config `
                               -Principal $principal `
                               -Description "Coleta de inventario de TI ($EquipeNome). Somente leitura." `
                               -Force -ErrorAction Stop | Out-Null
        Escrever "  Tarefa agendada instalada em modo COMPLETO (elevado)." 'Green'
    }
    catch {
        try {
            $principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" `
                                                    -LogonType InteractiveToken -RunLevel Limited
            Register-ScheduledTask -TaskName $NomeTarefa `
                                   -Action $acao `
                                   -Trigger $gatilhoSemanal, $gatilhoLogon `
                                   -Settings $config `
                                   -Principal $principal `
                                   -Description "Coleta de inventario de TI ($EquipeNome). Somente leitura." `
                                   -Force -ErrorAction Stop | Out-Null
            Escrever "  Tarefa agendada instalada em modo PADRAO (sem elevacao)." 'Yellow'
            Escrever "  BitLocker, bateria e TPM ficarao como N/D nesta maquina." 'Gray'
        }
        catch {
            Escrever "  FALHA ao registrar a tarefa: $($_.Exception.Message)" 'Red'
            Escrever "  A coleta funcionou, mas nao sera repetida automaticamente." 'Yellow'
            return $false
        }
    }

    Escrever "  Script instalado em: $destinoScript" 'Gray'
    Escrever "  Execucao: semanal (segunda 09:00) e 10 min apos cada logon." 'Gray'
    return $true
}

function Remove-TarefaInventario {
    try {
        Unregister-ScheduledTask -TaskName $NomeTarefa -Confirm:$false -ErrorAction Stop
        Escrever "  Tarefa '$NomeTarefa' removida." 'Green'
    } catch {
        Escrever "  Tarefa nao encontrada ou sem permissao para remover." 'Yellow'
    }
}

# --------------------------------------------------- modos administrativos
if ($RemoverTarefa) { Remove-TarefaInventario; return }

if ($InstalarTarefa) {
    Escrever ""
    Escrever "  INSTALANDO COLETOR DE INVENTARIO - $EquipeNome" 'Cyan'
    Escrever "  ----------------------------------------" 'DarkGray'
    Install-TarefaInventario | Out-Null
    Escrever ""
    Escrever "  Executando a primeira coleta agora..." 'Gray'
}

Escrever ""
Escrever "  INVENTARIO DE EQUIPAMENTOS - $EquipeNome" 'Cyan'
Escrever "  ----------------------------------------" 'DarkGray'
Escrever "  Coletando informacoes, aguarde..." 'Gray'
Escrever ""

$inv = [ordered]@{}
$inv.ColetaVersao = '2.0'
$inv.ColetaData   = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
$inv.ColetaAdmin  = $EhAdmin

# ------------------------------------------------------------- identificacao
Escrever "  [1/10] Identificacao do equipamento"

$cs   = Get-Safe { Get-CimInstance Win32_ComputerSystem }  $null
$bios = Get-Safe { Get-CimInstance Win32_BIOS }            $null
$encl = Get-Safe { Get-CimInstance Win32_SystemEnclosure } $null

$chassisMap = @{
    3='Desktop'; 4='Low Profile Desktop'; 5='Pizza Box'; 6='Mini Tower'; 7='Tower'
    8='Portable'; 9='Laptop'; 10='Notebook'; 11='Handheld'; 12='Docking Station'
    13='All in One'; 14='Sub Notebook'; 30='Tablet'; 31='Convertible'; 32='Detachable'
}
$chassisCodigo = Get-Safe { [int]($encl.ChassisTypes | Select-Object -First 1) } 0

$inv.Equipamento = [ordered]@{
    Hostname       = $env:COMPUTERNAME
    NumeroSerie    = Get-Safe { $bios.SerialNumber }
    Fabricante     = Get-Safe { $cs.Manufacturer }
    Modelo         = Get-Safe { $cs.Model }
    TipoChassi     = if ($chassisMap.ContainsKey($chassisCodigo)) { $chassisMap[$chassisCodigo] } else { "Codigo $chassisCodigo" }
    EhNotebook     = ($chassisCodigo -in 8,9,10,14,30,31,32)
    PatrimonioBIOS = Get-Safe { $encl.SMBIOSAssetTag } ''
    BIOSVersao     = Get-Safe { $bios.SMBIOSBIOSVersion }
    BIOSData       = Get-Safe { $bios.ReleaseDate.ToString('yyyy-MM-dd') }
}

# -------------------------------------------------------------------- usuario
Escrever "  [2/10] Usuario e sessao"

$os   = Get-Safe { Get-CimInstance Win32_OperatingSystem } $null
$boot = Get-Safe { $os.LastBootUpTime } $null

$inv.Usuario = [ordered]@{
    UsuarioLogado = Get-Safe { $cs.UserName } "$env:USERDOMAIN\$env:USERNAME"
    NomeExibicao  = Get-Safe { ([adsi]"WinNT://$env:USERDOMAIN/$env:USERNAME,user").FullName[0] } ''
    UltimoBoot    = if ($boot) { $boot.ToString('yyyy-MM-dd HH:mm:ss') } else { 'N/D' }
    UptimeDias    = if ($boot) { [math]::Round(((Get-Date) - $boot).TotalDays, 1) } else { 'N/D' }
    PerfisLocais  = Get-Safe {
        (Get-CimInstance Win32_UserProfile |
            Where-Object { -not $_.Special } |
            ForEach-Object { Split-Path $_.LocalPath -Leaf }) -join '; '
    } ''
}

# ------------------------------------------------------------- identidade
# Quando o login do Windows e conta local generica, a identidade real da pessoa
# vem das contas corporativas autenticadas no equipamento (OneDrive, Office,
# UPN ou cache do Windows).
Escrever "  [3/10] Identidade do usuario (contas corporativas)"

$contasOneDrive = @()
foreach ($n in 1..4) {
    $chave = "HKCU:\Software\Microsoft\OneDrive\Accounts\Business$n"
    $p = Get-Safe { Get-ItemProperty $chave -ErrorAction Stop } $null
    if ($p -and ($p.UserEmail -or $p.UserName)) {
        $contasOneDrive += [ordered]@{
            Tipo     = "Business$n"
            Email    = Get-Safe { $p.UserEmail } ''
            Nome     = Get-Safe { $p.DisplayName } ''
            Pasta    = Get-Safe { $p.UserFolder } ''
            TenantId = Get-Safe { $p.ConfiguredTenantId } ''
        }
    }
}

# OneDrive pessoal: preenche apenas quando ha UserEmail real identificado,
# evitando falso positivo quando a chave existe sem conta conectada.
$oneDrivePessoal = Get-Safe {
    $p = Get-ItemProperty 'HKCU:\Software\Microsoft\OneDrive\Accounts\Personal' -ErrorAction Stop
    if ($p.UserEmail -and "$($p.UserEmail)".Trim()) { "$($p.UserEmail)".Trim() } else { '' }
} ''

# identidades registradas pelo Office
$contasOffice = @()
foreach ($ver in '16.0','15.0') {
    $raizOff = "HKCU:\Software\Microsoft\Office\$ver\Common\Identity\Identities"
    foreach ($k in @(Get-Safe { Get-ChildItem $raizOff -ErrorAction Stop } @())) {
        $p = Get-Safe { Get-ItemProperty $k.PSPath -ErrorAction Stop } $null
        if ($p -and $p.EmailAddress) {
            $tipo = switch ("$($p.ProviderId)") {
                '3' { 'Trabalho (AAD)' } '1' { 'Pessoal (MSA)' } default { "ProviderId $($p.ProviderId)" }
            }
            $contasOffice += [ordered]@{
                Email = $p.EmailAddress
                Nome  = Get-Safe { $p.FriendlyName } ''
                Tipo  = $tipo
            }
        }
    }
}
$contasOffice = @($contasOffice | Group-Object { $_.Email } | ForEach-Object { $_.Group[0] })

# cache de identidades do Windows (nomes das subchaves sao os e-mails)
$cacheWindows = @(Get-Safe {
    (Get-ChildItem 'HKCU:\SOFTWARE\Microsoft\IdentityCRL\UserExtendedProperties' -ErrorAction Stop).PSChildName |
        Where-Object { $_ -like '*@*' }
} @())

# conta em execucao segundo o dsregcmd
$contaExecucao = ''
try {
    foreach ($linha in (& dsregcmd /status 2>$null)) {
        if ($linha -match 'Executing Account Name\s*:\s*(.+)') { $contaExecucao = $Matches[1].Trim(); break }
    }
} catch {}

# UPN da sessao, quando o login e com conta corporativa
$upnSessao = Get-Safe { (& whoami /upn 2>$null) } ''

# ---- consolida a melhor aposta, registrando a origem
$usuarioProvavel  = ''
$origemIdentidade = ''

$corporativas = @($contasOneDrive | Where-Object { $_.Email -like '*@*' })
if ($corporativas.Count) {
    $usuarioProvavel  = $corporativas[0].Email
    $origemIdentidade = 'OneDrive corporativo'
}
if (-not $usuarioProvavel) {
    $trab = @($contasOffice | Where-Object { $_.Tipo -eq 'Trabalho (AAD)' })
    if ($trab.Count) { $usuarioProvavel = $trab[0].Email; $origemIdentidade = 'Identidade do Office' }
}
if (-not $usuarioProvavel -and $upnSessao -like '*@*') {
    $usuarioProvavel = $upnSessao; $origemIdentidade = 'UPN da sessao'
}
if (-not $usuarioProvavel) {
    $corp = @($cacheWindows | Where-Object { $_ -notlike '*@outlook.*' -and $_ -notlike '*@hotmail.*' -and $_ -notlike '*@gmail.*' })
    if ($corp.Count) { $usuarioProvavel = $corp[0]; $origemIdentidade = 'Cache de identidades do Windows' }
}
if (-not $usuarioProvavel) { $usuarioProvavel = 'NAO IDENTIFICADO'; $origemIdentidade = 'nenhuma fonte respondeu' }

# ATENCAO: DisplayName na chave do OneDrive Business costuma ser o nome do TENANT
# (ex.: razao social / nome da empresa), nao o nome da pessoa.
$organizacao = if ($corporativas.Count) { $corporativas[0].Nome } else { '' }

$nomeProvavel = ''
foreach ($c in $contasOffice) {
    if ($c.Email -eq $usuarioProvavel -and $c.Nome) { $nomeProvavel = $c.Nome; break }
}
if (-not $nomeProvavel) { $nomeProvavel = Get-Safe { $inv.Usuario.NomeExibicao } '' }
if ($nomeProvavel -eq $organizacao) { $nomeProvavel = '' }

$inv.Identidade = [ordered]@{
    UsuarioProvavel      = $usuarioProvavel
    NomeProvavel         = $nomeProvavel
    Organizacao          = $organizacao
    OrigemIdentidade     = $origemIdentidade
    ContasOneDrive       = $contasOneDrive
    ContasOffice         = $contasOffice
    CacheWindows         = $cacheWindows
    ContaExecucao        = $contaExecucao
    UpnSessao            = "$upnSessao"
    OneDrivePessoal      = $oneDrivePessoal
    LoginWindowsGenerico = ($inv.Usuario.UsuarioLogado -notlike '*@*')
}

# --------------------------------------------------------------------- so
Escrever "  [4/10] Sistema operacional"

$inv.SistemaOperacional = [ordered]@{
    Nome           = Get-Safe { $os.Caption }
    Edicao         = Get-Safe { (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').EditionID }
    Versao         = Get-Safe { (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').DisplayVersion }
    Build          = Get-Safe { "$($os.Version).$((Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').UBR)" }
    Arquitetura    = Get-Safe { $os.OSArchitecture }
    DataInstalacao = Get-Safe { $os.InstallDate.ToString('yyyy-MM-dd') }
    Idioma         = Get-Safe { (Get-Culture).Name }
    Ativacao       = Get-Safe {
        $lic = Get-CimInstance SoftwareLicensingProduct -Filter "PartialProductKey IS NOT NULL AND Name LIKE 'Windows%'" |
               Select-Object -First 1
        switch ($lic.LicenseStatus) {
            1 { 'Ativado' } 2 { 'Periodo de carencia' } 3 { 'Carencia OOT' }
            4 { 'Carencia nao autorizada' } 5 { 'Notificacao' } default { 'Nao licenciado' }
        }
    }
    CanalWU        = Get-Safe { (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings' -EA 0).BranchReadinessLevel } ''
}

# --------------------------------------------------------------- hardware
Escrever "  [5/10] Hardware (CPU, memoria, disco, bateria)"

$cpu     = Get-Safe { Get-CimInstance Win32_Processor | Select-Object -First 1 } $null
$ramArr  = Get-Safe { Get-CimInstance Win32_PhysicalMemoryArray | Select-Object -First 1 } $null
$ramMods = @(Get-Safe { Get-CimInstance Win32_PhysicalMemory } @())

$discos = @()
foreach ($d in @(Get-Safe { Get-CimInstance Win32_DiskDrive } @())) {
    $fisico = Get-Safe { Get-PhysicalDisk | Where-Object { "$($_.DeviceId)" -eq "$($d.Index)" } } $null
    $discos += [ordered]@{
        Modelo    = $d.Model
        TamanhoGB = [math]::Round($d.Size / 1GB, 1)
        Tipo      = Get-Safe { $fisico.MediaType } 'N/D'
        Saude     = Get-Safe { $fisico.HealthStatus } 'N/D'
        Interface = $d.InterfaceType
    }
}

$volumes = @()
foreach ($v in @(Get-Safe { Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' } @())) {
    $serialVol = "$($v.VolumeSerialNumber)"
    $volumes += [ordered]@{
        Letra     = $v.DeviceID
        Rotulo    = $v.VolumeName
        TotalGB   = [math]::Round($v.Size / 1GB, 1)
        LivreGB   = [math]::Round($v.FreeSpace / 1GB, 1)
        LivrePct  = if ($v.Size -gt 0) { [math]::Round(($v.FreeSpace / $v.Size) * 100, 1) } else { 0 }
        Serial    = $serialVol
        Duplicata = ($serialVol -and ($volumes | Where-Object { $_.Serial -eq $serialVol }).Count -gt 0)
    }
}

# saude da bateria (notebooks)
$bateria   = [ordered]@{ Presente = $false }
$batStatic = Get-Safe { Get-CimInstance -Namespace root\wmi -ClassName BatteryStaticData } $null
$batFull   = Get-Safe { Get-CimInstance -Namespace root\wmi -ClassName BatteryFullChargedCapacity } $null
$batWin32  = Get-Safe { Get-CimInstance Win32_Battery | Select-Object -First 1 } $null

if ($batStatic -and $batFull) {
    $design = ($batStatic | Select-Object -First 1).DesignedCapacity
    $atual  = ($batFull   | Select-Object -First 1).FullChargedCapacity
    $bateria = [ordered]@{
        Presente           = $true
        CapacidadeProjmWh  = $design
        CapacidadeAtualmWh = $atual
        SaudePct           = if ($design -gt 0) { [math]::Round(($atual / $design) * 100, 1) } else { 'N/D' }
        CargaAtualPct      = Get-Safe { $batWin32.EstimatedChargeRemaining } 'N/D'
        CiclosAprox        = Get-Safe { ($batStatic | Select-Object -First 1).CycleCount } 'N/D'
    }
} elseif ($batWin32) {
    $bateria = [ordered]@{
        Presente      = $true
        SaudePct      = 'N/D (requer admin)'
        CargaAtualPct = $batWin32.EstimatedChargeRemaining
    }
}

$inv.Hardware = [ordered]@{
    CPU                = Get-Safe { $cpu.Name }
    CPUNucleos         = Get-Safe { $cpu.NumberOfCores }
    CPUThreads         = Get-Safe { $cpu.NumberOfLogicalProcessors }
    MemoriaTotalGB     = Get-Safe { [math]::Round($cs.TotalPhysicalMemory / 1GB, 1) }
    MemoriaSlots       = Get-Safe { $ramArr.MemoryDevices } 'N/D'
    MemoriaSlotsUsados = $ramMods.Count
    MemoriaModulos     = @($ramMods | ForEach-Object {
        "$([math]::Round($_.Capacity/1GB,0))GB $($_.Speed)MHz $($_.Manufacturer)".Trim()
    })
    GPU                = @(Get-Safe { (Get-CimInstance Win32_VideoController).Name } @()) -join '; '
    Discos             = $discos
    Volumes            = $volumes
    Bateria            = $bateria
    Monitores          = @(Get-Safe {
        Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorID | ForEach-Object {
            $n = ($_.UserFriendlyName | Where-Object { $_ -gt 0 } | ForEach-Object { [char]$_ }) -join ''
            $s = ($_.SerialNumberID   | Where-Object { $_ -gt 0 } | ForEach-Object { [char]$_ }) -join ''
            "$n ($s)"
        }
    } @())
}

# ----------------------------------------------------------------- rede
Escrever "  [6/10] Rede e ingresso de dominio"

$adaptadores = @()
foreach ($n in @(Get-Safe { Get-CimInstance Win32_NetworkAdapterConfiguration -Filter 'IPEnabled=True' } @())) {
    $adaptadores += [ordered]@{
        Descricao = $n.Description
        MAC       = $n.MACAddress
        IPs       = @($n.IPAddress) -join '; '
        Gateway   = @($n.DefaultIPGateway) -join '; '
        DHCP      = $n.DHCPEnabled
    }
}

$entra = [ordered]@{
    AzureADJoined   = 'N/D'
    DomainJoined    = 'N/D'
    Tenant          = ''
    DeviceId        = ''
    WorkplaceJoined = 'N/D'
    TipoIngresso    = 'N/D'
}
try {
    $ds = & dsregcmd /status 2>$null
    foreach ($linha in $ds) {
        if ($linha -match 'AzureAdJoined\s*:\s*(\S+)')   { $entra.AzureADJoined   = $Matches[1] }
        if ($linha -match 'DomainJoined\s*:\s*(\S+)')    { $entra.DomainJoined    = $Matches[1] }
        if ($linha -match 'WorkplaceJoined\s*:\s*(\S+)') { $entra.WorkplaceJoined = $Matches[1] }
        if ($linha -match 'TenantName\s*:\s*(.+)')       { $entra.Tenant          = $Matches[1].Trim() }
        if ($linha -match 'DeviceId\s*:\s*(\S+)')        { $entra.DeviceId        = $Matches[1] }
    }
} catch {}

$joinPorRegistro = Get-Safe {
    (Get-ChildItem 'HKLM:\SYSTEM\CurrentControlSet\Control\CloudDomainJoin\JoinInfo' -EA Stop).PSChildName
} ''
if ($entra.AzureADJoined -eq 'N/D' -and $joinPorRegistro) { $entra.AzureADJoined = 'YES (via registro)' }
if ($entra.AzureADJoined -eq 'N/D' -and -not $joinPorRegistro) { $entra.AzureADJoined = 'NO' }

$entra.TipoIngresso =
    if     ($entra.AzureADJoined   -like 'YES*') { 'Entra ID joined' }
    elseif ($entra.WorkplaceJoined -like 'YES*') { 'Entra ID registered (Workplace Join)' }
    elseif ($entra.DomainJoined    -like 'YES*') { 'Dominio AD' }
    else                                         { 'Nenhum - fora de gestao' }

$inv.Rede = [ordered]@{
    Dominio       = Get-Safe { $cs.Domain }
    ParteDominio  = Get-Safe { $cs.PartOfDomain }
    Adaptadores   = $adaptadores
    IngressoEntra = $entra
}

# ------------------------------------------------------------- software
# Coletado antes da etapa de seguranca para que AgentesEndpoint enxergue a lista real.
Escrever "  [7/10] Software instalado"

$chaves = @(
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
    'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
)

$software = @(Get-Safe {
    Get-ItemProperty $chaves -ErrorAction SilentlyContinue |
        Where-Object {
            $_.DisplayName -and
            -not $_.SystemComponent -and
            -not $_.ParentKeyName -and
            # ReleaseType existe tambem nos produtos Office/M365. Excluir apenas
            # os tipos que sao correcao, nunca produto.
            ($_.ReleaseType -notin 'Security Update','Update Rollup','Hotfix','ServicePack')
        } |
        Select-Object @{n='Nome';          e={ $_.DisplayName }},
                      @{n='Versao';        e={ $_.DisplayVersion }},
                      @{n='Fabricante';    e={ $_.Publisher }},
                      @{n='DataInstalacao';e={
                          if ($_.InstallDate -match '^\d{8}$') {
                              "$($_.InstallDate.Substring(0,4))-$($_.InstallDate.Substring(4,2))-$($_.InstallDate.Substring(6,2))"
                          } else { '' }
                      }} |
        Sort-Object Nome, Versao -Unique
} @())

$inv.Software = [ordered]@{
    Total = $software.Count
    Lista = @($software | ForEach-Object { [ordered]@{
        Nome = $_.Nome; Versao = $_.Versao; Fabricante = $_.Fabricante; DataInstalacao = $_.DataInstalacao
    } })
}

$interesse = @($cfg.softwareInteresse | Where-Object { $_ -and "$_".Trim() })
$inv.SoftwareRelevante = @($interesse | ForEach-Object {
    $termo = "$_"
    $achados = @($software | Where-Object { $_.Nome -like "*$termo*" })
    if ($achados.Count) {
        [ordered]@{
            Categoria = $termo
            Itens     = @($achados | ForEach-Object { "$($_.Nome) $($_.Versao)".Trim() })
        }
    }
} | Where-Object { $_ })

# ------------------------------------------------------------- seguranca
Escrever "  [8/10] Seguranca (antivirus, BitLocker, TPM, firewall)"

$antivirus = @()
foreach ($av in @(Get-Safe { Get-CimInstance -Namespace root\SecurityCenter2 -ClassName AntiVirusProduct } @())) {
    $estado = $av.productState
    $antivirus += [ordered]@{
        Produto    = $av.displayName
        Ativo      = (($estado -band 0x1000) -eq 0x1000)
        Atualizado = (($estado -band 0x10) -eq 0)
        Caminho    = $av.pathToSignedProductExe
    }
}

$termosAgentes = @()
if ($cfg.seguranca -and $cfg.seguranca.agentesEndpoint) {
    $termosAgentes = @($cfg.seguranca.agentesEndpoint | Where-Object { $_ -and "$_".Trim() })
}
$agentesEndpoint = @()
if ($termosAgentes.Count -and $software.Count) {
    foreach ($s in $software) {
        foreach ($t in $termosAgentes) {
            if ($s.Nome -like "*$t*") {
                $agentesEndpoint += ("$($s.Nome) $($s.Versao)".Trim())
                break
            }
        }
    }
    $agentesEndpoint = @($agentesEndpoint | Sort-Object -Unique)
}

$bitlocker = @()
if ($EhAdmin) {
    foreach ($b in @(Get-Safe { Get-BitLockerVolume } @())) {
        $bitlocker += [ordered]@{
            Volume     = $b.MountPoint
            Status     = "$($b.VolumeStatus)"
            Protecao   = "$($b.ProtectionStatus)"
            Metodo     = "$($b.EncryptionMethod)"
            PctCifrado = $b.EncryptionPercentage
        }
    }
} else {
    $bitlocker = 'N/D (requer execucao como administrador)'
}

$firewall = Get-Safe {
    (Get-NetFirewallProfile | ForEach-Object { "$($_.Name)=$($_.Enabled)" }) -join '; '
} 'N/D'

$inv.Seguranca = [ordered]@{
    Antivirus       = $antivirus
    AgentesEndpoint = $agentesEndpoint
    BitLocker       = $bitlocker
    TPMPresente     = Get-Safe { (Get-CimInstance -Namespace root\cimv2\security\microsofttpm -ClassName Win32_Tpm).IsEnabled_InitialValue } 'N/D'
    TPMVersao       = Get-Safe { (Get-CimInstance -Namespace root\cimv2\security\microsofttpm -ClassName Win32_Tpm).SpecVersion } 'N/D'
    SecureBoot      = Get-Safe { Confirm-SecureBootUEFI } 'N/D'
    Firewall        = $firewall
    # resolve o grupo pelo SID conhecido, independente do idioma do Windows
    AdminsLocais    = @(Get-Safe {
        $g = (Get-CimInstance Win32_Group -Filter "LocalAccount=True AND SID='S-1-5-32-544'").Name
        $grupo = [ADSI]"WinNT://./$g,group"
        @($grupo.psbase.Invoke('Members')) | ForEach-Object {
            $_.GetType().InvokeMember('Name','GetProperty',$null,$_,$null)
        }
    } @())
}

# ---------------------------------------------------------- atualizacoes
Escrever "  [9/10] Atualizacoes do Windows"

$ultimoHotfix = Get-Safe {
    Get-CimInstance Win32_QuickFixEngineering |
        Where-Object InstalledOn |
        Sort-Object InstalledOn -Descending |
        Select-Object -First 1
} $null

$rebootPendente = $false
foreach ($k in @(
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending',
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired'
)) { if (Test-Path $k) { $rebootPendente = $true } }

$inv.Atualizacoes = [ordered]@{
    UltimoPatch        = Get-Safe { $ultimoHotfix.HotFixID } 'N/D'
    UltimoPatchData    = Get-Safe { $ultimoHotfix.InstalledOn.ToString('yyyy-MM-dd') } 'N/D'
    DiasSemPatch       = Get-Safe { [math]::Round(((Get-Date) - $ultimoHotfix.InstalledOn).TotalDays, 0) } 'N/D'
    RebootPendente     = $rebootPendente
    UltimaInstalacaoWU = Get-Safe {
        (New-Object -ComObject Microsoft.Update.AutoUpdate).Results.LastInstallationSuccessDate.ToString('yyyy-MM-dd')
    } 'N/D'
}

# ---------------------------------------------------------------- saida
Escrever "  [10/10] Gravando arquivos"

if (-not (Test-Path -LiteralPath $Destino)) { New-Item -ItemType Directory -Path $Destino -Force | Out-Null }

$serie = ($inv.Equipamento.NumeroSerie -replace '[^A-Za-z0-9\-]', '')
$base  = "INV_{0}_{1}_{2}" -f $env:COMPUTERNAME, $serie, (Get-Date -Format 'yyyyMMdd')
$pJson = Join-Path $Destino "$base.json"
$pTxt  = Join-Path $Destino "$base.txt"

$jsonTexto = $inv | ConvertTo-Json -Depth 8
[IO.File]::WriteAllText($pJson, $jsonTexto, (New-Object Text.UTF8Encoding $false))

$sb = New-Object Text.StringBuilder
function L { param($t) [void]$sb.AppendLine($t) }

L '================================================================'
L "  INVENTARIO DE EQUIPAMENTO - $EmpresaNome"
L "  Gerado em: $($inv.ColetaData)"
L '================================================================'
L ''
L '--- IDENTIFICACAO ---------------------------------------------'
L "Hostname..........: $($inv.Equipamento.Hostname)"
L "Numero de serie...: $($inv.Equipamento.NumeroSerie)"
L "Fabricante/Modelo.: $($inv.Equipamento.Fabricante) $($inv.Equipamento.Modelo)"
L "Tipo..............: $($inv.Equipamento.TipoChassi)"
L "Patrimonio (BIOS).: $($inv.Equipamento.PatrimonioBIOS)"
L "BIOS..............: $($inv.Equipamento.BIOSVersao) ($($inv.Equipamento.BIOSData))"
L ''
L '--- USUARIO ---------------------------------------------------'
L "Usuario logado....: $($inv.Usuario.UsuarioLogado)"
L "Nome de exibicao..: $($inv.Usuario.NomeExibicao)"
L "Ultimo boot.......: $($inv.Usuario.UltimoBoot)  (uptime $($inv.Usuario.UptimeDias) dias)"
L "Perfis locais.....: $($inv.Usuario.PerfisLocais)"
L ''
L '--- IDENTIDADE DO USUARIO -------------------------------------'
L "USUARIO PROVAVEL..: $($inv.Identidade.UsuarioProvavel)"
L "Nome da pessoa....: $(if ($inv.Identidade.NomeProvavel) { $inv.Identidade.NomeProvavel } else { '(nao disponivel)' })"
L "Organizacao.......: $($inv.Identidade.Organizacao)"
L "Origem do dado....: $($inv.Identidade.OrigemIdentidade)"
L "Login generico....: $($inv.Identidade.LoginWindowsGenerico)"
foreach ($c in $inv.Identidade.ContasOneDrive) {
    L "OneDrive ($($c.Tipo)): $($c.Email) $(if($c.Nome){"| $($c.Nome)"})"
}
foreach ($c in $inv.Identidade.ContasOffice) {
    L "Office............: $($c.Email) | $($c.Tipo) $(if($c.Nome){"| $($c.Nome)"})"
}
if ($inv.Identidade.CacheWindows.Count) {
    L "Cache do Windows..: $($inv.Identidade.CacheWindows -join '; ')"
}
if ($inv.Identidade.UpnSessao) { L "UPN da sessao.....: $($inv.Identidade.UpnSessao)" }
if ($inv.Identidade.ContaExecucao) { L "Conta em execucao.: $($inv.Identidade.ContaExecucao)" }
if ($inv.Identidade.OneDrivePessoal) {
    L "ATENCAO - OneDrive PESSOAL configurado: $($inv.Identidade.OneDrivePessoal)"
}
L ''
L '--- SISTEMA OPERACIONAL ---------------------------------------'
L "SO................: $($inv.SistemaOperacional.Nome)"
L "Versao / Build....: $($inv.SistemaOperacional.Versao) / $($inv.SistemaOperacional.Build)"
L "Arquitetura.......: $($inv.SistemaOperacional.Arquitetura)"
L "Instalado em......: $($inv.SistemaOperacional.DataInstalacao)"
L "Ativacao..........: $($inv.SistemaOperacional.Ativacao)"
L ''
L '--- HARDWARE --------------------------------------------------'
L "CPU...............: $($inv.Hardware.CPU)"
L "Nucleos/Threads...: $($inv.Hardware.CPUNucleos) / $($inv.Hardware.CPUThreads)"
L "Memoria RAM.......: $($inv.Hardware.MemoriaTotalGB) GB em $($inv.Hardware.MemoriaSlotsUsados) de $($inv.Hardware.MemoriaSlots) slots"
L "Modulos...........: $($inv.Hardware.MemoriaModulos -join ' | ')"
L "GPU...............: $($inv.Hardware.GPU)"
foreach ($d in $inv.Hardware.Discos) {
    L "Disco.............: $($d.Modelo) - $($d.TamanhoGB) GB - $($d.Tipo) - saude: $($d.Saude)"
}
foreach ($v in $inv.Hardware.Volumes) {
    $dup = if ($v.Duplicata) { '  [duplicata do mesmo volume fisico]' } else { '' }
    L "Volume $($v.Letra).........: $($v.LivreGB) GB livres de $($v.TotalGB) GB ($($v.LivrePct)%)$dup"
}
if ($inv.Hardware.Bateria.Presente) {
    $sPct = $inv.Hardware.Bateria.SaudePct
    $sNum = ConvertTo-NumeroSeguro $sPct
    $sTxt = if ($null -ne $sNum) { "$sNum%" } else { "$sPct" }
    L "Bateria...........: saude $sTxt | carga $($inv.Hardware.Bateria.CargaAtualPct)%"
}
if ($inv.Hardware.Monitores.Count) { L "Monitores.........: $($inv.Hardware.Monitores -join ' | ')" }
L ''
L '--- REDE ------------------------------------------------------'
L "Dominio...........: $($inv.Rede.Dominio) (ingressado: $($inv.Rede.ParteDominio))"
L "Tipo de ingresso..: $($inv.Rede.IngressoEntra.TipoIngresso)"
L "Entra AD joined...: $($inv.Rede.IngressoEntra.AzureADJoined)"
L "Workplace joined..: $($inv.Rede.IngressoEntra.WorkplaceJoined)"
L "Tenant............: $($inv.Rede.IngressoEntra.Tenant)"
L "Device ID (Entra).: $($inv.Rede.IngressoEntra.DeviceId)"
foreach ($a in $inv.Rede.Adaptadores) {
    L "Adaptador.........: $($a.Descricao) | MAC $($a.MAC) | IP $($a.IPs)"
}
L ''
L '--- SEGURANCA -------------------------------------------------'
if (@($inv.Seguranca.Antivirus).Count -eq 0) {
    L 'Antivirus.........: Nenhum detectado (SecurityCenter2)'
} else {
    foreach ($a in $inv.Seguranca.Antivirus) {
        L "Antivirus.........: $($a.Produto) | ativo: $($a.Ativo) | atualizado: $($a.Atualizado)"
    }
}
if ($AvObrigTermos.Count -gt 0) {
    $invAvObj = [pscustomobject]@{
        Seguranca = [pscustomobject]$inv.Seguranca
        Software  = [pscustomobject]$inv.Software
    }
    $avValid = Test-AntivirusOk -Item $invAvObj -Obrigatorio $AvObrigTermos
    $avRes   = if ($avValid -eq $true) { 'INSTALADO' } else { 'NAO ENCONTRADO' }
    L "Validacao AV......: $($AvObrigTermos -join ' / ') => $avRes"
}
foreach ($ag in $inv.Seguranca.AgentesEndpoint) { L "Agente endpoint...: $ag" }
if ($inv.Seguranca.BitLocker -is [string]) {
    L "BitLocker.........: $($inv.Seguranca.BitLocker)"
} else {
    foreach ($b in $inv.Seguranca.BitLocker) {
        L "BitLocker $($b.Volume).......: $($b.Status) | protecao $($b.Protecao) | $($b.PctCifrado)%"
    }
}
L "TPM...............: presente/habilitado = $($inv.Seguranca.TPMPresente) (versao $($inv.Seguranca.TPMVersao))"
L "Secure Boot.......: $($inv.Seguranca.SecureBoot)"
L "Firewall..........: $($inv.Seguranca.Firewall)"
L "Admins locais.....: $($inv.Seguranca.AdminsLocais -join '; ')"
L ''
L '--- ATUALIZACOES ----------------------------------------------'
L "Ultimo patch......: $($inv.Atualizacoes.UltimoPatch) em $($inv.Atualizacoes.UltimoPatchData) ($($inv.Atualizacoes.DiasSemPatch) dias)"
L "Reboot pendente...: $($inv.Atualizacoes.RebootPendente)"
L ''
L '--- SOFTWARE RELEVANTE ----------------------------------------'
foreach ($c in $inv.SoftwareRelevante) {
    L "$($c.Categoria):"
    foreach ($i in $c.Itens) { L "   - $i" }
}
L ''
L "Total de programas instalados: $($inv.Software.Total)"
L ''
L '--- TODOS OS PROGRAMAS ----------------------------------------'
foreach ($s in $inv.Software.Lista) { L ("{0,-60} {1}" -f $s.Nome, $s.Versao) }
L ''
L '================================================================'
L 'Arquivo gerado automaticamente. Nenhuma configuracao foi alterada.'
L "Duvidas: $EquipeNome"
L '================================================================'

# BOM no .txt para o Notepad e o Excel interpretarem acentos corretamente
[IO.File]::WriteAllText($pTxt, $sb.ToString(), (New-Object Text.UTF8Encoding $true))

Escrever ""
Escrever "  Arquivos gerados:" 'Green'
Escrever "    $pTxt"  'White'
Escrever "    $pJson" 'White'

# ----------------------------------------------------------------- entrega
$pastaEntrega = $CopiarPara
if (-not $pastaEntrega) {
    $resDestino = Resolve-PastaEntrega -Modo $ModoEntrega -CaminhoFixo $CaminhoFixo `
                                       -Biblioteca $Biblioteca -Marcador $Marcador
    if ($resDestino.Caminho) {
        $pastaEntrega = $resDestino.Caminho
        Escrever "  Destino ($($resDestino.Origem)): $pastaEntrega" 'Gray'
    } else {
        Escrever "  DESTINO NAO RESOLVIDO." 'Yellow'
        Escrever "  Motivo: $($resDestino.MotivoFalha)" 'Yellow'
        if ($resDestino.Candidatos -and $resDestino.Candidatos.Count) {
            Escrever "  Candidatos encontrados:" 'Gray'
            foreach ($c in $resDestino.Candidatos) {
                Escrever "    [$($c.Origem)] $($c.Caminho)" 'DarkGray'
            }
        }
        if ($ModoEntrega -eq 'onedrive' -and $Marcador) {
            Escrever "  Crie um arquivo '$Marcador' na pasta correta para resolver." 'Gray'
        }
    }
}

New-Item -ItemType Directory -Path $PastaFila -Force -EA 0 | Out-Null

function Enviar-Arquivos {
    param([string[]] $Arquivos, [string] $Pasta)
    if (-not $Pasta) { return $false }
    try {
        if (-not (Test-Path -LiteralPath $Pasta -PathType Container)) { return $false }
        foreach ($f in $Arquivos) {
            if (Test-Path -LiteralPath $f) { Copy-Item -LiteralPath $f -Destination $Pasta -Force -EA Stop }
        }
        return $true
    } catch { return $false }
}

$entregue = Enviar-Arquivos -Arquivos @($pJson, $pTxt) -Pasta $pastaEntrega

if ($entregue) {
    Escrever "  Inventario entregue em: $pastaEntrega" 'Green'

    # drena a fila local (%LOCALAPPDATA% e, se acessivel, %ProgramData%)
    $drenados = 0
    foreach ($filaDir in (Get-FilasInventario -PastaLocal $PastaLocal)) {
        if (-not (Test-Path -LiteralPath $filaDir)) { continue }
        $pendentes = @(Get-ChildItem -LiteralPath $filaDir -Filter 'INV_*' -EA 0)
        foreach ($p in $pendentes) {
            if (Enviar-Arquivos -Arquivos @($p.FullName) -Pasta $pastaEntrega) {
                Remove-Item -LiteralPath $p.FullName -Force -EA 0
                $drenados++
            }
        }
    }
    if ($drenados) { Escrever "  $drenados arquivo(s) pendente(s) de coletas anteriores foram enviados." 'Green' }
}
else {
    Copy-Item -LiteralPath $pJson, $pTxt -Destination $PastaFila -Force -EA 0
    Escrever "  Entrega nao concluida - arquivos guardados na fila local." 'Yellow'
    Escrever "  Fila: $PastaFila" 'Gray'

    if ($SomenteBiblioteca) {
        $desktop = [Environment]::GetFolderPath('Desktop')
        Copy-Item -LiteralPath $pJson, $pTxt -Destination $desktop -Force -EA 0
        Escrever "" 'Gray'
        Escrever "  ATENCAO: nao foi possivel salvar na pasta de destino." 'Yellow'
        Escrever "  Os arquivos foram deixados na sua Area de Trabalho." 'Yellow'
        if ($EmailPara) {
            Escrever "  Por favor, envie-os por e-mail para $EmailPara" 'Yellow'
        } else {
            Escrever "  Por favor, encaminhe-os para $EquipeNome." 'Yellow'
        }
    }
}

if ($SomenteBiblioteca -and $entregue) {
    Remove-Item -LiteralPath $pJson, $pTxt -Force -EA 0
    Escrever "  Nenhuma copia local mantida." 'DarkGray'
}

if ($UploadUrl) {
    try {
        Invoke-RestMethod -Uri $UploadUrl -Method Post -Body $jsonTexto `
                          -ContentType 'application/json; charset=utf-8' -TimeoutSec 60 | Out-Null
        Escrever "  Enviado ao servidor com sucesso." 'Green'
    } catch { Escrever "  Falha no envio automatico: $($_.Exception.Message)" 'Yellow' }
}

if ($AbrirEmail) {
    try {
        $ol   = New-Object -ComObject Outlook.Application
        $mail = $ol.CreateItem(0)
        if ($EmailPara) { $mail.To = $EmailPara }
        $mail.Subject = "Inventario TI - $($inv.Equipamento.Hostname) - $($inv.Equipamento.NumeroSerie)"
        $mail.Body    = "Ola,`r`n`r`nSegue em anexo o inventario do meu equipamento, conforme solicitado pelo TI.`r`n`r`nEquipamento: $($inv.Equipamento.Fabricante) $($inv.Equipamento.Modelo)`r`nSerie: $($inv.Equipamento.NumeroSerie)`r`n`r`nAtenciosamente,`r`n$($inv.Usuario.NomeExibicao)"
        $mail.Attachments.Add($pTxt)  | Out-Null
        $mail.Attachments.Add($pJson) | Out-Null
        $mail.Display()
        Escrever "  Rascunho de e-mail aberto no Outlook - basta clicar em Enviar." 'Green'
    } catch {
        Escrever "  Nao foi possivel abrir o Outlook automaticamente." 'Yellow'
        if ($EmailPara) {
            Escrever "  Anexe manualmente os arquivos acima em um e-mail para $EmailPara" 'Yellow'
        } else {
            Escrever "  Envie manualmente os arquivos acima para $EquipeNome." 'Yellow'
        }
    }
}

if (-not $Silencioso) {
    Escrever ""
    Escrever "  Concluido. Pressione qualquer tecla para fechar." 'Cyan'
    if ($Host.UI.RawUI) { try { $null = $Host.UI.RawUI.ReadKey('NoEcho,IncludeKeyDown') } catch {} }
}
