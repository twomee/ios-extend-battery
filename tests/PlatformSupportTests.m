#import "../Sources/Compatibility/IEBPlatformSupport.h"

#define C(...)                                                                                               \
    do {                                                                                                     \
        if (!(__VA_ARGS__)) {                                                                                \
            fprintf(stderr, "Platform support FAIL %d: %s\n", __LINE__, #__VA_ARGS__);                       \
            return 1;                                                                                        \
        }                                                                                                    \
    } while (0)

int main(void) {
    @autoreleasepool {
        // Verified: the device-tested release only.
        C(IEBPlatformSupport(@"17.1.1", @"21B91") == IEBPlatformSupportVerified);
        C(IEBPlatformIsSupported(@"17.1.1", @"21B91"));

        // Experimental: release builds of iOS 15 and 16, including the firmware
        // whose metadata was checked (15.5 19F77, 16.4 20E247).
        NSArray *experimental = @[
            @[ @"15.0", @"19A346" ], @[ @"15.4.1", @"19E258" ], @[ @"15.5", @"19F77" ],
            @[ @"15.8.3", @"19H386" ], @[ @"16.0", @"20A362" ], @[ @"16.4", @"20E247" ],
            @[ @"16.6.1", @"20G81" ], @[ @"16.7.10", @"20H350" ]
        ];
        for (NSArray *pair in experimental) {
            C(IEBPlatformSupport(pair[0], pair[1]) == IEBPlatformSupportExperimental);
            C(IEBPlatformIsSupported(pair[0], pair[1]));
        }

        // Still unsupported: other iOS 17 releases, 18+, 14 and older.
        NSArray *unsupported = @[
            @[ @"17.0", @"21A329" ], @[ @"17.1", @"21B74" ], @[ @"17.1.2", @"21B101" ],
            @[ @"17.2", @"21C62" ], @[ @"18.0", @"22A3354" ], @[ @"14.8", @"18H17" ], @[ @"26.0", @"23A341" ]
        ];
        for (NSArray *pair in unsupported)
            C(IEBPlatformSupport(pair[0], pair[1]) == IEBPlatformSupportUnsupported);
        C(!IEBPlatformIsSupported(@"17.1.1", @"21B90"));
        C(!IEBPlatformIsSupported(@"17.1.1", @"21B92"));

        // A build must belong to the version's release train.
        C(!IEBPlatformIsSupported(@"15.5", @"20E247"));
        C(!IEBPlatformIsSupported(@"16.4", @"19F77"));
        C(!IEBPlatformIsSupported(@"16.4", @"21B91"));
        // Betas and malformed builds.
        for (NSString *build in @[
                 @"20A5303a", @"20e247", @"20E", @"20E0247", @"2OE247", @"20E247 ", @" 20E247", @"20E247\n",
                 @"", @"20É247", @"20E24777", @"20E２47"
             ])
            C(!IEBPlatformIsSupported(@"16.4", build));

        // Malformed versions.
        for (NSString *version in @[
                 @"", @"16", @"16.", @".16.4", @"16.4.", @"16.4.1.0", @"016.4", @"16.04", @"16.4 ", @" 16.4",
                 @"16.4\n", @"iOS 16.4", @"16.x", @"１６.4"
             ])
            C(!IEBPlatformIsSupported(version, @"20E247"));
        for (NSString *version in
             @[ @"", @"17.1.1 ", @" 17.1.1", @"17.1.1\n", @"17.1.1.0", @"017.1.1", @"iOS 17.1.1" ])
            C(!IEBPlatformIsSupported(version, @"21B91"));
        for (NSString *build in @[ @"", @"21b91", @"21B91 ", @" 21B91", @"21B91\n", @"21B91a" ])
            C(!IEBPlatformIsSupported(@"17.1.1", build));

        // Wrong types and missing values.
        C(!IEBPlatformIsSupported(nil, @"21B91"));
        C(!IEBPlatformIsSupported(@"17.1.1", nil));
        C(!IEBPlatformIsSupported(nil, nil));
        C(!IEBPlatformIsSupported((id)NSNull.null, @"21B91"));
        C(!IEBPlatformIsSupported(@"17.1.1", (id)NSNull.null));
        C(!IEBPlatformIsSupported((id) @1711, @"21B91"));
        C(!IEBPlatformIsSupported(@"17.1.1", (id) @2191));
        C(!IEBPlatformIsSupported((id) @16, @"20E247"));
        C(IEBPlatformMajorVersion(@"16.7.10") == 16 && IEBPlatformMajorVersion(@"16.7.1000") == 0);
        puts(
            "PASS verified 17.1.1, experimental iOS 15/16 release builds, betas, trains and malformed input");
        return 0;
    }
}
