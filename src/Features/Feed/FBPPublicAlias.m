#import "FBPPrefs.h"
#import "FBPResources.h"
#import "FBPToast.h"

// One complete rendered label only. Never combine neighbouring labels, read
// accessibility metadata or look up an account. Empty means a generic label.
// Keep this pattern in sync with the examples exercised by tests/public-alias.cjs.
static NSString *FBPParseAlias(NSString *text) {
    if (text.length == 0 || text.length > 128) return nil;
    static NSRegularExpression *pattern;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *marker = @"(?:(?:thành viên|người tham gia|người đăng|tác giả|người bình luận) ẩn danh|anonymous (?:participant|member|author|commenter|poster))";
        NSString *name = @"[\\p{L}\\p{N}][\\p{L}\\p{M}\\p{N} _'’-]{0,47}";
        NSString *format = @"^(?:%1$@(?: (#?[0-9]{1,8})| \\((%2$@)\\)| (?:· |[-–—] )?(?:biệt danh|nickname) *: *(%2$@))?|(%2$@) · %1$@)$";
        pattern = [NSRegularExpression regularExpressionWithPattern:
                   [NSString stringWithFormat:format, marker, name]
                   options:NSRegularExpressionCaseInsensitive error:nil];
    });
    NSString *line = [[text precomposedStringWithCanonicalMapping]
                      stringByReplacingOccurrencesOfString:@"\u00a0" withString:@" "];
    NSRange range = NSMakeRange(0, line.length);
    NSTextCheckingResult *match = [pattern firstMatchInString:line options:0 range:range];
    if (!match || !NSEqualRanges(match.range, range)) return nil;
    for (NSUInteger i = 1; i < match.numberOfRanges; i++) {
        NSRange r = [match rangeAtIndex:i];
        if (r.location == NSNotFound) continue;
        if (i == 1) return line;
        return [[line substringWithRange:r] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    }
    return @"";
}

// UILabel is usually non-interactive, so hitTest: alone lands on the wrapper.
// Follow the frontmost visible path at the gesture midpoint, never the whole feed.
static NSString *FBPAliasAtPoint(UIView *view, CGPoint point, NSUInteger depth) {
    if (depth > 24 || view.hidden || view.alpha < 0.1 ||
        !CGRectContainsPoint(view.bounds, point) || [view isKindOfClass:UITextField.class]) return nil;
    if ([view isKindOfClass:UILabel.class]) return FBPParseAlias(((UILabel *)view).text);
    if ([view isKindOfClass:UITextView.class]) {
        UITextView *label = (UITextView *)view;
        return label.editable || label.secureTextEntry ? nil : FBPParseAlias(label.text);
    }
    for (UIView *child in view.subviews.reverseObjectEnumerator) {
        CGPoint local = [child convertPoint:point fromView:view];
        if (child.hidden || child.alpha < 0.1 || !CGRectContainsPoint(child.bounds, local)) continue;
        NSString *alias = FBPAliasAtPoint(child, local, depth + 1);
        if (alias != nil || child.userInteractionEnabled || child.opaque) return alias;
    }
    return nil;
}

@interface FBPAliasReader : NSObject <UIGestureRecognizerDelegate>
@end

@implementation FBPAliasReader
- (void)install:(UIWindow *)window {
    if (!window.isKeyWindow || window.windowLevel != UIWindowLevelNormal) return;
    for (UIGestureRecognizer *gesture in window.gestureRecognizers)
        if (gesture.delegate == self) return;
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(readAlias:)];
    tap.numberOfTouchesRequired = 2;
    tap.cancelsTouchesInView = NO;
    tap.delaysTouchesBegan = NO;
    tap.delaysTouchesEnded = NO;
    tap.delegate = self;
    [window addGestureRecognizer:tap];
}
- (void)windowChanged:(NSNotification *)note {
    if ([note.object isKindOfClass:UIWindow.class]) [self install:note.object];
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    return !UIAccessibilityIsVoiceOverRunning() && FBPEnabled(FBPKeyPublicAlias);
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture
       shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return YES;
}
- (void)readAlias:(UITapGestureRecognizer *)tap {
    if (tap.state != UIGestureRecognizerStateRecognized || !FBPEnabled(FBPKeyPublicAlias)) return;
    NSString *alias = FBPAliasAtPoint(tap.view, [tap locationInView:tap.view], 0);
    if (alias == nil) return;
    [FBPToastManager.shared showMessage:(alias.length ? alias : FBPL(@"publicalias.generic")) success:YES];
}
@end

void FBPInstallPublicAlias(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        static FBPAliasReader *reader;
        if (reader) return;
        reader = [FBPAliasReader new];
        [NSNotificationCenter.defaultCenter addObserver:reader selector:@selector(windowChanged:)
            name:UIWindowDidBecomeKeyNotification object:nil];
        [reader install:FBPToastWindow.appKeyWindow];
    });
}
