<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/icon-dark.png">
  <img src="docs/images/icon-light.png" width="140" alt="Navaja icon: four colored tools opening like a pocketknife">
</picture>

# Navaja

**A pocketknife for your Mac.**<br>
Displays, sound, keyboard, mouse and menu bar, in one native menu bar app.

Free and open source · macOS 14 or later · Apple silicon · Works offline

**[⬇ Download the beta](https://github.com/Zincroof/Navaja/releases/latest)**

[Features](#features) · [Keyboards and mice](#keyboards-and-mice) · [Build it](#build-it) · [Privacy](#privacy) · [Credits](#credits)

<br>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/app-dark.png">
  <img src="docs/images/app-light.png" width="880" alt="Navaja's display settings, system view and menu bar numbers">
</picture>

</div>

<br>

*Navaja* (nah-VAH-hah) is Spanish for pocketknife. Open the tools you need and leave the rest folded: a feature you leave off does nothing and asks for no permission.

> [!NOTE]
> Navaja is in beta. Not every feature has been tried on every Mac, monitor, keyboard or mouse. If something misbehaves, please [open an issue](https://github.com/Zincroof/Navaja/issues).

## Download

Get the DMG from the [latest release](https://github.com/Zincroof/Navaja/releases/latest), open it and drag Navaja to Applications.

The beta is not notarized by Apple, so macOS blocks it the first time. To allow it:

1. Open Navaja once and close the message.
2. Go to System Settings > Privacy & Security, scroll down and click **Open Anyway**.

There are no automatic updates. After installing a newer beta, macOS may ask you for Navaja's permissions again. You can also [build it yourself](#build-it).

## Features

### 🖥️ Displays

- Brightness for built-in and external displays, with the keys changing the display under the pointer
- One slider for all displays, with fine tuning for each one
- Extra brightness where the display supports it, and dimming below the normal minimum
- Software dimming for monitors that cannot be controlled over the cable
- Resolutions including HiDPI, refresh rate, rotation, arrangement and monitor inputs
- Disconnect and reconnect displays, virtual displays, and picture in picture of a display
- Presets that can switch by app, and layout protection that puts your arrangement back
- More space on external monitors than their normal resolution gives (Display Downscale)

### 🌗 Day and night

- Warmer colors, light and dark mode, and wallpapers on a schedule: sunrise and sunset, or your own times
- True Tone and ProMotion controls

### 🔊 Sound

- A volume slider for each app, and volume past the system maximum
- A different output for each app, and alerts on the speakers while music stays on your headphones
- One shortcut to mute the microphone, and muted speakers when headphones disconnect
- Thousands of headphone sound profiles, chosen automatically when known headphones connect

### ⌨️ Keyboard and mouse

- Logitech keyboard and mouse support: lighting colors and effects, DPI and battery level
- Pointer speed, scrolling and button actions, saved for each mouse
- A dimmer keyboard backlight, with Option and the brightness keys if you like

### 🪟 Windows and menu bar

- Window snapping, remembered window positions and focus dimming
- Hidden menu bar icons, and the system numbers you choose, from none to a full row
- A system view with charger, cable, battery and memory details
- Controls around the notch

### 🧰 Everyday tools

- TypeSwap: jump between the text boxes you were typing in, across apps
- Screenshots with annotations, pixel ruler, color dropper and contrast checker
- Clipboard history kept only in memory, a command palette, and a calculator for selected numbers
- Break timer, meeting mode, family mode and a keyboard lock for cleaning
- App uninstaller, disk analyzer and cleanup tools that show what they found and move it to the Trash
- DNS picker, link tracker removal, file signature check and a watch on new launch agents

> [!WARNING]
> Extra brightness and extra volume can be hard on your eyes, ears and hardware. Navaja explains this before you first turn them on.

## Keyboards and mice

| | What you can change |
| --- | --- |
| **Logitech keyboards** with color lighting | Brightness, color, and the effects the keyboard offers |
| **Logitech mice** with adjustable DPI | DPI across the range the mouse reports, and battery level if it reports one |
| **Other mice**, USB or Bluetooth | Pointer speed, scrolling and buttons |

Navaja asks each Logitech device what it can do and shows only that. Only a few have been tried so far, so yours may behave differently. It may also work with peripherals from other brands.

Tried one? [Open an issue](https://github.com/Zincroof/Navaja/issues) and say what worked and what didn't.

## Build it

You need a Mac with Apple silicon, macOS 14 or later, and the Xcode Command Line Tools.

```sh
git clone https://github.com/Zincroof/Navaja.git
cd Navaja
make build
open build/Navaja.app
```

The first build takes several minutes. [docs/BUILDING.md](docs/BUILDING.md) explains how to sign your build so macOS keeps its permissions.

Some features need a newer macOS or certain hardware. Navaja also uses private macOS interfaces where Apple offers no public ones, and a macOS update can break those.

## Command line

Navaja includes `crispctl`, which talks to the running app:

```sh
crispctl display list
crispctl brightness set <display> 40
crispctl preset apply Night
```

`crispctl help` lists every command.

## Privacy

Navaja works offline. It has no analytics, no accounts and no automatic updates, and it collects nothing. It goes online only when you click Check for Updates, which asks GitHub, or run the DNS speed test, which contacts the DNS providers it lists. "Copy Debug Info" puts a report on your clipboard, and you decide whether to share it.

## Credits

Navaja is built on [Crisp](https://github.com/didriksg/Crisp) by Didrik Galteland, and some names in the code still say so. It also uses work from other open source projects, all listed in [ACKNOWLEDGMENTS.md](ACKNOWLEDGMENTS.md).

## License

[MIT](LICENSE)
