# Flutteryx

Editor visual offline para Windows que edita projetos Flutter direto no código.
A interface é quieta, quase preta e monocromática: o que o usuário constrói
aparece no canvas, e o editor fica fora do caminho. Este sistema vem do código
do app (`lib/app/theme.dart`, `lib/app/ui_kit.dart`) e do `DESIGN.md` do
repositório.

## Princípios

- **Quieto e monocromático.** Painéis, rail e barra superior usam o mesmo fundo
  (`bg`). Eles se separam por bordas de 1px (`border`), nunca por fundos
  diferentes.
- **Um único acento.** O ciano `accent` aparece só em seleção (contorno e
  etiqueta no canvas, ponto ativo, barra do rail), foco, links, progresso e
  valores escolhidos. Nunca em decoração nem em ícones.
- **Status só com status.** `success` (verde) significa "Salvo" ou ok,
  `warning` (âmbar) significa pendente e `error` (vermelho) significa erro.
  Nunca são decorativos.
- **Botão principal claro, não colorido.** O fundo é `text` e o texto é `bg`
  ("Executar", "Adicionar", "Salvar"). O secundário é transparente com borda
  `border-strong`. O terciário é só texto `text-secondary` ("+ Adicionar ação").
- **Ícones neutros.** Usam `text-secondary`, com 16px. As listas usam pontos em
  vez de ícones coloridos: círculo (`dot-page`) para página, quadrado
  (`dot-component`) para componente.
- **Mono para o que é código.** Caminhos, nomes de classe, tamanhos,
  contagens, zoom e atalhos ficam em `mono`.

## Cores

Dois temas, com a mesma estrutura: **Escuro** (padrão) e **Claro**. A troca é
feita só em Configurações. Leia sempre a cor pelo token: no app, isso é
`LoomColors.of(context)`, nunca uma constante fixa.

| Papel | Token |
|---|---|
| Janela, painéis, rail, barra superior | `bg` |
| Campos, cartões, segmentados, menus | `surface2` |
| Hover · selecionado · segmento ativo | `hover` · `selected` · `segment` |
| Separadores · borda de botão/popup | `border` · `border-strong` |
| Canvas e sua grade de pontos | `canvas` · `canvas-dot` (a cada `space-canvas-grid`) |
| Texto · destaque · secundário · rótulo · dica | `text` · `text-strong` · `text-secondary` · `text-muted` · `text-dim` |
| Seleção, foco, link | `accent` (texto sobre ele: `on-accent`) |

`text-dim` fica abaixo de 4.5:1 sobre `bg` nos dois temas (é assim no app). Use
esse token só para dicas e atalhos, nunca para texto que o usuário precisa ler.

## Tipografia

- **Interface:** `ui` (Segoe UI). Texto em 13px (`body`), controles em 12.5px
  (`control`), rótulos em 12px (`label`) e legendas em 11.5px (`caption`).
- **Títulos:** página com 22px/600 (`page-title`), painel e inspetor com
  14px/600 (`panel-title`), ambos com espaçamento entre letras levemente
  negativo.
- **Cabeçalho de seção:** 11px/500, MAIÚSCULAS, +0.44px, em `text-muted`
  (`section-header`). Nunca escreva o cabeçalho em minúsculas.
- **Mono:** `mono` (Cascadia Mono, com Consolas como alternativa), de 10.5 a
  12px.

Segoe UI e Cascadia Mono são fontes do Windows, então não há arquivo de fonte
neste sistema. Fora do Windows, a pilha usa `system-ui` e `monospace`.

## Forma e espaço

- **Raios:** `radius-segment` 6 · `radius-button` 7 · `radius-input` 8 ·
  `radius-group` 9 · `radius-dialog` 12. Nenhum elemento é totalmente
  arredondado, exceto pontos e interruptores.
- **Espaços:** os painéis têm padding `space-14`. As seções do inspetor usam
  14×16 (`space-14` × `space-16`), e os itens de lista, 7×10.
- **Medidas fixas:** barra superior `size-topbar` (48), rail `size-rail` (56)
  com itens `size-rail-item` (38×38), painel esquerdo `size-left-panel` (264),
  inspetor `size-inspector` (288), botões com no mínimo `size-control` (30),
  busca com `size-search` (32).
- **Sem sombras.** A profundidade vem das bordas.

## Layout do editor

- **Barra superior:** à esquerda, o logo, o projeto e o seletor de página, com
  desfazer e refazer. No centro, o grupo de dispositivos (segmentado) e o zoom.
  À direita, o status "Salvo", Build (secundário) e **Depurar** (principal,
  claro).
- **Rail:** só ícones, com tooltip. O item ativo tem fundo `selected` e uma
  barra `accent` de 2×18px à esquerda. As configurações ficam embaixo.
- **Painel esquerdo:** título "Construir" e `+`, abas segmentadas
  Páginas/Árvore/Adicionar, busca e seções com contagem.
- **Canvas:** fundo `canvas` com a grade de pontos. A página fica numa moldura
  com borda `border-strong`. A seleção é um contorno de 1px em `accent`, com
  etiqueta em mono. O tamanho e o zoom aparecem em mono no canto inferior
  esquerdo.
- **Inspetor:** título e subtítulo em mono (classe), seções em MAIÚSCULAS e
  cartões de ação (`LoomCard`).

## Iconografia

Material Icons, na versão outline sempre que existir. Tamanho de 16px (`size-icon`)
e cor neutra (`text-secondary`). O acento nunca vai em ícones. Um ícone
desativado usa `text-dim`.

## Logo

Um quadrado escuro (`bg`) com anel em `border-strong`. O traço longo é `text`,
o traço curto é `item` e o ponto é `accent`. Na barra superior do tema escuro,
o logo aparece num selo claro (fundo `text`, traços escuros e ponto ciano mais
escuro, `#1f8fa6`). Veja o grupo **Logos**. O logo é gerado por
`tool/make_icon.py`, então nunca o redesenhe à mão.

## Telas

O grupo **Screens** traz capturas reais do app, geradas por
`test/screenshot_test.dart`: o editor, a aba da IA nos dois temas, a tela
inicial, o editor de ações, o seletor de cores, as configurações e os
diálogos. Use essas capturas como referência de composição antes de desenhar
uma tela nova.

## Texto da interface

- **Português (pt-BR) é a língua de escrita.** Cada texto tem tradução em
  inglês, e o inglês é o padrão quando o Windows não está em português.
- **Frases curtas e diretas, em voz ativa.** O botão diz o que faz ("Salvar e
  aplicar", "Trocar imagem…").
- **Reticências quando o botão abre um diálogo ou seletor** ("Trocar
  imagem…", "Expressão…").
- **Notas em `caption` e `text-muted`, logo abaixo do controle** a que se
  referem.

## Fora desta versão

- **Componentes:** são representações estáticas em HTML e CSS dos widgets
  Flutter de `lib/app/ui_kit.dart`. Não há um bundle executável, porque o app é
  Flutter, não web.
- **Fontes:** não há arquivos de fonte (fontes de sistema do Windows).
- **Cores de sintaxe do editor de código:** ficam em `lib/app/code_theme.dart`
  e não foram trazidas.
