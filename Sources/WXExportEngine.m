#import "WXExportEngine.h"
#import "WXDatabaseManager.h"
#import <sqlite3.h>

@interface WXDatabaseManager (InternalExportHelpers)
+ (sqlite3 *)openReadOnlySQLiteAtPath:(NSString *)path;
+ (sqlite3_stmt *)prepareChatQueryForDB:(sqlite3 *)mdb table:(NSString *)tbl orderClause:(NSString *)orderClause;
+ (NSString *)formatMessageType:(NSInteger)mtype text:(NSString *)msgText compressType:(NSInteger)ct;
@end

@implementation WXExportEngine

+ (NSString *)sanitizeFileName:(NSString *)raw {
    if (raw.length == 0) return @"export";
    NSCharacterSet *illegal = [NSCharacterSet characterSetWithCharactersInString:@"/\\:?%*|\"<>\n\r"];
    NSArray *parts = [raw componentsSeparatedByCharactersInSet:illegal];
    NSString *joined = [parts componentsJoinedByString:@"_"];
    if (joined.length > 48) {
        joined = [joined substringToIndex:48];
    }
    return joined.length > 0 ? joined : @"export";
}

+ (nullable NSURL *)exportContacts:(NSArray<WXContact *> *)contacts
                        forAccount:(WXAccount *)account
                    includeDeleted:(BOOL)includeDeleted
                             error:(NSError **)error {
    NSMutableArray<WXContact *> *friends = [NSMutableArray array];
    NSMutableArray<WXContact *> *deleted = [NSMutableArray array];
    NSMutableArray<WXContact *> *openIM = [NSMutableArray array];

    for (WXContact *c in contacts) {
        if (c.category == WXContactCategoryFriend) {
            [friends addObject:c];
        } else if (c.category == WXContactCategoryDeleted && includeDeleted) {
            [deleted addObject:c];
        } else if (c.category == WXContactCategoryOpenIM) {
            [openIM addObject:c];
        }
    }

    NSComparator sortByRemark = ^NSComparisonResult(WXContact *a, WXContact *b) {
        BOOL aR = a.remark.length > 0;
        BOOL bR = b.remark.length > 0;
        if (aR != bR) return aR ? NSOrderedAscending : NSOrderedDescending;
        return [[a displayName] localizedCaseInsensitiveCompare:[b displayName]];
    };
    [friends sortUsingComparator:sortByRemark];
    [deleted sortUsingComparator:sortByRemark];
    [openIM sortUsingComparator:sortByRemark];

    NSMutableString *out = [NSMutableString string];
    [out appendString:@"========================================\n"];
    [out appendString:@"微信好友通讯录导出 (WXExport 本地只读)\n"];
    [out appendFormat:@"所属账号：%@\n", [account displayTitle]];
    [out appendFormat:@"当前普通好友：%lu 位\n", (unsigned long)friends.count];
    if (includeDeleted) {
        [out appendFormat:@"已删/曾经联系：%lu 位\n", (unsigned long)deleted.count];
    }
    if (openIM.count > 0) {
        [out appendFormat:@"企业微信联系人：%lu 位\n", (unsigned long)openIM.count];
    }
    [out appendString:@"========================================\n\n"];

    NSInteger idx = 1;
    for (WXContact *c in friends) {
        NSString *r = c.remark.length > 0 ? c.remark : @"无";
        NSString *n = c.nickname.length > 0 ? c.nickname : @"无";
        NSString *wx = c.alias.length > 0 ? c.alias : [NSString stringWithFormat:@"%@（未设置自定义微信号）", c.userName ?: @""];
        [out appendFormat:@"%03ld. 备注：%@ | 昵称：%@ | 微信号：%@\n", (long)idx++, r, n, wx];
    }

    if (includeDeleted && deleted.count > 0) {
        [out appendString:@"\n========================================\n"];
        [out appendFormat:@"已删/曾经联系（%lu 位）\n", (unsigned long)deleted.count];
        [out appendString:@"========================================\n\n"];
        idx = 1;
        for (WXContact *c in deleted) {
            NSString *r = c.remark.length > 0 ? c.remark : @"无";
            NSString *n = c.nickname.length > 0 ? c.nickname : @"无";
            NSString *wx = c.alias.length > 0 ? c.alias : [NSString stringWithFormat:@"%@（未设置自定义微信号）", c.userName ?: @""];
            [out appendFormat:@"%03ld. 备注：%@ | 昵称：%@ | 微信号：%@\n", (long)idx++, r, n, wx];
        }
    }

    if (openIM.count > 0) {
        [out appendString:@"\n========================================\n"];
        [out appendFormat:@"企业微信联系人（%lu 位）\n", (unsigned long)openIM.count];
        [out appendString:@"========================================\n\n"];
        idx = 1;
        for (WXContact *c in openIM) {
            NSString *r = c.remark.length > 0 ? c.remark : @"无";
            NSString *n = c.nickname.length > 0 ? c.nickname : @"无";
            [out appendFormat:@"%03ld. 备注：%@ | 昵称：%@ | ID：%@\n", (long)idx++, r, n, c.userName ?: @""];
        }
    }

    NSUInteger prefixLen = MIN((NSUInteger)8, account.folderHash.length);
    NSString *fallbackTag = prefixLen > 0 ? [account.folderHash substringToIndex:prefixLen] : @"account";
    NSString *acctTag = [self sanitizeFileName:(account.resolvedWeChatID.length > 0 ? account.resolvedWeChatID : fallbackTag)];
    NSString *fname = [NSString stringWithFormat:@"微信好友通讯录_%@.txt", acctTag];
    NSString *outPath = [NSTemporaryDirectory() stringByAppendingPathComponent:fname];

    BOOL ok = [out writeToFile:outPath atomically:YES encoding:NSUTF8StringEncoding error:error];
    return ok ? [NSURL fileURLWithPath:outPath] : nil;
}

