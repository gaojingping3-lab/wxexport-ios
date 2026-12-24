#import "WXContactListViewController.h"
#import "WXDatabaseManager.h"
#import "WXExportEngine.h"
#import "WXChatPreviewViewController.h"

@interface WXContactListViewController () <UISearchResultsUpdating>
@property (nonatomic, strong) WXAccount *account;
@property (nonatomic, strong) NSArray<WXContact *> *allContacts;
@property (nonatomic, strong) NSArray<WXContact *> *filteredContacts;
@property (nonatomic, strong) UISegmentedControl *filterControl;
@property (nonatomic, strong) UISearchController *searchController;
@property (nonatomic, assign) BOOL isLoading;
@end

@implementation WXContactListViewController

- (instancetype)initWithAccount:(WXAccount *)account {
    self = [super initWithStyle:UITableViewStyleInsetGrouped];
    if (self) {
        _account = account;
        _allContacts = @[];
        _filteredContacts = @[];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = [self.account displayTitle];
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;

    self.searchController = [[UISearchController alloc] initWithSearchResultsController:nil];
    self.searchController.searchResultsUpdater = self;
    self.searchController.obscuresBackgroundDuringPresentation = NO;
    self.searchController.searchBar.placeholder = @"搜索备注、昵称或微信号";
    self.navigationItem.searchController = self.searchController;
    self.navigationItem.hidesSearchBarWhenScrolling = NO;
    self.definesPresentationContext = YES;

    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"导出通讯录"
                                                                              style:UIBarButtonItemStylePlain
                                                                             target:self
                                                                             action:@selector(exportContactsTapped)];

    UIView *headerWrap = [[UIView alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, 48)];
    headerWrap.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    self.filterControl = [[UISegmentedControl alloc] initWithItems:@[@"有记录", @"当前好友", @"含已删", @"群聊"]];
    self.filterControl.selectedSegmentIndex = 0;
    self.filterControl.translatesAutoresizingMaskIntoConstraints = NO;
    [self.filterControl addTarget:self action:@selector(applyFilters) forControlEvents:UIControlEventValueChanged];
    [headerWrap addSubview:self.filterControl];
    [NSLayoutConstraint activateConstraints:@[
        [self.filterControl.leadingAnchor constraintEqualToAnchor:headerWrap.leadingAnchor constant:16],
        [self.filterControl.trailingAnchor constraintEqualToAnchor:headerWrap.trailingAnchor constant:-16],
        [self.filterControl.centerYAnchor constraintEqualToAnchor:headerWrap.centerYAnchor]
    ]];
    self.tableView.tableHeaderView = headerWrap;

    [self loadContacts];
}

- (void)loadContacts {
    self.isLoading = YES;
    UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    [spinner startAnimating];
    self.tableView.backgroundView = spinner;

    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSError *err = nil;
        NSArray<WXContact *> *list = [[WXDatabaseManager sharedManager] loadContactsForAccount:self.account error:&err];
        dispatch_async(dispatch_get_main_queue(), ^{
            self.isLoading = NO;
            self.tableView.backgroundView = nil;
            self.allContacts = list ?: @[];
            [self applyFilters];
            if (err) {
                [self showAlertTitle:@"读取失败" message:err.localizedDescription];
            }
        });
    });
}

- (void)applyFilters {
    NSInteger seg = self.filterControl.selectedSegmentIndex;
    NSString *kw = [self.searchController.searchBar.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSMutableArray<WXContact *> *res = [NSMutableArray array];

    for (WXContact *c in self.allContacts) {
        BOOL matchSeg = NO;
        if (seg == 0) {
            matchSeg = (c.messageCount > 0);
        } else if (seg == 1) {
            matchSeg = (c.category == WXContactCategoryFriend || c.category == WXContactCategoryOpenIM);
        } else if (seg == 2) {
            matchSeg = (c.category == WXContactCategoryFriend || c.category == WXContactCategoryDeleted || c.category == WXContactCategoryOpenIM);
        } else if (seg == 3) {
            matchSeg = (c.category == WXContactCategoryGroup);
        }
        if (!matchSeg) continue;

        if (kw.length > 0) {
            BOOL hit = ([c.remark localizedCaseInsensitiveContainsString:kw] ||
                        [c.nickname localizedCaseInsensitiveContainsString:kw] ||
                        [c.alias localizedCaseInsensitiveContainsString:kw] ||
                        [c.userName localizedCaseInsensitiveContainsString:kw]);
            if (!hit) continue;
        }
        [res addObject:c];
    }

    self.filteredContacts = [res copy];
    [self.tableView reloadData];
}

- (void)updateSearchResultsForSearchController:(UISearchController *)searchController {
    [self applyFilters];
}

- (void)exportContactsTapped {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"导出好友通讯录"
                                                                   message:@"将生成纯文本 UTF-8 文件并调用系统分享保存"
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    [sheet addAction:[UIAlertAction actionWithTitle:@"仅导出当前好友（含企业微信）" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [self runExportContactsIncludeDeleted:NO];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"导出全部（含已删除/旧联系人）" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [self runExportContactsIncludeDeleted:YES];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.barButtonItem = self.navigationItem.rightBarButtonItem;
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)runExportContactsIncludeDeleted:(BOOL)includeDeleted {
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSError *err = nil;
        NSURL *fileURL = [WXExportEngine exportContacts:self.allContacts
                                             forAccount:self.account
                                         includeDeleted:includeDeleted
                                                  error:&err];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!fileURL) {
                [self showAlertTitle:@"导出失败" message:(err.localizedDescription ?: @"未知错误")];
                return;
            }
            UIActivityViewController *avc = [[UIActivityViewController alloc] initWithActivityItems:@[fileURL] applicationActivities:nil];
            avc.popoverPresentationController.barButtonItem = self.navigationItem.rightBarButtonItem;
            [self presentViewController:avc animated:YES completion:nil];
        });
    });
}

- (void)showAlertTitle:(NSString *)title message:(NSString *)msg {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title message:msg preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

#pragma mark - UITableViewDataSource

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.filteredContacts.count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return [NSString stringWithFormat:@"共 %lu 条结果", (unsigned long)self.filteredContacts.count];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cellID = @"WXContactCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cellID];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cellID];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.textLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
        cell.detailTextLabel.font = [UIFont systemFontOfSize:12];
        cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
    }

    WXContact *c = self.filteredContacts[indexPath.row];
    NSString *tag = @"";
    if (c.category == WXContactCategoryDeleted) tag = @" [已删]";
    else if (c.category == WXContactCategoryGroup) tag = @" [群聊]";
    else if (c.category == WXContactCategoryOpenIM) tag = @" [企微]";

    cell.textLabel.text = [NSString stringWithFormat:@"%@%@", [c displayName], tag];
    if (c.messageCount > 0) {
        cell.detailTextLabel.text = [NSString stringWithFormat:@"微信号：%@  ·  %ld 条本地消息", [c wechatIDDisplay], (long)c.messageCount];
    } else {
        cell.detailTextLabel.text = [NSString stringWithFormat:@"微信号：%@  ·  无本地聊天记录", [c wechatIDDisplay]];
    }
    return cell;
}

#pragma mark - UITableViewDelegate

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    WXContact *c = self.filteredContacts[indexPath.row];
    WXChatPreviewViewController *vc = [[WXChatPreviewViewController alloc] initWithContact:c account:self.account];
    [self.navigationController pushViewController:vc animated:YES];
}

@end
