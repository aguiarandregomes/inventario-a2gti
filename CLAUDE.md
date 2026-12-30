# Kit de Inventário de Equipamentos

Kit *white-label* de coleta de inventário de notebooks e estações Windows, sem
custo de licença. **Versão 2.0** (coletor v2.0). Perfil inicial configurado em
`kit/config.json`: **A2GTI**.

---

## Como trabalhar neste projeto

**Sempre teste executando de verdade.** Rode `VERIFICAR.bat` na raiz do
repositório após qualquer alteração. Ele valida:
- Sintaxe PowerShell, **BOM UTF-8** e compatibilidade com **PS 5.1**
- Arquivos `.bat` em **ASCII puro com CRLF**
- Estrutura de `kit/config.json` e `kit/PAINEL/Regras_Pendencia.json`
- Sintaxe JS do painel (`Dashboard_Inventario.html`), `ferramentas/` e `docs/`
- Marcadores `/*__DADOS_INICIO__*/` e `/*__DADOS_FIM__*/`
- Pares `.ps1 / .bat` (`Comum.ps1` é biblioteca compartilhada)
- Unicidade do arquivo marcador
- Comportamento real via `ferramentas/testar_regras.ps1` (consolidador × painel
  × `exemplos/esperado.json`, em modo padrão e em modo `antivirusObrigatorio`)

### Em desenvolvimento local, sempre `-Pasta` e `-Saida`

Ao testar `Atualizar_Painel.ps1` ou `Consolidar_Inventario.ps1`, sempre passar
`-Pasta exemplos` e `-Saida` em `%TEMP%`, para não descobrir nem ler uma pasta
`LOG` de produção sincronizada no OneDrive.

**Não executar `kit/Inventario.ps1` diretamente na máquina de desenvolvimento**
se ela tiver uma pasta `LOG` de produção sincronizada.

---

## Restrições reais de ambiente (Windows)

