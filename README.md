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

<p align="center">
  <img src="docs/assets/en-pointer.webp" width="49%" alt="Pointer settings: speed 1 to 20, Enhance pointer precision and Windows display scale">
  <img src="docs/assets/en-wheel.webp" width="49%" alt="Wheel settings: lines per notch, smooth scrolling, direction and Control + wheel zoom">
</p>

Official builds come only from this repository and [anilmetin0.github.io/winmouse](https://anilmetin0.github.io/winmouse/).

## Features

- **Pointer speed.** Choose a speed from 1 to 20 (default 10). Turn off **Enhance pointer precision** for constant sensitivity. Save different settings for each mouse model.
- **Scrolling.** Each notch scrolls three lines by default. Hold Shift to scroll sideways or Ctrl to zoom. You can change the direction and turn off smooth scrolling. Virtual machines, remote desktops and games keep the plain wheel.
- **Side buttons.** Go back and forward in browsers, Finder and supported editors.
- **Light.** A 1.5 MB download that costs nothing while the mouse is still.
- **Restore settings.** Pause or quit WinMouse to restore the original mouse settings.

### Import from Windows

1. On your Windows PC, open PowerShell from the Start menu, paste this command and press Enter.
   It reads your mouse and display settings, changes nothing and sends nothing.

   ```powershell
   $m = Get-ItemProperty 'HKCU:\Control Panel\Mouse'; $d = Get-ItemProperty 'HKCU:\Control Panel\Desktop'; $w = Get-ItemProperty 'HKCU:\Control Panel\Desktop\WindowMetrics' -ErrorAction SilentlyContinue; $n = @($m.MouseSensitivity, $m.MouseSpeed, $w.AppliedDPI, $d.WheelScrollLines, $d.WheelScrollChars, (($d.UserPreferencesMask[4] -band 2) / 2), $m.ReverseMouseWheelDirection); $c = @($m.SmoothMouseXCurve, $m.SmoothMouseYCurve | ForEach-Object { $b = $_; 8, 16, 24, 32 | ForEach-Object { $b[$_] + 256 * $b[$_ + 1] + 65536 * $b[$_ + 2] + 16777216 * $b[$_ + 3] } }); if ("$c" -ne '28181 81920 252969 2621440 70141 271360 1244160 29081600') { $n += $c }; $i = 0; $s = 0; $t = ($n | ForEach-Object { $v = [long]$_; if ($v -lt 0) { $v = 0 }; $i++; $s += $i * $v; $v }) -join '-'; $r = "WinMouse $t-$($s % 97)"; $r; $r | Set-Clipboard
   ```

2. On your Mac, open **Settings > General > Import from Windows** and type or paste the code it
   shows, for example `WinMouse 10-1-96-3-3-1-0-42`.

WinMouse shows what will change before it imports pointer speed, the acceleration curve, display
scaling, lines per notch, scrolling direction and smooth scrolling.

<p align="center">
  <img src="docs/assets/en-import.webp" width="60%" alt="The import window with a code typed in and the old and new values side by side">
</p>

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

WinMouse is signed and notarized by Apple. A welcome window shows how to turn on the wheel and side buttons.

<p align="center">
  <img src="docs/assets/en-welcome.webp" width="55%" alt="The welcome window with the permission steps, the Windows import and Start when you log in">
</p>

Scrolling and side buttons need a permission under **System Settings > Privacy & Security**:

- **macOS 27.3 and later:** in **System & App Protection Override**, click **+**, choose WinMouse,
  then **Override System Protections** and confirm. **Choose Apps** is not enough.
- **macOS 27.0 to 27.2:** turn WinMouse on in **Device Control and Data Access**.
- **macOS 14 to 26:** turn WinMouse on in **Accessibility**.

Pointer speed and acceleration work without this permission. Use the mouse icon in the menu bar to open settings or pause WinMouse.

### Updates

Use **Check for Updates…** in the menu or manage automatic updates in **Settings > General**.
Homebrew installations use Homebrew. To update manually, run `brew update` and
`brew upgrade --cask winmouse`.

Coming from 0.3.3 or earlier, give WinMouse its permission once more, because its signature changes:
remove it from the permission list and add `/Applications/WinMouse.app` again.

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

**Can I run it next to LinearMouse, Mac Mouse Fix, Mos or BetterMouse?**
Quit them first. They change the same mouse settings and wheel events, and the two apps undo each
other. WinMouse warns you in its settings when one of them is running.

**Why don’t the side buttons work in my app?**

Some apps need keyboard shortcuts for Back and Forward. WinMouse sends them only to
supported apps, and the result can depend on your keyboard layout.
[Report the app and layout](https://github.com/anilmetin0/winmouse/issues).

**Can a macOS update break it?**
The pointer curve uses a private macOS interface, so a future macOS could change it. If the
pointer ever feels wrong, quit WinMouse and reconnect the mouse; that restores macOS's own curve.

**Why does macOS 27.3 show an indicator in the menu bar?**
macOS shows it while an app uses System & App Protection Override. You can make it smaller with the
ⓘ next to WinMouse in that list.

**Can I get middle-click autoscroll?**
WinMouse does not add it. In Firefox, turn on **Use autoscrolling** in Settings.

**How closely does it match Windows?**

WinMouse uses Windows’ pointer curve and Chromium’s scrolling behaviour. Diagonal movement
and transitions between curve segments can feel different on macOS.
See the [measurements and limitations](docs/research).

**How do I uninstall it?**
Quit WinMouse from its menu, run `brew uninstall --cask winmouse` if Homebrew installed it,
or move it from Applications to the Trash. Remove it from the
permission list in System Settings (see [First launch](#first-launch)).

## Türkçe

WinMouse, Windows’taki fare ayarlarınızı Mac’e taşır. Her fare modeli için ayrı işaretçi hızı
seçebilir, kaydırmayı ayarlayabilir ve yan düğmelerle geri veya ileri gidebilirsiniz.
İzleme dörtgeninizin ayarları değişmez.

Windows bilgisayarınızda PowerShell’i açıp [yukarıdaki komutu](#import-from-windows) çalıştırın.
Gösterdiği kısa kodu Mac’inizde **Ayarlar > Genel > Windows’tan Aktar** bölümüne yazın. Fare hızı,
ivme eğrisi, ekran ölçeği, kaydırma yönü ve diğer tekerlek ayarları aktarılır.

<p align="center">
  <img src="docs/assets/tr-pointer.webp" width="49%" alt="İşaretçi ayarları: 1 ile 20 arası hız, işaretçi hassasiyeti ve Windows ekran ölçeği">
  <img src="docs/assets/tr-import.webp" width="49%" alt="Windows’tan Aktar penceresi: yazılan kod, eski ve yeni değerler">
</p>

<details>
<summary>Tekerlek ayarları ve ilk açılış</summary>

<p align="center">
  <img src="docs/assets/tr-wheel.webp" width="49%" alt="Tekerlek ayarları: satır sayısı, yumuşak kaydırma, yön ve yakınlaştırma">
  <img src="docs/assets/tr-welcome.webp" width="49%" alt="İzin adımlarını gösteren ilk açılış penceresi">
</p>

</details>

### Kurulum ve güncelleme

Apple çipli veya Intel işlemcili Mac’lerde macOS 14 ve üzeri gerekir.
[DMG dosyasını indirin](https://github.com/anilmetin0/winmouse/releases/latest) ve WinMouse’u
Uygulamalar’a sürükleyin. Dilerseniz [Homebrew komutlarını](#homebrew) kullanın.

WinMouse, Apple tarafından onaylanmıştır. İlk açılışta gelen pencere, tekerlek ve yan düğmeleri nasıl
açacağınızı gösterir.

Tekerlek ve yan düğmeler için **Sistem Ayarları > Gizlilik ve Güvenlik** bölümünde izin verin:

- **macOS 27.3 ve sonrası:** **Sistem ve Uygulama Korumasını Geçersiz Kılma** bölümünde **+**
  düğmesine tıklayın, WinMouse’u ve ardından **Sistem Korumalarını Geçersiz Kıl**’ı seçip onaylayın.
  **Uygulama Seç** yeterli değildir.
- **macOS 27.0–27.2:** **Aygıt Denetimi ve Veri Erişimi** bölümünde WinMouse’u açın.
- **macOS 14–26:** **Erişilebilirlik** bölümünde WinMouse’u açın.

Güncellemeleri **Ayarlar > Genel** bölümünden yönetebilirsiniz.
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
