# Exemplos para teste

JSONs de inventário **anonimizados e neutralizados**, usados como fixture do
painel e do consolidador. Nunca commitar dados reais (LGPD).

## Como gerar

Usar as ferramentas de `ferramentas\`, fora do `kit\`:

```
node ferramentas\anonimizar.js <pasta com os INV_*.json reais> exemplos
node ferramentas\gerar_sinteticos.js exemplos
```

O anonimizador remove também `Organizacao` e `Tenant` (trocando por
`EMPRESA TESTE`) e aborta sem gravar nada se detectar vazamento. Antes de
publicar/commitar, faça sempre uma varredura independente dos originais contra
as fixtures geradas.

## Onde há dado pessoal além dos campos de identidade

| Campo | O que pode conter |
|---|---|
| `Hardware.Volumes[].Rotulo` | rótulo da unidade do OneDrive, com e-mail |
| `Identidade.ContasOffice[].Tipo` | texto com e-mail da conta |
| `Identidade.ContasOneDrive[].Pasta` | caminho com nome do perfil do Windows |
| `Software.Lista[].Nome` | app instalado pelo navegador, com e-mail |
| `Usuario.PerfisLocais` | nome de perfil pessoal |
| `Seguranca.AdminsLocais[]` | administrador local com nome de pessoa |
| `Usuario.UsuarioLogado` | conta local após a barra |
| `Identidade.CacheWindows[]` | e-mails em cache |
| `Identidade.Organizacao` / `Rede.IngressoEntra.Tenant` | razão social/tenant da empresa |

Preservados de propósito apenas nomes genéricos do sistema (`Administrador`,
`WORKGROUP`, `NAO IDENTIFICADO`).

## Lote atual

**Anonimizados** (`INV_NOTE-TESTE-NN_TESTE000NN_<data>.json`): 11 arquivos, 10
equipamentos (com uma recoleta em `NOTE-TESTE-04`).

**Sintéticos** (`INV_SINT-*_SINTETICONN_<data>.json`): 12 arquivos, cada um uma
base mais **uma** alteração:

| Caso | Arquivo(s) | Esperado (modo padrão) |
|---|---|---|
| Máquina conforme | `SINT-CONFORME` | nenhuma pendência |
| Máquina conforme, coleta elevada | `SINT-CONF-ADM` | nenhuma pendência |
| Disco degradado | `SINT-DISCO` (`Saude = 'Warning'`) | ALTA `disco-saude` |
| Disco em falha | `SINT-UNHEALTHY` (`Saude = 'Unhealthy'`) | ALTA `disco-saude` |
| Volumes duplicados | `SINT-VOLDUP` (G: e H: duplicatas de C:) | nenhuma pendência |
| Ativação não lida | `SINT-ATIV-ND` (`Ativacao = 'N/D'`) | nenhuma pendência |
| Windows não licenciado | `SINT-NAOLIC` (`'Nao licenciado'`) | MEDIA `ativacao` |
| BitLocker desconhecido | `SINT-BL-UNKNOWN` (`Protecao = 'Unknown'`) | nenhuma pendência |
| Bateria degradada, inteiro | `SINT-BAT-INT` (`SaudePct = 65`) | MEDIA `bateria` |
| Bateria degradada, decimal | `SINT-BAT-DEC` (`SaudePct = 65.3`) | MEDIA `bateria` |
| TPM desabilitado | `SINT-TPM` (`TPMPresente = false`) | BAIXA `tpm` |
| Sem antivírus detectado | `SINT-SEM-AV` (`Antivirus = []`) | ALTA `sem-antivirus` |

Referência atual (23 arquivos, modo `antivirusObrigatorio` vazio): **22
equipamentos, 1 recoleta descartada, 24 pendências**, iguais no consolidador e
no painel.

O `ferramentas\testar_regras.ps1` valida também o modo com
`seguranca.antivirusObrigatorio` preenchido (usando um `config.json`
temporário).

## Cuidados

- Os nomes seguem o padrão `INV_*.json` (`.gitignore` ignora `INV_*.json` e abre
  exceção para `!exemplos/INV_*.json`).
- Em desenvolvimento local, sempre passar `-Pasta` e `-Saida` aos scripts.
