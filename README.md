# Kit de Inventário de Equipamentos

Coleta de inventário de estações e notebooks Windows, sem custo de licença, com
arquitetura *white-label* configurável via `kit/config.json`.
**Versão 2.0** · coletor v2.0 · perfil inicial: **A2GTI**

## Estrutura

```
kit/                            O que vai para a pasta publicada / SharePoint
  COLETAR_INVENTARIO.bat        Único arquivo que o usuário executa
  Inventario.ps1                Motor da coleta (somente leitura)
  Comum.ps1                     Biblioteca compartilhada (config, caminhos, entrega, AV)
  config.json                   Identidade, entrega, segurança, cores e logo
  DIAGNOSTICAR.bat              16 checagens de pré-requisito
  PREPARAR_Kit.bat              Remove a marca de arquivo baixado (MOTW)
  PAINEL/                       Ferramentas de TI (acesso restrito — LGPD)
    ATUALIZAR_Painel.bat        Gera e abre o painel já populado
    CONSOLIDAR_Inventario.bat   Planilha Excel (.xlsx) ou CSV + Entra ID
    Dashboard_Inventario.html   Modelo do painel (marca/cores/logo dinâmicos)
    Regras_Pendencia.json       Fonte única das regras de pendência
docs/                           Gerador do Playbook (.docx) lendo kit/config.json
exemplos/                       Fixtures anonimizados e sintéticos + esperado.json
ferramentas/                    Anonimizador, gerador de sintéticos e testes
verificar.ps1 / VERIFICAR.bat   Portão de qualidade — rodar após cada alteração
PUBLICAR.ps1 / PUBLICAR.bat     Release do kit para o destino (-Simular só lista)
CLAUDE.md                       Contexto técnico e restrições reais do projeto
```

## Personalização por empresa

Basta ajustar `kit/config.json` (e opcionalmente adicionar um arquivo de imagem
em `kit/` referenciado em `marca.logoArquivo`):

- `empresa`: nome, equipe, slug de exportação, responsável e e-mail de suporte
- `entrega`: `modo` (`onedrive` ou `pasta` SMB/local), biblioteca, marcador ou caminho
- `seguranca`: `antivirusObrigatorio` (vazio = exige qualquer antivírus ativo e atualizado) e `agentesEndpoint`
- `marca`: `logoArquivo` e `cores` (aplicadas ao painel HTML, ao Excel e ao playbook)

## Fluxo de trabalho

1. Alterar o que for necessário em `kit/`
2. Rodar `VERIFICAR.bat` (ou `verificar.ps1`)
3. Em desenvolvimento local, sempre passar `-Pasta` (ex.: `exemplos\`) e `-Saida` em `%TEMP%`
4. Incrementar `$inv.ColetaVersao` ao mexer em `kit/Inventario.ps1`
5. Publicar com `PUBLICAR.bat -Simular` (confere o plano) e depois `PUBLICAR.bat`; em seguida rodar `PREPARAR_Kit.bat` no destino

## O que o verificador checa

- Sintaxe de cada `.ps1` (`kit/`, `ferramentas/` e raiz) e compatibilidade com PS 5.1
- BOM UTF-8 presente nos `.ps1`
- `.bat` em ASCII puro com quebras CRLF
- Estrutura válida de `kit/config.json` e `kit/PAINEL/Regras_Pendencia.json`
- Sintaxe JavaScript do painel, de `ferramentas/` e de `docs/` via `node --check`
- Marcadores de injeção presentes em `Dashboard_Inventario.html`
- Todo `.ps1` executável invocado por um `.bat` (`Comum.ps1` é biblioteca auxiliar)
- Nenhum arquivo marcador duplicado
- Comportamento das regras via `ferramentas/testar_regras.ps1` (modo padrão e modo `antivirusObrigatorio`)
