#import "FBPScreens.h"
#import "FBPTrace.h"
#import "FBPWallpaper.h"
#import "FBPLagWatch.h"
#import "FBPPrefs.h"
#import <AVFoundation/AVFoundation.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>

#ifndef FBP_VERSION
#define FBP_VERSION @"0.0.0"
#endif

static NSString *current = @"-";
static __weak UIViewController *currentVC;
static CFTimeInterval lastMove;
static double ownInTurn, ownTotal, woke, away;
static CGFloat farthest;
static NSMutableSet<NSString *> *taken;
static NSMutableString *text;

// Writing a screen down is felt for a moment, so each is done once for a version of the mod,
// and again only after a log was sent.
static NSString *buttonText(void);
static NSURL *whole(void) {
    NSURL *caches = [NSFileManager.defaultManager URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
    return [caches URLByAppendingPathComponent:@"facebook-pv-screens.txt"];
}
static NSString *heading(void) { return [NSString stringWithFormat:@"Facebook VN %@\n",FBP_VERSION]; }
NSString *FBPScreensText(void) {
    NSString *all = [NSString stringWithFormat:@"%@%@\n\n=== Cấu trúc màn hình: tên khung, cỡ, màu. Không có chữ hay ảnh ===\n%@",FBPLagText(),buttonText(),text ?: @""];
    text = [heading() mutableCopy];
    [taken removeAllObjects];
    [NSFileManager.defaultManager removeItemAtURL:whole() error:nil];
    return all;
}

#pragma mark - Colours as seen

// The window drawn small once. It tells the colour a plate really has, also when the
// graphics chip painted it and nothing in the app knows.
typedef struct { uint8_t *px; int w, h; CGFloat scale; } Shot;
static Shot shoot(UIWindow *w) {
    Shot s = {0};
    s.scale = .5;
    s.w = (int)(w.bounds.size.width * s.scale); s.h = (int)(w.bounds.size.height * s.scale);
    if (s.w < 10 || s.h < 10) return s;
    s.px = calloc((size_t)s.w * s.h,4);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = s.px ? CGBitmapContextCreate(s.px,s.w,s.h,8,s.w * 4,space,(CGBitmapInfo)kCGImageAlphaPremultipliedLast) : NULL;
    if (c) {
        CGContextTranslateCTM(c,0,s.h); CGContextScaleCTM(c,s.scale,-s.scale);
        UIGraphicsPushContext(c);
        [w drawViewHierarchyInRect:w.bounds afterScreenUpdates:NO];
        UIGraphicsPopContext();
    }
    CGContextRelease(c); CGColorSpaceRelease(space);
    return s;
}
static NSString *seen(Shot s, CGRect r) {
    if (!s.px) return @"-";
    int x = (int)((CGRectGetMinX(r) + MIN(6,r.size.width / 4)) * s.scale), y = (int)(CGRectGetMidY(r) * s.scale);
    if (x < 0 || y < 0 || x >= s.w || y >= s.h) return @"-";
    uint8_t *p = s.px + 4 * (y * s.w + x);
    return [NSString stringWithFormat:@"%02X%02X%02X",p[0],p[1],p[2]];
}
static BOOL parts(CGColorRef color, CGFloat *out) {
    if (!color) return NO;
    return [[UIColor colorWithCGColor:color] getRed:&out[0] green:&out[1] blue:&out[2] alpha:&out[3]];
}
static NSString *named(CGColorRef color) {
    CGFloat c[4];
    if (!parts(color,c) || c[3] < .004) return nil;
    return [NSString stringWithFormat:@"%02X%02X%02X/%d",(int)lround(MIN(1,MAX(0,c[0])) * 255),(int)lround(MIN(1,MAX(0,c[1])) * 255),(int)lround(MIN(1,MAX(0,c[2])) * 255),(int)lround(c[3] * 100)];
}

#pragma mark - The tree

typedef struct { int lines, left, glass, films, walls; Shot shot; CGSize screen; } Walk;
static NSString *shortName(id object) { return NSStringFromClass([object class]); }
// Half of Facebook's pages are one and the same kind of controller. The menu was never written
// down because the groups page, of that kind too, had been.
static NSString *screenName(UIViewController *vc) {
    NSString *name = shortName(vc);
    for (UIViewController *up = vc.parentViewController; up; up = up.parentViewController) {
        NSString *own = shortName(up);
        BOOL plain = [own containsString:@"Surface"] || [own containsString:@"Navigation"] || [own containsString:@"Chrome"] || [own containsString:@"ComponentView"];
        if (!plain) return [own isEqualToString:name] || [own hasPrefix:@"FBTabBarAnd"] || [own hasPrefix:@"UI"] ? name : [name stringByAppendingFormat:@" @ %@",own];
    }
    return name;
}
static BOOL greyish(CGColorRef color) {
    CGFloat c[4];
    return parts(color,c) && c[3] > .45 && MAX(c[0],MAX(c[1],c[2])) - MIN(c[0],MIN(c[1],c[2])) < .08 && MAX(c[0],MAX(c[1],c[2])) < .45;
}
static void layerLine(CALayer *layer, UIView *owner, UIWindow *w, int depth, Walk *walk, NSMutableString *out, NSMutableString *left) {
    CGRect r = [layer convertRect:layer.bounds toLayer:w.layer];
    if (layer.hidden || layer.opacity < .02 || r.size.width < 8 || r.size.height < 2 || !CGRectIntersectsRect(r,w.bounds)) return;
    NSString *fill = named(layer.backgroundColor);
    if (!fill && [layer isKindOfClass:CAShapeLayer.class] && ((CAShapeLayer *)layer).path) fill = named(((CAShapeLayer *)layer).fillColor);
    if ([layer isKindOfClass:AVPlayerLayer.class] && ((AVPlayerLayer *)layer).player.rate > 0) walk->films++;
    BOOL known = [layer isMemberOfClass:CALayer.class];
    if (!fill && !layer.contents && known) return;
    if (walk->lines-- <= 0) return;
    [out appendFormat:@"%*s~ %@ %.0f,%.0f %.0fx%.0f %@%@ px=%@\n",depth,"",shortName(layer),r.origin.x,r.origin.y,r.size.width,r.size.height,
        fill ?: @"-",layer.contents ? @" hình" : @"",seen(walk->shot,r)];
    if (walk->left > 0 && r.size.width >= 24 && r.size.height >= 18 && (greyish(layer.backgroundColor) || [shortName(layer) containsString:@"Metal"])) {
        walk->left--;
        [left appendFormat:@"  lớp %@ %.0f,%.0f %.0fx%.0f %@ px=%@ trong %@\n",shortName(layer),r.origin.x,r.origin.y,r.size.width,r.size.height,fill ?: @"-",seen(walk->shot,r),shortName(owner)];
    }
}
static void walkView(UIView *v, UIWindow *w, int depth, int level, Walk *walk, NSMutableString *out, NSMutableString *left) {
    if (v.hidden || v.alpha < .02 || level > 120 || walk->lines <= 0) return;
    CGRect r = [v convertRect:v.bounds toView:w];
    if (!CGRectIntersectsRect(r,w.bounds) && v.clipsToBounds) return;
    if ([v isKindOfClass:FBPWallpaper.class]) { [out appendFormat:@"%*s[nền] %.0fx%.0f\n",depth,"",r.size.width,r.size.height]; walk->lines--; walk->walls++;
        for (CALayer *sub in v.layer.sublayers) if ([sub isKindOfClass:AVPlayerLayer.class] && ((AVPlayerLayer *)sub).player.rate > 0) walk->films++;
        return; }
    BOOL effect = [v isKindOfClass:UIVisualEffectView.class] && ((UIVisualEffectView *)v).effect;
    CGColorRef bg = v.layer.backgroundColor;
    NSString *fill = named(bg);
    CALayer *layer = v.layer;
    if ([layer isKindOfClass:CAShapeLayer.class] && ((CAShapeLayer *)layer).path) { bg = ((CAShapeLayer *)layer).fillColor; fill = named(bg) ?: fill; }
    BOOL own = FBPHasPane(v), odd = ![layer isMemberOfClass:CALayer.class] && ![layer isKindOfClass:CAShapeLayer.class];
    BOOL inside = CGRectIntersectsRect(r,w.bounds);
    BOOL tell = inside && (fill || effect || own || layer.contents || odd || [v isKindOfClass:UIControl.class] || [v isKindOfClass:UIScrollView.class] || v.nextResponder != v.superview);
    if (tell) {
        walk->lines--;
        [out appendFormat:@"%*s%d %@",depth,"",level,shortName(v)];
        if (v.nextResponder != v.superview && [v.nextResponder isKindOfClass:UIViewController.class]) [out appendFormat:@" <%@>",shortName(v.nextResponder)];
        [out appendFormat:@" %.0f,%.0f %.0fx%.0f %@",r.origin.x,r.origin.y,r.size.width,r.size.height,fill ?: @"-"];
        if (odd) [out appendFormat:@" lớp=%@",shortName(layer)];
        if (layer.contents) [out appendString:@" hình"];
        if (layer.cornerRadius > 0) [out appendFormat:@" bo%.0f",layer.cornerRadius];
        if (own) [out appendString:@" +kính"];
        if (effect) { [out appendString:@" [kính]"]; walk->glass++; }
        if (r.size.width >= 20 && r.size.height >= 10) [out appendFormat:@" px=%@",seen(walk->shot,r)];
        [out appendString:@"\n"];
        depth++;
        if (walk->left > 0 && !own && !effect && r.size.width >= 24 && r.size.height >= 1 && r.size.height < .7 * walk->screen.height &&
            (greyish(bg) || [shortName(layer) containsString:@"Metal"])) {
            walk->left--;
            UIView *a = v.superview, *b = a.superview, *c = b.superview;
            [left appendFormat:@"  %@ %.0f,%.0f %.0fx%.0f %@ px=%@ %@ sâu %d trong %@ < %@ < %@\n",shortName(v),r.origin.x,r.origin.y,r.size.width,r.size.height,fill ?: @"-",
                seen(walk->shot,r),FBPSurfaceWhy(v),level,shortName(a),shortName(b),shortName(c)];
        }
    }
    if (effect) return;
    for (CALayer *sub in layer.sublayers) if (![sub.delegate isKindOfClass:UIView.class]) layerLine(sub,v,w,depth,walk,out,left);
    for (UIView *sub in v.subviews) walkView(sub,w,depth,level + 1,walk,out,left);
}

#pragma mark - Every button

// One line for each button of a screen: class, place, size, the colour behind it, its picture's
// name in Facebook's own files, what it calls, whether glass lies under it and why not. Never a
// title, a name or a number of somebody.
static NSMutableDictionary<NSString *,NSString *> *buttonLists;
static NSMutableDictionary<NSString *,NSNumber *> *buttonTakes;
static NSMutableArray<NSString *> *presses;
static CFTimeInterval lastButtons;
static NSURL *buttonFile(void) {
    return [[NSFileManager.defaultManager URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject URLByAppendingPathComponent:@"facebook-vn-buttons.plist"];
}
static NSString *codeName(NSString *name) {
    static NSCharacterSet *odd; static NSRegularExpression *number; static dispatch_once_t once;
    dispatch_once(&once,^{
        odd = [NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_.-:$"].invertedSet;
        number = [NSRegularExpression regularExpressionWithPattern:@"[0-9]{5,}" options:0 error:nil];
    });
    if (![name isKindOfClass:NSString.class] || !name.length || name.length > 64 || [name rangeOfCharacterFromSet:odd].location != NSNotFound) return nil;
    return [number firstMatchInString:name options:0 range:NSMakeRange(0,name.length)] ? nil : name;
}
// Only what is plainly a part's name ("ufi-like-button"): somebody's user name has no dash.
static NSString *partName(NSString *name) {
    return codeName(name) && [name rangeOfString:@"^[a-z]+([-_][a-z]+)+$" options:NSRegularExpressionSearch].location != NSNotFound && [name containsString:@"-"] ? name : nil;
}
static NSString *pictureOf(UIView *v, int depth) {
    UIImage *image = [v isKindOfClass:UIImageView.class] ? ((UIImageView *)v).image : [v isKindOfClass:UIButton.class] ? ((UIButton *)v).currentImage : nil;
    if (image && image.capInsets.left < 1) {
        id asset = image.imageAsset;
        SEL ask = NSSelectorFromString(@"assetName");
        NSString *name = [asset respondsToSelector:ask] ? codeName(((id (*)(id,SEL))objc_msgSend)(asset,ask)) : nil;
        if ([name rangeOfString:@"^[0-9A-Fa-f]{8}-" options:NSRegularExpressionSearch].location != NSNotFound && name) name = nil;
        return name ?: [NSString stringWithFormat:@"có(%.0fx%.0f)",image.size.width,image.size.height];
    }
    if (depth > 0) for (UIView *sub in v.subviews) { NSString *name = sub.hidden ? nil : pictureOf(sub,depth - 1); if (name) return name; }
    return nil;
}
static BOOL glassy(UIView *v) { return !v.hidden && v.alpha > .02 && [v isKindOfClass:UIVisualEffectView.class] && ((UIVisualEffectView *)v).effect; }
static BOOL glassIn(UIView *v, int depth) {
    if (FBPHasPane(v)) return YES;
    for (UIView *sub in v.subviews) if (!sub.hidden && (glassy(sub) || (depth > 0 && glassIn(sub,depth - 1)))) return YES;
    return NO;
}
static NSString *glassBehind(UIView *v) {
    CGRect me = [v convertRect:v.bounds toView:nil];
    CGPoint middle = CGPointMake(CGRectGetMidX(me),CGRectGetMidY(me));
    UIView *up = v;
    for (int i = 0; up.superview && i < 60 && ![up isKindOfClass:UICollectionViewCell.class] && ![up isKindOfClass:UITableViewCell.class]; i++, up = up.superview) {   // the glass of a header lies many views up
        if (glassy(up.superview)) return @"nằm trong khung kính";
        for (UIView *sub in up.superview.subviews) {
            if (sub == up) break;
            if (glassy(sub) && CGRectContainsPoint([sub convertRect:sub.bounds toView:nil],middle)) return sub.bounds.size.height > me.size.height * 2.4 ? @"thẻ kính phía sau" : @"phía sau";
        }
    }
    return nil;
}
static NSString *callOf(UIControl *c) {
    for (id target in c.allTargets) {
        if (target == NSNull.null || [NSStringFromClass([target class]) hasPrefix:@"FBPSpring"]) continue;
        for (NSNumber *event in @[@(UIControlEventTouchUpInside),@(UIControlEventTouchDown),@(UIControlEventValueChanged),@(UIControlEventPrimaryActionTriggered)])
            for (NSString *action in [c actionsForTarget:target forControlEvent:event.unsignedIntegerValue])
                if (codeName(action)) return [NSString stringWithFormat:@"%@.%@",shortName(target),action];
    }
    return nil;
}
static void listButtons(UIView *v, UIWindow *w, int depth, int *left, int *count, int *bare, Shot shot, NSMutableString *out) {
    if (depth > 120 || --*left < 0 || *count >= 170 || v.hidden || v.alpha < .02 || [v isKindOfClass:UIVisualEffectView.class] || [v isKindOfClass:FBPWallpaper.class] || [v isKindOfClass:UITabBar.class]) return;
    BOOL control = [v isKindOfClass:UIControl.class], tap = NO;
    if (!control && v.userInteractionEnabled && v.gestureRecognizers.count && v.bounds.size.height <= 90)
        for (UIGestureRecognizer *g in v.gestureRecognizers) if (g.enabled && ![g isKindOfClass:UIPanGestureRecognizer.class] && ![g isKindOfClass:UIPinchGestureRecognizer.class]) tap = YES;
    CGRect r = [v convertRect:v.bounds toView:w];
    if ((control || tap) && r.size.width >= 14 && r.size.height >= 14 && CGRectIntersectsRect(r,w.bounds)) {
        NSString *behind = glassIn(v,5) ? @"trong nút" : glassBehind(v), *picture = pictureOf(v,5), *call = control ? callOf((UIControl *)v) : nil, *mark = partName(v.accessibilityIdentifier);
        NSString *why = @"";
        CGFloat r0=0,g0=0,b0=0,a0=0;
        CGColorRef plate = v.layer.backgroundColor;
        BOOL solid = !behind && plate && [[UIColor colorWithCGColor:plate] getRed:&r0 green:&g0 blue:&b0 alpha:&a0] && a0 > .5;
        if (solid) ++*bare;             // words and faces have no plate, and want no glass
        if (!behind) {
            why = [NSString stringWithFormat:@" %@%@",[v isKindOfClass:UIButton.class] ? FBPButtonWhy((UIButton *)v) : FBPSurfaceWhy(v),r.size.height <= 90 ? FBPPlateWhy(v) : @""];
        }
        ++*count;
        [out appendFormat:@"  %@ %@ %.0f,%.0f %.0fx%.0f nền=%@ px=%@%@%@%@ kính=%@%@%@ · trong %@\n",control ? @"nút" : @"chạm",shortName(v),r.origin.x,r.origin.y,r.size.width,r.size.height,
            named(v.layer.backgroundColor) ?: @"-",seen(shot,r),mark ? [@" id=" stringByAppendingString:mark] : @"",picture ? [@" hình=" stringByAppendingString:picture] : @"",
            call ? [@" gọi=" stringByAppendingString:call] : @"",behind ?: @"không",why,solid ? @" <== NỀN ĐẶC CHƯA CÓ KÍNH" : @"",shortName(v.superview)];
    }
    for (UIView *sub in v.subviews) listButtons(sub,w,depth + 1,left,count,bare,shot,out);
}
static void takeButtons(void) {
    UIWindow *w = currentVC.viewIfLoaded.window;
    if (!w || FBPViewerActive()) return;
    // The mod's own pages and the sheets of the system fill the list and say nothing about Facebook.
    for (NSString *start in @[@"FBP",@"UIActivity",@"UIAlert",@"UIDocument",@"_UI"]) if ([current hasPrefix:start]) return;
    FBPLagTurnEnded();
    lastButtons = CACurrentMediaTime();
    int left = 6000, count = 0, bare = 0;
    Shot shot = {0};
    if (buttonTakes[current].intValue < 2) shot = shoot(w);      // the picture is the dear part: once a screen
    NSMutableString *out = [NSMutableString string];
    listButtons(w,w,0,&left,&count,&bare,shot,out);
    free(shot.px);
    if (woke > 0) woke = CACurrentMediaTime();
    if (!count) return;
    NSDateFormatter *clock = [NSDateFormatter new];
    clock.dateFormat = @"HH:mm:ss";
    NSString *all = [NSString stringWithFormat:@"-- %@ · %@ · %d nút, %d nút nền đặc chưa có kính · %.0f ms%@\n%@",current,[clock stringFromDate:NSDate.date],count,bare,(CACurrentMediaTime() - lastButtons) * 1000,FBPLiquidLS() ? @" · Liquid LS" : @"",out];
    // The latest of each screen, and the one with the most in it: a menu or a panel that was open.
    NSString *more = [current stringByAppendingString:@" (nhiều nút nhất)"];
    if (buttonLists.count >= 120 && !buttonLists[current]) return;
    if (buttonLists[more].length < all.length) { buttonLists[more] = all; [buttonLists removeObjectForKey:current]; }
    else buttonLists[current] = all;
    NSDictionary *keep = @{@"v": heading(), @"s": [buttonLists copy]};
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{ [keep writeToURL:buttonFile() error:nil]; });
}
// A few milliseconds each: when a screen is new, after a press, and now and then while it stands.
static void buttonsWhenCalm(void) {
    if (!buttonLists || !FBPEnabled(FBPKeyDeepLog)) return;
    CFTimeInterval now = CACurrentMediaTime();
    int times = buttonTakes[current].intValue;
    if (times >= 6 || now - lastButtons < (times ? 4 : 1.5) || now - lastMove < .6) return;
    buttonTakes[current] = @(times + 1);
    takeButtons();
}
void FBPScreensPressed(UIControl *button, SEL action, id target) {
    if (!buttonLists || !FBPEnabled(FBPKeyDeepLog)) return;
    NSString *call = codeName(NSStringFromSelector(action));
    if (!call || [shortName(target) hasPrefix:@"FBP"]) return;
    static CFTimeInterval last; static __weak UIControl *latest;
    CFTimeInterval now = CACurrentMediaTime();
    if (latest == button && now - last < .25) return;
    latest = button; last = now;
    CGRect r = [button convertRect:button.bounds toView:nil];
    [presses addObject:[NSString stringWithFormat:@"  %@ %.0f,%.0f %.0fx%.0f gọi=%@.%@ ở %@\n",shortName(button),r.origin.x,r.origin.y,r.size.width,r.size.height,shortName(target),call,current]];
    if (presses.count > 40) [presses removeObjectAtIndex:0];
    // What opened may have buttons of its own.
    int times = buttonTakes[current].intValue;
    if (times >= 6) buttonTakes[current] = @5;
}
static NSString *buttonText(void) {
    if (!buttonLists.count && !presses.count) return @"";
    NSMutableString *out = [NSMutableString stringWithString:@"\n\n=== Các nút của từng màn hình: tên lớp, chỗ, cỡ, màu, lệnh. Không có chữ hay tên người ===\n"];
    for (NSString *key in [buttonLists.allKeys sortedArrayUsingSelector:@selector(compare:)]) [out appendString:buttonLists[key]];
    if (presses.count) { [out appendString:@"=== Nút vừa bấm ===\n"]; [out appendString:[presses componentsJoinedByString:@""]]; }
    [presses removeAllObjects];
    return out;
}

static void take(NSString *key, NSString *note) {
    UIWindow *w = currentVC.viewIfLoaded.window;
    if (!w || text.length > 1500000) return;
    FBPLagTurnEnded();                       // writing this down is not the app being slow
    CFTimeInterval began = CACurrentMediaTime();
    Walk walk = { .lines = 1000, .left = 120, .shot = shoot(w), .screen = w.bounds.size };
    NSMutableString *out = [NSMutableString string], *left = [NSMutableString string];
    walkView(w,w,0,0,&walk,out,left);
    free(walk.shot.px);
    NSDateFormatter *clock = [NSDateFormatter new];
    clock.dateFormat = @"HH:mm:ss";
    NSMutableString *line = [NSMutableString string];
    for (UIViewController *vc = currentVC; vc; vc = vc.parentViewController ?: vc.presentingViewController) [line appendFormat:@"%@%@",line.length ? @" < " : @"",shortName(vc)];
    [text appendFormat:@"\n== %@ %@|%@ · %d tấm kính, %d lớp nền, %d phim đang chạy%@ · ghi mất %.0f ms\nĐường tới màn hình: %@\nCòn nền xám, chưa có kính:\n%@Toàn bộ:\n%@",[clock stringFromDate:NSDate.date],key,note,walk.glass,walk.walls,walk.films,
        FBPViewerActive() ? @", đang xem ảnh/video" : @"",(CACurrentMediaTime() - began) * 1000,line,left.length ? left : @"  không có\n",out];
    if (woke > 0) woke = CACurrentMediaTime();
    NSString *all = [text copy];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{ [all writeToURL:whole() atomically:YES encoding:NSUTF8StringEncoding error:nil]; });
}
static void takeWhenCalm(NSString *key, NSString *note, int tries) {
    if (![current isEqualToString:key] || tries > 24) { [taken removeObject:[key stringByAppendingString:note]]; return; }
    if (CACurrentMediaTime() - lastMove < .6) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.5 * NSEC_PER_SEC)),dispatch_get_main_queue(),^{ takeWhenCalm(key,note,tries + 1); });
        return;
    }
    take(key,note);
}
static void want(NSString *note, double wait) {
    if (!FBPEnabled(FBPKeyDeepLog)) return;
    NSString *key = current, *mark = [key stringByAppendingString:note];
    if (!taken || [taken containsObject:mark] || taken.count >= 90) return;
    [taken addObject:mark];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(wait * NSEC_PER_SEC)),dispatch_get_main_queue(),^{ takeWhenCalm(key,note,0); });
}
// The page on top, found from the window down. Waiting for a controller to say it had
// appeared missed tabs, the menu and the profile, and once a hidden window of the keyboard
// had said so, nothing else was written down.
static BOOL fills(UIView *v, UIWindow *w) {
    if (!v || v.window != w) return NO;
    for (UIView *up = v; up; up = up.superview) if (up.hidden || up.alpha < .02) return NO;
    CGRect shown = CGRectIntersection([v convertRect:v.bounds toView:w],w.bounds);
    return !CGRectIsNull(shown) && shown.size.width > .6 * w.bounds.size.width && shown.size.height > .55 * w.bounds.size.height;
}
static UIViewController *deepest(UIViewController *vc, UIWindow *w) {
    for (int level = 0; level < 24; level++) {
        UIViewController *over = vc.presentedViewController;
        if (over && !over.isBeingDismissed && over.viewIfLoaded.window == w) { vc = over; continue; }
        UIViewController *next = nil;
        NSUInteger at = 0;
        for (UIViewController *child in vc.childViewControllers) {
            if (!fills(child.viewIfLoaded,w)) continue;
            NSUInteger z = [child.view.superview.subviews indexOfObjectIdenticalTo:child.view];
            if (next && next.view.superview == child.view.superview && z < at) continue;
            next = child; at = z;
        }
        if (!next) break;
        vc = next;
    }
    return vc;
}
static UIWindow *mainWindow(void) {
    UIWindow *best = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *w in ((UIWindowScene *)scene).windows) {
            NSString *name = shortName(w);
            if (w.hidden || w.alpha < .02 || !w.rootViewController || w.windowLevel != UIWindowLevelNormal || [name hasPrefix:@"FBP"] ||
                [name hasPrefix:@"UIText"] || [name hasPrefix:@"UIRemote"] || [name hasPrefix:@"_UI"]) continue;
            if (!best || w.isKeyWindow) best = w;
        }
    }
    return best;
}
static void look(void) {
    if (!taken || !FBPEnabled(FBPKeyDeepLog) || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    double cost = FBPCostBegin();
    UIWindow *w = mainWindow();
    UIViewController *vc = w ? deepest(w.rootViewController,w) : nil;
    if (vc) {
        if (vc != currentVC) {
            current = screenName(vc); currentVC = vc; farthest = 0;
            FBPTraceLine(@"màn hình: %@",current);
        }
        want(@"",.9);
        buttonsWhenCalm();
    }
    FBPLagPlace(current,CACurrentMediaTime() - lastMove < .3);
    FBPCostEnd(cost);
}
void FBPScreensAppeared(UIViewController *vc) {
    static CFTimeInterval last;
    CFTimeInterval now = CACurrentMediaTime();
    if (now - last < .2) return;
    last = now;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.35 * NSEC_PER_SEC)),dispatch_get_main_queue(),^{ look(); });
}
void FBPScreensNote(NSString *what) { want(what,.35); }
void FBPScreensFloated(UIView *panel) {
    static __weak UIView *latest;
    if (latest == panel) return;
    latest = panel;
    want([@"bảng " stringByAppendingString:shortName(panel)],.8);
}
void FBPScreensScrolled(UIScrollView *list) {
    lastMove = CACurrentMediaTime();
    FBPLagPlace(current,YES);
    CGFloat down = list.contentOffset.y + list.adjustedContentInset.top;
    if (down > farthest) farthest = down;
    if (farthest > 320 && down > 260) want(@"đã cuộn",.8);
}

