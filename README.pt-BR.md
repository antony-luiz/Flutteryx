<div align="center">

<a href="https://antonyluiz.dev/flutteryx/pt"><img src="docs/github/logo.svg" width="88" height="88" alt="Logo do Flutteryx"></a>

# Flutteryx

**Você desenha. O Flutteryx escreve.**<br>
Editor visual grátis e de código aberto para criar apps Flutter no Windows. Tudo vira código Dart de verdade no seu projeto.

[**Download**](https://antonyluiz.dev/flutteryx/pt/download) · [**Site**](https://antonyluiz.dev/flutteryx/pt) · [**Documentação**](https://antonyluiz.dev/flutteryx/pt/docs) · [**Suporte**](https://antonyluiz.dev/flutteryx/pt/suporte) · [English](README.md)

[![Licença: MIT](https://img.shields.io/badge/licen%C3%A7a-MIT-51cade?style=flat-square)](LICENSE)
[![Plataforma](https://img.shields.io/badge/plataforma-Windows%2010%20%7C%2011-24262b?style=flat-square)](https://antonyluiz.dev/flutteryx/pt/download)
[![Flutter](https://img.shields.io/badge/feito%20com-Flutter-24262b?style=flat-square&logo=flutter)](https://flutter.dev)
[![Site](https://img.shields.io/badge/site-antonyluiz.dev%2Fflutteryx-24262b?style=flat-square)](https://antonyluiz.dev/flutteryx/pt)

<img src="docs/media/preview-en.gif" alt="Arrastando um botão para a página, editando e vendo no celular, tablet e computador" width="820">

<a href="docs/media/flutteryx-intro-en.mp4"><img src="docs/media/video-poster-en.png" alt="Assista ao vídeo de apresentação do Flutteryx (1:11, em inglês)" width="560"></a><br>
<sub>▶ <a href="docs/media/flutteryx-intro-en.mp4">Assista ao vídeo de apresentação (1:11, em inglês)</a></sub>

</div>

## O que é o Flutteryx?

O **Flutteryx** é um editor visual para criar apps **Flutter**, instalado no computador (Windows 10/11, 64 bits). Você monta as telas arrastando widgets, ajusta tudo num painel de propriedades e cria o comportamento do app com ações em blocos, sem programar.

A diferença: **tudo vira código Dart de verdade, gravado nos próprios arquivos do projeto.** Não há arquivo de projeto paralelo nem nuvem, e o projeto continua abrindo normalmente no VS Code e no Android Studio. Ele também abre projetos Flutter comuns, inclusive os exportados do FlutterFlow.

Do primeiro widget até o app no ar, tudo acontece no Flutteryx: montar telas, ligar dados, testar o app rodando dentro do editor, pedir ajuda à IA, gerar o APK e publicar o site em um clique.

O Flutteryx é **grátis e de código aberto**, sob a [licença MIT](LICENSE): sem conta, sem teste e sem mensalidade.

## Destaques

### Editor visual que escreve código de verdade
Arraste widgets, edite propriedades e veja o resultado na hora, num celular, tablet ou computador. Cada mudança é uma alteração pequena e precisa no arquivo `.dart`.

<img src="docs/github/screenshots/pt/01-editor-visual.png" alt="Editor visual do Flutteryx com árvore de widgets, prévia no celular e painel de propriedades" width="900">

### Ações em blocos, sem programar
Navegar, mostrar mensagens, gravar dados, chamar APIs, condições se/senão, ações em paralelo e periódicas, num fluxo visual.

<img src="docs/github/screenshots/pt/08-fluxo-de-acoes.png" alt="Fluxo de ações em blocos" width="900">

### Teste o app sem sair do editor
Clique e digite na própria tela para testar as ações, ou rode o app de verdade numa moldura de celular, vendo erros e mudanças de estado ao lado.

<img src="docs/github/screenshots/pt/10-depurar.png" alt="Aba Depurar rodando o app dentro do editor" width="900">

### Dados prontos para usar
Banco local offline (Hive ou SQLite), Supabase, Firebase e chamadas de API, com login e tabelas criados pelo editor.

<img src="docs/github/screenshots/pt/12-banco-local.png" alt="Banco local offline com Hive ou SQLite" width="900">

### Do editor para o mundo
Publique o site no Firebase Hosting, Netlify ou Vercel em um clique, gere APK e App Bundle e crie links diretos para abrir páginas do app.

<img src="docs/github/screenshots/pt/18-publicar.png" alt="Publicar em um clique no Firebase Hosting, Netlify ou Vercel" width="900">

### IA que conhece o seu projeto
Peça uma tela ou uma correção ao Claude Code, Codex, Gemini ou OpenRouter dentro do editor e aprove cada mudança antes de aplicar.

<img src="docs/github/screenshots/pt/11-assistente-de-ia.png" alt="Assistente de IA dentro do editor" width="900">

## Recursos

- **Editor visual**: prévia em celular, tablet, computador ou tamanho livre, zoom e prévia no modo escuro; árvore de widgets; propriedades por seção; edição de texto direto na tela.
- **Mais de 40 widgets completos**: botão, campo de texto com validação, lista, grade, tabela, calendário, gráfico, carrossel, abas, lista suspensa, chips, código PIN, vídeo, mapa, leitor de QR, assinatura e mais.
- **Nova página** em branco, a partir de um modelo, importada do Figma, a partir de uma imagem ou descrita para a IA.
- **Mais de 40 blocos de ação**: navegação, estado do app e da página, diálogos, formulários, aparelho, dados, notificações, login e tempo.
- **Testar e depurar**: rode o app de verdade dentro do editor, no Chrome, numa janela do Windows, num celular Android ou emulador; erros explicados e revisão de acessibilidade.
- **Dados e estado**: estado do app, estado da página, tipos de dados próprios, Hive/SQLite, Supabase, Firebase e chamadas de API.
- **Design**: tema claro e escuro, Google Fonts, Material 3, ícone do app, tela de carregamento e animações de página.
- **Configurar e publicar**: plataformas (Android, iOS, Web, Windows, macOS, Linux), publicação web em um clique, links diretos, idiomas, permissões, notificações push, APK e App Bundle.
- **Projetos e segurança**: 5 modelos de app prontos, versões diárias do projeto, envio para o GitHub, desfazer e backup antes de cada gravação. O Flutteryx instala o Flutter por você.

Veja cada recurso passo a passo na **[documentação](https://antonyluiz.dev/flutteryx/pt/docs)**.

## Por que o Flutteryx

| | |
|---|---|
| **O código é seu** | Código Flutter limpo, nos seus arquivos. Pare de usar o Flutteryx quando quiser. |
| **Funciona offline** | Internet só para baixar ferramentas, publicar e usar a IA. |
| **Nunca quebra o projeto** | Edição que geraria código inválido é recusada. Desfazer, backup automático e versões salvas. |
| **Grátis e aberto** | Licença MIT. Use, mude e compartilhe. |

## Como começar

1. **Baixe** o instalador em **[antonyluiz.dev/flutteryx/pt/download](https://antonyluiz.dev/flutteryx/pt/download)** (Windows 10 ou 11, 64 bits).
2. Abra o arquivo. Se aparecer "O Windows protegeu o computador", clique em **Mais informações** › **Executar assim mesmo**.
3. Na primeira abertura, o Flutteryx instala o Flutter e as ferramentas que você escolher.
4. Crie um projeto a partir de um modelo ou abra o seu projeto Flutter.

<img src="docs/github/screenshots/pt/25-novo-projeto.png" alt="Novo projeto a partir de um modelo" width="900">

## Compilar a partir do código

**Requisitos**

- Windows 10/11, 64 bits.
- [Flutter](https://docs.flutter.dev/get-started/install/windows) **3.47.9** (a versão com que o Flutteryx é compilado e testado), no `PATH`.
- Visual Studio 2022 com **Desenvolvimento para desktop com C++**.
- Só para o instalador: [Inno Setup 6](https://jrsoftware.org/isinfo.php).

**Rodar**

```powershell
flutter pub get
flutter run -d windows
```

**Testar**

```powershell
flutter analyze
flutter test --exclude-tags "cli,perf,screenshot"
```

**Gerar o instalador**

```powershell
powershell -File tool/build_installer.ps1
```

O instalador fica em `build\installer\Flutteryx-Setup-<versão>.exe`.

### Pastas do projeto

| Pasta | O que tem |
|---|---|
| `lib/core/` | Parser, edições cirúrgicas no código, codecs, interpretador da prévia, modelos de projeto, Flutter CLI e ferramentas |
| `lib/features/` | Telas do editor: canvas, árvore, propriedades, ações, storyboard, dados, depurar, IA, configurações |
| `lib/app/` | Tema, componentes, ícones e traduções (`i18n.dart`, `i18n_en.dart`) |
| `bin/flutteryx_check.dart` | `flutteryx-check`, o verificador de projetos pela linha de comando |
| `assets/templates/` | Os modelos de app prontos |
| `test/` | Testes de unidade, de widgets e de capturas, com projetos de exemplo em `test/fixtures` |
| `tool/` | Scripts de compilação, ícone e manutenção |

Mais detalhes técnicos (arquitetura, App State, requisitos) em [docs/DESENVOLVIMENTO.md](docs/DESENVOLVIMENTO.md).

### Como contribuir

Issues e pull requests são bem-vindos. Antes de mudar o código, leia:

- [AGENTS.md](AGENTS.md): as regras que toda mudança segue (vale também para assistentes de IA).
- [DESIGN.md](DESIGN.md): cores, componentes, ícones e animações da interface.
- [DECISIONS.md](DECISIONS.md): por que as coisas são como são.

A interface é escrita em português dentro de `tr('…')`, com o texto em inglês em `lib/app/i18n_en.dart`; o `test/i18n_test.dart` falha se faltar uma tradução.

## Perguntas frequentes

**Preciso saber programar?** Não para montar telas e ações: tudo é visual. Se você programa, o código fica à vista e editável.

**Meu projeto fica preso ao Flutteryx?** Não. É código Flutter comum.

**Consigo testar o app sem celular?** Sim. O app roda dentro do editor, numa moldura de celular ou de computador.

**Funciona no Mac ou Linux?** O Flutteryx é só para Windows, mas os apps que você cria podem ser para Android, iOS, Web, Windows, macOS e Linux.

## Créditos

Criado por **Antony Luiz** · [antonyluiz.dev](https://antonyluiz.dev)

## Licença

[MIT](LICENSE) © 2026 Antony Luiz

---

<sub>O Flutteryx é um projeto independente. Não é afiliado, patrocinado nem aprovado pelo Google LLC nem pela FlutterFlow, Inc. Flutter é marca do Google LLC e FlutterFlow é marca dos seus titulares; os nomes aparecem apenas para indicar compatibilidade.</sub>
