// One's own profile, dressed up for one's own eyes: a seal after the name, the name in colour, and
// another number of followers. It is drawn over Facebook's text on this phone. Nothing is sent, and
// nobody else sees any of it.
//
// Verified in Facebook 591: FBProfileViewController has _isViewingSelf (B); FoATextKitView answers
// -attributedString and is given new words by -setFoAContext:.

#import "FBPV.h"
#import "FBPPrefs.h"
#import "FBPTrace.h"
#import "FBPInk.h"
#import "FBPTitle.h"

#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>

static char coveredKey;                          // on a text of Facebook's: the view of ours that stands over it
static NSHashTable<UIView *> *covered;

static NSAttributedString *wordsOf(UIView *v) {
    if (![v respondsToSelector:@selector(attributedString)]) return nil;
    id text = ((id (*)(id,SEL))objc_msgSend)(v,@selector(attributedString));
    return [text isKindOfClass:NSAttributedString.class] && [text length] ? text : nil;
}
static UIFont *fontOf(NSAttributedString *text) {
    UIFont *font = [text attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL];
    return [font isKindOfClass:UIFont.class] ? font : nil;
}
static void uncover(UIView *v) {
    UIView *ours = objc_getAssociatedObject(v,&coveredKey);
    if (!ours) return;
    [ours removeFromSuperview];
    objc_setAssociatedObject(v,&coveredKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    v.alpha = 1;
    [covered removeObject:v];
}
static void cover(UIView *v, UIView *ours, BOOL hide) {
    if (!covered) covered = [NSHashTable weakObjectsHashTable];
    objc_setAssociatedObject(v,&coveredKey,ours,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [covered addObject:v];
    if (hide) v.alpha = .011;                    // out of sight, and still there to be tapped
}

static void texts(UIView *v, int depth, int *left, NSMutableArray<UIView *> *out) {
    if (--*left < 0 || depth > 40 || v.hidden) return;
    if (wordsOf(v)) { [out addObject:v]; return; }
    for (UIView *sub in v.subviews) texts(sub,depth + 1,left,out);
}
static UIColor *shaded(NSArray<UIColor *> *colours, CGSize size) {
    if (colours.count < 2) return colours.firstObject;
    CAGradientLayer *paint = [CAGradientLayer layer];
    paint.frame = CGRectMake(0,0,size.width,size.height);
    paint.startPoint = CGPointMake(0,.5); paint.endPoint = CGPointMake(1,.5);
    NSMutableArray *all = [NSMutableArray array];
    for (UIColor *one in colours) [all addObject:(id)one.CGColor];
    paint.colors = all;
    UIImage *image = [[[UIGraphicsImageRenderer alloc] initWithSize:size] imageWithActions:^(UIGraphicsImageRendererContext *context) { [paint renderInContext:context.CGContext]; }];
    return [UIColor colorWithPatternImage:image];
}
static char wishKey, lastNameKey;
static __weak UIViewController *shown;           // the own profile that is on screen
static UIImage *sealPicture(CGFloat side) {
    UIColor *ink = FBPInkAccent() ?: UIColor.systemBlueColor;
    UIImageSymbolConfiguration *size = [UIImageSymbolConfiguration configurationWithPointSize:side];
    UIImage *symbol = [[UIImage systemImageNamed:@"checkmark.seal.fill" withConfiguration:size] imageWithTintColor:ink renderingMode:UIImageRenderingModeAlwaysOriginal];
    return [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(side,side)] imageWithActions:^(__unused UIGraphicsImageRendererContext *context) {
        CGFloat k = MIN(side / MAX(1,symbol.size.width),side / MAX(1,symbol.size.height));
        CGSize s = CGSizeMake(symbol.size.width * k,symbol.size.height * k);
        [symbol drawInRect:CGRectMake((side - s.width) / 2,(side - s.height) / 2,s.width,s.height)];
    }];
}
// Facebook writes the name again many times a minute. What stands over it is kept and moved along;
// it used to be taken off and put back half a second later, which was seen as flicker.
static void dressName(UIView *name) {
    BOOL seal = FBPEnabled(FBPKeyOwnSeal), colour = FBPEnabled(FBPKeyOwnColour);
    if (!seal && !colour) return;
    NSAttributedString *text = wordsOf(name);
    CGSize size = name.bounds.size;
    UIFont *font = fontOf(text) ?: [UIFont boldSystemFontOfSize:22];
    NSString *wish = [NSString stringWithFormat:@"%@|%.1f|%.1fx%.1f|%ld",text.string,font.pointSize,size.width,size.height,(long)name.traitCollection.userInterfaceStyle];
    UIView *old = objc_getAssociatedObject(name,&coveredKey);
    if (old && [objc_getAssociatedObject(old,&wishKey) isEqual:wish]) {
        if (old.superview != name.superview) [name.superview addSubview:old];
        if (!CGRectEqualToRect(old.frame,name.frame)) old.frame = name.frame;
        if (colour && name.alpha > .02) name.alpha = .011;
        return;
    }
    UIView *ours = [[UIView alloc] initWithFrame:name.frame];
    ours.userInteractionEnabled = NO;
    ours.accessibilityElementsHidden = YES;
    ours.tag = 6;
    objc_setAssociatedObject(ours,&wishKey,wish,OBJC_ASSOCIATION_COPY_NONATOMIC);
    CGFloat wide = MIN(size.width,ceil([text boundingRectWithSize:CGSizeMake(CGFLOAT_MAX,size.height) options:NSStringDrawingUsesLineFragmentOrigin context:nil].size.width));
    if (colour) {
        NSMutableAttributedString *dyed = [text mutableCopy];
        [dyed addAttribute:NSForegroundColorAttributeName value:shaded(FBPTitleColours(name.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark),CGSizeMake(MAX(1,wide),MAX(1,size.height))) range:NSMakeRange(0,dyed.length)];
        UILabel *label = [[UILabel alloc] initWithFrame:ours.bounds];
        label.numberOfLines = 0;
        label.attributedText = dyed;
        [ours addSubview:label];
    }
    if (seal && size.height < 1.9 * font.lineHeight) {          // over two lines there is no place after it
        CGFloat side = MIN(24,round(font.pointSize * .95));
        CGFloat start = wide < size.width - 2 ? (size.width - wide) / 2 + wide : size.width;       // centred in a wider box, or a box of its own size
        // A bare layer: an image view of this size is taken for a button's sign by the glass and dyed.
        CALayer *mark = [CALayer layer];
        mark.contents = (id)sealPicture(side).CGImage;
        mark.contentsScale = UIScreen.mainScreen.scale;
        mark.frame = CGRectMake(start + 4,(size.height - side) / 2,side,side);
        [ours.layer addSublayer:mark];
    }
    [name.superview addSubview:ours];
    [old removeFromSuperview];
    cover(name,ours,colour);
    FBPTraceFire("profile.own.nameDressed");
}
// "22 người theo dõi · 227 đang theo dõi" is a row of texts next to each other. A longer number
// pushes the rest, so the whole row is written anew.
static void dressCounts(NSArray<UIView *> *all) {
    NSString *wish = [FBPPrefs.shared stringForKey:FBPKeyOwnFollowers];
    if (!wish.length) return;
    UIView *mark = nil;
    for (UIView *v in all) {
        NSString *said = wordsOf(v).string.lowercaseString.precomposedStringWithCanonicalMapping;
        if (said.length < 60 && ([said containsString:@"người theo dõi"] || [said containsString:@"follower"])) { mark = v; break; }
    }
    if (!mark || objc_getAssociatedObject(mark,&coveredKey)) return;
    CGRect at = [mark convertRect:mark.bounds toView:nil];
    NSMutableArray<UIView *> *row = [NSMutableArray array];
    for (UIView *v in all) {
        CGRect box = [v convertRect:v.bounds toView:nil];
        if (fabs(CGRectGetMidY(box) - CGRectGetMidY(at)) < 5 && box.size.height < 1.6 * at.size.height) [row addObject:v];
    }
    [row sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) { return [@([a convertPoint:CGPointZero toView:nil].x) compare:@([b convertPoint:CGPointZero toView:nil].x)]; }];
    NSUInteger here = [row indexOfObjectIdenticalTo:mark];
    if (here == NSNotFound) return;
    NSMutableAttributedString *line = [NSMutableAttributedString new];
    BOOL done = NO;
    CGRect box = CGRectNull;
    CGFloat edge = 0;
    for (NSUInteger i = 0; i < row.count; i++) {
        CGRect one = [row[i] convertRect:row[i].bounds toView:nil];
        NSMutableAttributedString *part = [wordsOf(row[i]) mutableCopy];
        // The number stands in the text itself, or in the one before it.
        if (!done && (i == here || i + 1 == here)) {
            NSRange digits = [part.string rangeOfString:@"[0-9][0-9.,]*( ?(k|m|b|n|tr|triệu|nghìn|tỷ))?(?![\\p{L}])" options:NSRegularExpressionSearch | NSCaseInsensitiveSearch];
            if (digits.location != NSNotFound) { [part replaceCharactersInRange:digits withString:wish]; done = YES; }
        }
        if (i && one.origin.x - edge > 2) [line appendAttributedString:[[NSAttributedString alloc] initWithString:@" " attributes:[part attributesAtIndex:0 effectiveRange:NULL]]];
        [line appendAttributedString:part];
        box = CGRectUnion(box,one);
        edge = CGRectGetMaxX(one);
    }
    if (!done) return;
    NSMutableParagraphStyle *middle = [NSMutableParagraphStyle new];
    middle.lineBreakMode = NSLineBreakByTruncatingTail;
    [line addAttribute:NSParagraphStyleAttributeName value:middle range:NSMakeRange(0,line.length)];
    UILabel *label = [UILabel new];
    label.userInteractionEnabled = NO;
    label.accessibilityElementsHidden = YES;
    label.attributedText = line;
    label.adjustsFontSizeToFitWidth = YES;
    label.minimumScaleFactor = .7;
    CGFloat screen = mark.window.bounds.size.width, wide = MIN(screen - 24,ceil([label sizeThatFits:CGSizeMake(CGFLOAT_MAX,box.size.height)].width));
    BOOL centred = fabs(CGRectGetMidX(box) - screen / 2) < 12;
    CGFloat x = centred ? (screen - wide) / 2 : MIN(box.origin.x,screen - 12 - wide);
    // In the view that holds them all, so that it moves with them.
    UIView *host = mark.superview;
    while (host.superview && host.bounds.size.width < .95 * screen) host = host.superview;
    label.frame = [host convertRect:CGRectMake(x,box.origin.y,wide,box.size.height) fromView:nil];
    [host addSubview:label];
    for (UIView *v in row) cover(v,label,YES);
    FBPTraceFire("profile.own.countDressed");
}
static BOOL wanted(void) { return FBPEnabled(FBPKeyOwnSeal) || FBPEnabled(FBPKeyOwnColour) || [FBPPrefs.shared stringForKey:FBPKeyOwnFollowers].length; }

