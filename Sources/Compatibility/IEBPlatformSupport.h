#ifndef IEB_PLATFORM_SUPPORT_H
#define IEB_PLATFORM_SUPPORT_H

#import <Foundation/Foundation.h>

// Runtime admission policy only; callers must still verify every private class,
// selector and type encoding before hooking it. The gate decides whether to try;
// those checks decide whether it is safe on the running build.
typedef NS_ENUM(NSInteger, IEBPlatformSupportLevel) {
    IEBPlatformSupportUnsupported = 0,
    // Static firmware metadata for 15.5 (19F77) and 16.4 (20E247) matches every
    // hooked method and ivar, but no device acceptance has been done.
    IEBPlatformSupportExperimental = 1,
    // Device-tested release.
    IEBPlatformSupportVerified = 2,
};

static NSString *const IEBSupportedProductVersion = @"17.1.1";
static NSString *const IEBSupportedProductBuildVersion = @"21B91";
static const NSInteger IEBExperimentalMinimumMajor = 15, IEBExperimentalMaximumMajor = 16;

// ASCII digits only: Foundation's decimal digit set also accepts other scripts.
static inline NSCharacterSet *IEBPlatformDigits(void) {
    return [NSCharacterSet characterSetWithCharactersInString:@"0123456789"];
}

// Strict "major.minor[.patch]" without leading zeros or extra text.
// Returns the major version, or 0 when the string is not a release version.
static inline NSInteger IEBPlatformMajorVersion(NSString *version) {
    if (![version isKindOfClass:NSString.class])
        return 0;
    NSArray<NSString *> *parts = [version componentsSeparatedByString:@"."];
    if (parts.count < 2 || parts.count > 3)
        return 0;
    NSCharacterSet *digits = IEBPlatformDigits();
    for (NSString *part in parts) {
        if (!part.length || part.length > 3 ||
            [part rangeOfCharacterFromSet:digits.invertedSet].location != NSNotFound ||
            (part.length > 1 && [part hasPrefix:@"0"]))
            return 0;
    }
    return parts[0].integerValue;
}

// Release builds look like 19F77 or 20H115: two digits for the train (iOS major
// + 4), one uppercase letter, then digits. Betas (trailing letter) are rejected.
static inline BOOL IEBPlatformBuildMatchesMajor(NSString *build, NSInteger major) {
    if (![build isKindOfClass:NSString.class] || build.length < 4 || build.length > 7)
        return NO;
    NSString *train = [build substringToIndex:2], *letter = [build substringWithRange:NSMakeRange(2, 1)],
             *number = [build substringFromIndex:3];
    NSCharacterSet *digits = IEBPlatformDigits();
    return [train rangeOfCharacterFromSet:digits.invertedSet].location == NSNotFound &&
           train.integerValue == major + 4 &&
           [letter rangeOfCharacterFromSet:NSCharacterSet.uppercaseLetterCharacterSet.invertedSet].location ==
               NSNotFound &&
           [letter canBeConvertedToEncoding:NSASCIIStringEncoding] &&
           [number rangeOfCharacterFromSet:digits.invertedSet].location == NSNotFound &&
           ![number hasPrefix:@"0"];
}

static inline IEBPlatformSupportLevel IEBPlatformSupport(NSString *version, NSString *build) {
    if (![version isKindOfClass:NSString.class] || ![build isKindOfClass:NSString.class])
        return IEBPlatformSupportUnsupported;
    if ([version isEqualToString:IEBSupportedProductVersion] &&
        [build isEqualToString:IEBSupportedProductBuildVersion])
        return IEBPlatformSupportVerified;
    NSInteger major = IEBPlatformMajorVersion(version);
    if (major >= IEBExperimentalMinimumMajor && major <= IEBExperimentalMaximumMajor &&
        IEBPlatformBuildMatchesMajor(build, major))
        return IEBPlatformSupportExperimental;
    return IEBPlatformSupportUnsupported;
}

static inline BOOL IEBPlatformIsSupported(NSString *version, NSString *build) {
    return IEBPlatformSupport(version, build) != IEBPlatformSupportUnsupported;
}

#endif
