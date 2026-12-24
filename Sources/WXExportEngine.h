#import <Foundation/Foundation.h>
#import "WXModels.h"

NS_ASSUME_NONNULL_BEGIN

@interface WXExportEngine : NSObject

/// Exports all contacts (active friends, optionally deleted, plus OpenIM) to a UTF-8 TXT file in temp directory.
+ (nullable NSURL *)exportContacts:(NSArray<WXContact *> *)contacts
                        forAccount:(WXAccount *)account
                    includeDeleted:(BOOL)includeDeleted
                             error:(NSError * _Nullable * _Nullable)error;

/// Exports full chat history for a single contact/group to a UTF-8 TXT file in temp directory.
+ (nullable NSURL *)exportChatForContact:(WXContact *)contact
                               inAccount:(WXAccount *)account
                                   error:(NSError * _Nullable * _Nullable)error;

@end

NS_ASSUME_NONNULL_END
