#import "FBPWallpaper.h"
#import "FBPPrefs.h"
#import "FBPResources.h"
#import <PhotosUI/PhotosUI.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

@interface FBPWallpaperController () <PHPickerViewControllerDelegate>
@end

@implementation FBPWallpaperController {
    FBPWallpaper *_preview;
    UIView *_header, *_glass;
    UILabel *_title;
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
    _title = [UILabel new];
    _title.text = @"Facebook PV";
    _title.font = [UIFont systemFontOfSize:21 weight:UIFontWeightBold];
    _title.textColor = UIColor.labelColor;
    _title.textAlignment = NSTextAlignmentCenter;
    _title.autoresizingMask = UIViewAutoresizingFlexibleWidth;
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
    _title.frame = _glass.frame;
    [_preview activate];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 2; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section ? 3 : 4;
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return FBPL(section ? @"wall.glass.note" : @"wall.note");
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    NSInteger i = path.section ? path.row + 4 : path.row;
    NSArray *labels = @[@"wall.choose",@"wall.enable",@"wall.dim",@"wall.delete",@"wall.glass",@"wall.cards",@"wall.readable"];
    NSArray *symbols = @[@"photo.on.rectangle.angled",@"photo",@"circle.lefthalf.filled",@"trash",@"square.stack.3d.up",@"rectangle.stack",@"textformat.size"];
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
        toggle.accessibilityIdentifier = i == 1 ? FBPWallEnabled : (i == 4 ? FBPWallGlass : (i == 5 ? FBPWallCards : FBPWallContrast));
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

- (void)toggle:(UISwitch *)sender {
    [FBPPrefs.shared setBool:sender.on forKey:sender.accessibilityIdentifier];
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
