<div align="center">

<a href="https://antonyluiz.dev/flutteryx"><img src="docs/github/logo.svg" width="88" height="88" alt="Flutteryx logo"></a>

# Flutteryx

**You design. Flutteryx writes.**<br>
A free, open-source visual editor for building Flutter apps on Windows. Everything becomes real Dart code in your project.

[**Download**](https://antonyluiz.dev/flutteryx/download) · [**Website**](https://antonyluiz.dev/flutteryx) · [**Documentation**](https://antonyluiz.dev/flutteryx/docs) · [**Support**](https://antonyluiz.dev/flutteryx/support) · [Português](README.pt-BR.md)

[![License: MIT](https://img.shields.io/badge/license-MIT-51cade?style=flat-square)](LICENSE)
[![Platform](https://img.shields.io/badge/platform-Windows%2010%20%7C%2011-24262b?style=flat-square)](https://antonyluiz.dev/flutteryx/download)
[![Flutter](https://img.shields.io/badge/built%20with-Flutter-24262b?style=flat-square&logo=flutter)](https://flutter.dev)
[![Website](https://img.shields.io/badge/website-antonyluiz.dev%2Fflutteryx-24262b?style=flat-square)](https://antonyluiz.dev/flutteryx)

<img src="docs/media/preview-en.gif" alt="Dragging a button onto the page, editing it and previewing on phone, tablet and desktop" width="820">

<a href="docs/media/flutteryx-intro-en.mp4"><img src="docs/media/video-poster-en.png" alt="Watch the Flutteryx introduction video (1:11)" width="560"></a><br>
<sub>▶ <a href="docs/media/flutteryx-intro-en.mp4">Watch the introduction video (1:11)</a></sub>

</div>

## What is Flutteryx?

**Flutteryx** is a visual editor for creating **Flutter** apps, installed on your computer (Windows 10/11, 64-bit). You build screens by dragging widgets, adjust everything in a properties panel and create the app's behavior with action blocks, without coding.

The difference: **every change becomes real Dart code, written into your project's own files.** There is no parallel project file and no cloud, and the project keeps opening normally in VS Code and Android Studio. It also opens regular Flutter projects, including those exported from FlutterFlow.

From the first widget to the app online, everything happens in Flutteryx: build screens, connect data, test the app running inside the editor, ask the AI for help, build the APK and publish the site in one click.

Flutteryx is **free and open source** under the [MIT license](LICENSE): no account, no trial, no subscription.

## Highlights

### Visual editor that writes real code
Drag widgets, edit properties and see the result instantly on a phone, tablet or desktop. Each change is a small, precise edit to the `.dart` file.

<img src="docs/github/screenshots/en/01-editor-visual.png" alt="Flutteryx visual editor with widget tree, phone preview and properties panel" width="900">

### Block-based actions, no coding
Navigate, show messages, save data, call APIs, if/else conditions, parallel and periodic actions, in a visual flow.

<img src="docs/github/screenshots/en/08-fluxo-de-acoes.png" alt="Action flow in blocks" width="900">

### Test the app without leaving the editor
Click and type on the canvas to test your actions, or run the real app in a phone frame, with errors and state changes alongside.

<img src="docs/github/screenshots/en/10-depurar.png" alt="Debug tab running the app inside the editor" width="900">

### Data ready to use
Offline local database (Hive or SQLite), Supabase, Firebase and API calls, with login and tables created by the editor.

<img src="docs/github/screenshots/en/12-banco-local.png" alt="Offline local database with Hive or SQLite" width="900">

### From the editor to the world
Publish your site to Firebase Hosting, Netlify or Vercel in one click, build APK and App Bundle, and create direct links that open pages of your app.

<img src="docs/github/screenshots/en/18-publicar.png" alt="One-click publishing to Firebase Hosting, Netlify or Vercel" width="900">

### AI that knows your project
Ask Claude Code, Codex, Gemini or OpenRouter for a screen or a fix inside the editor, and approve each change before it's applied.

<img src="docs/github/screenshots/en/11-assistente-de-ia.png" alt="AI assistant inside the editor" width="900">

## Features

- **Visual editor**: canvas with phone, tablet, desktop or free-size preview, zoom and dark mode preview; widget tree; properties by section; text editing on the canvas.
- **40+ complete widgets**: button, text field with validation, list, grid, table, calendar, chart, carousel, tabs, dropdown, chips, PIN code, video, map, QR scanner, signature and more.
- **New page** from scratch, from a template, imported from Figma, from an image or described to the AI.
- **40+ action blocks**: navigation, app and page state, dialogs, forms, device, data, notifications, login and time.
- **Test and debug**: run the real app inside the editor, in Chrome, in a Windows window, on an Android phone or emulator; errors explained, accessibility review.
- **Data and state**: App State, page state, custom data types, Hive/SQLite, Supabase, Firebase and API calls.
- **Design**: light and dark theme, Google Fonts, Material 3, app icon, launch screen and page animations.
- **Configure and publish**: platforms (Android, iOS, Web, Windows, macOS, Linux), one-click web publishing, deep links, languages, permissions, push notifications, APK and App Bundle.
- **Projects and safety**: 5 ready app templates, daily project versions, push to GitHub, undo and a backup before every save. Flutteryx installs Flutter for you.

See every feature step by step in the **[documentation](https://antonyluiz.dev/flutteryx/docs)**.

## Why Flutteryx

| | |
|---|---|
| **The code is yours** | Clean Flutter code in your own files. Stop using Flutteryx whenever you want. |
| **Works offline** | Internet only to download tools, publish and use the AI. |
| **Never breaks your project** | Edits that would produce invalid code are rejected. Undo, automatic backups and saved versions. |
| **Free and open source** | MIT license. Use it, change it, share it. |

## Get started

1. **Download** the installer at **[antonyluiz.dev/flutteryx/download](https://antonyluiz.dev/flutteryx/download)** (Windows 10 or 11, 64-bit).
2. Open it. If Windows shows "Windows protected your PC", click **More info** › **Run anyway**.
3. On first launch, Flutteryx installs Flutter and the tools you choose.
4. Create a project from a template or open your own Flutter project.

<img src="docs/github/screenshots/en/25-novo-projeto.png" alt="New project from a template" width="900">

## Build from source

**Requirements**

- Windows 10/11, 64-bit.
- [Flutter](https://docs.flutter.dev/get-started/install/windows) **3.47.9** (the version Flutteryx is built and tested with), in the `PATH`.
- Visual Studio 2022 with **Desktop development with C++**.
- For the installer only: [Inno Setup 6](https://jrsoftware.org/isinfo.php).

**Run**

```powershell
flutter pub get
flutter run -d windows
```

**Test**

```powershell
flutter analyze
flutter test --exclude-tags "cli,perf,screenshot"
```

**Build the installer**

```powershell
powershell -File tool/build_installer.ps1
```

The installer is written to `build\installer\Flutteryx-Setup-<version>.exe`.

### Project layout

| Folder | What's inside |
|---|---|
| `lib/core/` | Parser, surgical code edits, codecs, preview interpreter, project templates, Flutter CLI and toolchain |
| `lib/features/` | Editor screens: canvas, tree, properties, actions, storyboard, data, debug, AI, settings |
| `lib/app/` | Theme, UI kit, icons, translations (`i18n.dart`, `i18n_en.dart`) |
| `bin/flutteryx_check.dart` | `flutteryx-check`, the command-line project checker |
| `assets/templates/` | The ready-made app templates |
| `test/` | Unit, widget and screenshot tests, with sample projects in `test/fixtures` |
| `tool/` | Build, icon and maintenance scripts |

More technical details (architecture, App State, requirements), in Portuguese: [docs/DESENVOLVIMENTO.md](docs/DESENVOLVIMENTO.md).

### Contributing

Issues and pull requests are welcome. Before changing the code, read:

- [AGENTS.md](AGENTS.md): the rules every change follows (also for AI assistants).
- [DESIGN.md](DESIGN.md): colors, components, icons and motion of the interface.
- [DECISIONS.md](DECISIONS.md): why things are the way they are.

The interface is written in Portuguese inside `tr('…')`, with the English text in `lib/app/i18n_en.dart`; `test/i18n_test.dart` fails if a translation is missing.

## FAQ

**Do I need to know how to code?** Not to build screens and actions: it's all visual. If you code, the code is visible and editable.

**Is my project locked into Flutteryx?** No. It's regular Flutter code.

**Can I test the app without a phone?** Yes. The app runs inside the editor, in a phone or desktop frame.

**Does it run on Mac or Linux?** Flutteryx is Windows-only, but the apps you build can target Android, iOS, Web, Windows, macOS and Linux.

## Credits

Created by **Antony Luiz** · [antonyluiz.dev](https://antonyluiz.dev)

## License

[MIT](LICENSE) © 2026 Antony Luiz

---

<sub>Flutteryx is an independent project. It is not affiliated with, sponsored or endorsed by Google LLC or FlutterFlow, Inc. Flutter is a trademark of Google LLC and FlutterFlow is a trademark of its owners; the names are used only to indicate compatibility.</sub>
