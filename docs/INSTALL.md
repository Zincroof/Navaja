# Installing Navaja

There is no download yet. Until the first alpha, [build it yourself](../README.md#build-it). An app you build on your own Mac opens without a warning.

You need a Mac with Apple silicon (M1 or later) and macOS 14 or later.

## Disk image

1. Download `Navaja-<version>.dmg` from [Releases](https://github.com/Zincroof/Navaja/releases) and open it.
2. Drag Navaja to Applications, then open it from there. macOS says it was not opened. Click **Done**, not Move to Trash.
3. Go to **System Settings > Privacy & Security**, scroll down and click **Open Anyway**.
4. Click **Open Anyway** again and enter your Mac password.

The disk image has these steps too, with a button that opens the right settings page.

## Terminal

This downloads the same disk image, checks it, and copies Navaja to Applications. It needs no admin password.

```sh
curl -fsSLO https://github.com/Zincroof/Navaja/releases/download/<tag>/install.sh
less install.sh
bash install.sh
```

macOS shows no warning for apps installed this way. That also means macOS checks nothing for you, so read the script first and run it only if you trust it.

## Homebrew

```sh
brew install --cask zincroof/navaja/navaja
```

macOS blocks the first launch here too, so follow steps 2 to 4 above. When you update later, Homebrew can keep your approval.

## Why macOS warns you

Apple charges a yearly fee to check apps before release. Navaja hasn't paid it, so macOS can't confirm who made it. Each release lists a SHA-256 checksum. To compare it with your download:

```sh
shasum -a 256 ~/Downloads/Navaja-*.dmg
```

## Updating

Navaja never updates by itself. **Settings > About > Check for Updates** asks before it goes online. Quit Navaja, then install the new version the same way as the first.

A disk image from your browser needs Open Anyway again for each new version.

## Removing

Quit Navaja and move it to the Trash. Its settings are in `~/Library/Preferences/com.navajaapp.navaja.plist` and `~/Library/Application Support/Navaja`.
