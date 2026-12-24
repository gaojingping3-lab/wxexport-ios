#import "WXDatabaseManager.h"
#import <sqlite3.h>
#import <CommonCrypto/CommonDigest.h>

@implementation WXDatabaseManager

+ (instancetype)sharedManager {
    static WXDatabaseManager *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[WXDatabaseManager alloc] init];
    });
    return instance;
}

+ (NSString *)md5HexString:(NSString *)input {
    if (input.length == 0) return @"";
    const char *cStr = [input UTF8String];
    unsigned char digest[CC_MD5_DIGEST_LENGTH];
    CC_MD5(cStr, (CC_LONG)strlen(cStr), digest);
    NSMutableString *output = [NSMutableString stringWithCapacity:CC_MD5_DIGEST_LENGTH * 2];
    for (int i = 0; i < CC_MD5_DIGEST_LENGTH; i++) {
        [output appendFormat:@"%02x", digest[i]];
    }
    return [output copy];
}

+ (NSDictionary<NSNumber *, NSString *> *)parseProtobufStrings:(NSData *)data {
    if (!data || data.length == 0) return @{};
    const uint8_t *bytes = (const uint8_t *)data.bytes;
    NSUInteger n = data.length;
    NSUInteger i = 0;
    NSMutableDictionary<NSNumber *, NSString *> *fields = [NSMutableDictionary dictionary];

    while (i < n) {
        uint64_t key = 0;
        int shift = 0;
        while (i < n) {
            uint8_t b = bytes[i++];
            key |= ((uint64_t)(b & 0x7F)) << shift;
            if ((b & 0x80) == 0) break;
            shift += 7;
            if (shift > 63) break;
        }
        NSInteger fnum = (NSInteger)(key >> 3);
        NSInteger wtype = (NSInteger)(key & 0x07);

        if (wtype == 0) {
            while (i < n && (bytes[i] & 0x80)) i++;
            if (i < n) i++;
        } else if (wtype == 2) {
            uint64_t length = 0;
            shift = 0;
            while (i < n) {
                uint8_t b = bytes[i++];
                length |= ((uint64_t)(b & 0x7F)) << shift;
                if ((b & 0x80) == 0) break;
                shift += 7;
                if (shift > 63) break;
            }
            if (i + length > n) break;
            if (length > 0 && !fields[@(fnum)]) {
                NSString *str = [[NSString alloc] initWithBytes:(bytes + i)
                                                         length:(NSUInteger)length
                                                       encoding:NSUTF8StringEncoding];
                if (str) {
                    fields[@(fnum)] = str;
                }
            }
            i += (NSUInteger)length;
        } else if (wtype == 1) {
            i += 8;
        } else if (wtype == 5) {
            i += 4;
        } else {
            break;
        }
    }
    return [fields copy];
}

+ (NSSet<NSString *> *)systemAccountUserNames {
    static NSSet<NSString *> *set = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        set = [NSSet setWithArray:@[
            @"schedule_message", @"filehelper", @"weixin", @"fmessage", @"medianote",
            @"floatbottle", @"qmessage", @"qqmail", @"tmessage", @"newsapp", @"mphelper",
            @"brandsessionholder", @"notifymessage", @"weixinguanhaozhushou", @"feedsapp",
            @"masssendapp", @"blogapp", @"voiceinputapp", @"iwatchholder",
            @"brandsessionholder_weapp", @"fav_weapp_messages", @"opencustomerservicemsg",
            @"chatroom_session_box", @"brandservicesessionholder",
            @"band_ecs_notification_messages", @"notification_messages", @"wechat",
            @"officialaccounts", @"qqfriend", @"lbsapp", @"shakeapp", @"voipapp",
            @"readerapp", @"facebookapp", @"linkedinplugin", @"qbrand", @"weixinreminder",
            @"appbrandcustomerservicemsg", @"exmail_tool", @"meishiapp"
        ]];
    });
    return set;
}

