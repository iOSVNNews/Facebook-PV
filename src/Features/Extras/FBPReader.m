// Two fingers held on a post, a comment or a photo: its words in a page of their own, large, to be
// copied, translated or kept on this phone together with the photos. Words in a photo are read by
// iOS itself, on the phone.
#import "FBPExtras.h"
#import "FBPHealth.h"
#import "FBPPrefs.h"
#import "FBPResources.h"
#import "FBPToast.h"
#import "FBPTrace.h"
#import "FBPWallpaper.h"
#import <Vision/Vision.h>
#import <objc/message.h>
#import <objc/runtime.h>

UIViewController *FBPTopPage(void) {
    UIViewController *page = [FBPToastWindow appKeyWindow].rootViewController;
    while (page.presentedViewController && !page.presentedViewController.isBeingDismissed) page = page.presentedViewController;
    return page;
}

#pragma mark - Kept on the phone

static NSURL *shelf(void) {
    NSURL *home = [NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *folder = [home URLByAppendingPathComponent:@"FBPVSaved" isDirectory:YES];
    [NSFileManager.defaultManager createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:nil];
    return folder;
}
static NSArray<NSURL *> *saved(void) {            // the newest first: the name is the time
    NSArray *all = [NSFileManager.defaultManager contentsOfDirectoryAtURL:shelf() includingPropertiesForKeys:nil options:NSDirectoryEnumerationSkipsHiddenFiles error:nil];
    return [all sortedArrayUsingComparator:^NSComparisonResult(NSURL *a, NSURL *b) { return [b.lastPathComponent compare:a.lastPathComponent]; }];
}
NSUInteger FBPSavedCount(void) { return saved().count; }
static NSDictionary *cardOf(NSURL *folder) {
    NSData *data = [NSData dataWithContentsOfURL:[folder URLByAppendingPathComponent:@"post.json"]];
    id card = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    return [card isKindOfClass:NSDictionary.class] ? card : @{};
}
static void save(NSString *text, NSArray<UIImage *> *photos, void (^done)(BOOL)) {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        NSFileManager *files = NSFileManager.defaultManager;
        NSURL *folder = [shelf() URLByAppendingPathComponent:[NSString stringWithFormat:@"%.0f",NSDate.date.timeIntervalSince1970 * 1000] isDirectory:YES];
        BOOL yes = [files createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:nil];
        int n = 0;
        for (UIImage *photo in photos) @autoreleasepool {
            NSData *data = UIImageJPEGRepresentation(photo,.9);
            if (data && [data writeToURL:[folder URLByAppendingPathComponent:[NSString stringWithFormat:@"%02d.jpg",n]] atomically:YES]) n++;
        }
        NSData *card = [NSJSONSerialization dataWithJSONObject:@{ @"text":text ?: @"", @"photos":@(n), @"date":@(NSDate.date.timeIntervalSince1970) } options:0 error:nil];
        yes = yes && [card writeToURL:[folder URLByAppendingPathComponent:@"post.json"] atomically:YES] && n == (int)photos.count;
        if (!yes) [files removeItemAtURL:folder error:nil];
        FBPHealthNote(@"extras.saved",yes,yes ? [NSString stringWithFormat:@"đã lưu, %d ảnh",n] : @"không ghi được tệp");
        dispatch_async(dispatch_get_main_queue(),^{ done(yes); });
    });
}

#pragma mark - What is under the fingers

