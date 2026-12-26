// SPDX-License-Identifier: GPL-3.0-only
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Resolves offsets directly from a raw kernelcache using the bundled XPF.
/// This is entirely userland and does not initialize Terminus or write files.
FOUNDATION_EXPORT NSDictionary<NSString *, id> * _Nullable
FacetXPFEvaluateKernelcache(NSString *path, NSError * _Nullable * _Nullable error);

NS_ASSUME_NONNULL_END
