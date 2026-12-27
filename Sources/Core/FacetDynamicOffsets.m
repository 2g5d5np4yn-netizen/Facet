// SPDX-License-Identifier: GPL-3.0-only
#import "FacetDynamicOffsets.h"
#import <sys/sysctl.h>
#import <xpc/xpc.h>

// Prefix of XPF's public state, through kernelEntry. The bundled Lara XPF
// exposes the same layout. Keep this independent of ChOma headers for the
// small dynamic-loading probe.
typedef struct {
    int kernelFd;
    void *mappedKernel;
    size_t kernelSize;
    void *decompressedKernel;
    size_t decompressedKernelSize;
    void *kernelContainer;
    void *kernel;
    bool kernelIsFileset;
    bool kernelIsArm64e;
    char *kernelVersionString;
    char *kernelInfoPlist;
    char *darwinVersion;
    char *xnuBuild;
    char *xnuPlatform;
    char *osVersion;
    uint64_t kernelBase;
    uint64_t kernelEntry;
} FacetXPFStatePrefix;

static NSError *FacetXPFErr(NSString *message) {
    return [NSError errorWithDomain:@"Facet.XPF" code:1 userInfo:@{NSLocalizedDescriptionKey: message}];
}


#pragma mark - Raw fileset profile derivation

typedef struct {
    char name[17];
    uint64_t vmaddr, vmsize, fileoff, filesize;
} FacetMachSegment;

typedef struct {
    char *name;
    uint64_t vmaddr, fileoff;
    FacetMachSegment segments[40];
    size_t segmentCount;
} FacetFilesetImage;

typedef struct {
    const uint8_t *bytes;
    size_t size;
} FacetBlob;

static uint32_t FacetU32(FacetBlob blob, size_t offset) {
    if (offset + 4 > blob.size) return 0;
    uint32_t value = 0;
    memcpy(&value, blob.bytes + offset, 4);
    return value;
}

static bool FacetLoadCommands(FacetBlob blob, size_t fileoff, uint32_t *ncmds,
                              uint32_t *sizeofcmds, size_t *commands) {
    if (fileoff + 32 > blob.size || FacetU32(blob, fileoff) != 0xFEEDFACF) return false;
    *ncmds = FacetU32(blob, fileoff + 16);
    *sizeofcmds = FacetU32(blob, fileoff + 20);
    *commands = fileoff + 32;
    return *commands + *sizeofcmds <= blob.size;
}

static void FacetParseSegments(FacetBlob blob, size_t fileoff, FacetFilesetImage *image) {
    uint32_t ncmds = 0, sizeofcmds = 0;
    size_t cursor = 0;
    if (!FacetLoadCommands(blob, fileoff, &ncmds, &sizeofcmds, &cursor)) return;
    size_t end = cursor + sizeofcmds;
    for (uint32_t index = 0; index < ncmds && cursor + 8 <= end; index++) {
        uint32_t cmd = FacetU32(blob, cursor), cmdsize = FacetU32(blob, cursor + 4);
        if (cmdsize < 8 || cursor + cmdsize > end) break;
        if (cmd == 0x19 && cmdsize >= 72 && image->segmentCount < 40) {
            FacetMachSegment *segment = &image->segments[image->segmentCount++];
            memcpy(segment->name, blob.bytes + cursor + 8, 16);
            segment->name[16] = 0;
            segment->vmaddr = *(const uint64_t *)(blob.bytes + cursor + 24);
            segment->vmsize = *(const uint64_t *)(blob.bytes + cursor + 32);
            segment->fileoff = *(const uint64_t *)(blob.bytes + cursor + 40);
            segment->filesize = *(const uint64_t *)(blob.bytes + cursor + 48);
        }
        cursor += cmdsize;
    }
}

static FacetMachSegment *FacetSegment(FacetFilesetImage *image, const char *name) {
    for (size_t index = 0; index < image->segmentCount; index++) {
        if (!strcmp(image->segments[index].name, name)) return &image->segments[index];
    }
    return NULL;
}

