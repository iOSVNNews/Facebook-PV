// Facebook's full-screen "Security alert: update your iPhone".
//
// The page is written on Facebook's servers and comes in one of the generic frames the app
// has for that (a promotion, or a Bloks screen), so there is no class of its own to stop. It
// is known by what it says: its heading and its button both name updating the iPhone, and its
// steps name Settings. A post or a news article that quotes the page is never in such a frame.
//
// What the page warns of is real, so it is told once for each version of iOS, in our own words.

#import "FBPSystemUpdate.h"
#import "FBPV.h"
#import "FBPPrefs.h"
#import "FBPTrace.h"
#import "FBPResources.h"
#import "FBPAlert.h"
#import <objc/message.h>
#import <objc/runtime.h>

static NSString *const kTold = @"systemUpdateTold";

// The frames such a page comes in. The answer belongs to the class.
static BOOL frameOfTheirs(UIViewController *vc) {
    static NSMapTable<Class,NSNumber *> *known;
    if (!known) known = [NSMapTable strongToStrongObjectsMapTable];
    NSNumber *answer = [known objectForKey:vc.class];
    if (answer) return answer.boolValue;
    NSString *name = NSStringFromClass(vc.class);
    BOOL yes = NO;
    for (NSString *part in @[@"Bloks",@"BKScreen",@"BKCds",@"CDS",@"QuickPromotion",@"Interstitial",@"NativeTemplate",@"Checkpoint",@"ModalDialog"])
        if ([name containsString:part]) { yes = YES; break; }
    [known setObject:@(yes) forKey:vc.class];
    return yes;
}

static NSString *wordsOf(UIView *v) {
    if ([v isKindOfClass:UILabel.class]) return ((UILabel *)v).text;
    if ([v isKindOfClass:UITextView.class]) return ((UITextView *)v).text;
    if ([v isKindOfClass:UIButton.class]) return nil;              // its label is looked at
    // Words drawn by something else are still told to VoiceOver.
    if (![NSStringFromClass(v.class) containsString:@"Text"] || ![v respondsToSelector:@selector(attributedString)])
        return v.isAccessibilityElement ? v.accessibilityLabel : nil;
    id text = ((id (*)(id,SEL))objc_msgSend)(v,@selector(attributedString));
    return [text isKindOfClass:NSAttributedString.class] ? ((NSAttributedString *)text).string : nil;
}
typedef struct { int texts, asks, steps, left; } Read;
static void readPage(UIView *v, int depth, Read *page) {
    if (v.hidden || v.alpha < .02 || depth > 90 || page->left-- <= 0) return;
    NSString *said = wordsOf(v);
    if (said.length > 1) {
        page->texts++;
        // Accents can be written in two ways, and a gap can be a hard one.
        NSString *plain = [[said.precomposedStringWithCanonicalMapping lowercaseString] stringByReplacingOccurrencesOfString:@"\u00a0" withString:@" "];
        BOOL device = [plain containsString:@"iphone"] || [plain containsString:@"ipad"];
        if (device && said.length < 90 && ([plain containsString:@"cập nhật"] || [plain containsString:@"update your"])) page->asks++;
        for (NSString *step in @[@"cập nhật phần mềm",@"phần cài đặt",@"software update",@"open settings",@"go to settings",@"settings on your"])
            if ([plain containsString:step]) { page->steps++; break; }
    }
    for (UIView *sub in v.subviews) readPage(sub,depth + 1,page);
}
static BOOL updatePage(UIViewController *vc, BOOL last) {
    if (!vc.viewIfLoaded.window) return NO;
    Read page = { .left = 1200 };
    readPage(vc.view,0,&page);
    BOOL yes = page.asks >= 2 && page.steps >= 1 && page.texts <= 40;
    if (last && !yes && page.asks) FBPTraceLine(@"system update page: not sure of %@, %d texts, %d asks, %d steps",NSStringFromClass(vc.class),page.texts,page.asks,page.steps);
    return yes;
}

static void tellOnce(void) {
    NSString *system = UIDevice.currentDevice.systemVersion;
    if ([[NSUserDefaults.standardUserDefaults stringForKey:kTold] isEqualToString:system]) return;
    [NSUserDefaults.standardUserDefaults setObject:system forKey:kTold];
    [FBPAlert showWithTitle:FBPL(@"systemupdate.closed.title") message:FBPL(@"systemupdate.closed.body") cancelTitle:nil
               confirmTitle:FBPL(@"systemupdate.closed.ok") destructive:NO onConfirm:nil onCancel:nil];
}
static void later(double wait, dispatch_block_t what) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(wait * NSEC_PER_SEC)),dispatch_get_main_queue(),what);
}
// Presented: taken down. Pushed: gone back from. Anything else is the app's own root, and
// taking that away would leave nothing on the screen.
static void closePage(UIViewController *vc, int again) {
    if (!vc.viewIfLoaded.window) { tellOnce(); return; }
    NSMutableString *way = [NSMutableString string];
    UIViewController *promotion = nil, *shown = nil;
    for (UIViewController *up = vc; up; up = up.parentViewController) {
        [way appendFormat:@"%@%@",way.length ? @" < " : @"",NSStringFromClass(up.class)];
        if (!promotion && [up respondsToSelector:NSSelectorFromString(@"closeNuxAnimated:")]) promotion = up;
        if (!up.parentViewController && up.presentingViewController) shown = up;
    }
    UINavigationController *nav = vc.navigationController;
    NSString *how = nil;
    if (promotion && again == 0) {
        how = @"closed as a promotion";
        ((void (*)(id,SEL,BOOL))objc_msgSend)(promotion,NSSelectorFromString(@"closeNuxAnimated:"),NO);
    } else if (nav.viewControllers.count > 1) {
        UIViewController *member = vc;
        while (member && member.parentViewController != nav) member = member.parentViewController;
        NSUInteger at = member ? [nav.viewControllers indexOfObjectIdenticalTo:member] : NSNotFound;
        if (at != NSNotFound && at > 0) { how = @"gone back"; [nav popToViewController:nav.viewControllers[at - 1] animated:NO]; }
    }
    if (!how && shown) { how = @"dismissed"; [shown.presentingViewController dismissViewControllerAnimated:NO completion:nil]; }
    FBPTraceLine(@"system update page: %@ · %@",how ?: @"left alone, it is the root",way);
    if (!how) return;
    later(.7,^{ if (again < 2) closePage(vc,again + 1); else if (!vc.viewIfLoaded.window) tellOnce(); });
}

void FBPSystemUpdateCheck(UIViewController *vc) {
    if (!FBPEnabled(FBPKeyNoSystemUpdate) || !frameOfTheirs(vc)) return;
    static char doneKey;
    objc_setAssociatedObject(vc,&doneKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIViewController *kept = vc;
    // The words of such a page can come from the network after its frame.
    for (NSNumber *wait in @[@0,@.15,@.4,@.9,@1.8,@3.5,@7]) {
        dispatch_block_t look = ^{
            UIViewController *page = kept;
            if (!page || objc_getAssociatedObject(page,&doneKey) || !updatePage(page,wait.doubleValue == 7)) return;
            objc_setAssociatedObject(page,&doneKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            closePage(page,0);
        };
        if (wait.doubleValue == 0) dispatch_async(dispatch_get_main_queue(),look); else later(wait.doubleValue,look);
    }
}
