# Remote Facet status — 2026-12-27

## Direction

- **lara is not used by the new build.** Its source remains for provenance but is excluded from the app target; the native Terminus KRW API no longer hands off to lara.
- Evaluated [Cyanide-Terminus beta-1](https://github.com/kolbicz/Cyanide-terminus/releases/tag/beta-1), source tag commit `ab676625bb150ce7cd796096ce900c21fd555fd3`.
- Cyanide reports real tweak application on **iPhone18,2 / 24A446 (iPhone 17 Pro Max, iOS 27.0.1)**. This is third-party hardware evidence, not a local Facet device test. Its own source comments still call the primitive profile a candidate.
- Chosen early-build route: native Terminus H18g read/max/two-map zero carrier geometry, with all addresses resolved from the exact kernelcache. Late 24B builds retain their distinct native `read_s9/s10` and `zero_s9/s10` carriers. Do not conflate the two routes.

## Offline validation completed

- Ran Facet's actual XPF/dynamic resolver on the exact raw `iPhone18,2_24A446` kernelcache.
- Every Cyanide primitive address matched the dynamically derived Facet value, including kernel base/image, text exec, graphics trace and scratch, host-statistics primary/ack records, and allproc (`0xfffffe000b79c840`). XPF proc size/task offset is `0x768`.
- Cyanide's early carrier geometry also matches Facet's independent early-build geometry: read planes 237/238, write planes 93/94, post-object link `0x2710`.
- The selected H18 scratch `0xfffffe000b995ee0` is the graphics `__DATA` trace tail, not a hardcoded per-device substitute. Exact `iPhone18,2`, `iPhone18,4` (Air), and `iPhone17,2` trace/data/prelink scratch candidates were checked for segment ownership and 0x3000 static zero bytes.
- The dynamic resolver now requires nonzero allproc/proc layout and complete Terminus fields, serializes global XPF use, verifies scratch ownership/zero-fill, and no longer accepts the out-of-image `__LINKINFO` fallback.

## Integration completed

- Removed the H17/H18 lara handoff and excluded all lara runtime files/models from the target. XPF remains statically linked and is independent of lara.
- Added the subtype-11-to-H17/H18 `zero_h18_template` retarget used by Cyanide.
- Native sibling loaded programs now have explicit completion shapes: zero 10 inputs/1 output, max 7/1, exact 16/2. Arbitrary `loaded=1` is not accepted as proof.
- Explicit H17/H18 initialization now runs the reversible kernel read/write/restore probe before reporting ready.
- H17 classic 39-bit proc/heap pointers are canonicalized separately from 42-bit Duo pointers.
- Native background parking closes file/bulk sessions and drains ANE unloads without the legacy full H17/H18 deinit.
- KASLR grooming is bounded to physical RAM/3, at most 3 GB and available app headroom.
- Fixed file selftests that previously exited before asynchronous profile resolution.

## Hardware status / remaining risks

- **No device has been touched remotely.** The user's iPhone19,7 has not been installed, launched, self-tested, resprung, or written.
- Cyanide validates only iPhone18,2 by third-party report. H17 and Air remain hardware-unverified with this new Facet integration. Late 24B native carriers also remain hardware-unverified.
- File/sandbox struct fields are validated by the existing proc/PID, own-extension path, fileglob/vnode/mount read-only gates. Not every offset has an independent XPF finder yet; do not claim the 343-profile research set is runtime-validated.
- Loaded native models previously reached ready and later panicked. The new proof and parking reduce false readiness/lifetime risk but do not replace volunteer device tests.
## Expanded offline validation

- Probed all **40/40** exact raw iPhone17,* and iPhone18,* kernelcaches (models 1–5, builds 24A437/24A446/24B119/24B156). Every run exited 0, matched its raw-cache SHA sidecar, and produced a complete Terminus profile with nonzero scratch, allproc, and proc size (`0x768`). Evidence: `/Volumes/DATA/facet_experiments/profile-validation/` and final-resolver rerun `/Volumes/DATA/facet_experiments/profile-validation-current/`.
- All 19 shared numeric fields in Cyanide's iPhone18,2 profile match the dynamic result. All eight early/late carrier resource hashes and sizes match the profile declarations.
- Nonfatal XPF limitation on all 40: the optional `translation` set still lacks `kernelSymbol.cpu_ttep`, leaving the optional offset dictionary empty and kernproc/rootvnode unresolved. Required allproc/proc/Terminus fields succeed.
- iPhone18,5 24B119/24B156 uses the validated trace-tail scratch fallback because the preferred pre-__LINKINFO candidate does not apply.
- Added a boot-bound `Documents/krw-bulk-session.open` lease. A same-boot unclean bulk session fails closed with a reboot message; a new boot clears it. Successful end/deinit removes it.

## Build and host regression tests

- Unsigned arm64e IPA: `build/Facet-0.3.0.ipa`
- Build stamp: **`20261227T052210Z-1dee8c9`**
- SHA-256: **`caf707333718006f5ad1e8bf581d34d096e2c538819937cddd1fd963f0bf6921`**
- `** BUILD SUCCEEDED **`; executable is arm64e. Package inspection finds no lara runtime files, `FacetLara*` symbols, lara-only HWX models, or nested `libxpf.dylib`; XPF is static in the main executable.
- Passed: Lock Screen checks, keypad artwork/filesystem transactions, status bar archive checks, organizer prompt checks, and no-lara/template identity checks.
- Keypad UI harness needed test-only fixes: conditional ZIPFoundation import for its SwiftPM host build, a device supported by the installed iPhone Duo simulator runtime, and direct cell/search navigation for iOS 27 Files. Two completed runs each passed 1/7 tests; the other six stopped at the synthetic Files item. The third run was cancelled when the user asked to stop. These are picker harness failures, not kernel failures.

## vPhone / owngoal-dev validation

- Used the private-repo research environment and existing `ios2701` vPhone with sudo only for `vphone-escalator allow`. No physical device was contacted.
- Installed this exact IPA in the virtual **iPhone17,3 / 27.0.1 (24A446)** and verified `FacetBuildStamp=20261227T052210Z-1dee8c9`.
- Facet launched without automatic KRW activation. Explicit Initialize resolved `iphone17,3-24a446`, verified native H18g templates (`hwx_subtype=9`), and failed cleanly twice on exact-kernel identity before KASLR: **the VM runs cloudOS 26.4 XNU 12377, not the physical iOS 27 XNU 13432**. No ANE write or panic occurred before that gate.
- Specific VM blocker: its `kernelcache.research.vphone600` has graphics but **no `AppleH*ANEInterface`** and a different host-statistics instruction shape (`ANE=0`, `host=no-match`). It uses paravirtual `AppleVirtIONeuralEngineDeviceUserClient`, not the native H17/H18 parser. A vPhone-specific profile/host-stats and ANE-model port is required; do not present this VM as a physical-H17 KRW result.
- `OpenHypervisor` + `iphone-cli` is a second validation lead, not an immediate fix: its implemented board is iPhone14,4/d16ap, it explicitly boots with `ane-disabled=1`, and no H17/H18 board model exists yet. `agy-jailbreak-research` provides a useful offline test pattern but is A12Z AppleAVE2, not XNU/ANE emulation.
- Logs/evidence: `/Volumes/DATA/facet_experiments/vphone-Terminus.log`, `vphone-kernel-profile.json`, and `vphone-*.json`.

## Remaining hardware blocker

There is still no local physical H17/H18 device result. The concrete next validation order is iPhone18,2/24A446 first (Cyanide's evidenced target), then one H17 and one Air volunteer: Initialize/proof, background two minutes, acknowledged bulk begin/end, self-proc/allproc, sandbox token read, then one explicit real write and restore. Late 24B needs separate volunteer proof. Exact failures should include the previous-session log and newest panic-full.