static BOOL FacetScratchBytesAreZero(FacetBlob blob, uint64_t fileoff) {
    if (fileoff > blob.size || 0x3000 > blob.size - fileoff) return NO;
    const uint8_t *bytes = blob.bytes + fileoff;
    for (size_t index = 0; index < 0x3000; ++index) {
        if (bytes[index] != 0) return NO;
    }
    return YES;
}

static BOOL FacetScratchCandidateValid(FacetBlob blob,
                                       FacetFilesetImage *images,
                                       size_t imageCount,
                                       FacetFilesetImage *kernelImage,
                                       uint64_t address) {
    uint64_t end = 0;
    if (!kernelImage || __builtin_add_overflow(address, 0x3000, &end)) return NO;
    FacetMachSegment *owner = NULL;
    FacetFilesetImage *ownerImage = NULL;
    for (size_t imageIndex = 0; imageIndex < imageCount; ++imageIndex) {
        FacetFilesetImage *image = &images[imageIndex];
        for (size_t index = 0; index < image->segmentCount; ++index) {
            FacetMachSegment *segment = &image->segments[index];
            uint64_t segmentEnd = 0;
            if (__builtin_add_overflow(segment->vmaddr, segment->vmsize,
                                       &segmentEnd) ||
                address < segment->vmaddr || end > segmentEnd) continue;
            // A range claimed by two different fileset segments is ambiguous;
            // fail closed rather than borrowing another image's file offset.
            if (owner) return NO;
            owner = segment;
            ownerImage = image;
        }
    }
    if (owner) {
        // Scratch must be in a writable data segment, not a text/link-info
        // range that merely happens to contain zero bytes.
        if (strcmp(owner->name, "__DATA") && strcmp(owner->name, "__BOOTDATA") &&
            strcmp(owner->name, "__KLDDATA")) return NO;
        uint64_t delta = address - owner->vmaddr;
        if (owner->fileoff > blob.size) return NO;
        uint64_t fileBytes = delta < owner->filesize
            ? MIN((uint64_t)0x3000, owner->filesize - delta) : 0;
        uint64_t fileoff = 0;
        if (__builtin_add_overflow(owner->fileoff, delta, &fileoff)) return NO;
        if (fileoff > blob.size || fileBytes > blob.size - fileoff) return NO;
        for (size_t index = 0; index < fileBytes; ++index) {
            if (blob.bytes[fileoff + index] != 0) return NO;
        }
        // Any remainder is explicitly described as zero-fill by LC_SEGMENT_64.
        (void)ownerImage;
        return YES;
    }

    // The anonymous prelink tail is not covered by an LC_SEGMENT. Accept only
    // the exact 0x3000 bytes immediately before the kernel's __LINKINFO and
    // prove both their file bounds and static zero contents.
    FacetMachSegment *linkinfo = FacetSegment(kernelImage, "__LINKINFO");
    return linkinfo && end == linkinfo->vmaddr && linkinfo->fileoff >= 0x3000 &&
        FacetScratchBytesAreZero(blob, linkinfo->fileoff - 0x3000);
}
static uint64_t FacetSignExtend(uint64_t value, unsigned bits) {
    uint64_t sign = 1ULL << (bits - 1);
    return (value ^ sign) - sign;
}

static bool FacetADRPAdd(uint64_t pc, uint32_t adrp, uint32_t add, uint64_t *out) {
    if ((adrp & 0x9F000000) != 0x90000000 ||
        (add & 0xFF000000) != 0x91000000) return false;
    uint32_t rd = adrp & 0x1F;
    if ((add & 0x1F) != rd || ((add >> 5) & 0x1F) != rd) return false;
    uint64_t imm21 = ((adrp >> 29) & 3) | (((uint64_t)(adrp >> 5) & 0x7FFFF) << 2);
    uint64_t page = (pc & ~0xFFFULL) + (FacetSignExtend(imm21, 21) << 12);
    uint64_t immediate = (add >> 10) & 0xFFF;
    if (add & (1U << 22)) immediate <<= 12;
    *out = page + immediate;
    return true;
}