static NSString *wordsIn(UIView *v) {
    static SEL rich; static dispatch_once_t once;
    dispatch_once(&once,^{ rich = NSSelectorFromString(@"attributedString"); });
    id said = nil;
    if ([v isKindOfClass:UILabel.class]) said = ((UILabel *)v).text;
    else if ([v isKindOfClass:UITextView.class]) said = ((UITextView *)v).text;
    else if ([NSStringFromClass(v.class) containsString:@"Text"] && [v respondsToSelector:rich]) said = ((id (*)(id,SEL))objc_msgSend)(v,rich);
    if ([said isKindOfClass:NSAttributedString.class]) said = [said string];
    if (![said isKindOfClass:NSString.class]) return nil;
    NSString *clean = [[said stringByReplacingOccurrencesOfString:@"\uFFFC" withString:@""] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return clean.length ? clean : nil;
}
static BOOL seen(UIView *v) { return !v.hidden && v.alpha > .02; }
static BOOL ofButton(UIView *v, UIView *root) {
    int level = 0;
    for (UIView *up = v; up && up != root && level < 5; up = up.superview, level++)
        if ([up isKindOfClass:UIControl.class] || [NSStringFromClass(up.class) containsString:@"TouchState"]) return up.bounds.size.height <= 52;
    return NO;
}
static void gather(UIView *v, UIView *root, NSMutableArray<UIView *> *texts, NSMutableArray<UIImageView *> *photos, int depth) {
    if (!seen(v) || depth > 60) return;
    if (wordsIn(v)) { [texts addObject:v]; return; }
    if ([v isKindOfClass:UIImageView.class] && ((UIImageView *)v).image && v.bounds.size.width >= 100 && v.bounds.size.height >= 100) [photos addObject:(UIImageView *)v];
    for (UIView *sub in v.subviews) gather(sub,root,texts,photos,depth + 1);
}
static CGRect place(UIView *v) { return [v convertRect:v.bounds toView:nil]; }

@interface FBPReaderPage : UIViewController
@property(nonatomic,copy) NSString *part, *whole;
@property(nonatomic,copy) NSArray<UIImage *> *photos;
@property(nonatomic,strong) UIImage *photo;      // the one under the fingers
@end
@implementation FBPReaderPage {
    UITextView *_text;
    UISegmentedControl *_which;
    NSArray<NSString *> *_kinds;
    NSString *_read;
}
- (UIButton *)button:(NSString *)title sign:(NSString *)sign does:(void (^)(void))does {
    UIButtonConfiguration *c = UIButtonConfiguration.filledButtonConfiguration;
    c.attributedTitle = [[NSAttributedString alloc] initWithString:title attributes:@{ NSFontAttributeName:FBPFont(17,UIFontWeightSemibold) }];
    c.image = [UIImage systemImageNamed:sign]; c.imagePlacement = NSDirectionalRectEdgeTop; c.imagePadding = 5;
    c.baseBackgroundColor = [UIColor colorWithWhite:1 alpha:.11]; c.baseForegroundColor = UIColor.whiteColor;
    c.background.cornerRadius = 18; c.cornerStyle = UIButtonConfigurationCornerStyleFixed;
    c.contentInsets = NSDirectionalEdgeInsetsMake(12,6,12,6);
    return [UIButton buttonWithConfiguration:c primaryAction:[UIAction actionWithHandler:^(__unused UIAction *x) { does(); }]];
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.view.backgroundColor = [UIColor colorWithRed:.07 green:.075 blue:.095 alpha:1];
    self.view.tintColor = FBPTintColor();
    NSMutableArray *kinds = [NSMutableArray array], *names = [NSMutableArray array];
    if (_part.length) { [kinds addObject:@"part"]; [names addObject:FBPL(@"reader.part")]; }
    if (_whole.length && ![_whole isEqual:_part]) { [kinds addObject:@"whole"]; [names addObject:FBPL(@"reader.whole")]; }
    if (_photo) { [kinds addObject:@"photo"]; [names addObject:FBPL(@"reader.photo")]; }
    _kinds = kinds;
    _which = [[UISegmentedControl alloc] initWithItems:names];
    [_which setTitleTextAttributes:@{ NSFontAttributeName:FBPFont(16,UIFontWeightSemibold) } forState:UIControlStateNormal];
    _which.selectedSegmentIndex = _photo && !_part.length ? (NSInteger)kinds.count - 1 : 0;
    [_which addTarget:self action:@selector(show) forControlEvents:UIControlEventValueChanged];
    _which.hidden = kinds.count < 2;
    _text = [UITextView new];
    _text.editable = NO; _text.backgroundColor = UIColor.clearColor; _text.textColor = UIColor.whiteColor;
    _text.font = FBPFont(21,UIFontWeightRegular); _text.textContainerInset = UIEdgeInsetsMake(8,4,20,4); _text.alwaysBounceVertical = YES;
    __weak FBPReaderPage *weak = self;
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[
        [self button:FBPL(@"reader.copy") sign:@"doc.on.doc" does:^{ [weak copyAll]; }],
        [self button:FBPL(@"reader.translate") sign:@"character.bubble" does:^{ [weak translate]; }],
        [self button:FBPL(@"reader.keep") sign:@"tray.and.arrow.down" does:^{ [weak keep]; }]]];
    row.distribution = UIStackViewDistributionFillEqually; row.spacing = 10;
    UIStackView *all = [[UIStackView alloc] initWithArrangedSubviews:@[_which,_text,row]];
    all.axis = UILayoutConstraintAxisVertical; all.spacing = 14; all.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:all];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[[all.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:18],[all.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-18],
        [all.topAnchor constraintEqualToAnchor:safe.topAnchor constant:26],[all.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-12]]];
    [self show];
}
- (void)show {
    NSString *kind = _kinds.count ? _kinds[(NSUInteger)MAX(0,_which.selectedSegmentIndex)] : @"whole";
    if (![kind isEqual:@"photo"]) { _text.text = [kind isEqual:@"part"] ? _part : _whole; return; }
    if (_read) { _text.text = _read; return; }
    _text.text = FBPL(@"reader.reading");
    CGImageRef image = CGImageRetain(_photo.CGImage);
    CGImagePropertyOrientation turned = _photo.imageOrientation == UIImageOrientationRight ? kCGImagePropertyOrientationRight : _photo.imageOrientation == UIImageOrientationLeft ? kCGImagePropertyOrientationLeft : _photo.imageOrientation == UIImageOrientationDown ? kCGImagePropertyOrientationDown : kCGImagePropertyOrientationUp;
    __weak FBPReaderPage *weak = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        NSMutableArray *lines = [NSMutableArray array];
        if (image) {
            VNRecognizeTextRequest *ask = [VNRecognizeTextRequest new];
            ask.recognitionLevel = VNRequestTextRecognitionLevelAccurate; ask.usesLanguageCorrection = YES;
            NSArray<NSString *> *known = nil;
            if (@available(iOS 15.0, *)) known = [ask supportedRecognitionLanguagesAndReturnError:nil];
            NSMutableArray *wanted = [NSMutableArray array];
            for (NSString *start in @[@"vi",@"en"]) for (NSString *one in known) if ([one hasPrefix:start]) { [wanted addObject:one]; break; }
            if (wanted.count) ask.recognitionLanguages = wanted;
            [[[VNImageRequestHandler alloc] initWithCGImage:image orientation:turned options:@{}] performRequests:@[ask] error:nil];
            for (VNRecognizedTextObservation *one in ask.results) { NSString *line = [one topCandidates:1].firstObject.string; if (line.length) [lines addObject:line]; }
            CGImageRelease(image);
        }
        dispatch_async(dispatch_get_main_queue(),^{
            FBPReaderPage *page = weak;
            if (!page) return;
            FBPHealthNote(@"extras.ocr",YES,[NSString stringWithFormat:@"đọc được %lu dòng",(unsigned long)lines.count]);
            page->_read = lines.count ? [lines componentsJoinedByString:@"\n"] : FBPL(@"reader.nowords");
            [page show];
        });
    });
}
- (void)copyAll {
    NSString *text = _text.selectedRange.length ? [_text.text substringWithRange:_text.selectedRange] : _text.text;
    if (!text.length) return;
    UIPasteboard.generalPasteboard.string = text;
    [FBPToastManager.shared showMessage:FBPL(@"reader.copied") success:YES];
}
// iOS's own sheet, the one behind "Translate" in the menu over chosen words.
- (void)translate {
    if (!_text.text.length) return;
    [_text becomeFirstResponder];
    if (!_text.selectedRange.length) _text.selectedRange = NSMakeRange(0,_text.text.length);
    for (NSString *name in @[@"_translate:",@"translate:"]) {
        SEL way = NSSelectorFromString(name);
        if (![_text respondsToSelector:way] || ![_text canPerformAction:way withSender:nil]) continue;
        FBPHealthNote(@"extras.translate",YES,[@"bằng " stringByAppendingString:name]);
        ((void (*)(id,SEL,id))objc_msgSend)(_text,way,nil);
        return;
    }
    FBPHealthNote(@"extras.translate",NO,@"iOS này không có lệnh dịch sẵn");
    [FBPToastManager.shared showMessage:FBPL(@"reader.choose") success:YES];
}
- (void)keep {
    NSString *text = _whole.length ? _whole : _part;
    if (_read && ![_read isEqual:FBPL(@"reader.nowords")] && !text.length) text = _read;
    __weak FBPReaderPage *weak = self;
    save(text,_photos ?: @[],^(BOOL yes) {
        [FBPToastManager.shared showMessage:FBPL(yes ? @"reader.kept" : @"reader.notkept") success:yes];
        if (yes) [weak dismissViewControllerAnimated:YES completion:nil];
    });
}
@end

