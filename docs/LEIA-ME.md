# docs

Esta pasta contém o gerador automático do Playbook (`.docx`), alimentado
diretamente por `kit\config.json` (nome da empresa, equipe, modo de entrega,
regra de antivírus, cores e logo opcional).

## Gerar o .docx

Dentro desta pasta:

```
npm install
npm run gerar
```

Também é possível informar o caminho de saída manualmente:

```
node gerar_playbook.js C:\Temp\Playbook_Teste.docx
```

O script procura o logo em `kit\<marca.logoArquivo>` (se preenchido no
`config.json`) ou em `docs\logo.png`. Quando nenhum logo existe, gera o
cabeçalho com o nome da empresa em texto.

`node_modules\` fica fora do controle de versão (`.gitignore`); o
`package-lock.json` fixa a versão do `docx`.
