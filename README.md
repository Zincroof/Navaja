# Navaja

A pocketknife for your Mac: displays, sound, keyboard, mouse and menu bar, in one native menu bar app.

*Navaja* (nah-VAH-hah) is Spanish for pocketknife. Features you leave off do nothing and ask for no permissions. Navaja has no analytics, no accounts and no automatic updates.

**Navaja is in development.** There is no download yet, so for now you build it yourself. Not every feature has been tried on every Mac, monitor or mouse. If something misbehaves, please open an issue.

## What it does

**Displays**
- Brightness for built-in and external displays, with the keys changing the display under the pointer
- One slider for all displays, with fine tuning for each one
- Extra brightness on displays that support it, and dimming below the normal minimum
- Software dimming for monitors that cannot be controlled over the cable
- Resolutions including HiDPI, refresh rate, rotation, arrangement and monitor inputs
- Disconnect and reconnect displays, virtual displays, and picture in picture of a display
- Presets that can switch by app, and layout protection that puts your arrangement back

**Day and night**
- Warmer colors, light and dark mode and wallpapers on a schedule, by sunrise and sunset or by fixed times
- True Tone and ProMotion controls

**Sound**
- Volume for each app, and volume past the system maximum
- Headphone sound profiles, chosen automatically when a known headphone connects

**Keyboard and mouse**
- Dimmer keyboard backlight, with the Option and brightness keys if you like
- Lighting colors and effects on the Logitech G213
- Pointer speed, scrolling, buttons, and DPI on supported Logitech mice

**Windows and menu bar**
- Window snapping, remembered window positions and focus dimming
- Hide menu bar icons, and show the system numbers you choose
- System view with charger, cable, battery and memory details
- Notch area controls

Extra brightness and extra volume can be hard on your eyes, ears and hardware. Navaja explains this before you first turn them on.

## Requirements

- A Mac with Apple silicon
- macOS 14 or later. Some features need a newer version or certain hardware.

Navaja uses some private macOS interfaces, because Apple offers no public ones for these jobs. A macOS update can break them.

## Build it

With the Xcode Command Line Tools installed:

```sh
make build
open build/Navaja.app
```

[docs/BUILDING.md](docs/BUILDING.md) explains how to sign your build so macOS keeps its permissions.

## Command line

Navaja includes `crispctl`. The app must be running.

```sh
crispctl display list
crispctl brightness set <display> 40
crispctl preset apply Night
```

`crispctl help` lists every command.

## Privacy

Navaja works offline. It collects nothing. "Copy Debug Info" puts a report on your clipboard, and you decide whether to share it.

## Credits

Navaja is built on [Crisp](https://github.com/didriksg/Crisp) by Didrik Galteland, and some names in the code still say so. It also uses work from other open source projects, all listed in [ACKNOWLEDGMENTS.md](ACKNOWLEDGMENTS.md).

## License

[MIT](LICENSE)
