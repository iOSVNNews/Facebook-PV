// Christmas and Tet: the faces of the season stand in for the chosen ones, and for a few seconds
// after the app is opened snow or petals come down. What was chosen is back when it is over.
#import "FBPExtras.h"
#import "FBPLunar.h"
#import "FBPHealth.h"
#import "FBPPrefs.h"
#import "FBPFaces.h"
#import "FBPResources.h"
#import "FBPToast.h"
#import "FBPWallpaper.h"

static NSString *byDate(NSDate *date, NSInteger *year) {
    NSCalendar *calendar = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];
    NSDateComponents *day = [calendar components:NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay fromDate:date];
    *year = day.year;
    if (day.month == 12 && day.day >= 15 && day.day <= 30) return @"13";
    if ((day.month == 12 && day.day == 31) || (day.month == 1 && day.day <= 3)) return @"dao";     // New Year's Day
    // Tet by the lunar calendar as Vietnam reckons it: from the 23rd of the last month, when the
    // kitchen gods leave, to the tenth of the first.
    FBPLunarDate moon = FBPLunarOf(FBPDayNumber((int)day.day,(int)day.month,(int)day.year),7);
    if ((moon.month == 12 && moon.day >= 23) || (moon.month == 1 && !moon.leap && moon.day <= 10)) return @"12";
    return nil;
}
static NSString *seasonTag(NSString **set) {
    static NSString *lastSet, *lastTag, *lastMode; static NSTimeInterval until;
    @synchronized (NSCalendar.class) {
        NSString *mode = [FBPPrefs.shared stringForKey:FBPKeySeason] ?: @"auto";
        NSTimeInterval now = NSDate.date.timeIntervalSince1970;
        if (![mode isEqual:lastMode] || now > until) {
            NSInteger year = 0;
            lastMode = mode; until = now + 600;
            lastSet = [mode isEqual:@"noel"] ? @"13" : [mode isEqual:@"tet"] ? @"12" : [mode isEqual:@"dao"] ? @"dao" : [mode isEqual:@"auto"] ? byDate(NSDate.date,&year) : nil;
            lastTag = lastSet ? [NSString stringWithFormat:@"%@-%@-%ld",mode,lastSet,(long)year] : nil;
        }
        *set = lastSet;
        return lastTag;
    }
}
NSString *FBPSeason(void) {
    NSString *set = nil, *tag = seasonTag(&set);
    if (!tag || [set isEqual:@"dao"] || [tag isEqual:[FBPPrefs.shared stringForKey:FBPKeySeasonSkip]]) return nil;
    // Who keeps Facebook's own faces is not given others by the calendar.
    if ([tag hasPrefix:@"auto"] && [[FBPPrefs.shared stringForKey:FBPFacesSet] isEqual:@"off"]) return nil;
    return set;
}
// What comes down, whatever faces were chosen. "dao": petals, and the faces stay as they are.
static NSString *falling(void) { NSString *set = nil; seasonTag(&set); return set; }
void FBPSeasonOverruled(void) {
    NSString *set = nil, *tag = seasonTag(&set);
    if (tag) [FBPPrefs.shared setString:tag forKey:FBPKeySeasonSkip];
}

#pragma mark - What comes down