static BOOL FacetFindHostStats(FacetBlob blob, FacetMachSegment *text,
                               uint64_t *control, uint64_t *data, NSString **variant) {
    static const uint8_t legacy[] = {0x08, 0x05, 0x80, 0x52, 0xe9, 0x7e, 0xa8, 0x9b};
    size_t hits = 0;
    for (size_t cursor = 0; cursor + 16 < text->filesize; cursor += 4) {
        if (cursor + sizeof(legacy) > text->filesize) break;
        if (!memcmp(blob.bytes + text->fileoff + cursor, legacy, sizeof(legacy)) && cursor >= 20) {
            uint64_t pc = text->vmaddr + cursor, cache = 0, lock = 0;
            if (FacetADRPAdd(pc + 8, FacetU32(blob, text->fileoff + cursor + 8),
                             FacetU32(blob, text->fileoff + cursor + 12), &cache) &&
                FacetADRPAdd(pc - 20, FacetU32(blob, text->fileoff + cursor - 20),
                             FacetU32(blob, text->fileoff + cursor - 16), &lock)) {
                *control = cache + 0x28;
                *data = lock + 8;
                *variant = @"umull";
                hits++;
            }
        }
        if (cursor < 20 || cursor + 20 > text->filesize) continue;
        if (FacetU32(blob, text->fileoff + cursor) == 0x2A1703E8 &&
            FacetU32(blob, text->fileoff + cursor + 12) == 0x5280050A &&
            FacetU32(blob, text->fileoff + cursor + 16) == 0x9B6A2508) {
            uint64_t pc = text->vmaddr + cursor, cache = 0, lock = 0;
            if (FacetADRPAdd(pc + 4, FacetU32(blob, text->fileoff + cursor + 4),
                             FacetU32(blob, text->fileoff + cursor + 8), &cache) &&
                FacetADRPAdd(pc - 20, FacetU32(blob, text->fileoff + cursor - 20),
                             FacetU32(blob, text->fileoff + cursor - 16), &lock)) {
                *control = cache + 0x28;
                *data = lock + 8;
                *variant = @"maddpt";
                hits++;
            }
        }
    }
    return hits == 1;
}