#pragma mark - Frames

// The main thread can be idle while the screen is late: what is slow then is the drawing of it.
@interface FBPFrames : NSObject
@end
static CADisplayLink *frames;
static CFTimeInterval framesFrom, framesLast, framesWorst, framesMoved;
static int framesSeen, framesLate;
@implementation FBPFrames
+ (void)tick:(CADisplayLink *)link {
    CFTimeInterval now = link.timestamp, gap = now - framesLast, due = link.targetTimestamp - now;
    if (framesLast > 0) {
        framesSeen++;
        if (gap > MAX(.0125,due * 1.6)) framesLate++;
        if (gap > framesWorst) framesWorst = gap;
    }
    framesLast = now;
    if (CACurrentMediaTime() - framesMoved < .15) return;
    link.paused = YES;
    double took = now - framesFrom;
    static int told;
    if (took < 1.2 || framesSeen < 20 || told > 60) return;
    told++;
    FBPTraceLine(@"lướt: %.1f s · %.0f khung/giây · trễ %d trên %d · lâu nhất %.0f ms · nóng mức %ld%@ · %@",took,framesSeen / took,framesLate,framesSeen,framesWorst * 1000,(long)NSProcessInfo.processInfo.thermalState,NSProcessInfo.processInfo.lowPowerModeEnabled ? @" · tiết kiệm pin" : @"",current);
}
@end
void FBPFramesScrolled(void) {
    framesMoved = CACurrentMediaTime();
    if (!frames) {
        frames = [CADisplayLink displayLinkWithTarget:FBPFrames.class selector:@selector(tick:)];
        if (@available(iOS 15.0, *)) frames.preferredFrameRateRange = CAFrameRateRangeMake(60,120,120);
        frames.paused = YES;
        [frames addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    }
    if (!frames.paused) return;
    framesFrom = framesMoved; framesLast = framesWorst = 0; framesSeen = framesLate = 0;
    frames.paused = NO;
}

#pragma mark - Time

static int nested;
double FBPCostBegin(void) { return NSThread.isMainThread && nested++ == 0 ? CACurrentMediaTime() : 0; }
void FBPCostEnd(double began) {
    if (!NSThread.isMainThread) return;
    if (nested > 0) nested--;
    if (began <= 0) return;
    double took = CACurrentMediaTime() - began;
    ownInTurn += took; ownTotal += took;
}
static void watchTurns(void) {
    for (NSString *name in @[UIApplicationWillResignActiveNotification,UIApplicationDidEnterBackgroundNotification,UIApplicationWillEnterForegroundNotification,UIApplicationDidBecomeActiveNotification])
        [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) { away = CACurrentMediaTime(); }];
    static double busy, since;
    static int over16, over33, over100, told;
    since = CACurrentMediaTime();
    CFRunLoopObserverRef wake = CFRunLoopObserverCreateWithHandler(NULL,kCFRunLoopAfterWaiting | kCFRunLoopEntry,true,-2000000,^(CFRunLoopObserverRef o, CFRunLoopActivity a) {
        woke = CACurrentMediaTime(); ownInTurn = 0;
        FBPLagTurnBegan(woke);
    });
    CFRunLoopObserverRef rest = CFRunLoopObserverCreateWithHandler(NULL,kCFRunLoopBeforeWaiting,true,2100000,^(CFRunLoopObserverRef o, CFRunLoopActivity a) {
        FBPLagTurnEnded();
        double now = CACurrentMediaTime(), took = woke > 0 && away < woke ? now - woke : 0;     // iOS stopped the app meanwhile
        woke = 0;
        if (took > 20) took = 0;            // the phone was asleep: iOS closes an app that is busy that long
        // In the background iOS holds the app still in the middle of a turn, and nobody is looking.
        if (took > .1 && UIApplication.sharedApplication.applicationState == UIApplicationStateBackground) took = 0;
        busy += took;
        if (took > .016) over16++;
        if (took > .033) over33++;
        if (took > .1) {
            over100++;
            if (told < 80) { told++; FBPTraceLine(@"lag: khựng %.0f ms ở %@, phần của Facebook VN %.0f ms%@",took * 1000,current,ownInTurn * 1000,now - lastMove < .3 ? @", đang cuộn" : @""); }
        }
        ownInTurn = 0;
        if (now - since < 60) return;
        if (over16 > 5) FBPTraceLine(@"lag: 1 phút · bận %.1f s, Facebook VN %.2f s · quá 16 ms %d lần, 33 ms %d lần, 100 ms %d lần · %@",busy,ownTotal,over16,over33,over100,current);
        since = now; busy = ownTotal = 0; over16 = over33 = over100 = 0;
    });
    CFRunLoopAddObserver(CFRunLoopGetMain(),wake,kCFRunLoopCommonModes);
    CFRunLoopAddObserver(CFRunLoopGetMain(),rest,kCFRunLoopCommonModes);
    CFRelease(wake); CFRelease(rest);
}

