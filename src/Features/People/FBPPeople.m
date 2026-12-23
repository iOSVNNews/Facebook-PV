#import "FBPPeople.h"
#import "FBPPeopleScan.h"
#import "FBPResources.h"
#import "FBPToast.h"
#import "FBPWallpaper.h"
#import <objc/message.h>

extern id FBPCurrentSession(void);

static void look(UITableViewController *page, NSString *title) {
    page.title = title;
    page.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    page.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    page.view.tintColor = FBPTintColor();
    page.tableView.backgroundColor = FBPPanelColor();
}
static UITableViewCell *rowIn(UITableView *table) {
    UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:@"row"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"row"];
    cell.backgroundColor = FBPCardColor();
    cell.textLabel.font = FBPFont(18,UIFontWeightSemibold); cell.textLabel.textColor = UIColor.labelColor; cell.textLabel.numberOfLines = 2;
    cell.detailTextLabel.font = FBPFont(15,UIFontWeightRegular); cell.detailTextLabel.textColor = UIColor.secondaryLabelColor; cell.detailTextLabel.numberOfLines = 0;
    cell.accessoryType = UITableViewCellAccessoryNone; cell.accessoryView = nil; cell.imageView.image = nil;
    return cell;
}
static NSString *day(NSDate *date) {
    static NSDateFormatter *f;
    if (!f) { f = [NSDateFormatter new]; f.dateStyle = NSDateFormatterMediumStyle; f.timeStyle = NSDateFormatterShortStyle; }
    return [f stringFromDate:date];
}

@interface FBPPeopleListController : UITableViewController <UISearchResultsUpdating>
@end
@implementation FBPPeopleListController {
    NSArray<FBPPerson *> *_all, *_shown;
    NSString *_note, *_name;
}
- (instancetype)initWithPeople:(NSArray<FBPPerson *> *)people title:(NSString *)title note:(NSString *)note {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) { _all = _shown = people; _name = title; _note = note; }
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    look(self,_name);
    self.tableView.rowHeight = UITableViewAutomaticDimension; self.tableView.estimatedRowHeight = 60;
    UISearchController *search = [[UISearchController alloc] initWithSearchResultsController:nil];
    search.searchResultsUpdater = self;
    search.obscuresBackgroundDuringPresentation = NO;
    search.searchBar.placeholder = FBPL(@"people.search");
    self.navigationItem.searchController = search;
    self.definesPresentationContext = YES;
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; FBPStyleSettingsTable(self.tableView); }
- (void)updateSearchResultsForSearchController:(UISearchController *)search {
    NSString *wish = [search.searchBar.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    _shown = wish.length ? [_all filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(FBPPerson *p, __unused NSDictionary *x) {
        return [p[@"name"] rangeOfString:wish options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch].location != NSNotFound;
    }]] : _all;
    [self.tableView reloadData];
}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return (NSInteger)_shown.count; }
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section { return _note; }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = rowIn(table);
    FBPPerson *p = _shown[path.row];
    cell.textLabel.text = [p[@"name"] length] ? p[@"name"] : p[@"id"];
    cell.detailTextLabel.text = p[@"date"] ? [NSString stringWithFormat:FBPL(@"people.missedon"),day(p[@"date"])] : nil;
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return cell;
}
- (void)tableView:(UITableView *)table willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)path { FBPStyleSettingsRow(cell); }
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    NSURL *url = [NSURL URLWithString:[@"fb://profile/" stringByAppendingString:_shown[path.row][@"id"]]];
    if (!url) return;
    self.navigationItem.searchController.active = NO;
    [self.navigationController dismissViewControllerAnimated:YES completion:^{ [UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil]; }];
}
@end