- **PowerShell 5.1:** proibido usar `` `u{...} ``, `??`, `?.`,
  `ConvertFrom-Json -AsHashtable`, `ForEach-Object -Parallel` ou
  `-AsByteStream`.
- **BOM UTF-8 obrigatório em `.ps1`** (sem BOM, o PS 5.1 corrompe acentos).
- **ASCII puro + CRLF obrigatório em `.bat`**.
- **Mark of the Web (MOTW):** arquivos baixados pelo navegador disparam
  SmartScreen, Smart App Control e antivírus. Distribuir por sincronização (ou
  rodar `PREPARAR_Kit.bat` / `Unblock-File`). Não confundir com política de
  execução (contornada por `-ExecutionPolicy Bypass` nos `.bat`).
- **Sincronizar ≠ Adicionar atalho ao OneDrive:** `Comum.ps1`
  (`Get-RaizesOneDrive`) cobre ambos usando `$env:OneDriveCommercial`,
  `$env:OneDrive`, `HKCU:\Software\SyncEngines\Providers\OneDrive` e
  `HKCU:\Software\Microsoft\OneDrive\Accounts\Business1..4\Tenants`.
- **Multiusuário (sem `C:\Users\<nome>` fixo):** a coleta interativa grava fila
  e saída em `%LOCALAPPDATA%\<pastaLocal>\Inventario`, evitando conflito de
  permissão em PC compartilhado. Apenas tarefa agendada/SYSTEM usa
  `%ProgramData%\<pastaLocal>\Inventario` (e `Get-FilasInventario` drena ambas).

---

## Princípios

- **Não desativar controles de segurança** para viabilizar a ferramenta.
- **Nunca adivinhar destino de escrita:** ambiguidade ou ausência falha com
  lista de candidatos.
- **Campo não lido (`N/D`) ≠ campo com problema.**
- **Nada de `catch` silencioso em caminho crítico.**
- **LGPD:** o painel HTML e a planilha agregam dados pessoais de todo o parque.
  A pasta `PAINEL` deve ficar restrita ao TI; nunca gravar planilha em `LOG`.
- **Motor neutro + `kit/config.json`:** não espalhar nome de empresa, e-mail,
  cores, logo ou antivírus específico no código. Tudo vem de `kit/config.json`.

---

## Arquitetura

- **Raiz de `kit/` (usuário — permissão `Ler`):** `COLETAR_INVENTARIO.bat`,
  `Inventario.ps1`, `Comum.ps1`, `config.json`, `DIAGNOSTICAR.bat`,
  `Diagnostico_Ambiente.ps1`, `PREPARAR_Kit.bat`, `PREPARAR_Kit.ps1`.
- **`kit/LOG/` (caixa de entrada — `Contribuir`):** `_DESTINO_INVENTARIO.txt`
  + `INV_*.json` / `.txt`.
- **`kit/PAINEL/` (TI — `Sem acesso`):** `ATUALIZAR_Painel.bat` / `.ps1`,
  `Dashboard_Inventario.html`, `CONSOLIDAR_Inventario.bat` / `.ps1`,
  `Regras_Pendencia.json`, `PAINEL_Inventario.html` (gerado), `BKP/` (histórico).

### Modos de entrega (`config.json` → `entrega.modo`)
- `"onedrive"` (padrão): localiza pasta pelo marcador único ou nome único de
  biblioteca normalizado sem acentos.
- `"pasta"`: usa `entrega.caminho` (local ou compartilhamento SMB). Se
  inacessível, falha e enfileira localmente.

### Regra de antivírus/EDR (`config.json` → `seguranca.antivirusObrigatorio`)
- Vazio (`""`): exige qualquer antivírus com `Ativo = true` e
  `Atualizado = true` em `SecurityCenter2`.
- Preenchido com string ou array de nomes/aliases (ex.: `"Defender"`,
  `"Kaspersky"`, `["Kaspersky", "Bitdefender"]`): verifica presença de
  qualquer termo em `Seguranca.Antivirus[].Produto`,
  `Seguranca.AgentesEndpoint[]` ou `Software.Lista[].Nome`, ajustando
  automaticamente o KPI do painel, o Excel e o diagnóstico.
- `Antivirus Instalados` exibe todos os antivírus detectados no equipamento com
  seu estado (ativo/inativo e desatualizado) no relatório `.txt`, diagnóstico,
  painel HTML (com filtro `#fAv` e busca) e planilha/CSV.

---

## Armadilhas já corrigidas (não reintroduzir)

- `Get-CimInstance` emite erro não-terminante → usar `Get-Safe`.
- `ReleaseType` também existe em Office/M365 → excluir apenas updates/hotfixes.
- `AdminsLocais` resolvido pelo SID `S-1-5-32-544`, independente do idioma.
- Volumes duplicados (`subst`/links) deduplicados por `VolumeSerialNumber`.
- `AgentesEndpoint` deve ser avaliado **depois** da coleta de `$software`.
- `OneDrivePessoal` só é preenchido quando `UserEmail` real existe.
- Deduplicação de software em `Inventario.ps1` usa `Nome, Versao -Unique` para
  não esconder versões/arquiteturas distintas com mesmo `DisplayName`.
- `JSON.parse` no painel deve recortar entre `/*__DADOS_INICIO__*/` e
  `/*__DADOS_FIM__*/`.
- No PS 5.1, `-is [double]` falha para números de `ConvertFrom-Json` → usar
  `ConvertTo-NumeroSeguro`.
- `StartsWith` de subcaminho sempre via `Test-Subcaminho` (evita erro com `\`
  no final).
- Falhas em `Atualizar_Painel.ps1` (inclusive falta/erro em `config.json` ou
  `Regras_Pendencia.json`) passam sempre por `Sair-SemPainel` (`exit 1`).
- Cabeçalho do Excel lê `marca.cores.primaria` do `config.json`, e destaque de
  severidade `ALTA` localiza a coluna `Severidade` pelo nome.
