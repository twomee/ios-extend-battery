#import "../Sources/Statistics/IEBCaptureSnapshot.h"
#import "../Sources/Statistics/IEBNativeJournal.h"
#import <sys/stat.h>
#import <unistd.h>
#define REQUIRE(...)                                                                                         \
    do {                                                                                                     \
        if (!(__VA_ARGS__)) {                                                                                \
            fprintf(stderr, "Snapshot FAIL %d: %s\n", __LINE__, #__VA_ARGS__);                               \
            return 1;                                                                                        \
        }                                                                                                    \
    } while (0)
static BOOL Save(NSDictionary *status, NSString *path) {
    return [status writeToFile:path atomically:YES] && chmod(path.fileSystemRepresentation, 0600) == 0;
}
int main(void) {
    @autoreleasepool {
        NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
        REQUIRE([NSFileManager.defaultManager createDirectoryAtPath:dir
                                        withIntermediateDirectories:NO
                                                         attributes:@{
                                                             NSFilePosixPermissions : @0700
                                                         }
                                                              error:NULL]);
        NSError *error = nil;
        IEBNativeJournal *j = [[IEBNativeJournal alloc] initWithDirectory:dir
                                                                    epoch:@"fixture"
                                                               nativeTime:100
                                                                    error:&error];
        REQUIRE(j && [j recordPower:1 nativeTime:100 error:&error] &&
                [j recordPower:0 nativeTime:110 error:&error] && [j checkpointAtNativeTime:130 error:&error]);
        NSString *path = [dir stringByAppendingPathComponent:@"native-status.plist"];
        NSMutableDictionary *status = [@{
            @"version" : @1,
            @"failure_reason" : @"none",
            @"writer_epoch" : @"fixture",
            @"writer_pid" : @(getpid()),
            @"observed_wall_time" : @(NSDate.date.timeIntervalSince1970),
            @"failed" : @NO,
            @"error_count" : @0,
            @"feature_ready" : @NO
        } mutableCopy];
        REQUIRE(Save(status, path));
        NSDictionary *r = IEBReadCaptureSnapshot(dir, &error);
        REQUIRE(r && !error && [r[@"source_healthy"] boolValue] && [r[@"writer_current"] boolValue]);
        status[@"failed"] = @YES;
        REQUIRE(Save(status, path));
        r = IEBReadCaptureSnapshot(dir, &error);
        REQUIRE(r && [r[@"source_failed"] boolValue] && ![r[@"source_healthy"] boolValue] &&
                ![r[@"window"][@"power_complete"] boolValue]);
        REQUIRE([r[@"window"][@"effective_end"] doubleValue] == 130);
        status[@"failed"] = @NO;
        status[@"writer_epoch"] = @"other";
        REQUIRE(Save(status, path));
        r = IEBReadCaptureSnapshot(dir, &error);
        REQUIRE(r && ![r[@"writer_current"] boolValue] && [r[@"source_failed"] boolValue]);
        status[@"writer_epoch"] = @"fixture";
        // Regression: the writer saves status only on change and its timers pause
        // while the device sleeps. An old status from a live writer stays healthy.
        status[@"observed_wall_time"] = @1;
        REQUIRE(Save(status, path));
        r = IEBReadCaptureSnapshot(dir, &error);
        REQUIRE(r && [r[@"source_healthy"] boolValue] && [r[@"writer_current"] boolValue]);
        REQUIRE([r[@"window"][@"effective_end"] doubleValue] == 130 && r[@"clock_offset"] == NSNull.null);
        // Version 2 publishes the clock offset: an open cycle runs to the reader's
        // current native time, not only to the last checkpoint.
        double now = NSDate.date.timeIntervalSince1970;
        status[@"version"] = @2;
        status[@"clock_offset"] = @(now - 200);
        REQUIRE(Save(status, path));
        r = IEBReadCaptureSnapshot(dir, &error);
        REQUIRE(r && [r[@"source_healthy"] boolValue]);
        REQUIRE([r[@"window"][@"effective_end"] doubleValue] >= 200 &&
                [r[@"window"][@"effective_end"] doubleValue] < 260);
        REQUIRE([r[@"range"][@"end"] doubleValue] == [r[@"window"][@"effective_end"] doubleValue]);
        REQUIRE([r[@"clock_offset"] doubleValue] == now - 200);
        // A selection inside the live extent is accepted.
        REQUIRE(IEBReadCaptureSelection(dir, 120, 190, &error));
        // A clock behind the checkpoint never moves the end backwards.
        status[@"clock_offset"] = @(now - 50);
        REQUIRE(Save(status, path));
        r = IEBReadCaptureSnapshot(dir, &error);
        REQUIRE([r[@"window"][@"effective_end"] doubleValue] == 130);
        // Failed writers do not extend the cycle.
        status[@"clock_offset"] = @(now - 200);
        status[@"failed"] = @YES;
        REQUIRE(Save(status, path));
        r = IEBReadCaptureSnapshot(dir, &error);
        REQUIRE([r[@"window"][@"effective_end"] doubleValue] == 130);
        status[@"failed"] = @NO;
        status[@"clock_offset"] = @2e10;
        REQUIRE(Save(status, path));
        REQUIRE(!IEBReadCaptureSnapshot(dir, &error) && error);
        status[@"version"] = @1;
        status[@"clock_offset"] = @0;
        REQUIRE(Save(status, path));
        REQUIRE(!IEBReadCaptureSnapshot(dir, &error) && error);
        [status removeObjectForKey:@"clock_offset"];
        // A writer that exited releases its lock: the source is no longer current,
        // even when its PID has been reused by another process.
        REQUIRE(Save(status, path) && IEBNativeJournalWriterActive(dir));
        j = nil;
        REQUIRE(!IEBNativeJournalWriterActive(dir));
        r = IEBReadCaptureSnapshot(dir, &error);
        REQUIRE(r && ![r[@"writer_current"] boolValue] && ![r[@"source_healthy"] boolValue]);
        REQUIRE([r[@"window"][@"effective_end"] doubleValue] == 130);
        status[@"writer_pid"] = @YES;
        REQUIRE(Save(status, path));
        REQUIRE(!IEBReadCaptureSnapshot(dir, &error) && error);
        REQUIRE(unlink(path.fileSystemRepresentation) == 0 &&
                symlink("/dev/null", path.fileSystemRepresentation) == 0);
        REQUIRE(!IEBReadCaptureSnapshot(dir, &error) && error);
        REQUIRE([NSFileManager.defaultManager removeItemAtPath:dir error:NULL]);
        puts("PASS native status identity, failure, lock liveness, live end, clock offset and private file "
             "validation");
        return 0;
    }
}
