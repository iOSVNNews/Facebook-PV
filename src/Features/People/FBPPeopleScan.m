// Verified in FBRarelyUsedFramework 591 (selector, type encoding):
//   FBProfileFriendListViewController  -initWithSession:targetID:helper:profileEngagementEventsLogger:  @48@0:8@16@24@32@40
//       the logger may not be nil: -viewDidLoad puts it into a dictionary of three
//   FBProfileEngagementEventsLogger (FBSharedFramework)  -initWithProfileSessionID:session:  @32@0:8@16@24
//   FBProfileFriendListSelfAllHelper   -initWithHasConnectionList:
//   FBProfileConnectionListFollowersHelper, ...FollowingHelper  -initWithIsViewingSelfProfile:
//   all three                          -friendCountFromQuery:  q24@0:8@16
//   FBProfileFriendListCellComponent   +newWithInitialPerson:context:  @32@0:8@16@24
//   FBProfileConnectionListCellComponent  +newWithUserActor:context:helper:actions:primaryButtonTapAction:overflowButtonTapAction:
//       the last two are C++ values that own objects, handed over by address (read off its first instructions)

#import "FBPPeopleScan.h"
#import "FBPField.h"
#import "FBPResources.h"
#import "FBPTrace.h"
#import "FBPWallpaper.h"
#import <dlfcn.h>
#import <objc/message.h>
#import <objc/runtime.h>

#pragma mark - What the lists build

// Rows are put together on Facebook's own threads.
static NSMutableDictionary<NSString *,FBPPerson *> *found;       // nil: nobody is looking
static NSMutableArray<NSString *> *order;
static NSInteger total = -1;
static NSObject *gate(void) { static NSObject *o; static dispatch_once_t once; dispatch_once(&once,^{ o = [NSObject new]; }); return o; }

static void took(id person, BOOL friends) {
    @synchronized (gate()) { if (!found) return; }
    id who = FBPField(person,@"graphQLID") ?: FBPField(person,@"id"), name = FBPField(person,@"name");
    if (![who isKindOfClass:NSString.class] || ![who length]) return;
    id tie = friends ? FBPField(person,@"friendshipStatus") : nil;
    if ([tie isKindOfClass:NSString.class] && [tie length] && ![tie isEqual:@"ARE_FRIENDS"]) return;
    @synchronized (gate()) {
        if (!found || found[who]) return;
        found[who] = @{@"id":who,@"name":[name isKindOfClass:NSString.class] ? name : @""};
        [order addObject:who];
    }
}
static BOOL swap(Class cls, SEL sel, id (^make)(IMP before)) {
    Method method = class_getInstanceMethod(cls,sel);
    if (!method) return NO;
    IMP before = method_getImplementation(method);
    class_replaceMethod(cls,sel,imp_implementationWithBlock(make(before)),method_getTypeEncoding(method));
    return YES;
}
// Everything is passed on as it came, untouched and uncounted: these return an owned object.
static BOOL listen(void) {
    static BOOL ready;
    if (ready) return YES;
    Class friendRow = NSClassFromString(@"FBProfileFriendListCellComponent"), row = NSClassFromString(@"FBProfileConnectionListCellComponent");
    SEL friendSel = NSSelectorFromString(@"newWithInitialPerson:context:");
    SEL rowSel = NSSelectorFromString(@"newWithUserActor:context:helper:actions:primaryButtonTapAction:overflowButtonTapAction:");
    if (!class_getClassMethod(friendRow,friendSel) || !class_getClassMethod(row,rowSel)) return NO;
    ready = swap(object_getClass(friendRow),friendSel,^id(IMP before) {
        return ^void *(void *cls, void *person, void *context) {
            took((__bridge id)person,YES);
            return ((void *(*)(void *,SEL,void *,void *))before)(cls,friendSel,person,context);
        };
    }) && swap(object_getClass(row),rowSel,^id(IMP before) {
        return ^void *(void *cls, void *person, void *context, void *helper, void *actions, void *first, void *second) {
            took((__bridge id)person,NO);
            return ((void *(*)(void *,SEL,void *,void *,void *,void *,void *,void *))before)(cls,rowSel,person,context,helper,actions,first,second);
        };
    });
    SEL count = NSSelectorFromString(@"friendCountFromQuery:");
    for (NSString *name in @[@"FBProfileFriendListSelfAllHelper",@"FBProfileConnectionListFollowersHelper",@"FBProfileConnectionListFollowingHelper"])
        swap(NSClassFromString(name),count,^id(IMP before) {
            return ^NSInteger(void *helper, void *query) {
                NSInteger n = ((NSInteger (*)(void *,SEL,void *))before)(helper,count,query);
                @synchronized (gate()) { if (found && n >= 0 && n < 10000000) total = n; }
                return n;
            };
        });
    return ready;
}
// The lists are in a part of the app that is loaded when first used.
static BOOL load(void) {
    if (NSClassFromString(@"FBProfileFriendListViewController")) return YES;
    NSString *path = [NSBundle.mainBundle.privateFrameworksPath stringByAppendingPathComponent:@"FBRarelyUsedFramework.framework/FBRarelyUsedFramework"];
    if (!dlopen(path.fileSystemRepresentation,RTLD_NOW)) FBPTraceLine(@"people: the lists could not be loaded, %s",dlerror() ?: "?");
    return NSClassFromString(@"FBProfileFriendListViewController") != nil;
}

