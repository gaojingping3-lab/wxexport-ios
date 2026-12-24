#import <Foundation/Foundation.h>
#import "WXModels.h"

@interface WXExportEngine : NSObject

/// Exports all contacts (active friends, optionally deleted, plus OpenIM) to a UTF-8 TXT file in temp directory.
+ (nullable NSURL *)exportContacts:(NSArray<WXContact *> *)contacts
                        forAccount:(WXAccount *)account
                    includeDeleted:(BOOL)includeDeleted
                             error:(NSError **)error;

/// Exports full chat history for a single contact/group to a UTF-8 TXT file in temp directory.
+ (nullable NSURL *)exportChatForContact:(WXContact *)contact
                               inAccount:(WXAccount *)account
                                   error:(NSError **)error;

@end
