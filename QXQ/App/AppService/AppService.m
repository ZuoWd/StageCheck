//
//  AppService.m
//  WUHOIBDK
//
//  Created by Heavyrain Lee on 2019/10/22.
//  Copyright © 2019 WildFireChat. All rights reserved.
//

#import "AppService.h"
#import "QXQServiceRegistry.h"
#import <WFChatClient/WFCChatClient.h>
#import "AFNetworking.h"
#import "WFCConfig.h"
#import "PCSessionViewController.h"
#import <WFChatUIKit/WFChatUIKit.h>
#import "SharePredefine.h"
#import <WebKit/WebKit.h>
#import "KeyChainTool.h"
#import <WFChatClient/FootChatClientService.h>
#import <WFChatClient/FootChatSocketService.h>
#import "FootChatUserService.h"
#import "FootChatGroupService.h"
#import "FootChatContactsVC.h"
#import <QXQUIKitExtensions/QXQContactsService.h>
#import "MBProgressHUD.h"
#import "SVProgressHUD.h"
#import <WFChatClient/FootChatConversationStore.h>

@interface FootChatContactsVC (QXQContactsSorting)
+ (NSMutableDictionary *)sortedArrayWithPinYinDic:(NSArray *)userList;
@end

static AppService *sharedSingleton = nil;

// 请求头和 JSON serializer 属于单次请求；仅复用底层 session，避免并发请求互相覆盖 token/hash。
static void QXQPostJSON(AFHTTPSessionManager *manager, NSString *url, id parameters,
                        AFJSONRequestSerializer *serializer,
                        void (^success)(NSURLSessionDataTask *, id),
                        void (^failure)(NSURLSessionDataTask *, NSError *)) {
    NSError *error = nil;
    NSMutableURLRequest *request = [serializer requestWithMethod:@"POST" URLString:url parameters:parameters error:&error];
    if (!request) {
        dispatch_async(dispatch_get_main_queue(), ^{ if (failure) failure(nil, error); });
        return;
    }
    __block __weak NSURLSessionDataTask *weakTask;
    NSURLSessionDataTask *task = [manager dataTaskWithRequest:request uploadProgress:nil downloadProgress:nil completionHandler:^(NSURLResponse *response, id object, NSError *requestError) {
        if (requestError) { if (failure) failure(weakTask, requestError); }
        else if (success) success(weakTask, object);
    }];
    weakTask = task;
    [task resume];
}

// 日志只记录元信息，不遍历大响应，也不输出账号、密码、token 或消息正文。
static void QXQLogHTTPResponse(NSString *url, id response) {
#if DEBUG
    NSDictionary *dict = [response isKindOfClass:NSDictionary.class] ? response : nil;
    id result = dict[@"result"];
    NSString *kind = [result isKindOfClass:NSArray.class] ? @"array" :
                     ([result isKindOfClass:NSDictionary.class] ? @"object" : @"scalar");
    NSUInteger count = ([result isKindOfClass:NSArray.class] || [result isKindOfClass:NSDictionary.class]) ? [result count] : 0;
    NSLog(@"[HTTP] url=%@ code=%@ result=%@ count=%lu", url, dict[@"code"] ?: @"?", kind, (unsigned long)count);
#endif
}

static dispatch_queue_t QXQFriendDecodeQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ queue = dispatch_queue_create("com.qxq.friendDecode", DISPATCH_QUEUE_SERIAL); });
    return queue;
}

static dispatch_queue_t QXQGroupMemberDecodeQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ queue = dispatch_queue_create("com.qxq.groupMemberDecode", DISPATCH_QUEUE_SERIAL); });
    return queue;
}

#define WFC_APPSERVER_COOKIES @"WFC_APPSERVER_COOKIES"
#define WFC_APPSERVER_AUTH_TOKEN  @"WFC_APPSERVER_AUTH_TOKEN"

#define AUTHORIZATION_HEADER @"authToken"

@interface AppService ()
@property (nonatomic, strong) NSMutableDictionary *hashableArrayCache;
@property (nonatomic, strong) NSMutableDictionary *hashableArrayRequests;
@property (nonatomic, strong) NSMutableDictionary *batchGroupMemberCache;
@property (nonatomic, strong) AFHTTPSessionManager *jsonHTTPManager;
@property (nonatomic, copy) NSString *jsonHTTPManagerIdentity;
@end

@implementation AppService 
- (AFHTTPSessionManager *)jsonHTTPManagerForCurrentSession {
    NSString *identity = [NSString stringWithFormat:@"%@|%@|%@|%@", APP_SERVER_ADDRESS,
                          [NSUserDefaults.standardUserDefaults stringForKey:@"savedUserId"] ?: @"",
                          [NSUserDefaults.standardUserDefaults stringForKey:@"savedToken"] ?: @"",
                          [self getAppServiceAuthToken] ?: @""];
    @synchronized (self) {
        if (!self.jsonHTTPManager || ![identity isEqualToString:self.jsonHTTPManagerIdentity]) {
            // 账号/环境变更时退休旧 session，已开始的任务正常收尾，不取消业务请求。
            [self.jsonHTTPManager invalidateSessionCancelingTasks:NO];
            AFHTTPSessionManager *manager = [AFHTTPSessionManager manager];
            manager.responseSerializer.acceptableContentTypes = [NSSet setWithObject:@"application/json"];
            self.jsonHTTPManager = manager;
            self.jsonHTTPManagerIdentity = identity;
        }
        return self.jsonHTTPManager;
    }
}
- (NSString *)hashableArrayKey:(NSString *)path data:(id)data {
    NSData *json = [NSJSONSerialization dataWithJSONObject:data ?: @{} options:NSJSONWritingSortedKeys error:nil];
    return [NSString stringWithFormat:@"%@|%@|%@|%@", APP_SERVER_ADDRESS,
            [[NSUserDefaults standardUserDefaults] stringForKey:@"savedUserId"] ?: @"", path,
            [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding] ?: @""];
}

// 独立保存原始完整快照，避免好友黑名单/系统账号过滤后的 DB 列表被误当成协商基线。
// 2026-11-17 hash 缓存持久化：原来内存缓存随进程退出清空，/friend/list 每次重新启动都会全量下载 36KB（安卓 3KB）。
// 现在 hash 和快照持久化到 NSUserDefaults，重启后仍能发 X-Hash，服务端一致时只回几十字节。
// key 本身已经包含 savedUserId，账号切换天然隔离；退出登录时 clearAppServiceAuthInfos 主动清空。
// 持久化带 2 秒防抖，避免高频写磁盘；1MB 以上的快照跳过持久化（避免 UserDefaults 膨胀），退出进程后下次仍全量拉。

static NSString *const kQXQHashableArrayCacheDefaultsKey = @"QXQ_HASHABLE_ARRAY_CACHE_V1";

- (void)qxq_loadHashableArrayCacheIfNeeded_locked {
    if (self.hashableArrayCache) return;
    self.hashableArrayCache = [NSMutableDictionary dictionary];
    id raw = [[NSUserDefaults standardUserDefaults] objectForKey:kQXQHashableArrayCacheDefaultsKey];
    if (![raw isKindOfClass:NSDictionary.class]) return;
    // 只接收完整可信的条目，异常结构整个忽略（当作首次登录）
    [(NSDictionary *)raw enumerateKeysAndObjectsUsingBlock:^(id key, id entry, BOOL *stop) {
        if (![key isKindOfClass:NSString.class] || ![entry isKindOfClass:NSDictionary.class]) return;
        NSString *hash = entry[@"hash"];
        id result = entry[@"result"];
        if (![hash isKindOfClass:NSString.class] || hash.length == 0) return;
        if (!(result == nil || [result isKindOfClass:NSArray.class] || [result isKindOfClass:NSDictionary.class])) return;
        self.hashableArrayCache[key] = entry;
    }];
}

- (void)qxq_scheduleHashableArrayCachePersist {
    // 2 秒防抖，合并高频写入；主线程取消旧请求再排一次
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(qxq_persistHashableArrayCacheNow) object:nil];
        [self performSelector:@selector(qxq_persistHashableArrayCacheNow) withObject:nil afterDelay:2.0];
    });
}

- (void)qxq_persistHashableArrayCacheNow {
    NSDictionary *snapshot;
    @synchronized (self) { snapshot = [self.hashableArrayCache copy]; }
    if (snapshot == nil) {
        [[NSUserDefaults standardUserDefaults] removeObjectForKey:kQXQHashableArrayCacheDefaultsKey];
        return;
    }
    // NSUserDefaults 不接受非属性列表类型；哪怕有一个无法序列化，整个失败。先做一次最低安全校验。
    @try {
        if (![NSPropertyListSerialization propertyList:snapshot isValidForFormat:NSPropertyListBinaryFormat_v1_0]) {
            return; // 条目里有非 plist 类型（罕见），放弃本次持久化，内存仍可用
        }
    } @catch (__unused NSException *e) { return; }
    [[NSUserDefaults standardUserDefaults] setObject:snapshot forKey:kQXQHashableArrayCacheDefaultsKey];
}

- (void)postHashableArray:(NSString *)path data:(id)data primaryKey:(NSString *)primaryKey
                 success:(void(^)(NSDictionary *))successBlock error:(void(^)(NSError *))errorBlock {
    [self postHashableResult:path data:data primaryKey:primaryKey object:NO success:successBlock error:errorBlock];
}

- (void)postHashableResult:(NSString *)path data:(id)data primaryKey:(NSString *)primaryKey object:(BOOL)objectResult
                  success:(void(^)(NSDictionary *))successBlock error:(void(^)(NSError *))errorBlock {
    NSString *key = [self hashableArrayKey:path data:data];
    NSDictionary *callback = @{@"success": [successBlock copy], @"error": [errorBlock copy]};
    NSDictionary *cached;
    @synchronized (self) {
        // 2026-11-17 懒加载持久化 hash 缓存；第一次调用时从 NSUserDefaults 读回。
        [self qxq_loadHashableArrayCacheIfNeeded_locked];
        if (!self.hashableArrayRequests) self.hashableArrayRequests = [NSMutableDictionary dictionary];
        NSMutableArray *pending = self.hashableArrayRequests[key];
        if (pending) { [pending addObject:callback]; return; }
        self.hashableArrayRequests[key] = [NSMutableArray arrayWithObject:callback];
        cached = self.hashableArrayCache[key];
    }
    NSString *sentHash = cached[@"hash"] ?: @"0";
    NSMutableDictionary *headers = [@{@"X-Hash": sentHash} mutableCopy];
    // 文档未规定主键的列表只做整份 hash 协商，不发送增量游标，避免错误合并。
    if ((objectResult || primaryKey.length > 0) && [cached[@"timestamp"] longLongValue] > 0) headers[@"X-Hash-Timestamp"] = cached[@"timestamp"];
    void (^finish)(NSDictionary *, NSError *) = ^(NSDictionary *response, NSError *error) {
        NSArray *callbacks;
        @synchronized (self) {
            callbacks = [self.hashableArrayRequests[key] copy];
            [self.hashableArrayRequests removeObjectForKey:key];
        }
        for (NSDictionary *entry in callbacks) {
            if (error) { void (^failure)(NSError *) = entry[@"error"]; failure(error); }
            else { void (^completion)(NSDictionary *) = entry[@"success"]; completion(response); }
        }
    };
    [self post:path data:data isLogin:NO headers:headers success:^(NSDictionary *response) {
        NSError *(^invalid)(NSString *) = ^NSError *(NSString *message) {
            return [NSError errorWithDomain:@"FootChatHashNegotiation" code:-2 userInfo:@{NSLocalizedDescriptionKey:message}];
        };
        if (![key isEqualToString:[self hashableArrayKey:path data:data]]) {
            finish(nil, invalid(@"登录状态或服务器已变化")); return;
        }
        if (![response[@"code"] respondsToSelector:@selector(intValue)]) {
            finish(nil, invalid(@"协商响应缺少状态码")); return;
        }
        if ([response[@"code"] intValue] != 0) { finish(response, nil); return; }
        NSString *hash = [response[@"hash"] isKindOfClass:NSString.class] ? response[@"hash"] : nil;
        id result = response[@"result"];
        BOOL hasResult = result && result != NSNull.null;
        BOOL sameHash = cached && [hash isEqualToString:sentHash];
        if ((hasResult && ![result isKindOfClass:objectResult ? NSDictionary.class : NSArray.class]) || (!hasResult && !sameHash)) {
            finish(nil, invalid(@"协商响应缺少完整数据")); return;
        }
        id complete = hasResult ? result : cached[@"result"];
        if (hasResult && !objectResult && primaryKey.length > 0) {
            for (id item in result) {
                if (![item isKindOfClass:NSDictionary.class] || ![item[primaryKey] isKindOfClass:NSString.class] || [item[primaryKey] length] == 0) {
                    finish(nil, invalid(@"协商数据缺少有效主键")); return;
                }
                if ([primaryKey isEqualToString:@"to"] && ![item[@"readTime"] respondsToSelector:@selector(longLongValue)]) {
                    finish(nil, invalid(@"读取状态缺少有效时间")); return;
                }
            }
        }
        if (hasResult && !objectResult && sameHash && headers[@"X-Hash-Timestamp"]) {
            NSMutableArray *merged = [cached[@"result"] mutableCopy];
            NSMutableDictionary *positions = [NSMutableDictionary dictionary];
            [merged enumerateObjectsUsingBlock:^(NSDictionary *item, NSUInteger index, BOOL *stop) { positions[item[primaryKey]] = @(index); }];
            for (NSDictionary *item in result) {
                NSNumber *index = positions[item[primaryKey]];
                if (index) merged[index.unsignedIntegerValue] = item;
                else { positions[item[primaryKey]] = @(merged.count); [merged addObject:item]; }
            }
            complete = merged;
        }
        @synchronized (self) {
            if (hash.length > 0) {
                if (self.hashableArrayCache.count >= 128) [self.hashableArrayCache removeAllObjects];
                id timestamp = response[@"lastRequestTime"];
                self.hashableArrayCache[key] = @{@"result": [complete copy], @"hash": hash,
                    @"timestamp": [timestamp respondsToSelector:@selector(longLongValue)] ? [timestamp description] : @""};
            } else [self.hashableArrayCache removeObjectForKey:key];
        }
        // 2026-11-17 内存缓存变化后异步持久化（防抖 2 秒），重启 App 后 X-Hash 仍可用
        [self qxq_scheduleHashableArrayCachePersist];
        NSMutableDictionary *resolved = [response mutableCopy];
        resolved[@"result"] = complete;
        finish(resolved, nil);
    } error:^(NSError *error) { finish(nil, error); }];
}

+ (AppService *)sharedAppService {
    if (sharedSingleton == nil) {
        @synchronized (self) {
            if (sharedSingleton == nil) {
                sharedSingleton = [[AppService alloc] init];
            }
        }
    }

    return sharedSingleton;
}

- (void)loginWithMobile:(NSString *)mobile verifyCode:(NSString *)verifyCode area:(NSString *)area success:(void(^)(NSString *userId, NSString *token, NSString *websocketToken, BOOL newUser, NSString *resetCode))successBlock error:(void(^)(int errCode, NSString *message))errorBlock {
    int platform = Platform_iOS;
    //如果使用pad端类型，这里平台改成pad类型，另外app_callback.mm文件中把平台也改成ipad，请搜索"iPad"
    //if(当前设备是iPad)
    //platform = Platform_iPad
    WS(weakself)
    NSDictionary *params = @{@"mobile":mobile, @"code":verifyCode, @"area":area, @"clientId":[[FootChatSocketService sharedInstance] getClientId], @"platform":@(platform), @"deviceUId":[KeyChainTool readData:kUUIDStringValue], @"deviceType":UIDevice.currentDevice.name};
    [self post:@"/login" data:params isLogin:YES success:^(NSDictionary *dict) {
        // 2026-11-27 双重验证：1201 时保存挑战供登录页使用，其他结果清空
        [weakself qxq_captureAuthenticatorChallenge:dict];
        if ([dict[@"code"] intValue] == 0) {
            [weakself respone:dict success:^(NSString *userId, NSString *token, NSString *websocketToken, BOOL newUser, NSString *resetCode) {
                if (successBlock) successBlock(userId, token,websocketToken, newUser, resetCode);
            }];
        } else {
            if(errorBlock) errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.description);
    }];
}
- (void)respone:(NSDictionary *)dict success:(void(^)(NSString *userId, NSString *token, NSString *websocketToken, BOOL newUser, NSString *resetCode))successBlock {
    NSString *userId = dict[@"result"][@"userCode"];
    NSString *websocketToken = dict[@"result"][@"websocketToken"];
    NSString *token = dict[@"result"][@"accessToken"];

    BOOL newUser = [dict[@"result"][@"register"] boolValue];
    NSString *resetCode = dict[@"result"][@"resetCode"];
    
    NSString *hasPassword = dict[@"result"][@"hasPassword"];
    [[NSUserDefaults standardUserDefaults] setInteger:hasPassword.integerValue forKey:@"kHasPassword"];
    [[NSUserDefaults standardUserDefaults] setObject:userId forKey:@"savedUserId"];
    [[NSUserDefaults standardUserDefaults] synchronize];
    // 2026-11-17 登录成功后把 IM 用户 ID 挂到 Sentry
    [QXQServiceRegistry updateSentryUserFromCurrentLogin];
    
    NSInteger deviceLockStatus = [dict[@"result"][@"deviceLockStatus"] integerValue];
    [FootChatLockStatusManager.main reWriteLockInfo:@(deviceLockStatus) ForKey:@"status"];
    
    if (successBlock) successBlock(userId, token, websocketToken, newUser, resetCode);
}

