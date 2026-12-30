'use strict';
const fs = require('fs');
const path = require('path');
const {
  Document, Packer, Paragraph, TextRun, ImageRun, Table, TableRow, TableCell,
  AlignmentType, HeadingLevel, WidthType, ShadingType, BorderStyle,
  LevelFormat, Footer, PageNumber
} = require('docx');

const KIT_DIR = path.join(__dirname, '..', 'kit');
const CFG_PATH = path.join(KIT_DIR, 'config.json');
const cfg = JSON.parse(fs.readFileSync(CFG_PATH, 'utf8').replace(/^\uFEFF/, ''));

const hex = (v, def) => String(v || def).replace(/^#/, '').toUpperCase();
const EMPRESA   = cfg.empresa.nome || 'Empresa';
const EQUIPE    = cfg.empresa.equipe || ('TI ' + EMPRESA);
const RESP      = cfg.empresa.responsavel || EQUIPE;
const SLUG      = String(cfg.empresa.slug || EMPRESA).replace(/[^A-Za-z0-9_-]/g, '') || 'Inventario';
const PRODUTO   = cfg.produto.nome || 'Inventário de Equipamentos';
const PASTA_LOC = cfg.produto.pastaLocal || 'InventarioTI';
const MODO_ENT  = cfg.entrega.modo || 'onedrive';
const BIB       = cfg.entrega.biblioteca || 'INVENTARIO';
const MARCADOR  = cfg.entrega.marcador || '_DESTINO_INVENTARIO.txt';
const AV_OBRIG  = (cfg.seguranca && cfg.seguranca.antivirusObrigatorio) ? String(cfg.seguranca.antivirusObrigatorio).trim() : '';

const COR_PRIM  = hex(cfg.marca && cfg.marca.cores && cfg.marca.cores.primaria, '071D59');
const COR_SEC   = hex(cfg.marca && cfg.marca.cores && cfg.marca.cores.secundaria, '103E9C');
const COR_DEST  = hex(cfg.marca && cfg.marca.cores && cfg.marca.cores.destaque, '0BC5EC');
const CINZA     = '555555';
const LABELBG   = 'E7E8ED';
const ZEBRA     = 'F5F5F5';
const W         = 9638;

const SAIDA_ARQ = process.argv[2] || path.join(__dirname, `Playbook_Inventario_${SLUG}_v2.0.docx`);

// logo opcional: prioriza docs\logo.png (com fundo adequado ao papel branco)
// e usa kit\<marca.logoArquivo> como fallback
let LOGO = null;
const candLogo = [path.join(__dirname, 'logo.png')];
if (cfg.marca && cfg.marca.logoArquivo) {
  candLogo.push(path.isAbsolute(cfg.marca.logoArquivo)
    ? cfg.marca.logoArquivo
    : path.join(KIT_DIR, cfg.marca.logoArquivo));
}
for (const c of candLogo) {
  if (fs.existsSync(c)) { LOGO = c; break; }
}

function getPngSize(buf) {
  if (buf && buf.length >= 24 && buf.readUInt32BE(0) === 0x89504E47) {
    return { w: buf.readUInt32BE(16), h: buf.readUInt32BE(20) };
  }
  return { w: 280, h: 100 };
}

const P = (t, o = {}) => new Paragraph({
  alignment: o.align, spacing: { before: o.before ?? 0, after: o.after ?? 100 }, keepNext: o.keepNext,
  children: [new TextRun({ text: t, bold: o.bold, italics: o.italics, size: o.size ?? 21, color: o.color })]
});
const PR = (runs, o = {}) => new Paragraph({
  alignment: o.align, spacing: { before: o.before ?? 0, after: o.after ?? 100 },
  children: runs.map(r => new TextRun({ text: r.t, bold: r.b, italics: r.i, size: r.size ?? 21, color: r.c, font: r.font }))
});
let secN = 0;
const H = (t, n = true) => new Paragraph({
  heading: HeadingLevel.HEADING_1, keepNext: true, spacing: { before: 320, after: 140 },
  children: [new TextRun({ text: n ? `${++secN}. ${t}` : t, bold: true, size: 24, color: COR_PRIM })]
});
const SUB = t => new Paragraph({
  heading: HeadingLevel.HEADING_2, keepNext: true, spacing: { before: 200, after: 100 },
  children: [new TextRun({ text: t, bold: true, size: 21, color: COR_SEC })]
});
const BULL = (rot, txt) => new Paragraph({
  numbering: { reference: 'lista', level: 0 }, spacing: { after: 70 },
  children: rot
    ? [new TextRun({ text: rot + ': ', bold: true, size: 21 }), new TextRun({ text: txt, size: 21 })]
    : [new TextRun({ text: txt, size: 21 })]
});
const MONO = t => new Paragraph({
  spacing: { before: 60, after: 90 }, shading: { type: ShadingType.CLEAR, fill: 'F2F3F5' },
  indent: { left: 170, right: 170 },
  children: [new TextRun({ text: t, font: 'Consolas', size: 18 })]
});
const cel = (c, l, o = {}) => new TableCell({
  width: { size: l, type: WidthType.DXA },
  shading: { type: ShadingType.CLEAR, fill: o.fill ?? 'FFFFFF' },
  margins: { top: 70, bottom: 70, left: 110, right: 110 }, verticalAlign: 'center',
  children: (Array.isArray(c) ? c : [c]).map(t => typeof t === 'string'
    ? new Paragraph({
        spacing: { after: 0 }, alignment: o.align,
        children: [new TextRun({ text: t, bold: o.bold, size: o.size ?? 20, color: o.color, font: o.font })]
      })
    : t)
});
const TAB = (cab, lin, larg, op = {}) => new Table({
  width: { size: W, type: WidthType.DXA }, columnWidths: larg,
  rows: [
    new TableRow({
      tableHeader: true, cantSplit: true,
      children: cab.map((c, i) => cel(c, larg[i], { fill: COR_PRIM, bold: true, color: 'FFFFFF', size: 19 }))
    }),
    ...lin.map((ln, r) => new TableRow({
      cantSplit: true,
      children: ln.map((c, i) => cel(c, larg[i], {
        fill: r % 2 ? ZEBRA : 'FFFFFF', bold: i === 0 && op.primeiraNegrito,
        font: op.monoCols && op.monoCols.includes(i) ? 'Consolas' : undefined,
        size: op.monoCols && op.monoCols.includes(i) ? 18 : 20
      }))
    }))
  ]
});
const META = pares => new Table({
  width: { size: W, type: WidthType.DXA }, columnWidths: [2600, 7038],
  rows: pares.map(([k, v]) => new TableRow({
    cantSplit: true,
    children: [cel(k, 2600, { fill: LABELBG, bold: true }), cel(v, 7038)]
  }))
});
const REGRA = () => new Paragraph({
  spacing: { before: 40, after: 140 },
  border: { bottom: { style: BorderStyle.SINGLE, size: 6, color: COR_DEST } },
  children: [new TextRun({ text: '', size: 2 })]
});

const f = [];
const dataHoje = new Date().toLocaleDateString('pt-BR');

if (LOGO) {
  const logoBuf = fs.readFileSync(LOGO);
  const { w, h } = getPngSize(logoBuf);
  let width = 280;
  let height = Math.round(width * h / w);
  if (height > 140) {
    height = 140;
    width = Math.round(height * w / h);
  }
  f.push(new Paragraph({
    alignment: AlignmentType.CENTER, spacing: { after: 160 },
    children: [new ImageRun({ type: 'png', data: logoBuf, transformation: { width, height } })]
  }));
} else {
  f.push(P(EMPRESA.toUpperCase(), { align: AlignmentType.CENTER, bold: true, size: 28, color: COR_PRIM, after: 80 }));
}
f.push(P(`PLAYBOOK — ${PRODUTO.toUpperCase()}`, { align: AlignmentType.CENTER, bold: true, size: 32, after: 60 }));
f.push(P('Coleta e gestão de inventário de notebooks e estações Windows',
  { align: AlignmentType.CENTER, bold: true, size: 24, color: COR_SEC, after: 60 }));
f.push(P(`Versão 2.0  |  ${dataHoje}  |  ${EQUIPE}`,
  { align: AlignmentType.CENTER, size: 21, color: CINZA, after: 260 }));

f.push(META([
  ['Versão', '2.0 — arquitetura white-label configurável via config.json'],
  ['Empresa / Equipe', `${EMPRESA} — ${EQUIPE}`],
  ['Responsável', RESP],
  ['Modo de entrega', MODO_ENT === 'pasta' ? `Pasta configurada (${cfg.entrega.caminho || 'definir no config.json'})` : `SharePoint / OneDrive (${BIB})`],
  ['Marcador de destino', MARCADOR],
  ['Coletor', 'Inventario.ps1 v2.0 + Comum.ps1 + config.json'],
  ['Pasta local (coleta)', `%LOCALAPPDATA%\\${PASTA_LOC}\\Inventario`],
  ['Custo de licença', 'Nenhum']
]));
f.push(P('', { after: 200 }));

f.push(H('Objetivo e escopo'));
f.push(P(`Levantar, sem custo de licença, quais equipamentos existem no parque da ${EMPRESA}, quem os utiliza e qual a configuração de hardware, software e segurança de cada estação Windows.`));
f.push(SUB('Dentro do escopo atual'));
f.push(BULL(null, 'Coleta pontual, somente leitura, executada em menos de um minuto'));
f.push(BULL(null, 'Identificação do equipamento, usuário real (contas corporativas) e postura básica de segurança'));
f.push(BULL(null, 'Entrega automática via OneDrive/SharePoint ou pasta de rede (SMB) configurada no config.json'));
f.push(BULL(null, 'Painel visual HTML standalone (com marca, cores e logo configuráveis) e planilha Excel'));
f.push(BULL(null, 'Reconciliação opcional com export CSV do Entra ID'));
f.push(SUB('Fora do escopo atual'));
f.push(BULL(null, 'Não há agente residente rodando em segundo plano'));
f.push(BULL(null, 'Não há acesso remoto nem distribuição de patches'));
f.push(BULL(null, 'Não altera nenhuma configuração do equipamento'));

f.push(H('Como funciona'));
f.push(TAB(['Etapa', 'Onde', 'O que acontece'], [
  ['1. Configuração', 'TI', 'Ajustar kit\\config.json (nome da empresa, modo de entrega, antivírus obrigatório, cores e logo)'],
  ['2. Preparação', 'TI', 'Publicar o kit e executar PREPARAR_Kit.bat para remover a marca de arquivo baixado'],
  ['3. Execução', 'Usuário', 'Duplo clique em COLETAR_INVENTARIO.bat direto da pasta compartilhada/sincronizada'],
  ['4. Entrega', 'Automática', 'Localiza o destino (marcador ou caminho SMB) e grava INV_<host>_<serie>_<data>.json e .txt'],
  ['5. Visualização', 'TI', 'Duplo clique em ATUALIZAR_Painel.bat: gera e abre o painel já populado'],
  ['6. Consolidação', 'TI', 'Duplo clique em CONSOLIDAR_Inventario.bat: gera Excel (.xlsx) ou CSVs']
], [1900, 1300, 6438], { primeiraNegrito: true }));

f.push(H('Estrutura do kit e permissões'));
f.push(TAB(['Pasta', 'Conteúdo', 'Permissão do usuário'], [
  [BIB, 'COLETAR_INVENTARIO.bat, Inventario.ps1, Comum.ps1, config.json e diagnóstico', 'Ler'],
  [`${BIB} › LOG`, `${MARCADOR} e resultados recebidos`, 'Contribuir'],
  [`${BIB} › PAINEL`, 'Painel HTML, consolidador, Regras_Pendencia.json e BKP\\', 'Sem acesso (LGPD)']
], [2400, 4438, 2800], { primeiraNegrito: true }));
f.push(PR([{ t: 'Atenção (LGPD): ', b: true }, { t: 'o painel e a planilha reúnem dados pessoais de todo o parque (nome e e-mail). A pasta PAINEL deve ter acesso restrito à equipe de TI.' }], { before: 100 }));

f.push(H('Compatibilidade multiusuário no Windows'));
f.push(P(`O kit não depende de caminhos fixos com nome de usuário. Na coleta interativa, fila offline e saída temporária ficam em %LOCALAPPDATA%\\${PASTA_LOC}\\Inventario, evitando conflitos de permissão entre perfis em equipamentos compartilhados.`));
f.push(P('No modo de tarefa agendada/sistema, usa-se %ProgramData% (com fallback para %LOCALAPPDATA%), drenando automaticamente filas de ambos os locais quando a entrega volta a funcionar.'));
f.push(P('A descoberta do OneDrive/SharePoint percorre variáveis de ambiente, HKCU:\\Software\\SyncEngines\\Providers\\OneDrive e contas Business1..4 no registro, cobrindo tanto "Sincronizar" quanto "Adicionar atalho ao OneDrive".'));

f.push(H('Regras de pendência'));
f.push(P('Fonte única em PAINEL\\Regras_Pendencia.json (obrigatório ao lado do painel e do consolidador). Campo não lido (N/D) nunca gera pendência.'));
f.push(TAB(['Severidade', 'Condição'], [
  ['Alta', AV_OBRIG ? `Antivírus/EDR obrigatório ausente (${AV_OBRIG})` : 'Nenhum antivírus ativo e atualizado no SecurityCenter2'],
  ['Alta', 'BitLocker desativado (Off / Unprotected) no volume C:'],
  ['Alta', 'Saúde do disco diferente de Healthy'],
  ['Alta', 'Mais de 60 dias sem atualização do Windows'],
  ['Média', 'Menos de 15% de espaço livre em C:'],
  ['Média', 'Saúde da bateria abaixo de 70%'],
  ['Média', 'Menos de 8 GB de memória RAM'],
  ['Média', 'Windows não ativado'],
  ['Média', 'Usuário não identificado'],
  ['Média', 'OneDrive pessoal conectado com e-mail (@)'],
  ['Baixa', 'Mais de 30 dias sem reinício completo'],
  ['Baixa', 'TPM ausente ou desabilitado']
], [1700, 7938], { primeiraNegrito: true }));

f.push(H('Personalização por cliente (config.json)'));
f.push(P('Para implantar em uma nova empresa sem alterar código:'));
f.push(BULL('Identidade', 'empresa.nome, empresa.equipe, empresa.slug, empresa.responsavel e empresa.emailSuporte'));
f.push(BULL('Entrega', 'entrega.modo ("onedrive" ou "pasta"), biblioteca, marcador e caminho SMB'));
f.push(BULL('Segurança', 'seguranca.antivirusObrigatorio (vazio = genérico) e lista agentesEndpoint'));
f.push(BULL('Marca', 'marca.logoArquivo (PNG/JPG/SVG/WEBP dentro de kit\\) e marca.cores'));

f.push(H('Arquivos do kit'));
f.push(TAB(['Arquivo', 'Função'], [
  ['COLETAR_INVENTARIO.bat', 'Launcher executado pelo usuário'],
  ['Inventario.ps1', 'Motor da coleta (v2.0, somente leitura)'],
  ['Comum.ps1', 'Biblioteca compartilhada (config, caminhos, OneDrive/SMB, antivírus)'],
  ['config.json', 'Configuração centralizada de empresa, entrega, segurança e marca'],
  ['DIAGNOSTICAR.bat / Diagnostico_Ambiente.ps1', '16 checagens de pré-requisito com veredito'],
  ['PREPARAR_Kit.bat / PREPARAR_Kit.ps1', 'Remove Mark of the Web e checa Smart App Control'],
  ['PAINEL\\ATUALIZAR_Painel.bat / .ps1', 'Injeta dados, regras e marca no template HTML'],
  ['PAINEL\\Dashboard_Inventario.html', 'Modelo do painel visual'],
  ['PAINEL\\CONSOLIDAR_Inventario.bat / .ps1', 'Planilha Excel / CSV + reconciliação Entra ID'],
  ['PAINEL\\Regras_Pendencia.json', 'Fonte única das regras de pendência']
], [3800, 5838], { primeiraNegrito: true, monoCols: [0] }));

f.push(REGRA());
f.push(P(`Documento gerado automaticamente a partir de kit\\config.json — ${EQUIPE}.`,
  { size: 18, color: CINZA, italics: true }));

const doc = new Document({
  numbering: {
    config: [{
      reference: 'lista', levels: [{
        level: 0, format: LevelFormat.BULLET, text: '\u2022',
        alignment: AlignmentType.LEFT, style: { paragraph: { indent: { left: 400, hanging: 200 } } }
      }]
    }]
  },
  styles: { default: { document: { run: { font: 'Calibri', size: 21 } } } },
  sections: [{
    properties: {
      page: {
        size: { width: 11906, height: 16838 },
        margin: { top: 1134, bottom: 1134, left: 1134, right: 1134 }
      }
    },
    footers: {
      default: new Footer({
        children: [new Paragraph({
          alignment: AlignmentType.CENTER,
          children: [new TextRun({ children: [`Playbook de Inventário v2.0 — ${EQUIPE}  |  `, PageNumber.CURRENT], size: 16, color: CINZA })]
        })]
      })
    },
    children: f
  }]
});

Packer.toBuffer(doc).then(b => {
  fs.writeFileSync(SAIDA_ARQ, b);
  console.log('gerado:', SAIDA_ARQ);
});