@implementation FBPPeopleController {
    FBPPeopleStore *_store;
    NSString *_account;
    id _session;
}
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
+ (NSArray<NSArray<NSString *> *> *)groups {
    return @[@[@"notback",@"person.crop.circle.badge.questionmark"],@[@"fans",@"heart.circle"],@[@"mutual",@"arrow.left.arrow.right.circle"],@[@"former",@"person.crop.circle.badge.minus"]];
}
- (void)viewDidLoad {
    [super viewDidLoad];
    look(self,FBPL(@"row.people.title"));
    self.tableView.rowHeight = UITableViewAutomaticDimension; self.tableView.estimatedRowHeight = 72;
    _session = FBPCurrentSession();
    SEL own = NSSelectorFromString(@"loggedInAccountID");
    id account = [_session respondsToSelector:own] ? ((id (*)(id,SEL))objc_msgSend)(_session,own) : nil;
    _account = [account isKindOfClass:NSString.class] ? account : nil;
    _store = [[FBPPeopleStore alloc] initWithAccount:_account];
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; FBPStyleSettingsTable(self.tableView); [self.tableView reloadData]; }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return _store.date ? 3 : 2; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return section == 1 ? 4 : 1; }
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section { 
    if (section == 0) return FBPL(@"people.note");
    if (section != 1) return nil;
    NSString *note = FBPL(@"people.friends.note");
    return _store.unsure ? [note stringByAppendingFormat:@"\n\n%@",[NSString stringWithFormat:FBPL(@"people.unsure"),(long)_store.unsure]] : note;
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = rowIn(table);
    if (path.section == 0) {
        cell.textLabel.text = FBPL(_store.date ? @"people.again" : @"people.start");
        cell.detailTextLabel.text = !_store ? FBPL(@"people.fail.session") : _store.date ? [NSString stringWithFormat:FBPL(@"people.last"),day(_store.date)] : FBPL(@"people.first");
        cell.imageView.image = [UIImage fbp_symbolNamed:@"arrow.triangle.2.circlepath.circle.fill" size:24];
        return cell;
    }
    if (path.section == 2) { cell.textLabel.text = FBPL(@"people.erase"); cell.textLabel.textColor = UIColor.systemRedColor; cell.detailTextLabel.text = nil; return cell; }
    NSArray<NSString *> *group = self.class.groups[path.row];
    NSArray *people = [_store group:group[0]];
    cell.textLabel.text = FBPL(([NSString stringWithFormat:@"people.%@.title",group[0]]));
    cell.detailTextLabel.text = FBPL(([NSString stringWithFormat:@"people.%@.desc",group[0]]));
    if ([group[0] isEqualToString:@"fans"] && _store.inPart) cell.detailTextLabel.text = [NSString stringWithFormat:FBPL(@"people.fans.part"),(long)[_store list:@"followers"].count];
    cell.imageView.image = [UIImage fbp_symbolNamed:group[1] size:24];
    UILabel *count = [UILabel new];
    count.text = people ? [NSString stringWithFormat:@"%lu",(unsigned long)people.count] : @"–";
    count.font = FBPFont(20,UIFontWeightBold); count.textColor = people.count ? FBPTintColor() : UIColor.secondaryLabelColor;
    [count sizeToFit];
    cell.accessoryView = count;
    return cell;
}
- (void)tableView:(UITableView *)table willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)path { FBPStyleSettingsRow(cell); }
- (void)scan {
    __weak FBPPeopleController *weak = self;
    FBPPeopleScanController *scan = [[FBPPeopleScanController alloc] initWithStore:_store account:_account session:_session done:^(NSString *report, BOOL whole) {
        [weak.tableView reloadData];
        [FBPToastManager.shared showMessage:report success:whole];
    }];
    scan.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:scan animated:YES completion:nil];
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    if (!_store) { [FBPToastManager.shared showMessage:FBPL(@"people.fail.session") success:NO]; return; }
    if (path.section == 1) {
        NSString *group = self.class.groups[path.row][0];
        NSArray *people = [_store group:group];
        if (!people.count) { [FBPToastManager.shared showMessage:FBPL(people ? @"people.none" : [group isEqualToString:@"former"] ? @"people.former.wait" : _store.inPart ? @"people.many" : @"people.first") success:people != nil]; return; }
        [self.navigationController pushViewController:[[FBPPeopleListController alloc] initWithPeople:people title:FBPL(([NSString stringWithFormat:@"people.%@.title",group])) note:FBPL(([NSString stringWithFormat:@"people.%@.desc",group]))] animated:YES];
        return;
    }
    NSString *title = nil, *message = nil, *yes = nil;
    double ago = _store.date ? -_store.date.timeIntervalSinceNow : 1e9;
    if (path.section == 2) { title = FBPL(@"people.erase"); message = FBPL(@"people.erase.ask"); yes = FBPL(@"people.erase.yes"); }
    else if (ago < 15 * 60) { title = FBPL(@"people.soon"); message = FBPL(@"people.soon.ask"); yes = FBPL(@"people.soon.yes"); }
    else { [self scan]; return; }
    UIAlertController *ask = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [ask addAction:[UIAlertAction actionWithTitle:FBPL(@"common.cancel") style:UIAlertActionStyleCancel handler:nil]];
    [ask addAction:[UIAlertAction actionWithTitle:yes style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *x) {
        if (path.section == 2) { [self->_store erase]; [self.tableView reloadData]; } else [self scan];
    }]];
    [self presentViewController:ask animated:YES completion:nil];
}
@end