- (void)syncConversationSettings:(void(^)(void))successBlock
                            error:(void(^)(int errCode, NSString *message))errorBlock {
    [self post:@"/conversation/setting/query" data:nil isLogin:NO success:^(NSDictionary *dict) {
        NSInteger code = [dict[@"code"] integerValue];
        if (code != 0) {
            if (errorBlock) errorBlock((int)code, dict[@"message"] ?: @"会话设置同步失败");
            return;
        }

        NSDictionary *result = [dict[@"result"] isKindOfClass:NSDictionary.class] ? dict[@"result"] : nil;
        NSArray *friends = [result[@"friends"] isKindOfClass:NSArray.class] ? result[@"friends"] : nil;
        NSArray *groups = [result[@"groups"] isKindOfClass:NSArray.class] ? result[@"groups"] : nil;
        if (!result || !friends || !groups) {
            if (errorBlock) errorBlock(-2, @"会话设置数据格式错误");
            return;
        }

        [[FootChatConversationStore sharedManager] replaceConversationSettingsWithFriends:friends groups:groups];
        if (successBlock) successBlock();
    } error:^(NSError *error) {
        if (errorBlock) errorBlock(-1, error.localizedDescription ?: @"会话设置同步失败");
    }];
}

- (void)updateConversationSetting:(FootChatConversation *)conversation
                               top:(NSNumber *)top
                      disableSound:(NSNumber *)disableSound
                           success:(void(^)(void))successBlock
                             error:(void(^)(int errCode, NSString *message))errorBlock {
    if (!conversation.target.length ||
        (conversation.type != Single_Type && conversation.type != Group_Type) ||
        (!top && !disableSound)) {
        if (errorBlock) errorBlock(-2, @"会话设置参数错误");
        return;
    }

    NSMutableDictionary *item = [NSMutableDictionary dictionary];
    item[conversation.type == Single_Type ? @"userId" : @"gid"] = conversation.target;
    if (top) item[@"top"] = @([top boolValue] ? 1 : 0);
    if (disableSound) item[@"disableSound"] = @([disableSound boolValue] ? 1 : 0);
    NSDictionary *params = conversation.type == Single_Type
        ? @{ @"friends": @[item], @"groups": @[] }
        : @{ @"friends": @[], @"groups": @[item] };

    [self post:@"/conversation/setting/update" data:params isLogin:NO success:^(NSDictionary *dict) {
        NSInteger code = [dict[@"code"] integerValue];
        if (code != 0) {
            if (errorBlock) errorBlock((int)code, dict[@"message"] ?: @"会话设置更新失败");
            return;
        }

        NSDictionary *result = [dict[@"result"] isKindOfClass:NSDictionary.class] ? dict[@"result"] : nil;
        NSString *listKey = conversation.type == Single_Type ? @"friends" : @"groups";
        NSString *identifierKey = conversation.type == Single_Type ? @"userId" : @"gid";
        NSArray *settings = [result[listKey] isKindOfClass:NSArray.class] ? result[listKey] : nil;
        __block NSDictionary *serverSetting = nil;
        [settings enumerateObjectsUsingBlock:^(id obj, NSUInteger idx, BOOL *stop) {
            if (![obj isKindOfClass:NSDictionary.class]) return;
            NSString *target = [obj[identifierKey] isKindOfClass:NSString.class] ? obj[identifierKey] : nil;
            if ([target isEqualToString:conversation.target]) {
                serverSetting = obj;
                *stop = YES;
            }
        }];

        if (serverSetting) {
            // update 已返回该会话的权威完整状态，直接使用服务器 topTime，避免再次全量 query。
            [[FootChatConversationStore sharedManager] applyConversationSettingForType:conversation.type
                                                                                target:conversation.target
                                                                               setting:serverSetting
                                                                             fullState:YES];
            if (successBlock) successBlock();
            return;
        }

        // 兼容尚未升级或异常返回的服务器：先保留用户本次操作，再查询权威快照校准。
        [[FootChatConversationStore sharedManager] applyConversationSettingForType:conversation.type
                                                                            target:conversation.target
                                                                           setting:item
                                                                         fullState:NO];
        if (successBlock) successBlock();
        [self syncConversationSettings:nil error:^(int errCode, NSString *message) {
            NSLog(@"conversation setting update response missing target, refresh failed, code=%d, message=%@",
                  errCode, message);
        }];
    } error:^(NSError *requestError) {
        if (errorBlock) errorBlock(-1, requestError.localizedDescription ?: @"会话设置更新失败");
    }];
}
- (void)loginWithMobile:(NSString *)mobile password:(NSString *)password area:(NSString *)area success:(void(^)(NSString *userId, NSString *token, NSString *websocketToken,BOOL newUser))successBlock error:(void(^)(int errCode, NSString *message))errorBlock {
    int platform = Platform_iOS;
    //如果使用pad端类型，这里平台改成pad类型，另外app_callback.mm文件中把平台也改成ipad，请搜索"iPad"
    //if(当前设备是iPad)
    //platform = Platform_iPad
    WS(weakself)
    NSDictionary *params = @{@"mobile":mobile, @"password":password, @"area":area, @"clientId":[[FootChatSocketService sharedInstance] getClientId],
                             @"platform":@(platform), @"deviceUId":[KeyChainTool readData:kUUIDStringValue], @"deviceType":UIDevice.currentDevice.name};
    [self post:@"/loginPass" data:params isLogin:YES success:^(NSDictionary *dict) {
        // 2026-11-27 双重验证：1201 时保存挑战供登录页使用，其他结果清空
        [weakself qxq_captureAuthenticatorChallenge:dict];
        if ([dict[@"code"] intValue] == 0) {
            [weakself respone:dict success:^(NSString *userId, NSString *token,NSString *websocketToken, BOOL newUser, NSString *resetCode) {
                if (successBlock) successBlock(userId, token,websocketToken, newUser);
            }];
        } else {
            if(errorBlock) errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.description);
    }];
}
/** 邮箱登录方式
 * type 0 密码登录   1 验证码登录
 * pswCode (type=0时)该字段为密码  否则为验证码
 */
- (void)loginWithEmail:(NSString *)email pswCode:(NSString *)pswCode type:(NSInteger)type success:(void(^)(NSString *userId, NSString *token, NSString *websocketToken, BOOL newUser, NSString *resetCode))successBlock error:(void(^)(int errCode, NSString *message))errorBlock {
    WS(weakself)
    NSString *url = @"";
    NSDictionary *params = nil;
    if (type == 0) {
        url = @"/loginPassWithEmail";
        params = @{@"email":email, @"password":pswCode, @"clientId":FootChatSocketService.sharedInstance.getClientId, @"platform":@(Platform_iOS), @"deviceUId":[KeyChainTool readData:kUUIDStringValue], @"deviceType":UIDevice.currentDevice.name};
    }else {
        url = @"/loginWithEmail";
        params = @{@"email":email, @"code":pswCode, @"clientId":FootChatSocketService.sharedInstance.getClientId, @"platform":@(Platform_iOS), @"deviceUId":[KeyChainTool readData:kUUIDStringValue], @"deviceType":UIDevice.currentDevice.name};
    }
    [self post:url data:params isLogin:YES success:^(NSDictionary *dict) {
        // 2026-11-27 双重验证：1201 时保存挑战供登录页使用，其他结果清空
        [weakself qxq_captureAuthenticatorChallenge:dict];
        if ([dict[@"code"] intValue] == 0) {
            [weakself respone:dict success:^(NSString *userId, NSString *token, NSString *websocketToken, BOOL newUser, NSString *resetCode) {
                if (successBlock) successBlock(userId, token,websocketToken, newUser, resetCode);
            }];
        } else {
            if(errorBlock) errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.description);
    }];
}

// 1121
- (void)addAudioHistory:(NSDictionary *)params success:(void(^)(void))successBlock error:(void(^)(int errCode, NSString *message))errorBlock {
    [self post:@"/add_audio_history" data:params isLogin:YES success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            if(errorBlock) errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.description);
    }];
}
- (void)queryAudioHistory:(NSDictionary *)params success:(void(^)(NSDictionary *dict))successBlock error:(void(^)(int errCode, NSString *message))errorBlock {
    [self post:@"/query_audio_history" data:params isLogin:YES success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock(dict);
        } else {
            if(errorBlock) errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.description);
    }];
}
- (void)deleteAudioHistory:(NSDictionary *)params success:(void(^)(NSDictionary *dict))successBlock error:(void(^)(int errCode, NSString *message))errorBlock {
    [self post:@"/delete_audio_history" data:params isLogin:YES success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock(dict);
        } else {
            if(errorBlock) errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.description);
    }];
}
- (void)deleteMessage:(NSDictionary *)params success:(void(^)(NSDictionary *dict))successBlock error:(void(^)(int errCode, NSString *message))errorBlock {
    [self post:@"/delete_message" data:params isLogin:YES success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock(dict);
        } else {
            if(errorBlock) errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.description);
    }];
}

- (void)resetPassword:(NSString *)mobile code:(NSString *)code newPassword:(NSString *)newPassword success:(void(^)(void))successBlock error:(void(^)(int errCode, NSString *message))errorBlock {
    NSDictionary *data;
    if (mobile.length) {
        data = @{@"mobile":mobile, @"resetCode":code, @"newPassword":newPassword};
    } else {
        data = @{@"resetCode":code, @"newPassword":newPassword};
    }
    [self post:@"/reset_pwd" data:data isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            if(errorBlock) errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.description);
    }];
}

- (void)sendLoginCode:(NSDictionary *)params success:(void(^)(void))successBlock error:(void(^)(NSString *message))errorBlock {
    [self post:@"/sendMobileCode" data:params isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            NSString *errorStr = dict[@"message"] ? dict[@"message"] : @"error";
            if(errorBlock) errorBlock(errorStr);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(error.localizedDescription);
    }];
}

- (void)sendResetCode:(NSString *)phoneNumber success:(void(^)(void))successBlock error:(void(^)(NSString *message))errorBlock {
    NSDictionary *data = @{};
    if (phoneNumber.length) {
        data = @{@"mobile":phoneNumber};
    }
    [self post:@"/send_reset_code" data:data isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            NSString *errorStr = dict[@"message"] ? dict[@"message"] : @"error";
            if(errorBlock) errorBlock(errorStr);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(error.localizedDescription);
    }];
}
- (void)sendForgetCode:(NSString *)mobile success:(void(^)(void))successBlock error:(void(^)(NSString *message))errorBlock {
    NSDictionary *data = @{};
    if (mobile.length) {
        data = @{@"mobile":mobile};
    }
    [self post:@"/send_forgot_password_code" data:data isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            NSString *errorStr = dict[@"message"] ? dict[@"message"] : @"error";
            if(errorBlock) errorBlock(errorStr);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(error.localizedDescription);
    }];
}
- (void)setForgetPsw:(NSDictionary *)params success:(void(^)(void))successBlock error:(void(^)(int errCode, NSString *message))errorBlock {
    [self post:@"/forgot" data:params isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            if(errorBlock) errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.description);
    }];
}

