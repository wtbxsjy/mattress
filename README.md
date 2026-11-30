# My Scoop Bucket: mattress

[![Tests](https://github.com/wtbxsjy/mattress/actions/workflows/ci.yml/badge.svg)](https://github.com/wtbxsjy/mattress/actions/workflows/ci.yml) [![Excavator](https://github.com/wtbxsjy/mattress/actions/workflows/excavator.yml/badge.svg)](https://github.com/wtbxsjy/mattress/actions/workflows/excavator.yml)

A personal bucket for [Scoop](https://scoop.sh), the Windows command-line installer.

## Add the bucket to Scoop

```pwsh
scoop bucket add mattress https://github.com/wtbxsjy/mattress
```

## Local inventory

[`inventory/`](inventory/README.md) records every Scoop app installed on my machine — version, source bucket, and whether this bucket tracks it:

- [`inventory/apps.json`](inventory/apps.json) — machine-readable snapshot, built from `scoop export` plus the bucket manifests
- [`inventory/README.md`](inventory/README.md) — readable tables and a restore list for a fresh machine

Refresh it after `scoop install` / `scoop uninstall`:

```pwsh
pwsh -File scripts/update-inventory.ps1
```

Apps are only mirrored into [`bucket/`](bucket) when no official or community bucket ships them (the R/Quarto/RStudio prerelease channels, `rig`, `jarl`, …). Everything else stays in its own bucket and is just listed in the inventory.

