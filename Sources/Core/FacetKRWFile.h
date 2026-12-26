// SPDX-License-Identifier: GPL-3.0-only
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^FacetKRWFileLogBlock)(NSString *message);

FOUNDATION_EXPORT void FacetKRWFileSetLogHandler(FacetKRWFileLogBlock _Nullable handler);

/// Points the ANE carrier at a long-lived static address so a later free of
/// the last written object cannot fault another process's ANE work.
FOUNDATION_EXPORT void FacetKRWFileParkCarrier(void);

/// Durable step log that survives kernel panics (fsync after every line).
FOUNDATION_EXPORT void FacetKRWFileSetDurableLog(const char * _Nullable path);

/// Finds this process and task through the exact 24A446 kernel layout and keeps
/// the Terminus bulk-read session open for the following operations.
FOUNDATION_EXPORT int FacetKRWFilePrepare(void);

/// Attempts a SpringBoard restart via SBSRelaunchAction/FBSSystemService
/// without the WebKit memory-pressure technique. Returns 0 if the action was
/// submitted; callers must fall back if non-zero.
FOUNDATION_EXPORT int FacetTryPrivateRespring(long long options);

/// Patches the current process's sandbox extension tokens so the app's sandbox
/// allows the paths used by the system tools. Requires FacetKRWFilePrepare().
FOUNDATION_EXPORT int FacetKRWFileEscapeSandbox(void);

/// Issues read-write sandbox extension tokens for `paths` using the Terminus
/// zero-write extension-length technique. The caller must consume the returned
/// tokens and may cache them for the current boot. The Terminus KRW session
/// must already be ready; FacetKRWFilePrepare() is called internally.
FOUNDATION_EXPORT NSDictionary<NSString *, NSString *> * _Nullable
FacetKRWIssueSandboxTokens(NSArray<NSString *> *paths,
                           NSString * _Nullable * _Nullable failure);

/// Diagnostic: writes the first vm_map entry's 8-byte flags word back to the
/// same address using Terminus's non-zero store. Used to validate whether the
/// VFS protection patch is possible on MTE-tagged kernel heap objects.
/// Read-only diagnostic: dumps the bytes around this process's ucred.
/// Grants FWRITE to an already-open read-only descriptor by setting the bit in
/// its fileglob with the max carrier. Returns 0 on success.
FOUNDATION_EXPORT int FacetKRWFileMakeDescriptorWritable(int fd);

/// Clears FWRITE again so the descriptor can be closed without tripping the
/// kernel's v_writecount underflow panic. Returns 0 on success.
FOUNDATION_EXPORT int FacetKRWFileRestoreDescriptor(int fd);

/// Sealed /System files: clears MNT_RDONLY on the file's mount, bumps the
/// vnode writecount and grants FWRITE so mmap(PROT_WRITE|MAP_SHARED) can
/// modify the page cache. Returns 0 on success.
FOUNDATION_EXPORT int FacetKRWFileUnlockSystemDescriptor(int fd);

/// Undoes FacetKRWFileUnlockSystemDescriptor (FWRITE and MNT_RDONLY).
FOUNDATION_EXPORT int FacetKRWFileRestoreSystemDescriptor(int fd);


/// Releases the bulk-read session and all process state.
FOUNDATION_EXPORT int FacetKRWFileEnd(void);

FOUNDATION_EXPORT BOOL FacetKRWFileIsPrepared(void);
FOUNDATION_EXPORT BOOL FacetKRWFileIsSandboxEscaped(void);
FOUNDATION_EXPORT uint64_t FacetKRWFileOurProc(void);
FOUNDATION_EXPORT uint64_t FacetKRWFileOurTask(void);
FOUNDATION_EXPORT NSString *FacetKRWFileLastError(void);

NS_ASSUME_NONNULL_END