+ (BOOL)isHex32AccountFolder:(NSString *)name {
    if (name.length != 32) return NO;
    if ([name isEqualToString:@"00000000000000000000000000000000"]) return NO;
    NSCharacterSet *nonHex = [[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF"] invertedSet];
    return [name rangeOfCharacterFromSet:nonHex].location == NSNotFound;
}

+ (BOOL)verifySQLiteReadable:(sqlite3 *)db {
    if (!db) return NO;
    sqlite3_stmt *stmt = NULL;
    BOOL ok = NO;
    if (sqlite3_prepare_v2(db, "SELECT 1 FROM sqlite_master LIMIT 1", -1, &stmt, NULL) == SQLITE_OK) {
        int rc = sqlite3_step(stmt);
        ok = (rc == SQLITE_ROW || rc == SQLITE_DONE);
        sqlite3_finalize(stmt);
    }
    return ok;
}

+ (sqlite3 *)openReadOnlySQLiteAtPath:(NSString *)path {
    sqlite3 *db = NULL;
    if (sqlite3_open_v2(path.UTF8String, &db, SQLITE_OPEN_READONLY, NULL) == SQLITE_OK) {
        sqlite3_busy_timeout(db, 3000);
        if ([self verifySQLiteReadable:db]) {
            return db;
        }
        sqlite3_close(db);
        db = NULL;
    } else if (db) {
        sqlite3_close(db);
        db = NULL;
    }

    // Fallback to immutable URI mode when WAL/SHM is locked or read-only
    NSString *encoded = [path stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLPathAllowedCharacterSet]];
    NSString *uri = [NSString stringWithFormat:@"file:%@?mode=ro&immutable=1", encoded ?: path];
    if (sqlite3_open_v2(uri.UTF8String, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, NULL) == SQLITE_OK) {
        sqlite3_busy_timeout(db, 3000);
        if ([self verifySQLiteReadable:db]) {
            return db;
        }
        sqlite3_close(db);
        db = NULL;
    } else if (db) {
        sqlite3_close(db);
        db = NULL;
    }
    return NULL;
}

+ (sqlite3_stmt *)prepareChatQueryForDB:(sqlite3 *)mdb table:(NSString *)tbl orderClause:(NSString *)orderClause {
    NSString *sqlWithCT = [NSString stringWithFormat:
                           @"SELECT CreateTime, Des, Type, Message, WCDB_CT_Message FROM \"%@\" %@",
                           tbl, orderClause];
    sqlite3_stmt *stmt = NULL;
    if (sqlite3_prepare_v2(mdb, sqlWithCT.UTF8String, -1, &stmt, NULL) == SQLITE_OK) {
        return stmt;
    }
    // Fallback for older MM.sqlite schemas without WCDB_CT_Message column
    NSString *sqlLegacy = [NSString stringWithFormat:
                           @"SELECT CreateTime, Des, Type, Message, 0 FROM \"%@\" %@",
                           tbl, orderClause];
    if (sqlite3_prepare_v2(mdb, sqlLegacy.UTF8String, -1, &stmt, NULL) == SQLITE_OK) {
        return stmt;
    }
    return NULL;
}

- (NSArray<NSDictionary *> *)findWeChatDocumentsDirectories {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *appsRoot = @"/var/mobile/Containers/Data/Application";
    NSArray<NSString *> *uuids = [fm contentsOfDirectoryAtPath:appsRoot error:nil];
    NSMutableArray<NSDictionary *> *results = [NSMutableArray array];

    for (NSString *uuid in uuids) {
        NSString *containerPath = [appsRoot stringByAppendingPathComponent:uuid];
        NSString *metaPath = [containerPath stringByAppendingPathComponent:@".com.apple.mobile_container_manager.metadata.plist"];
        NSString *bundleID = nil;
        if ([fm fileExistsAtPath:metaPath]) {
            NSDictionary *meta = [NSDictionary dictionaryWithContentsOfFile:metaPath];
            bundleID = meta[@"MCMMetadataIdentifier"];
        }
        NSString *docsPath = [containerPath stringByAppendingPathComponent:@"Documents"];
        BOOL isWeChat = NO;
        if ([bundleID isKindOfClass:[NSString class]]) {
            if ([bundleID isEqualToString:@"com.tencent.xin"] || [bundleID hasPrefix:@"com.tencent.xin."]) {
                isWeChat = YES;
            }
        }
        if (!isWeChat) {
            NSString *loginDat = [docsPath stringByAppendingPathComponent:@"LoginInfo2.dat"];
            NSString *localDat = [docsPath stringByAppendingPathComponent:@"LocalInfo.data"];
            if ([fm fileExistsAtPath:loginDat] && [fm fileExistsAtPath:localDat]) {
                isWeChat = YES;
            }
        }
        if (isWeChat) {
            [results addObject:@{
                @"docsPath": docsPath,
                @"label": (bundleID.length > 0 ? bundleID : @"微信容器")
            }];
        }
    }
    return [results copy];
}

- (NSArray<WXAccount *> *)scanLocalWeChatAccountsWithError:(NSError **)error {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray<NSDictionary *> *containers = [self findWeChatDocumentsDirectories];
    if (containers.count == 0) {
        if (error) {
            *error = [NSError errorWithDomain:@"com.axs.wxexport"
                                         code:1001
                                     userInfo:@{NSLocalizedDescriptionKey: @"未找到微信数据目录，请确认应用具备沙盒外只读权限且本机已安装微信。"}];
        }
        return @[];
    }

    NSMutableArray<WXAccount *> *accounts = [NSMutableArray array];
    NSMutableDictionary<NSString *, NSDictionary *> *crossAccountProfiles = [NSMutableDictionary dictionary];

    for (NSDictionary *entry in containers) {
        NSString *docsPath = entry[@"docsPath"];
        NSString *label = entry[@"label"];
        NSArray<NSString *> *subitems = [fm contentsOfDirectoryAtPath:docsPath error:nil];

        for (NSString *sub in subitems) {
            if (![[self class] isHex32AccountFolder:sub]) continue;
            NSString *acctPath = [docsPath stringByAppendingPathComponent:sub];
            NSString *dbDir = [acctPath stringByAppendingPathComponent:@"DB"];
            NSString *contactDB = [dbDir stringByAppendingPathComponent:@"WCDB_Contact.sqlite"];
            if (![fm fileExistsAtPath:contactDB]) continue;

            WXAccount *acct = [[WXAccount alloc] init];
            acct.folderHash = [sub lowercaseString];
            acct.accountPath = acctPath;
            acct.dbDirectoryPath = dbDir;
            acct.containerLabel = label;

            NSArray<NSString *> *dbFiles = [fm contentsOfDirectoryAtPath:dbDir error:nil];
            unsigned long long totalBytes = 0;
            NSDate *latestDate = nil;
            for (NSString *f in dbFiles) {
                if (![f hasSuffix:@".sqlite"]) continue;
                NSString *full = [dbDir stringByAppendingPathComponent:f];
                NSDictionary *attrs = [fm attributesOfItemAtPath:full error:nil];
                totalBytes += [attrs fileSize];
                NSDate *mod = [attrs fileModificationDate];
                if (mod && (!latestDate || [mod compare:latestDate] == NSOrderedDescending)) {
                    latestDate = mod;
                }
            }
            acct.totalDBSizeBytes = totalBytes;
            acct.lastModifiedDate = latestDate;

            sqlite3 *cdb = [[self class] openReadOnlySQLiteAtPath:contactDB];
            if (cdb) {
                NSSet *sysSet = [[self class] systemAccountUserNames];
                sqlite3_stmt *stmt = NULL;
                if (sqlite3_prepare_v2(cdb, "SELECT userName, type, dbContactRemark FROM Friend", -1, &stmt, NULL) == SQLITE_OK) {
                    NSInteger fCount = 0, dCount = 0, gCount = 0;
                    while (sqlite3_step(stmt) == SQLITE_ROW) {
                        const unsigned char *uText = sqlite3_column_text(stmt, 0);
                        if (!uText) continue;
                        NSString *uname = [NSString stringWithUTF8String:(const char *)uText];
                        NSInteger ctype = sqlite3_column_int(stmt, 1);
                        if (uname.length == 0 || [uname hasPrefix:@"gh_"] || [sysSet containsObject:uname] || [uname hasSuffix:@"@app"] || [uname hasPrefix:@"fake_"]) {
                            continue;
                        }
                        NSString *md5 = [[self class] md5HexString:uname];
                        const void *blob = sqlite3_column_blob(stmt, 2);
                        int blobLen = sqlite3_column_bytes(stmt, 2);
                        if (blob && blobLen > 0) {
                            NSDictionary *pb = [[self class] parseProtobufStrings:[NSData dataWithBytes:blob length:(NSUInteger)blobLen]];
                            NSString *nick = pb[@1] ?: @"";
                            NSString *alias = pb[@2] ?: @"";
                            if (nick.length > 0 || alias.length > 0) {
                                crossAccountProfiles[md5] = @{@"nick": nick, @"alias": alias, @"userName": uname};
                            }
                        }
                        if ([uname containsString:@"@chatroom"]) {
                            gCount++;
                        } else if ((ctype & 1) == 1) {
                            fCount++;
                        } else if ((ctype & 2) != 0 || (ctype & 8) != 0) {
                            dCount++;
                        }
                    }
                    sqlite3_finalize(stmt);
                    acct.friendCount = fCount;
                    acct.deletedCount = dCount;
                    acct.groupCount = gCount;
                }
                sqlite3_stmt *ostmt = NULL;
                if (sqlite3_prepare_v2(cdb, "SELECT COUNT(*) FROM OpenIMContact WHERE (type & 1) = 1", -1, &ostmt, NULL) == SQLITE_OK) {
                    if (sqlite3_step(ostmt) == SQLITE_ROW) {
                        acct.openIMCount = sqlite3_column_int(ostmt, 0);
                    }
                    sqlite3_finalize(ostmt);
                }
                sqlite3_close(cdb);
            }

            NSInteger chatCount = 0;
            for (NSString *f in dbFiles) {
                if (!([f hasPrefix:@"message_"] || [f isEqualToString:@"MM.sqlite"]) || ![f hasSuffix:@".sqlite"]) continue;
                sqlite3 *mdb = [[self class] openReadOnlySQLiteAtPath:[dbDir stringByAppendingPathComponent:f]];
                if (!mdb) continue;
                sqlite3_stmt *tstmt = NULL;
                if (sqlite3_prepare_v2(mdb, "SELECT name FROM sqlite_master WHERE type='table' AND name LIKE 'Chat_%'", -1, &tstmt, NULL) == SQLITE_OK) {
                    while (sqlite3_step(tstmt) == SQLITE_ROW) {
                        const unsigned char *tName = sqlite3_column_text(tstmt, 0);
                        if (!tName) continue;
                        NSString *tbl = [NSString stringWithUTF8String:(const char *)tName];
                        if (tbl.length == 37) {
                            chatCount++;
                        }
                    }
                    sqlite3_finalize(tstmt);
                }
                sqlite3_close(mdb);
            }
            acct.chatTableCount = chatCount;
            [accounts addObject:acct];
        }
    }

    for (WXAccount *acct in accounts) {
        NSDictionary *prof = crossAccountProfiles[acct.folderHash];
        if (prof) {
            NSString *alias = prof[@"alias"];
            NSString *uname = prof[@"userName"];
            NSString *nick = prof[@"nick"];
            acct.resolvedWeChatID = alias.length > 0 ? alias : uname;
            acct.resolvedNickname = nick;
        }
    }

    [accounts sortUsingComparator:^NSComparisonResult(WXAccount *a, WXAccount *b) {
        if (a.lastModifiedDate && b.lastModifiedDate) {
            return [b.lastModifiedDate compare:a.lastModifiedDate];
        }
        return [a.folderHash compare:b.folderHash];
    }];

    return [accounts copy];
}

- (NSArray<WXContact *> *)loadContactsForAccount:(WXAccount *)account error:(NSError **)error {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *dbDir = account.dbDirectoryPath;
    NSString *contactDB = [dbDir stringByAppendingPathComponent:@"WCDB_Contact.sqlite"];

    NSMutableDictionary<NSString *, NSDictionary *> *chatStats = [NSMutableDictionary dictionary];
    NSArray<NSString *> *dbFiles = [fm contentsOfDirectoryAtPath:dbDir error:nil];
    for (NSString *f in dbFiles) {
        if (!([f hasPrefix:@"message_"] || [f isEqualToString:@"MM.sqlite"]) || ![f hasSuffix:@".sqlite"]) continue;
        NSString *fullPath = [dbDir stringByAppendingPathComponent:f];
        sqlite3 *mdb = [[self class] openReadOnlySQLiteAtPath:fullPath];
        if (!mdb) continue;

        NSMutableArray<NSString *> *tables = [NSMutableArray array];
        sqlite3_stmt *tstmt = NULL;
        if (sqlite3_prepare_v2(mdb, "SELECT name FROM sqlite_master WHERE type='table' AND name LIKE 'Chat_%'", -1, &tstmt, NULL) == SQLITE_OK) {
            while (sqlite3_step(tstmt) == SQLITE_ROW) {
                const unsigned char *tName = sqlite3_column_text(tstmt, 0);
                if (!tName) continue;
                NSString *tbl = [NSString stringWithUTF8String:(const char *)tName];
                if (tbl.length == 37) {
                    [tables addObject:tbl];
                }
            }
            sqlite3_finalize(tstmt);
        }

        for (NSString *tbl in tables) {
            NSString *sql = [NSString stringWithFormat:@"SELECT COUNT(*), MIN(CreateTime), MAX(CreateTime) FROM \"%@\"", tbl];
            sqlite3_stmt *cstmt = NULL;
            if (sqlite3_prepare_v2(mdb, sql.UTF8String, -1, &cstmt, NULL) == SQLITE_OK) {
                if (sqlite3_step(cstmt) == SQLITE_ROW) {
                    NSInteger cnt = sqlite3_column_int(cstmt, 0);
                    if (cnt > 0) {
                        double minTs = sqlite3_column_double(cstmt, 1);
                        double maxTs = sqlite3_column_double(cstmt, 2);
                        NSString *md5 = [[tbl substringFromIndex:5] lowercaseString];
                        chatStats[md5] = @{
                            @"count": @(cnt),
                            @"minTs": @(minTs),
                            @"maxTs": @(maxTs),
                            @"dbPath": fullPath
                        };
                    }
                }
                sqlite3_finalize(cstmt);
            }
        }
        sqlite3_close(mdb);
    }

    sqlite3 *cdb = [[self class] openReadOnlySQLiteAtPath:contactDB];
    if (!cdb) {
        if (error) {
            *error = [NSError errorWithDomain:@"com.axs.wxexport"
                                         code:1002
                                     userInfo:@{NSLocalizedDescriptionKey: @"无法以只读模式打开 WCDB_Contact.sqlite"}];
        }
        return @[];
    }

    NSSet *sysSet = [[self class] systemAccountUserNames];
    NSMutableArray<WXContact *> *contacts = [NSMutableArray array];
    NSMutableSet<NSString *> *matchedMD5s = [NSMutableSet set];

    sqlite3_stmt *stmt = NULL;
    if (sqlite3_prepare_v2(cdb, "SELECT userName, type, dbContactRemark FROM Friend", -1, &stmt, NULL) == SQLITE_OK) {
        while (sqlite3_step(stmt) == SQLITE_ROW) {
            const unsigned char *uText = sqlite3_column_text(stmt, 0);
            if (!uText) continue;
            NSString *uname = [NSString stringWithUTF8String:(const char *)uText];
            NSInteger ctype = sqlite3_column_int(stmt, 1);
            if (uname.length == 0 || [uname hasPrefix:@"gh_"] || [sysSet containsObject:uname] || [uname hasSuffix:@"@app"] || [uname hasPrefix:@"fake_"]) {
                continue;
            }

            NSString *md5 = [[self class] md5HexString:uname];
            NSDictionary *stat = chatStats[md5];

            WXContactCategory cat;
            if ([uname containsString:@"@chatroom"]) {
                cat = WXContactCategoryGroup;
            } else if ((ctype & 1) == 1) {
                cat = WXContactCategoryFriend;
            } else if ((ctype & 2) != 0 || (ctype & 8) != 0 || stat != nil) {
                cat = WXContactCategoryDeleted;
            } else {
                continue;
            }

            const void *blob = sqlite3_column_blob(stmt, 2);
            int blobLen = sqlite3_column_bytes(stmt, 2);
            NSDictionary *pb = (blob && blobLen > 0) ? [[self class] parseProtobufStrings:[NSData dataWithBytes:blob length:(NSUInteger)blobLen]] : @{};

            WXContact *c = [[WXContact alloc] init];
            c.userName = uname;
            c.md5Hash = md5;
            c.contactType = ctype;
            c.category = cat;
            c.nickname = [(pb[@1] ?: @"") stringByReplacingOccurrencesOfString:@"\n" withString:@" "];
            c.alias = [(pb[@2] ?: @"") stringByReplacingOccurrencesOfString:@"\n" withString:@" "];
            c.remark = [(pb[@3] ?: @"") stringByReplacingOccurrencesOfString:@"\n" withString:@" "];

            if (stat) {
                c.messageCount = [stat[@"count"] integerValue];
                c.minTimestamp = [stat[@"minTs"] doubleValue];
                c.maxTimestamp = [stat[@"maxTs"] doubleValue];
                c.messageDBPath = stat[@"dbPath"];
                [matchedMD5s addObject:md5];
            }
            [contacts addObject:c];
        }
        sqlite3_finalize(stmt);
    }

    sqlite3_stmt *ostmt = NULL;
    if (sqlite3_prepare_v2(cdb, "SELECT userName, type, dbContactRemark FROM OpenIMContact WHERE (type & 1) = 1", -1, &ostmt, NULL) == SQLITE_OK) {
        while (sqlite3_step(ostmt) == SQLITE_ROW) {
            const unsigned char *uText = sqlite3_column_text(ostmt, 0);
            if (!uText) continue;
            NSString *uname = [NSString stringWithUTF8String:(const char *)uText];
            NSInteger ctype = sqlite3_column_int(ostmt, 1);
            const void *blob = sqlite3_column_blob(ostmt, 2);
            int blobLen = sqlite3_column_bytes(ostmt, 2);
            NSDictionary *pb = (blob && blobLen > 0) ? [[self class] parseProtobufStrings:[NSData dataWithBytes:blob length:(NSUInteger)blobLen]] : @{};

            NSString *md5 = [[self class] md5HexString:uname];
            NSDictionary *stat = chatStats[md5];

            WXContact *c = [[WXContact alloc] init];
            c.userName = uname;
            c.md5Hash = md5;
            c.contactType = ctype;
            c.category = WXContactCategoryOpenIM;
            c.nickname = [(pb[@1] ?: @"") stringByReplacingOccurrencesOfString:@"\n" withString:@" "];
            c.alias = @"";
            c.remark = [(pb[@3] ?: @"") stringByReplacingOccurrencesOfString:@"\n" withString:@" "];
            if (stat) {
                c.messageCount = [stat[@"count"] integerValue];
                c.minTimestamp = [stat[@"minTs"] doubleValue];
                c.maxTimestamp = [stat[@"maxTs"] doubleValue];
                c.messageDBPath = stat[@"dbPath"];
                [matchedMD5s addObject:md5];
            }
            [contacts addObject:c];
        }
        sqlite3_finalize(ostmt);
    }

    sqlite3_close(cdb);

    // Include any orphaned local chat tables whose contact row was purged from WCDB_Contact.sqlite
    for (NSString *md5 in chatStats) {
        if ([matchedMD5s containsObject:md5]) continue;
        NSDictionary *stat = chatStats[md5];
        WXContact *c = [[WXContact alloc] init];
        NSString *shortHash = md5.length >= 8 ? [md5 substringToIndex:8] : md5;
        c.userName = [NSString stringWithFormat:@"Chat_%@", shortHash];
        c.md5Hash = md5;
        c.contactType = 0;
        c.category = WXContactCategoryDeleted;
        c.nickname = [NSString stringWithFormat:@"未匹配会话 (%@)", shortHash];
        c.alias = @"";
        c.remark = @"";
        c.messageCount = [stat[@"count"] integerValue];
        c.minTimestamp = [stat[@"minTs"] doubleValue];
        c.maxTimestamp = [stat[@"maxTs"] doubleValue];
        c.messageDBPath = stat[@"dbPath"];
        [contacts addObject:c];
    }

    [contacts sortUsingComparator:^NSComparisonResult(WXContact *a, WXContact *b) {
        if (a.messageCount != b.messageCount) {
            return a.messageCount > b.messageCount ? NSOrderedAscending : NSOrderedDescending;
        }
        BOOL aHasRemark = a.remark.length > 0;
        BOOL bHasRemark = b.remark.length > 0;
        if (aHasRemark != bHasRemark) {
            return aHasRemark ? NSOrderedAscending : NSOrderedDescending;
        }
        return [[a displayName] localizedCaseInsensitiveCompare:[b displayName]];
    }];

    return [contacts copy];
}

+ (NSString *)stripXMLTags:(NSString *)input {
    if (input.length == 0) return @"";
    NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:@"<[^>]+>" options:0 error:nil];
    NSString *cleaned = [regex stringByReplacingMatchesInString:input options:0 range:NSMakeRange(0, input.length) withTemplate:@""];
    return [cleaned stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

+ (NSString *)formatMessageType:(NSInteger)mtype text:(NSString *)msgText compressType:(NSInteger)ct {
    if (ct == 0 && msgText != nil) {
        if (mtype == 1) {
            return msgText;
        } else if (mtype == 10000) {
            NSString *clean = [self stripXMLTags:msgText];
            return clean.length > 0 ? [NSString stringWithFormat:@"[系统消息] %@", clean] : @"[系统消息]";
        } else if (mtype == 10002) {
            NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"<replacemsg><!\\[CDATA\\[(.*?)\\]\\]></replacemsg>"
                                                                                options:NSRegularExpressionDotMatchesLineSeparators
                                                                                  error:nil];
            NSTextCheckingResult *match = [re firstMatchInString:msgText options:0 range:NSMakeRange(0, msgText.length)];
            if (match && match.numberOfRanges > 1) {
                NSString *inner = [msgText substringWithRange:[match rangeAtIndex:1]];
                return [NSString stringWithFormat:@"[系统提示] %@", [self stripXMLTags:inner]];
            }
            return @"[撤回/拍一拍/系统提示]";
        }
    }
    switch (mtype) {
        case 1: return @"[长文本消息（微信本地Zstd压缩）]";
        case 3: return @"[图片]";
        case 34: return @"[语音]";
        case 43: return @"[视频]";
        case 47: return @"[表情]";
        case 49: return @"[引用回复/链接/卡片（微信本地Zstd压缩）]";
        case 50: return @"[语音/视频通话]";
        case 10000: return @"[系统消息]";
        case 10002: return @"[撤回/拍一拍/系统提示]";
        default: return [NSString stringWithFormat:@"[其他消息 Type=%ld]", (long)mtype];
    }
}

- (NSArray<NSString *> *)previewRecentMessagesForContact:(WXContact *)contact
                                               inAccount:(WXAccount *)account
                                                   limit:(NSInteger)limit {
    if (contact.messageDBPath.length == 0 || contact.md5Hash.length != 32) return @[];
    sqlite3 *mdb = [[self class] openReadOnlySQLiteAtPath:contact.messageDBPath];
    if (!mdb) return @[];

    NSString *tbl = [NSString stringWithFormat:@"Chat_%@", contact.md5Hash];
    NSString *orderClause = [NSString stringWithFormat:@"ORDER BY CreateTime DESC, MesLocalID DESC LIMIT %ld", (long)limit];

    NSDateFormatter *df = [[NSDateFormatter alloc] init];
    df.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:8 * 3600];
    df.dateFormat = @"MM-dd HH:mm";

    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    sqlite3_stmt *stmt = [[self class] prepareChatQueryForDB:mdb table:tbl orderClause:orderClause];
    if (stmt) {
        NSString *peerName = [contact displayName];
        while (sqlite3_step(stmt) == SQLITE_ROW) {
            double ts = sqlite3_column_double(stmt, 0);
            NSInteger des = sqlite3_column_int(stmt, 1);
            NSInteger mtype = sqlite3_column_int(stmt, 2);
            NSInteger ct = sqlite3_column_int(stmt, 4);

            NSString *msgText = nil;
            if (ct == 0 && sqlite3_column_type(stmt, 3) == SQLITE_TEXT) {
                const unsigned char *raw = sqlite3_column_text(stmt, 3);
                if (raw) msgText = [NSString stringWithUTF8String:(const char *)raw];
            }

            NSString *timeStr = [df stringFromDate:[NSDate dateWithTimeIntervalSince1970:ts]];
            NSString *content = [[self class] formatMessageType:mtype text:msgText compressType:ct];
            if (mtype == 10000 || mtype == 10002) {
                [lines addObject:[NSString stringWithFormat:@"[%@] %@", timeStr, content]];
            } else {
                NSString *sender = (des == 0) ? @"我" : peerName;
                [lines addObject:[NSString stringWithFormat:@"[%@] %@: %@", timeStr, sender, content]];
            }
        }
        sqlite3_finalize(stmt);
    }
    sqlite3_close(mdb);

    return [[lines reverseObjectEnumerator] allObjects];
}

@end
