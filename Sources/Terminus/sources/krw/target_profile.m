#import "target_profile.h"

#import "krw.h"
#import "FacetDynamicOffsets.h"
#import "grabkernel.h"

#ifndef FACET_DYNAMIC_ONLY
#define FACET_DYNAMIC_ONLY 0
#endif

// Exact-build profiles only. A new entry is generated and validated off-device;
// the app never guesses kernel addresses on an unknown target.
#if !FACET_DYNAMIC_ONLY
static const KRWTargetProfile kProfiles[] = {
    {
        .identifier = "ipad16,1-24B156",
        .machine = "iPad16,1",
        .build = "24B156",
        .capabilities = KRWCapabilityBootKCRead |
            KRWCapabilityBootKCWrite |
            KRWCapabilityUnalignedBufferIO |
            KRWCapabilityExactRelayRestore |
            KRWCapabilityArbitraryMappedRead |
            KRWCapabilityArbitraryMappedWrite |
            KRWCapabilityCrossQwordIO |
            KRWCapabilityCrossPageIO |
            KRWCapabilityNeighborPreserving |
            KRWCapabilityNoTargetZero |
            KRWCapabilityPersistentLifecycle,
        .staticKernelBase = 0xfffffff00700c000ULL,
        .imageSize = 0x45a8000ULL,
        .traceRingBase = 0xfffffff00b56e790ULL,
        .traceRingCounter = 0xfffffff00b586790ULL,
        .scratchBase = 0xfffffff00b583790ULL,
        .scratchSize = 0x3000ULL,
        .textExecBase = 0xfffffff00a840000ULL,
        .textExecProbeSize = 0x100000ULL,
        .hostVMInfo64ControlBase = 0xfffffff00b39c0f0ULL,
        .hostVMInfo64DataBase = 0xfffffff00b42a650ULL,
        .hostVMInfo64Size = 0x1a0,
        // host_statistics64 flavor 3/count 4 selects slot 7. Flavor 5/count
        // 12 selects slot 2 and observes slot 7's backing-pointer field.
        .bulkReadControlBase = 0xfffffff00b39c1e0ULL,
        .bulkReadDataBase = 0xfffffff00b42a8ecULL,
        .bulkReadFlavor = 3,
        .bulkReadCount = 4,
        .bulkReadAckControlBase = 0xfffffff00b39c118ULL,
        .bulkReadAckDataBase = 0xfffffff00b42a7f0ULL,
        .bulkReadAckFlavor = 5,
        .bulkReadAckCount = 12,
        .readPostObjectLinkOffset = 0,
        .readSinkLowPlane = 235,
        .readSinkHighPlane = 236,
        .hwxCPUSubtype = 7,
        .readTemplate = "read_template",
        .readTemplateSize = 65536,
        .readTemplateSHA256 =
            "40105d616b233d7cc629b5ab58f213d419ae00c2840d3d5771ce337b08cb1e24",
        .writeTemplate = "write_max_template",
        .writeTemplateSize = 81920,
        .writeTemplateSHA256 =
            "e42142a4703dc6f575eda8ce3b3044a77a4b35b51b22a731455c3585d188e280",
        .writeLowPlane = 91,
        .writeHighPlane = 92,
        // H16 populateBindIO reads this range before processing the live bind.
        // IDA resolves its strict index check at 0xfffffff008cbeca8; publish
        // the bounded type-10 sentinel instead of relying on stale scratch.
        .exactBindVectorOffset = 0x160,
        .exactWriteTemplate = "write_exact6_template",
        .exactWriteTemplateSize = 81920,
        .exactWriteTemplateSHA256 =
            "8c176a4379c7c7ad30558ba5452c3f1f573f7b3bb430ddff48ae14a08cc8b636",
        .zeroTemplate = "zero_template",
        .zeroTemplateSize = 65536,
        .zeroTemplateSHA256 =
            "2b75edc7f48c90260ede274c2934d835d4e3f9b918fd11e82a9aca9c5af44d63",
        .zeroMapCount = 1,
    },
    {
        .identifier = "iphone12,1-24B156",
        .machine = "iPhone12,1",
        .build = "24B156",
        .capabilities = KRWCapabilityBootKCRead |
            KRWCapabilityBootKCWrite |
            KRWCapabilityUnalignedBufferIO |
            KRWCapabilityExactRelayRestore |
            KRWCapabilityTransientZeroWrite |
            KRWCapabilityArbitraryMappedRead |
            KRWCapabilityArbitraryMappedWrite |
            KRWCapabilityCrossQwordIO |
            KRWCapabilityCrossPageIO |
            KRWCapabilityNeighborPreserving |
            KRWCapabilityPersistentLifecycle,
        .staticKernelBase = 0xfffffff00700c000ULL,
        .imageSize = 0x3fe8000ULL,
        .traceRingBase = 0xfffffff00afb3190ULL,
        .traceRingCounter = 0xfffffff00afcb190ULL,
        // Exact-build kernel __DATA,__bss ends at 0xfffffff00ad9cdb8 while
        // its writable segment ends at 0xfffffff00ada0000.  Use the final
        // page-aligned 0x3000 bytes of that linker padding.  The graphics
        // trace tail and the apparent gap at 0xfffffff00ad80240 are live
        // indexed storage and cannot retain a forged context across a load.
        .scratchBase = 0xfffffff00ad9d000ULL,
        .scratchSize = 0x3000ULL,
        .textExecBase = 0xfffffff00a1a4000ULL,
        .textExecProbeSize = 0x100000ULL,
        .hostVMInfo64ControlBase = 0xfffffff00acd00f0ULL,
        .hostVMInfo64DataBase = 0xfffffff00ad5d650ULL,
        .hostVMInfo64Size = 0x1a0,
        // The 24B156 H12 kernel uses the same slot contract as iPad16,1,
        // with independently resolved table and backing-store addresses.
        .bulkReadControlBase = 0xfffffff00acd01e0ULL,
        .bulkReadDataBase = 0xfffffff00ad5d8ecULL,
        .bulkReadFlavor = 3,
        .bulkReadCount = 4,
        .bulkReadAckControlBase = 0xfffffff00acd0118ULL,
        .bulkReadAckDataBase = 0xfffffff00ad5d7f0ULL,
        .bulkReadAckFlavor = 5,
        .bulkReadAckCount = 12,
        // The PlanarMap helper's immediate frame has x27 at planes 87/88,
        // but restoring it there is too early. The enclosing consumer frame
        // preserves x27 at 235/236 and x19 at 251/252 until the result path.
        .readPostObjectLinkOffset = 0,
        .readSinkLowPlane = 235,
        .readSinkHighPlane = 236,
        // Stock iPhone12,1 H12 sidecars use HWX subtype 3. Both the read and
        // zero carriers are derived from the exact device-native H12 compiler
        // artifact; the remaining write carriers are retargeted after hashing.
        .hwxCPUSubtype = 3,
        .readTemplate = "read_h12_template",
        .readTemplateSize = 65536,
        .readTemplateSHA256 =
            "d877368e572f5f2fb95f4a4597ad199b2cae84e4f7d574418e3272fc045bd20b",
        .writeTemplate = "write_max_template",
        .writeTemplateSize = 81920,
        .writeTemplateSHA256 =
            "e42142a4703dc6f575eda8ce3b3044a77a4b35b51b22a731455c3585d188e280",
        // IDA resolves the H11 bind walk at 0xfffffff00896f01c and its loop
        // limit reload at 0xfffffff00896f38c. With procedure+0xa0 pinned to
        // one, only sentinel slot zero is reachable. The prior index-two
        // panic was a transient-zero corruption of that count, not a need to
        // grow the bounded vector.
        .writeLowPlane = 91,
        .writeHighPlane = 92,
        .exactBindVectorOffset = 0x160,
        .exactWriteTemplate = "write_exact6_template",
        .exactWriteTemplateSize = 81920,
        .exactWriteTemplateSHA256 =
            "8c176a4379c7c7ad30558ba5452c3f1f573f7b3bb430ddff48ae14a08cc8b636",
        .zeroTemplate = "zero_h12_template",
        .zeroTemplateSize = 65536,
        .zeroTemplateSHA256 =
            "f2bd0dbb4838a10763c8ba381cbedc551528b7c7dc40f285e0e1fd6e2fad16dc",
        .zeroMapCount = 1,
    },
    {
        // iPhone 11 Pro (d421ap). Addresses come from its exact 24B156
        // kernelcache; the bulk-cache slots are the only inferred fields.
        .identifier = "iphone12,3-24B156",
        .machine = "iPhone12,3",
        .build = "24B156",
        .capabilities = KRWCapabilityBootKCRead |
            KRWCapabilityBootKCWrite |
            KRWCapabilityUnalignedBufferIO |
            KRWCapabilityExactRelayRestore |
            KRWCapabilityTransientZeroWrite |
            KRWCapabilityArbitraryMappedRead |
            KRWCapabilityArbitraryMappedWrite |
            KRWCapabilityCrossQwordIO |
            KRWCapabilityCrossPageIO |
            KRWCapabilityNeighborPreserving |
            KRWCapabilityPersistentLifecycle,
        .staticKernelBase = 0xfffffff00700c000ULL,
        .imageSize = 0x3ff8000ULL,
        .traceRingBase = 0xfffffff00afc3510ULL,
        .traceRingCounter = 0xfffffff00afdb510ULL,
        .scratchBase = 0xfffffff00adad000ULL,
        .scratchSize = 0x3000ULL,
        .textExecBase = 0xfffffff00a1b4000ULL,
        .textExecProbeSize = 0x100000ULL,
        .hostVMInfo64ControlBase = 0xfffffff00ace00f0ULL,
        .hostVMInfo64DataBase = 0xfffffff00ad6d650ULL,
        .hostVMInfo64Size = 0x1a0,
        .bulkReadControlBase = 0xfffffff00ace01e0ULL,
        .bulkReadDataBase = 0xfffffff00ad6d8ecULL,
        .bulkReadFlavor = 3,
        .bulkReadCount = 4,
        .bulkReadAckControlBase = 0xfffffff00ace0118ULL,
        .bulkReadAckDataBase = 0xfffffff00ad6d7f0ULL,
        .bulkReadAckFlavor = 5,
        .bulkReadAckCount = 12,
        .readPostObjectLinkOffset = 0,
        .readSinkLowPlane = 235,
        .readSinkHighPlane = 236,
        .hwxCPUSubtype = 3,
        .readTemplate = "read_h12_template",
        .readTemplateSize = 65536,
        .readTemplateSHA256 =
            "d877368e572f5f2fb95f4a4597ad199b2cae84e4f7d574418e3272fc045bd20b",
        .writeTemplate = "write_max_template",
        .writeTemplateSize = 81920,
        .writeTemplateSHA256 =
            "e42142a4703dc6f575eda8ce3b3044a77a4b35b51b22a731455c3585d188e280",
        .writeLowPlane = 91,
        .writeHighPlane = 92,
        .exactBindVectorOffset = 0x160,
        .exactWriteTemplate = "write_exact6_template",
        .exactWriteTemplateSize = 81920,
        .exactWriteTemplateSHA256 =
            "8c176a4379c7c7ad30558ba5452c3f1f573f7b3bb430ddff48ae14a08cc8b636",
        .zeroTemplate = "zero_h12_template",
        .zeroTemplateSize = 65536,
        .zeroTemplateSHA256 =
            "f2bd0dbb4838a10763c8ba381cbedc551528b7c7dc40f285e0e1fd6e2fad16dc",
        .zeroMapCount = 1,
    },
    {
        // A13 (iPhone12,8) on 27.2.1.  The exact-build ANE driver is
        // byte-identical to iPhone12,1/24B156, so the carriers and sink
        // planes below are the runtime-validated H12 set.  Kernel addresses
        // are derived from the raw 24B156 iPhone12,8 kernelcache.
        .identifier = "iphone12,8-24B156",
        .machine = "iPhone12,8",
        .build = "24B156",
        .capabilities = KRWCapabilityBootKCRead |
            KRWCapabilityBootKCWrite |
            KRWCapabilityUnalignedBufferIO |
            KRWCapabilityExactRelayRestore |
            KRWCapabilityTransientZeroWrite |
            KRWCapabilityArbitraryMappedRead |
            KRWCapabilityArbitraryMappedWrite |
            KRWCapabilityCrossQwordIO |
            KRWCapabilityCrossPageIO |
            KRWCapabilityNeighborPreserving |
            KRWCapabilityPersistentLifecycle,
        .staticKernelBase = 0xfffffff00700c000ULL,
        // __LINKINFO begins at 0xfffffff00af5c000, the same measured image
        // boundary convention as the 24A446 profile below.
        .imageSize = 0x3f50000ULL,
        // The ring itself is never dereferenced on H12; these are writable
        // __bss padding words just before the scratch window, and the
        // counter deliberately sits below scratchBase so a read setup does
        // not clobber the forged context.
        .traceRingBase = 0xfffffff00ad04e00ULL,
        .traceRingCounter = 0xfffffff00ad04f00ULL,
        // Exact-build kernel __DATA,__bss ends at 0xfffffff00ad04db8 while
        // its writable segment ends at 0xfffffff00ad08000.  Use the final
        // page-aligned 0x3000 bytes of that linker padding.
        .scratchBase = 0xfffffff00ad05000ULL,
        .scratchSize = 0x3000ULL,
        .textExecBase = 0xfffffff00a110000ULL,
        .textExecProbeSize = 0x100000ULL,
        // host_statistics64 cache table at 0xfffffff00ac380c8, stride 0x28.
        // Entry 1 (HOST_VM_INFO64) points at 0xfffffff00acc5650; the table
        // fixups give the same flavor-3 and flavor-5 bulk entries as 24B156.
        .hostVMInfo64ControlBase = 0xfffffff00ac380f0ULL,
        .hostVMInfo64DataBase = 0xfffffff00acc5650ULL,
        .hostVMInfo64Size = 0x1a0,
        .bulkReadControlBase = 0xfffffff00ac381e0ULL,
        // The flavor-3/5 chained fixups resolve against the fileset image
        // base 0xfffffff007004000, 0x8000 below the kernel __TEXT vmaddr.
        .bulkReadDataBase = 0xfffffff00acc58ecULL,
        .bulkReadFlavor = 3,
        .bulkReadCount = 4,
        .bulkReadAckControlBase = 0xfffffff00ac38118ULL,
        .bulkReadAckDataBase = 0xfffffff00acc57f0ULL,
        .bulkReadAckFlavor = 5,
        .bulkReadAckCount = 12,
        .readPostObjectLinkOffset = 0,
        .readSinkLowPlane = 235,
        .readSinkHighPlane = 236,
        .hwxCPUSubtype = 3,
        .readTemplate = "read_h12_template",
        .readTemplateSize = 65536,
        .readTemplateSHA256 =
            "d877368e572f5f2fb95f4a4597ad199b2cae84e4f7d574418e3272fc045bd20b",
        .writeTemplate = "write_max_template",
        .writeTemplateSize = 81920,
        .writeTemplateSHA256 =
            "e42142a4703dc6f575eda8ce3b3044a77a4b35b51b22a731455c3585d188e280",
        .writeLowPlane = 91,
        .writeHighPlane = 92,
        .exactBindVectorOffset = 0x160,
        .exactWriteTemplate = "write_exact6_template",
        .exactWriteTemplateSize = 81920,
        .exactWriteTemplateSHA256 =
            "8c176a4379c7c7ad30558ba5452c3f1f573f7b3bb430ddff48ae14a08cc8b636",
        .zeroTemplate = "zero_h12_template",
        .zeroTemplateSize = 65536,
        .zeroTemplateSHA256 =
            "f2bd0dbb4838a10763c8ba381cbedc551528b7c7dc40f285e0e1fd6e2fad16dc",
        .zeroMapCount = 1,
    },
    {
        // A13 (iPhone12,8). Same H12 ANE generation as iPhone12,1; all
        // offsets below are derived from the exact raw 24A446 kernelcache.
        .identifier = "iphone12,8-24A446",
        .machine = "iPhone12,8",
        .build = "24A446",
        .capabilities = KRWCapabilityBootKCRead |
            KRWCapabilityBootKCWrite |
            KRWCapabilityUnalignedBufferIO |
            KRWCapabilityExactRelayRestore |
            KRWCapabilityTransientZeroWrite |
            KRWCapabilityArbitraryMappedRead |
            KRWCapabilityArbitraryMappedWrite |
            KRWCapabilityCrossQwordIO |
            KRWCapabilityCrossPageIO |
            KRWCapabilityNeighborPreserving |
            KRWCapabilityPersistentLifecycle,
        .staticKernelBase = 0xfffffff00700c000ULL,
        .imageSize = 0x3f0c000ULL,
        .traceRingBase = 0xfffffff00aed8b80ULL,
        .traceRingCounter = 0xfffffff00aef0b80ULL,
        // Exact-build kernel __DATA,__bss ends at 0xfffffff00acc4cc8 while
        // its writable segment ends at 0xfffffff00acc8000.  Use the final
        // page-aligned 0x3000 bytes of that linker padding.
        .scratchBase = 0xfffffff00acc5000ULL,
        .scratchSize = 0x3000ULL,
        .textExecBase = 0xfffffff00a0d4000ULL,
        .textExecProbeSize = 0x100000ULL,
        // host_statistics64 cache table is at 0xfffffff00abf80c8, stride
        // 0x28.  Entry 1 (HOST_VM_INFO64) stores its data pointer to
        // 0xfffffff00ac8d650; the table's fixups give the bulk entries.
        .hostVMInfo64ControlBase = 0xfffffff00abf80f0ULL,
        .hostVMInfo64DataBase = 0xfffffff00ac8d650ULL,
        .hostVMInfo64Size = 0x1a0,
        // Flavor 3 selects table index 7; flavor 5 selects index 2.
        .bulkReadControlBase = 0xfffffff00abf81e0ULL,
        .bulkReadDataBase = 0xfffffff00ac8d8ecULL,
        .bulkReadFlavor = 3,
        .bulkReadCount = 4,
        .bulkReadAckControlBase = 0xfffffff00abf8118ULL,
        .bulkReadAckDataBase = 0xfffffff00ac8d7f0ULL,
        .bulkReadAckFlavor = 5,
        .bulkReadAckCount = 12,
        // H12 uses the same legacy pair as iPhone12,1, with planes 235/236.
        .readPostObjectLinkOffset = 0,
        .readSinkLowPlane = 235,
        .readSinkHighPlane = 236,
        .hwxCPUSubtype = 3,
        .readTemplate = "read_h12_template",
        .readTemplateSize = 65536,
        .readTemplateSHA256 =
            "d877368e572f5f2fb95f4a4597ad199b2cae84e4f7d574418e3272fc045bd20b",
        .writeTemplate = "write_max_template",
        .writeTemplateSize = 81920,
        .writeTemplateSHA256 =
            "e42142a4703dc6f575eda8ce3b3044a77a4b35b51b22a731455c3585d188e280",
        .writeLowPlane = 91,
        .writeHighPlane = 92,
        .exactBindVectorOffset = 0x160,
        .exactWriteTemplate = "write_exact6_template",
        .exactWriteTemplateSize = 81920,
        .exactWriteTemplateSHA256 =
            "8c176a4379c7c7ad30558ba5452c3f1f573f7b3bb430ddff48ae14a08cc8b636",
        .zeroTemplate = "zero_h12_template",
        .zeroTemplateSize = 65536,
        .zeroTemplateSHA256 =
            "f2bd0dbb4838a10763c8ba381cbedc551528b7c7dc40f285e0e1fd6e2fad16dc",
        .zeroMapCount = 1,
    },
    {
        // A20 Pro (iPhone19,2) on 27.0.1.  Every kernel address below comes
        // from the exact 24A446 arm64e.x1 release kernelcache.  The H16 ANE
        // parser's complete caller chain retains the H18 carrier geometry:
        // x26 at planes 237/238 for reads, x24 at 93/94 for UMAX, and x29 at
        // 105/106 for the bounded zero store.
        .identifier = "iphone19,2-24A446",
        .machine = "iPhone19,2",
        .build = "24A446",
        .capabilities = KRWCapabilityBootKCRead |
            KRWCapabilityBootKCWrite |
            KRWCapabilityUnalignedBufferIO |
            KRWCapabilityExactRelayRestore |
            KRWCapabilityTransientZeroWrite |
            KRWCapabilityArbitraryMappedRead |
            KRWCapabilityArbitraryMappedWrite |
            KRWCapabilityCrossQwordIO |
            KRWCapabilityCrossPageIO |
            KRWCapabilityNeighborPreserving |
            KRWCapabilityPersistentLifecycle,
        .staticKernelBase = 0xfffffe000700c000ULL,
        .imageSize = 0x49e0000ULL,
        .traceRingBase = 0xfffffe000b9a5c68ULL,
        .traceRingCounter = 0xfffffe000b9bdc68ULL,
        // Final three page-aligned, zero-filled and unreferenced pages of the
        // anonymous writable prelink tail immediately before __LINKINFO.
        .scratchBase = 0xfffffe000b9e9000ULL,
        .scratchSize = 0x3000ULL,
        .textExecBase = 0xfffffe000ab7c000ULL,
        .textExecProbeSize = 0x100000ULL,
        .hostVMInfo64ControlBase = 0xfffffe000b740128ULL,
        .hostVMInfo64DataBase = 0xfffffe000b841030ULL,
        .hostVMInfo64Size = 0x1a0,
        .bulkReadControlBase = 0xfffffe000b740218ULL,
        .bulkReadDataBase = 0xfffffe000b8412ccULL,
        .bulkReadFlavor = 3,
        .bulkReadCount = 4,
        .bulkReadAckControlBase = 0xfffffe000b740150ULL,
        .bulkReadAckDataBase = 0xfffffe000b8411d0ULL,
        .bulkReadAckFlavor = 5,
        .bulkReadAckCount = 12,
        .readPostObjectLinkOffset = 0x2710,
        .readSinkLowPlane = 237,
        .readSinkHighPlane = 238,
        .hwxCPUSubtype = 11,
        .readTemplate = "read_template",
        .readTemplateSize = 65536,
        .readTemplateSHA256 =
            "40105d616b233d7cc629b5ab58f213d419ae00c2840d3d5771ce337b08cb1e24",
        .writeTemplate = "write_max_template",
        .writeTemplateSize = 81920,
        .writeTemplateSHA256 =
            "e42142a4703dc6f575eda8ce3b3044a77a4b35b51b22a731455c3585d188e280",
        .writeLowPlane = 93,
        .writeHighPlane = 94,
        .exactBindVectorOffset = 0x160,
        .exactWriteTemplate = "write_exact6_template",
        .exactWriteTemplateSize = 81920,
        .exactWriteTemplateSHA256 =
            "8c176a4379c7c7ad30558ba5452c3f1f573f7b3bb430ddff48ae14a08cc8b636",
        .zeroTemplate = "zero_h18_template",
        .zeroTemplateSize = 81920,
        .zeroTemplateSHA256 =
            "c12e9328a4a7a0c16a402ad9a9706ba77c3a480853ebaab8f4db116c8747b83d",
        .zeroMapCount = 2,
    },
    {
        // A20 Pro Max (iPhone19,7) on 27.0.1.  OffsetFinder2 derives the same
        // 24A446 kernelcache addresses and H16 geometry as the iPhone19,2 row
        // above; kept as its own exact machine/build entry.
        .identifier = "iphone19,7-24A446",
        .machine = "iPhone19,7",
        .build = "24A446",
        .capabilities = KRWCapabilityBootKCRead |
            KRWCapabilityBootKCWrite |
            KRWCapabilityUnalignedBufferIO |
            KRWCapabilityExactRelayRestore |
            KRWCapabilityTransientZeroWrite |
            KRWCapabilityArbitraryMappedRead |
            KRWCapabilityArbitraryMappedWrite |
            KRWCapabilityCrossQwordIO |
            KRWCapabilityCrossPageIO |
            KRWCapabilityNeighborPreserving |
            KRWCapabilityPersistentLifecycle,
        .staticKernelBase = 0xfffffe000700c000ULL,
        .imageSize = 0x49e0000ULL,
        .traceRingBase = 0xfffffe000b9a5c68ULL,
        .traceRingCounter = 0xfffffe000b9bdc68ULL,
        .scratchBase = 0xfffffe000b9e9000ULL,
        .scratchSize = 0x3000ULL,
        .textExecBase = 0xfffffe000ab7c000ULL,
        .textExecProbeSize = 0x100000ULL,
        .hostVMInfo64ControlBase = 0xfffffe000b740128ULL,
        .hostVMInfo64DataBase = 0xfffffe000b841030ULL,
        .hostVMInfo64Size = 0x1a0,
        .bulkReadControlBase = 0xfffffe000b740218ULL,
        .bulkReadDataBase = 0xfffffe000b8412ccULL,
        .bulkReadFlavor = 3,
        .bulkReadCount = 4,
        .bulkReadAckControlBase = 0xfffffe000b740150ULL,
        .bulkReadAckDataBase = 0xfffffe000b8411d0ULL,
        .bulkReadAckFlavor = 5,
        .bulkReadAckCount = 12,
        .readPostObjectLinkOffset = 0x2710,
        .readSinkLowPlane = 237,
        .readSinkHighPlane = 238,
        .hwxCPUSubtype = 11,
        .readTemplate = "read_template",
        .readTemplateSize = 65536,
        .readTemplateSHA256 =
            "40105d616b233d7cc629b5ab58f213d419ae00c2840d3d5771ce337b08cb1e24",
        .writeTemplate = "write_max_template",
        .writeTemplateSize = 81920,
        .writeTemplateSHA256 =
            "e42142a4703dc6f575eda8ce3b3044a77a4b35b51b22a731455c3585d188e280",
        .writeLowPlane = 93,
        .writeHighPlane = 94,
        .exactBindVectorOffset = 0x160,
        .exactWriteTemplate = "write_exact6_template",
        .exactWriteTemplateSize = 81920,
        .exactWriteTemplateSHA256 =
            "8c176a4379c7c7ad30558ba5452c3f1f573f7b3bb430ddff48ae14a08cc8b636",
        .zeroTemplate = "zero_h18_template",
        .zeroTemplateSize = 81920,
        .zeroTemplateSHA256 =
            "c12e9328a4a7a0c16a402ad9a9706ba77c3a480853ebaab8f4db116c8747b83d",
        .zeroMapCount = 2,
    },
    {
        .identifier = "iphone19,4-24A94425",
        .machine = "iPhone19,4",
        .build = "24A94425",
        .capabilities = KRWCapabilityBootKCRead |
            KRWCapabilityBootKCWrite |
            KRWCapabilityUnalignedBufferIO |
            KRWCapabilityExactRelayRestore |
            KRWCapabilityTransientZeroWrite |
            KRWCapabilityArbitraryMappedRead |
            KRWCapabilityArbitraryMappedWrite |
            KRWCapabilityCrossQwordIO |
            KRWCapabilityCrossPageIO |
            KRWCapabilityNeighborPreserving |
            KRWCapabilityPersistentLifecycle,
        .staticKernelBase = 0xfffffe000700c000ULL,
        .imageSize = 0x49e4000ULL,
        .traceRingBase = 0xfffffe000b9a9c68ULL,
        .traceRingCounter = 0xfffffe000b9c1c68ULL,
        // The final 0x3000 bytes of anonymous writable prelink padding.
        // Zword reports no owning fileset image; IDA maps it as the zeroed,
        // unreferenced tail immediately before __LINKINFO.
        .scratchBase = 0xfffffe000b9ed000ULL,
        .scratchSize = 0x3000ULL,
        .textExecBase = 0xfffffe000ab80000ULL,
        .textExecProbeSize = 0x100000ULL,
        .hostVMInfo64ControlBase = 0xfffffe000b744128ULL,
        .hostVMInfo64DataBase = 0xfffffe000b845030ULL,
        .hostVMInfo64Size = 0x1a0,
        .bulkReadControlBase = 0xfffffe000b744218ULL,
        .bulkReadDataBase = 0xfffffe000b8452ccULL,
        .bulkReadFlavor = 3,
        .bulkReadCount = 4,
        .bulkReadAckControlBase = 0xfffffe000b744150ULL,
        .bulkReadAckDataBase = 0xfffffe000b8451d0ULL,
        .bulkReadAckFlavor = 5,
        .bulkReadAckCount = 12,
        // The 24A94425 caller dereferences this two-pointer pair after the ANE
        // parser returns: auxiliary state first, then target - 0x40.  Its
        // result object is x26, one saved-register slot after the legacy x27
        // sink used by 24B156.
        .readPostObjectLinkOffset = 0x2710,
        .readSinkLowPlane = 237,
        .readSinkHighPlane = 238,
        .hwxCPUSubtype = 11,
        .readTemplate = "read_template",
        .readTemplateSize = 65536,
        .readTemplateSHA256 =
            "40105d616b233d7cc629b5ab58f213d419ae00c2840d3d5771ce337b08cb1e24",
        .writeTemplate = "write_max_template",
        .writeTemplateSize = 81920,
        .writeTemplateSHA256 =
            "e42142a4703dc6f575eda8ce3b3044a77a4b35b51b22a731455c3585d188e280",
        .writeLowPlane = 93,
        .writeHighPlane = 94,
        .exactBindVectorOffset = 0x160,
        .exactWriteTemplate = "write_exact6_template",
        .exactWriteTemplateSize = 81920,
        .exactWriteTemplateSHA256 =
            "8c176a4379c7c7ad30558ba5452c3f1f573f7b3bb430ddff48ae14a08cc8b636",
        .zeroTemplate = "zero_h18_template",
        .zeroTemplateSize = 81920,
        .zeroTemplateSHA256 =
            "c12e9328a4a7a0c16a402ad9a9706ba77c3a480853ebaab8f4db116c8747b83d",
        .zeroMapCount = 2,
    },
    {
        .identifier = "iphone19,4-24C65",
        .machine = "iPhone19,4",
        .build = "24C65",
        .capabilities = KRWCapabilityPersistentLifecycle,
        .staticKernelBase = 0xfffffe000700c000ULL,
        .imageSize = 0x4a6c000ULL,
        .traceRingBase = 0xfffffe000ba32690ULL,
        .traceRingCounter = 0xfffffe000ba4a690ULL,
        .scratchBase = 0xfffffe000ba47690ULL,
        .scratchSize = 0x3000ULL,
        .textExecBase = 0xfffffe000abf4000ULL,
        .textExecProbeSize = 0x100000ULL,
        .hostVMInfo64ControlBase = 0xfffffe000b7cc130ULL,
        .hostVMInfo64DataBase = 0xfffffe000b8cd008ULL,
        .hostVMInfo64Size = 0x1a0,
        .readPostObjectLinkOffset = 0,
        .readSinkLowPlane = 235,
        .readSinkHighPlane = 236,
        .hwxCPUSubtype = 11,
        .readTemplate = "read_template",
        .readTemplateSize = 65536,
        .readTemplateSHA256 =
            "40105d616b233d7cc629b5ab58f213d419ae00c2840d3d5771ce337b08cb1e24",
        .writeTemplate = "write_max_template",
        .writeTemplateSize = 81920,
        .writeTemplateSHA256 =
            "e42142a4703dc6f575eda8ce3b3044a77a4b35b51b22a731455c3585d188e280",
        .writeLowPlane = 0,
        .writeHighPlane = 0,
        .exactBindVectorOffset = 0,
        .exactWriteTemplate = "write_exact6_template",
        .exactWriteTemplateSize = 81920,
        .exactWriteTemplateSHA256 =
            "8c176a4379c7c7ad30558ba5452c3f1f573f7b3bb430ddff48ae14a08cc8b636",
        .zeroTemplate = "zero_template",
        .zeroTemplateSize = 65536,
        .zeroTemplateSHA256 =
            "2b75edc7f48c90260ede274c2934d835d4e3f9b918fd11e82a9aca9c5af44d63",
        .zeroMapCount = 1,
    },
};
#endif