static NSDictionary *FacetDeriveTerminusProfile(const void *kernel, size_t kernelSize, NSError **error) {
    FacetBlob blob = {(const uint8_t *)kernel, kernelSize};
    uint32_t ncmds = 0, sizeofcmds = 0;
    size_t cursor = 0;
    if (!FacetLoadCommands(blob, 0, &ncmds, &sizeofcmds, &cursor)) {
        if (error) *error = FacetXPFErr(@"Invalid fileset Mach-O header");
        return nil;
    }
    size_t commandEnd = cursor + sizeofcmds;
    FacetFilesetImage *images = calloc(512, sizeof(FacetFilesetImage));
    size_t imageCount = 0;
    for (uint32_t index = 0; index < ncmds && cursor + 8 <= commandEnd && imageCount < 512; index++) {
        uint32_t cmd = FacetU32(blob, cursor), cmdsize = FacetU32(blob, cursor + 4);
        if (cmdsize < 8 || cursor + cmdsize > commandEnd) break;
        if (cmd == 0x80000035 && cmdsize >= 40) {
            FacetFilesetImage *image = &images[imageCount++];
            image->vmaddr = *(const uint64_t *)(blob.bytes + cursor + 8);
            image->fileoff = *(const uint64_t *)(blob.bytes + cursor + 16);
            uint32_t nameOffset = FacetU32(blob, cursor + 24);
            if (cursor + nameOffset < cursor + cmdsize) {
                image->name = strndup((const char *)blob.bytes + cursor + nameOffset,
                                      cursor + cmdsize - cursor - nameOffset);
            }
            FacetParseSegments(blob, image->fileoff, image);
        }
        cursor += cmdsize;
    }
    FacetFilesetImage *kernelImage = NULL, *graphics = NULL, *ane = NULL;
    size_t aneCount = 0;
    for (size_t index = 0; index < imageCount; index++) {
        const char *name = images[index].name ?: "";
        if (!strcmp(name, "com.apple.kernel")) kernelImage = &images[index];
        if (!strcmp(name, "com.apple.iokit.IOMobileGraphicsFamily")) graphics = &images[index];
        if (strstr(name, "com.apple.driver.AppleH") == name && strstr(name, "ANEInterface")) {
            ane = &images[index];
            aneCount++;
        }
    }
    FacetMachSegment *text = kernelImage ? FacetSegment(kernelImage, "__TEXT") : NULL;
    FacetMachSegment *exec = kernelImage ? FacetSegment(kernelImage, "__TEXT_EXEC") : NULL;
    FacetMachSegment *linkinfo = kernelImage ? FacetSegment(kernelImage, "__LINKINFO") : NULL;
    FacetMachSegment *data = kernelImage ? FacetSegment(kernelImage, "__DATA") : NULL;
    FacetMachSegment *graphicsData = graphics ? FacetSegment(graphics, "__DATA") : NULL;
    FacetMachSegment *aneData = ane ? FacetSegment(ane, "__DATA") : NULL;
    uint64_t hostControl = 0, hostData = 0;
    NSString *hostVariant = nil;
    BOOL valid = kernelImage && graphics && aneCount == 1 && text && exec && linkinfo && data && graphicsData &&
        graphicsData->vmsize >= 0x1CA30 &&
        FacetFindHostStats(blob, exec, &hostControl, &hostData, &hostVariant);
    if (valid) {
        BOOL controlWritable = NO, dataWritable = NO;
        for (size_t index = 0; index < kernelImage->segmentCount; index++) {
            FacetMachSegment *segment = &kernelImage->segments[index];
            if (strcmp(segment->name, "__DATA") && strcmp(segment->name, "__BOOTDATA") &&
                strcmp(segment->name, "__KLDDATA")) continue;
            if (hostControl >= segment->vmaddr && hostControl < segment->vmaddr + segment->vmsize) controlWritable = YES;
            if (hostData >= segment->vmaddr && hostData < segment->vmaddr + segment->vmsize) dataWritable = YES;
        }
        valid = controlWritable && dataWritable;
    }
    uint64_t traceRing = valid ? graphicsData->vmaddr + 0x4A28 : 0;
    uint64_t traceCounter = valid ? graphicsData->vmaddr + 0x1CA28 : 0;
    valid = valid && traceCounter == traceRing + 0x18000;
    uint64_t scratch = 0;
    if (valid) {
        char machineBuffer[64] = {0};
        size_t machineSize = sizeof(machineBuffer);
        if (sysctlbyname("hw.machine", machineBuffer, &machineSize, NULL, 0) != 0) machineBuffer[0] = 0;
        NSString *machine = [NSString stringWithUTF8String:machineBuffer] ?: @"";
        NSString *machineOverride = NSProcessInfo.processInfo.environment[@"FACET_DYNAMIC_MACHINE_OVERRIDE"];
        if (machineOverride.length) machine = machineOverride;
        char buildBuffer[32] = {0};
        size_t buildSize = sizeof(buildBuffer);
        if (sysctlbyname("kern.osversion", buildBuffer, &buildSize, NULL, 0) != 0) buildBuffer[0] = 0;
        NSString *build = [NSString stringWithUTF8String:buildBuffer] ?: @"";
        NSString *buildOverride = NSProcessInfo.processInfo.environment[@"FACET_DYNAMIC_BUILD_OVERRIDE"];
        if (buildOverride.length) build = buildOverride;
        NSInteger family = 0;
        if ([machine hasPrefix:@"iPhone11,"] || [machine hasPrefix:@"iPad11,"]) family = 1;
        else if ([machine hasPrefix:@"iPhone12,"] || [machine hasPrefix:@"iPad12,"]) family = 3;
        else if ([machine hasPrefix:@"iPhone13,"] || [machine hasPrefix:@"iPad13,"]) family = 4;
        else if ([machine hasPrefix:@"iPhone14,"] || [machine hasPrefix:@"iPad14,"]) family = 5;
        else if ([machine hasPrefix:@"iPhone15,"] || [machine hasPrefix:@"iPad15,"]) family = 6;
        else if ([machine hasPrefix:@"iPhone16,"] || [machine hasPrefix:@"iPad16,"]) family = 7;
        else if ([machine hasPrefix:@"iPhone17,"] || [machine hasPrefix:@"iPad17,"]) family = 9;
        else if ([machine hasPrefix:@"iPhone18,"] || [machine hasPrefix:@"iPad18,"]) family = 10;
        else if ([machine hasPrefix:@"iPhone19,"] || [machine hasPrefix:@"iPad19,"]) family = 11;
        // These are family/build layout conventions, not device-specific
        // kernel addresses. Addresses still come from the exact kernelcache.
        const uint64_t linkTail = linkinfo->vmaddr - 0x3000;
        const uint64_t traceTail = traceCounter - 0x3000;
        const uint64_t dataTail = data->vmaddr + data->vmsize - 0x3000;
        uint64_t preferred = dataTail;
        BOOL lateBuild = [build hasPrefix:@"24B"];
        if (family == 9 || family == 10) {
            preferred = (lateBuild || [machine isEqualToString:@"iPhone18,4"])
                ? linkTail : traceTail;
        } else if (family == 11) {
            preferred = linkTail;
        } else if (family == 7) {
            preferred = traceTail;
        } else if (family == 5) {
            preferred = traceTail;
        } else if (family == 4) {
            preferred = lateBuild ? traceTail : dataTail;
        } else if (family == 6) {
            preferred = dataTail;
        }
        if (FacetScratchCandidateValid(blob, images, imageCount, kernelImage, preferred)) {
            scratch = preferred;
        } else {
            const uint64_t candidates[] = { linkTail, traceTail, dataTail };
            for (size_t index = 0; index < sizeof(candidates) / sizeof(candidates[0]); index++) {
                if (FacetScratchCandidateValid(blob, images, imageCount, kernelImage, candidates[index])) {
                    scratch = candidates[index];
                    break;
                }
            }
        }
        valid = scratch != 0;
    }
    if (!valid) {
        if (error) *error = FacetXPFErr([NSString stringWithFormat:
            @"Dynamic profile derivation failed (kernel=%d graphics=%d ANE=%zu host=%@)",
            kernelImage != NULL, graphics != NULL, aneCount, hostVariant ?: @"no-match"]);
        for (size_t index = 0; index < imageCount; index++) free(images[index].name);
        free(images);
        return nil;
    }
    NSMutableDictionary *profile = [NSMutableDictionary dictionary];
    profile[@"staticKernelBase"] = @(text->vmaddr);
    profile[@"imageSize"] = @(linkinfo->vmaddr - text->vmaddr);
    profile[@"traceRingBase"] = @(traceRing);
    profile[@"traceRingCounter"] = @(traceCounter);
    profile[@"scratchBase"] = @(scratch);
    profile[@"scratchSize"] = @0x3000;
    profile[@"aneDataBase"] = @(aneData ? aneData->vmaddr : 0);
    profile[@"textExecBase"] = @(exec->vmaddr);
    profile[@"textExecProbeSize"] = @(MIN(exec->vmsize, (uint64_t)0x100000));
    profile[@"hostVMInfo64ControlBase"] = @(hostControl);
    profile[@"hostVMInfo64DataBase"] = @(hostData);
    profile[@"hostVMInfo64Size"] = @0x1a0;
    profile[@"bulkReadControlBase"] = @(hostControl + 0xF0);
    profile[@"bulkReadDataBase"] = @(hostData + 0x29C);
    profile[@"bulkReadFlavor"] = @3;
    profile[@"bulkReadCount"] = @4;
    profile[@"bulkReadAckControlBase"] = @(hostControl + 0x28);
    profile[@"bulkReadAckDataBase"] = @(hostData + 0x1A0);
    profile[@"bulkReadAckFlavor"] = @5;
    profile[@"bulkReadAckCount"] = @12;
    profile[@"hostStatsVariant"] = hostVariant;
    profile[@"aneInterface"] = @(ane->name ?: "");
    for (size_t index = 0; index < imageCount; index++) free(images[index].name);
    free(images);
    return profile;
}