- (void)sendDestroyAccountCode:(NSDictionary *)data success:(void(^)(void))successBlock error:(void(^)(int errorCode, NSString *message))errorBlock {
    [self post:@"/send_destroy_code" data:data isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            NSString *errorStr = dict[@"message"] ? dict[@"message"] : @"error";
            if(errorBlock) errorBlock([dict[@"code"] intValue], errorStr);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

- (void)destroyAccount:(NSDictionary *)data success:(void(^)(void))successBlock error:(void(^)(int errorCode, NSString *message))errorBlock {
    [self post:@"/destroy" data:data isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            NSString *errorStr = dict[@"message"] ? dict[@"message"] : @"error";
            if(errorBlock) errorBlock([dict[@"code"] intValue], errorStr);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

- (void)pcScaned:(NSString *)sessionId success:(void(^)(void))successBlock error:(void(^)(int errorCode, NSString *message))errorBlock {
    NSString *path = [NSString stringWithFormat:@"/pc/session/scan/%@", sessionId];
    [self post:path data:nil isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            NSString *errorStr = dict[@"message"] ? dict[@"message"] : @"Network error";
            if(errorBlock) errorBlock([dict[@"code"] intValue], errorStr);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

- (void)pcConfirmLogin:(NSString *)sessionId success:(void(^)(void))successBlock error:(void(^)(int errorCode, NSString *message))errorBlock {
    NSString *path = [NSString stringWithFormat:@"/pc/session/confirm/%@", sessionId];
    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    NSDictionary *param = @{@"token":sessionId, @"user_id":userId, @"quick_login":@(1)};
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            NSString *errorStr = dict[@"message"] ? dict[@"message"] : @"Network error";
            if(errorBlock) errorBlock([dict[@"code"] intValue], errorStr);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

- (void)pcCancelLogin:(NSString *)sessionId success:(void(^)(void))successBlock error:(void(^)(int errorCode, NSString *message))errorBlock {
    NSString *path = [NSString stringWithFormat:@"/pc/session/cancel/%@", sessionId];
    NSDictionary *param = @{@"token":sessionId};
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            NSString *errorStr = dict[@"message"] ? dict[@"message"] : @"Network error";
            if(errorBlock) errorBlock([dict[@"code"] intValue], errorStr);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

- (void)getGroupMembersForPortrait:(NSString *)groupId
                           success:(void(^)(NSArray<NSDictionary<NSString *, NSString *> *> *groupMembers))successBlock
                             error:(void(^)(int error_code))errorBlock {
    NSString *path = @"/group/members_for_portrait";
    [self post:path data:@{@"groupId":groupId} isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if([dict[@"result"] isKindOfClass:NSArray.class]) {
                NSArray *arr = (NSArray *)dict[@"result"];
                if(successBlock) successBlock(arr);
            }
        } else {
            if(errorBlock) errorBlock([dict[@"code"] intValue]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1);
    }];
}

- (void)post:(NSString *)path data:(id)data isLogin:(BOOL)isLogin success:(void(^)(NSDictionary *dict))successBlock error:(void(^)(NSError * _Nonnull error))errorBlock {
    NSSet *objects = [NSSet setWithArray:@[@"/user/info", @"/group/query", @"/group/member"]];
    NSSet *arrays = [NSSet setWithArray:@[@"/friend/tag/list", @"/friend/request/list", @"/group/list/query", @"/group/waitAcceptList", @"/community/article/authors"]];
    if ([objects containsObject:path] || [arrays containsObject:path]) {
        [self postHashableResult:path data:data primaryKey:nil object:[objects containsObject:path] success:successBlock error:errorBlock];
        return;
    }
    [self post:path data:data isLogin:isLogin headers:nil success:successBlock error:errorBlock];
}

- (void)post:(NSString *)path data:(id)data isLogin:(BOOL)isLogin headers:(NSDictionary<NSString *, NSString *> *)headers success:(void(^)(NSDictionary *dict))successBlock error:(void(^)(NSError * _Nonnull error))errorBlock {
    // 创建 task 也在同一把锁内，防止账号/环境轮换恰好退休尚未创建 task 的 session。
    @synchronized (self) {
    AFHTTPSessionManager *manager = [self jsonHTTPManagerForCurrentSession];
    AFJSONRequestSerializer *requestSerializer = [AFJSONRequestSerializer serializer];
    [requestSerializer setValue:[FootChatSocketService sharedInstance].getClientId forHTTPHeaderField:@"x-device-id"];
    [requestSerializer setValue:[[NSUserDefaults standardUserDefaults] objectForKey:@"savedToken"] forHTTPHeaderField:@"x-auth-token"];
    [headers enumerateKeysAndObjectsUsingBlock:^(NSString *key, NSString *value, BOOL *stop) {
        [requestSerializer setValue:value forHTTPHeaderField:key];
    }];

    //在调用其他接口时需要把cookie传给后台，也就是设置cookie的过程
    NSString *authToken = [self getAppServiceAuthToken];
    if(authToken.length) {
        [requestSerializer setValue:authToken forHTTPHeaderField:AUTHORIZATION_HEADER];
    } else {
        NSData *cookiesdata = [self getAppServiceCookies];//url和登录时传的url 是同一个
        if ([cookiesdata length]) {
            NSArray *cookies = [NSKeyedUnarchiver unarchiveObjectWithData:cookiesdata];
            NSHTTPCookie *cookie;
            for (cookie in cookies) {
                [[NSHTTPCookieStorage sharedHTTPCookieStorage] setCookie:cookie];
            }
        }
    }
    NSString *url = [NSString stringWithFormat:@"%@%@",APP_SERVER_ADDRESS, path];
    BOOL shouldLogRequest = ![path isEqualToString:@"/queryGroupChannelStatus"];
//    NSString *url = [APP_SERVER_ADDRESS stringByAppendingPathComponent:path];
    QXQPostJSON(manager, url, data, requestSerializer,
          ^(NSURLSessionDataTask * _Nonnull task, id  _Nullable responseObject) {
            if (isLogin) { //鉴权信息
                NSString *appToken;
                if ([task.response isKindOfClass:[NSHTTPURLResponse class]]) {
                    NSHTTPURLResponse *r = (NSHTTPURLResponse *)task.response;
                    appToken = [r allHeaderFields][AUTHORIZATION_HEADER];
                }

                if (authToken.length) {
                    [[NSUserDefaults standardUserDefaults] setObject:appToken forKey:WFC_APPSERVER_AUTH_TOKEN];
                } else {
                    NSArray *cookies = [[NSHTTPCookieStorage sharedHTTPCookieStorage] cookiesForURL: [NSURL URLWithString:APP_SERVER_ADDRESS]];
                    NSData *data = [NSKeyedArchiver archivedDataWithRootObject:cookies];
                    [[NSUserDefaults standardUserDefaults] setObject:data forKey:WFC_APPSERVER_COOKIES];
                }
            }
        
            // 2026-11-11 回包顶层不是字典（数组、字符串）时，原来在下面 responseObject[@"code"] 就会崩。
            // 改成一个失败回包，不交 nil（nil 会被当成成功）。回包本身为 nil（空包体）时保持原来的处理不变。
            if (responseObject && ![responseObject isKindOfClass:[NSDictionary class]]) responseObject = @{@"code": @(-2), @"message": @"返回数据格式错误"};
            QXQReportAPISuccess(); // 2026-12-03 备用线路：收到响应，线路可用
            NSDictionary *dict = responseObject;
            dispatch_async(dispatch_get_main_queue(), ^{
                if (shouldLogRequest) {
                    QXQLogHTTPResponse(url, responseObject);
                }
                //令牌过期,重新登录
                if ([responseObject[@"code"] intValue] == 401) {
                    [[FootChatSocketService sharedInstance] disconnect:YES clearSession:NO];
                }
              successBlock(dict);
            });
          }, ^(NSURLSessionDataTask * _Nullable task, NSError * _Nonnull error) {
        
        // 2026-11-26 删除 DNS 失败后改发 http://223.5.5.5 的重试：该 IP 是阿里云公共 DNS，不是业务服务器，
        // 重试必然失败，且会把 x-auth-token、密码等请求内容明文发给第三方。现在直接按网络错误返回。
        dispatch_async(dispatch_get_main_queue(), ^{
            NSLog(@"error==%@",error);
            // 2026-12-03 备用线路：网络不可达连续 3 次时切到下一条线路（这次请求仍按失败返回，下次请求走新线路）。
            if (!task.response) QXQReportAPIFailure(error);
            errorBlock(error);
        });


  });
    }
}
- (void)get:(NSString *)path data:(id)data isLogin:(BOOL)isLogin success:(void(^)(NSDictionary *dict))successBlock error:(void(^)(NSError * _Nonnull error))errorBlock {
    AFHTTPSessionManager *manager = [AFHTTPSessionManager manager];
    manager.requestSerializer = [AFJSONRequestSerializer serializer];
    manager.responseSerializer.acceptableContentTypes = [NSSet setWithObject:@"application/json"];
    [manager.requestSerializer setValue:[FootChatSocketService sharedInstance].getClientId forHTTPHeaderField:@"x-device-id"];
    [manager.requestSerializer setValue:[[NSUserDefaults standardUserDefaults] objectForKey:@"savedToken"] forHTTPHeaderField:@"x-auth-token"];

    //在调用其他接口时需要把cookie传给后台，也就是设置cookie的过程
    NSString *authToken = [self getAppServiceAuthToken];
    if(authToken.length) {
        [manager.requestSerializer setValue:authToken forHTTPHeaderField:AUTHORIZATION_HEADER];
    } else {
        NSData *cookiesdata = [self getAppServiceCookies];//url和登录时传的url 是同一个
        if([cookiesdata length]) {
            NSArray *cookies = [NSKeyedUnarchiver unarchiveObjectWithData:cookiesdata];
            NSHTTPCookie *cookie;
            for (cookie in cookies) {
                [[NSHTTPCookieStorage sharedHTTPCookieStorage] setCookie:cookie];
            }
        }
    }
    NSString *url = [NSString stringWithFormat:@"%@%@",APP_SERVER_ADDRESS, path];
//    NSString *url = [APP_SERVER_ADDRESS stringByAppendingPathComponent:path];
    NSLog(@"[HTTP] GET url=%@", url);
    
    [manager GET:url parameters:data progress:nil success:^(NSURLSessionDataTask * _Nonnull task, id  _Nullable responseObject) {
        if(isLogin) { //鉴权信息
            NSString *appToken;
            if ([task.response isKindOfClass:[NSHTTPURLResponse class]]) {
                NSHTTPURLResponse *r = (NSHTTPURLResponse *)task.response;
                appToken = [r allHeaderFields][AUTHORIZATION_HEADER];
            }

            if(appToken.length) {
                [[NSUserDefaults standardUserDefaults] setObject:appToken forKey:WFC_APPSERVER_AUTH_TOKEN];
            } else {
                NSArray *cookies = [[NSHTTPCookieStorage sharedHTTPCookieStorage] cookiesForURL: [NSURL URLWithString:APP_SERVER_ADDRESS]];
                NSData *data = [NSKeyedArchiver archivedDataWithRootObject:cookies];
                [[NSUserDefaults standardUserDefaults] setObject:data forKey:WFC_APPSERVER_COOKIES];
            }
        }
    
        // 2026-11-11 回包顶层不是字典（数组、字符串）时，原来在下面 responseObject[@"code"] 就会崩。
        // 改成一个失败回包，不交 nil（nil 会被当成成功）。回包本身为 nil（空包体）时保持原来的处理不变。
        if (responseObject && ![responseObject isKindOfClass:[NSDictionary class]]) responseObject = @{@"code": @(-2), @"message": @"返回数据格式错误"};
        QXQReportAPISuccess(); // 2026-12-03 备用线路：收到响应，线路可用
        NSDictionary *dict = responseObject;
        dispatch_async(dispatch_get_main_queue(), ^{
            QXQLogHTTPResponse(url, responseObject);
            //令牌过期,重新登录
            if ([responseObject[@"code"] intValue] == 401) {
                [[FootChatSocketService sharedInstance] disconnect:YES clearSession:NO];
            }
          successBlock(dict);
        });
    } failure:^(NSURLSessionDataTask * _Nullable task, NSError * _Nonnull error) {
        
        // 2026-11-26 删除 DNS 失败后改发 http://223.5.5.5 的重试：该 IP 是阿里云公共 DNS，不是业务服务器，
        // 重试必然失败，且会把 x-auth-token、密码等请求内容明文发给第三方。现在直接按网络错误返回。
        dispatch_async(dispatch_get_main_queue(), ^{
            NSLog(@"error==%@",error);
            // 2026-12-03 备用线路：网络不可达连续 3 次时切到下一条线路（这次请求仍按失败返回，下次请求走新线路）。
            if (!task.response) QXQReportAPIFailure(error);
            errorBlock(error);
        });

    }];
}
- (void)uploadLogs:(void(^)(void))successBlock error:(void(^)(NSString *errorMsg))errorBlock {
    dispatch_async(dispatch_get_global_queue(0, 0), ^{
        NSMutableArray<NSString *> *logFiles = [[FootChatNetworkService getLogFilesPath]  mutableCopy];
        
        NSMutableArray *uploadedFiles = [[[[NSUserDefaults standardUserDefaults] objectForKey:@"mars_uploaded_files"] sortedArrayUsingComparator:^NSComparisonResult(NSString *obj1, NSString *obj2) {
            return [obj1 compare:obj2];
        }] mutableCopy];
        
        //日志文件列表需要删除掉已上传记录，避免重复上传。
        //但需要上传最后一条已经上传日志，因为那个日志文件可能在上传之后继续写入了，所以需要继续上传
        if (uploadedFiles.count) {
            [uploadedFiles removeLastObject];
        } else {
            uploadedFiles = [[NSMutableArray alloc] init];
        }
        for (NSString *file in [logFiles copy]) {
            NSString *name = [file componentsSeparatedByString:@"/"].lastObject;
            if ([uploadedFiles containsObject:name]) {
                [logFiles removeObject:file];
            }
        }
        
        
        __block NSString *errorMsg = nil;
        
        for (NSString *logFile in logFiles) {
            AFHTTPSessionManager *manager = [AFHTTPSessionManager manager];
            manager.responseSerializer.acceptableContentTypes = [NSSet setWithObject:@"application/json"];
            NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
            NSString *url = [APP_SERVER_ADDRESS stringByAppendingFormat:@"/logs/%@/upload", userId];
            
             dispatch_semaphore_t sema = dispatch_semaphore_create(0);
            
            __block BOOL success = NO;

            [manager POST:url parameters:nil constructingBodyWithBlock:^(id<AFMultipartFormData>  _Nonnull formData) {
                NSData *logData = [NSData dataWithContentsOfFile:logFile];
                if (!logData.length) {
                    logData = [@"empty" dataUsingEncoding:NSUTF8StringEncoding];
                }
                
                NSString *fileName = [[NSURL URLWithString:logFile] lastPathComponent];
                [formData appendPartWithFileData:logData name:@"file" fileName:fileName mimeType:@"application/octet-stream"];
            } progress:nil success:^(NSURLSessionDataTask * _Nonnull task, id  _Nullable responseObject) {
                if ([responseObject isKindOfClass:[NSDictionary class]]) {
                    NSDictionary *dict = (NSDictionary *)responseObject;
                    if([dict[@"code"] intValue] == 0) {
                        NSLog(@"上传成功");
                        success = YES;
                        NSString *name = [logFile componentsSeparatedByString:@"/"].lastObject;
                        [uploadedFiles removeObject:name];
                        [uploadedFiles addObject:name];
                        [[NSUserDefaults standardUserDefaults] setObject:uploadedFiles forKey:@"mars_uploaded_files"];
                        [[NSUserDefaults standardUserDefaults] synchronize];
                    }
                }
                if (!success) {
                    errorMsg = @"服务器响应错误";
                }
                dispatch_semaphore_signal(sema);
            } failure:^(NSURLSessionDataTask * _Nullable task, NSError * _Nonnull error) {
                NSLog(@"上传失败：%@", error);
                dispatch_semaphore_signal(sema);
                errorMsg = error.localizedFailureReason;
            }];
            
            dispatch_semaphore_wait(sema, DISPATCH_TIME_FOREVER);
            
            if (!success) {
                errorBlock(errorMsg);
                return;
            }
        }
        
        successBlock();
    });
    
}


- (void)getMyPrivateConferenceId:(void(^)(NSString *conferenceId))successBlock error:(void(^)(int errorCode, NSString *message))errorBlock {
    [self post:@"/conference/get_my_id" data:nil isLogin:NO success:^(NSDictionary *dict) {
        int code = [dict[@"code"] intValue];
        if(code == 0) {
            NSString *conferenceId = dict[@"result"];
            successBlock(conferenceId);
        } else {
            errorBlock(code, dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        errorBlock(-1, error.localizedDescription);
    }];
}


- (void)recordConference:(NSString *)conferenceId record:(BOOL)record success:(void(^)(void))successBlock error:(void(^)(int errorCode, NSString *message))errorBlock {
    [self post:[NSString stringWithFormat:@"/conference/recording/%@", conferenceId] data:@{@"recording":@(record)} isLogin:NO success:^(NSDictionary *dict) {
        int code = [dict[@"code"] intValue];
        if(code == 0) {
            successBlock();
        } else {
            errorBlock(code, dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        errorBlock(-1, error.localizedDescription);
    }];
}

- (void)focusConference:(NSString *)conferenceId userId:(NSString *)focusUserId success:(void(^)(void))successBlock error:(void(^)(int errorCode, NSString *message))errorBlock {
    [self post:[NSString stringWithFormat:@"/conference/focus/%@", conferenceId] data:@{@"userId":(focusUserId?focusUserId:@"")} isLogin:NO success:^(NSDictionary *dict) {
        int code = [dict[@"code"] intValue];
        if(code == 0) {
            successBlock();
        } else {
            errorBlock(code, dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        errorBlock(-1, error.localizedDescription);
    }];
}

- (void)changeName:(NSString *)newName success:(void(^)(void))successBlock error:(void(^)(int errorCode, NSString *message))errorBlock {
    [self post:@"/change_name" data:@{@"newName":newName} isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            NSString *errmsg;
            if ([dict[@"code"] intValue] == 17) {
                errmsg = @"用户名已经存在";
            } else {
                errmsg = @"网络错误";
            }
            if(errorBlock) errorBlock([dict[@"code"] intValue], errmsg);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

- (void)showPCSessionViewController:(UIViewController *)baseController pcClient:(FootChatPCOnlineInfo *)clientInfo {
    PCSessionViewController *vc = [[PCSessionViewController alloc] init];
    vc.pcClientInfo = clientInfo;
    vc.hidesBottomBarWhenPushed = YES;
    [baseController.navigationController pushViewController:vc animated:YES];
}


- (void)getFavoriteItems:(int )startId
                   count:(int)count
                 success:(void(^)(NSArray<FootChatFavoriteItem *> *items, BOOL hasMore))successBlock
                   error:(void(^)(int error_code))errorBlock {
    NSString *path = @"/fav/list";
    NSDictionary *param = @{@"id":@(startId), @"count":@(count)};
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            NSDictionary *result = dict[@"result"];
            BOOL hasMore = [result[@"hasMore"] boolValue];
            NSArray<NSDictionary *> *arrs = (NSArray *)result[@"items"];
            NSMutableArray<FootChatFavoriteItem *> *output = [[NSMutableArray alloc] init];
            for (NSDictionary *d in arrs) {
                FootChatFavoriteItem *item = [[FootChatFavoriteItem alloc] init];
                item.conversation = [FootChatConversation conversationWithType:[d[@"convType"] intValue] target:d[@"convTarget"] line:[d[@"convLine"] intValue]];
                item.favId = [d[@"id"] intValue];
                if(![d[@"messageUid"] isEqual:[NSNull null]])
                    item.messageUid = [d[@"messageUid"] longLongValue];
                item.timestamp = [d[@"timestamp"] longLongValue];
                item.url = d[@"url"];
                item.favType = [d[@"type"] intValue];
                item.title = d[@"title"];
                item.data = d[@"data"];
                item.origin = d[@"origin"];
                item.thumbUrl = d[@"thumbUrl"];
                item.sender = d[@"sender"];
                
                [output addObject:item];
            }
            if(successBlock) successBlock(output, hasMore);
        } else {
            errorBlock([dict[@"code"] intValue]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1);
    }];
}

- (void)addFavoriteItem:(FootChatFavoriteItem *)item
                success:(void(^)(void))successBlock
                  error:(void(^)(int error_code))errorBlock {
    NSString *path = @"/fav/add";
    NSDictionary *param = @{@"type":@(item.favType),
                            @"messageUid":@(item.messageUid),
                            @"convType":@(item.conversation.type),
                            @"convLine":@(item.conversation.line),
                            @"convTarget":item.conversation.target?item.conversation.target:@"",
                            @"origin":item.origin?item.origin:@"",
                            @"sender":item.sender?item.sender:@"",
                            @"title":item.title?item.title:@"",
                            @"url":item.url?item.url:@"",
                            @"thumbUrl":item.thumbUrl?item.thumbUrl:@"",
                            @"data":item.data?item.data:@""
    };
    
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            if(errorBlock) errorBlock([dict[@"code"] intValue]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1);
    }];
}

- (void)removeFavoriteItem:(int)favId
                   success:(void(^)(void))successBlock
                     error:(void(^)(int error_code))errorBlock {
    NSString *path = [NSString stringWithFormat:@"/fav/del/%d", favId];
    
    [self post:path data:nil isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            if(errorBlock) errorBlock([dict[@"code"] intValue]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1);
    }];
}

- (NSString *)userDefaultPortrait:(FootChatUserInfo *)userInfo {
    if(userInfo.portrait.length) {
        return userInfo.portrait;
    } else {
        return @"";
//        return [APP_SERVER_ADDRESS stringByAppendingFormat:@"/avatar?name=%@", userInfo.displayName];
    }
}

- (NSString *)groupDefaultPortrait:(FootChatGroupInfo *)groupInfo memberInfos:(NSArray<FootChatUserInfo *> *)memberInfos {
    if(groupInfo.portrait.length) {
        return groupInfo.portrait;
    }
    
    NSMutableArray *reqMembers = [[NSMutableArray alloc] init];
    [memberInfos enumerateObjectsUsingBlock:^(FootChatUserInfo * _Nonnull obj, NSUInteger idx, BOOL * _Nonnull stop) {
        if(obj.portrait.length && [obj.portrait rangeOfString:APP_SERVER_ADDRESS].location == NSNotFound) {
            [reqMembers addObject:@{@"avatarUrl" : obj.portrait}];
        } else {
            [reqMembers addObject:@{@"name" : obj.finalName}];
        }
    }];
    NSDictionary *request = @{@"members" : reqMembers};
    NSError * err;
    NSData * jsonData = [NSJSONSerialization  dataWithJSONObject:request options:0 error:&err];
    return [APP_SERVER_ADDRESS stringByAppendingFormat:@"/avatar/group?request=%@", [[NSString alloc] initWithData:jsonData encoding:NSUTF8StringEncoding]];
}

- (NSData *)getAppServiceCookies {
    return [[NSUserDefaults standardUserDefaults] objectForKey:WFC_APPSERVER_COOKIES];
}

- (NSString *)getAppServiceAuthToken {
    return [[NSUserDefaults standardUserDefaults] objectForKey:WFC_APPSERVER_AUTH_TOKEN];
}

- (void)clearAppServiceAuthInfos {
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:WFC_APPSERVER_COOKIES];
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:WFC_APPSERVER_AUTH_TOKEN];
    // 2026-11-17 退出登录：清掉本地持久化的 hash 协商缓存，避免账号切换时沿用旧 hash
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:kQXQHashableArrayCacheDefaultsKey];
    @synchronized (self) { [self.hashableArrayCache removeAllObjects]; }
    // 2026-11-17 清掉 Sentry 的 user.id（savedUserId 在 logout 路径里已经被 removeObjectForKey 清了）
    [QXQServiceRegistry updateSentryUserFromCurrentLogin];
    
    // 2026-11-28 删除：原来在这里清理 App Group（分享扩展用）里的令牌和 cookie。
    // 工程没有分享扩展，App Groups 授权已删除，不再往 App Group 写数据，无需清理。


    [[WKWebsiteDataStore defaultDataStore] fetchDataRecordsOfTypes:[WKWebsiteDataStore allWebsiteDataTypes] completionHandler:^(NSArray * __nonnull records) {
        for (WKWebsiteDataRecord *record in records) {
            [[WKWebsiteDataStore defaultDataStore] removeDataOfTypes:record.dataTypes forDataRecords:@[record] completionHandler:^{}];
        }
    }];
}

- (void)userBindIos:(NSDictionary *)param
            success:(void(^)(void))successBlock
              error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/user/bind/ios";
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];

}

#pragma mark - 用户相关

//发送手机注册验证码
- (void)sendRegisterMobileCode:(NSDictionary *)param
                       success:(void(^)(void))successBlock
                         error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/sendRegisterMobileCode";
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//发送邮箱注册验证码
- (void)sendRegisterEmailCode:(NSDictionary *)param
                      success:(void(^)(void))successBlock
                        error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/sendRegisterEmailCode";
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//发送手机登录验证码
- (void)sendLoginMobileCode:(NSDictionary *)param
                    success:(void(^)(void))successBlock
                      error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/sendLoginMobileCode";
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}


//发送邮箱登录验证码
- (void)sendLoginEmailCode:(NSDictionary *)param
                    success:(void(^)(void))successBlock
                      error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/sendLoginEmailCode";
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}



//发送手机验证码（支持多场景）
- (void)sendMobileCodeWithScene:(NSDictionary *)param
                      success:(void(^)(void))successBlock
                        error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/sendMobileCodeWithScene";
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//发送邮箱验证码（支持多场景）
- (void)sendEmailCodeWithScene:(NSDictionary *)param
                       success:(void(^)(void))successBlock
                         error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/sendEmailCodeWithScene";
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

// 2026-11-11 检查邮箱是否已被使用。接口文档：POST /check/email，body {"email"}，
// 返回 {code, message, result:{exists:boolean}}，code=0 成功。
- (void)checkEmailExists:(NSString *)email
                success:(void(^)(BOOL exists))successBlock
                  error:(void(^)(int errCode, NSString *message))errorBlock {
    [self post:@"/check/email" data:@{@"email": email ?: @""} isLogin:NO success:^(NSDictionary *dict) {
        if (![dict isKindOfClass:NSDictionary.class]) {
            if (errorBlock) errorBlock(-2, nil);
            return;
        }
        if ([dict[@"code"] intValue] != 0) {
            NSString *message = [dict[@"message"] isKindOfClass:NSString.class] ? dict[@"message"] : nil;
            if (errorBlock) errorBlock([dict[@"code"] intValue], message);
            return;
        }
        NSDictionary *result = [dict[@"result"] isKindOfClass:NSDictionary.class] ? dict[@"result"] : nil;
        id exists = result[@"exists"];
        // exists 缺失或类型不对时按出错处理，不当作"未使用"，避免误发验证码
        if (![exists respondsToSelector:@selector(boolValue)]) {
            if (errorBlock) errorBlock(-2, nil);
            return;
        }
        if (successBlock) successBlock([exists boolValue]);
    } error:^(NSError * _Nonnull error) {
        if (errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}


- (void)getUserInfo:(NSString *)userId
            success:(void(^)(FootChatUserInfo *userInfo))successBlock
              error:(void(^)(int errCode, NSString *message))errorBlock {
    // 2026-11-30 userId 为空时 @{@"id":userId} 直接崩（Rustrak QXQ-IOS-1-6，打开资料页时反复闪退）
    if (![userId isKindOfClass:[NSString class]] || userId.length == 0) {
        if (errorBlock) errorBlock(-1, @"userId 为空");
        return;
    }
    NSString *path = @"/user/info";
    NSDictionary *param = @{@"id":userId};
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            NSDictionary *dic = dict[@"result"];
            FootChatUserInfo *user = [FootChatUserInfo mj_objectWithKeyValues:dic];
            //服务器给的是userExtra,转换成extra存储
            if ([dic[@"userExtra"] isKindOfClass:[NSDictionary class]]) {
                user.extra = [FootChatJSONHelper jsonStringFromObject:dic[@"userExtra"]];
            }
            if(successBlock) successBlock(user);
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];

}

//批量获取
- (void)getUserInfos:(NSArray<NSString *> *)userIds
             success:(void(^)(NSArray<FootChatUserInfo *> *users))successBlock
               error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/user/infos";
    NSMutableArray *param = [NSMutableArray new];
    for (NSString *userId in userIds) {
        [param addObject:@{@"id": userId}];
    }
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            NSArray *list = dict[@"result"];
            if (![list isKindOfClass:[NSArray class]]) list = @[]; // 2026-11-11 result 为 null/非数组时 for-in 会崩
            NSMutableArray *arr = [NSMutableArray new];
            for (NSDictionary *dic in list) {
                if (![dic isKindOfClass:[NSDictionary class]]) continue; // 2026-11-11 元素不是字典时跳过这一项
                FootChatUserInfo *user = [FootChatUserInfo mj_objectWithKeyValues:dic];
                //服务器给的是userExtra,转换成extra存储
                if ([dic[@"userExtra"] isKindOfClass:[NSDictionary class]]) {
                    user.extra = [FootChatJSONHelper jsonStringFromObject:dic[@"userExtra"]];
                }
                if (user) [arr addObject:user];
            }
            if(successBlock) successBlock(arr);
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];

}


//修改用户信息
- (void)userUpdate:(NSDictionary *)param
           success:(void(^)(void))successBlock
             error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/user/update";
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//修改用户扩展信息
- (void)userExtra:(NSDictionary *)param
          success:(void(^)(void))successBlock
            error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/user/extra";
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

- (void)getUserSelf:(NSString *)userId
            success:(void(^)(FootChatUserInfo *userInfo))successBlock
              error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/user/self";
    NSDictionary *param = @{@"id":userId};
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            NSDictionary *dic = dict[@"result"];
            if (![dic isKindOfClass:[NSDictionary class]]) dic = nil; // 2026-11-11 result 为 null/非字典时下标会崩
            FootChatUserInfo *user = [FootChatUserInfo mj_objectWithKeyValues:dic];
            //服务器给的是userExtra,转换成extra存储
            if ([dic[@"userExtra"] isKindOfClass:[NSDictionary class]]) {
                user.extra = [FootChatJSONHelper jsonStringFromObject:dic[@"userExtra"]];
            }
            if(successBlock) successBlock(user);
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];

}

//查询在线状态
- (void)queryOtherDevices:(NSArray *)param
                  success:(void(^)(NSArray<FootChatUserOnlineStateModel *> *onlineState))successBlock
                    error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/queryOtherDevices";
    unsigned long long presenceRevision = [[FootChatIMService sharedWFCIMService] currentPresenceRevision];
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            NSArray *list = dict[@"result"];
            if (![list isKindOfClass:[NSArray class]]) list = @[]; // 2026-11-11 result 为 null/非数组时 for-in 会崩
            // 2026-12-08 记录多时（好友上万）逐条转模型会卡主线程：转模型放后台，过滤和回调回主线程。
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                NSMutableArray *arr = [NSMutableArray arrayWithCapacity:list.count];
#if DEBUG
                NSUInteger onlineCount = 0;
                NSDictionary *sample = nil;
#endif
                for (NSDictionary *dic in list) {
                    if (![dic isKindOfClass:NSDictionary.class]) continue;
                    FootChatUserOnlineStateModel *user = [FootChatUserOnlineStateModel mj_objectWithKeyValues:dic];
                    // platform 为空时尝试其他可能的字段名（安卓/PC 端可能上报为别的键）
                    if ([user.platform description].length == 0) {
                        for (NSString *key in @[@"platformType", @"plat", @"clientType", @"deviceType", @"os", @"terminal"]) {
                            id v = dic[key];
                            if (v && v != (id)kCFNull && [v description].length) {
                                user.platform = [v description];
                                break;
                            }
                        }
                    }
#if DEBUG
                    if ([dic[@"online"] boolValue]) onlineCount++;
                    if (!sample) sample = dic;
#endif
                    if (user) [arr addObject:user];
                }
#if DEBUG
                // 只打一行汇总 + 一条样本的字段类型（原来逐条打印且每条带完整请求 UID 列表，上万好友时日志爆炸）。
                NSLog(@"[OnlineState][Response] requested=%lu records=%lu online=%lu sampleTypes online=%@ platform=%@ updateTimeStamp=%@",
                      (unsigned long)[param count], (unsigned long)arr.count, (unsigned long)onlineCount,
                      NSStringFromClass([sample[@"online"] class]), NSStringFromClass([sample[@"platform"] class]),
                      NSStringFromClass([sample[@"updateTimeStamp"] class]));
#endif
                dispatch_async(dispatch_get_main_queue(), ^{
                    // 2026-12-08 请求发出后收到过 WS type=3 事件的用户，丢弃本次查询结果，保留事件结果。
                    NSArray *filtered = [[FootChatIMService sharedWFCIMService] filterOnlineStates:arr queriedAtRevision:presenceRevision];
                    if(successBlock) successBlock(filtered);
                });
            });
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}


