#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, WXContactCategory) {
    WXContactCategoryFriend = 0,
    WXContactCategoryDeleted = 1,
    WXContactCategoryGroup = 2,
    WXContactCategoryOpenIM = 3
};

@interface WXContact : NSObject
@property (nonatomic, copy) NSString *userName;
@property (nonatomic, copy) NSString *md5Hash;
@property (nonatomic, copy) NSString *nickname;
@property (nonatomic, copy) NSString *alias;
@property (nonatomic, copy) NSString *remark;
@property (nonatomic, assign) NSInteger contactType;
@property (nonatomic, assign) WXContactCategory category;

@property (nonatomic, assign) NSInteger messageCount;
@property (nonatomic, assign) NSTimeInterval minTimestamp;
@property (nonatomic, assign) NSTimeInterval maxTimestamp;
@property (nonatomic, copy, nullable) NSString *messageDBPath;

- (NSString *)displayName;
- (NSString *)wechatIDDisplay;
@end

@interface WXAccount : NSObject
@property (nonatomic, copy) NSString *folderHash;
@property (nonatomic, copy) NSString *accountPath;
@property (nonatomic, copy) NSString *dbDirectoryPath;
@property (nonatomic, copy) NSString *containerLabel;
@property (nonatomic, copy, nullable) NSString *resolvedWeChatID;
@property (nonatomic, copy, nullable) NSString *resolvedNickname;
@property (nonatomic, strong, nullable) NSDate *lastModifiedDate;
@property (nonatomic, assign) unsigned long long totalDBSizeBytes;
@property (nonatomic, assign) NSInteger friendCount;
@property (nonatomic, assign) NSInteger deletedCount;
@property (nonatomic, assign) NSInteger groupCount;
@property (nonatomic, assign) NSInteger openIMCount;
@property (nonatomic, assign) NSInteger chatTableCount;

- (NSString *)displayTitle;
- (NSString *)formattedDBSize;
@end

NS_ASSUME_NONNULL_END
