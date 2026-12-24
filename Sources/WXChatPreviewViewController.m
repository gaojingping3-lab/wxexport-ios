#import "WXChatPreviewViewController.h"
#import "WXDatabaseManager.h"
#import "WXExportEngine.h"

@interface WXChatPreviewViewController ()
@property (nonatomic, strong) WXContact *contact;
@property (nonatomic, strong) WXAccount *account;
@property (nonatomic, strong) UITextView *previewTextView;
@property (nonatomic, strong) UIButton *exportButton;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@end

@implementation WXChatPreviewViewController

- (instancetype)initWithContact:(WXContact *)contact account:(WXAccount *)account {
    self = [super init];
    if (self) {
        _contact = contact;
        _account = account;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor systemBackgroundColor];
    self.title = [self.contact displayName];
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;

    UILabel *infoLabel = [[UILabel alloc] init];
    infoLabel.translatesAutoresizingMaskIntoConstraints = NO;
    infoLabel.numberOfLines = 0;
    infoLabel.font = [UIFont systemFontOfSize:13];
    infoLabel.textColor = [UIColor secondaryLabelColor];

    NSDateFormatter *df = [[NSDateFormatter alloc] init];
    df.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:8 * 3600];
    df.dateFormat = @"yyyy-MM-dd";
    NSString *rangeStr = (self.contact.minTimestamp > 0 && self.contact.maxTimestamp > 0)
        ? [NSString stringWithFormat:@"%@ ～ %@",
           [df stringFromDate:[NSDate dateWithTimeIntervalSince1970:self.contact.minTimestamp]],
           [df stringFromDate:[NSDate dateWithTimeIntervalSince1970:self.contact.maxTimestamp]]]
        : @"无本地记录";

    infoLabel.text = [NSString stringWithFormat:@"微信号：%@\n消息总数：%ld 条  |  时间范围：%@",
                      [self.contact wechatIDDisplay],
                      (long)self.contact.messageCount,
                      rangeStr];

    self.previewTextView = [[UITextView alloc] init];
    self.previewTextView.translatesAutoresizingMaskIntoConstraints = NO;
    self.previewTextView.editable = NO;
    self.previewTextView.font = [UIFont monospacedSystemFontOfSize:12.5 weight:UIFontWeightRegular];
    self.previewTextView.backgroundColor = [UIColor secondarySystemBackgroundColor];
    self.previewTextView.layer.cornerRadius = 10;
    self.previewTextView.textContainerInset = UIEdgeInsetsMake(12, 10, 12, 10);
    self.previewTextView.text = self.contact.messageCount > 0 ? @"正在加载最近 30 条消息预览..." : @"该联系人在本地数据库中没有聊天记录。";

    self.exportButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.exportButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.exportButton setTitle:(self.contact.messageCount > 0 ? @"导出完整 TXT 聊天记录" : @"无聊天记录可导出")
                       forState:UIControlStateNormal];
    self.exportButton.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    self.exportButton.backgroundColor = self.contact.messageCount > 0 ? [UIColor systemBlueColor] : [UIColor systemGray4Color];
    [self.exportButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.exportButton.layer.cornerRadius = 12;
    self.exportButton.enabled = (self.contact.messageCount > 0);
    [self.exportButton addTarget:self action:@selector(exportChatTapped) forControlEvents:UIControlEventTouchUpInside];

    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    self.spinner.translatesAutoresizingMaskIntoConstraints = NO;
    self.spinner.hidesWhenStopped = YES;

    [self.view addSubview:infoLabel];
    [self.view addSubview:self.previewTextView];
    [self.view addSubview:self.exportButton];
    [self.view addSubview:self.spinner];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [infoLabel.topAnchor constraintEqualToAnchor:safe.topAnchor constant:12],
        [infoLabel.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16],
        [infoLabel.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16],

        [self.previewTextView.topAnchor constraintEqualToAnchor:infoLabel.bottomAnchor constant:10],
        [self.previewTextView.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16],
        [self.previewTextView.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16],
        [self.previewTextView.bottomAnchor constraintEqualToAnchor:self.exportButton.topAnchor constant:-14],

        [self.exportButton.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16],
        [self.exportButton.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16],
        [self.exportButton.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-16],
        [self.exportButton.heightAnchor constraintEqualToConstant:50],

        [self.spinner.centerXAnchor constraintEqualToAnchor:self.exportButton.centerXAnchor],
        [self.spinner.centerYAnchor constraintEqualToAnchor:self.exportButton.centerYAnchor]
    ]];

    if (self.contact.messageCount > 0) {
        [self loadPreview];
    }
}

- (void)loadPreview {
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSArray<NSString *> *lines = [[WXDatabaseManager sharedManager] previewRecentMessagesForContact:self.contact
                                                                                              inAccount:self.account
                                                                                                  limit:30];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (lines.count > 0) {
                self.previewTextView.text = [NSString stringWithFormat:@"—— 最近 %lu 条预览 ——\n\n%@",
                                             (unsigned long)lines.count,
                                             [lines componentsJoinedByString:@"\n"]];
            } else {
                self.previewTextView.text = @"未能读取到消息预览。";
            }
        });
    });
}

- (void)exportChatTapped {
    self.exportButton.enabled = NO;
    [self.exportButton setTitle:@"" forState:UIControlStateNormal];
    [self.spinner startAnimating];

    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSError *err = nil;
        NSURL *fileURL = [WXExportEngine exportChatForContact:self.contact inAccount:self.account error:&err];
        dispatch_async(dispatch_get_main_queue(), ^{
            [self.spinner stopAnimating];
            self.exportButton.enabled = YES;
            [self.exportButton setTitle:@"导出完整 TXT 聊天记录" forState:UIControlStateNormal];

            if (!fileURL) {
                UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"导出失败"
                                                                            message:(err.localizedDescription ?: @"未知错误")
                                                                     preferredStyle:UIAlertControllerStyleAlert];
                [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
                [self presentViewController:ac animated:YES completion:nil];
                return;
            }

            UIActivityViewController *avc = [[UIActivityViewController alloc] initWithActivityItems:@[fileURL] applicationActivities:nil];
            avc.popoverPresentationController.sourceView = self.exportButton;
            avc.popoverPresentationController.sourceRect = self.exportButton.bounds;
            [self presentViewController:avc animated:YES completion:nil];
        });
    });
}

@end