static const KRWTargetProfile *KRWStaticProfileFind(NSString *machine, NSString *build) {
#if FACET_DYNAMIC_ONLY
    return NULL;
#else
    for (size_t i = 0; i < sizeof(kProfiles) / sizeof(kProfiles[0]); ++i) {
        const KRWTargetProfile *profile = &kProfiles[i];
        if ([machine isEqualToString:@(profile->machine)] &&
            [build isEqualToString:@(profile->build)]) return profile;
    }
    return NULL;
#endif
}

static uint64_t DynamicNumber(NSDictionary *dictionary, NSString *key) {
    return [dictionary[key] unsignedLongLongValue];
}

// Machine is only used to select a validated ANE family. All XNU addresses
// still come from the exact kernelcache; this is not an address allowlist.
static uint32_t DynamicHWXFamily(NSString *machine) {
    if ([machine hasPrefix:@"iPhone11,"] || [machine hasPrefix:@"iPad11,"]) return 1;
    if ([machine hasPrefix:@"iPhone12,"] || [machine hasPrefix:@"iPad12,"]) return 3;
    if ([machine hasPrefix:@"iPhone13,"] || [machine hasPrefix:@"iPad13,"]) return 4;
    if ([machine hasPrefix:@"iPhone14,"] || [machine hasPrefix:@"iPad14,"]) return 5;
    if ([machine hasPrefix:@"iPhone15,"] || [machine hasPrefix:@"iPad15,"]) return 6;
    if ([machine hasPrefix:@"iPhone16,"] || [machine hasPrefix:@"iPad16,"]) return 7;
    if ([machine hasPrefix:@"iPhone17,"] || [machine hasPrefix:@"iPad17,"]) return 9;
    if ([machine hasPrefix:@"iPhone18,"] || [machine hasPrefix:@"iPad18,"]) return 10;
    if ([machine hasPrefix:@"iPhone19,"] || [machine hasPrefix:@"iPad19,"]) return 11;
    return 0;
}