static void dress(UIViewController *vc) {
    UIView *root = vc.viewIfLoaded;
    int left = 1600;
    NSMutableArray<UIView *> *all = [NSMutableArray array];
    texts(root,0,&left,all);
    UIView *name = nil;
    // Once the name is known it is looked for by its words: scrolled away, the next heading is the largest writing left.
    NSString *known = objc_getAssociatedObject(vc,&lastNameKey);
    CGFloat largest = 19;
    CGRect screen = root.window.bounds;
    for (UIView *v in all) {
        // The name is the largest writing on the page, in the upper part of what scrolls.
        CGRect box = [v convertRect:v.bounds toView:nil];
        CGFloat size = fontOf(wordsOf(v)).pointSize ?: (box.size.height < 40 ? .78 * box.size.height : 0);
        if (known && ![wordsOf(v).string isEqualToString:known]) continue;
        if (size > largest && wordsOf(v).length < 80 && box.size.height < 80 && CGRectIntersectsRect(box,screen)) { largest = size; name = v; }
    }
    if (name && !known) objc_setAssociatedObject(vc,&lastNameKey,wordsOf(name).string,OBJC_ASSOCIATION_COPY_NONATOMIC);
    NSString *said = known ?: wordsOf(name).string;
    [UIView performWithoutAnimation:^{
        // What moved, or left, gives its place back.
        for (UIView *v in covered.allObjects) {
            UIView *ours = objc_getAssociatedObject(v,&coveredKey);
            if (ours.tag == 6) {                  // over the name: it follows, and goes only with the name itself
                if (!v.window || v.hidden || (v != name && ![wordsOf(v).string isEqualToString:said ?: @""])) uncover(v);
                continue;
            }
            if (!v.window || !ours.superview || (ours.superview == v.superview && ours.tag != 5 && [ours isMemberOfClass:UIView.class] && !CGRectEqualToRect(ours.frame,v.frame))) uncover(v);
        }
        if (name) dressName(name);
        dressCounts(all);
    }];
}

