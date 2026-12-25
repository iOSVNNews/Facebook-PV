// Two taps on the words of a post, a comment or a message: they are on the pasteboard.
//
// One recognizer on each window, and it takes part only in touches that lie on words worth
// copying: photos, films and buttons keep their own two taps ("like", zoom) and answer to one tap
// as fast as ever. On words, Facebook's single tap (open the post, "See more") waits until it is
// clear that no second tap follows, or the post would be open before that one lands.
//
// Verified in build 591: FBRichTextView and FoATextKitView, both controls, hold the whole text
// in -attributedString however much of it is shown; FBRichTextKitView has the same property.
#import "FBPExtras.h"
#import "FBPHealth.h"
#import "FBPPrefs.h"
#import "FBPResources.h"
#import "FBPToast.h"
#import "FBPTrace.h"
#import <UIKit/UIGestureRecognizerSubclass.h>
#import <objc/message.h>
#import <objc/runtime.h>

static const NSTimeInterval kSecond = .28;       // how long the second tap may take

#pragma mark - The words under a finger

static BOOL named(UIView *v, NSString *part) { return [NSStringFromClass(v.class) containsString:part]; }

static NSString *wordsIn(UIView *v) {
    static SEL ways[2]; static dispatch_once_t once;
    dispatch_once(&once,^{ ways[0] = NSSelectorFromString(@"attributedString"); ways[1] = NSSelectorFromString(@"attributedText"); });
    id said = nil;
    if ([v isKindOfClass:UILabel.class]) said = ((UILabel *)v).text;
    else if ([v isKindOfClass:UITextView.class]) said = ((UITextView *)v).text;
    else if (named(v,@"Text") || named(v,@"Paragraph"))
        for (int i = 0; i < 2 && !said; i++) if ([v respondsToSelector:ways[i]]) said = ((id (*)(id,SEL))objc_msgSend)(v,ways[i]);
    if ([said isKindOfClass:NSAttributedString.class]) said = [said string];
    if (![said isKindOfClass:NSString.class]) return nil;
    NSString *clean = [[said stringByReplacingOccurrencesOfString:@"\uFFFC" withString:@""] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return clean.length ? clean : nil;
}

// What is typed in keeps the two taps of iOS, which choose a word.
static BOOL typedIn(UIView *v) {
    for (UIView *up = v; up; up = up.superview) {
        if ([up isKindOfClass:UITextField.class] || [up isKindOfClass:UISearchBar.class] || (up.isFirstResponder && [up conformsToProtocol:@protocol(UITextInput)])) return YES;
        if ([up isKindOfClass:UITextView.class] && ((UITextView *)up).isEditable) return YES;
    }
    return NO;
}
// "Thích", "Trả lời", "Theo dõi": to be pressed, not read. The view itself does not count, for
// Facebook's own text views are controls too, and neither does what makes a whole comment tappable.
static BOOL ofButton(UIView *v) {
    int level = 0;
    for (UIView *up = v.superview; up && level < 6; up = up.superview, level++) {
        if (named(up,@"CommentTap") || [up isKindOfClass:UICollectionViewCell.class] || [up isKindOfClass:UITableViewCell.class]) return NO;
        if (named(up,@"FooterReplyButton") || [up isKindOfClass:UINavigationBar.class] || [up isKindOfClass:UITabBar.class]) return YES;
        if (([up isKindOfClass:UIControl.class] && !wordsIn(up)) || named(up,@"TouchState")) return up.bounds.size.height <= 52;
    }
    return NO;
}
// Topmost first. A view without a size may still have subviews one can see.
static UIView *textAt(UIView *v, CGPoint at, UIView *from, int depth) {
    if (v.hidden || v.alpha < .02 || depth > 60) return nil;
    CGPoint here = [from convertPoint:at toView:v];
    BOOL within = CGRectContainsPoint(CGRectInset(v.bounds,-6,-4),here);
    if (!within && !CGRectIsEmpty(v.bounds)) return nil;
    if (within && wordsIn(v)) return v;
    for (UIView *sub in v.subviews.reverseObjectEnumerator) { UIView *found = textAt(sub,at,from,depth + 1); if (found) return found; }
    return nil;
}
static void allTexts(UIView *v, NSMutableArray<UIView *> *into, int depth) {
    if (v.hidden || v.alpha < .02 || depth > 60) return;
    if (wordsIn(v)) { [into addObject:v]; return; }
    for (UIView *sub in v.subviews) allTexts(sub,into,depth + 1);
}
@interface FBPTapCopyMark : NSObject             // says which image is the mod's
@end
@implementation FBPTapCopyMark
@end
// The settings of the mod, the alerts of iOS, and stories, where two quick taps are two steps on.
static BOOL otherPage(UIView *v) {
    static const char *mine; static dispatch_once_t once;
    dispatch_once(&once,^{ mine = class_getImageName(FBPTapCopyMark.class); });
    UIResponder *up = v;
    while (up && ![up isKindOfClass:UIViewController.class]) up = up.nextResponder;
    for (UIViewController *page = (UIViewController *)up; page; page = page.parentViewController) {
        const char *home = class_getImageName(page.class);       // not by name: Facebook has an FBPermalink… and an FBPhoto… of its own
        if ((home && mine && strcmp(home,mine) == 0) || [NSStringFromClass(page.class) containsString:@"Snacks"]
            || [page isKindOfClass:UIAlertController.class] || [page isKindOfClass:UIActivityViewController.class]) return YES;
    }
    return NO;
}
// Some lists cut the words themselves and end them so.
static NSString *withoutMore(NSString *said) {
    for (NSString *more in @[@"Xem thêm",@"See more",@"See More"]) {
        if (![said hasSuffix:more]) continue;
        NSString *rest = [[said substringToIndex:said.length - more.length] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if ([rest hasSuffix:@"…"] || [rest hasSuffix:@"..."]) return rest;
    }
    return said;
}

NSString *FBPWordsUnder(UIView *hit, CGPoint at, UIView *from) {
    if (!hit || typedIn(hit)) return nil;
    UIView *root = nil;
    for (UIView *up = hit; up && !root; up = up.superview) if ([up isKindOfClass:UICollectionViewCell.class] || [up isKindOfClass:UITableViewCell.class]) root = up;
    if (!root) for (root = hit; root.superview && ![root.superview isKindOfClass:UIWindow.class] && root.bounds.size.height < .5 * from.bounds.size.height;) root = root.superview;
    UIView *text = textAt(root,at,from,0);
    if (!text || typedIn(text) || ofButton(text) || otherPage(text)) return nil;
    // On the name over a comment the comment itself is meant.
    if ([text.accessibilityIdentifier isEqual:@"comment-author-name"]) {
        NSMutableArray<UIView *> *all = [NSMutableArray array];
        allTexts(root,all,0);
        CGRect name = [text convertRect:text.bounds toView:from];
        for (UIView *one in all) {
            CGRect box = [one convertRect:one.bounds toView:from];
            if (one != text && fabs(box.origin.x - name.origin.x) < 2.5 && box.origin.y >= CGRectGetMaxY(name) - 2 && box.origin.y <= CGRectGetMaxY(name) + 6) { text = one; break; }
        }
    }
    return withoutMore(wordsIn(text));
}

#pragma mark - The two taps

// As the one of iOS, but it gives up sooner, so that a single tap on words waits as little as it can.
@interface FBPTwoTaps : UITapGestureRecognizer
@end
@implementation FBPTwoTaps {
    NSUInteger _downs, _turn;
}
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { _downs++; [super touchesBegan:touches withEvent:event]; }
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesEnded:touches withEvent:event];
    if (_downs != 1 || self.state != UIGestureRecognizerStatePossible) return;
    NSUInteger turn = _turn;
    __weak FBPTwoTaps *weak = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(kSecond * NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        FBPTwoTaps *me = weak;
        if (me && me->_turn == turn && me->_downs == 1 && me.state == UIGestureRecognizerStatePossible) me.state = UIGestureRecognizerStateFailed;
    });
}
- (void)reset { [super reset]; _downs = 0; _turn++; }
@end