static BOOL DynamicPopulateGeometry(KRWTargetProfile *profile, uint32_t family, NSString *build) {
    const uint64_t common = KRWCapabilityBootKCRead | KRWCapabilityBootKCWrite |
        KRWCapabilityUnalignedBufferIO | KRWCapabilityExactRelayRestore |
        KRWCapabilityArbitraryMappedRead | KRWCapabilityArbitraryMappedWrite |
        KRWCapabilityCrossQwordIO | KRWCapabilityCrossPageIO |
        KRWCapabilityNeighborPreserving | KRWCapabilityPersistentLifecycle;
    profile->hwxCPUSubtype = family;
    profile->exactBindVectorOffset = 0x160;
    profile->readTemplateSize = 65536;
    profile->writeTemplate = "write_max_template";
    profile->writeTemplateSize = 81920;
    profile->writeTemplateSHA256 = "e42142a4703dc6f575eda8ce3b3044a77a4b35b51b22a731455c3585d188e280";
    profile->exactWriteTemplate = "write_exact6_template";
    profile->exactWriteTemplateSize = 81920;
    profile->exactWriteTemplateSHA256 = "8c176a4379c7c7ad30558ba5452c3f1f573f7b3bb430ddff48ae14a08cc8b636";
    if (family == 3) {
        profile->capabilities = common | KRWCapabilityTransientZeroWrite;
        profile->readSinkLowPlane = 235;
        profile->readSinkHighPlane = 236;
        profile->readTemplate = "read_h12_template";
        profile->readTemplateSHA256 = "d877368e572f5f2fb95f4a4597ad199b2cae84e4f7d574418e3272fc045bd20b";
        profile->writeLowPlane = 91;
        profile->writeHighPlane = 92;
        profile->zeroTemplate = "zero_h12_template";
        profile->zeroTemplateSize = 65536;
        profile->zeroTemplateSHA256 = "f2bd0dbb4838a10763c8ba381cbedc551528b7c7dc40f285e0e1fd6e2fad16dc";
        profile->zeroMapCount = 1;
        return YES;
    }
    if (family == 7) {
        profile->capabilities = common | KRWCapabilityNoTargetZero;
        profile->readSinkLowPlane = 235;
        profile->readSinkHighPlane = 236;
        profile->readTemplate = "read_template";
        profile->readTemplateSHA256 = "40105d616b233d7cc629b5ab58f213d419ae00c2840d3d5771ce337b08cb1e24";
        profile->writeLowPlane = 91;
        profile->writeHighPlane = 92;
        profile->zeroTemplate = "zero_template";
        profile->zeroTemplateSize = 65536;
        profile->zeroTemplateSHA256 = "2b75edc7f48c90260ede274c2934d835d4e3f9b918fd11e82a9aca9c5af44d63";
        profile->zeroMapCount = 1;
        return YES;
    }
    if (family == 9 || family == 10) {
        BOOL lateBuild = [build hasPrefix:@"24B"];
        profile->readSinkLowPlane = 237;
        profile->readSinkHighPlane = 238;
        profile->writeLowPlane = lateBuild ? 91 : 93;
        profile->writeHighPlane = lateBuild ? 92 : 94;
        if (!lateBuild) {
            // Cyanide-Terminus beta-1 independently applied real tweaks on
            // iPhone18,2/24A446 with this H18g carrier route. Facet resolves
            // every address from the exact kernelcache; only ANE geometry is
            // shared. The release is hardware evidence for iPhone18,2, not a
            // blanket validation of H17 or Air.
            profile->capabilities = common | KRWCapabilityTransientZeroWrite;
            profile->readPostObjectLinkOffset = 0x2710;
            profile->readTemplate = "read_template";
            profile->readTemplateSHA256 =
                "40105d616b233d7cc629b5ab58f213d419ae00c2840d3d5771ce337b08cb1e24";
            profile->zeroTemplate = "zero_h18_template";
            profile->zeroTemplateSize = 81920;
            profile->zeroTemplateSHA256 =
                "c12e9328a4a7a0c16a402ad9a9706ba77c3a480853ebaab8f4db116c8747b83d";
            profile->zeroMapCount = 2;
        } else {
            // The 24B caller uses its native sibling carriers. Keep these
            // distinct from the early H18g route instead of rewriting plane
            // numbers and assuming the whole parser is identical.
            profile->capabilities = common | KRWCapabilityNoTargetZero;
            profile->readPostObjectLinkOffset = 0;
            profile->readTemplate = family == 9 ? "read_s9_template" : "read_s10_template";
            profile->readTemplateSHA256 = family == 9
                ? "87ded250e2962d0ca0831c8c9eb0a189481e6522b9f509feba7fcc4625a0ad91"
                : "de8938698eaa106637d8082fb6c2e120b5ebad855eec26caf56160d721c0eb7c";
            profile->zeroTemplate = family == 9 ? "zero_s9_template" : "zero_s10_template";
            profile->zeroTemplateSize = 65536;
            profile->zeroTemplateSHA256 = family == 9
                ? "9c04e4cff00cd8635cbf1cb25544193eb613a52d53461d7d3206fe166ff65cfe"
                : "28d98dcf58375515988aa6e2bc721af5a4713a29507e1abfa4ad4bdb532ad2fd";
            profile->zeroMapCount = 1;
        }
        return YES;
    }
    if (family == 4 || family == 5 || family == 6) {
        // Exact sibling templates published for H13/H14/H15. The old generic
        // H16 carrier was both the wrong parser geometry and a panic source.
        BOOL lateBuild = [build hasPrefix:@"24B"];
        profile->capabilities = common | KRWCapabilityNoTargetZero;
        profile->readPostObjectLinkOffset = lateBuild ? 0 : 0x2710;
        profile->readSinkLowPlane = 237;
        profile->readSinkHighPlane = 238;
        profile->writeLowPlane = lateBuild ? 91 : 93;
        profile->writeHighPlane = lateBuild ? 92 : 94;
        if (family == 4) {
            profile->readTemplate = "read_s4_template";
            profile->readTemplateSHA256 = "33c2fa3e3ec07e7edb7c69f44db9980f0ce341d915b0d82d60f5d037522973a0";
            profile->zeroTemplate = "zero_s4_template";
            profile->zeroTemplateSHA256 = "6c23e162d4ac06c92fb962f164aa2db35feaef1a6814e0fc3d024ea2a00fdb0a";
        } else if (family == 5) {
            profile->readTemplate = "read_s5_template";
            profile->readTemplateSHA256 = "ef3ebb89ef0c1b8b6cbd6abbe72ec41566f9999e97697b9d76639006173b27c5";
            profile->zeroTemplate = "zero_s5_template";
            profile->zeroTemplateSHA256 = "6b0c943a9b5549ab0fc09b2e74ced549f70cb5cbee89050a6475ea4dada0c8fc";
        } else {
            profile->readTemplate = "read_s6_template";
            profile->readTemplateSHA256 = "51f58675461f9581c129241d1a24dd031802d291e31c96b8470df7eb5407ba9a";
            profile->zeroTemplate = "zero_s6_template";
            profile->zeroTemplateSHA256 = "033b23a9b4f4d9cca3fd2621b0ffca87e0aa706f16e91f66a9d2d991206ff931";
        }
        profile->zeroTemplateSize = 65536;
        profile->zeroMapCount = 1;
        return YES;
    }
    if (family == 1) {
        // H11 has no native s-template in this build. Keep its candidate
        // geometry, but it is not part of the supported test matrix.
        profile->capabilities = common | KRWCapabilityNoTargetZero;
        profile->readSinkLowPlane = 235;
        profile->readSinkHighPlane = 236;
        profile->readTemplate = "read_template";
        profile->readTemplateSHA256 = "40105d616b233d7cc629b5ab58f213d419ae00c2840d3d5771ce337b08cb1e24";
        profile->writeLowPlane = 91;
        profile->writeHighPlane = 92;
        profile->zeroTemplate = "zero_template";
        profile->zeroTemplateSize = 65536;
        profile->zeroTemplateSHA256 = "2b75edc7f48c90260ede274c2934d835d4e3f9b918fd11e82a9aca9c5af44d63";
        profile->zeroMapCount = 1;
        return YES;
    }
    if (family == 11) {
        profile->capabilities = common | KRWCapabilityTransientZeroWrite;
        profile->readPostObjectLinkOffset = [build isEqualToString:@"24C65"] ? 0 : 0x2710;
        profile->readSinkLowPlane = [build isEqualToString:@"24C65"] ? 235 : 237;
        profile->readSinkHighPlane = [build isEqualToString:@"24C65"] ? 236 : 238;
        profile->readTemplate = "read_template";
        profile->readTemplateSHA256 = "40105d616b233d7cc629b5ab58f213d419ae00c2840d3d5771ce337b08cb1e24";
        profile->writeLowPlane = [build isEqualToString:@"24C65"] ? 0 : 93;
        profile->writeHighPlane = [build isEqualToString:@"24C65"] ? 0 : 94;
        profile->zeroTemplate = [build isEqualToString:@"24C65"] ? "zero_template" : "zero_h18_template";
        profile->zeroTemplateSize = [build isEqualToString:@"24C65"] ? 65536 : 81920;
        profile->zeroTemplateSHA256 = [build isEqualToString:@"24C65"] ?
            "2b75edc7f48c90260ede274c2934d835d4e3f9b918fd11e82a9aca9c5af44d63" :
            "c12e9328a4a7a0c16a402ad9a9706ba77c3a480853ebaab8f4db116c8747b83d";
        profile->zeroMapCount = [build isEqualToString:@"24C65"] ? 1 : 2;
        if ([build isEqualToString:@"24C65"]) {
            profile->capabilities = KRWCapabilityPersistentLifecycle;
            profile->exactBindVectorOffset = 0;
        }
        return YES;
    }
    return NO;
}

