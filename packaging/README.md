# P1100 Utility Driver

Open-source macOS driver for the **HP LaserJet Professional P1100** printer family
(P1100, P1102, P1104, P1106, P1107, P1108 and P1109).

This software is provided **as is**, without warranty of any kind, express or
implied. It is an independent implementation, not an HP product. HP's original
driver and installation are not modified.

## Install

Double-click `P1100 Utility Driver.pkg` and follow the macOS Installer steps.
The installer asks for an administrator password, then installs:

- `P1100 Utility Driver.app` in `/Applications`
- the native CUPS filter and PPD in `/Library/Printers/p1100`
- a print queue named after the connected model, for example
  `HP-LaserJet-Professional-P1102`, when a P1100-family printer is
  connected over USB

The printer must be connected over USB and switched on for the queue to be
created automatically. If it is not connected, open `P1100 Utility Driver`
after connecting it and the app will finish the setup.

## Requirements

- Apple Silicon Mac (arm64)
- macOS 13 or later
- HP LaserJet Professional P1100-family printer connected over USB

## Remove

Remove the queue and support files with:

```sh
sudo lpadmin -x "HP-LaserJet-Professional-P1102"
sudo rm -rf /Library/Printers/p1100
rm -rf "/Applications/P1100 Utility Driver.app"
```

## Licence

MIT. See `LICENSE.txt`.
