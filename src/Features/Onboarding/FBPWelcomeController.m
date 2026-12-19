// Facebook PV welcome screen — its own design in the iOSVN / M7C10 palette:
// charcoal page with a warm orange glow, the orange app mark, feature cards
// with orange icon tiles, and an orange gradient "Get started" button. Every
// string goes through FBPL (Vietnamese by default, English on request). No
// personal links.

#import "FBPWelcomeController.h"
#import "FBPPrefs.h"
#import "FBPResources.h"
#import "FBPSheet.h"

static UIColor *FBPWColor(uint32_t hex, CGFloat alpha) {
    return [UIColor colorWithRed:((hex >> 16) & 0xFF) / 255.0
                           green:((hex >> 8) & 0xFF) / 255.0
                            blue:(hex & 0xFF) / 255.0
                           alpha:alpha];
}

@interface FBPWelcomeGradientButton : UIButton
@property (nonatomic, strong) CAGradientLayer *gradient;
@end

@implementation FBPWelcomeGradientButton
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _gradient = [CAGradientLayer layer];
        _gradient.colors = @[(id)FBPWColor(0xFFA31A, 1).CGColor, (id)FBPWColor(0xFF4D00, 1).CGColor];
        _gradient.startPoint = CGPointMake(0, 0);
        _gradient.endPoint = CGPointMake(1, 1);
        _gradient.cornerRadius = 16;
        _gradient.cornerCurve = kCACornerCurveContinuous;
        [self.layer insertSublayer:_gradient atIndex:0];
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    self.gradient.frame = self.bounds;
}
- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    UIViewPropertyAnimator *spring = [[UIViewPropertyAnimator alloc]
        initWithDuration:highlighted ? 0.16 : 0.4 dampingRatio:highlighted ? 1.0 : 0.6 animations:^{
        self.transform = highlighted ? CGAffineTransformMakeScale(0.97, 0.97) : CGAffineTransformIdentity;
        self.alpha = highlighted ? 0.9 : 1.0;
    }];
    [spring startAnimation];
}
@end

@interface FBPWelcomeController ()
@property (nonatomic, strong) CAGradientLayer *glow;
@property (nonatomic, copy) NSArray<UIView *> *animatedViews;
@property (nonatomic) BOOL entrancePlayed;
@end

@implementation FBPWelcomeController

+ (void)presentIfNeeded {
    if (FBPEnabled(FBPKeyIntroduced)) return;
    // Let Facebook's own launch UI settle first.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ [self present]; });
}

+ (void)present {
    UIViewController *host = [FBPSheetPresenter topViewController];
    while (host.presentedViewController) host = host.presentedViewController;
    if (!host) return;
    FBPWelcomeController *welcome = [[FBPWelcomeController alloc] init];
    welcome.modalPresentationStyle = UIModalPresentationOverFullScreen;
    [host presentViewController:welcome animated:YES completion:nil];
}

#pragma mark - Layout

- (void)viewDidLoad {
    [super viewDidLoad];
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.view.backgroundColor = FBPWColor(0x111113, 1);

    // Warm glow from the top, as on M7C10's screens.
    _glow = [CAGradientLayer layer];
    _glow.type = kCAGradientLayerRadial;
    _glow.colors = @[(id)FBPWColor(0xFF6A13, 0.30).CGColor, (id)FBPWColor(0xFF6A13, 0.0).CGColor];
    _glow.startPoint = CGPointMake(0.5, 0.0);
    _glow.endPoint = CGPointMake(1.15, 0.55);
    [self.view.layer addSublayer:_glow];

    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.showsVerticalScrollIndicator = NO;
    scroll.alwaysBounceVertical = YES;
    [self.view addSubview:scroll];

    UIStackView *stack = [[UIStackView alloc] init];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 12;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:stack];

    [stack addArrangedSubview:[self heroView]];
    [stack setCustomSpacing:26 afterView:stack.arrangedSubviews.lastObject];

    NSArray<NSArray<NSString *> *> *features = @[
        @[@"nosign",                   @"welcome.f1.title", @"welcome.f1.desc"],
        @[@"arrow.down.circle.fill",   @"welcome.f2.title", @"welcome.f2.desc"],
        @[@"eye.slash.fill",           @"welcome.f3.title", @"welcome.f3.desc"],
        @[@"play.square.stack.fill",   @"welcome.f4.title", @"welcome.f4.desc"],
        @[@"slider.horizontal.3",      @"welcome.f5.title", @"welcome.f5.desc"],
    ];
    for (NSArray<NSString *> *f in features)
        [stack addArrangedSubview:[self cardWithSymbol:f[0] title:FBPL(f[1]) detail:FBPL(f[2])]];
    [stack setCustomSpacing:20 afterView:stack.arrangedSubviews.lastObject];


    FBPWelcomeGradientButton *start = [[FBPWelcomeGradientButton alloc] init];
    [start setTitle:FBPL(@"welcome.start") forState:UIControlStateNormal];
    [start setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    start.titleLabel.font = FBPFont(17, UIFontWeightBold);
    [start addTarget:self action:@selector(continueTapped) forControlEvents:UIControlEventTouchUpInside];
    [start.heightAnchor constraintEqualToConstant:54].active = YES;
    [stack addArrangedSubview:start];

    UILabel *foot = [[UILabel alloc] init];
    foot.text = FBPL(@"welcome.footer");
    foot.font = FBPFont(12, UIFontWeightRegular);
    foot.textColor = FBPWColor(0xA8A8B3, 1);
    foot.textAlignment = NSTextAlignmentCenter;
    foot.numberOfLines = 0;
    [stack addArrangedSubview:foot];

    UIButton *group = [UIButton buttonWithType:UIButtonTypeSystem];
    [group setTitle:FBPL(@"welcome.telegramGroup") forState:UIControlStateNormal];
    [group setTitleColor:FBPWColor(0xFF6A13, 1) forState:UIControlStateNormal];
    group.titleLabel.font = FBPFont(14, UIFontWeightSemibold);
    [group addTarget:self action:@selector(openGroup) forControlEvents:UIControlEventTouchUpInside];
    [stack addArrangedSubview:group];
    self.animatedViews = stack.arrangedSubviews;

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:28],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-24],
        [stack.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:20],
        [stack.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-20],
        [stack.widthAnchor constraintLessThanOrEqualToConstant:560],
        [stack.topAnchor constraintGreaterThanOrEqualToAnchor:safe.topAnchor constant:12],
    ]];
}