void FBPScreensStart(void) {
    static dispatch_once_t once;
    dispatch_once(&once,^{
        taken = [NSMutableSet set];
        NSDictionary *before = [NSDictionary dictionaryWithContentsOfURL:buttonFile() error:nil];
        buttonLists = [before[@"v"] isEqual:heading()] && [before[@"s"] isKindOfClass:NSDictionary.class] ? [before[@"s"] mutableCopy] : [NSMutableDictionary dictionary];
        buttonTakes = [NSMutableDictionary dictionary];
        presses = [NSMutableArray array];
        NSString *kept = [NSString stringWithContentsOfURL:whole() encoding:NSUTF8StringEncoding error:nil];
        text = [kept hasPrefix:heading()] ? [kept mutableCopy] : [heading() mutableCopy];
        for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
            if (![line hasPrefix:@"== "] || line.length < 14) continue;
            NSString *mark = [[line substringFromIndex:12] componentsSeparatedByString:@" ·"].firstObject;
            [taken addObject:[mark stringByReplacingOccurrencesOfString:@"|" withString:@""]];
        }
        watchTurns();
        FBPLagWatchStart();
        if (!FBPEnabled(FBPKeyDeepLog)) return;
        NSTimer *timer = [NSTimer timerWithTimeInterval:1 repeats:YES block:^(NSTimer *t) { look(); }];
        timer.tolerance = .3;
        [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
    });
}
