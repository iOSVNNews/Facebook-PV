#import "FBPWallpaper.h"
#import "FBPPrefs.h"
#import "FBPInk.h"
#import "FBPTitle.h"
#import "FBPResources.h"
#import <PhotosUI/PhotosUI.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

@interface FBPWallpaperController () <PHPickerViewControllerDelegate, UIColorPickerViewControllerDelegate>
@end

@implementation FBPWallpaperController {
    FBPWallpaper *_preview;
    UIView *_header, *_glass;
    FBPTitleView *_title;
    NSMutableArray<NSString *> *_picked;         // colours picked so far, and how many are asked for
    NSUInteger _wanted;
    BOOL _busy;
}
- (instancetype)init {
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    FBPStyleSettingsTable(self.tableView);
}

- (void)tableView:(UITableView *)tableView willDisplayCell:(UITableViewCell *)cell
forRowAtIndexPath:(NSIndexPath *)indexPath {
    FBPStyleSettingsRow(cell);
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.title = FBPL(@"wall.title");
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.tableView.tintColor = UIColor.systemOrangeColor;
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 54;
    _header = [[UIView alloc] initWithFrame:CGRectMake(0,0,self.view.bounds.size.width,210)];
    _preview = [[FBPWallpaper alloc] initWithFrame:CGRectInset(_header.bounds,20,4)];
    _preview.preview = YES;
    _preview.layer.cornerRadius = 25;
    _preview.layer.cornerCurve = kCACornerCurveContinuous;
    _preview.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [_header addSubview:_preview];
    _title = [FBPTitleView new];
    _title.size = 25;
    _title.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin;
    [_preview addSubview:_title];
    self.tableView.tableHeaderView = _header;
    [self updatePreview];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [_preview activate];
}

- (void)updatePreview {
    [_glass removeFromSuperview];
    UIVisualEffect *effect = FBPEnabled(FBPWallGlass) ? FBPGlassMaterial() : nil;
    _glass = effect ? [[UIVisualEffectView alloc] initWithEffect:effect] : [UIView new];
    if (!effect) _glass.backgroundColor = UIColor.secondarySystemBackgroundColor;
    _glass.frame = CGRectMake(12,12,_preview.bounds.size.width-24,48);
    _glass.layer.cornerRadius = FBPEnabled(FBPWallGlass) ? 24 : 10;
    _glass.clipsToBounds = YES;
    _glass.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [_preview insertSubview:_glass belowSubview:_title];
    // The word on top of the feed as it will look.
    NSString *words = [FBPPrefs.shared stringForKey:FBPTitleText];
    _title.words = words.length ? words : @"facebook";
    [_title redraw];
    CGFloat wide = MIN(_title.wide,_glass.frame.size.width - 24);
    _title.frame = CGRectMake(CGRectGetMidX(_glass.frame) - wide / 2,_glass.frame.origin.y,wide,_glass.frame.size.height);
    [_preview activate];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 3; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section == 2 ? 5 : 4;
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return FBPL(section == 2 ? @"ink.note" : section ? @"wall.glass.note" : @"wall.note");
}