%group FBPProfileLook

%hook FoATextKitView
- (void)setFoAContext:(id)context {
    UIView *ours = objc_getAssociatedObject(self,&coveredKey);
    if (!ours) { %orig; return; }
    NSString *before = [wordsOf((UIView *)self).string copy];
    %orig;
    // The same words again, as most of the time: what stands over them stays.
    if ([wordsOf((UIView *)self).string isEqualToString:before ?: @""]) return;
    // Handed other words: whatever stood over the old ones goes at once, and is drawn anew without waiting.
    for (UIView *v in covered.allObjects) if (objc_getAssociatedObject(v,&coveredKey) == ours) uncover(v);
    static BOOL soon;
    if (soon) return;
    soon = YES;
    dispatch_async(dispatch_get_main_queue(),^{ soon = NO; UIViewController *vc = shown; if (vc.viewIfLoaded.window && wanted()) dress(vc); });
}
%end

%hook FBProfileViewController
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    Ivar own = class_getInstanceVariable(object_getClass(self),"_isViewingSelf");
    if (!own || !*((BOOL *)((char *)(__bridge void *)self + ivar_getOffset(own)))) return;
    static char tickKey;
    shown = (UIViewController *)self;
    objc_setAssociatedObject(self,&lastNameKey,nil,OBJC_ASSOCIATION_COPY_NONATOMIC);
    [(NSTimer *)objc_getAssociatedObject(self,&tickKey) invalidate];
    __weak UIViewController *weak = (UIViewController *)self;
    NSTimer *tick = [NSTimer scheduledTimerWithTimeInterval:.5 repeats:YES block:^(NSTimer *timer) {
        UIViewController *vc = weak;
        if (!vc.viewIfLoaded.window) { [timer invalidate]; for (UIView *v in covered.allObjects) uncover(v); return; }
        if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
        if (wanted()) dress(vc); else for (UIView *v in covered.allObjects) uncover(v);
    }];
    objc_setAssociatedObject(self,&tickKey,tick,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (wanted()) dress((UIViewController *)self);
}
%end

%end

void FBPInitProfileLook(void) {
    Class text = objc_getClass("FoATextKitView"), page = objc_getClass("FBProfileViewController");
    if (!text || !page || ![text instancesRespondToSelector:@selector(setFoAContext:)]) return;
    FBP_ONCE(gProfileLook) {
        %init(FBPProfileLook);
        [NSNotificationCenter.defaultCenter addObserverForName:FBPSettingsDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
            for (UIView *v in covered.allObjects) uncover(v);        // drawn again with the new wish
        }];
    }
}