#pragma mark - The two fingers

@interface FBPTwoFingers : NSObject <UIGestureRecognizerDelegate>
@end
@implementation FBPTwoFingers
+ (instancetype)shared { static FBPTwoFingers *one; static dispatch_once_t once; dispatch_once(&once,^{ one = [self new]; }); return one; }
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)a shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)b { return YES; }
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)g { return FBPEnabled(FBPKeyReader) && !FBPLocked(); }
- (void)held:(UILongPressGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateBegan) return;
    UIWindow *window = (UIWindow *)g.view;
    CGPoint at = [g locationInView:window];
    // The post or the row of comments: the cell the fingers are in, or the whole page of a photo.
    UIView *hit = [window hitTest:at withEvent:nil], *cell = nil;
    for (UIView *up = hit; up && !cell; up = up.superview) if ([up isKindOfClass:UICollectionViewCell.class] || [up isKindOfClass:UITableViewCell.class]) cell = up;
    // A row of tiles is a list in a cell of a list: the outer one is the post.
    for (UIView *up = cell.superview; up; up = up.superview) if ([up isKindOfClass:UICollectionViewCell.class] && up.bounds.size.width >= .9 * window.bounds.size.width) cell = up;
    UIView *root = cell ?: hit;
    if (!cell) while (root.superview && ![root.superview isKindOfClass:UIWindow.class] && root.bounds.size.height < .6 * window.bounds.size.height) root = root.superview;
    if (!root) return;
    NSMutableArray<UIView *> *texts = [NSMutableArray array];
    NSMutableArray<UIImageView *> *photos = [NSMutableArray array];
    gather(root,root,texts,photos,0);
    [texts sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        CGRect p = place(a), q = place(b);
        if (fabs(p.origin.y - q.origin.y) > 6) return p.origin.y < q.origin.y ? NSOrderedAscending : NSOrderedDescending;
        return p.origin.x < q.origin.x ? NSOrderedAscending : NSOrderedDescending;
    }];
    NSString *part = nil; CGFloat least = CGFLOAT_MAX;
    NSMutableArray *whole = [NSMutableArray array];
    for (UIView *v in texts) {
        NSString *said = wordsIn(v);
        CGRect box = place(v);
        if (CGRectContainsPoint(CGRectInset(box,-8,-8),at) && box.size.width * box.size.height < least && !ofButton(v,root)) { part = said; least = box.size.width * box.size.height; }
        if (ofButton(v,root) && said.length < 40) continue;                    // "Thích", "Bình luận", a count
        if (![whole.lastObject isEqual:said]) [whole addObject:said];
    }
    UIImage *under = nil; least = CGFLOAT_MAX;
    NSMutableArray *images = [NSMutableArray array];
    for (UIImageView *v in photos) {
        CGRect box = place(v);
        if (![images containsObject:v.image] && images.count < 12) [images addObject:v.image];
        if (CGRectContainsPoint(box,at) && box.size.width * box.size.height < least) { under = v.image; least = box.size.width * box.size.height; }
    }
    if (!part && !whole.count && !under) { FBPHealthNote(FBPKeyReader,NO,[NSString stringWithFormat:@"không thấy chữ hay ảnh ở %@",NSStringFromClass(root.class)]); [FBPToastManager.shared showMessage:FBPL(@"reader.nothing") success:NO]; return; }
    FBPHealthNote(FBPKeyReader,YES,[NSString stringWithFormat:@"%lu đoạn chữ, %lu ảnh, %@",(unsigned long)whole.count,(unsigned long)images.count,NSStringFromClass(root.class)]);
    // What lay under the fingers must not take the touch as a tap when they are lifted.
    for (UIGestureRecognizer *other in hit.gestureRecognizers) if (other.enabled) { other.enabled = NO; other.enabled = YES; }
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium] impactOccurred];
    FBPReaderPage *page = [FBPReaderPage new];
    page.part = part; page.whole = [whole componentsJoinedByString:@"\n\n"]; page.photos = images; page.photo = under;
    page.modalPresentationStyle = UIModalPresentationPageSheet;
    if (@available(iOS 15.0, *)) {
        page.sheetPresentationController.detents = @[UISheetPresentationControllerDetent.mediumDetent,UISheetPresentationControllerDetent.largeDetent];
        page.sheetPresentationController.prefersGrabberVisible = YES;
    }
    [FBPTopPage() presentViewController:page animated:YES completion:nil];
}
@end
static void attach(UIWindow *window) {
    static char doneKey;
    if (![window isKindOfClass:UIWindow.class] || window.windowLevel > UIWindowLevelNormal + 1 || objc_getAssociatedObject(window,&doneKey)) return;
    objc_setAssociatedObject(window,&doneKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UILongPressGestureRecognizer *hold = [[UILongPressGestureRecognizer alloc] initWithTarget:FBPTwoFingers.shared action:@selector(held:)];
    hold.numberOfTouchesRequired = 2; hold.minimumPressDuration = .4; hold.allowableMovement = 24;
    hold.cancelsTouchesInView = YES; hold.delaysTouchesBegan = NO; hold.delegate = FBPTwoFingers.shared;
    [window addGestureRecognizer:hold];
    FBPTapCopyAttach(window);
    FBPHealthNote(FBPKeyReader,YES,[@"đã gắn cử chỉ, chờ hai ngón, " stringByAppendingString:NSStringFromClass(window.class)]);
}
void FBPReaderTry(void) {
    FBPReaderPage *page = [FBPReaderPage new];
    page.part = FBPL(@"reader.sample");
    page.modalPresentationStyle = UIModalPresentationPageSheet;
    [FBPTopPage() presentViewController:page animated:YES completion:nil];
}
void FBPReaderStart(void) {
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserverForName:UIWindowDidBecomeKeyNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) { attach(note.object); }];
    [center addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) if ([scene isKindOfClass:UIWindowScene.class]) for (UIWindow *window in ((UIWindowScene *)scene).windows) attach(window);
        // Nothing on the screen tells of two fingers: said once.
        static NSString *const told = @"FBPVToldFingers";
        if (!FBPEnabled(FBPKeyReader) || [NSUserDefaults.standardUserDefaults boolForKey:told]) return;
        static BOOL waiting;
        if (waiting) return;
        waiting = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(14 * NSEC_PER_SEC)),dispatch_get_main_queue(),^{
            waiting = NO;
            if (FBPLocked() || FBPViewerActive() || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
            [NSUserDefaults.standardUserDefaults setBool:YES forKey:told];
            [FBPToastManager.shared showMessage:FBPL(@"reader.hint") success:YES];
        });
    }];
}

