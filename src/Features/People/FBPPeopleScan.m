// Verified in FBRarelyUsedFramework 591 (selector, type encoding):
//   FBProfileFriendListViewController  -initWithSession:targetID:helper:profileEngagementEventsLogger:  @48@0:8@16@24@32@40
//       the logger may not be nil: -viewDidLoad puts it into a dictionary of three
//   FBProfileEngagementEventsLogger (FBSharedFramework)  -initWithProfileSessionID:session:  @32@0:8@16@24
//   FBProfileFriendListSelfAllHelper   -initWithHasConnectionList:
//   FBProfileConnectionListFollowersHelper, ...FollowingHelper  -initWithIsViewingSelfProfile:
//   all three                          -friendCountFromQuery:  q24@0:8@16
//   FBProfileFriendListCellComponent   +newWithInitialPerson:context:  @32@0:8@16@24
//   FBProfileConnectionListCellComponent  +newWithUserActor:context:helper:actions:primaryButtonTapAction:overflowButtonTapAction:
//   FBProfileConnectionListFollowersHelper  -profileListType  @16@0:8  @"FOLLOWERS", sent to self while the query is built
//       -profileFriendListQueryWithSearch:target:pageSize:session:  @44@0:8@16@24i32@36,  -userResultsFromQuery:  @24@0:8@16
//       FBProfileFollowerListMutualFollowersDataSource asks for the same list with @"MUTUAL_FOLLOWERS"
//       the last two of the row's arguments are C++ values that own objects, handed over by address (read off its first instructions)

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
// A hundred thousand followers cannot be read. Two questions Facebook answers by itself take their
// place, both asked through its own followers list: those among them the user follows, and one name.
static NSString *wanted;                                               // the name to look for
static BOOL answered;
static NSInteger answers;
static Class asking(NSString *name, BOOL mutual) {
    Class made = NSClassFromString(name), base = NSClassFromString(@"FBProfileConnectionListFollowersHelper");
    if (made || !base) return made;
    SEL type = NSSelectorFromString(@"profileListType"), query = NSSelectorFromString(@"profileFriendListQueryWithSearch:target:pageSize:session:"), results = NSSelectorFromString(@"userResultsFromQuery:");
    Method typeWas = class_getInstanceMethod(base,type), queryWas = class_getInstanceMethod(base,query), resultsWas = class_getInstanceMethod(base,results);
    if (!typeWas || !queryWas || !resultsWas || strcmp(method_getTypeEncoding(queryWas) ?: "","@44@0:8@16@24i32@36")) return nil;
    made = objc_allocateClassPair(base,name.UTF8String,0);
    if (!made) return nil;
    if (mutual) class_addMethod(made,type,imp_implementationWithBlock(^NSString *(id me) { return @"MUTUAL_FOLLOWERS"; }),method_getTypeEncoding(typeWas));
    else {
        IMP before = method_getImplementation(queryWas);
        class_addMethod(made,query,imp_implementationWithBlock(^id(id me, id search, id target, int size, id session) {
            NSString *who;
            @synchronized (gate()) { who = wanted; }
            return ((id (*)(id,SEL,id,id,int,id))before)(me,query,who ?: search,target,size,session);
        }),method_getTypeEncoding(queryWas));
    }
    IMP listed = method_getImplementation(resultsWas);
    class_addMethod(made,results,imp_implementationWithBlock(^id(id me, id answer) {
        id people = ((id (*)(id,SEL,id))listed)(me,results,answer);
        if (answer) {
            if ([people isKindOfClass:NSArray.class]) for (id one in (NSArray *)people) took(FBPField(one,@"node") ?: one,NO);
            @synchronized (gate()) { if (found) { answered = YES; answers = [people isKindOfClass:NSArray.class] ? (NSInteger)[people count] : 0; } }
        }
        return people;
    }),method_getTypeEncoding(resultsWas));
    objc_registerClassPair(made);
    return made;
}
// The lists are in a part of the app that is loaded when first used.
static BOOL load(void) {
    if (NSClassFromString(@"FBProfileFriendListViewController")) return YES;
    NSString *path = [NSBundle.mainBundle.privateFrameworksPath stringByAppendingPathComponent:@"FBRarelyUsedFramework.framework/FBRarelyUsedFramework"];
    if (!dlopen(path.fileSystemRepresentation,RTLD_NOW)) FBPTraceLine(@"people: the lists could not be loaded, %s",dlerror() ?: "?");
    return NSClassFromString(@"FBProfileFriendListViewController") != nil;
}

#pragma mark - Going down them

