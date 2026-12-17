//
//  FootChatLockStatusManager.m
//  QXQ
//
//  Created by Loooooo on 10/8/23.
//

#import "FootChatLockStatusManager.h"


#define kNormalKey  UNString(@"kLockStatusData%@", [NSUserDefaults.standardUserDefaults stringForKey:@"savedUserId"])

@implementation FootChatLockStatusManager

+ (instancetype)main {
    static dispatch_once_t once;
    static FootChatLockStatusManager *instance;
    dispatch_once(&once, ^{
        instance = [[FootChatLockStatusManager alloc] init];
    }); return instance;
}


/**
 写入信息
 */
- (void)writeLockInfo:(id)dic {
    if (dic == nil) {
        return;
    }
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:kNormalKey];
//    NSData *data = [NSKeyedArchiver archivedDataWithRootObject:dic requiringSecureCoding:YES error:nil];
    NSData *data = [NSKeyedArchiver archivedDataWithRootObject:dic];
    [[NSUserDefaults standardUserDefaults] setObject:data forKey:kNormalKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
    self.lockStatus = [LockStatus mj_objectWithKeyValues:dic];
//    NSLog(@"backgroundTime====%lld",self.lockStatus.backgroundTime);
}
/**
 修改信息
 @param value  信息数值
 @param key 个人信息的Key
 */
- (void)reWriteLockInfo:(id)value ForKey:(NSString *)key {
    NSData *obj = [[NSUserDefaults standardUserDefaults] objectForKey:kNormalKey];
//    NSDictionary *dic = [NSKeyedUnarchiver unarchivedObjectOfClass:[NSDictionary class] fromData:obj error:nil];
    NSDictionary *dic = [NSKeyedUnarchiver unarchiveObjectWithData:obj];
    NSMutableDictionary *dict = [NSMutableDictionary dictionaryWithDictionary:dic];
    [dict setValue:value forKey:key];
    [self writeLockInfo:dict];
}

/**
 清除与用户信息
 */
- (void)cleanLockInfo {
    //清除单例
    self.lockStatus = [[LockStatus alloc] init];
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:kNormalKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}


#pragma mark -- setting and getting

- (LockStatus *)lockStatus {
    if (!_lockStatus) {
        NSData *obj = [[NSUserDefaults standardUserDefaults] objectForKey:kNormalKey];
//        NSDictionary *dic = [NSKeyedUnarchiver unarchivedObjectOfClass:NSDictionary.class fromData:obj error:nil];
        NSDictionary *dic = [NSKeyedUnarchiver unarchiveObjectWithData:obj];
        _lockStatus = [LockStatus mj_objectWithKeyValues:dic];
    }return _lockStatus;
}


/**
 获取信息数据
 */
- (void)getLockStatusData:(GetLockStatusBlock)block {
    WS(weakself)
    [AppService.sharedAppService requestUrl:@"/device_lock/get_info" params:@{} success:^(NSDictionary * _Nonnull dict) {
        // 2026-11-11 result 为 null/字符串时下标和 count 会崩（登录、注册都会调用）。
        id lockResult = dict[@"result"];
        NSDictionary *result = [lockResult isKindOfClass:[NSDictionary class]] ? lockResult : nil;
        NSString *status = result[@"status"];
        if (result != nil && result.count) {
            [weakself writeLockInfo:result];
        }
        if (block) {
            block((status.integerValue == 1 ? YES : NO));
        }
    } error:^(int errCode, NSString * _Nonnull message) {
        if (block) {
            block(NO);
        }
    }];
}




@end

@implementation LockStatus

- (instancetype)init {
    self = [super init];
    if (self) {
        self.backgroundTime = 0;
    }
    return self;
}

@end
