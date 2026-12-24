#import "WXModels.h"

@implementation WXContact

- (NSString *)displayName {
    if (self.remark.length > 0 && self.nickname.length > 0 && ![self.remark isEqualToString:self.nickname]) {
        return [NSString stringWithFormat:@"%@（%@）", self.remark, self.nickname];
    }
    if (self.remark.length > 0) return self.remark;
    if (self.nickname.length > 0) return self.nickname;
    return self.userName ?: @"未知联系人";
}

- (NSString *)wechatIDDisplay {
    if (self.alias.length > 0) {
        return self.alias;
    }
    return self.userName ?: @"";
}

@end

@implementation WXAccount

- (NSString *)displayTitle {
    if (self.resolvedWeChatID.length > 0 && self.resolvedNickname.length > 0) {
        return [NSString stringWithFormat:@"%@ (%@)", self.resolvedNickname, self.resolvedWeChatID];
    }
    if (self.resolvedWeChatID.length > 0) {
        return self.resolvedWeChatID;
    }
    if (self.resolvedNickname.length > 0) {
        return self.resolvedNickname;
    }
    NSString *shortHash = self.folderHash.length >= 8 ? [self.folderHash substringToIndex:8] : self.folderHash;
    return [NSString stringWithFormat:@"账号 %@", shortHash ?: @""];
}

- (NSString *)formattedDBSize {
    double mb = (double)self.totalDBSizeBytes / (1024.0 * 1024.0);
    if (mb >= 1024.0) {
        return [NSString stringWithFormat:@"%.2f GB", mb / 1024.0];
    }
    return [NSString stringWithFormat:@"%.1f MB", mb];
}

@end