#pragma mark - The shelf

@interface FBPSavedPage : UIViewController
@property(nonatomic,strong) NSURL *folder;
@end
@implementation FBPSavedPage {
    NSDictionary *_card;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    _card = cardOf(_folder);
    self.title = FBPL(@"row.saved.title");
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.view.backgroundColor = FBPPanelColor(); self.view.tintColor = FBPTintColor();
    UIScrollView *scroll = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    scroll.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:scroll];
    UITextView *text = [UITextView new];
    text.editable = NO; text.scrollEnabled = NO; text.backgroundColor = UIColor.clearColor; text.textColor = UIColor.whiteColor; text.font = FBPFont(20,UIFontWeightRegular);
    text.text = _card[@"text"]; text.textContainerInset = UIEdgeInsetsZero;
    UIStackView *all = [[UIStackView alloc] initWithArrangedSubviews:@[text]];
    all.axis = UILayoutConstraintAxisVertical; all.spacing = 14; all.translatesAutoresizingMaskIntoConstraints = NO;
    CGFloat wide = MIN(self.view.bounds.size.width,700) - 36;
    for (NSInteger i = 0; i < [_card[@"photos"] integerValue]; i++) {
        UIImage *photo = [UIImage imageWithContentsOfFile:[_folder URLByAppendingPathComponent:[NSString stringWithFormat:@"%02ld.jpg",(long)i]].path];
        if (!photo || photo.size.width < 1) continue;
        UIImageView *view = [[UIImageView alloc] initWithImage:photo];
        view.contentMode = UIViewContentModeScaleAspectFit; view.layer.cornerRadius = 14; view.clipsToBounds = YES;
        [view.heightAnchor constraintEqualToConstant:wide * photo.size.height / photo.size.width].active = YES;
        [all addArrangedSubview:view];
    }
    [scroll addSubview:all];
    [NSLayoutConstraint activateConstraints:@[[all.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:18],[all.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-30],
        [all.centerXAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.centerXAnchor],[all.widthAnchor constraintEqualToConstant:wide]]];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAction target:self action:@selector(share:)];
}
- (void)share:(UIBarButtonItem *)from {
    NSMutableArray *things = [NSMutableArray array];
    if ([_card[@"text"] length]) [things addObject:_card[@"text"]];
    for (NSInteger i = 0; i < [_card[@"photos"] integerValue]; i++) [things addObject:[_folder URLByAppendingPathComponent:[NSString stringWithFormat:@"%02ld.jpg",(long)i]]];
    if (!things.count) return;
    UIActivityViewController *sheet = [[UIActivityViewController alloc] initWithActivityItems:things applicationActivities:nil];
    sheet.popoverPresentationController.barButtonItem = from;
    [self presentViewController:sheet animated:YES completion:nil];
}
@end