#pragma mark - Going down them

@implementation FBPPeopleScanController {
    FBPPeopleStore *_store;
    NSString *_account;
    id _session;
    void (^_done)(NSString *, BOOL);
    NSArray<NSString *> *_kinds;
    NSUInteger _at, _whole;
    BOOL _odd, _over, _small;
    CFTimeInterval _told;
    UIViewController *_page;
    UILabel *_title, *_count;
    UIProgressView *_bar;
    NSTimer *_timer;
    CFTimeInterval _opened, _grew;
    NSUInteger _had;
    CGFloat _tall;
}
- (instancetype)initWithStore:(FBPPeopleStore *)store account:(NSString *)account session:(id)session done:(void (^)(NSString *, BOOL))done {
    if ((self = [super init])) { _store = store; _account = account; _session = session; _done = [done copy]; _kinds = @[@"friends",@"following",@"followers"]; }
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.modalInPresentation = YES;
    self.view.backgroundColor = FBPPanelColor();
    UIView *card = [UIView new];
    card.backgroundColor = FBPCardColor();
    card.layer.cornerRadius = 22; card.layer.cornerCurve = kCACornerCurveContinuous;
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.tag = 77;
    _title = [UILabel new]; _title.font = FBPFont(20,UIFontWeightSemibold); _title.textColor = UIColor.whiteColor;
    _count = [UILabel new]; _count.font = FBPFont(17,UIFontWeightRegular); _count.textColor = UIColor.lightGrayColor; _count.numberOfLines = 0;
    _bar = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault]; _bar.progressTintColor = FBPTintColor();
    UIButton *stop = [UIButton buttonWithType:UIButtonTypeSystem];
    [stop setTitle:FBPL(@"people.stop") forState:UIControlStateNormal];
    stop.titleLabel.font = FBPFont(18,UIFontWeightSemibold); stop.tintColor = FBPTintColor();
    [stop addTarget:self action:@selector(stop) forControlEvents:UIControlEventTouchUpInside];
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[_title,_count,_bar,stop]];
    stack.axis = UILayoutConstraintAxisVertical; stack.spacing = 10;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:stack];
    [self.view addSubview:card];
    [NSLayoutConstraint activateConstraints:@[
        [card.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:16], [card.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-16],
        [card.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-16],
        [stack.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:18], [stack.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-18],
        [stack.topAnchor constraintEqualToAnchor:card.topAnchor constant:16], [stack.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-10]]];
    UIApplication.sharedApplication.idleTimerDisabled = YES;
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (_timer || _over) return;
    if (!load() || !listen()) { [self finish:FBPL(@"people.fail.version")]; return; }
    [self open];
}
- (id)helper:(NSString *)kind {
    BOOL friends = [kind isEqualToString:@"friends"];
    Class cls = NSClassFromString(friends ? @"FBProfileFriendListSelfAllHelper" : [kind isEqualToString:@"followers"] ? @"FBProfileConnectionListFollowersHelper" : @"FBProfileConnectionListFollowingHelper");
    SEL init = NSSelectorFromString(friends ? @"initWithHasConnectionList:" : @"initWithIsViewingSelfProfile:");
    return [cls instancesRespondToSelector:init] ? ((id (*)(id,SEL,BOOL))objc_msgSend)([cls alloc],init,YES) : nil;
}
- (id)logger {
    Class cls = NSClassFromString(@"FBProfileEngagementEventsLogger");
    SEL init = NSSelectorFromString(@"initWithProfileSessionID:session:");
    return [cls instancesRespondToSelector:init] ? ((id (*)(id,SEL,id,id))objc_msgSend)([cls alloc],init,NSUUID.UUID.UUIDString,_session) : nil;
}
- (void)shut {
    [_timer invalidate]; _timer = nil;
    [_page willMoveToParentViewController:nil];
    [_page.viewIfLoaded removeFromSuperview];
    [_page removeFromParentViewController];
    _page = nil;
}
- (void)open {
    [self shut];
    NSString *kind = _kinds[_at];
    _title.text = FBPL([@"people.reading." stringByAppendingString:kind]);
    _count.text = FBPL(@"people.opening");
    _bar.progress = 0;
    @synchronized (gate()) { found = [NSMutableDictionary dictionary]; order = [NSMutableArray array]; total = -1; }
    _had = 0; _tall = 0; _opened = _grew = _told = CACurrentMediaTime();
    Class cls = NSClassFromString(@"FBProfileFriendListViewController");
    SEL init = NSSelectorFromString(@"initWithSession:targetID:helper:profileEngagementEventsLogger:");
    id helper = [self helper:kind], logger = [self logger];
    // What Facebook throws while its page is put together ends the scan, not the app.
    @try {
        if (helper && logger && _session && _account.length && [cls instancesRespondToSelector:init])
            _page = ((id (*)(id,SEL,id,id,id,id))objc_msgSend)([cls alloc],init,_session,_account,helper,logger);
        if (![_page isKindOfClass:UIViewController.class]) {
            FBPTraceLine(@"people: no page for %@, helper=%d logger=%d session=%d account=%d",kind,helper != nil,logger != nil,_session != nil,_account.length > 0);
            _page = nil; [self finish:FBPL(@"people.fail.version")]; return;
        }
        // Facebook asks for fifty at a time, one request after another. Thousands of followers took
        // over four minutes that way. If the larger page is not answered, the list is read again as Facebook would.
        SEL size = NSSelectorFromString(@"setSequentialPageSize:");
        if (!_small && [_page respondsToSelector:size]) ((void (*)(id,SEL,NSUInteger))objc_msgSend)(_page,size,100);
        [self addChildViewController:_page];
        _page.view.frame = self.view.bounds;
        _page.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _page.view.userInteractionEnabled = NO;                       // a stray tap would open somebody's page
        [self.view insertSubview:_page.view atIndex:0];
        [_page didMoveToParentViewController:self];
    } @catch (NSException *e) {
        FBPTraceLine(@"people: %@ threw %@, %@",kind,e.name,e.reason);
        [self finish:FBPL(@"people.fail.version")];
        return;
    }
    FBPTraceLine(@"people: opened %@",kind);
    __weak FBPPeopleScanController *weak = self;
    _timer = [NSTimer scheduledTimerWithTimeInterval:.16 repeats:YES block:^(__unused NSTimer *t) { [weak step]; }];
}
static UIScrollView *longest(UIView *v, int depth) {
    UIScrollView *best = nil;
    if ([v isKindOfClass:UIScrollView.class] && v.bounds.size.height > 200) best = (UIScrollView *)v;
    if (depth < 14) for (UIView *sub in v.subviews) { UIScrollView *in = longest(sub,depth + 1); if (in && (!best || in.contentSize.height > best.contentSize.height)) best = in; }
    return best;
}
- (void)step {
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) { _grew = CACurrentMediaTime(); return; }
    CFTimeInterval now = CACurrentMediaTime();
    NSUInteger n; NSInteger of;
    @synchronized (gate()) { n = found.count; of = total; }
    if (now - _told > 30) { _told = now; FBPTraceLine(@"people: %@ %lu of %ld so far, %.0f s",_kinds[_at],(unsigned long)n,(long)of,now - _opened); }
    UIScrollView *list = longest(_page.view,0);
    CGFloat tall = list.contentSize.height;
    if (n != _had || fabs(tall - _tall) > 1) { _grew = now; _had = n; _tall = tall; }
    _count.text = of > 0 ? [NSString stringWithFormat:FBPL(@"people.countof"),(long)n,(long)of] : n ? [NSString stringWithFormat:FBPL(@"people.count"),(long)n] : FBPL(@"people.opening");
    if (of > 0) [_bar setProgress:MIN(1,(double)n / of) animated:YES];
    // A count of nothing is also what comes before the answer does.
    BOOL all = of > 0 ? (NSInteger)n >= of : of == 0 && now - _opened > 12;
    if (all && now - _opened > 3 && now - _grew > 1.5) { [self next:n of:of]; return; }
    CGFloat page = list.bounds.size.height, end = tall + list.adjustedContentInset.bottom - page;
    if (list && list.contentOffset.y < end - 4) {
        // A page at a time and not straight to the end: rows are put together as they come near.
        [list setContentOffset:CGPointMake(list.contentOffset.x,MIN(end,list.contentOffset.y + .85 * page)) animated:NO];
        if (now - _grew < 25) return;
    }
    if (now - _grew < (n ? 8 : 20)) return;
    [self next:n of:of];
}
- (void)next:(NSUInteger)n of:(NSInteger)of {
    NSArray<FBPPerson *> *people;
    @synchronized (gate()) { people = order ? [found objectsForKeys:order notFoundMarker:@{}] : @[]; found = nil; }
    NSString *kind = _kinds[_at];
    // Facebook's own number counts accounts that are switched off, which the list leaves out.
    BOOL whole = of > 0 ? n >= .85 * of : n > 0 || (of == 0 && ![kind isEqualToString:@"friends"]);
    FBPTraceLine(@"people: %@ %lu of %ld, %.0f s%@",kind,(unsigned long)n,(long)of,CACurrentMediaTime() - _opened,whole ? @"" : @", stopped short");
    if (!whole && !_small) { _small = YES; [self open]; return; }
    if (whole) { if ([_store keep:people as:kind]) _whole++; else _odd = YES; }
    if (++_at < _kinds.count) { [self open]; return; }
    [self finish:_odd ? FBPL(@"people.odd") : _whole == _kinds.count ? FBPL(@"people.done") : _whole ? FBPL(@"people.partly") : FBPL(@"people.fail.list")];
}
- (void)stop {
    NSUInteger n; NSInteger of;
    @synchronized (gate()) { n = found.count; of = total; }
    if (_at < _kinds.count) FBPTraceLine(@"people: stopped by hand at %@, %lu of %ld, %.0f s",_kinds[_at],(unsigned long)n,(long)of,CACurrentMediaTime() - _opened);
    [self finish:FBPL(@"people.stopped")];
}
- (void)finish:(NSString *)report {
    if (_over) return;
    _over = YES;
    [self shut];
    @synchronized (gate()) { found = nil; }
    UIApplication.sharedApplication.idleTimerDisabled = NO;
    void (^done)(NSString *, BOOL) = _done;
    BOOL whole = _whole == _kinds.count;
    [self dismissViewControllerAnimated:YES completion:^{ if (done) done(report,whole); }];
}
- (void)dealloc { @synchronized (gate()) { found = nil; } }
@end
