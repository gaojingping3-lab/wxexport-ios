#import "WXAccountListViewController.h"
#import "WXDatabaseManager.h"
#import "WXContactListViewController.h"

@interface WXAccountListViewController ()
@property (nonatomic, strong) NSArray<WXAccount *> *accounts;
@property (nonatomic, copy, nullable) NSString *errorMessage;
@property (nonatomic, strong) NSDateFormatter *dateFormatter;
@end

@implementation WXAccountListViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"WXExport";
    self.accounts = @[];

    self.dateFormatter = [[NSDateFormatter alloc] init];
    self.dateFormatter.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:8 * 3600];
    self.dateFormatter.dateFormat = @"yyyy-MM-dd HH:mm";

    UIRefreshControl *rc = [[UIRefreshControl alloc] init];
    [rc addTarget:self action:@selector(reloadAccounts) forControlEvents:UIControlEventValueChanged];
    self.refreshControl = rc;

    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh
                                                                                           target:self
                                                                                           action:@selector(reloadAccounts)];
    [self reloadAccounts];
}

- (void)reloadAccounts {
    if (!self.refreshControl.isRefreshing) {
        [self.refreshControl beginRefreshing];
    }
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSError *err = nil;
        NSArray<WXAccount *> *found = [[WXDatabaseManager sharedManager] scanLocalWeChatAccountsWithError:&err];
        dispatch_async(dispatch_get_main_queue(), ^{
            self.accounts = found ?: @[];
            self.errorMessage = err.localizedDescription;
            [self.refreshControl endRefreshing];
            [self.tableView reloadData];
        });
    });
}

#pragma mark - UITableViewDataSource

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 1;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return @"本机微信账号（纯本地只读 · 零注入 · 不联网）";
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (self.errorMessage.length > 0) {
        return self.errorMessage;
    }
    if (self.accounts.count == 0) {
        return @"未扫描到本机微信账号数据，下拉可重新扫描。";
    }
    return @"包括已退出或无法登录的老号，只要本地数据库文件仍在均可只读导出，不会修改任何微信原文件。";
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.accounts.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cellID = @"WXAccountCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cellID];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cellID];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.textLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
        cell.detailTextLabel.font = [UIFont systemFontOfSize:13];
        cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
        cell.detailTextLabel.numberOfLines = 2;
    }

    WXAccount *acct = self.accounts[indexPath.row];
    cell.textLabel.text = [acct displayTitle];
    NSString *modStr = acct.lastModifiedDate ? [self.dateFormatter stringFromDate:acct.lastModifiedDate] : @"未知";
    cell.detailTextLabel.text = [NSString stringWithFormat:@"好友 %ld · 已删/旧联 %ld · 群 %ld · 数据库 %@\n最近更新：%@",
                                 (long)acct.friendCount,
                                 (long)acct.deletedCount,
                                 (long)acct.groupCount,
                                 [acct formattedDBSize],
                                 modStr];
    return cell;
}

#pragma mark - UITableViewDelegate

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    WXAccount *acct = self.accounts[indexPath.row];
    WXContactListViewController *vc = [[WXContactListViewController alloc] initWithAccount:acct];
    [self.navigationController pushViewController:vc animated:YES];
}

@end