+ (nullable NSURL *)exportChatForContact:(WXContact *)contact
                               inAccount:(WXAccount *)account
                                   error:(NSError **)error {
    if (contact.messageDBPath.length == 0 || contact.md5Hash.length != 32) {
        if (error) {
            *error = [NSError errorWithDomain:@"com.axs.wxexport"
                                         code:2001
                                     userInfo:@{NSLocalizedDescriptionKey: @"该联系人本地没有聊天记录数据库"}];
        }
        return nil;
    }

    sqlite3 *mdb = [WXDatabaseManager openReadOnlySQLiteAtPath:contact.messageDBPath];
    if (!mdb) {
        if (error) {
            *error = [NSError errorWithDomain:@"com.axs.wxexport"
                                         code:2002
                                     userInfo:@{NSLocalizedDescriptionKey: @"无法以只读模式打开聊天记录数据库"}];
        }
        return nil;
    }

    NSString *peerName = [contact displayName];
    NSString *fname = [NSString stringWithFormat:@"%@_聊天记录.txt", [self sanitizeFileName:peerName]];
    NSString *outPath = [NSTemporaryDirectory() stringByAppendingPathComponent:fname];

    [[NSFileManager defaultManager] createFileAtPath:outPath contents:nil attributes:nil];
    NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:outPath];
    if (!fh) {
        sqlite3_close(mdb);
        if (error) {
            *error = [NSError errorWithDomain:@"com.axs.wxexport"
                                         code:2003
                                     userInfo:@{NSLocalizedDescriptionKey: @"无法创建导出文件"}];
        }
        return nil;
    }

    NSTimeZone *bjTZ = [NSTimeZone timeZoneForSecondsFromGMT:8 * 3600];
    NSDateFormatter *fullDF = [[NSDateFormatter alloc] init];
    fullDF.timeZone = bjTZ;
    fullDF.dateFormat = @"yyyy-MM-dd HH:mm:ss";

    NSDateFormatter *dateDF = [[NSDateFormatter alloc] init];
    dateDF.timeZone = bjTZ;
    dateDF.dateFormat = @"yyyy-MM-dd";

    NSString *firstStr = contact.minTimestamp > 0 ? [fullDF stringFromDate:[NSDate dateWithTimeIntervalSince1970:contact.minTimestamp]] : @"未知";
    NSString *lastStr = contact.maxTimestamp > 0 ? [fullDF stringFromDate:[NSDate dateWithTimeIntervalSince1970:contact.maxTimestamp]] : @"未知";

    NSMutableString *header = [NSMutableString string];
    [header appendString:@"========================================\n"];
    [header appendFormat:@"微信聊天记录导出：%@\n", peerName];
    [header appendFormat:@"微信号：%@\n", [contact wechatIDDisplay]];
    [header appendFormat:@"时间范围：%@ ～ %@ (北京时间)\n", firstStr, lastStr];
    [header appendFormat:@"消息总数：%ld 条\n", (long)contact.messageCount];
    [header appendString:@"========================================\n\n"];
    [fh writeData:[header dataUsingEncoding:NSUTF8StringEncoding]];

    NSString *tbl = [NSString stringWithFormat:@"Chat_%@", contact.md5Hash];
    sqlite3_stmt *stmt = [WXDatabaseManager prepareChatQueryForDB:mdb table:tbl orderClause:@"ORDER BY CreateTime ASC, MesLocalID ASC"];
    if (stmt) {
        NSString *currentDate = nil;
        NSMutableString *chunk = [NSMutableString stringWithCapacity:32768];
        while (sqlite3_step(stmt) == SQLITE_ROW) {
            @autoreleasepool {
                double ts = sqlite3_column_double(stmt, 0);
                NSInteger des = sqlite3_column_int(stmt, 1);
                NSInteger mtype = sqlite3_column_int(stmt, 2);
                NSInteger ct = sqlite3_column_int(stmt, 4);

                NSString *msgText = nil;
                if (ct == 0 && sqlite3_column_type(stmt, 3) == SQLITE_TEXT) {
                    const unsigned char *raw = sqlite3_column_text(stmt, 3);
                    if (raw) msgText = [NSString stringWithUTF8String:(const char *)raw];
                }

                NSDate *d = [NSDate dateWithTimeIntervalSince1970:ts];
                NSString *dateStr = [dateDF stringFromDate:d];
                NSString *timeStr = [fullDF stringFromDate:d];

                if (![dateStr isEqualToString:currentDate]) {
                    if (currentDate != nil) [chunk appendString:@"\n"];
                    [chunk appendFormat:@"---------- %@ ----------\n", dateStr];
                    currentDate = dateStr;
                }

                NSString *content = [WXDatabaseManager formatMessageType:mtype text:msgText compressType:ct];
                if (mtype == 10000 || mtype == 10002) {
                    [chunk appendFormat:@"[%@] %@\n", timeStr, content];
                } else {
                    NSString *sender = (des == 0) ? @"我" : peerName;
                    [chunk appendFormat:@"[%@] %@: %@\n", timeStr, sender, content];
                }

                if (chunk.length >= 32768) {
                    [fh writeData:[chunk dataUsingEncoding:NSUTF8StringEncoding]];
                    [chunk setString:@""];
                }
            }
        }
        if (chunk.length > 0) {
            [fh writeData:[chunk dataUsingEncoding:NSUTF8StringEncoding]];
        }
        sqlite3_finalize(stmt);
    }

    [fh closeFile];
    sqlite3_close(mdb);
    return [NSURL fileURLWithPath:outPath];
}

@end