// Hero first, then each card rises in turn, the M7C10 way: short, springy, never blocking.
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (self.entrancePlayed || UIAccessibilityIsReduceMotionEnabled()) return;
    for (UIView *v in self.animatedViews) {
        v.alpha = 0;
        v.transform = CGAffineTransformMakeTranslation(0, 22);
    }
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (self.entrancePlayed) return;
    self.entrancePlayed = YES;
    NSUInteger i = 0;
    for (UIView *v in self.animatedViews) {
        [UIView animateWithDuration:0.6 delay:0.06 * i
             usingSpringWithDamping:0.8 initialSpringVelocity:0.3
                            options:UIViewAnimationOptionAllowUserInteraction
                         animations:^{ v.alpha = 1; v.transform = CGAffineTransformIdentity; }
                         completion:nil];
        i++;
    }
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    self.glow.frame = CGRectMake(0, 0, self.view.bounds.size.width, 420);
}

- (UIView *)heroView {
    UIView *hero = [[UIView alloc] init];

    UIImageView *logo = [[UIImageView alloc] initWithImage:
        [[UIImage fbp_imageNamed:@"logo"] imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal]];
    logo.translatesAutoresizingMaskIntoConstraints = NO;
    logo.layer.cornerRadius = 24;
    logo.layer.cornerCurve = kCACornerCurveContinuous;
    logo.clipsToBounds = YES;
    [hero addSubview:logo];

    UILabel *hello = [[UILabel alloc] init];
    hello.translatesAutoresizingMaskIntoConstraints = NO;
    hello.text = FBPL(@"welcome.hello");
    hello.font = FBPFont(15, UIFontWeightMedium);
    hello.textColor = FBPWColor(0xA8A8B3, 1);
    [hero addSubview:hello];

    UILabel *name = [[UILabel alloc] init];
    name.translatesAutoresizingMaskIntoConstraints = NO;
    name.text = @"Facebook PV";
    name.font = FBPFont(32, UIFontWeightHeavy);
    name.textColor = UIColor.whiteColor;
    [hero addSubview:name];

    UIView *bar = [[UIView alloc] init];
    bar.translatesAutoresizingMaskIntoConstraints = NO;
    CAGradientLayer *barGradient = [CAGradientLayer layer];
    barGradient.colors = @[(id)FBPWColor(0xFFA31A, 1).CGColor, (id)FBPWColor(0xFF4D00, 1).CGColor];
    barGradient.startPoint = CGPointMake(0, 0.5);
    barGradient.endPoint = CGPointMake(1, 0.5);
    barGradient.frame = CGRectMake(0, 0, 52, 4);
    barGradient.cornerRadius = 2;
    [bar.layer addSublayer:barGradient];
    [hero addSubview:bar];

    UILabel *tagline = [[UILabel alloc] init];
    tagline.translatesAutoresizingMaskIntoConstraints = NO;
    tagline.text = FBPL(@"welcome.tagline");
    tagline.font = FBPFont(14, UIFontWeightSemibold);
    tagline.textColor = FBPWColor(0xFF6A13, 1);
    [hero addSubview:tagline];

    [NSLayoutConstraint activateConstraints:@[
        [logo.topAnchor constraintEqualToAnchor:hero.topAnchor],
        [logo.centerXAnchor constraintEqualToAnchor:hero.centerXAnchor],
        [logo.widthAnchor constraintEqualToConstant:92],
        [logo.heightAnchor constraintEqualToConstant:92],
        [hello.topAnchor constraintEqualToAnchor:logo.bottomAnchor constant:18],
        [hello.centerXAnchor constraintEqualToAnchor:hero.centerXAnchor],
        [name.topAnchor constraintEqualToAnchor:hello.bottomAnchor constant:2],
        [name.centerXAnchor constraintEqualToAnchor:hero.centerXAnchor],
        [bar.topAnchor constraintEqualToAnchor:name.bottomAnchor constant:8],
        [bar.centerXAnchor constraintEqualToAnchor:hero.centerXAnchor],
        [bar.widthAnchor constraintEqualToConstant:52],
        [bar.heightAnchor constraintEqualToConstant:4],
        [tagline.topAnchor constraintEqualToAnchor:bar.bottomAnchor constant:10],
        [tagline.centerXAnchor constraintEqualToAnchor:hero.centerXAnchor],
        [tagline.bottomAnchor constraintEqualToAnchor:hero.bottomAnchor],
    ]];
    return hero;
}

