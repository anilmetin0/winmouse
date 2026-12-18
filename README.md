<div align="center">

<img src="docs/assets/icon.png" width="128" height="128" alt="WinMouse icon">

# WinMouse

Use your Windows mouse settings on macOS. WinMouse runs in the menu bar and works
with external mice. Your trackpad keeps its usual settings.

[![Latest release](https://img.shields.io/github/v/release/anilmetin0/winmouse?include_prereleases&label=release)](https://github.com/anilmetin0/winmouse/releases/latest)
[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black?logo=apple)](#install)
[![Apple Silicon and Intel](https://img.shields.io/badge/Apple%20Silicon%20%2B%20Intel-universal-555)](#install)
[![License: GPL v3 or later](https://img.shields.io/github/license/anilmetin0/winmouse)](LICENSE)
[![Build](https://img.shields.io/github/actions/workflow/status/anilmetin0/winmouse/release.yml?branch=main&label=build)](https://github.com/anilmetin0/winmouse/actions/workflows/release.yml)

[**Download**](https://github.com/anilmetin0/winmouse/releases/latest) ·
[Website](https://anilmetin0.github.io/winmouse/) ·
[Features](#features) · [Install](#install) · [FAQ](#faq) · [Türkçe](#türkçe)

</div>

<img src="docs/assets/en-general.webp" width="47%" alt="General settings and Windows import">
<img src="docs/assets/en-pointer.webp" width="47%" alt="Pointer speed, precision and display scale">

<details>
<summary>Wheel and button settings</summary>

<img src="docs/assets/en-wheel.webp" width="47%" alt="Wheel scrolling and zoom">
<img src="docs/assets/en-buttons.webp" width="47%" alt="Back and forward buttons">

</details>

Official builds come only from this repository and [anilmetin0.github.io/winmouse](https://anilmetin0.github.io/winmouse/).

## Features

- **Pointer speed.** Choose a speed from 1 to 20 (default 10). Turn off **Enhance pointer precision** for constant sensitivity. Save different settings for each mouse model.
- **Scrolling.** Each notch scrolls three lines by default. Hold Shift to scroll sideways or Ctrl to zoom. You can change the direction and turn off smooth scrolling.
- **Side buttons.** Go back and forward in browsers, Finder and supported editors.
- **Restore settings.** Pause or quit WinMouse to restore the original mouse settings.

### Import from Windows

Open **Settings > General > Import from Windows**. Run the displayed PowerShell command
on your Windows PC and paste its output into WinMouse. This imports pointer speed,
the acceleration curve, display scaling and wheel settings.

## Install

Requires macOS 14 or later on Apple silicon or Intel. Choose Homebrew or the disk image.

### Homebrew

```sh
brew tap anilmetin0/winmouse https://github.com/anilmetin0/winmouse
brew trust anilmetin0/winmouse
brew install --cask anilmetin0/winmouse/winmouse
open -a WinMouse
```

`brew trust` is needed by Homebrew 7 and later. Older Homebrew versions can skip that line.

### Disk image

Download the DMG from the [latest release](https://github.com/anilmetin0/winmouse/releases/latest).
Open it and drag **WinMouse** to **Applications**.

### First launch

WinMouse isn’t notarized by Apple. If macOS blocks it, go to **System Settings > Privacy & Security > Open Anyway**.

For scrolling and side buttons, allow WinMouse in **Accessibility** under **Privacy & Security**
(**System & App Protection Override** on macOS 27.3 and later). Pointer speed and acceleration
work without this permission. Use the mouse icon in the menu bar to open settings or pause WinMouse.

### Updates

Use **Check for Updates…** in the menu or manage automatic updates in **Settings > Updates**.
Homebrew installations use Homebrew. To update manually, run `brew update` and
`brew upgrade --cask winmouse`.

If the wheel or side buttons stop working after an update, remove WinMouse from the permission
list and add `/Applications/WinMouse.app` again.

### Build from source

```sh
git clone https://github.com/anilmetin0/winmouse.git
cd winmouse
./build.sh        # runs the self-tests, then builds build/WinMouse.app
./build.sh dmg    # also builds the disk image
```

This needs Xcode or the Command Line Tools. See [CONTRIBUTING.md](CONTRIBUTING.md) for details.

## FAQ

**Does WinMouse change system preferences?**
No. It applies the pointer curve to each external mouse and restores the previous values
when you pause or quit. Reconnecting the mouse also resets the curve.

**What data does it send?**
WinMouse contacts GitHub for updates. You can turn off automatic checks in Settings.
It collects no usage data.

**Can I run it next to LinearMouse, Mac Mouse Fix or Mos?**
Quit them first. They change the same mouse settings and wheel events, and the two apps undo each
other. WinMouse warns you in its settings when one of them is running.

**Why don’t the side buttons work in my app?**

Some apps need keyboard shortcuts for Back and Forward. WinMouse sends them only to
supported apps, and the result can depend on your keyboard layout.
[Report the app and layout](https://github.com/anilmetin0/winmouse/issues).

**Can a macOS update break it?**
The pointer curve uses a private macOS interface, so a future macOS could change it. If the
pointer ever feels wrong, quit WinMouse and reconnect the mouse; that restores macOS's own curve.

**How closely does it match Windows?**

WinMouse uses Windows’ pointer curve and Chromium’s scrolling behaviour. Diagonal movement
and transitions between curve segments can feel different on macOS.
See the [measurements and limitations](docs/research).

**How do I uninstall it?**
Quit WinMouse from its menu, run `brew uninstall --cask winmouse` if Homebrew installed it,
or move it from Applications to the Trash. Remove it from the
Accessibility (or System & App Protection Override) list in System Settings.

## Türkçe

WinMouse, Windows’taki fare ayarlarınızı Mac’e taşır. Her fare modeli için ayrı işaretçi hızı
seçebilir, kaydırmayı ayarlayabilir ve yan düğmelerle geri veya ileri gidebilirsiniz.
İzleme dörtgeninizin ayarları değişmez.

**Ayarlar > Genel > Windows’tan Aktar** bölümündeki PowerShell komutunu Windows
bilgisayarınızda çalıştırın. Çıktıyı WinMouse’a yapıştırarak fare hızını, ivme eğrisini,
ekran ölçeğini ve tekerlek ayarlarını aktarın.

<img src="docs/assets/tr-general.webp" width="47%" alt="Genel ayarlar ve Windows’tan aktarım">
<img src="docs/assets/tr-pointer.webp" width="47%" alt="İşaretçi hızı, hassasiyet ve ekran ölçeği">

<details>
<summary>Tekerlek ve düğme ayarları</summary>

<img src="docs/assets/tr-wheel.webp" width="47%" alt="Tekerlek kaydırma ve yakınlaştırma">
<img src="docs/assets/tr-buttons.webp" width="47%" alt="Geri ve ileri düğmeleri">

</details>

### Kurulum ve güncelleme

Apple çipli veya Intel işlemcili Mac’lerde macOS 14 ve üzeri gerekir.
[DMG dosyasını indirin](https://github.com/anilmetin0/winmouse/releases/latest) ve WinMouse’u
Uygulamalar’a sürükleyin. Dilerseniz [Homebrew komutlarını](#homebrew) kullanın.

Apple’ın noter onayı olmadığı için macOS ilk açılışı engellerse **Sistem Ayarları > Gizlilik ve
Güvenlik > Yine de Aç** seçeneğini kullanın. Tekerlek ve yan düğmeler için **Erişilebilirlik**
iznini açın. macOS 27.3 ve sonrasında bu izin **Sistem ve Uygulama Korumasını Geçersiz Kılma**
bölümündedir.

Güncellemeleri **Ayarlar > Güncellemeler** bölümünden yönetebilirsiniz.
[Kurulum ve sık sorulan sorular](https://anilmetin0.github.io/winmouse/tr/#download)

## Contributing

Bug reports, mice or apps that behave differently from Windows, and pull requests are welcome.
Read [CONTRIBUTING.md](CONTRIBUTING.md) first. The [architecture](docs/architecture.md) and
[testing](docs/testing.md) notes explain how the app works and how to check a change. Report
security issues privately, as described in [SECURITY.md](SECURITY.md).

## License

Copyright (C) 2026 Anıl Metin and WinMouse contributors

WinMouse is licensed under the [GNU General Public License v3.0](LICENSE) or later. If you
distribute a modified version, it has to stay under the same license, with its source code
available, your changes marked and the copyright notices kept.

The [NOTICE](NOTICE) file adds terms under section 7 of the license: keep the author attribution,
do not misrepresent where the code comes from, and give a modified version its own name and icon.