static BOOL DynamicProfilesEqual(const KRWTargetProfile *a, const KRWTargetProfile *b) {
    if (!a || !b) return NO;
    __block BOOL equal = YES;
#define CHECK_NUM(field) if (a->field != b->field) { \
    NSLog(@"KRW dynamic profile mismatch %s: dynamic=0x%llx static=0x%llx", #field, \
        (unsigned long long)a->field, (unsigned long long)b->field); equal = NO; }
#define CHECK_STR(field) if (strcmp(a->field ?: "", b->field ?: "")) { \
    NSLog(@"KRW dynamic profile mismatch %s: dynamic=%s static=%s", #field, a->field, b->field); equal = NO; }
    CHECK_NUM(capabilities)
    CHECK_NUM(staticKernelBase) CHECK_NUM(imageSize)
    CHECK_NUM(traceRingBase) CHECK_NUM(traceRingCounter)
    CHECK_NUM(scratchBase) CHECK_NUM(scratchSize)
    CHECK_NUM(textExecBase) CHECK_NUM(textExecProbeSize)
    CHECK_NUM(hostVMInfo64ControlBase) CHECK_NUM(hostVMInfo64DataBase) CHECK_NUM(hostVMInfo64Size)
    CHECK_NUM(bulkReadControlBase) CHECK_NUM(bulkReadDataBase)
    CHECK_NUM(bulkReadFlavor) CHECK_NUM(bulkReadCount)
    CHECK_NUM(bulkReadAckControlBase) CHECK_NUM(bulkReadAckDataBase)
    CHECK_NUM(bulkReadAckFlavor) CHECK_NUM(bulkReadAckCount)
    CHECK_NUM(readPostObjectLinkOffset) CHECK_NUM(readSinkLowPlane) CHECK_NUM(readSinkHighPlane)
    CHECK_NUM(hwxCPUSubtype)
    CHECK_STR(readTemplate) CHECK_NUM(readTemplateSize) CHECK_STR(readTemplateSHA256)
    CHECK_STR(writeTemplate) CHECK_NUM(writeTemplateSize) CHECK_STR(writeTemplateSHA256)
    CHECK_NUM(writeLowPlane) CHECK_NUM(writeHighPlane) CHECK_NUM(exactBindVectorOffset)
    CHECK_STR(exactWriteTemplate) CHECK_NUM(exactWriteTemplateSize) CHECK_STR(exactWriteTemplateSHA256)
    CHECK_STR(zeroTemplate) CHECK_NUM(zeroTemplateSize) CHECK_STR(zeroTemplateSHA256)
    CHECK_NUM(zeroMapCount)
#undef CHECK_NUM
#undef CHECK_STR
    return equal;
}

