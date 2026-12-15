#import <Foundation/Foundation.h>
// Next local hour boundary at or after wallTime (seconds since 1970).
double IEBLocalHourCeiling(double wallTime, NSTimeZone *timeZone);
NSDictionary *IEBNativeChartData(NSDictionary *overview, NSError **error);
NSDictionary *IEBNativeChartSelection(NSDictionary *chartData, NSNumber *index);
