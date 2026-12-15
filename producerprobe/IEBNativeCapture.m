#import "IEBNativeCapture.h"
#import "../Sources/Session/IEBSessionStore.h"
#import "../Sources/Statistics/IEBActivityEvidence.h"
#import "../Sources/Statistics/IEBNativeJournal.h"
#import <math.h>
#import <stdatomic.h>
#import <sys/stat.h>
#import <time.h>
#import <unistd.h>

static dispatch_queue_t queue;
static dispatch_source_t timer;
static IEBNativeJournal *journal;
static NSDate * (^nativeClock)(void);
static atomic_bool ready, lost;
static atomic_uint pending;
static BOOL failed;
static NSUInteger errors;
static NSString *writerEpoch, *failureReason;
// Status is rewritten only when this content changes; readers check liveness
// through the journal lock instead of a periodic heartbeat.
static NSDictionary *writtenStatus;
// Wall clock minus native clock, as last published. Re-published past 1 s drift.
static double clockOffset = NAN;
// Recovery after a source failure: first retry after 5 min, doubling to 1 h.
static const double IEBRecoveryInitialDelay = 300, IEBRecoveryMaximumDelay = 3600;
static double recoveryDelay = IEBRecoveryInitialDelay, recoveryAt;
#if IEB_NATIVE_CAPTURE_TESTING
static const uint64_t IEBCheckpointInterval = 20 * NSEC_PER_MSEC;
#else
static const uint64_t IEBCheckpointInterval = 300 * NSEC_PER_SEC;
#endif
static NSString *Directory(void) {
#if IEB_NATIVE_CAPTURE_TESTING
    return [NSString stringWithUTF8String:getenv("IEB_NATIVE_TEST_DIRECTORY")];
#else
    return @"/var/mobile/Library/IEBNativeCapture";
#endif
}
static double Clock(void) {
    @try {
        id date = nativeClock ? nativeClock() : nil;
        return [date isKindOfClass:NSDate.class] ? [date timeIntervalSince1970] : NAN;
    } @catch (NSException *exception) {
        (void)exception;
        return NAN;
    }
}
// Elapsed time including sleep (Darwin CLOCK_MONOTONIC), for recovery cooldowns.
static double Elapsed(void) {
    struct timespec t;
    return clock_gettime(CLOCK_MONOTONIC, &t) == 0 ? t.tv_sec + t.tv_nsec / 1e9 : NAN;
}
static void Failure(NSString *reason) {
    if (!failed) {
        failed = YES;
        recoveryAt = Elapsed() + recoveryDelay;
        failureReason = reason;
        atomic_store(&ready, false);
        double t = Clock();
        NSError *error = nil;
        if (journal && ![journal markSourceFailed:&error])
            errors++;
        if (journal && (![journal recordGapAtNativeTime:t error:&error]))
            errors++;
        NSLog(@"IEB native source interrupted; statistics are incomplete");
    }
    errors++;
}
static void Status(void) {
    NSMutableDictionary *status = [@{
        @"version" : @2,
        @"failure_reason" : failureReason ?: @"none",
        @"writer_epoch" : writerEpoch ?: @"unavailable",
        @"writer_pid" : @(getpid()),
        @"failed" : @(failed),
        @"error_count" : @(errors),
        @"feature_ready" : @NO,
        @"clock_offset" : isfinite(clockOffset) ? @(clockOffset) : @0
    } mutableCopy];
    if ([status isEqual:writtenStatus])
        return;
    NSDictionary *content = [status copy];
    status[@"observed_wall_time"] = @(NSDate.date.timeIntervalSince1970);
    NSError *error = nil;
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:status
                                                              format:NSPropertyListBinaryFormat_v1_0
                                                             options:0
                                                               error:&error];
    NSString *path = [Directory() stringByAppendingPathComponent:@"native-status.plist"];
    if (!data || ![data writeToFile:path options:NSDataWritingAtomic error:&error] ||
        ![NSFileManager.defaultManager setAttributes:@{
            NSFilePosixPermissions : @0600
        }
                                        ofItemAtPath:path
                                               error:&error]) {
        writtenStatus = nil;
        Failure(@"status-store");
        return;
    }
    writtenStatus = content;
}
// Publishes the clock offset when it first becomes known or drifts by over 1 s
// (for example after a manual time change).
static void ObserveClock(double nativeTime) {
    double offset = NSDate.date.timeIntervalSince1970 - nativeTime;
    if (isfinite(offset) && (!isfinite(clockOffset) || fabs(offset - clockOffset) > 1))
        clockOffset = offset;
}
static void Recover(void) {
    double now = Elapsed();
    if (!isfinite(now) || now < recoveryAt)
        return;
    // Release the old writer and its lock first; a new epoch closes any open
    // cycle as incomplete, exactly as a daemon restart does.
    journal = nil;
    NSString *epoch = NSUUID.UUID.UUIDString;
    double t = Clock();
    NSError *error = nil;
    IEBNativeJournal *next = isfinite(t) ? [[IEBNativeJournal alloc] initWithDirectory:Directory()
                                                                                 epoch:epoch
                                                                            nativeTime:t
                                                                                 error:&error]
                                         : nil;
    if (!next) {
        errors++;
        recoveryDelay = MIN(recoveryDelay * 2, IEBRecoveryMaximumDelay);
        recoveryAt = now + recoveryDelay;
        return;
    }
    journal = next;
    writerEpoch = epoch;
    failed = NO;
    failureReason = nil;
    recoveryDelay = IEBRecoveryInitialDelay;
    atomic_store(&lost, false);
    ObserveClock(t);
    atomic_store(&ready, true);
    NSLog(@"IEB native source recovered; the interrupted cycle stays incomplete");
}
static BOOL Reserve(void) {
    if (!atomic_load(&ready))
        return NO;
    if (atomic_fetch_add(&pending, 1) >= 128) {
        atomic_fetch_sub(&pending, 1);
        atomic_store(&lost, true);
        return NO;
    }
    return YES;
}
static BOOL Check(void) {
    if (atomic_exchange(&lost, false))
        Failure(@"queue-overflow");
    return !failed;
}
void IEBStartNativeCapture(NSDate * (^clock)(void)) {
    if (queue)
        return;
    nativeClock = [clock copy];
    queue = dispatch_queue_create("com.twomee.unplugged.native-journal", DISPATCH_QUEUE_SERIAL);
    dispatch_async(queue, ^{
        NSError *error = nil;
        if ((mkdir(Directory().fileSystemRepresentation, 0700) != 0 && errno != EEXIST) ||
            !IEBValidateSessionDirectory(Directory(), &error)) {
            Failure(@"private-directory");
            return;
        }
        writerEpoch = NSUUID.UUID.UUIDString;
        double initialTime = Clock();
        journal = [[IEBNativeJournal alloc] initWithDirectory:Directory()
                                                        epoch:writerEpoch
                                                   nativeTime:initialTime
                                                        error:&error];
        if (!journal)
            Failure(isfinite(initialTime) ? @"journal-init" : @"native-clock");
        if (isfinite(initialTime))
            ObserveClock(initialTime);
        timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, queue);
        // Generous leeway lets the system coalesce this wake-up with others.
        dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, (int64_t)IEBCheckpointInterval),
                                  IEBCheckpointInterval, IEBCheckpointInterval / 5);
        dispatch_source_set_event_handler(timer, ^{
            if (failed)
                Recover();
            else if (Check()) {
                NSError *checkpointError = nil;
                double t = Clock();
                if (isfinite(t))
                    ObserveClock(t);
                // While charging no cycle is open and there is nothing to preserve.
                if (journal.hasOpenWindow && ![journal checkpointAtNativeTime:t error:&checkpointError])
                    Failure(isfinite(t) ? @"journal-checkpoint" : @"native-clock");
            }
            Status();
        });
        Status();
        atomic_store(&ready, !failed);
        dispatch_resume(timer);
    });
}
void IEBObserveNativePower(id connected, NSDate *date) {
    if (!Reserve())
        return;
    BOOL valid = [connected isKindOfClass:NSNumber.class] &&
                 ([connected doubleValue] == 0 || [connected doubleValue] == 1) &&
                 [date isKindOfClass:NSDate.class] && isfinite(date.timeIntervalSince1970) &&
                 date.timeIntervalSince1970 > 0;
    NSInteger value = valid ? [connected integerValue] : -1;
    double t = valid ? date.timeIntervalSince1970 : NAN;
    dispatch_async(queue, ^{
        NSError *error = nil;
        if (Check() && (!valid || ![journal recordPower:value nativeTime:t error:&error]))
            Failure(valid ? @"journal-write" : @"native-power");
        Status();
        atomic_fetch_sub(&pending, 1);
    });
}
static void InvalidRecord(void) {
    dispatch_async(queue, ^{
        Failure(@"native-activity");
        Status();
        atomic_fetch_sub(&pending, 1);
    });
}
void IEBObserveNativeActivity(NSDictionary *entry, NSDate *start, NSDate *end) {
    if (!Reserve())
        return;
    @try {
        NSError *error = nil;
        NSDictionary *evidence = IEBActivityEvidence(entry, start, end, &error);
        if (!evidence) {
            if (error)
                InvalidRecord();
            else
                atomic_fetch_sub(&pending, 1);
            return;
        }
        // Copy metadata only after validation; every reservation is released on errors.
        NSMutableDictionary *record = [evidence[@"metrics"] mutableCopy];
        if (entry[@"BundleID"])
            record[@"BundleID"] = [entry[@"BundleID"] copy];
        NSDictionary *copy = [record copy];
        NSDate *a = [start copy], *b = [end copy];
        dispatch_async(queue, ^{
            NSError *writeError = nil;
            if (Check() && ![journal recordActivity:copy start:a end:b error:&writeError])
                Failure(@"journal-write");
            atomic_fetch_sub(&pending, 1);
        });
    } @catch (NSException *exception) {
        (void)exception;
        InvalidRecord();
    }
}
void IEBObserveNativeActivityEntry(id entry, NSDate *start, NSDate *end) {
    if (!atomic_load(&ready))
        return;
    @try {
        NSMutableDictionary *allowed = [NSMutableDictionary new];
        for (NSString *key in IEBActivityMetricKeys()) {
            id value = [entry objectForKeyedSubscript:key];
            if (value)
                allowed[key] = value;
        }
        id bundle = [entry objectForKeyedSubscript:@"BundleID"];
        if (bundle)
            allowed[@"BundleID"] = bundle;
        IEBObserveNativeActivity(allowed, start, end);
    } @catch (NSException *exception) {
        (void)exception;
        if (Reserve())
            InvalidRecord();
    }
}

#if IEB_NATIVE_CAPTURE_TESTING
void IEBSetNativeRecoveryDelayForTesting(double seconds) {
    dispatch_sync(queue, ^{
        recoveryDelay = seconds;
        if (failed)
            recoveryAt = Elapsed() + seconds;
    });
}
void IEBStopNativeCaptureForTesting(void) {
    atomic_store(&ready, false);
    if (queue)
        dispatch_sync(queue, ^{
            if (timer)
                dispatch_source_cancel(timer);
            timer = nil;
            journal = nil;
        });
}
#endif