static NSString *gDynamicProfileLastError = nil;

static const KRWTargetProfile *DynamicProfileFind(NSString *machine, NSString *build) {
  @synchronized (@"com.huami.facet.dynamic-profile-resolver") {
    gDynamicProfileLastError = nil;
    static NSMutableDictionary<NSString *, NSValue *> *cache = nil;
    NSString *identifier = [NSString stringWithFormat:@"%@-%@",
        machine.lowercaseString, build.lowercaseString];
    @synchronized (identifier) {
        if (!cache) cache = [NSMutableDictionary dictionary];
        NSValue *saved = cache[identifier];
        if (saved) return saved.pointerValue;
    }
    NSURL *caches = [[[NSFileManager defaultManager] URLsForDirectory:NSCachesDirectory
        inDomains:NSUserDomainMask] firstObject];
    NSURL *directory = [caches URLByAppendingPathComponent:@"Kernelcaches" isDirectory:YES];
    [[NSFileManager defaultManager] createDirectoryAtURL:directory withIntermediateDirectories:YES
        attributes:nil error:nil];
    NSString *name = [NSString stringWithFormat:@"kernelcache.%@.im4p", identifier];
    NSURL *url = [directory URLByAppendingPathComponent:name];
    NSString *documents = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    NSString *documentCache = [documents stringByAppendingPathComponent:@"kernelcache"];
    if (![[NSFileManager defaultManager] fileExistsAtPath:url.path]) {
        NSString *canonical = identifier;
        if ([machine isEqualToString:@"iPhone18,1"] || [machine isEqualToString:@"iPhone18,2"] ||
            [machine isEqualToString:@"iPhone18,3"]) {
            canonical = [NSString stringWithFormat:@"iphone18,3-%@", build.lowercaseString];
        }
        NSString *bundled = [[NSBundle mainBundle] pathForResource:
            [NSString stringWithFormat:@"kernelcache.%@", identifier] ofType:nil];
        if (!bundled.length && ![canonical isEqualToString:identifier]) {
            bundled = [[NSBundle mainBundle] pathForResource:
                [NSString stringWithFormat:@"kernelcache.%@", canonical] ofType:nil];
        }
        if (bundled.length) {
            url = [NSURL fileURLWithPath:bundled];
        } else if ([[NSFileManager defaultManager] fileExistsAtPath:documentCache]) {
            url = [NSURL fileURLWithPath:documentCache];
        } else if (!grab_kernelcache_for_build_number(build, url.path)) {
            gDynamicProfileLastError = [NSString stringWithFormat:@"kernelcache download failed for %@/%@", machine, build];
        }
    }
    NSError *error = nil;
    NSDictionary *evaluated = nil;
    NSDictionary *derived = nil;
    if ([[NSFileManager defaultManager] fileExistsAtPath:url.path]) {
        evaluated = FacetXPFEvaluateKernelcache(url.path, &error);
        derived = evaluated[@"terminusProfile"];
    }
    KRWTargetProfile *profile = calloc(1, sizeof(KRWTargetProfile));
    profile->identifier = strdup(identifier.UTF8String);
    profile->machine = strdup(machine.UTF8String);
    profile->build = strdup(build.UTF8String);
    uint64_t allproc = [evaluated[@"allproc"] unsignedLongLongValue];
    uint64_t procTaskOffset = [evaluated[@"procStructSize"] unsignedLongLongValue];
    if (!derived || !allproc || procTaskOffset < 0x100 ||
        procTaskOffset > 0x2000 || (procTaskOffset & 7)) {
        NSString *why = error.localizedDescription ?: evaluated[@"terminusProfileError"] ?:
            (gDynamicProfileLastError ?: @"kernelcache-derived profile/allproc/proc layout unavailable");
        gDynamicProfileLastError = [NSString stringWithFormat:@"%@: %@", identifier, why];
        NSLog(@"KRW dynamic profile unavailable %@", gDynamicProfileLastError);
        free(profile);
        return NULL;
    }
    uint32_t family = DynamicHWXFamily(machine);
    profile->staticKernelBase = DynamicNumber(derived, @"staticKernelBase");
    profile->imageSize = DynamicNumber(derived, @"imageSize");
    profile->allproc = allproc;
    profile->procTaskOffset = (uint32_t)procTaskOffset;
    profile->aneDataBase = DynamicNumber(derived, @"aneDataBase");
    profile->traceRingBase = DynamicNumber(derived, @"traceRingBase");
    profile->traceRingCounter = DynamicNumber(derived, @"traceRingCounter");
    profile->scratchBase = DynamicNumber(derived, @"scratchBase");
    profile->scratchSize = DynamicNumber(derived, @"scratchSize");
    profile->textExecBase = DynamicNumber(derived, @"textExecBase");
    profile->textExecProbeSize = DynamicNumber(derived, @"textExecProbeSize");
    profile->hostVMInfo64ControlBase = DynamicNumber(derived, @"hostVMInfo64ControlBase");
    profile->hostVMInfo64DataBase = DynamicNumber(derived, @"hostVMInfo64DataBase");
    profile->hostVMInfo64Size = DynamicNumber(derived, @"hostVMInfo64Size");
    profile->bulkReadControlBase = DynamicNumber(derived, @"bulkReadControlBase");
    profile->bulkReadDataBase = DynamicNumber(derived, @"bulkReadDataBase");
    profile->bulkReadFlavor = DynamicNumber(derived, @"bulkReadFlavor");
    profile->bulkReadCount = DynamicNumber(derived, @"bulkReadCount");
    profile->bulkReadAckControlBase = DynamicNumber(derived, @"bulkReadAckControlBase");
    profile->bulkReadAckDataBase = DynamicNumber(derived, @"bulkReadAckDataBase");
    profile->bulkReadAckFlavor = DynamicNumber(derived, @"bulkReadAckFlavor");
    profile->bulkReadAckCount = DynamicNumber(derived, @"bulkReadAckCount");
    if (!DynamicPopulateGeometry(profile, family, build)) {
        gDynamicProfileLastError = [NSString stringWithFormat:@"%@: no geometry for HWX family %u", identifier, family];
        free(profile);
        return NULL;
    }
    if (!profile->staticKernelBase || !profile->imageSize ||
        !profile->traceRingBase || !profile->traceRingCounter ||
        !profile->scratchBase || profile->scratchSize < 0x3000 ||
        !profile->textExecBase || !profile->hostVMInfo64ControlBase ||
        !profile->hostVMInfo64DataBase || !profile->bulkReadControlBase ||
        !profile->bulkReadDataBase || !profile->bulkReadAckControlBase ||
        !profile->bulkReadAckDataBase) {
        gDynamicProfileLastError = [NSString stringWithFormat:
            @"%@: incomplete kernelcache-derived Terminus profile", identifier];
        free(profile);
        return NULL;
    }
    @synchronized (identifier) { cache[identifier] = [NSValue valueWithPointer:profile]; }
    return profile;
  }
}

const KRWTargetProfile *KRWTargetProfileFind(NSString *machine, NSString *build) {
    const KRWTargetProfile *staticProfile = KRWStaticProfileFind(machine, build);
    const KRWTargetProfile *dynamicProfile = DynamicProfileFind(machine, build);
    if (!dynamicProfile) return staticProfile;
    if (staticProfile && !DynamicProfilesEqual(dynamicProfile, staticProfile)) {
        NSLog(@"KRW dynamic profile differs; using validated static fallback %@/%@", machine, build);
        return staticProfile;
    }
    NSLog(@"KRW dynamic profile selected %@/%@ (validated=%d)", machine, build, staticProfile != NULL);
    return dynamicProfile;
}

NSString *KRWTargetProfileName(const KRWTargetProfile *profile) {
    return profile ? @(profile->identifier) : @"unsupported";
}

NSString *KRWTargetProfileLastError(void) {
    return gDynamicProfileLastError ?: @"";
}
