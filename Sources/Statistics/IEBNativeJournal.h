#import <Foundation/Foundation.h>
// Single writer on its serial queue. All dates are Powerlog monotonic dates.
@interface IEBNativeJournal : NSObject
- (instancetype)initWithDirectory:(NSString *)directory
                            epoch:(NSString *)epoch
                       nativeTime:(double)time
                            error:(NSError **)error;
- (BOOL)markSourceFailed:(NSError **)error;
- (BOOL)recordPower:(NSInteger)power nativeTime:(double)time error:(NSError **)error;
- (BOOL)recordGapAtNativeTime:(double)time error:(NSError **)error;
- (BOOL)recordActivity:(NSDictionary *)entry start:(NSDate *)start end:(NSDate *)end error:(NSError **)error;
- (BOOL)checkpointAtNativeTime:(double)time error:(NSError **)error;
// YES while an unplugged cycle is still running. Checkpoints only matter then:
// they bound how much of an open cycle is lost if the writer stops.
@property(nonatomic, readonly) BOOL hasOpenWindow;
@end
// Readers can check liveness without the writer writing anything: the writer
// holds an exclusive lock for its lifetime, released by the kernel on exit.
BOOL IEBNativeJournalWriterActive(NSString *directory);
// Internal statistics include app IDs for the on-device Settings adapter only.
// Diagnostic callers must discard apps and expose cardinality/aggregate values.
NSDictionary *IEBReadNativeJournal(NSString *directory, NSError **error);

NSDictionary *IEBReadNativeJournalSelection(NSString *directory, double start, double end, NSError **error);
// liveEnd extends an open cycle of the writer epoch liveEpoch past its last
// checkpoint, up to the reader's current native time. Pass 0 to use the checkpoint.
NSDictionary *IEBReadNativeJournalLive(NSString *directory, double start, double end, double liveEnd,
                                       NSString *liveEpoch, NSError **error);

NSArray<NSDictionary *> *IEBReadNativeCycleHistory(NSString *directory, NSError **error);
