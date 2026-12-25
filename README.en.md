<div align="center">

<img src="tool/icon/app_icon.png" alt="Tick and Task Logo" width="96" height="96">

# Tick and Task

**An offline-first personal deadline & task manager for Android and Windows, built with Flutter.**

[![CI](https://github.com/tugduong57/TickAndTask/actions/workflows/ci.yml/badge.svg)](https://github.com/tugduong57/TickAndTask/actions/workflows/ci.yml)
[![Release](https://github.com/tugduong57/TickAndTask/actions/workflows/release.yml/badge.svg)](https://github.com/tugduong57/TickAndTask/releases)
[![Flutter](https://img.shields.io/badge/Flutter-3.50-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
[![Platforms](https://img.shields.io/badge/Platforms-Android%20%7C%20Windows-2E7D32)](#download--install)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

[Bản tiếng Việt (README.md)](README.md) · [Download Releases](https://github.com/tugduong57/TickAndTask/releases) · [Build Guide](docs/BUILD.md) · [Google Sync Setup](docs/GOOGLE_SYNC_SETUP.md)

</div>

---

## Overview

**Tick and Task** is a calendar-centric deadline and task management application crafted for seamless daily workflows across **Windows** and **Android**:

- **100% Offline-First**: All data lives locally in SQLite (`Drift`) — zero telemetry, no ads, and no third-party backend servers.
- **Optional BYO Google Sheets & Drive Sync**: Synchronize across devices using your own Google Sheet and Google Drive folder under the least-privilege `drive.file` scope.
- **Native-Grade Desktop & Mobile Ergonomics**: Adaptive 1/2/3-pane resizable Windows desktop layout with full keyboard shortcuts; native Kotlin Android home screen widgets and floating chat bubbles for scheduled task reminders.

---

## Screenshots

### Desktop (Windows — 3-Pane Calendar & Per-Task Messenger Chat)

<table>
  <tr>
    <td><img src="docs/screenshots/desktop_01_lich_3_cot.png" alt="Desktop 3-pane calendar layout" /></td>
    <td><img src="docs/screenshots/desktop_21_chat_messenger_task.png" alt="Desktop per-task Messenger chat" /></td>
  </tr>
  <tr>
    <td align="center"><sub><b>3-Pane Calendar</b>: Month view · Day task list · Task details</sub></td>
    <td align="center"><sub><b>Task Chat</b>: Messenger-style notes, scheduled reminders & pinned messages</sub></td>
  </tr>
</table>

### Mobile (Android — Today, Calendar, Home Screen Widget & Chat Bubble)

<table>
  <tr>
    <td><img src="docs/screenshots/mobile_01_hom_nay.png" alt="Android Today tab" /></td>
    <td><img src="docs/screenshots/mobile_04_lich.png" alt="Android Calendar with Day Notes" /></td>
    <td><img src="docs/screenshots/mobile_35_widget_lich_mo_phong.png" alt="Android Calendar Home Widget" /></td>
    <td><img src="docs/screenshots/mobile_18_bong_bong_chat.png" alt="Android Floating Chat Bubble" /></td>
  </tr>
  <tr>
    <td align="center"><sub><b>Today Tab</b></sub></td>
    <td align="center"><sub><b>Calendar & Day Notes</b></sub></td>
    <td align="center"><sub><b>Calendar Widget</b></sub></td>
    <td align="center"><sub><b>Chat Bubble</b></sub></td>
  </tr>
</table>

> After cloning the repository, open `docs/screenshots/index.html` locally in your browser to explore all 57 screenshots (Light/Dark themes, Lunar Calendar, Projects/Groups, keyboard shortcuts, and more).

---

## Key Features

- **Calendar & Deadline Workflow**: Five focused tabs (*Today*, *Calendar*, *Tasks*, *Projects*, *Settings*), 4 task statuses (*Open*, *Success*, *Failed*, *Pass*), automatic overdue tracking, full deadline reschedule history, color-coded **Day Notes** (ringed on Calendar, dotted on Calendar Widget), and optional **Vietnamese Lunar Calendar**.
- **Projects & Color-Coded Groups**: Organize tasks into Projects and ordered color Groups with weekly progress statistics.
- **Rich Task Details & Task Messenger Chat**: Rich-text notes (`flutter_quill`), reorderable hyperlinks with automatic page title fetching, compressed local/Drive images (`Ctrl+V` paste & drag-and-drop), plus a per-task Messenger-style chat with pinned notes and scheduled reminders.
- **Fast Capture & Search**: Vietnamese natural-language quick input (e.g., `Nộp báo cáo t6 17h30 #công ty/báo cáo`), multi-line paste batch creation on Desktop, Android Share intent intake, and diacritic-insensitive search (`Ctrl+K`).
- **Android Home Widgets & Bubbles**:
  - **Calendar Widget** & **Today Widget** (native Kotlin + durable `WorkManager` sync queue) with segmented status rings, scrollable task lists, direct tick checkboxes, and floating quick-add / day-detail popups without launching the full app.
  - **Chat Bubbles** (`packages/tick_bubble`) supporting Android 11+ native Bubbles and a custom floating overlay fallback for OEMs that restrict OS bubbles.
- **Data Portability & Sync**: JSON backup/restore on **Windows/Desktop** (timestamp-merged), optional two-way revision+delta Google Sheets & Drive sync with a 40-entry Sync Log, and per-account database isolation.
- **Accessibility**: Light/Dark/System themes, 4 UI scale presets, verified WCAG AA 4.5:1 contrast, 48 dp touch targets, and tested large system font scaling (×1.3 & ×1.6).

---

## Download & Install

Grab the latest automated builds from **[GitHub Releases](https://github.com/tugduong57/TickAndTask/releases)**:

| Platform | Asset | Notes |
|---|---|---|
| **Android** (64-bit, most devices since 2017) | `TickAndTask-*-android-arm64-v8a.apk` | Download and tap to install |
| **Android** (32-bit legacy devices) | `TickAndTask-*-android-armeabi-v7a.apk` | Download and tap to install |
| **Windows** (64-bit) | `TickAndTask-*-windows-x64.zip` | Extract all files into a folder and run `tick_and_task.exe` *(keep `.dll` files and `data/` next to it)* |
| **Checksums** | `SHA256SUMS.txt` | Verify download integrity via SHA-256 |

> [!NOTE]
> - Public release builds are intentionally **offline-ready** and do not embed personal Google OAuth credentials. On Android, tapping *Google Sign-In* requires self-building with your own Google Cloud Android OAuth client & SHA-1 fingerprint (see [docs/GOOGLE_SYNC_SETUP.md](docs/GOOGLE_SYNC_SETUP.md)).
> - If a public Release APK is signed with GitHub Actions' ephemeral debug key fallback (when `ANDROID_KEYSTORE_BASE64` is not configured), each build has a different signature; for seamless in-place updates on Android, build with your own persistent release keystore (see [docs/BUILD.md](docs/BUILD.md)).

---

## Developer Quick Start

**Prerequisites**: **Flutter `3.50.0+`** (Dart `>= 3.13.0`, channel `stable`), JDK 17 + Android SDK for Android, Visual Studio 2022 (*Desktop development with C++*) for Windows.

### Run Locally (Offline)

```bash
git clone https://github.com/tugduong57/TickAndTask.git
cd TickAndTask
flutter pub get
flutter test
flutter run -d windows   # or -d android
```

### Run with Optional Google Sheets & Drive Sync

Copy `config/oauth.example.json` to `config/oauth.json`, fill in your own OAuth client IDs (see [docs/GOOGLE_SYNC_SETUP.md](docs/GOOGLE_SYNC_SETUP.md)), and run:

```bash
flutter run -d windows --dart-define-from-file=config/oauth.json
```

On Windows, you can also double-click **`build.bat`** in the repository root to build an Android APK (`arm64-v8a`) and/or a Windows EXE folder into `ban-build/`.

### Run Full Local Quality Checks

```bash
bash tool/check.sh
# or on Windows PowerShell:
powershell -ExecutionPolicy Bypass -File tool/check.ps1
```

---

## Repository Structure

| Path | Responsibility |
|---|---|
| `lib/app/` | `MaterialApp`, themes, `LayoutSpec`, responsive 1/2/3-pane shells, `ResizablePanes` |
| `lib/core/` | Date utilities, formatting, Vietnamese Lunar Calendar (`lunar.dart`), diacritic folding |
| `lib/data/` | Drift/SQLite schema (`tables.dart`, `database.dart`), `Repository`, Desktop JSON backup, settings, multi-account DBs |
| `lib/domain/` | Task rules, Vietnamese quick parser (`quick_parse.dart`), scheduled messages, weekly stats |
| `lib/features/` | Feature screens: `today`, `calendar`, `day`, `tasks`, `detail` (info + chat), `projects`, `bubble`, `settings`, `help` |
| `lib/reminders/` | Exact-alarm reminders, morning digest, scheduled task messages (Android) |
| `lib/background/` | `WorkManager` background sync, notification action handlers, widget tick queue |
| `lib/sync/` | Two-way revision+delta Google Sheets & Drive (`drive.file`) sync engine and Sync Log |
| `lib/widget/` & `android/` | Dart bridge & native Kotlin code for Calendar & Today widgets plus `QuickAddActivity` / `DayTasksActivity` popups |
| `packages/tick_bubble/` | Local Android Java plugin: Android 11+ Bubbles, floating overlay fallback, Share Intent receiver |
| `tool/` | Verification scripts (`check.sh`/`check.ps1`), icon generator (`tool/icon/gen_icons.py`), calendar widget layout generator, screenshot & gallery tools |

---

## Credits & License

- Vietnamese Lunar Calendar conversion (`lib/core/lunar.dart`) is based on **Ho Ngoc Duc**'s lunar calendar algorithm.
- Released under the **[MIT License](LICENSE)**.
- See also: [CONTRIBUTING.md](CONTRIBUTING.md) · [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md) · [SECURITY.md](SECURITY.md) · [CHANGELOG.md](CHANGELOG.md).