- (UIView *)surfaceCard {
    UIView *card = [[UIView alloc] init];
    card.backgroundColor = FBPWColor(0x1B1B1F, 1);
    card.layer.cornerRadius = 20;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    card.layer.borderWidth = 1;
    card.layer.borderColor = FBPWColor(0x34343C, 1).CGColor;
    return card;
}

- (UIView *)cardWithSymbol:(NSString *)symbol title:(NSString *)title detail:(NSString *)detail {
    UIView *card = [self surfaceCard];

    UIView *tile = [[UIView alloc] init];
    tile.translatesAutoresizingMaskIntoConstraints = NO;
    tile.backgroundColor = FBPWColor(0xFF6A13, 0.16);
    tile.layer.cornerRadius = 11;
    tile.layer.cornerCurve = kCACornerCurveContinuous;
    [card addSubview:tile];

    UIImageView *glyph = [[UIImageView alloc] initWithImage:
        [UIImage systemImageNamed:symbol
                withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:18
                                                                                  weight:UIImageSymbolWeightSemibold]]];
    glyph.translatesAutoresizingMaskIntoConstraints = NO;
    glyph.tintColor = FBPWColor(0xFF6A13, 1);
    glyph.contentMode = UIViewContentModeScaleAspectFit;
    [tile addSubview:glyph];

    UILabel *titleLabel = [[UILabel alloc] init];
    titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    titleLabel.text = title;
    titleLabel.font = FBPFont(16, UIFontWeightSemibold);
    titleLabel.textColor = UIColor.whiteColor;
    titleLabel.numberOfLines = 0;
    [card addSubview:titleLabel];

    UILabel *detailLabel = [[UILabel alloc] init];
    detailLabel.translatesAutoresizingMaskIntoConstraints = NO;
    detailLabel.text = detail;
    detailLabel.font = FBPFont(13, UIFontWeightRegular);
    detailLabel.textColor = FBPWColor(0xA8A8B3, 1);
    detailLabel.numberOfLines = 0;
    [card addSubview:detailLabel];

    [NSLayoutConstraint activateConstraints:@[
        [tile.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
        [tile.topAnchor constraintEqualToAnchor:card.topAnchor constant:14],
        [tile.widthAnchor constraintEqualToConstant:40],
        [tile.heightAnchor constraintEqualToConstant:40],
        [glyph.centerXAnchor constraintEqualToAnchor:tile.centerXAnchor],
        [glyph.centerYAnchor constraintEqualToAnchor:tile.centerYAnchor],
        [titleLabel.leadingAnchor constraintEqualToAnchor:tile.trailingAnchor constant:14],
        [titleLabel.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14],
        [titleLabel.topAnchor constraintEqualToAnchor:card.topAnchor constant:14],
        [detailLabel.leadingAnchor constraintEqualToAnchor:titleLabel.leadingAnchor],
        [detailLabel.trailingAnchor constraintEqualToAnchor:titleLabel.trailingAnchor],
        [detailLabel.topAnchor constraintEqualToAnchor:titleLabel.bottomAnchor constant:3],
        [detailLabel.bottomAnchor constraintLessThanOrEqualToAnchor:card.bottomAnchor constant:-14],
        [tile.bottomAnchor constraintLessThanOrEqualToAnchor:card.bottomAnchor constant:-14],
    ]];
    return card;
}

#pragma mark - Actions

- (void)openGroup {
    NSURL *url = [NSURL URLWithString:@"https://t.me/ioscrackvn"];
    if (url) [UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil];
}

- (void)continueTapped {
    // Shown once: "Get started" marks it seen. It is still reachable from Settings.
    [FBPPrefs.shared setBool:YES forKey:FBPKeyIntroduced];
    [FBPPrefs.shared commit];
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end