// Nothing of the list shows through. A gradient is not a background colour, so no wallpaper takes its place.
@interface FBPScanGround : UIView
@end
@implementation FBPScanGround
+ (Class)layerClass { return CAGradientLayer.class; }
+ (instancetype)of:(UIColor *)colour { FBPScanGround *v = [self new]; colour = [[colour resolvedColorWithTraitCollection:[UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleDark]] colorWithAlphaComponent:1]; ((CAGradientLayer *)v.layer).colors = @[(id)colour.CGColor,(id)colour.CGColor]; return v; }
@end

static const NSUInteger kEnough = 300;                                 // followers read before the list counts as endless

@implementation FBPPeopleScanController {
    FBPPeopleStore *_store;
    NSString *_account;
    id _session;
    void (^_done)(NSString *, BOOL);
    NSMutableArray<NSString *> *_kinds;
    NSUInteger _at, _whole;
    BOOL _odd, _over, _part, _knows;
    NSMutableSet<NSString *> *_back;                                   // of those followed, who follows back
    NSMutableArray<NSString *> *_unsure;
    NSArray<FBPPerson *> *_known, *_queue;                             // sure followers to try the search on; who to look up
    NSUInteger _try, _next, _until, _silent;
    BOOL _searchWorks;
    CFTimeInterval _heard, _pushed;
    NSMutableSet<NSString *> *_again;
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
    if ((self = [super init])) { _store = store; _account = account; _session = session; _done = [done copy]; _kinds = [@[@"friends",@"following",@"followers"] mutableCopy]; }
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.modalInPresentation = YES;
    self.view.backgroundColor = FBPPanelColor();
    FBPQuietScreen(self,YES);
    FBPScanGround *cover = [FBPScanGround of:FBPPanelColor()];
    cover.frame = self.view.bounds;
    cover.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:cover];
    FBPScanGround *card = [FBPScanGround of:FBPCardColor()];
    card.layer.cornerRadius = 26; card.layer.cornerCurve = kCACornerCurveContinuous;
    card.translatesAutoresizingMaskIntoConstraints = NO;
    _title = [UILabel new]; _title.font = FBPFont(24,UIFontWeightBold); _title.textColor = UIColor.whiteColor; _title.numberOfLines = 0;
    _count = [UILabel new]; _count.font = FBPFont(20,UIFontWeightMedium); _count.textColor = [UIColor colorWithWhite:.88 alpha:1]; _count.numberOfLines = 0;
    UILabel *stay = [UILabel new]; stay.text = FBPL(@"people.stay"); stay.font = FBPFont(17,UIFontWeightRegular); stay.textColor = [UIColor colorWithWhite:.7 alpha:1]; stay.numberOfLines = 0;
    _bar = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault]; _bar.progressTintColor = FBPTintColor();
    UIButton *stop = [UIButton buttonWithType:UIButtonTypeSystem];
    [stop setTitle:FBPL(@"people.stop") forState:UIControlStateNormal];
    stop.titleLabel.font = FBPFont(21,UIFontWeightSemibold); stop.tintColor = FBPTintColor();
    [stop addTarget:self action:@selector(stop) forControlEvents:UIControlEventTouchUpInside];
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[_title,_count,_bar,stay,stop]];
    stack.axis = UILayoutConstraintAxisVertical; stack.spacing = 16;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:stack];
    [self.view addSubview:card];
    [NSLayoutConstraint activateConstraints:@[
        [card.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:16], [card.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-16],
        [card.centerYAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.centerYAnchor],
        [stack.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:22], [stack.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-22],
        [stack.topAnchor constraintEqualToAnchor:card.topAnchor constant:24], [stack.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-16]]];
    UIApplication.sharedApplication.idleTimerDisabled = YES;
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (_timer || _over) return;
    if (!load() || !listen()) { [self finish:FBPL(@"people.fail.version")]; return; }
    [self open];
}
- (void)viewDidDisappear:(BOOL)animated { [super viewDidDisappear:animated]; if (_over) FBPQuietScreen(self,NO); }
- (id)helper:(NSString *)kind {
    if ([kind isEqualToString:@"mutual"] || [kind isEqualToString:@"lookup"]) {
        BOOL mutual = [kind isEqualToString:@"mutual"];
        Class cls = asking(mutual ? @"FBPVMutualList" : @"FBPVNameList",mutual);
        SEL init = NSSelectorFromString(@"initWithIsViewingSelfProfile:");
        return [cls instancesRespondToSelector:init] ? ((id (*)(id,SEL,BOOL))objc_msgSend)([cls alloc],init,YES) : nil;
    }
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
// The three lists are kept already when one of the two later questions cannot be asked.
- (void)noPage:(NSString *)kind {
    if ([kind isEqualToString:@"mutual"] || [kind isEqualToString:@"lookup"]) { [self settled]; return; }
    [self finish:FBPL(@"people.fail.version")];
}
- (void)open {
    [self shut];
    NSString *kind = _kinds[_at];
    _title.text = FBPL([@"people.reading." stringByAppendingString:kind]);
    BOOL lookup = [kind isEqualToString:@"lookup"];
    if (!lookup) { _count.text = FBPL(@"people.opening"); _bar.progress = 0; }
    _heard = 0;
    @synchronized (gate()) { found = [NSMutableDictionary dictionary]; order = [NSMutableArray array]; total = -1; answered = NO; answers = 0; }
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
            _page = nil; [self noPage:kind]; return;
        }
        [self addChildViewController:_page];
        _page.view.frame = self.view.bounds;
        _page.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _page.view.userInteractionEnabled = NO;                       // a stray tap would open somebody's page
        [self.view insertSubview:_page.view atIndex:0];
        [_page didMoveToParentViewController:self];
    } @catch (NSException *e) {
        FBPTraceLine(@"people: %@ threw %@, %@",kind,e.name,e.reason);
        [self noPage:kind];
        return;
    }
    if (!lookup) FBPTraceLine(@"people: opened %@",kind);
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
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) {
        _grew = CACurrentMediaTime();
        if ([_kinds[_at] isEqualToString:@"lookup"]) _opened = _grew;      // nobody is unanswered for having been away
        return;
    }
    CFTimeInterval now = CACurrentMediaTime();
    NSUInteger n; NSInteger of; BOOL heard;
    @synchronized (gate()) { n = found.count; of = total; heard = answered; }
    if (heard && !_heard) _heard = now;
    NSString *kind = _kinds[_at];
    if ([kind isEqualToString:@"lookup"]) { [self looked]; return; }
    if ([kind isEqualToString:@"followers"] && n >= kEnough) { _part = YES; [self next:n of:of]; return; }
    if ([kind isEqualToString:@"mutual"] && _heard > 0 && !n && now - _heard > 3) { [self next:0 of:of]; return; }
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
    // The first ten may fit the screen. A list that cannot be scrolled is never told that its end is
    // near, and stops there: a small push is what a finger would do.
    if (list && n && now - _grew > 1 && now - _pushed > 1.2) {
        _pushed = now;
        CGPoint at = list.contentOffset;
        [list setContentOffset:CGPointMake(at.x,at.y + 24) animated:NO];
        dispatch_async(dispatch_get_main_queue(),^{ [list setContentOffset:at animated:NO]; });
    }
    if (now - _grew < (n ? 8 : 20)) return;
    [self next:n of:of];
}
- (void)next:(NSUInteger)n of:(NSInteger)of {
    NSArray<FBPPerson *> *people;
    @synchronized (gate()) { people = order ? [found objectsForKeys:order notFoundMarker:@{}] : @[]; found = nil; }
    NSString *kind = _kinds[_at];
    // Facebook's own number counts accounts that are switched off, which the list leaves out.
    if ([kind isEqualToString:@"mutual"]) { [self mutual:people]; return; }
    BOOL whole = of > 0 ? n >= .85 * of : n > 0 || (of == 0 && ![kind isEqualToString:@"friends"]);
    if (_part) whole = YES;
    FBPTraceLine(@"people: %@ %lu of %ld, %.0f s%@",kind,(unsigned long)n,(long)of,CACurrentMediaTime() - _opened,_part ? @", there are more than can be read" : whole ? @"" : @", stopped short");
    if (!whole && ![_again containsObject:kind]) {                    // the second time it usually goes on
        if (!_again) _again = [NSMutableSet set];
        [_again addObject:kind];
        [self open];
        return;
    }
    if (whole) { if ([_store keep:people as:kind]) _whole++; else _odd = YES; }
    if (whole && [kind isEqualToString:@"followers"]) [_store followersInPart:_part back:nil unsure:nil];
    if (_part && [_store list:@"following"].count) [_kinds addObject:@"mutual"];
    if (++_at < _kinds.count) { [self open]; return; }
    [self conclude];
}
- (void)conclude {
    BOOL all = _whole == 3 && (!_part || _knows);
    [self finish:_odd ? FBPL(@"people.odd") : all ? FBPL(@"people.done") : _part && _whole == 3 ? FBPL(@"people.many") : _whole ? FBPL(@"people.partly") : FBPL(@"people.fail.list")];
}