//绑定email
- (void)userbindEmail:(NSDictionary *)param
              success:(void(^)(void))successBlock
                error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/user/bind/email";
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}


//绑定手机
- (void)userbindPhone:(NSDictionary *)param
              success:(void(^)(void))successBlock
                error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/user/bind/phone";
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

#pragma mark - AI

//上报事件
- (void)aiUrl:(void(^)(NSString *url))successBlock
        error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/ai/url";
    [self post:path data:nil isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            NSDictionary *resultDic = dict[@"result"];
            if(successBlock) successBlock(resultDic[@"url"]);
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}


#pragma mark - 埋点

//上报事件
- (void)eventReport:(NSDictionary *)param
            success:(void(^)(void))successBlock
              error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/event/report";
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//批量上报事件
- (void)eventBatchReport:(NSArray *)param
                 success:(void(^)(void))successBlock
                   error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/event/batchReport";
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

#pragma mark - 好友相关

//获取申请列表
- (void)friendReqList:(void(^)(NSArray<FootChatFriendRequest *> *friends))successBlock
               error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/friend/request/list";
    [self post:path data:nil isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            NSArray *list = dict[@"result"];
            if (![list isKindOfClass:[NSArray class]]) list = @[]; // 2026-11-11 result 为 null/非数组时 for-in 会崩
            NSMutableArray *arr = [NSMutableArray new];
            for (NSDictionary *dic in list) {
                if (![dic isKindOfClass:[NSDictionary class]]) continue; // 2026-11-11 元素不是字典时跳过这一项
                FootChatFriendRequest *user = [FootChatFriendRequest mj_objectWithKeyValues:dic];
                if (user) [arr addObject:user];
            }
            if(successBlock) successBlock(arr);
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//清空好友申请
- (void)friendReqClean:(void(^)(void))successBlock
                 error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/friend/request/clean";
    NSDictionary *param = @{};
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//取消好友申请
- (void)friendReqCancel:(NSString *)reqId
                success:(void(^)(void))successBlock
                  error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/friend/request/cancel";
    NSDictionary *param = @{@"reqId":reqId};
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//拉黑好友申请
- (void)friendReqBlack:(NSString *)reqId
                success:(void(^)(void))successBlock
                  error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/friend/request/black";
    NSDictionary *param = @{@"reqId":reqId};
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//通过好友申请
- (void)friendReqAccept:(NSString *)reqId
                success:(void(^)(void))successBlock
                  error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/friend/accept";
    NSDictionary *param = @{@"reqId":reqId};
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//搜索好友
- (void)friendSearch:(NSString *)q
             success:(void(^)(NSArray<FootChatUserInfo *> *searchUserList))successBlock
               error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/friend/search";
    NSDictionary *param = @{@"q":q};
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            NSArray *list = dict[@"result"];
            if (![list isKindOfClass:[NSArray class]]) list = @[]; // 2026-11-11 result 为 null/非数组时 for-in 会崩
            NSMutableArray *arr = [NSMutableArray new];
            for (NSDictionary *dic in list) {
                if (![dic isKindOfClass:[NSDictionary class]]) continue; // 2026-11-11 元素不是字典时跳过这一项
                FootChatUserInfo *user = [FootChatUserInfo mj_objectWithKeyValues:dic];
                //服务器给的是userExtra,转换成extra存储
                if ([dic[@"userExtra"] isKindOfClass:[NSDictionary class]]) {
                    user.extra = [FootChatJSONHelper jsonStringFromObject:dic[@"userExtra"]];
                }
                if (user) [arr addObject:user];
            }
            if(successBlock) successBlock(arr);
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//请求添加好友
- (void)friendAdd:(NSString *)userId
           reason:(NSString *)reason
          success:(void(^)(void))successBlock
            error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/friend/request";
    NSDictionary *param = @{@"userId":userId,@"reason":reason};
    // 记录"我刚发出好友申请"的时间。服务器会把这次申请也推给我自己（WS type==2），
    // AppDelegate 在 15 秒内收到时不弹"新的好友申请"横幅（推送里没有发起人字段时的兜底）。
    // 在请求发出前记录：WS 推送可能比 HTTP 响应先到。
    [[NSUserDefaults standardUserDefaults] setDouble:NSDate.date.timeIntervalSince1970 forKey:@"qxq_lastOutgoingFriendRequestAt"];
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//获取好友列表
- (void)friendList:(void(^)(NSArray<FootChatUserInfo *> *friends))successBlock
             error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/friend/list";
    NSString *requestUserId = [[NSUserDefaults standardUserDefaults] stringForKey:@"savedUserId"] ?: @"";
    [self postHashableArray:path data:nil primaryKey:@"userId" success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            NSArray *list = dict[@"result"];
            dispatch_async(QXQFriendDecodeQueue(), ^{
                @autoreleasepool {
                    NSMutableArray *arr = [NSMutableArray new];
                    for (NSDictionary *dic in list) {
                        FootChatUserInfo *user = [FootChatUserInfo mj_objectWithKeyValues:dic];
                        // 服务器给的是 userExtra，转换成 extra 存储。
                        if ([dic[@"userExtra"] isKindOfClass:[NSDictionary class]]) {
                            user.extra = [FootChatJSONHelper jsonStringFromObject:dic[@"userExtra"]];
                        }
                        [arr addObject:user];
                    }
                    NSArray *friends = [arr copy];
#if DEBUG
                    // 确认服务端是否把昵称默认填进备注（alias）：只统计数量，不打印名字。
                    NSUInteger withAlias = 0, aliasEqualsNick = 0;
                    for (FootChatUserInfo *u in friends) {
                        if (u.alias.length == 0) continue;
                        withAlias++;
                        if ([u.alias isEqualToString:u.displayName]) aliasEqualsNick++;
                    }
                    NSLog(@"[Friend alias] friends=%lu withAlias=%lu aliasEqualsNickname=%lu",
                          (unsigned long)friends.count, (unsigned long)withAlias, (unsigned long)aliasEqualsNick);
#endif
                    dispatch_async(dispatch_get_main_queue(), ^{
                        NSString *activeUserId = [[NSUserDefaults standardUserDefaults] stringForKey:@"savedUserId"] ?: @"";
                        if (![requestUserId isEqualToString:activeUserId]) return;
                        if(successBlock) successBlock(friends);
                    });
                }
            });
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//拉黑好友
- (void)friendBlack:(NSString *)userId
            success:(void(^)(void))successBlock
              error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/friend/black";
    NSDictionary *param = @{@"id":userId};
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//删除好友
- (void)friendDelete:(NSString *)userId
             success:(void(^)(void))successBlock
               error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/friend/delete";
    NSDictionary *param = @{@"id":userId};
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//获取黑名单列表
- (void)friendBlackList:(void(^)(NSArray<FootChatUserInfo *> *friends))successBlock
                  error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/friend/black/list";
    [self post:path data:nil isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            NSArray *list = dict[@"result"];
            if (![list isKindOfClass:[NSArray class]]) list = @[]; // 2026-11-11 result 为 null/非数组时 for-in 会崩
            NSMutableArray *arr = [NSMutableArray new];
            for (NSDictionary *dic in list) {
                if (![dic isKindOfClass:[NSDictionary class]]) continue; // 2026-11-11 元素不是字典时跳过这一项
                FootChatUserInfo *user = [FootChatUserInfo mj_objectWithKeyValues:dic];
                //服务器给的是userExtra,转换成extra存储
                if ([dic[@"userExtra"] isKindOfClass:[NSDictionary class]]) {
                    user.extra = [FootChatJSONHelper jsonStringFromObject:dic[@"userExtra"]];
                }
                if (user) [arr addObject:user];
            }
            if(successBlock) successBlock(arr);
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//取消黑名单
- (void)friendBlackCancel:(NSString *)userId
                  success:(void(^)(void))successBlock
                    error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/friend/black/cancel";
    NSDictionary *param = @{@"id":userId};
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//修改好友备注
- (void)friendAliasUpdate:(NSString *)userId
                    alias:(NSString *)alias
                  success:(void(^)(void))successBlock
                    error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/friend/alias/update";
    NSDictionary *param = @{@"userId":userId, @"alias":alias};
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}


//联系人标签列表
- (void)friendTagList:(void(^)(NSArray<FootChatContactTagModel *> *tags))successBlock
                error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/friend/tag/list";
    [self post:path data:nil isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            NSArray *list = dict[@"result"];
            if (![list isKindOfClass:[NSArray class]]) list = @[]; // 2026-11-11 result 为 null/非数组时 for-in 会崩
            NSMutableArray *arr = [NSMutableArray new];
            for (NSDictionary *dic in list) {
                if (![dic isKindOfClass:[NSDictionary class]]) continue; // 2026-11-11 元素不是字典时跳过这一项
                FootChatContactTagModel *user = [FootChatContactTagModel mj_objectWithKeyValues:dic];
                if (user) [arr addObject:user];
            }
            if(successBlock) successBlock(arr);
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//重命名联系人标签
- (void)friendTagRename:(NSDictionary *)param
                success:(void(^)(void))successBlock
                  error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/friend/tag/rename";
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}


//设置标签内好友（全量覆盖）
- (void)friendTagMembersSet:(NSDictionary *)param
                    success:(void(^)(void))successBlock
                      error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/friend/tag/members/set";
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//批量从标签移除（不在标签内的好友忽略）
- (void)friendTagMembersRemove:(NSDictionary *)param
                       success:(void(^)(void))successBlock
                         error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/friend/tag/members/remove";
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//拉取标签下成员（不交验是否仍为好友；仅校验标签归属）
- (void)friendTagMembersList:(NSDictionary *)param
                     success:(void(^)(NSArray<FootChatUserInfo *> *friends))successBlock
                       error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/friend/tag/members/list";
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            NSArray *list = dict[@"result"];
            if (![list isKindOfClass:[NSArray class]]) list = @[]; // 2026-11-11 result 为 null/非数组时 for-in 会崩
            NSMutableArray *arr = [NSMutableArray new];
            for (NSDictionary *dic in list) {
                if (![dic isKindOfClass:[NSDictionary class]]) continue; // 2026-11-11 元素不是字典时跳过这一项
                FootChatUserInfo *user = [FootChatUserInfo mj_objectWithKeyValues:dic];
                //服务器给的是userExtra,转换成extra存储
                if ([dic[@"userExtra"] isKindOfClass:[NSDictionary class]]) {
                    user.extra = [FootChatJSONHelper jsonStringFromObject:dic[@"userExtra"]];
                }
                if (user) [arr addObject:user];
            }
            if(successBlock) successBlock(arr);
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}


//批量加入标签（已在标签内的好友忽略）
- (void)friendTagMembersAdd:(NSDictionary *)param
                    success:(void(^)(void))successBlock
                      error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/friend/tag/members/add";
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//多标签批量加入联系人（同一标签内已存在的好友忽略；标签须全部属于当前用户）
- (void)friendTagMembersAddMulti:(NSDictionary *)param
                         success:(void(^)(void))successBlock
                           error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/friend/tag/members/add/multi";
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}


