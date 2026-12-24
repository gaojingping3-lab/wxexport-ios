#import <Foundation/Foundation.h>
#import "WXModels.h"

@interface WXDatabaseManager : NSObject

+ (instancetype)sharedManager;

/// Scans /var/mobile/Containers/Data/Application for WeChat containers and all local account folders.
- (NSArray<WXAccount *> *)scanLocalWeChatAccountsWithError:(NSError **)error;

/// Loads all contacts (friends, deleted/former, groups, OpenIM) and cross-references message_*.sqlite counts.
- (NSArray<WXContact *> *)loadContactsForAccount:(WXAccount *)account error:(NSError **)error;

/// Returns the latest N formatted lines for on-screen preview before exporting.
- (NSArray<NSString *> *)previewRecentMessagesForContact:(WXContact *)contact
                                               inAccount:(WXAccount *)account
                                                   limit:(NSInteger)limit;

/// Utility: MD5 hex digest of a UTF-8 string.
+ (NSString *)md5HexString:(NSString *)input;

/// Utility: Parse protobuf length-delimited UTF-8 fields from dbContactRemark blob.
+ (NSDictionary<NSNumber *, NSString *> *)parseProtobufStrings:(NSData *)data;

@end