#pragma mark - Who follows back, without reading them all

static NSMutableSet<NSString *> *idsOf(NSArray<FBPPerson *> *people) {
    NSMutableSet *set = [NSMutableSet set];
    for (FBPPerson *p in people) if (p[@"id"]) [set addObject:p[@"id"]];
    return set;
}
// The answer of a list nobody has seen on the user's own page. It is believed only if it holds
// everybody known to belong there, nobody who does not, and is not simply all who are followed.
- (void)mutual:(NSArray<FBPPerson *> *)people {
    NSArray<FBPPerson *> *following = [_store list:@"following"], *read = [_store list:@"followers"];
    NSMutableSet *down = idsOf(following), *friends = idsOf([_store list:@"friends"]), *got = idsOf(people);
    NSMutableSet *sure = idsOf(read); [sure intersectSet:down];
    NSMutableSet *inside = [got mutableCopy], *allowed = [down mutableCopy];
    [allowed unionSet:friends]; [inside intersectSet:allowed];
    BOOL fits = got.count && inside.count >= .9 * got.count && [sure isSubsetOfSet:got] && !(down.count > 20 && [down isSubsetOfSet:got]);
    FBPTraceLine(@"people: mutual %lu, %lu of them followed or friends, %lu sure ones %@, %.0f s: %@",(unsigned long)got.count,(unsigned long)inside.count,(unsigned long)sure.count,
        [sure isSubsetOfSet:got] ? @"all there" : @"missing",CACurrentMediaTime() - _opened,fits ? @"used" : @"not used");
    _back = sure;
    if (fits) { [got intersectSet:down]; [_back unionSet:got]; }
    _knows = fits;
    _unsure = [NSMutableArray array];
    NSMutableArray *queue = [NSMutableArray array], *known = [NSMutableArray array];
    for (FBPPerson *p in following) if (![_back containsObject:p[@"id"]] && ![friends containsObject:p[@"id"]]) [queue addObject:p];
    // A long name, so that few others share it.
    for (FBPPerson *p in read) if ([p[@"name"] length] > 9 && [p[@"name"] containsString:@" "] && known.count < 3) [known addObject:p];
    _queue = queue; _known = known; _try = _next = _silent = 0; _searchWorks = NO;
    // With the list believed, five are looked up all the same: one that turns up means it is not complete.
    _until = fits ? MIN((NSUInteger)5,queue.count) : queue.count;
    if (!queue.count) { _knows = YES; [self settled]; return; }
    if (!known.count) { [self settled]; return; }
    [_kinds addObject:@"lookup"];
    _at++;
    _title.text = FBPL(@"people.reading.lookup");
    [self ask];
}
- (void)settled {
    FBPTraceLine(@"people: %lu follow back, %lu not told, %@",(unsigned long)_back.count,(unsigned long)_unsure.count,_knows ? @"kept" : @"could not be found out");
    [_store followersInPart:YES back:_knows ? _back.allObjects : nil unsure:_unsure];
    [self conclude];
}
- (FBPPerson *)asked { return _searchWorks ? _queue[_next] : _known[_try]; }
- (void)ask {
    NSString *name = [self asked][@"name"];
    @synchronized (gate()) { wanted = name.length ? name : @"-"; }
    _count.text = [NSString stringWithFormat:FBPL(@"people.checked"),(long)_next,(long)_until];
    [_bar setProgress:_until ? (double)_next / _until : 0 animated:YES];
    [self open];
}
- (void)looked {
    CFTimeInterval now = CACurrentMediaTime();
    FBPPerson *who = [self asked];
    BOOL hit, full;
    @synchronized (gate()) { hit = found[who[@"id"]] != nil; full = answers >= 10; }
    if (!hit && !(_heard > 0 && now - _heard > .5) && now - _opened < 8) return;
    BOOL silent = !hit && _heard <= 0;
    _silent = silent ? _silent + 1 : 0;
    if (!_searchWorks) {                                               // on somebody known to follow
        FBPTraceLine(@"people: search tried on a known follower: %@, %.1f s",hit ? @"found" : silent ? @"no answer" : @"not found",now - _opened);
        if (hit) _searchWorks = YES;
        else if (++_try >= _known.count) { [self settled]; return; }
        [self ask];
        return;
    }
    if (hit) {
        [_back addObject:who[@"id"]];
        if (_until < _queue.count) { FBPTraceLine(@"people: the mutual list left somebody out, everybody is looked up"); _until = _queue.count; }
    }
    // No answer, or a page full of others of that name with more behind it.
    else if (silent || full || ![who[@"name"] length]) [_unsure addObject:who[@"id"]];
    _next++;
    if (_silent >= 3) {                                                // Facebook has had enough: what is left stays open
        FBPTraceLine(@"people: three searches without an answer, stopped at %lu of %lu",(unsigned long)_next,(unsigned long)_until);
        for (NSUInteger i = _next; i < _until; i++) [_unsure addObject:_queue[i][@"id"]];
        _next = _until;
    }
    if (_next < _until) { [self ask]; return; }
    _knows = YES;
    [self settled];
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
    @synchronized (gate()) { found = nil; wanted = nil; }
    UIApplication.sharedApplication.idleTimerDisabled = NO;
    void (^done)(NSString *, BOOL) = _done;
    BOOL whole = _whole == 3 && (!_part || _knows);
    [self dismissViewControllerAnimated:YES completion:^{ if (done) done(report,whole); }];
}
- (void)dealloc { @synchronized (gate()) { found = nil; } }
@end