//某好友所属标签
- (void)friendTagForFriend:(NSDictionary *)param
                   success:(void(^)(NSArray<FootChatContactTagModel *> *friends))successBlock
                     error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/friend/tag/for-friend";
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            NSArray *list = dict[@"result"];
            if (![list isKindOfClass:[NSArray class]]) list = @[]; // 2026-11-11 result 为 null/非数组时 for-in 会崩
            NSMutableArray *arr = [NSMutableArray new];
            for (NSDictionary *dic in list) {
                if (![dic isKindOfClass:[NSDictionary class]]) continue; // 2026-11-11 元素不是字典时跳过这一项
                FootChatContactTagModel *user = [FootChatContactTagModel mj_objectWithKeyValues:dic];
                if (user) [arr addObject:user];
            }
            if(successBlock) successBlock(arr);
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//删除联系人标签
- (void)friendTagDelete:(NSDictionary *)param
                success:(void(^)(void))successBlock
                  error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/friend/tag/delete";
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//批量删除联系人标签（须全部存在且属于当前用户，否则整单失败）
- (void)friendTagDeleteBatch:(NSDictionary *)param
                     success:(void(^)(void))successBlock
                       error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/friend/tag/delete/batch";
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}



//创建联系人标签
- (void)friendTagCreate:(NSDictionary *)param
                success:(void(^)(FootChatContactTagModel *tag))successBlock
                  error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/friend/tag/create";
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            NSDictionary *dic = dict[@"result"];
            FootChatContactTagModel *user = [FootChatContactTagModel mj_objectWithKeyValues:dic];
            if(successBlock) successBlock(user);
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

#pragma mark - 群组相关

