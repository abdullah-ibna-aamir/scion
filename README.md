<h1 align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/logo-dark.svg"><img src="docs/images/logo.svg" alt="Scion" height="96"></picture></h1>

[![CI](https://github.com/inigo99/scion/actions/workflows/ci.yml/badge.svg)](https://github.com/inigo99/scion/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/inigo99/scion)](https://github.com/inigo99/scion/releases/latest)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)
![Platform](https://img.shields.io/badge/platform-Windows%20x64%20%7C%20Linux%20x86__64%20%7C%20Linux%20aarch64-0078D6)
![macOS binaries](https://img.shields.io/badge/runs-x86__64%20%7C%20arm64%20Mach--O-555)

> **Experimental Windows ARM64 branch**
> This fork runs Apple Silicon Mach-O code directly on Windows ARM64. Hex Fiend 2.18.1 has opened, edited and saved a test file. ChatGPT for Mac is a startup test and does not yet have a working window. Use trusted apps and disposable test data. See [native execution and limits](docs/windows-arm64.md), [build and package](docs/packaging-windows-arm64.md) and [tests](tests/windows-arm64/README.md). The upstream release links below refer to the original project.

**Run macOS apps on Windows and Linux.** Scion loads macOS programs (Mach-O, Intel and Apple Silicon) straight into a
Windows or Linux process: no Mac, no virtual machine, no macOS install. Command-line tools, AppKit and SwiftUI apps, and Metal graphics
work today, for a growing set of programs.

[Website](https://inigo99.github.io/scion/) · [Leer en español](README.es.md)

<p align="center"><img src="docs/images/demo.gif" alt="PureMac, Hex Fiend and a spinning Metal cube running on Linux with Scion" width="900"><br><sub>PureMac (SwiftUI), Hex Fiend (AppKit) and a Metal window: unmodified macOS binaries on the native Linux host. Recorded by <a href=".github/workflows/demo.yml">a workflow</a>.</sub></p>

> **Status: experimental.** Scion runs real third-party apps (Hex Fiend, Itsycal, Whisky, PureMac, Reminders MenuBar,
> SwiftFormat, esbuild, Biome) and passes its own test suite, but most macOS apps still need something it does not have yet. It grows
> app by app, the way Wine did. Contributions are very welcome; see [CONTRIBUTING.md](CONTRIBUTING.md). See
> [which apps are known to work](docs/compatibility.md#known-to-work), and tried one? [Report it](../../issues/new?template=app_compatibility.yml).

## What it does

| | |
|---|---|
| **Both Mac architectures** | x86_64 programs run natively. arm64 (Apple Silicon) programs, with the arm64 builds of Scion's libraries, are translated to x86_64 at run time by [dynarmic](https://github.com/azahar-emu/dynarmic); everything behind the host-call table (windows, GPU, files, audio) stays native. Universal binaries use x86_64 unless you ask for arm64. |
| **Its own macOS runtime** | dyld, libSystem (POSIX, Mach, GCD, signals), the Objective-C runtime, Foundation, CoreFoundation, libc++, AppKit, CoreGraphics, GameController, AudioToolbox and more, written from scratch. |
| **Metal on Vulkan** | Apple-compiled shaders (`.metallib`, AIR bitcode) are translated to SPIR-V; Metal Shading Language source is compiled at run time with Clang. Compute, render, windows (`CAMetalLayer`, `MTKView`), parts of Metal 4 and MetalFX. |
| **Swift** | Swift's runtime and standard library, the Darwin/Dispatch/Foundation overlays, Swift Concurrency, and Scion's own Combine and SwiftUI. |
| **Feels like Windows** | Real Win32 windows, menus, file dialogs, notification-area icons, keyboard, mouse, XInput gamepads with rumble, WASAPI audio. `scion install` adds an app to the Start menu with its icon and file types. |

| **Native on Linux** | No Wine: SDL2 windows, a menu bar, status items in the desktop's tray with D-Bus menus, HiDPI with a scale per screen, notifications, `scion install` menu entries. x86_64 and aarch64 (Raspberry Pi, ARM laptops), as a tarball or an AppImage. See [On Linux](#on-linux). |

## Quick start

1. Download the latest release from the [Releases](../../releases) page and unzip it anywhere.
2. Make sure your GPU driver supports Vulkan 1.3 (current NVIDIA, AMD and Intel drivers do). Only Metal apps need it.
3. Run a macOS program or app bundle (on Linux, see [On Linux](#on-linux)):

```powershell
scion.exe path\to\tool --help             # a command-line program
scion.exe "path\to\Some App.app"          # an app bundle
scion.exe install "path\to\Some App.app"  # Start menu shortcut, icon, "Open with" and an uninstall entry
scion.exe uninstall "path\to\Some App.app"
```

With [Scoop](https://scoop.sh/), `scoop install https://raw.githubusercontent.com/inigo99/scion/main/packaging/scoop/scion.json`
puts `scion` and `scionw` on your PATH ([packaging/](packaging/README.md) has the other package managers).

`scionw.exe` does the same without a console window (the Start menu shortcuts use it; output goes to
`%LOCALAPPDATA%\scion\logs`). Set `SCION_ARCH=arm64` to run the Apple Silicon half of a universal binary. More switches
are in [docs/environment.md](docs/environment.md).

<p align="center"><img src="docs/images/screenshot.png" alt="Hex Fiend, a Metal 3D cube and Itsycal running on Windows 11 with Scion" width="760"><br><sub>Hex Fiend (AppKit), a Metal window (<code>CAMetalLayer</code>) and Itsycal's menu bar calendar on Windows 11.</sub></p>

Scion runs programs you already have. It contains nothing from macOS itself (only code Apple publishes as open source,
under its open licenses), and you do not need a Mac or an Apple SDK.

## On Linux

Scion has a native Linux host: no Wine, the same macOS programs and app bundles. Download
`scion-<version>-linux-x86_64.tar.xz` from [Releases](../../releases), unpack it anywhere and run `scion` from it. It
needs a recent distribution (it is built on Ubuntu 24.04) with SDL2, FreeType, fontconfig, libpng, libjpeg, libcurl,
Vulkan and LLVM 20, plus a Vulkan driver for Metal apps:

```sh
sudo apt install libsdl2-2.0-0 libfreetype6 libfontconfig1 libpng16-16 libjpeg-turbo8 libcurl4 libvulkan1 libllvm20 \
                 mesa-vulkan-drivers zenity libnotify-bin xdg-utils   # Debian/Ubuntu
tar xf scion-<version>-linux-x86_64.tar.xz && cd scion-<version>-linux-x86_64
./scion path/to/tool --help                # a command-line program
./scion "path/to/Some App.app"             # an app bundle
SCION_ARCH=arm64 ./scion "path/to/Some App.app"   # the Apple Silicon half of a universal binary
./scion install "path/to/Some App.app"     # application menu entry, icon and file types (freedesktop.org)
./scion uninstall "path/to/Some App.app"
./scion bundle path/to/executable --icon icon.png   # an App.app around a program built with the Swift SDK
```

Open and save dialogs are the desktop's own (xdg-desktop-portal), or zenity's where it has no portal; notifications
go to the desktop (libnotify-bin's notify-send without a notification service), and xdg-utils opens the links and
documents apps hand to the desktop. `scion open` asks for an app to run. Command-line programs, AppKit and SwiftUI
apps and Metal run, Intel and Apple Silicon, and the whole test suite passes on the Linux host; real apps such as
Whisky and PureMac open their windows, with their menu bar, status items in the desktop's tray and HiDPI.

Or take `scion-<version>-x86_64.AppImage` (from 0.3.0 on): one file that carries SDL2, FreeType, LLVM
and the rest, so only glibc and the Vulkan driver come from the system. `chmod +x` it and run it as `scion`
(`./scion-<version>-x86_64.AppImage "Some App.app"`); `install` makes menu entries that start the AppImage.

Or the Flatpak (from 0.4.1 on): `flatpak install --user scion-<version>-x86_64.flatpak` (it fetches
its runtime from Flathub), then `flatpak run io.github.inigo99.Scion "Some App.app"`, or Scion from the application
menu, which asks for the app. It sees your home folder; [packaging/README.md](packaging/README.md) says what else.

On ARM (aarch64) Linux machines, such as a Raspberry Pi or an ARM laptop, Scion runs the arm64 (Apple Silicon)
programs and the arm64 half of universal ones, Metal included: download `scion-<version>-linux-aarch64.tar.xz` or
`scion-<version>-aarch64.AppImage` from [Releases](../../releases) (from 0.3.0 on), or build the host as [docs/building.md](docs/building.md)
explains.

## How it works

```
   macOS program (Mach-O, x86_64 or arm64)
          │  loaded and linked by Scion's dyld
          ▼
 ┌──────────────────── guest side: Mach-O libraries built from this repo ─────────────────────┐
 │  libSystem · libobjc · Foundation · AppKit · Metal · GameController · AudioToolbox         │
 │  libc++ · Swift runtime · Combine · SwiftUI                                                │
 └─────────────────────────────────────────────┬──────────────────────────────────────────────┘
                                               │  host calls: threads, memory, files, windows, GPU…
 ┌─────────────────────────────────────────────┴──────────────────────────────────────────────┐
 │  scion.exe: loader, arm64 → x86_64 JIT, Win32 windows, input, audio                        │
 │  scion-metal.dll: Metal on Vulkan, AIR → SPIR-V · scion-msl.dll: MSL compiler              │
 └────────────────────────────────────────────────────────────────────────────────────────────┘
```

The guest libraries are real Mach-O dylibs that implement Apple's APIs and ABI, so an app's binary links against them
exactly as it would on macOS. Whatever needs the host goes through one narrow table of host calls into `scion.exe`.
[docs/architecture.md](docs/architecture.md) explains the pieces.

## Scion, Darling and XNULinux

All three run macOS software on another system, in different ways:

| | Scion | [Darling](https://www.darlinghq.org/) | [XNULinux](https://github.com/AFK-surf/xnulinux) |
|---|---|---|---|
| Runs | macOS apps, one at a time | macOS programs, command-line first | the whole of macOS, inside Linux |
| How | its own macOS libraries (AppKit, SwiftUI, Metal…) in a normal process | macOS's open-source userland, with a server (darlingserver) in the kernel's place | XNU, macOS's kernel, as a Linux kernel module |
| Hosts | Linux (x86_64 and ARM) and Windows | Linux x86_64 | Linux arm64 |
| Needs from Apple | nothing | nothing | your own macOS installation and a Mac to prepare it |
| Apps look like | windows of your desktop, with its menus, tray and dialogs | mostly a terminal; GUI apps are early | a separate macOS desktop |

XNULinux runs Apple's own system, so far more apps work; Scion runs without anything from Apple, on more machines, and
each app joins your desktop.

## Documentation

- [Architecture](docs/architecture.md): how a macOS program ends up running on Windows and Linux
- [Building](docs/building.md): building everything from source on Linux
- [Testing](docs/testing.md): the regression suite, on the Linux host, on Windows and under Wine
- [Compatibility](docs/compatibility.md): what works, what does not, and how to find out why an app fails
- [Environment variables](docs/environment.md): switches for running, tracing and profiling
- [Performance](docs/performance.md): measuring Scion, where it stands, what is left to speed up
- [Swift SDK](docs/swift-sdk.md): build Mac apps on Linux with SwiftPM and Scion's libraries, no Apple SDK
- [Building with xtool](docs/xtool.md): build a Mac app on Linux with xtool and run it with Scion
- [Roadmap](docs/roadmap.md): where the project is going

## Contributing

Bug reports with a reproducible case, fixes and new APIs are all welcome. The easiest way in is an app that almost
works: run it with `SCION_TRACE=1`, see what is missing, implement it and add a test. Please read
[CONTRIBUTING.md](CONTRIBUTING.md) first; it explains the clean-room rule that keeps the project legally safe.

## License

Scion is released under the [MIT License](LICENSE). It builds on other open-source projects under their own licenses
(dynarmic, Indium, LLVM, Swift, Apple's open-source headers, and others); see
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## Disclaimer

Scion is an independent project. It is not affiliated with, endorsed by or sponsored by Apple Inc. Apple, macOS, Metal,
Swift, SwiftUI, AppKit, Xcode and Apple Silicon are trademarks of Apple Inc., used here only to describe compatibility.
Scion contains no code or binaries from Apple's closed-source software. You are responsible for respecting the licenses
of the programs you run with it.

## Acknowledgements

Scion would not exist without [dynarmic](https://github.com/azahar-emu/dynarmic),
[Indium](https://github.com/darlinghq/indium) and darling-metal from the [Darling](https://www.darlinghq.org/) project,
[LLVM](https://llvm.org/), [Swift](https://www.swift.org/), the [Khronos](https://www.khronos.org/) SPIR-V headers,
[MinGW-w64](https://www.mingw-w64.org/) and [Wine](https://www.winehq.org/), and the many people who documented how
macOS works.
