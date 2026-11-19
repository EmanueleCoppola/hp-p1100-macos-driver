# Versioning and local builds

The product version lives in one file, `VERSION`, written as `X.Y.Z`. The Rust
workspace, the app bundle and the DMG name all read that file.
There is no second version to forget.

```sh
./scripts/version.sh current          # print the current version
./scripts/version.sh check            # fail if Cargo.toml or Cargo.lock disagree
./scripts/version.sh bump patch       # 1.0.0 -> 1.0.1
./scripts/version.sh bump minor       # 1.0.1 -> 1.1.0
./scripts/version.sh set 2.0.0
```

`CFBundleVersion` is a separate monotonic build number. Locally it defaults to
the git commit count; `--build-number N` overrides it. `CFBundleShortVersionString`
is `VERSION`.

## Building the DMG locally

```sh
./scripts/build-dmg.sh
open dist/P1100-Utility-Driver-1.0.0.dmg
```

The disk image contains `P1100 Utility Driver.pkg`, a README and the licence.
Double-click the package and follow the Installer steps; it installs the app in
`/Applications`, the filter and PPD in `/Library/Printers/p1100`, and creates the
CUPS queue when the printer is connected. If it is not connected, opening
`P1100 Utility Driver` finishes the setup once it is.

The build is self-contained. It does not need HP's installed driver at build or
install time: `packaging/p1100.ppd` describes the family and is checked with
`cupstestppd` before the disk image is written. The whole build runs locally and
does not publish anything.
