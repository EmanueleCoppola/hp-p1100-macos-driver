# P1100 Utility Driver: native sources

The app is a compact SwiftUI window for P1100 print information pages and EcoSMART settings.
It follows the system Light/Dark appearance. Three pieces sit under `native/`:

```text
Sources/P1100Utility/   the SwiftUI app, its install/uninstall flow and printer association
backend/                P1100SettingsBackend: the PJL setting, page and inquiry jobs
inquiry/                p1100-inquire: a C helper for USB readback and direct page commands
```

`native/build-app.sh` builds both binaries and puts them in one app bundle. The C helper is
also the only part that opens the printer's USB settings interface; the app runs it as a
child process and decodes its JSON. Why that split exists, and the exact exit codes and
policy, are in [inquiry/README.md](inquiry/README.md).

## Build the UI app

Requires macOS 13 or later and the Xcode command-line tools.

```sh
./native/build-app.sh
```

The script runs the settings-backend assertions, builds `P1100Utility` and `p1100-inquire`,
runs the hardware-free inquiry tests, and packages:

```text
target/P1100 Utility.app
```

This bundle is useful for development, but it has no installer scripts or payload. If the
driver is not already installed, its install screen reports that the installer is missing.
For a bundle that can install itself, build the release artifact:

```sh
./scripts/build-dmg.sh
```

That stages the app as `P1100 Utility Driver.app`, adds `install-driver.sh`, the uninstaller
and the filter payload, and writes the package and disk image described in
`docs/installation.md`.

For a command-line debug build: `cd native && swift build`.

## Device integration status

The utility reads the current EcoSMART timers over USB and submits changes as raw CUPS jobs
to the named queue. Readback has been verified on the P1102; the write path has not yet been
verified on a physical printer. CUPS accepting a job does not confirm that the printer
applied it; if several settings are selected, an error may occur after some have already been
queued. If readback fails, the values remain unknown and Apply is disabled. Quiet Mode is
disabled: HP's utility explicitly disables it for the P1102 USB product ID.

Information pages and the cleaning command use payloads recovered from HP's utility, sent
directly over USB by `p1100-inquire` without creating a CUPS job. The printer and local
queues must be idle, and the selected queue must identify the USB device. Direct page
printing has not yet been tested on the physical printer. Cleaning asks for confirmation
before sending the command. On the tested macOS installation, the PPD exposes the app under
Options & Supplies → Utility → Open Printer Utility.