static BOOL isTap(UIGestureRecognizer *g) {
    if ([g isKindOfClass:UITapGestureRecognizer.class]) return ((UITapGestureRecognizer *)g).numberOfTouchesRequired == 1;
    return ![g isKindOfClass:UILongPressGestureRecognizer.class] && ![g isKindOfClass:UIPanGestureRecognizer.class] && [NSStringFromClass(g.class) containsString:@"TapGesture"];
}

@interface FBPTapCopier : NSObject <UIGestureRecognizerDelegate>
@end
@implementation FBPTapCopier {
    NSString *_words;                            // under the last finger that came down
}
+ (instancetype)shared { static FBPTapCopier *one; static dispatch_once_t once; dispatch_once(&once,^{ one = [self new]; }); return one; }
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldReceiveTouch:(UITouch *)touch {
    if (!FBPEnabled(FBPKeyTapCopy) || FBPLocked()) return NO;
    UIView *window = g.view;
    _words = FBPWordsUnder(touch.view,[touch locationInView:window],window);
    return _words != nil;
}
// Lists still scroll and holding still opens Facebook's menu; only other taps stand back.
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other { return !isTap(other); }
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)other { return FBPEnabled(FBPKeyTapCopy) && isTap(other); }
- (void)tapped:(UITapGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateRecognized || !_words.length) return;
    UIPasteboard.generalPasteboard.string = _words;
    FBPHealthNote(FBPKeyTapCopy,YES,[NSString stringWithFormat:@"đã chép %lu chữ",(unsigned long)_words.length]);    // never the words
    _words = nil;
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
    [FBPToastManager.shared showMessage:FBPL(@"reader.copied") success:YES];
}
@end

void FBPTapCopyAttach(UIWindow *window) {
    FBPTwoTaps *two = [[FBPTwoTaps alloc] initWithTarget:FBPTapCopier.shared action:@selector(tapped:)];
    two.numberOfTapsRequired = 2; two.numberOfTouchesRequired = 1;
    two.cancelsTouchesInView = YES; two.delaysTouchesBegan = NO; two.delaysTouchesEnded = YES;
    two.delegate = FBPTapCopier.shared;
    [window addGestureRecognizer:two];
}
