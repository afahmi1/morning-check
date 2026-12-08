#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// YES when every HealthKit class and selector the builder needs exists on this iOS version.
FOUNDATION_EXPORT BOOL DBSleepSummarySurfaceAvailable(void);

/// iOS's sleep-day number ("morning index") for a date. Call only when the surface is available.
FOUNDATION_EXPORT NSInteger DBSleepMorningIndex(NSDate *date, NSCalendar *calendar);

/// The window iOS assigns to one sleep day, or nil when the surface is unavailable.
FOUNDATION_EXPORT NSDateInterval * _Nullable DBSleepDayInterval(NSInteger morningIndex, NSCalendar *calendar);

/// Builds iOS's own summary object for one sleep day from saved sleep samples.
/// `periods` holds sleep periods; each period holds @[start, end, category] samples in time order,
/// with times as seconds since 1970 and `category` as the HKCategoryValueSleepAnalysis raw value.
/// An empty `periods` array builds an empty day. Returns nil when the surface is unavailable.
FOUNDATION_EXPORT id _Nullable DBBuildSleepDaySummary(NSInteger morningIndex, NSCalendar *calendar,
                                                      NSArray<NSArray<NSArray<NSNumber *> *> *> *periods,
                                                      NSString *timeZoneName);

NS_ASSUME_NONNULL_END
