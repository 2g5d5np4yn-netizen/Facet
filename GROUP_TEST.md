# Facet 0.3.0 group test

Package: `Facet-0.3.0-group-test.ipa` (unsigned arm64e; install with
TrollStore/AltStore/Sideloadly). This is a test package only; no GitHub Release
or pushed tag is required.

## Coverage being tested

- iOS/iPadOS 27.0–27.2.1.
- Dynamic profile generation for A13–A20 ANE families, including iPhone Air
  (H18), iPhone 17 (H17), and older H13/H14/H15 devices.
- Existing geometry: H12/H16/H18g. Generic candidate geometry: H13/H14/H15/
  H17/H18. Candidate does not mean hardware-validated yet.
- First activation may need network access to download the exact kernelcache.

## Test flow (one device at a time)

1. Install/open Facet and go to **Desktop Material & UI Presets**.
2. Wait for system file access. If it fails, record the exact message; do not
   repeatedly retry many times in a row.
3. Start with only **Clear App Switcher Blur**. Tap **Apply**, wait for every
   write to finish, then tap **Refresh SpringBoard**.
4. Check the app switcher. On the next reload, tap Apply manually again if the
   page-cache change needs to be refreshed.
5. If that works, test **Clear Control Center Background** separately.
6. Font testers: replace SFUI first, then PingFang separately. Keep the original
   backups. Lock-screen font reloading now targets chronod/PosterBoard too.
7. Test backgrounding Facet once during activation and once after Apply.
   Report any full kernel panic separately from a normal SpringBoard refresh.

Do not enable many presets on the first run. The goal is to isolate ANE/profile
problems from individual material-payload problems.

## Report template

- Device identifier (example: iPhone18,4):
- Marketing name (example: iPhone Air):
- iOS version and build (example: 27.0.1 / 24A446):
- Dynamic profile initialized: yes/no
- File-layout check passed: yes/no
- Clear App Switcher Blur: works/no effect/failed/panic
- Clear Control Center Background: works/no effect/failed/panic
- Font test (if any): works/no effect/failed/panic
- Background test: normal/panic
- Exact error message and `Documents/Terminus.log`:
- Panic time and latest `panic-full-*.ips` (if any):

A device that initializes but has no material effect is useful evidence: it
usually means the ANE/file-write path works and the iOS 27 material consumer or
payload still needs adjustment.