// XPF is linked statically into the main executable. Keeping it out of a
// nested dylib means a distribution-signed app never has to load an ad-hoc
// framework under Library Validation, which otherwise killed the app as soon
// as initialization tried to resolve the dynamic kernelcache profile.
extern int xpf_start_with_kernel_path(const char *, const char *, const char *);
extern uint64_t xpf_item_resolve(const char *);
extern xpc_object_t xpf_construct_offset_dictionary(const char **);
extern void xpf_stop(void);
extern const char *xpf_get_error(void);
extern char gXPF[];

NSDictionary<NSString *, id> *FacetXPFEvaluateKernelcache(NSString *path, NSError **error) {
    // Newer XPF accepts optional SPTM/TXM paths; Lara's build ignores the
    // additional arguments, so the same call works for both.
    int rc = xpf_start_with_kernel_path(path.fileSystemRepresentation, NULL, NULL);
    if (rc != 0) {
        const char *text = xpf_get_error();
        NSString *message = text ? [NSString stringWithUTF8String:text] : @"XPF start failed";
        if (error) *error = FacetXPFErr(message);
        return nil;
    }

    FacetXPFStatePrefix *state = (FacetXPFStatePrefix *)gXPF;
    const char *sets[] = {"base", "translation", "struct", NULL};
    xpc_object_t xdict = xpf_construct_offset_dictionary(sets);
    NSDictionary *dictionary = xdict ? (NSDictionary *)xdict : @{};
    NSString *dictionaryError = @"";
    if (!xdict) {
        const char *text = xpf_get_error();
        dictionaryError = [NSString stringWithUTF8String:text ?: "offset dictionary failed"];
    }

    uint64_t pointerMask = xpf_item_resolve("kernelConstant.pointer_mask");
    uint64_t t1sz = 0;
    for (uint64_t value = pointerMask; value; value >>= 1) { t1sz += value & 1; }

    NSMutableDictionary<NSString *, id> *result = [NSMutableDictionary dictionary];
    result[@"kernelPath"] = path;
    result[@"kernelVersion"] = state->kernelVersionString ? @(state->kernelVersionString) : @"";
    result[@"darwinVersion"] = state->darwinVersion ? @(state->darwinVersion) : @"";
    result[@"xnuBuild"] = state->xnuBuild ? @(state->xnuBuild) : @"";
    result[@"osVersion"] = state->osVersion ? @(state->osVersion) : @"";
    result[@"kernelBase"] = @(state->kernelBase);
    result[@"kernelEntry"] = @(state->kernelEntry);
    result[@"allproc"] = @(xpf_item_resolve("kernelSymbol.allproc"));
    result[@"kernproc"] = @(xpf_item_resolve("kernelSymbol.kernproc"));
    result[@"rootvnode"] = @(xpf_item_resolve("kernelSymbol.rootvnode"));
    result[@"procStructSize"] = @(xpf_item_resolve("kernelStruct.proc.struct_size"));
    result[@"pointerMask"] = @(pointerMask);
    result[@"t1szBoot"] = @(t1sz);
    result[@"offsetDictionary"] = dictionary;
    result[@"dictionaryError"] = dictionaryError;
    const void *rawKernel = state->decompressedKernel ?: state->mappedKernel;
    size_t rawKernelSize = state->decompressedKernel ? state->decompressedKernelSize : state->kernelSize;
    NSError *profileError = nil;
    NSDictionary *terminusProfile = FacetDeriveTerminusProfile(rawKernel, rawKernelSize, &profileError);
    if (terminusProfile) {
        result[@"terminusProfile"] = terminusProfile;
    } else {
        result[@"terminusProfileError"] = profileError.localizedDescription ?: @"unknown";
    }
    {
        const char *text = xpf_get_error();
        result[@"xpfError"] = text ? @(text) : @"";
    }
    xpf_stop();
    return result;
}