//获取群组列表
- (void)groupListQuery:(void(^)(NSArray<FootChatGroupInfo *> *groups))successBlock
                 error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/group/list/query";
    [self post:path data:nil isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            NSArray *list = dict[@"result"];
            if (![list isKindOfClass:[NSArray class]]) list = @[]; // 2026-11-11 result 为 null/非数组时 for-in 会崩
            NSMutableArray *arr = [NSMutableArray new];
            for (NSDictionary *dic in list) {
                if (![dic isKindOfClass:[NSDictionary class]]) continue; // 2026-11-11 元素不是字典时跳过这一项
                FootChatGroupInfo *group = [FootChatGroupInfo mj_objectWithKeyValues:dic];
                if ([dic[@"extra"] isKindOfClass:[NSDictionary class]]) {
                    group.extra = [FootChatJSONHelper jsonStringFromObject:dic[@"extra"]];
                }
                if (group) [arr addObject:group];
            }
            if(successBlock) successBlock(arr);
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//获取群组列表
- (void)groupListQueryUser:(NSDictionary *)params
                   success:(void(^)(NSArray<FootChatGroupInfo *> *groups))successBlock
                     error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/group/list/query/user";
    [self post:path data:params isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            NSArray *list = dict[@"result"];
            if (![list isKindOfClass:[NSArray class]]) list = @[]; // 2026-11-11 result 为 null/非数组时 for-in 会崩
            NSMutableArray *arr = [NSMutableArray new];
            for (NSDictionary *dic in list) {
                if (![dic isKindOfClass:[NSDictionary class]]) continue; // 2026-11-11 元素不是字典时跳过这一项
                FootChatGroupInfo *group = [FootChatGroupInfo mj_objectWithKeyValues:dic];
                if ([dic[@"extra"] isKindOfClass:[NSDictionary class]]) {
                    group.extra = [FootChatJSONHelper jsonStringFromObject:dic[@"extra"]];
                }
                if (group) [arr addObject:group];
            }
            if(successBlock) successBlock(arr);
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}


//获取邀请群列表
- (void)groupWaitAcceptList:(void(^)(NSArray<WaitAcceptList *> *groups))successBlock
                      error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/group/waitAcceptList";
    NSDictionary *param = @{@"page":@(0), @"limit":@(1000)};
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            NSArray *list = dict[@"result"];
            if (![list isKindOfClass:[NSArray class]]) list = @[]; // 2026-11-11 result 为 null/非数组时 for-in 会崩
            NSMutableArray *arr = [NSMutableArray new];
            for (NSDictionary *dic in list) {
                if (![dic isKindOfClass:[NSDictionary class]]) continue; // 2026-11-11 元素不是字典时跳过这一项
                WaitAcceptList *user = [WaitAcceptList mj_objectWithKeyValues:dic];
                if (user) [arr addObject:user];
            }
            if(successBlock) successBlock(arr);
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//添加群组
- (void)groupAdd:(NSString *)name
         userIds:(NSArray *)userIds
     description:(NSString *)description
        portrait:(NSString *)portrait
         success:(void(^)(NSString *groupId))successBlock
           error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/group/add";
    NSDictionary *param = @{@"name":name, @"description":description, @"portrait":portrait, @"userIds": userIds};
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            NSDictionary *dic = dict[@"result"];
            if(successBlock) successBlock(dic[@"gid"]);
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//群组邀请
- (void)groupInvite:(NSString *)groupId
        inviteUsers:(NSArray *)inviteUsers
             source:(NSString *)source
            success:(void(^)(void))successBlock
              error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/group/invite";
    NSDictionary *param = @{@"groupId":groupId, @"inviteUsers":inviteUsers, @"source":source};
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//申请入群
- (void)groupRequest:(NSDictionary *)params
             success:(void(^)(void))successBlock
               error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/group/request";
    [self post:path data:params isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//通过申请
- (void)groupAccept:(NSDictionary *)params
            success:(void(^)(void))successBlock
              error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/group/accept";
    [self post:path data:params isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//删除群申请
- (void)groupAcceptDelete:(NSDictionary *)params
                  success:(void(^)(void))successBlock
                    error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/group/accept/delete";
    [self post:path data:params isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//获取群详情
- (void)getGroupInfo:(NSString *)gid
             success:(void(^)(FootChatGroupInfo *groupInfo))successBlock
               error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/group/query";
    // 群 ID 为空时 @{@"gid":gid} 会闪退（Rustrak QXQ-IOS-1-6）。直接按失败返回。
    if (![gid isKindOfClass:NSString.class] || gid.length == 0) {
        if (errorBlock) dispatch_async(dispatch_get_main_queue(), ^{ errorBlock(-1, @"群 ID 为空"); });
        return;
    }
    NSDictionary *param = @{@"gid":gid};
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            NSDictionary *dic = dict[@"result"];
            FootChatGroupInfo *group = [FootChatGroupInfo mj_objectWithKeyValues:dic];
            if ([dic[@"extra"] isKindOfClass:[NSDictionary class]]) {
                group.extra = [FootChatJSONHelper jsonStringFromObject:dic[@"extra"]];
            }
            if(successBlock) successBlock(group);
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//批量获取群详情
- (void)getGroupInfos:(NSArray *)gids
              success:(void(^)(NSArray<FootChatGroupInfo *> *groups))successBlock
                error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/group/batch/query";
    NSMutableArray *param = [NSMutableArray new];
    for (NSString *gid in gids) {
        [param addObject:@{@"gid": gid}];
    }
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            NSArray *dics = dict[@"result"];
            if (![dics isKindOfClass:[NSArray class]]) dics = @[]; // 2026-11-11 result 为 null/非数组时 for-in 会崩
            NSMutableArray *groups = [NSMutableArray new];
            for (NSDictionary *dic in dics) {
                if (![dic isKindOfClass:[NSDictionary class]]) continue; // 2026-11-11 元素不是字典时跳过这一项
                FootChatGroupInfo *group = [FootChatGroupInfo mj_objectWithKeyValues:dic];
                if ([dic[@"extra"] isKindOfClass:[NSDictionary class]]) {
                    group.extra = [FootChatJSONHelper jsonStringFromObject:dic[@"extra"]];
                }
                if (group) [groups addObject:group];
            }
            if(successBlock) successBlock(groups);
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//修改群信息
- (void)groupUpdate:(NSDictionary *)params
            success:(void(^)(void))successBlock
              error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/group/update";
    [self post:path data:params isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//修改群扩展
- (void)groupExtraUpdate:(NSDictionary *)params
                 success:(void(^)(void))successBlock
                   error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/group/extra/update";
    [self post:path data:params isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//销毁群组
- (void)groupDel:(NSDictionary *)params
         success:(void(^)(void))successBlock
           error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/group/del";
    [self post:path data:params isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//群转让
- (void)groupTransfer:(NSDictionary *)params
              success:(void(^)(void))successBlock
                error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/group/transfer";
    [self post:path data:params isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            // 2026-11-16 转让群主后，群主/管理员的 type 会变化，本会话内已有的名单快照不再准确
            NSString *gid = [params[@"gid"] isKindOfClass:NSString.class] ? params[@"gid"] : nil;
            if (gid.length) [[FootChatGroupService shared] markGroupMembersSnapshotStale:gid];
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//获取群公告
- (void)groupAnnouncementGet:(NSString *)groupId
                     success:(void(^)(FootChatGroupAnnouncement *))successBlock
                       error:(void(^)(int error_code))errorBlock {
    if (successBlock) {
        NSData *data = [[NSUserDefaults standardUserDefaults] objectForKey:[NSString stringWithFormat:@"wfc_group_an_%@", groupId]];
    
        FootChatGroupAnnouncement *an = [[FootChatGroupAnnouncement alloc] init];
        an.data = data;
        an.groupId = groupId;
        
        successBlock(an);
    }
    
    if (![groupId isKindOfClass:NSString.class] || groupId.length == 0) {
        // 这个接口的 errorBlock 只有一个参数 (int error_code)
        if (errorBlock) dispatch_async(dispatch_get_main_queue(), ^{ errorBlock(-1); });
        return;
    }
    NSDictionary *param = @{@"gid":groupId};
    [self post:@"/groupAnnouncement/get" data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0 || [dict[@"code"] intValue] == 12) {
            FootChatGroupAnnouncement *an = [[FootChatGroupAnnouncement alloc] init];
            an.groupId = groupId;
            if ([dict[@"code"] intValue] == 0) {
                // 2026-11-11 result 为 null 时 [@"result"][@"author"] 会崩。
                id anResult = dict[@"result"];
                NSDictionary *anDict = [anResult isKindOfClass:[NSDictionary class]] ? anResult : nil;
                an.author = anDict[@"author"];
                an.text = anDict[@"text"];
                NSString *tsString = anDict[@"timestamp"];
                an.timestamp = [tsString longLongValue];
            }
            
            [[NSUserDefaults standardUserDefaults] setValue:an.data forKey:[NSString stringWithFormat:@"wfc_group_an_%@", groupId]];
            [[NSUserDefaults standardUserDefaults] synchronize];
            
            if(successBlock) successBlock(an);
        } else {
            if(errorBlock) errorBlock([dict[@"code"] intValue]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1);
    }];
}


//修改群公告
- (void)groupAnnouncementPut:(NSString *)groupId announcement:(NSString *)announcement isNoti:(NSInteger)isNoti
                     success:(void(^)(long timestamp))successBlock
                       error:(void(^)(int error_code))errorBlock {
    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    NSDictionary *param = @{@"groupId":groupId, @"author":userId, @"text":announcement, @"isNoti":@(isNoti)};
    [self post:@"/groupAnnouncement/put" data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            FootChatGroupAnnouncement *an = [[FootChatGroupAnnouncement alloc] init];
            an.groupId = groupId;
            an.author = userId;
            an.text = announcement;
            an.timestamp = [dict[@"result"][@"timestamp"] longValue];
            
            
            [[NSUserDefaults standardUserDefaults] setValue:an.data forKey:[NSString stringWithFormat:@"wfc_group_an_%@", groupId]];
            [[NSUserDefaults standardUserDefaults] synchronize];
            
            if(successBlock) successBlock(an.timestamp);
        } else {
            if(errorBlock) errorBlock([dict[@"code"] intValue]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1);
    }];
}

//删除群公告
- (void)groupAnnouncementDelete:(NSDictionary *)params
                        success:(void(^)(void))successBlock
                          error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/groupAnnouncement/put/delete";
    [self post:path data:params isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}



#pragma mark - 群成员
- (void)queryGroupMembersByGroupIds:(NSArray<NSString *> *)groupIds
                           success:(void(^)(NSDictionary<NSString *, NSArray *> *))successBlock
                             error:(void(^)(int, NSString *))errorBlock {
    NSString *path = @"/group/members/by-group-ids";
    NSMutableArray *groups = [NSMutableArray array];
    NSMutableDictionary *baselines = [NSMutableDictionary dictionary];
    NSMutableDictionary *keys = [NSMutableDictionary dictionary];
    for (id gid in groupIds) {
        if (![gid isKindOfClass:NSString.class] || [gid stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length == 0) {
            if (errorBlock) errorBlock(-2, @"群ID不能为空");
            return;
        }
        if (keys[gid]) continue;
        NSString *key = [self hashableArrayKey:path data:@{@"gid":gid}];
        keys[gid] = key;
        NSDictionary *baseline;
        @synchronized (self) { baseline = self.batchGroupMemberCache[key]; }
        NSMutableDictionary *item = [@{@"gid":gid} mutableCopy];
        if (baseline) {
            baselines[gid] = baseline;
            item[@"hash"] = baseline[@"hash"];
            if ([baseline[@"ts"] longLongValue] > 0) item[@"ts"] = baseline[@"ts"];
        }
        [groups addObject:item];
    }
    if (groups.count == 0) { if (successBlock) successBlock(@{}); return; }
    // 独立 body 协商，不能携带或复用 /group/members 的 X-Hash。
    [self post:path data:@{@"groups":groups} isLogin:NO headers:nil success:^(NSDictionary *response) {
        if (![response[@"code"] respondsToSelector:@selector(intValue)] || [response[@"code"] intValue] != 0) {
            if (errorBlock) errorBlock([response[@"code"] respondsToSelector:@selector(intValue)] ? [response[@"code"] intValue] : -2, response[@"message"] ?: @"批量群成员同步失败");
            return;
        }
        if (![response[@"result"] isKindOfClass:NSArray.class]) { if (errorBlock) errorBlock(-2, @"批量群成员响应格式错误"); return; }
        NSMutableDictionary *resolved = [NSMutableDictionary dictionary];
        NSMutableDictionary *updates = [NSMutableDictionary dictionary];
        NSMutableSet *seen = [NSMutableSet set];
        for (id item in response[@"result"]) {
            NSString *gid = [item isKindOfClass:NSDictionary.class] && [item[@"gid"] isKindOfClass:NSString.class] ? item[@"gid"] : nil;
            if (!keys[gid ?: @""] || [seen containsObject:gid]) { if (errorBlock) errorBlock(-2, @"批量群成员响应群ID错误"); return; }
            [seen addObject:gid];
            id members = item[@"members"];
            if (!members || members == NSNull.null) { resolved[gid] = @[]; updates[gid] = NSNull.null; continue; }
            id flag = item[@"incremental"];
            if (![members isKindOfClass:NSArray.class] || ![flag respondsToSelector:@selector(boolValue)]) { if (errorBlock) errorBlock(-2, @"批量群成员响应缺少增量标志"); return; }
            BOOL incremental = [flag boolValue];
            NSDictionary *baseline = baselines[gid];
            if (incremental && !baseline) { if (errorBlock) errorBlock(-2, @"批量群成员缺少同步基线"); return; }
            NSMutableArray *complete = incremental ? [baseline[@"members"] mutableCopy] : [NSMutableArray array];
            NSMutableDictionary *positions = [NSMutableDictionary dictionary];
            [complete enumerateObjectsUsingBlock:^(NSDictionary *m, NSUInteger i, BOOL *stop) { positions[m[@"uid"]] = @(i); }];
            for (id member in members) {
                NSString *uid = [member isKindOfClass:NSDictionary.class] && [member[@"uid"] isKindOfClass:NSString.class] ? member[@"uid"] : nil;
                if (uid.length == 0) { if (errorBlock) errorBlock(-2, @"群成员缺少用户ID"); return; }
                NSNumber *position = positions[uid];
                if (position) complete[position.unsignedIntegerValue] = member;
                else { positions[uid] = @(complete.count); [complete addObject:member]; }
            }
            resolved[gid] = [complete copy];
            NSString *hash = [item[@"hash"] isKindOfClass:NSString.class] ? item[@"hash"] : nil;
            updates[gid] = hash.length > 0 ? @{@"hash":hash, @"members":[complete copy], @"ts":[item[@"ts"] respondsToSelector:@selector(longLongValue)] ? [item[@"ts"] description] : @""} : (id)NSNull.null;
        }
        for (NSString *gid in keys) {
            if (![keys[gid] isEqualToString:[self hashableArrayKey:path data:@{@"gid":gid}]]) { if (errorBlock) errorBlock(-2, @"登录状态或服务器已变化"); return; }
            if (!resolved[gid]) {
                if (!baselines[gid]) { if (errorBlock) errorBlock(-2, @"服务器跳过了无缓存的群"); return; }
                resolved[gid] = baselines[gid][@"members"];
            }
        }
        @synchronized (self) {
            if (!self.batchGroupMemberCache) self.batchGroupMemberCache = [NSMutableDictionary dictionary];
            if (self.batchGroupMemberCache.count + updates.count > 128) [self.batchGroupMemberCache removeAllObjects];
            for (NSString *gid in updates) {
                if (updates[gid] == NSNull.null) [self.batchGroupMemberCache removeObjectForKey:keys[gid]];
                else self.batchGroupMemberCache[keys[gid]] = updates[gid];
            }
        }
        if (successBlock) successBlock(resolved);
    } error:^(NSError *error) { if (errorBlock) errorBlock(-1, error.localizedDescription); }];
}

//获取群成员
- (void)getGroupMembers:(NSString *)groupId
                success:(void(^)(NSArray<FootChatGroupMember *> *members))successBlock
                  error:(void(^)(int errCode, NSString *message))errorBlock {
    [self queryGroupMembers:groupId hash:nil timestamp:nil success:^(NSArray *members, BOOL hasResult, BOOL incremental, NSString *hash, NSString *timestamp) {
        if (successBlock) successBlock(members);
    } error:errorBlock];
}

- (void)queryGroupMembers:(NSString *)groupId
                    hash:(NSString *)sentHash
               timestamp:(NSString *)timestamp
                 success:(void(^)(NSArray<FootChatGroupMember *> *, BOOL, BOOL, NSString *, NSString *))successBlock
                   error:(void(^)(int, NSString *))errorBlock {
    NSString *path = @"/group/members";
    if (![groupId isKindOfClass:NSString.class] || groupId.length == 0) {
        if (errorBlock) dispatch_async(dispatch_get_main_queue(), ^{ errorBlock(-1, @"群 ID 为空"); });
        return;
    }
    NSDictionary *param = @{@"gid":groupId};
    NSMutableDictionary *headers = [NSMutableDictionary dictionary];
    if (sentHash) headers[@"X-Hash"] = sentHash;
    if (sentHash.length > 0 && timestamp.longLongValue > 0) headers[@"X-Hash-Timestamp"] = timestamp;
    [self post:path data:param isLogin:NO headers:headers success:^(NSDictionary *dict) {
        if (![dict[@"code"] respondsToSelector:@selector(intValue)]) {
            if (errorBlock) errorBlock(-2, @"群成员响应缺少状态码");
            return;
        }
        if([dict[@"code"] intValue] == 0) {
          // 大群成员列表可达数 MB、数千条，逐条转模型很耗时；放到后台队列解析，回调仍回主线程。
          // 之前在主线程解析，是 Rustrak「App Hang」（大群聊天页）的主要原因之一。
          dispatch_async(QXQGroupMemberDecodeQueue(), ^{
            void (^fail)(int, NSString *) = ^(int c, NSString *m) {
                dispatch_async(dispatch_get_main_queue(), ^{ if (errorBlock) errorBlock(c, m); });
            };
            id result = dict[@"result"];
            BOOL hasResult = result && result != NSNull.null;
            NSString *responseHash = [dict[@"hash"] isKindOfClass:NSString.class] ? dict[@"hash"] : nil;
            NSString *responseTime = [dict[@"lastRequestTime"] respondsToSelector:@selector(longLongValue)] ? [dict[@"lastRequestTime"] description] : nil;
            BOOL incremental = hasResult && timestamp.longLongValue > 0 &&
                sentHash.length > 0 && [responseHash isEqualToString:sentHash];
            if ((hasResult && ![result isKindOfClass:NSArray.class]) ||
                (!hasResult && !(sentHash.length > 0 && ![sentHash isEqualToString:@"0"] && [responseHash isEqualToString:sentHash]))) {
                fail(-2, @"群成员协商响应格式错误");
                return;
            }
            NSArray *dics = hasResult ? result : @[];
            NSMutableArray *groups = [NSMutableArray new];
            NSMutableSet<NSString *> *memberIds = [NSMutableSet set];
            for (NSDictionary *dic in dics) {
                if (![dic isKindOfClass:NSDictionary.class]) {
                    fail(-2, @"群成员数据格式错误");
                    return;
                }
                FootChatGroupMember *group = [FootChatGroupMember mj_objectWithKeyValues:dic];
                if (group.memberId.length == 0) {
                    fail(-2, @"群成员数据缺少用户ID");
                    return;
                }
                // 全量群成员列表只保留当前有效成员，避免删除回调数据、空 ID
                // 或服务端重复数据进入本地库后形成“虚空用户”。
                if (group.memberId.length == 0 ||
                    (!incremental && group.type == Member_Type_Deleted) ||
                    [memberIds containsObject:group.memberId]) {
                    continue;
                }
                [memberIds addObject:group.memberId];
                //将返回的dict转成string
                if ([dic[@"extra"] isKindOfClass:[NSDictionary class]]) {
                    group.extra = [FootChatJSONHelper jsonStringFromObject:dic[@"extra"]];
                }
                //群成员的用户信息，服务器返回的userExtra，转成数据结构里的extra字段
                // 2026-11-11 userInfo 不是字典时直接下标取值会崩（同 QXQ-IOS-1-15 类问题），先判断类型。
                id memberUserInfo = dic[@"userInfo"];
                id memberUserExtra = [memberUserInfo isKindOfClass:[NSDictionary class]] ? memberUserInfo[@"userExtra"] : nil;
                if ([memberUserExtra isKindOfClass:[NSDictionary class]]) {
                    group.userInfo.extra = [FootChatJSONHelper jsonStringFromObject:memberUserExtra];
                }
                [groups addObject:group];
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                if(successBlock) successBlock(groups, hasResult, incremental, responseHash, responseTime);
            });
          });
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

- (void)getGroupMember:(NSString *)groupId
              memberId:(NSString *)memberId
                success:(void(^)(FootChatGroupMember *member))successBlock
                  error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/group/member";
    NSDictionary *param = @{@"gid":groupId, @"uid":memberId};
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            NSDictionary *dic = dict[@"result"];
            FootChatGroupMember *group = [FootChatGroupMember mj_objectWithKeyValues:dic];
            if ([dic[@"extra"] isKindOfClass:[NSDictionary class]]) {
                group.extra = [FootChatJSONHelper jsonStringFromObject:dic[@"extra"]];
            }
            if(successBlock) successBlock(group);
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//主动退出群组
- (void)groupMemberExit:(NSDictionary *)params
                success:(void(^)(void))successBlock
                  error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/group/member/exit";
    [self post:path data:params isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//设置群成员信息
- (void)groupMemberUpdate:(NSDictionary *)params
                  success:(void(^)(void))successBlock
                    error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/group/member/update";
    [self post:path data:params isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//设置管理员信息
- (void)groupMemberManagerUpdate:(NSDictionary *)params
                         success:(void(^)(void))successBlock
                           error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/group/member/manager/update";
    [self post:path data:params isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            // 2026-11-16 设置/取消管理员后成员 type 变化，清本会话快照
            NSString *gid = [params[@"gid"] isKindOfClass:NSString.class] ? params[@"gid"] : nil;
            if (gid.length) [[FootChatGroupService shared] markGroupMembersSnapshotStale:gid];
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}


//删除群成员
- (void)groupMemberDel:(NSDictionary *)params
               success:(void(^)(void))successBlock
                 error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/group/member/del";
    [self post:path data:params isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            // 2026-11-16 本端刚踢人成功，本会话快照不再准确；下次 forceUpdate:YES 应真正重拉
            NSString *gid = [params[@"gid"] isKindOfClass:NSString.class] ? params[@"gid"] : nil;
            if (gid.length) [[FootChatGroupService shared] markGroupMembersSnapshotStale:gid];
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//设置成员昵称
- (void)groupMemberAlias:(NSDictionary *)params
                 success:(void(^)(void))successBlock
                   error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/group/member/alias";
    [self post:path data:params isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}


- (void)groupMemberExtra:(NSDictionary *)params
                 success:(void(^)(void))successBlock
                   error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/group/member/extra";
    [self post:path data:params isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}




#pragma mark - 上传
- (void)generateUploadFile:(NSString *)fileName
                   success:(void(^)(NSString *uploadUrl, NSString *requestUrl))successBlock
                     error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/generateUploadFile/json";
    NSDictionary *param = @{@"fileName":fileName};
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            NSDictionary *dic = dict[@"result"];
            if(successBlock) successBlock(dic[@"uploadUrl"],dic[@"requestUrl"]);
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

- (void)uploadData:(NSData *)data
               url:(NSString *)url
         remoteUrl:(NSString *)remoteUrl
           success:(void(^)(NSString *remoteUrl))successBlock
          progress:(void(^)(long uploaded, long total))progressBlock
              fail:(void(^)(int error_code))errorBlock {
    NSURL *presignedURL = [NSURL URLWithString:url];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:presignedURL];
    request.cachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    [request setHTTPMethod:@"PUT"];
    NSString *fileContentTypeString = @"application/octet-stream";
    [request setValue:fileContentTypeString forHTTPHeaderField:@"Content-Type"];

    NSURLSessionUploadTask *uploadTask = [[NSURLSession sessionWithConfiguration:[NSURLSessionConfiguration defaultSessionConfiguration] delegate:self delegateQueue:nil] uploadTaskWithRequest:request fromData:data completionHandler:^(NSData * _Nullable data, NSURLResponse * _Nullable response, NSError * _Nullable error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if(error) {
                NSLog(@"error %@", error.localizedDescription);
                errorBlock(-500);
            } else {
                NSLog(@"done");
                if(((NSHTTPURLResponse *)response).statusCode != 200) {
                    NSLog(@"upload failure");
                    errorBlock((int)((NSHTTPURLResponse *)response).statusCode);
                } else {
                    NSLog(@"upload success %@", remoteUrl);
                    successBlock(remoteUrl);
                }
            }
        });
    }];
    
    [uploadTask resume];
}

// 2026-12-08 回调都在主线程（FootChatClientService 内部已切主线程）。
- (void)uploadImageData:(NSData *)data
               fileName:(NSString *)fileName
                success:(void(^)(NSString *remoteUrl))successBlock
                  error:(void(^)(int errCode, NSString *message))errorBlock {
    [[FootChatClientService sharedFootChatService] uploadFile:fileName data:data mimeType:@"image/jpeg"
                                                      success:successBlock progress:nil fail:errorBlock];
}

#pragma mark - 聊天
//发送私聊，有记录且在线+离线推送
- (void)sendPrivateMessage:(NSDictionary *)param
                   success:(void(^)(void))successBlock
                     error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/sendPrivateMessage";
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//发送群聊，有记录且在线+离线推送
- (void)sendGroupMessage:(NSDictionary *)param
                 success:(void(^)(void))successBlock
                   error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/sendGroupMessage";
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//拉取最近的未读的消息，上一次拉取时间不甜则拉取所有
- (void)loadRemoteMessage:(void(^)(NSArray<FootChatConversationInfo *> *groups))successBlock
                    error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/loadRemoteMessage";
    [[FootChatSocketService sharedInstance] beginRemoteMessageSync];
    long long offset = 0;
    NSString *myuserId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    NSString *newkey = [NSString stringWithFormat:@"%@_%@",@"lastLoadRemoteMessageTs",myuserId];
    //兼容处理，如果存在使用新的
    if (([[NSUserDefaults standardUserDefaults] objectForKey:newkey])) {
        offset = [[[NSUserDefaults standardUserDefaults] objectForKey:newkey] longLongValue];
    } else {
        //如果旧的存在，则先同步到新的上
        if ([[NSUserDefaults standardUserDefaults] objectForKey:@"lastLoadRemoteMessageTs"]) {
            [[NSUserDefaults standardUserDefaults] setObject:[[NSUserDefaults standardUserDefaults] objectForKey:@"lastLoadRemoteMessageTs"] forKey:newkey];
            offset = [[[NSUserDefaults standardUserDefaults] objectForKey:newkey] longLongValue];
        }
    }
    NSDictionary *param = @{@"offset":@(offset)};
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            // 原来这里被注释掉，补拉请求成功时调用方（AppDelegate 连接成功回调）的
            // syncConversationSettings 从不执行，只有失败时才同步置顶/免打扰。
            // 离线消息本身通过 WebSocket 推送，不在此回调里，参数传空数组即可（调用方未使用）。
            if(successBlock) successBlock(@[]);
        } else {
            [[FootChatSocketService sharedInstance] cancelRemoteMessageSync];
            if(errorBlock) errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        [[FootChatSocketService sharedInstance] cancelRemoteMessageSync];
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}


//更新用在私聊/群聊最后一次读取时间
- (void)updateMessageReadTime:(NSDictionary *)param
                      success:(void(^)(void))successBlock
                        error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/updateMessageReadTime";
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//查询在群聊最后一次读取/拉取时间
- (void)queryGroupChannelStatus:(NSDictionary *)param
                        success:(void(^)(NSDictionary *status))successBlock
                          error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/queryGroupChannelStatus";
    [self postHashableArray:path data:param primaryKey:@"to" success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            NSMutableDictionary *dic = [NSMutableDictionary new];
            if ([dict[@"result"] isKindOfClass:[NSArray class]]) {
                NSArray *dicArr = dict[@"result"];
                for (NSDictionary *resultdic in dicArr) {
                    [dic setObject:resultdic[@"readTime"] forKey:resultdic[@"to"]];
                }
                if(successBlock) successBlock(dic);
            }
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//查询在私聊最后一次读取/拉取时间<key:userid, value:readTime>
- (void)queryChannelStatus:(NSDictionary *)param
                   success:(void(^)(NSDictionary *status))successBlock
                     error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/queryChannelStatus";
    [self postHashableArray:path data:param primaryKey:@"to" success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            NSMutableDictionary *dic = [NSMutableDictionary new];
            if ([dict[@"result"] isKindOfClass:[NSArray class]]) {
                NSArray *dicArr = dict[@"result"];
                for (NSDictionary *resultdic in dicArr) {
                    NSString *to = resultdic[@"to"];
                    id readTime = resultdic[@"readTime"];
                    if ([to isKindOfClass:NSString.class] && [readTime respondsToSelector:@selector(longLongValue)]) dic[to] = readTime;
                }
                if(successBlock) successBlock(dic);
            } else {
                if (errorBlock) errorBlock(-1, @"Invalid channel status response");
            }
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];

}

//转发
- (void)forwardMessage:(NSDictionary *)param
               success:(void(^)(void))successBlock
                 error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/forwardMessage";
#if DEBUG
    NSLog(@"[Forward] request messageIds=%@ toUsers=%lu toGroups=%lu messageList=%lu",
          [param[@"messageIds"] componentsJoinedByString:@","],
          (unsigned long)[param[@"toUsers"] count], (unsigned long)[param[@"toGroups"] count],
          (unsigned long)[param[@"messageList"] count]);
#endif
    NSMutableDictionary *body = [param mutableCopy];
    [body removeObjectForKey:@"__localContent"];
    [self post:path data:body isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            // 新协议即使 code == 0，也可能部分或全部目标失败，失败原因在 result.failures 里。
            NSDictionary *result = [dict[@"result"] isKindOfClass:NSDictionary.class] ? dict[@"result"] : nil;
            NSArray *privateIds = [result[@"privateMessageIds"] isKindOfClass:NSArray.class] ? result[@"privateMessageIds"] : @[];
            NSArray *groupIds = [result[@"groupMessageIds"] isKindOfClass:NSArray.class] ? result[@"groupMessageIds"] : @[];
            NSArray *failures = [result[@"failures"] isKindOfClass:NSArray.class] ? result[@"failures"] : @[];
#if DEBUG
            NSLog(@"[Forward] result private=%lu group=%lu failures=%lu", (unsigned long)privateIds.count, (unsigned long)groupIds.count, (unsigned long)failures.count);
            for (NSDictionary *f in failures) {
                if (![f isKindOfClass:NSDictionary.class]) continue;
                NSLog(@"[Forward] failure targetType=%@ messageId=%@ reason=%@", f[@"targetType"], f[@"messageId"], f[@"reason"]);
            }
#endif
            if (result && failures.count > 0 && privateIds.count + groupIds.count == 0) {
                NSDictionary *first = [failures.firstObject isKindOfClass:NSDictionary.class] ? failures.firstObject : nil;
                NSString *reason = [first[@"reason"] isKindOfClass:NSString.class] ? first[@"reason"] : @"转发失败";
                if (errorBlock) errorBlock(-3, reason);
                return;
            }
            // 新协议由服务器代发，本机不会经过 send:，自己这边的消息和会话行原来只能等 WS 回推生成；
            // 回推没到（或服务端不回推）时，转发成功了却在消息页、聊天页都看不到。
            // 这里用返回的 messageId 直接写入自己那份，之后回推到达按 messageUid 匹配为更新，不会重复。
            [self qxq_storeForwardedCopies:param privateIds:privateIds groupIds:groupIds];
            if(successBlock) successBlock();
        } else {
#if DEBUG
            // 服务端返回的错误说明（不含聊天内容），用于排查 500
            NSLog(@"[Forward] error code=%@ message=%@", dict[@"code"], dict[@"message"]);
#endif
            if (errorBlock) errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

// 把 /forwardMessage 成功转发的消息，按返回的 {messageId, to} 写入本机（自己发出的那份），并更新会话行。
// 消息内容：messageIds 方式取本地原消息内容；messageList 方式（合并转发）用调用方附带的 content。
- (void)qxq_storeForwardedCopies:(NSDictionary *)param privateIds:(NSArray *)privateIds groupIds:(NSArray *)groupIds {
    NSString *me = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"] ?: @"";
    NSMutableArray<FootChatMessageContent *> *contents = [NSMutableArray array];
    FootChatMessageContent *localContent = param[@"__localContent"];
    if ([localContent isKindOfClass:FootChatMessageContent.class]) {
        [contents addObject:localContent];
    } else {
        for (NSString *uidStr in param[@"messageIds"]) {
            FootChatMessage *orig = [[FootChatIMService sharedWFCIMService] getMessageByUid:[uidStr longLongValue]];
            if (orig.content) [contents addObject:orig.content];
        }
    }
    if (contents.count == 0) return;
    // 媒体消息：把本机已有的原文件和 remoteUrl 关联起来。写进库的转发副本带上本地路径，
    // 服务端回推覆盖掉本地路径后，点开时也能按 remoteUrl 在索引里找到原文件，不再重新下载。
    FootChatMediaMessageDownloader *downloader = [FootChatMediaMessageDownloader sharedDownloader];
    for (FootChatMessageContent *c in contents) {
        if (![c isKindOfClass:FootChatMediaMessageContent.class]) continue;
        FootChatMediaMessageContent *media = (FootChatMediaMessageContent *)c;
        if (media.remoteUrl.length == 0) continue;
        if (media.localPath.length && [[NSFileManager defaultManager] fileExistsAtPath:([media.localPath hasPrefix:@"file://"] ? ([NSURL URLWithString:media.localPath].path ?: @"") : media.localPath)]) {
            [downloader registerLocalPath:media.localPath forRemoteUrl:media.remoteUrl conversation:nil];
        } else {
            NSString *cached = [downloader cachedLocalPathForRemoteUrl:media.remoteUrl];
            if (cached.length) media.localPath = cached;
        }
    }
    // 在下面的 block 里要递增（每条消息时间 +1ms，保证顺序），必须声明为 __block，否则编译报
    // "Variable is not assignable (missing __block type specifier)"。
    __block long long now = (long long)(NSDate.date.timeIntervalSince1970 * 1000);
    NSMutableArray<FootChatMessage *> *stored = [NSMutableArray array];
    void (^store)(NSArray *, FootChatConversationType) = ^(NSArray *items, FootChatConversationType type) {
        // 多条消息转发给同一目标时，服务端每条各返回一项：同一目标的第 N 项对应第 N 条消息
        NSMutableDictionary<NSString *, NSNumber *> *indexByTarget = [NSMutableDictionary dictionary];
        for (NSDictionary *item in items) {
            if (![item isKindOfClass:NSDictionary.class]) continue;
            NSString *to = [item[@"to"] description];
            long long uid = [item[@"messageId"] longLongValue];
            if (to.length == 0 || uid <= 0) continue;
            NSUInteger i = [indexByTarget[to] unsignedIntegerValue];
            indexByTarget[to] = @(i + 1);
            FootChatMessageContent *content = contents[MIN(i, contents.count - 1)];
            FootChatMessage *m = [[FootChatMessage alloc] init];
            m.conversation = [FootChatConversation conversationWithType:type target:to line:0];
            m.fromUser = me;
            m.content = content;
            m.direction = MessageDirection_Send;
            m.status = Message_Status_Sent;
            m.messageUid = uid;
            m.serverTime = now++;
            [[FootChatMessageStore sharedManager] storeMessageAndUpdateConversation:m];
            if (m.messageId > 0) [stored addObject:m];
        }
    };
    store(privateIds, Single_Type);
    store(groupIds, Group_Type);
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:@"kUnreadCountRefresh" object:nil];
        [[NSNotificationCenter defaultCenter] postNotificationName:kMessageUpdated object:nil];
        // 转发给当前正在聊天的人 / 群：聊天页收到后把这几条加到列表里。
        // 原来只发 kMessageUpdated（不带消息 ID），聊天页只更新已有消息，不会新增，要退出重进才看到。
        if (stored.count) {
            [[NSNotificationCenter defaultCenter] postNotificationName:@"kQXQForwardedMessagesStored" object:[stored copy]];
        }
    });
}

// 新协议 /forwardMessage 的 messageList 单条内容。字段与 /sendPrivateMessage、/sendGroupMessage 一致；
// 目标由外层 toUsers / toGroups 给出，这里不填 to。
static NSDictionary *QXQForwardMessageItem(FootChatMessageContent *content, NSString *remoteUrl, NSString *mimeType) {
    NSMutableDictionary *item = [NSMutableDictionary dictionary];
    item[@"type"] = @([[content class] getContentType]);
    NSString *digest = [content digest:nil];
    if (digest.length) item[@"message"] = digest;
    if (remoteUrl.length) item[@"remoteUrl"] = remoteUrl;
    if (mimeType.length) item[@"mimeType"] = mimeType;
    if (content.extra.length) item[@"extra"] = content.extra;
    return item;
}

- (void)forwardLocalMessageContent:(FootChatMessageContent *)content
                           toUsers:(NSArray<NSString *> *)toUsers
                          toGroups:(NSArray<NSString *> *)toGroups
                           success:(void(^)(void))successBlock
                             error:(void(^)(int errCode, NSString *message))errorBlock {
    if (!content || (toUsers.count == 0 && toGroups.count == 0)) {
        if (errorBlock) errorBlock(-1, @"没有转发对象");
        return;
    }
    NSMutableDictionary *base = [NSMutableDictionary dictionary];
    if (toUsers.count) base[@"toUsers"] = toUsers;
    if (toGroups.count) base[@"toGroups"] = toGroups;

    void (^post)(NSString *, NSString *) = ^(NSString *remoteUrl, NSString *mimeType) {
        NSMutableDictionary *param = [base mutableCopy];
        param[@"messageList"] = @[QXQForwardMessageItem(content, remoteUrl, mimeType)];
        param[@"__localContent"] = content; // 仅本机用（写入自己那份），发请求前会去掉
        [self forwardMessage:param success:successBlock error:errorBlock];
    };

    if (![content isKindOfClass:FootChatMediaMessageContent.class]) {
        post(nil, nil);
        return;
    }
    // 合并转发：聊天记录编码成文件上传，拿到地址后一次交给服务器（原来是每个目标各发一次）。
    FootChatMediaMessageContent *media = (FootChatMediaMessageContent *)content;
    NSString *mimeType = [content isKindOfClass:FootChatCompositeMessageContent.class] ? @"application/json" : nil;
    if (media.remoteUrl.length) {
        post(media.remoteUrl, mimeType);
        return;
    }
    FootChatMediaMessagePayload *payload = (FootChatMediaMessagePayload *)[content encode];
    // 聊天记录较大时 encode 会把完整内容写到本地文件（localMediaPath），binaryContent 里只有前一部分；
    // 必须优先上传完整文件，否则接收方打开只能看到前几条。
    NSData *data = nil;
    NSString *fullPath = payload.localMediaPath.length ? payload.localMediaPath : media.localPath;
    if (fullPath.length) data = [NSData dataWithContentsOfFile:fullPath];
    if (data.length == 0) data = payload.binaryContent;
    if (data.length == 0 && payload.remoteMediaUrl.length) {
        media.remoteUrl = payload.remoteMediaUrl;
        post(media.remoteUrl, mimeType);
        return;
    }
    if (data.length == 0) {
        if (errorBlock) errorBlock(-5, @"聊天记录内容为空");
        return;
    }
    [[FootChatClientService sharedFootChatService] uploadFile:[NSString stringWithFormat:@"%@.json", NSUUID.UUID.UUIDString]
                                                         data:data
                                                     mimeType:mimeType ?: @"application/octet-stream"
                                                      success:^(NSString *remoteUrl) {
        media.remoteUrl = remoteUrl; // 再次转发同一份时复用
        post(remoteUrl, mimeType);
    } progress:^(long uploaded, long total) {
    } fail:^(int code, NSString *message) {
        if (errorBlock) errorBlock(code, message);
    }];
}

// 同时在途的发送数。逐个串行发 300 人要几分钟；全部并发又会一次打出几百个请求。
static const NSUInteger kLocalForwardConcurrency = 6;

- (void)sendLocalMessageContent:(FootChatMessageContent *)content
                        toUsers:(NSArray<NSString *> *)toUsers
                       toGroups:(NSArray<NSString *> *)toGroups
                     completion:(void(^)(NSArray<NSString *> *succeeded, NSArray<NSString *> *failed))completion {
    NSMutableArray<FootChatConversation *> *targets = [NSMutableArray array];
    for (NSString *userId in toUsers) {
        if (userId.length) [targets addObject:[FootChatConversation conversationWithType:Single_Type target:userId line:0]];
    }
    for (NSString *gid in toGroups) {
        if (gid.length) [targets addObject:[FootChatConversation conversationWithType:Group_Type target:gid line:0]];
    }
    if (!content || targets.count == 0) {
        if (completion) completion(@[], @[]);
        return;
    }

    NSMutableArray<NSString *> *succeeded = [NSMutableArray array];
    NSMutableArray<NSString *> *failed = [NSMutableArray array];
    // 第一个先发：它会上传聊天记录文件并把 remoteUrl 写回 content；其余直接复用地址，不再重复上传。
    __weak typeof(self) weakSelf = self;
    [self sendLocalContent:content to:targets.firstObject done:^(BOOL ok) {
        [(ok ? succeeded : failed) addObject:targets.firstObject.target];
        NSArray *rest = targets.count > 1 ? [targets subarrayWithRange:NSMakeRange(1, targets.count - 1)] : @[];
        if (rest.count == 0) {
            if (completion) completion(succeeded, failed);
            return;
        }
        __block NSUInteger next = 0, finished = 0;
        __block void (^startOne)(void);
        startOne = ^{
            if (next >= rest.count) return;
            FootChatConversation *conv = rest[next++];
            [weakSelf sendLocalContent:content to:conv done:^(BOOL ok2) {
                [(ok2 ? succeeded : failed) addObject:conv.target];
                finished++;
                if (finished == rest.count) {
                    startOne = nil; // 打断 block 自引用，全部结束后释放
                    if (completion) completion(succeeded, failed);
                } else {
                    startOne();
                }
            }];
        };
        for (NSUInteger i = 0; i < MIN(kLocalForwardConcurrency, rest.count); i++) startOne();
    }];
}

// 发给单个会话；done 在主线程回调。成功后立即补建会话行并让"消息"页刷新（刷新本身有防抖）。
- (void)sendLocalContent:(FootChatMessageContent *)content
                      to:(FootChatConversation *)conversation
                    done:(void(^)(BOOL ok))rawDone {
    // send: 可能同步回调 error 后返回 nil，也可能只返回 nil；保证 done 只调用一次。
    __block BOOL called = NO;
    void (^done)(BOOL) = ^(BOOL ok) {
        if (called) return;
        called = YES;
        if (rawDone) rawDone(ok);
    };
    __block FootChatMessage *sentMessage = nil;
    sentMessage = [[FootChatIMService sharedWFCIMService] send:conversation content:content success:^(long long messageUid, long long timestamp) {
        dispatch_async(dispatch_get_main_queue(), ^{
            // send: 只把消息写进 t_message，不建会话行；会话行原本要等服务端 WS 回推给自己才建。
            // 这里发送成功后直接按本地消息补建/更新会话，不依赖回推。
            FootChatMessage *stored = sentMessage.messageId > 0 ? [[FootChatIMService sharedWFCIMService] getMessage:sentMessage.messageId] : nil;
            // 服务端没返回 uid 时不能写：写入 messageUid=0 会与其他条冲突。
            if (stored && messageUid > 0) {
                // 发送成功只把 messageUid 写在内存里，库里仍是 0。直接拿库里的消息去写会把 messageUid=0 写回，
                // 而 t_message.messageUid 是 UNIQUE：第一条成功，之后每条都冲突、整个事务回滚，会话行建不出来。
                // 所以用回调里的真实 uid / 时间覆盖后再写，顺带把 uid 落库。
                stored.messageUid = messageUid;
                if (timestamp > 0) stored.serverTime = timestamp;
                stored.status = Message_Status_Sent;
                [[FootChatMessageStore sharedManager] storeMessageAndUpdateConversation:stored];
            }
            [[NSNotificationCenter defaultCenter] postNotificationName:@"kUnreadCountRefresh" object:nil];
            done(YES);
        });
    } error:^(int error_code) {
        dispatch_async(dispatch_get_main_queue(), ^{
            done(NO);
        });
    }];
    if (!sentMessage) {
        // send: 同步拒绝时可能不回调，这里兜底（done 内部去重）。
        dispatch_async(dispatch_get_main_queue(), ^{ done(NO); });
    }
}

#pragma mark - 社区

//当前用户是否具备发文章权限
- (void)communityArticlePublishPermission:(void(^)(BOOL canpublish))successBlock
                                    error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/community/article/publish-permission";
    [self post:path data:nil isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            NSDictionary *result = dict[@"result"];
            BOOL canpublish = [result[@"canPublish"] boolValue];
            if(successBlock) successBlock(canpublish);
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//发过文章的用户列表
- (void)communityArticleAuthors:(void(^)(NSArray<FootChatArticleAuthor *> *members))successBlock
                          error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/community/article/authors";
    [self post:path data:nil isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            NSArray *dics = dict[@"result"];
            if (![dics isKindOfClass:[NSArray class]]) dics = @[]; // 2026-11-11 result 为 null/非数组时 for-in 会崩
            NSMutableArray *groups = [NSMutableArray new];
            for (NSDictionary *dic in dics) {
                if (![dic isKindOfClass:[NSDictionary class]]) continue; // 2026-11-11 元素不是字典时跳过这一项
                FootChatArticleAuthor *user = [FootChatArticleAuthor mj_objectWithKeyValues:dic];
                if (user) [groups addObject:user];
            }
            if(successBlock) successBlock(groups);
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//某个用户下发布的文章列表
- (void)communityArticleList:(NSDictionary *)param
                     success:(void(^)(FootChatArticlePage *list))successBlock
                       error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/community/article/list";
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            NSDictionary *result = dict[@"result"];
            FootChatArticlePage *detail = [FootChatArticlePage mj_objectWithKeyValues:result];
            if(successBlock) successBlock(detail);
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}


//发布文章
- (void)communityArticleCreate:(NSDictionary *)param
                       success:(void(^)(void))successBlock
                         error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/community/article/create";
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//修改文章
- (void)communityArticleUpdate:(NSDictionary *)param
                       success:(void(^)(void))successBlock
                         error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/community/article/update";
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//删除文章（仅能删除本地发布的文章）
- (void)communityArticleDelete:(NSDictionary *)param
                       success:(void(^)(void))successBlock
                         error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/community/article/delete";
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            if(successBlock) successBlock();
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}


//文章详情
- (void)communityArticleDetail:(NSDictionary *)param
                       success:(void(^)(FootChatArticleModel *articleDetail))successBlock
                         error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/community/article/detail";
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            NSDictionary *result = dict[@"result"];
            FootChatArticleModel *detail = [FootChatArticleModel mj_objectWithKeyValues:result];
            if(successBlock) successBlock(detail);
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}


#pragma mark - 签到
//执行签到（按任务）
//对指定 taskId 执行当日签到；每个任务单独签到，同一任务同日重复调用会报「今日该任务已签到」。积分写入 points_account / points_change_log。响应含该任务连续签到天数（连续类任务）
//param: {"taskId": 2001}
- (void)signSubmit:(NSDictionary *)param
           success:(void(^)(FootChatCheckInResult *sign))successBlock
             error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/sign/submit";
    [self post:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            NSDictionary *result = dict[@"result"];
            FootChatCheckInResult *detail = [FootChatCheckInResult mj_objectWithKeyValues:result];
            if(successBlock) successBlock(detail);
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//执行补签
/*补签指定日期。约束：
    targetTimestamp 对应业务日必须是今天之前且处于任务生效区间内
    仅对 allowReSign=true 的任务生效
    补签会触发资源扣费，compensationStatus 返回其状态（PENDING 异步补偿）
 */
//param: {"targetTimestamp": 1714003200}
- (void)signResign:(NSDictionary *)param
           success:(void(^)(FootChatCheckInRepairResult *resign))successBlock
             error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/sign/re-sign";
    [self post:path data:nil isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            NSDictionary *result = dict[@"result"];
            FootChatCheckInRepairResult *detail = [FootChatCheckInRepairResult mj_objectWithKeyValues:result];
            if(successBlock) successBlock(detail);
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//获取签到任务列表及进度
//返回当前用户可见的有效签到任务及其进度快照（各任务含近 7 天记录、状态等）及积分总数。前端进入签到页时调用一次即可；签到/补签后需要刷新
- (void)signTasks:(void(^)(FootChatCheckInTaskList *tasks))successBlock
            error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/sign/tasks";
    [self get:path data:nil isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            NSDictionary *result = dict[@"result"];
            FootChatCheckInTaskList *detail = [FootChatCheckInTaskList mj_objectWithKeyValues:result];
            if(successBlock) successBlock(detail);
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//分页查询签到历史
//按时间倒序返回当前用户的签到历史；可选按 taskId 或 taskCode 过滤（同时传时以 taskId 为准）
//param: {"pageNo": 1,"pageSize": 20,"taskCode": "","taskId": ""}

- (void)signHistory:(NSDictionary *)param
            success:(void(^)(FootChatCheckInHistoryPage *history))successBlock
              error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/sign/history";
    [self get:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            NSDictionary *result = dict[@"result"];
            FootChatCheckInHistoryPage *detail = [FootChatCheckInHistoryPage mj_objectWithKeyValues:result];
            if(successBlock) successBlock(detail);
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

//积分变更明细
//按时间倒序返回当前用户的积分变动记录，包括签到、补签、后台调整等来源
//param: {"pageNo": 1,"pageSize": 20}

- (void)pointsHistory:(NSDictionary *)param
              success:(void(^)(FootChatCheckInPointsPage *history))successBlock
                error:(void(^)(int errCode, NSString *message))errorBlock {
    NSString *path = @"/points/history";
    [self get:path data:param isLogin:NO success:^(NSDictionary *dict) {
        if([dict[@"code"] intValue] == 0) {
            NSDictionary *result = dict[@"result"];
            FootChatCheckInPointsPage *detail = [FootChatCheckInPointsPage mj_objectWithKeyValues:result];
            if(successBlock) successBlock(detail);
        } else {
            errorBlock([dict[@"code"] intValue], dict[@"message"]);
        }
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

#pragma mark - 通用接口  1206新增

- (void)requestUrl:(NSString *)url params:(id)params success:(void(^)(NSDictionary *dict))successBlock error:(void(^)(int errCode, NSString *message))errorBlock {
    [self post:url data:params isLogin:YES success:^(NSDictionary *dict) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if ([dict[@"code"] intValue] == 0) {
                if(successBlock) successBlock(dict);
            } else {
                NSString *errorStr = dict[@"message"] ? dict[@"message"] : @"error";
                if(errorBlock) errorBlock([dict[@"code"] intValue], errorStr);
            }
        });
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}

- (void)requestUrlNoLogin:(NSString *)url params:(id)params success:(void(^)(NSDictionary *dict))successBlock error:(void(^)(int errCode, NSString *message))errorBlock {
    [self post:url data:params isLogin:NO success:^(NSDictionary *dict) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if ([dict[@"code"] intValue] == 0) {
                if(successBlock) successBlock(dict);
            } else {
                NSString *errorStr = dict[@"message"] ? dict[@"message"] : @"error";
                if(errorBlock) errorBlock([dict[@"code"] intValue], errorStr);
            }
        });
    } error:^(NSError * _Nonnull error) {
        if(errorBlock) errorBlock(-1, error.localizedDescription);
    }];
}


- (void)uploadFile:(NSString *)url
            images:(NSArray<UIImage *> *)images
           progress:(void(^)(int sentcount, int total))progressBlock
            success:(void(^)(NSString *url))successBlock
             error:(void(^)(NSString *errorMsg))errorBlock {
    dispatch_async(dispatch_get_global_queue(0, 0), ^{
        AFHTTPSessionManager *manager = [AFHTTPSessionManager manager];
        manager.responseSerializer.acceptableContentTypes = [NSSet setWithObject:@"application/json"];
        
        //在调用其他接口时需要把cookie传给后台，也就是设置cookie的过程
        NSString *authToken = [self getAppServiceAuthToken];
        if(authToken.length) {
            [manager.requestSerializer setValue:authToken forHTTPHeaderField:AUTHORIZATION_HEADER];
        } else {
            NSData *cookiesdata = [self getAppServiceCookies];//url和登录时传的url 是同一个
            if([cookiesdata length]) {
                NSArray *cookies = [NSKeyedUnarchiver unarchiveObjectWithData:cookiesdata];
                NSHTTPCookie *cookie;
                for (cookie in cookies) {
                    [[NSHTTPCookieStorage sharedHTTPCookieStorage] setCookie:cookie];
                }
            }
        }
        NSString *postUrl = [APP_SERVER_ADDRESS stringByAppendingFormat:@"%@", url];
        NSLog(@"url====%@",postUrl);
        [manager
         POST:postUrl
         parameters:nil constructingBodyWithBlock:^(id<AFMultipartFormData>  _Nonnull formData) {
            if (images.count <= 0) {
                return;
            }
            for (UIImage *img in images) {
                NSData *data = UIImageJPEGRepresentation(img, 0.3);
                [formData appendPartWithFileData:data name:@"file" fileName:@"image.png" mimeType:@"image/jpeg"];
            }
        } progress:^(NSProgress * progress) {
            if (progressBlock) {
                progressBlock((int)progress.completedUnitCount, (int)progress.totalUnitCount);
            }
        } success:^(NSURLSessionDataTask * _Nonnull task, id  _Nullable responseObject) {
            if ([responseObject isKindOfClass:[NSDictionary class]]) {
                NSDictionary *dict = (NSDictionary *)responseObject;
                NSLog(@"responseObject==%@",responseObject);
                if ([dict[@"code"] intValue] == 0) {
                    NSDictionary *resultDic = dict[@"result"];
                    if (resultDic.count) {
                        successBlock(resultDic[@"url"]);
                        return;
                    }
                }
            }
            errorBlock(@"服务器响应错误");
        }
         failure:^(NSURLSessionDataTask * _Nullable task, NSError * _Nonnull error) {
            NSLog(@"上传失败：%@", error);
            errorBlock(error.localizedFailureReason);
        }];
    });
}

#pragma mark - Authenticator 双重验证（2026-11-27）
// 接口说明见 customer-authenticator-api.md。返回里的 secret/otpauthUri 是绑定密钥，不打印、不落盘。

- (void)qxq_captureAuthenticatorChallenge:(NSDictionary *)dict {
    id result = [dict isKindOfClass:NSDictionary.class] ? dict[@"result"] : nil;
    if ([dict[@"code"] intValue] == 1201 && [result isKindOfClass:NSDictionary.class]) {
        self.pendingAuthenticatorChallenge = result;
    } else {
        self.pendingAuthenticatorChallenge = nil;
    }
}

// 业务成功时回调 result 字典（不是字典时给空字典），否则回调业务码和提示。
- (void)qxq_authenticatorPost:(NSString *)path
                         body:(nullable NSDictionary *)body
                      success:(void(^)(NSDictionary *result))successBlock
                        error:(void(^)(int errCode, NSString *message))errorBlock {
    [self post:path data:body isLogin:NO success:^(NSDictionary *dict) {
        if ([dict[@"code"] intValue] == 0) {
            id result = dict[@"result"];
            if (successBlock) successBlock([result isKindOfClass:NSDictionary.class] ? result : @{});
        } else {
            NSString *message = [dict[@"message"] isKindOfClass:NSString.class] ? dict[@"message"] : @"";
            if (errorBlock) errorBlock([dict[@"code"] intValue], message);
        }
    } error:^(NSError * _Nonnull error) {
        if (errorBlock) errorBlock(-1, error.localizedDescription ?: @"");
    }];
}

- (void)authenticatorVerifyLogin:(NSString *)challengeToken
                            code:(NSString *)code
                         success:(void(^)(NSString *userId, NSString *token, NSString *websocketToken))successBlock
                           error:(void(^)(int errCode, NSString *message))errorBlock {
    WS(weakself)
    NSDictionary *params = @{@"challengeToken": challengeToken ?: @"", @"code": code ?: @""};
    // isLogin:YES 与普通登录一致（保存鉴权响应头/cookie）
    [self post:@"/authenticator/verify" data:params isLogin:YES success:^(NSDictionary *dict) {
        if ([dict[@"code"] intValue] == 0) {
            weakself.pendingAuthenticatorChallenge = nil;
            [weakself respone:dict success:^(NSString *userId, NSString *token, NSString *websocketToken, BOOL newUser, NSString *resetCode) {
                if (successBlock) successBlock(userId, token, websocketToken);
            }];
        } else {
            NSString *message = [dict[@"message"] isKindOfClass:NSString.class] ? dict[@"message"] : @"";
            if (errorBlock) errorBlock([dict[@"code"] intValue], message);
        }
    } error:^(NSError * _Nonnull error) {
        if (errorBlock) errorBlock(-1, error.localizedDescription ?: @"");
    }];
}

- (void)authenticatorSettings:(void(^)(NSDictionary *result))successBlock
                        error:(void(^)(int errCode, NSString *message))errorBlock {
    [self get:@"/authenticator/settings" data:nil isLogin:NO success:^(NSDictionary *dict) {
        if ([dict[@"code"] intValue] == 0) {
            id result = dict[@"result"];
            if (successBlock) successBlock([result isKindOfClass:NSDictionary.class] ? result : @{});
        } else {
            NSString *message = [dict[@"message"] isKindOfClass:NSString.class] ? dict[@"message"] : @"";
            if (errorBlock) errorBlock([dict[@"code"] intValue], message);
        }
    } error:^(NSError * _Nonnull error) {
        if (errorBlock) errorBlock(-1, error.localizedDescription ?: @"");
    }];
}

- (void)authenticatorPrepareBinding:(NSString *)oldCode
                            success:(void(^)(NSDictionary *result))successBlock
                              error:(void(^)(int errCode, NSString *message))errorBlock {
    // 首次绑定无请求体；换绑时带原动态码
    NSDictionary *body = oldCode.length ? @{@"code": oldCode} : nil;
    [self qxq_authenticatorPost:@"/authenticator/binding" body:body success:successBlock error:errorBlock];
}

- (void)authenticatorConfirmBinding:(NSString *)challengeToken
                               code:(NSString *)code
                            success:(void(^)(NSDictionary *result))successBlock
                              error:(void(^)(int errCode, NSString *message))errorBlock {
    [self qxq_authenticatorPost:@"/authenticator/binding/verify"
                           body:@{@"challengeToken": challengeToken ?: @"", @"code": code ?: @""}
                        success:successBlock error:errorBlock];
}

- (void)authenticatorDisable:(NSString *)code
                     success:(void(^)(NSDictionary *result))successBlock
                       error:(void(^)(int errCode, NSString *message))errorBlock {
    [self qxq_authenticatorPost:@"/authenticator/disable" body:@{@"code": code ?: @""} success:successBlock error:errorBlock];
}

@end

@interface AppService (QXQContactsService) <QXQContactsService>
@end

@implementation AppService (QXQContactsService)

- (void)contactsFriendList:(void (^)(NSArray<FootChatUserInfo *> *, BOOL))successBlock
                     error:(QXQContactsErrorBlock)errorBlock {
    [[FootChatUserService shared] getMyFriendList:NO success:successBlock error:errorBlock];
}

- (void)contactsGroupMembers:(NSString *)groupId
                     success:(void (^)(NSArray<FootChatGroupMember *> *))successBlock
                       error:(QXQContactsErrorBlock)errorBlock {
    [[FootChatGroupService shared] getGroupMembers:groupId forceUpdate:NO success:successBlock error:errorBlock];
}

- (NSDictionary<NSString *, NSArray<FootChatUserInfo *> *> *)contactsSortedUsers:(NSArray<FootChatUserInfo *> *)users {
    return [FootChatContactsVC sortedArrayWithPinYinDic:users] ?: @{};
}

- (id)contactsShowLoadingInView:(UIView *)view text:(NSString *)text {
    MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:view animated:YES];
    hud.label.text = text;
    [hud showAnimated:YES];
    return hud;
}

- (void)contactsHideLoading:(id)token {
    if ([token isKindOfClass:MBProgressHUD.class]) {
        [(MBProgressHUD *)token hideAnimated:YES];
    }
}

- (void)contactsShowMessage:(NSString *)message inView:(UIView *)view {
    MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:view animated:YES];
    hud.mode = MBProgressHUDModeText;
    hud.label.text = message;
    hud.offset = CGPointMake(0.f, MBProgressMaxOffset);
    [hud hideAnimated:YES afterDelay:1.f];
}

- (void)contactsShowSuccess:(NSString *)message {
    [SVProgressHUD showSuccessWithStatus:message];
}

@end