@implementation FBPSavedController {
    NSMutableArray<NSURL *> *_list;
    NSMutableDictionary<NSURL *,NSDictionary *> *_cards;
}
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad];
    _list = [saved() mutableCopy]; _cards = [NSMutableDictionary dictionary];
    self.title = FBPL(@"row.saved.title");
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.view.tintColor = FBPTintColor();
    self.tableView.backgroundColor = FBPPanelColor();
    self.tableView.rowHeight = 88;
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; FBPStyleSettingsTable(self.tableView); }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return (NSInteger)_list.count; }
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section { return FBPL(_list.count ? @"saved.note" : @"saved.empty"); }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:@"post"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"post"];
    NSURL *folder = _list[path.row];
    NSDictionary *card = _cards[folder] ?: (_cards[folder] = cardOf(folder));
    static NSDateFormatter *form;
    if (!form) { form = [NSDateFormatter new]; form.dateFormat = @"HH:mm d/M/yyyy"; }
    cell.backgroundColor = FBPCardColor();
    cell.textLabel.font = FBPFont(18,UIFontWeightSemibold); cell.textLabel.textColor = UIColor.labelColor; cell.textLabel.numberOfLines = 2;
    cell.detailTextLabel.font = FBPFont(15,UIFontWeightRegular); cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    NSString *text = [card[@"text"] stringByReplacingOccurrencesOfString:@"\n\n" withString:@" · "];
    cell.textLabel.text = text.length ? text : FBPL(@"saved.photos");
    cell.detailTextLabel.text = [NSString stringWithFormat:FBPL(@"saved.when"),[form stringFromDate:[NSDate dateWithTimeIntervalSince1970:[card[@"date"] doubleValue]]],(long)[card[@"photos"] integerValue]];
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return cell;
}
- (void)tableView:(UITableView *)table willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)path { FBPStyleSettingsRow(cell); }
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    FBPSavedPage *page = [FBPSavedPage new];
    page.folder = _list[path.row];
    [self.navigationController pushViewController:page animated:YES];
}
- (BOOL)tableView:(UITableView *)table canEditRowAtIndexPath:(NSIndexPath *)path { return YES; }
- (void)tableView:(UITableView *)table commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)path {
    if (style != UITableViewCellEditingStyleDelete) return;
    [NSFileManager.defaultManager removeItemAtURL:_list[path.row] error:nil];
    [_list removeObjectAtIndex:path.row];
    [table reloadData];
}
@end
