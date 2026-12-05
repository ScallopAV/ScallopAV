<div align="center">

# ScallopAV

### Free antivirus scanning for your Mac, made simple

A simple, free, open-source graphical user interface for ClamAV, built with AppleScript.

**[⬇️ Download ScallopAV.dmg](https://github.com/ScallopAV/ScallopAV/releases/download/v0.9.0/ScallopAV.dmg)** · [Release notes](https://github.com/ScallopAV/ScallopAV/releases/tag/v0.9.0)

</div>

---

<div align="center">

## 🔍 Scan with one click

Scan your whole Mac, a folder or a single file. Watch the progress live,<br>
update virus definitions with FreshClam, and quarantine or delete threats.<br>
No Terminal commands needed to scan.

<img src="screenshots/app.png" width="640" alt="The ScallopAV main window, ready to scan">

## 📦 Install with a drag

Open the disk image and drag ScallopAV to Applications.<br>
If ClamAV is missing, ScallopAV offers to install it for you.

<img src="screenshots/install.png" width="640" alt="The ScallopAV installer window: drag ScallopAV to Applications">

</div>

---

## Requirements
- Intel Macs: macOS Ventura 13 or later (tested on Ventura)
- Apple silicon Macs: macOS Tahoe 26.6 or later
- ClamAV, which ScallopAV offers to install if it is missing

## Features
- Scan My Mac, Scan Folder and Scan File, with live scan details
- Update virus definitions with FreshClam, optionally before every scan
- Shows the definitions date and warns when they are more than 7 days old
- Restore files from quarantine, or delete them permanently
- Keeps the Mac from idle sleeping while a task runs
- Quarantine or delete threats (mail files and media library items are protected,
  with instructions for removing them)
- Photos, iPhoto, Music, iTunes and TV library databases are skipped unless you select
  Include media libraries; the quarantine folder is never scanned
- Installs ClamAV and the virus definitions for you when needed, with live progress
- Works with an existing ClamAV from Homebrew or the clamav.net installer
- First-launch check with instructions for installing missing dependencies

## Install
1. Download `ScallopAV.dmg` from this repository's Releases page.
2. Open it and drag ScallopAV to Applications.
3. Open ScallopAV. It is not notarised, so macOS will block it the first time. Go to
   System Settings > Privacy & Security and choose **Open Anyway**.

To check your download, compare the output of `shasum -a 256 ScallopAV.dmg` with the
checksum published with the release.

ScallopAV uses ClamAV, which is installed separately. If it is missing, ScallopAV offers to
install it (later, choose **ScallopAV > Set Up ClamAV…** in the menu bar): on Apple silicon Macs with macOS 15 or later ScallopAV installs it with
Homebrew (installing Homebrew first if needed); on Intel Macs and older macOS, where Homebrew
has no ready-made ClamAV, it uses the official installer from clamav.net. It then downloads the virus
definitions and checks that detection works, showing each step as it happens. Installers are
downloaded from the official projects and opened only if Apple confirms who signed them;
Apple's Installer asks for the administrator password, never ScallopAV.

An existing ClamAV from Homebrew or from clamav.net is found and used automatically. On
Apple silicon Macs with macOS 15 or later, ScallopAV recommends Homebrew's ClamAV: if only
the clamav.net copy is installed it offers to switch, and afterwards explains how to remove
the old copy.
ScallopAV keeps its own copy of the virus definitions, so updates never need Terminal or
an administrator password.

## Build from source
- `tools/build.sh` builds `build/ScallopAV.app` from the sources in `app/`.
- `tools/make_dmg.sh v0.9.0` builds the installer and its checksum in `releases/v0.9.0/`.

Folders: `app/` holds the AppleScript and Perl sources and the app's resources, `artwork/`
the original artwork and the tools that make the icon, and `tools/` the build scripts.

## Disclaimer
ScallopAV is not affiliated with or endorsed by Cisco, the ClamAV project or any other
antivirus vendor. ClamAV is a trademark of its owner and is named only to describe what
ScallopAV works with. ClamAV is distributed separately under its own license.
The software comes with no warranty. Check detections before deleting anything.

## License and artwork
The code is released under the MIT License (see `LICENSE`). The artwork was generated
with Google Gemini. To the extent the contributors hold any rights in it, it is offered
under the same terms.
