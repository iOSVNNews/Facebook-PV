// Ready-made replies. They stand in the menu of a text field, under "Câu mẫu": one is put in where
// the cursor is, and the person sends it. Nothing is sent by itself.
#import "FBPExtras.h"
#import "FBPPrefs.h"
#import "FBPResources.h"
#import "FBPWallpaper.h"

NSArray<NSString *> *FBPPhrases(void) {
    static NSString *lastKept; static NSArray *last;
    NSString *kept = [FBPPrefs.shared stringForKey:FBPKeyPhrases] ?: @"";
    if ([kept isEqual:lastKept]) return last;
    id read = kept.length ? [NSJSONSerialization JSONObjectWithData:[kept dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil] : nil;
    NSMutableArray *list = [NSMutableArray array];
    if ([read isKindOfClass:NSArray.class]) for (id one in read) if ([one isKindOfClass:NSString.class] && [one length]) [list addObject:one];
    // A few to begin with. Who deletes them all has an empty list, which is something else than none.
    if (!kept.length) [list addObjectsFromArray:[FBPL(@"phrases.samples") componentsSeparatedByString:@"|"]];
    lastKept = [kept copy]; last = [list copy];
    return last;
}

@interface FBPPhrasePage : UIViewController
@property(nonatomic,copy) NSString *phrase;
@property(nonatomic,copy) void (^done)(NSString *text);
@end
@implementation FBPPhrasePage {
    UITextView *_text;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = FBPL(_phrase ? @"phrases.edit" : @"phrases.add");
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.view.backgroundColor = FBPPanelColor(); self.view.tintColor = FBPTintColor();
    _text = [UITextView new];
    _text.text = _phrase; _text.font = FBPFont(20,UIFontWeightRegular); _text.textColor = UIColor.whiteColor;
    _text.backgroundColor = FBPCardColor(); _text.layer.cornerRadius = 18; _text.textContainerInset = UIEdgeInsetsMake(14,12,14,12);
    _text.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_text];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[[_text.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:18],[_text.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-18],
        [_text.topAnchor constraintEqualToAnchor:safe.topAnchor constant:16],[_text.heightAnchor constraintEqualToConstant:220]]];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemSave target:self action:@selector(finish)];
}
- (void)viewDidAppear:(BOOL)animated { [super viewDidAppear:animated]; [_text becomeFirstResponder]; }
- (void)finish {
    NSString *text = [_text.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (text.length > 1000) text = [text substringWithRange:[text rangeOfComposedCharacterSequencesForRange:NSMakeRange(0,1000)]];
    if (text.length && _done) _done(text);
    [self.navigationController popViewControllerAnimated:YES];
}
@end

@implementation FBPPhrasesController {
    NSMutableArray<NSString *> *_list;
}
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad];
    _list = [FBPPhrases() mutableCopy];
    self.title = FBPL(@"row.phrases.title");
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.view.tintColor = FBPTintColor();
    self.tableView.backgroundColor = FBPPanelColor();
    self.tableView.rowHeight = UITableViewAutomaticDimension; self.tableView.estimatedRowHeight = 60;
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; FBPStyleSettingsTable(self.tableView); }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return 2; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return section ? (NSInteger)_list.count : 1; }
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section { return section ? nil : FBPL(@"phrases.note"); }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:@"phrase"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"phrase"];
    cell.backgroundColor = FBPCardColor();
    cell.textLabel.font = FBPFont(18,path.section ? UIFontWeightRegular : UIFontWeightSemibold); cell.textLabel.textColor = UIColor.labelColor; cell.textLabel.numberOfLines = 3;
    cell.textLabel.text = path.section ? _list[path.row] : FBPL(@"phrases.add");
    cell.imageView.image = [UIImage fbp_symbolNamed:path.section ? @"text.bubble" : @"plus.circle.fill" size:22];
    cell.imageView.tintColor = path.section ? UIColor.secondaryLabelColor : FBPTintColor();
    return cell;
}
- (void)tableView:(UITableView *)table willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)path { FBPStyleSettingsRow(cell); }
- (void)keep {
    NSData *data = [NSJSONSerialization dataWithJSONObject:_list options:0 error:nil];
    [FBPPrefs.shared setString:data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil forKey:FBPKeyPhrases];
    [FBPPrefs.shared commit];
    [self.tableView reloadData];
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    if (!path.section && _list.count >= 30) return;
    FBPPhrasePage *page = [FBPPhrasePage new];
    NSInteger row = path.section ? path.row : -1;
    page.phrase = row < 0 ? nil : _list[row];
    __weak FBPPhrasesController *weak = self;
    page.done = ^(NSString *text) {
        FBPPhrasesController *here = weak;
        if (!here) return;
        if (row < 0) [here->_list insertObject:text atIndex:0]; else if (row < (NSInteger)here->_list.count) here->_list[row] = text;
        [here keep];
    };
    [self.navigationController pushViewController:page animated:YES];
}
- (BOOL)tableView:(UITableView *)table canEditRowAtIndexPath:(NSIndexPath *)path { return path.section == 1; }
- (void)tableView:(UITableView *)table commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)path {
    if (style != UITableViewCellEditingStyleDelete || !path.section) return;
    [_list removeObjectAtIndex:path.row];
    [self keep];
}
@end
