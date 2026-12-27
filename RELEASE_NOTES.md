# Facet 0.3.0 — Terminus KRW Preview

## Supported scope

This is an initial KRW release, not a claim that every iPhone/iPad is already
hardware-validated.

- iOS/iPadOS 27.0–27.2.1, subject to the exact kernelcache and ANE family.
- Dynamic profile derivation covers A13–A20 ANE families. Early H17/H18 use
  the Cyanide-Terminus H18g carrier route; late H17/H18 and H13/H14/H15 use
  their native sibling templates. No static per-device profile is fetched or
  embedded for group-test targets. The lara runtime is not included or used.
- iPhone19,7 / 24A446 is the author's current hardware-validated target.
- iPhone 15 Pro/Pro Max and other supported-family devices derive their own
  addresses from the exact kernelcache, but still need on-device validation.
- Generic candidates must still pass dynamic proc and file-layout checks;
  Facet fails closed instead of borrowing another machine's addresses.
- iPad16,1 and iPhone12,8 on 24B156 use the stable socket-carrier path.

## Included

- Real KRW-backed system font replacement and material/UI presets.
- Dynamic kernelcache profile derivation, XPF allproc resolution, and a
  read-only proc/fileglob/vnode/mount layout check before writes.
- SFUI variable-font skeleton retention, vertical-metric scaling, PingFang UI
  collection generation, and Restore Default Fonts.
- Explicit Apply → Refresh SpringBoard flow. Opening a page never writes.
- Original-file backups and restore-default actions.
- Background parking and H18 KBULK teardown settling.
- Explicit H17/H18 read/write/restore proof before ready, bounded KASLR memory
  grooming, and dynamic scratch ownership/zero-fill validation.
- No MobileGestalt editor (use GestaltX).

Changes are file/page-cache based and revert after reboot. Some material
presets may need a manual Apply again after later SpringBoard reloads. iOS 27
material effects still vary by surface; unsupported or unverified targets are
shown as such rather than reported as universally working.

## Package

The IPA is unsigned arm64e for AltStore, TrollStore, or Sideloadly. Build with:

```sh
./scripts/build-release.sh
```
