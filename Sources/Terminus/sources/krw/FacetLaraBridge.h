#import <Foundation/Foundation.h>
#import "krw.h"
#import "target_profile.h"

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT BOOL FacetLaraInitialize(const KRWTargetProfile *profile,
                                           uint64_t slide,
                                           krw_log_block_t _Nullable logger,
                                           NSString * _Nullable * _Nullable error);
FOUNDATION_EXPORT void FacetLaraDeinitialize(void);
FOUNDATION_EXPORT BOOL FacetLaraIsReady(void);
FOUNDATION_EXPORT uint64_t FacetLaraSlide(void);
FOUNDATION_EXPORT int FacetLaraRead(uint64_t address, void *output, size_t size);
FOUNDATION_EXPORT int FacetLaraWrite(uint64_t address, const void *input, size_t size);
FOUNDATION_EXPORT KRWInfo FacetLaraInfo(void);
FOUNDATION_EXPORT NSString *FacetLaraLastError(void);

NS_ASSUME_NONNULL_END