// The colours on offer: a name for each, and its hue. "auto" suits the wallpaper.
+ (NSArray<NSArray<NSString *> *> *)inks {
    return @[@[@"ink.auto",@"auto"],@[@"ink.off",@"off"],@[@"ink.purple",@"272"],@[@"ink.pink",@"328"],@[@"ink.red",@"356"],
             @[@"ink.orange",@"24"],@[@"ink.gold",@"44"],@[@"ink.green",@"152"],@[@"ink.teal",@"180"]];
}
- (void)chooseInk:(UIView *)from {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:FBPL(@"ink.title") message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    NSString *now = [FBPPrefs.shared stringForKey:FBPInkMode] ?: @"auto";
    for (NSArray<NSString *> *ink in self.class.inks) {
        UIAlertAction *action = [UIAlertAction actionWithTitle:FBPL(ink[0]) style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *x) {
            [FBPPrefs.shared setString:ink[1] forKey:FBPInkMode];
            [FBPPrefs.shared commit];
            [self.tableView reloadData];
        }];
        if ([ink[1] isEqualToString:now] && [action respondsToSelector:NSSelectorFromString(@"setChecked:")]) [action setValue:@YES forKey:@"checked"];
        [sheet addAction:action];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:FBPL(@"common.cancel") style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = from;
    sheet.popoverPresentationController.sourceRect = from.bounds;
    [self presentViewController:sheet animated:YES completion:nil];
}
- (void)chooseTitle {
    UIAlertController *ask = [UIAlertController alertControllerWithTitle:FBPL(@"title.title") message:FBPL(@"title.ask") preferredStyle:UIAlertControllerStyleAlert];
    [ask addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text = [FBPPrefs.shared stringForKey:FBPTitleText];
        field.placeholder = @"facebook";
        field.clearButtonMode = UITextFieldViewModeWhileEditing;
        field.returnKeyType = UIReturnKeyDone;
    }];
    __weak UIAlertController *weak = ask;
    [ask addAction:[UIAlertAction actionWithTitle:FBPL(@"common.cancel") style:UIAlertActionStyleCancel handler:nil]];
    [ask addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *x) {
        NSString *text = [weak.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (text.length > 24) text = [text substringWithRange:[text rangeOfComposedCharacterSequencesForRange:NSMakeRange(0,24)]];
        [FBPPrefs.shared setString:text.length ? text : nil forKey:FBPTitleText];
        [self keep];
    }]];
    [self presentViewController:ask animated:YES completion:nil];
}
- (void)keep {
    [FBPPrefs.shared commit];
    [self.tableView reloadData];
    [self updatePreview];
}
+ (NSArray<NSArray<NSString *> *> *)styles {
    return @[@[@"title.plain",@"plain"],@[@"title.solid",@"solid"],@[@"title.blend",@"blend"],@[@"title.flow",@"flow"],@[@"title.cycle",@"cycle"],@[@"title.letters",@"letters"]];
}
- (void)choose:(NSString *)title from:(UIView *)from items:(NSArray<NSArray<NSString *> *> *)items now:(NSString *)now then:(void (^)(NSString *value))then {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:title message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSArray<NSString *> *item in items) {
        UIAlertAction *action = [UIAlertAction actionWithTitle:FBPL(item[0]) style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *x) { then(item[1]); }];
        if ([item[1] isEqualToString:now] && [action respondsToSelector:NSSelectorFromString(@"setChecked:")]) [action setValue:@YES forKey:@"checked"];
        [sheet addAction:action];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:FBPL(@"common.cancel") style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = from;
    sheet.popoverPresentationController.sourceRect = from.bounds;
    [self presentViewController:sheet animated:YES completion:nil];
}
- (void)chooseStyle:(UIView *)from {
    [self choose:FBPL(@"title.style") from:from items:self.class.styles now:[FBPPrefs.shared stringForKey:FBPTitleStyle] ?: @"plain" then:^(NSString *value) {
        [FBPPrefs.shared setString:value forKey:FBPTitleStyle];
        [self keep];
    }];
}
- (void)chooseColours:(UIView *)from {
    NSString *now = [FBPPrefs.shared stringForKey:FBPTitleColour] ?: @"auto";
    if (![@[@"auto",@"rainbow"] containsObject:now]) now = [now containsString:@","] ? @"2" : @"1";
    [self choose:FBPL(@"title.colour") from:from items:@[@[@"title.auto",@"auto"],@[@"title.rainbow",@"rainbow"],@[@"title.one",@"1"],@[@"title.two",@"2"]] now:now then:^(NSString *value) {
        if (value.length > 1) { [self useColour:value]; return; }
        self->_picked = [NSMutableArray array];
        self->_wanted = value.integerValue;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.35 * NSEC_PER_SEC)),dispatch_get_main_queue(),^{ [self pickNext]; });
    }];
}
- (void)useColour:(NSString *)value {
    [FBPPrefs.shared setString:value forKey:FBPTitleColour];
    // A colour is there to be seen: the white word gives way to it.
    if ([([FBPPrefs.shared stringForKey:FBPTitleStyle] ?: @"plain") isEqualToString:@"plain"])
        [FBPPrefs.shared setString:value.length == 6 ? @"solid" : @"blend" forKey:FBPTitleStyle];
    [self keep];
}
- (void)pickNext {
    UIColorPickerViewController *picker = [UIColorPickerViewController new];
    picker.delegate = self;
    picker.supportsAlpha = NO;
    picker.title = FBPL(_wanted < 2 ? @"title.one" : _picked.count ? @"title.second" : @"title.first");
    NSArray<UIColor *> *now = FBPTitleColours(YES);
    picker.selectedColor = now[MIN(_picked.count,now.count - 1)];
    [self presentViewController:picker animated:YES completion:nil];
}
- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)picker {
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if (![picker.selectedColor getRed:&r green:&g blue:&b alpha:&a]) return;
    [_picked addObject:[NSString stringWithFormat:@"%02X%02X%02X",(int)lround(MIN(1,MAX(0,r)) * 255),(int)lround(MIN(1,MAX(0,g)) * 255),(int)lround(MIN(1,MAX(0,b)) * 255)]];
    if (_picked.count < _wanted) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.55 * NSEC_PER_SEC)),dispatch_get_main_queue(),^{ [self pickNext]; });
        return;
    }
    [self useColour:[_picked componentsJoinedByString:@","]];
}
- (UITableViewCell *)lookCell:(NSInteger)row {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    UIListContentConfiguration *content = UIListContentConfiguration.valueCellConfiguration;
    NSString *name = @[@"ink.title",@"title.title",@"title.style",@"title.colour",@"title.shine"][row];
    content.text = FBPL(name);
    content.image = [UIImage systemImageNamed:@[@"paintpalette",@"textformat",@"paintbrush",@"eyedropper",@"sparkles"][row]];
    content.imageProperties.preferredSymbolConfiguration = [UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIImageSymbolWeightMedium];
    content.imageProperties.reservedLayoutSize = CGSizeMake(25,25);
    if (row == 4) {
        UISwitch *toggle = [UISwitch new];
        toggle.onTintColor = self.tableView.tintColor;
        toggle.accessibilityLabel = content.text;
        toggle.accessibilityIdentifier = FBPTitleShine;
        toggle.on = FBPEnabled(FBPTitleShine);
        [toggle addTarget:self action:@selector(toggleShine:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.contentConfiguration = content;
        return cell;
    }
    if (row == 1) content.secondaryText = [FBPPrefs.shared stringForKey:FBPTitleText] ?: @"facebook";
    else if (row == 2) {
        NSString *now = [FBPPrefs.shared stringForKey:FBPTitleStyle] ?: @"plain";
        for (NSArray<NSString *> *style in self.class.styles) if ([style[1] isEqualToString:now]) content.secondaryText = FBPL(style[0]);
        content.imageProperties.tintColor = FBPTitleColours(YES).firstObject;
    } else if (row == 3) {
        NSString *now = [FBPPrefs.shared stringForKey:FBPTitleColour] ?: @"auto";
        content.secondaryText = FBPL([now isEqualToString:@"auto"] ? @"title.auto" : [now isEqualToString:@"rainbow"] ? @"title.rainbow" : [now containsString:@","] ? @"title.two" : @"title.one");
        content.imageProperties.tintColor = FBPTitleColours(YES).lastObject;
    }
    else {
        NSString *now = [FBPPrefs.shared stringForKey:FBPInkMode] ?: @"auto";
        for (NSArray<NSString *> *ink in self.class.inks) if ([ink[1] isEqualToString:now]) content.secondaryText = FBPL(ink[0]);
        content.imageProperties.tintColor = FBPInkAccent() ?: UIColor.systemBlueColor;
    }
    cell.contentConfiguration = content;
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return cell;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    if (path.section == 2) return [self lookCell:path.row];
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    NSInteger i = path.section ? path.row + 4 : path.row;
    NSArray *labels = @[@"wall.choose",@"wall.enable",@"wall.dim",@"wall.delete",@"wall.glass",@"wall.ls",@"wall.cards",@"wall.readable"];
    NSArray *symbols = @[@"photo.on.rectangle.angled",@"photo",@"circle.lefthalf.filled",@"trash",@"square.stack.3d.up",@"sparkles",@"rectangle.stack",@"textformat.size"];
    UIListContentConfiguration *content = cell.defaultContentConfiguration;
    content.text = FBPL(labels[i]);
    content.image = [UIImage systemImageNamed:symbols[i]];
    content.imageProperties.preferredSymbolConfiguration = [UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIImageSymbolWeightMedium];
    content.imageProperties.reservedLayoutSize = CGSizeMake(25,25);
    BOOL has = [FBPPrefs.shared stringForKey:FBPWallFile].length > 0;
    if (i == 0 || i == 3) {
        UIColor *color = i ? UIColor.systemRedColor : UIColor.systemOrangeColor;
        content.textProperties.color = content.imageProperties.tintColor = color;
        cell.accessoryType = i ? UITableViewCellAccessoryNone : UITableViewCellAccessoryDisclosureIndicator;
        if (_busy && !i) {
            UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
            [spinner startAnimating];
            cell.accessoryView = spinner;
        }
    } else if (i == 2) {
        UISlider *slider = [[UISlider alloc] initWithFrame:CGRectMake(0,0,MIN(158,tableView.bounds.size.width*.36),36)];
        slider.accessibilityLabel = content.text;
        slider.maximumValue = .85;
        slider.value = [FBPPrefs.shared doubleForKey:FBPWallDim];
        [slider addTarget:self action:@selector(changeDim:) forControlEvents:UIControlEventValueChanged];
        [slider addTarget:self action:@selector(saveDim:) forControlEvents:UIControlEventTouchUpInside|UIControlEventTouchUpOutside|UIControlEventTouchCancel];
        cell.accessoryView = slider;
    } else {
        UISwitch *toggle = [UISwitch new];
        toggle.onTintColor = self.tableView.tintColor;
        toggle.accessibilityLabel = content.text;
        toggle.accessibilityIdentifier = i == 1 ? FBPWallEnabled : @[FBPWallGlass,FBPWallLS,FBPWallCards,FBPWallContrast][i - 4];
        toggle.on = FBPEnabled(toggle.accessibilityIdentifier);
        [toggle addTarget:self action:@selector(toggle:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle;
    }
    if (i != 0 && i != 3) cell.selectionStyle = UITableViewCellSelectionStyleNone;
    if ((i > 0 && i < 4 && !has) || (_busy && i < 4)) {
        cell.userInteractionEnabled = NO;
        cell.accessoryView.alpha = .4;
        content.textProperties.color = content.imageProperties.tintColor = UIColor.tertiaryLabelColor;
    }
    cell.contentConfiguration = content;
    return cell;
}

- (void)toggleShine:(UISwitch *)sender {
    [FBPPrefs.shared setBool:sender.on forKey:FBPTitleShine];
    // There is nothing to see on the plain white word.
    if (sender.on && [([FBPPrefs.shared stringForKey:FBPTitleStyle] ?: @"plain") isEqualToString:@"plain"]) [FBPPrefs.shared setString:@"cycle" forKey:FBPTitleStyle];
    [FBPPrefs.shared commit];
    [self updatePreview];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.3 * NSEC_PER_SEC)),dispatch_get_main_queue(),^{ [self.tableView reloadData]; });
}
- (void)toggle:(UISwitch *)sender {
    [FBPPrefs.shared setBool:sender.on forKey:sender.accessibilityIdentifier];
    // Its look needs glass to be on at all.
    if (sender.on && [sender.accessibilityIdentifier isEqualToString:FBPWallLS] && !FBPEnabled(FBPWallGlass)) {
        [FBPPrefs.shared setBool:YES forKey:FBPWallGlass];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.3 * NSEC_PER_SEC)),dispatch_get_main_queue(),^{ [self.tableView reloadData]; });
    }
    [FBPPrefs.shared commit];
    FBPStyleSettingsTable(self.tableView);
    [self updatePreview];
}
- (void)changeDim:(UISlider *)slider {
    [FBPPrefs.shared setDouble:slider.value forKey:FBPWallDim];
    [FBPWallpaper refresh];
}
- (void)saveDim:(UISlider *)slider { [FBPPrefs.shared commit]; }

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES];
    if (path.section == 2) {
        UIView *from = [tableView cellForRowAtIndexPath:path] ?: self.view;
        if (path.row == 0) [self chooseInk:from];
        else if (path.row == 1) [self chooseTitle];
        else if (path.row == 2) [self chooseStyle:from];
        else if (path.row == 3) [self chooseColours:from];
        return;
    }
    if (path.section || _busy) return;
    if (path.row == 3) {
        [FBPWallpaper removeMedia];
        [tableView reloadData];
        [self updatePreview];
    } else if (path.row == 0) {
        PHPickerConfiguration *options = [PHPickerConfiguration new];
        options.selectionLimit = 1;
        options.filter = [PHPickerFilter anyFilterMatchingSubfilters:@[PHPickerFilter.imagesFilter,PHPickerFilter.videosFilter]];
        PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:options];
        picker.delegate = self;
        [self presentViewController:picker animated:YES completion:nil];
    }
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    NSItemProvider *provider = results.firstObject.itemProvider;
    [picker dismissViewControllerAnimated:YES completion:^{
        if (!provider) return;
        self->_busy = YES;
        [self.tableView reloadData];
        BOOL movie = [provider hasItemConformingToTypeIdentifier:UTTypeMovie.identifier];
        NSString *type = movie ? UTTypeMovie.identifier : UTTypeImage.identifier;
        [provider loadFileRepresentationForTypeIdentifier:type completionHandler:^(NSURL *url, NSError *error) {
            [FBPWallpaper installURL:url video:movie completion:^(BOOL success) {
                self->_busy = NO;
                [self.tableView reloadData];
                [self updatePreview];
                if (!success && self.view.window) {
                    UIAlertController *alert = [UIAlertController alertControllerWithTitle:FBPL(@"wall.error")
                        message:FBPL(@"wall.retry") preferredStyle:UIAlertControllerStyleAlert];
                    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
                    [self presentViewController:alert animated:YES completion:nil];
                }
            }];
        }];
    }];
}
@end
