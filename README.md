<img src="docs/icon.png" width="128" alt="DeskDial icon">

# DeskDial

A Mac menu bar app that controls the volume and brightness of monitors macOS can't adjust itself.

> [!WARNING]
> **This project is unmaintained.** It was built for one person's setup and is shared as is. Don't expect updates, fixes or replies to issues. You're welcome to fork it.

<img src="docs/menu.png" width="290" alt="DeskDial's menu with volume and brightness sliders">

## What it does

- **Volume:** DeskDial turns the sound down before it leaves the Mac, so it works even when the monitor ignores volume commands. 100% is the volume set on the monitor. Outputs macOS can already control are left alone.
- **Brightness:** DeskDial darkens the picture on external displays. 100% is the brightness set on the monitor. The backlight doesn't change, so dark scenes look greyer than with real dimming and it saves no power.
- **Keys:** The volume keys work while DeskDial controls the output. The brightness keys work while the pointer is on an external display. Hold Option and Shift for smaller steps.

When DeskDial quits, the sound and picture go back to the monitor's own levels.

## Built with AI

DeskDial was vibecoded: [Amp](https://ampcode.com), running Claude, wrote all the code, drew the icon and wrote this README. A human asked for it and uses it on his own monitor.

## Requirements

- macOS 27 or later on Apple silicon
- Xcode 27, to build it

It has only been tested on an M1 MacBook Air with a Dell S2725QS.

## Install with Homebrew

Homebrew builds DeskDial on your Mac, so you still need Xcode.

```sh
brew tap spacexplorer11/deskdial https://github.com/Spacexplorer11/deskdial
brew trust --formula spacexplorer11/deskdial/deskdial
brew install deskdial
cp -R "$(brew --prefix deskdial)/DeskDial.app" /Applications/
open /Applications/DeskDial.app
```

macOS may ask for DeskDial's permissions again after an upgrade.

## Build it yourself

```sh
./build.sh
mv build/DeskDial.app /Applications/
open /Applications/DeskDial.app
```

`build.sh` signs with your Apple Development certificate if you have one, which lets macOS remember DeskDial's permissions between builds. You can create one with a free Apple ID in Xcode's account settings.

## Permissions

- **System Audio Recording** lets DeskDial change the sound's volume. It never saves the audio.
- **Accessibility** lets it respond to the volume and brightness keys. The sliders work without it.

DeskDial has no network code.

## License

[MIT](LICENSE)
