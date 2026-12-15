#import "../Sources/Statistics/IEBNativeChartData.h"
#import <math.h>
#define CHECK(x)                                                                                             \
    do {                                                                                                     \
        if (!(x)) {                                                                                          \
            fprintf(stderr, "Native chart FAIL %d\n", __LINE__);                                             \
            return 1;                                                                                        \
        }                                                                                                    \
    } while (0)
int main(void) {
    @autoreleasepool {
        NSDictionary *model = @{
            @"range" : @{@"start" : @100000, @"end" : @103685},
            @"levels" : @[ @{@"time" : @100000,
                             @"level" : @80},
                           @{@"time" : @103600,
                             @"level" : @70} ],
            @"activity_buckets" : @[
                @{@"start" : @100000,
                  @"end" : @103685,
                  @"ScreenOn" : @3000,
                  @"ScreenOff" : @60}
            ],
            @"time_zone" : [NSTimeZone timeZoneForSecondsFromGMT:0]
        };
        NSError *error = nil;
        NSDictionary *graph = IEBNativeChartData(model, &error);
        CHECK(graph && !error);
        CHECK([graph[@"dataset"][@"PLBatteryUIGraph24hrs"][@"PLBatteryUIBatteryLevelsKey"] count] == 96);
        CHECK([graph[@"buckets"] count] == 24);
        NSDictionary *data = graph[@"dataset"][@"PLBatteryUIGraph24hrs"];
        NSArray *on = data[@"PLBatteryUIScreenOnTimeKey"][@"PLBatteryUIGraphHourly"];
        double total = 0;
        for (NSNumber *n in on)
            if (n.doubleValue >= 0)
                total += n.doubleValue;
        CHECK(fabs(total - 3000) < 0.000001);
        CHECK([on[0] doubleValue] == -1);
        NSDictionary *last = IEBNativeChartSelection(graph, @23);
        CHECK([last[@"start"] doubleValue] >= 100000 && [last[@"end"] doubleValue] == 103685);
        CHECK(!IEBNativeChartSelection(graph, @0));
        CHECK(!IEBNativeChartSelection(graph, @24));
        CHECK(!IEBNativeChartSelection(graph, @(-1)));
        CHECK(!IEBNativeChartSelection(graph, @1.5));
        CHECK([data[@"PLBatteryUIBatteryLevelsKey"][0][0] doubleValue] == -1);
        NSMutableDictionary *anchored = [model mutableCopy];
        anchored[@"native_end_of_day"] = @108000;
        NSDictionary *aligned = IEBNativeChartData(anchored, &error);
        CHECK(aligned && [aligned[@"end_of_day"] timeIntervalSince1970] == 108000);
        CHECK([aligned[@"reference"] doubleValue] == 21600);
        CHECK(!IEBNativeChartSelection(aligned, @23));
        CHECK([IEBNativeChartSelection(aligned, @22)[@"end"] doubleValue] == 103685);
        anchored[@"native_end_of_day"] = @103680;
        aligned = IEBNativeChartData(anchored, &error);
        CHECK(aligned && [aligned[@"end_of_day"] timeIntervalSince1970] == 107280);
        anchored[@"range"] = @{@"start" : @107990, @"end" : @108010};
        anchored[@"levels"] = @[ @{@"time" : @108005, @"level" : @60} ];
        anchored[@"activity_buckets"] = @[];
        anchored[@"native_end_of_day"] = @108000;
        aligned = IEBNativeChartData(anchored, &error);
        CHECK(aligned && [aligned[@"end_of_day"] timeIntervalSince1970] == 111600);
        CHECK([IEBNativeChartSelection(aligned, @23)[@"end"] doubleValue] == 108010);
        CHECK([aligned[@"dataset"][@"PLBatteryUIGraph24hrs"][@"PLBatteryUIBatteryLevelsKey"][92][0]
                  doubleValue] == 60);
        anchored[@"native_end_of_day"] = @(-1);
        CHECK(!IEBNativeChartData(anchored, &error) && error);
        CHECK(!IEBNativeChartData(@{}, &error) && error);

        // Local hour alignment: whole-hour, half-hour and 45-minute zones.
        NSTimeZone *utc = [NSTimeZone timeZoneForSecondsFromGMT:0],
                   *india = [NSTimeZone timeZoneWithName:@"Asia/Kolkata"],
                   *nepal = [NSTimeZone timeZoneWithName:@"Asia/Kathmandu"];
        CHECK(india && nepal);
        CHECK(IEBLocalHourCeiling(103685, utc) == 104400);
        CHECK(IEBLocalHourCeiling(104400, utc) == 104400);
        // Use present-day times: zone history differs (Nepal was UTC+5:30 until 1986).
        // 1765801234 is 12:20:34 UTC; 17:50:34 in UTC+5:30 and 18:05:34 in UTC+5:45.
        double now = 1765801234;
        CHECK(IEBLocalHourCeiling(now, india) == 1765801800); // 18:00 local
        CHECK(IEBLocalHourCeiling(now, nepal) == 1765804500); // 19:00 local
        CHECK(fmod(IEBLocalHourCeiling(now, india) + 19800, 3600) == 0);
        CHECK(fmod(IEBLocalHourCeiling(now, nepal) + 20700, 3600) == 0);
        CHECK(isnan(IEBLocalHourCeiling(NAN, utc)) && isnan(IEBLocalHourCeiling(1, nil)));
        NSMutableDictionary *local = [model mutableCopy];
        local[@"time_zone"] = india;
        local[@"range"] = @{@"start" : @(now - 3600), @"end" : @(now)};
        local[@"levels"] = @[];
        local[@"activity_buckets"] = @[];
        NSDictionary *localGraph = IEBNativeChartData(local, &error);
        CHECK(localGraph && fmod([localGraph[@"end_of_day"] timeIntervalSince1970] + 19800, 3600) == 0);
        CHECK(fmod([localGraph[@"reference"] doubleValue] + 19800, 3600) == 0);

        // Clock offset: native times shift into wall time for the chart's labels,
        // and Apple's wall-clock anchor shifts back into native time.
        NSMutableDictionary *shifted = [model mutableCopy];
        shifted[@"clock_offset"] = @1000;
        NSDictionary *shiftedGraph = IEBNativeChartData(shifted, &error);
        // Wall end 104685 rounds up to the 108000 hour; the native lattice is 1000 s earlier.
        CHECK(shiftedGraph && [shiftedGraph[@"end_of_day"] timeIntervalSince1970] == 108000);
        CHECK([shiftedGraph[@"reference"] doubleValue] == 108000 - 1000 - 86400);
        shifted[@"native_end_of_day"] = @108000;
        shiftedGraph = IEBNativeChartData(shifted, &error);
        CHECK(shiftedGraph && [shiftedGraph[@"end_of_day"] timeIntervalSince1970] == 108000 &&
              [shiftedGraph[@"reference"] doubleValue] == 107000 - 86400);
        shifted[@"clock_offset"] = NSNull.null;
        CHECK(IEBNativeChartData(shifted, &error));
        shifted[@"clock_offset"] = @2e10;
        CHECK(!IEBNativeChartData(shifted, &error) && error);
        shifted[@"clock_offset"] = @YES;
        CHECK(!IEBNativeChartData(shifted, &error) && error);

        // Cycles longer than the old 10-day limit still chart their last day.
        NSMutableDictionary *longCycle = [model mutableCopy];
        longCycle[@"range"] = @{@"start" : @100000, @"end" : @(100000 + 20 * 86400)};
        longCycle[@"levels"] = @[
            @{@"time" : @100000,
              @"level" : @100},
            @{@"time" : @(100000 + 20 * 86400 - 60),
              @"level" : @12}
        ];
        longCycle[@"activity_buckets"] = @[];
        NSDictionary *longGraph = IEBNativeChartData(longCycle, &error);
        CHECK(longGraph && [longGraph[@"truncated"] boolValue]);
        longCycle[@"range"] = @{@"start" : @100000, @"end" : @(100000 + 61 * 86400)};
        CHECK(!IEBNativeChartData(longCycle, &error) && error);
        NSMutableDictionary *bad = [model mutableCopy];
        bad[@"levels"] = @[ @{@"time" : @100000, @"level" : @101} ];
        CHECK(!IEBNativeChartData(bad, &error) && error);
        bad = [model mutableCopy];
        bad[@"activity_buckets"] = @[
            @{@"start" : @100000,
              @"end" : @103685,
              @"ScreenOn" : NSNull.null,
              @"ScreenOff" : @0}
        ];
        graph = IEBNativeChartData(bad, &error);
        CHECK(graph && !error);
        CHECK([graph[@"dataset"][@"PLBatteryUIGraph24hrs"][@"PLBatteryUIScreenOnTimeKey"]
                    [@"PLBatteryUIGraphHourly"][23] doubleValue] == -1);
        bad = [model mutableCopy];
        bad[@"activity_buckets"] = @[
            @{@"start" : @100000,
              @"end" : @103685,
              @"ScreenOn" : @3000,
              @"ScreenOff" : NSNull.null}
        ];
        graph = IEBNativeChartData(bad, &error);
        CHECK([graph[@"dataset"][@"PLBatteryUIGraph24hrs"][@"PLBatteryUIScreenOnTimeKey"]
                    [@"PLBatteryUIGraphHourly"][23] doubleValue] > 0);
        CHECK([graph[@"dataset"][@"PLBatteryUIGraph24hrs"][@"PLBatteryUIScreenOnTimeKey"]
                    [@"PLBatteryUIGraphTotal"] doubleValue] == 3000);
        CHECK([graph[@"dataset"][@"PLBatteryUIGraph24hrs"][@"PLBatteryUIScreenOffTimeKey"]
                    [@"PLBatteryUIGraphHourly"][23] doubleValue] == -1);
        puts("PASS native chart bounds, missing slots, energy-independent activity and selection clipping");
        return 0;
    }
}