static __weak UIView *sky;
static void clearSky(void) {
    UIView *now = sky;
    if (!now) return;
    sky = nil;
    [UIView animateWithDuration:.35 animations:^{ now.alpha = 0; } completion:^(__unused BOOL done) { [now removeFromSuperview]; }];
}
static double between(double low, double high) { return low + (high - low) * arc4random_uniform(10001) / 10000.; }
// NO: it cannot be now, and is worth another try a little later. Asked for by hand, it always comes.
static BOOL comeDown(NSString *wanted) {
    NSString *set = wanted ?: falling();
    if (!set || sky) return YES;
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return NO;
    if (!wanted) {
        if (UIAccessibilityIsReduceMotionEnabled()) { FBPHealthNote(FBPKeySeason,YES,@"không rơi vì máy bật Giảm chuyển động"); return YES; }
        if (FBPLight()) { FBPHealthNote(FBPKeySeason,YES,@"không rơi vì đang ở chế độ nhẹ"); return YES; }
        if (FBPLocked() || FBPViewerActive()) return NO;
    }
    BOOL petals = ![set isEqual:@"13"], dao = FBPEnabled(FBPKeyPetalsDao), mai = FBPEnabled(FBPKeyPetalsMai);
    if (petals && !dao && !mai) { FBPHealthNote(FBPKeySeason,YES,@"không rơi vì tắt cả cánh đào và cánh mai"); return YES; }
    UIWindow *window = [FBPToastWindow appKeyWindow];
    UIImage *flake = FBPArtImage(petals ? @"petal_1" : @"face_13_prop");
    if (!window || !flake) { FBPHealthNote(FBPKeySeason,NO,window ? @"thiếu hình tuyết hoặc cánh hoa" : @"không thấy cửa sổ app"); return NO; }
    FBPHealthNote(FBPKeySeason,YES,[NSString stringWithFormat:@"bộ %@, đã rơi",set]);
    UIView *view = [[UIView alloc] initWithFrame:window.bounds];
    view.userInteractionEnabled = NO; view.accessibilityElementsHidden = YES;
    [window addSubview:view];
    sky = view;
    if (petals) {
        double lasts = FBPPetalsFall(view,dao,mai);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)((lasts + .2) * NSEC_PER_SEC)),dispatch_get_main_queue(),^{ [view removeFromSuperview]; });
        return YES;
    }
    CGSize screen = window.bounds.size;
    CFTimeInterval now = [view.layer convertTime:CACurrentMediaTime() fromLayer:nil];
    double last = 0;
    for (int i = 0; i < 30; i++) {
        CALayer *one = [CALayer layer];
        CGFloat side = between(14,30), x = between(0,screen.width), sway = between(14,44) * (i % 2 ? 1 : -1);
        one.contents = (id)flake.CGImage; one.minificationFilter = kCAFilterTrilinear; one.bounds = CGRectMake(0,0,side,side); one.opacity = 0;
        [view.layer addSublayer:one];
        UIBezierPath *way = [UIBezierPath bezierPath];
        [way moveToPoint:CGPointMake(x,-30)];
        [way addCurveToPoint:CGPointMake(x + sway,screen.height + 30) controlPoint1:CGPointMake(x + sway * 2,screen.height * .33) controlPoint2:CGPointMake(x - sway * 2,screen.height * .66)];
        CAKeyframeAnimation *fall = [CAKeyframeAnimation animationWithKeyPath:@"position"], *turn = [CAKeyframeAnimation animationWithKeyPath:@"transform.rotation.z"], *see = [CAKeyframeAnimation animationWithKeyPath:@"opacity"];
        fall.path = way.CGPath;
        turn.values = @[@0,@(between(1.5,5) * (i % 2 ? 1 : -1))];
        see.values = @[@0,@.95,@.95,@0]; see.keyTimes = @[@0,@.08,@.8,@1];
        CAAnimationGroup *all = [CAAnimationGroup animation];
        all.animations = @[fall,turn,see];
        all.duration = between(5.5,8.5); double wait = between(0,6); all.beginTime = now + wait;
        if (@available(iOS 15.0, *)) all.preferredFrameRateRange = CAFrameRateRangeMake(15,30,30);
        [one addAnimation:all forKey:@"fall"];
        last = MAX(last,wait + all.duration);
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)((last + .2) * NSEC_PER_SEC)),dispatch_get_main_queue(),^{ [view removeFromSuperview]; });
    return YES;
}
static void soon(int tries) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(2.5 * NSEC_PER_SEC)),dispatch_get_main_queue(),^{ if (!comeDown(nil) && tries > 0) soon(tries - 1); });
}
static int petalKinds(void) { return (FBPEnabled(FBPKeyPetalsDao) ? 1 : 0) | (FBPEnabled(FBPKeyPetalsMai) ? 2 : 0); }
void FBPSeasonTry(void) { comeDown(falling() ?: @"13"); }
void FBPSeasonStart(void) {
    static CFTimeInterval before;
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
        if (!falling() || (before > 0 && CACurrentMediaTime() - before < 600)) return;
        before = CACurrentMediaTime();
        soon(8);
    }];
    __block NSString *mode = [FBPPrefs.shared stringForKey:FBPKeySeason];
    __block int kinds = petalKinds();
    [NSNotificationCenter.defaultCenter addObserverForName:FBPSettingsDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
        NSString *next = [FBPPrefs.shared stringForKey:FBPKeySeason];
        int now = petalKinds();
        BOOL same = [next isEqual:mode];
        if (same && now == kinds) return;
        mode = next; kinds = now;
        if (same) {     // only which petals: a look at them, unless nothing or only snow is wanted
            clearSky();
            if (now && ![next isEqual:@"off"] && ![next isEqual:@"noel"]) dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.5 * NSEC_PER_SEC)),dispatch_get_main_queue(),^{ comeDown(@"dao"); });
            return;
        }
        [FBPPrefs.shared setString:nil forKey:FBPKeySeasonSkip];
        clearSky();
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.5 * NSEC_PER_SEC)),dispatch_get_main_queue(),^{ NSString *set = falling(); if (set) comeDown(set); });      // a look at it
    }];
}
