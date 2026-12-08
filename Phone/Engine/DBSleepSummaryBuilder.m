#import "DBSleepSummaryBuilder.h"
#import <objc/message.h>
#import <objc/runtime.h>

// DayBreak reads sleep stages with ordinary Health permission, then hands them to the same
// summary classes iOS uses. These classes are not in the public SDK, so every class and selector
// is looked up by name and verified before use. Nothing here reads Apple's stored Sleep Score.

static Class segmentClass, periodClass, summaryClass;
static SEL morningIndexSel, dayIntervalSel, segmentSel, periodSel, summarySel, emptySummarySel;

static BOOL DBHasClassMethod(Class cls, SEL sel, unsigned arguments) {
    Method method = cls ? class_getClassMethod(cls, sel) : NULL;
    return method && method_getNumberOfArguments(method) == arguments + 2;
}

BOOL DBSleepSummarySurfaceAvailable(void) {
    static BOOL available;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        segmentClass = NSClassFromString(@"HKSleepPeriodSegment");
        periodClass = NSClassFromString(@"HKSleepPeriod");
        summaryClass = NSClassFromString(@"HKSleepDaySummary");
        morningIndexSel = NSSelectorFromString(@"hk_morningIndexWithCalendar:");
        dayIntervalSel = NSSelectorFromString(@"hk_sleepDayIntervalForMorningIndex:calendar:");
        segmentSel = NSSelectorFromString(@"sleepPeriodSegmentWithDateInterval:sampleIntervals:category:containsAppleSleepTrackingData:");
        periodSel = NSSelectorFromString(@"sleepPeriodWithDateInterval:segments:isIncomplete:timezoneName:");
        summarySel = NSSelectorFromString(@"daySummaryWithMorningIndex:dateInterval:calendar:periods:schedules:sleepDurationGoal:minimumRecommendedSleepDurationGoal:creationInterval:");
        emptySummarySel = NSSelectorFromString(@"emptyDaySummaryWithMorningIndex:dateInterval:calendar:");
        Method morning = class_getInstanceMethod(NSDate.class, morningIndexSel);
        available = morning && method_getNumberOfArguments(morning) == 3
            && DBHasClassMethod(NSDateInterval.class, dayIntervalSel, 2)
            && DBHasClassMethod(segmentClass, segmentSel, 4)
            && DBHasClassMethod(periodClass, periodSel, 4)
            && DBHasClassMethod(summaryClass, summarySel, 8)
            && DBHasClassMethod(summaryClass, emptySummarySel, 3);
    });
    return available;
}

NSInteger DBSleepMorningIndex(NSDate *date, NSCalendar *calendar) {
    if (!DBSleepSummarySurfaceAvailable()) return NSNotFound;
    return ((NSInteger (*)(id, SEL, id))objc_msgSend)(date, morningIndexSel, calendar);
}

NSDateInterval *DBSleepDayInterval(NSInteger morningIndex, NSCalendar *calendar) {
    if (!DBSleepSummarySurfaceAvailable()) return nil;
    id interval = ((id (*)(id, SEL, NSInteger, id))objc_msgSend)(NSDateInterval.class, dayIntervalSel, morningIndex, calendar);
    return [interval isKindOfClass:NSDateInterval.class] ? interval : nil;
}

id DBBuildSleepDaySummary(NSInteger morningIndex, NSCalendar *calendar,
                          NSArray<NSArray<NSArray<NSNumber *> *> *> *periods, NSString *timeZoneName) {
    NSDateInterval *day = DBSleepDayInterval(morningIndex, calendar);
    if (!day) return nil;
    NSMutableArray *built = [NSMutableArray arrayWithCapacity:periods.count];
    for (NSArray<NSArray<NSNumber *> *> *period in periods) {
        NSMutableArray *segments = [NSMutableArray arrayWithCapacity:period.count];
        NSDate *first = nil, *last = nil;
        for (NSArray<NSNumber *> *sample in period) {
            if (sample.count != 3) return nil;
            NSDate *start = [NSDate dateWithTimeIntervalSince1970:sample[0].doubleValue];
            NSDate *end = [NSDate dateWithTimeIntervalSince1970:sample[1].doubleValue];
            if ([end compare:start] != NSOrderedDescending) return nil;
            NSDateInterval *span = [[NSDateInterval alloc] initWithStartDate:start endDate:end];
            id segment = ((id (*)(id, SEL, id, id, NSInteger, BOOL))objc_msgSend)(segmentClass, segmentSel, span, @[span], sample[2].integerValue, YES);
            if (!segment) return nil;
            [segments addObject:segment];
            if (!first || [start compare:first] == NSOrderedAscending) first = start;
            if (!last || [end compare:last] == NSOrderedDescending) last = end;
        }
        if (!segments.count) continue;
        NSDateInterval *span = [[NSDateInterval alloc] initWithStartDate:first endDate:last];
        id sleepPeriod = ((id (*)(id, SEL, id, id, BOOL, id))objc_msgSend)(periodClass, periodSel, span, segments, NO, timeZoneName);
        if (!sleepPeriod) return nil;
        [built addObject:sleepPeriod];
    }
    id summary = built.count
        ? ((id (*)(id, SEL, NSInteger, id, id, id, id, id, id, id))objc_msgSend)(summaryClass, summarySel, morningIndex, day, calendar, built, @[], nil, nil, nil)
        : ((id (*)(id, SEL, NSInteger, id, id))objc_msgSend)(summaryClass, emptySummarySel, morningIndex, day, calendar);
    return [summary isKindOfClass:summaryClass] ? summary : nil;
}
