// SPDX-License-Identifier: GPL-3.0-only
#import "FacetDynamicOffsets.h"
#import <dlfcn.h>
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
        // arm64e.x1 uses the anonymous zero tail immediately before
        // __LINKINFO; older arm64/arm64e targets use the __DATA tail.
        scratch = (text->vmaddr == 0xfffffe000700c000ULL)
            ? linkinfo->vmaddr - 0x3000
            : data->vmaddr + data->vmsize - 0x3000;
    }
    if (valid) {
        uint64_t scratchFile = data->fileoff + (scratch - data->vmaddr);
        if (scratchFile + 0x3000 > blob.size) {
            valid = NO;
        } else {
            for (size_t offset = 0; offset < 0x3000; offset++) {
                if (blob.bytes[scratchFile + offset] != 0) { valid = NO; break; }
            }
        }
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


NSDictionary<NSString *, id> *FacetXPFEvaluateKernelcache(NSString *path, NSError **error) {
    static void *handle = NULL;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        handle = dlopen("@executable_path/Frameworks/libxpf.dylib", RTLD_NOW | RTLD_LOCAL);
    });
    if (!handle) {
        if (error) *error = FacetXPFErr([NSString stringWithUTF8String:dlerror() ?: "libxpf.dylib not found"]);
        return nil;
    }

    // Newer XPF accepts optional SPTM/TXM paths; Lara's build ignores the
    // additional arguments, so the same call works for both.
    int (*start)(const char *, const char *, const char *) = dlsym(handle, "xpf_start_with_kernel_path");
    uint64_t (*resolve)(const char *) = dlsym(handle, "xpf_item_resolve");
    xpc_object_t (*construct)(const char **) = dlsym(handle, "xpf_construct_offset_dictionary");
    void (*stop)(void) = dlsym(handle, "xpf_stop");
    const char *(*getError)(void) = dlsym(handle, "xpf_get_error");
    FacetXPFStatePrefix *state = dlsym(handle, "gXPF");
    if (!start || !resolve || !construct || !stop || !state) {
        if (error) *error = FacetXPFErr(@"Missing XPF exports");
        return nil;
    }

    int rc = start(path.fileSystemRepresentation, NULL, NULL);
    if (rc != 0) {
        NSString *message = getError ? [NSString stringWithUTF8String:getError() ?: "XPF start failed"] : @"XPF start failed";
        if (error) *error = FacetXPFErr(message);
        return nil;
    }

    const char *sets[] = {"base", "translation", "struct", NULL};
    xpc_object_t xdict = construct(sets);
    NSDictionary *dictionary = xdict ? (NSDictionary *)xdict : @{};
    NSString *dictionaryError = @"";
    if (!xdict && getError) {
        dictionaryError = [NSString stringWithUTF8String:getError() ?: "offset dictionary failed"];
    }

    uint64_t pointerMask = resolve("kernelConstant.pointer_mask");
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
    result[@"allproc"] = @(resolve("kernelSymbol.allproc"));
    result[@"kernproc"] = @(resolve("kernelSymbol.kernproc"));
    result[@"rootvnode"] = @(resolve("kernelSymbol.rootvnode"));
    result[@"procStructSize"] = @(resolve("kernelStruct.proc.struct_size"));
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
    if (getError) {
        const char *text = getError();
        result[@"xpfError"] = text ? @(text) : @"";
    }
    stop();
    return result;
}
