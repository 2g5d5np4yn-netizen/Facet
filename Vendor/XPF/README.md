# XPF

Upstream: https://github.com/opa334/XPF (MIT).

Facet uses an iOS arm64/arm64e build of XPF with an added fallback for
arm64e.x1 kernelcaches whose CPU subtype is `0xC000000C`. The bundled dylib is
only used for userland kernelcache parsing; it does not perform kernel writes.
