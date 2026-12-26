# Vendored Terminus

- Upstream: <https://github.com/Revealer-team/Terminus>
- Commit: `b5756377e387df3cd8c91cf848fa032ff838de3f` (main, 2026-12-26)
- License: GNU GPL v3 (see `LICENSE.txt`)

Only the kernel read/write engine and its resources are vendored:

- `sources/krw`, `sources/kaslr`
- `third_party/libgrabkernel2`, `third_party/partial`
- `resources/*.hwx`

Local modifications:

1. Added an exact `iphone19,7-24A446` row to `sources/krw/target_profile.m`.
   The row was produced with upstream's OffsetFinder2 from the iPhone19,7
   27.0.1 (24A446) kernelcache and matches the iPhone19,2 24A446 row. It has
   not been accepted upstream.
2. No other source changes.

Hardware validation:

- 2026-12-26, iPhone 18 Pro Max (`iPhone19,7`), iOS 27.0.1 build `24A446`.
  `krw_init` resolved KASLR and brought up the H16 carrier; `krw_run_probe`
  completed with `KRW PROBE PASS` (129.1 s). The test used the exact
  `kernelcache.iphone19,7-24A446.im4p` in the app's `Library/Caches/Kernelcaches`
  directory, matching the 24A446 kernelcache SHA-256 in the iPhone19,2 profile.

The upstream RemoteCall demo is not vendored.
