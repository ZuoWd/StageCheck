//
//  FootChatUserService.m
//  WildFireChat
//
//  Created by wtb on 2025/9/4.
//  Copyright © 2025 WildFireChat. All rights reserved.
//

#import "FootChatUserService.h"
#import "AppService.h"
#import <WFChatClient/WKDB.h>
#import <WFChatClient/FootChatSocketService.h>
static FootChatUserService *shareduserton = nil;

static dispatch_queue_t QXQFriendImportQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("com.qxq.friend.import", DISPATCH_QUEUE_SERIAL); });
    return queue;
}

@interface FootChatUserService ()
@property(nonatomic) BOOL friendLoadInFlight;
@property(nonatomic) BOOL friendLoadPending;
@property(nonatomic) NSUInteger friendLoadGeneration;
@property(nonatomic, copy) NSString *friendLoadUserId;
@property(nonatomic, weak) WKFMDatabaseQueue *friendLoadDatabaseQueue;
@property(nonatomic, copy) NSString *deferredFriendRefreshUserId;
// 远端好友变更通知在短时间内合并，避免连续通知分别发起 /friend/list。
@property(nonatomic) BOOL friendRefreshDebounceScheduled;
// getMyFriendList:YES 正在请求 /friend/list 时，后来的调用排队等同一个结果，不再重复请求全量好友列表
@property(nonatomic, strong) NSMutableArray *friendListWaiters;
@property(nonatomic, copy) NSString *friendListWaitersUserId;
// 2026-12-05 消息里缺资料的用户，节流合并后批量拉取
@property(nonatomic, strong) NSMutableSet<NSString *> *pendingNameUserIds;
@property(nonatomic) BOOL nameUserIdsFlushScheduled;
@end

@implementation FootChatUserService
- (instancetype)init {
    if ((self = [super init])) {
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(flushDeferredFriendRefresh)
                                                   name:@"LoadWsEnd" object:nil];
        // 2026-12-05 同步期间就预加载会话相关用户资料，避免同步阶段名字查不到显示 UID。
        // 开始时拉一次（会话列表此刻可能还没补全，但已有部分），结束时再拉一次补齐。
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(preloadConversationUsers)
                                                   name:@"LoadWsStart" object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(preloadConversationUsers)
                                                   name:@"LoadWsEnd" object:nil];
        // 2026-12-05 同步/收消息过程中，消息里出现本地没有资料的用户时立刻补齐，避免界面显示 UID
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onMessagesNeedUserInfo:)
                                                   name:kFootChatMessagesNeedUserInfo object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(flushDeferredFriendRefresh)
                                                   name:kConnectionStatusChanged object:nil];
    }
    return self;
}

- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; }

// 2026-12-05 收消息/补拉时报告的用户 ID：本地缺资料的立刻批量拉，节流 0.5 秒合并。
- (void)onMessagesNeedUserInfo:(NSNotification *)notification {
    NSArray<NSString *> *userIds = notification.userInfo[@"userIds"];
    if (userIds.count == 0) return;
    @synchronized (self) {
        if (!_pendingNameUserIds) _pendingNameUserIds = [NSMutableSet set];
        [_pendingNameUserIds addObjectsFromArray:userIds];
        if (_nameUserIdsFlushScheduled) return;
        _nameUserIdsFlushScheduled = YES;
    }
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [weakSelf flushNameUserIds];
    });
}

- (void)flushNameUserIds {
    NSArray<NSString *> *missing = nil;
    @synchronized (self) {
        _nameUserIdsFlushScheduled = NO;
        if (_pendingNameUserIds.count == 0) return;
        NSMutableArray *todo = [NSMutableArray array];
        for (NSString *uid in _pendingNameUserIds) {
            FootChatUserInfo *user = [[FootChatUserStore sharedManager] getUserInfo:uid];
            if (!user || (!user.displayName.length && !user.name.length && !user.alias.length && !user.finalName.length)) {
                [todo addObject:uid];
            }
        }
        [_pendingNameUserIds removeAllObjects];
        missing = todo;
    }
    if (missing.count == 0) return;
    for (NSUInteger i = 0; i < missing.count; i += 50) {
        NSArray<NSString *> *chunk = [missing subarrayWithRange:NSMakeRange(i, MIN(50, missing.count - i))];
        [[AppService sharedAppService] getUserInfos:chunk success:^(NSArray<FootChatUserInfo *> *users) {
            [[FootChatUserStore sharedManager] insertOrUpdateUserInfos:users];
            [[NSNotificationCenter defaultCenter] postNotificationName:kUserInfoUpdated
                                                                object:nil
                                                              userInfo:@{@"userInfoList": users ?: @[]}];
        } error:nil];
    }
}

- (void)preloadConversationUsers {
    // 2026-12-05 消息同步结束后，从会话列表收集单聊目标和群聊最后一条消息的发送者，
    // 本地没有资料的批量拉一次（与 Mac PreloadMgr.step4 一致）。失败不影响后续使用。
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSArray<FootChatConversationInfo *> *conversations =
            [[FootChatIMService sharedWFCIMService] getConversationInfos:@[@(Single_Type), @(Group_Type)] lines:@[@(0)]];
        NSMutableSet<NSString *> *needUserIds = [NSMutableSet set];
        for (FootChatConversationInfo *info in conversations) {
            if (info.conversation.type == Single_Type) {
                if (info.conversation.target.length) [needUserIds addObject:info.conversation.target];
            } else if (info.conversation.type == Group_Type && info.lastMessage.fromUser.length) {
                [needUserIds addObject:info.lastMessage.fromUser];
            }
        }
        NSMutableArray<NSString *> *missing = [NSMutableArray array];
        for (NSString *uid in needUserIds) {
            FootChatUserInfo *user = [[FootChatUserStore sharedManager] getUserInfo:uid];
            if (!user || (!user.displayName.length && !user.name.length && !user.alias.length && !user.finalName.length)) {
                [missing addObject:uid];
            }
        }
        if (missing.count == 0) return;
        NSLog(@"[Preload] 会话相关用户资料缺失 %lu 个", (unsigned long)missing.count);
        for (NSUInteger i = 0; i < missing.count; i += 50) {
            NSRange range = NSMakeRange(i, MIN(50, missing.count - i));
            NSArray<NSString *> *chunk = [missing subarrayWithRange:range];
            [[AppService sharedAppService] getUserInfos:chunk success:^(NSArray<FootChatUserInfo *> *users) {
                [[FootChatUserStore sharedManager] insertOrUpdateUserInfos:users];
                [[NSNotificationCenter defaultCenter] postNotificationName:kUserInfoUpdated
                                                                    object:nil
                                                                  userInfo:@{@"userInfoList": users ?: @[]}];
            } error:nil];
        }
    });
}

- (void)refreshFriendsForRemoteEvent {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self refreshFriendsForRemoteEvent]; });
        return;
    }
    NSString *userId = [NSUserDefaults.standardUserDefaults stringForKey:@"savedUserId"];
    if (userId.length == 0) return;
    if ([FootChatSocketService sharedInstance].processingRemoteHistory) {
        self.deferredFriendRefreshUserId = userId;
        return;
    }
    self.deferredFriendRefreshUserId = nil;
    if (self.friendRefreshDebounceScheduled) return;
    self.friendRefreshDebounceScheduled = YES;
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) self = weakSelf;
        self.friendRefreshDebounceScheduled = NO;
        if (!self) return;
        NSString *currentUserId = [NSUserDefaults.standardUserDefaults stringForKey:@"savedUserId"];
        if (![userId isEqualToString:currentUserId]) return;
        [self loadAllFriend];
    });
}

- (void)flushDeferredFriendRefresh {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self flushDeferredFriendRefresh]; });
        return;
    }
    if (!self.deferredFriendRefreshUserId) return;
    NSString *userId = [NSUserDefaults.standardUserDefaults stringForKey:@"savedUserId"];
    if (![self.deferredFriendRefreshUserId isEqualToString:userId]) {
        self.deferredFriendRefreshUserId = nil;
        return;
    }
    FootChatSocketService *socket = [FootChatSocketService sharedInstance];
    if (socket.processingRemoteHistory || !socket.isLogined) return;
    self.deferredFriendRefreshUserId = nil;
    [self loadAllFriend];
}

+ (FootChatUserService *)shared {
    if (shareduserton == nil) {
        @synchronized (self) {
            if (shareduserton == nil) {
                shareduserton = [[FootChatUserService alloc] init];
            }
        }
    }

    return shareduserton;
}



//登录后就默认加载一次(包括文件传输助手，群通知用于会话列表)
- (void)loadAllFriend {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self loadAllFriend]; });
        return;
    }
    NSString *userId = [NSUserDefaults.standardUserDefaults stringForKey:@"savedUserId"];
    if (userId.length == 0) return;
    WKFMDatabaseQueue *queue = [WKDB sharedDB].dbQueue;
    if (![self.friendLoadUserId isEqualToString:userId] || self.friendLoadDatabaseQueue != queue) {
        self.friendLoadGeneration++;
        self.friendLoadInFlight = NO;
        self.friendLoadPending = NO;
        self.friendLoadUserId = userId;
        self.friendLoadDatabaseQueue = queue;
    }
    if (self.friendLoadInFlight) { self.friendLoadPending = YES; return; }
    self.friendLoadInFlight = YES;
    NSUInteger generation = ++self.friendLoadGeneration;
    void (^finish)(BOOL) = ^(BOOL imported) {
        if (generation != self.friendLoadGeneration) return;
        self.friendLoadInFlight = NO;
        BOOL current = [userId isEqualToString:[NSUserDefaults.standardUserDefaults stringForKey:@"savedUserId"]] && queue == [WKDB sharedDB].dbQueue;
        if (imported && current) [[NSNotificationCenter defaultCenter] postNotificationName:kMessageUpdated object:nil];
        BOOL pending = self.friendLoadPending;
        self.friendLoadPending = NO;
        if (pending && current) [self loadAllFriend];
    };
    [[AppService sharedAppService] friendList:^(NSArray<FootChatUserInfo *> * _Nonnull friends) {
        dispatch_async(QXQFriendImportQueue(), ^{
            @autoreleasepool {
#if DEBUG
                CFAbsoluteTime began = CFAbsoluteTimeGetCurrent();
#endif
                NSArray *imported = [[FootChatUserStore sharedManager] replaceFriendSnapshot:friends
                    includeSpecialUsers:YES userId:userId databaseQueue:queue];
#if DEBUG
                NSLog(@"[Friend import] count=%lu elapsedMs=%.1f background=%d", (unsigned long)friends.count,
                      (CFAbsoluteTimeGetCurrent() - began) * 1000, !NSThread.isMainThread);
#endif
                dispatch_async(dispatch_get_main_queue(), ^{ finish(imported != nil); });
            }
        });
    } error:^(int errCode, NSString * _Nonnull message) {
        finish(NO);
    }];
}

//获取所有好友
- (void)getMyFriendList:(BOOL)refresh
                success:(void(^)(NSArray<FootChatUserInfo *> *users, BOOL isCache))successBlock
                  error:(void(^)(int errorCode, NSString *message))errorBlock {
    NSString *userId = [NSUserDefaults.standardUserDefaults stringForKey:@"savedUserId"];
    WKFMDatabaseQueue *queue = [WKDB sharedDB].dbQueue;
    dispatch_async(QXQFriendImportQueue(), ^{
        @autoreleasepool {
            if (![userId isEqualToString:[NSUserDefaults.standardUserDefaults stringForKey:@"savedUserId"]] || queue != [WKDB sharedDB].dbQueue) return;
            NSArray *users = [[FootChatUserStore sharedManager] getAllFriendInfos];
            dispatch_async(dispatch_get_main_queue(), ^{
                if ([userId isEqualToString:[NSUserDefaults.standardUserDefaults stringForKey:@"savedUserId"]] && queue == [WKDB sharedDB].dbQueue && successBlock) successBlock(users, YES);
            });
        }
    });
    if (refresh) {
        // 合并并发请求：已有同一账号的 /friend/list 在途时，只登记回调，等那次结果一起返回。
        // 原来通讯录页显示、好友变动通知、会话页刷新等几乎同时触发时，会并发几次全量好友列表请求。
        NSDictionary *waiter = @{ @"s": successBlock ? [successBlock copy] : (id)NSNull.null,
                                  @"e": errorBlock ? [errorBlock copy] : (id)NSNull.null };
        void (^enqueue)(void) = ^{
            if (self.friendListWaiters && [self.friendListWaitersUserId isEqualToString:userId]) {
                [self.friendListWaiters addObject:waiter];
                return;
            }
            self.friendListWaiters = [NSMutableArray arrayWithObject:waiter];
            self.friendListWaitersUserId = userId;
            void (^finishAll)(NSArray *, int, NSString *) = ^(NSArray *list, int code, NSString *msg) {
                NSArray *waiters = [self.friendListWaitersUserId isEqualToString:userId] ? [self.friendListWaiters copy] : @[];
                if ([self.friendListWaitersUserId isEqualToString:userId]) {
                    self.friendListWaiters = nil;
                    self.friendListWaitersUserId = nil;
                }
                if (![userId isEqualToString:[NSUserDefaults.standardUserDefaults stringForKey:@"savedUserId"]] || queue != [WKDB sharedDB].dbQueue) return;
                for (NSDictionary *w in waiters) {
                    void (^ok)(NSArray *, BOOL) = w[@"s"] == NSNull.null ? nil : w[@"s"];
                    void (^fail)(int, NSString *) = w[@"e"] == NSNull.null ? nil : w[@"e"];
                    if (list) { if (ok) ok(list, NO); }
                    else if (fail) fail(code, msg);
                }
            };
            [[AppService sharedAppService] friendList:^(NSArray<FootChatUserInfo *> * _Nonnull friends) {
                dispatch_async(QXQFriendImportQueue(), ^{
                    @autoreleasepool {
                        NSArray *userList = [[FootChatUserStore sharedManager] replaceFriendSnapshot:friends
                            includeSpecialUsers:NO userId:userId databaseQueue:queue];
                        dispatch_async(dispatch_get_main_queue(), ^{
                            finishAll(userList, -1, @"好友缓存更新失败");
                        });
                    }
                });
            } error:^(int errCode, NSString * _Nonnull message) {
                dispatch_async(dispatch_get_main_queue(), ^{ finishAll(nil, errCode, message); });
            }];
        };
        if (NSThread.isMainThread) enqueue(); else dispatch_async(dispatch_get_main_queue(), enqueue);
    }
}

// 2026-12-08 单个用户从服务器拉回后存库；头像、名字、备注有变化时发 kUserInfoUpdated（带 userInfoList）。
// 原来只存库不通知：聊天消息格子的发送人资料有内存缓存（FootChatMessageCell），只在收到这个通知时清空，
// 好友换头像后聊天页顶部（直接用接口返回）是新头像，消息格子一直是旧头像，退出重进也不变。
// 只在确实变化时通知，避免监听方再次请求形成循环。
- (void)qxq_storeUserInfoAndNotifyIfChanged:(FootChatUserInfo *)userInfo {
    if (userInfo.userId.length == 0) return;
    FootChatUserInfo *old = [[FootChatUserStore sharedManager] getUserInfo:userInfo.userId];
    [[FootChatUserStore sharedManager] insertOrUpdateUserInfo:userInfo];
    BOOL changed = !old ||
        ![(old.portrait ?: @"") isEqualToString:(userInfo.portrait ?: @"")] ||
        ![(old.displayName ?: @"") isEqualToString:(userInfo.displayName ?: @"")] ||
        ![(old.alias ?: @"") isEqualToString:(userInfo.alias ?: @"")] ||
        ![(old.name ?: @"") isEqualToString:(userInfo.name ?: @"")];
    if (!changed) return;
    void (^post)(void) = ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:kUserInfoUpdated
                                                            object:nil
                                                          userInfo:@{@"userInfoList": @[userInfo]}];
    };
    if (NSThread.isMainThread) post(); else dispatch_async(dispatch_get_main_queue(), post);
}

- (void)getUserInfo:(NSString *)userId
            refresh:(BOOL)refresh
            success:(void(^)(FootChatUserInfo *userInfo))successBlock
              error:(void(^)(int errorCode, NSString *message))errorBlock {
    if (!userId.length) {
        if (errorBlock) errorBlock(-1, @"userId 为空");
        return;
    }
    
    // 先从本地数据库查, 查询用户表
    FootChatUserInfo *user = [[FootChatUserStore sharedManager] getUserInfo:userId];
    // 回调本地数据（即使是空也先回调一次）
    if (successBlock) {
        dispatch_async(dispatch_get_main_queue(), ^{
            successBlock(user);
        });
    }
    
    if (refresh) {
        [[AppService sharedAppService] getUserInfo:userId
                                           success:^(FootChatUserInfo * _Nonnull userInfo) {
            // 存数据库（资料有变化时通知，见 qxq_storeUserInfoAndNotifyIfChanged:）
            [self qxq_storeUserInfoAndNotifyIfChanged:userInfo];
            if (successBlock) {
                successBlock(userInfo);
            }
        } error:^(int errCode, NSString * _Nonnull message) {
            if (errorBlock) errorBlock(errCode, message);
        }];
    } else {
    }
}

//直接从服务器获取刷新
- (void)getUserInfo:(NSString *)userId
            success:(void(^)(FootChatUserInfo *userInfo))successBlock
              error:(void(^)(int errorCode, NSString *message))errorBlock {
    // 2026-11-30 与上面带 refresh 的版本一致：userId 为空不请求（原来直接传给 AppService，会崩）
    if (!userId.length) {
        if (errorBlock) errorBlock(-1, @"userId 为空");
        return;
    }
    [[AppService sharedAppService] getUserInfo:userId
                                       success:^(FootChatUserInfo * _Nonnull userInfo) {
        // 存数据库（资料有变化时通知，见 qxq_storeUserInfoAndNotifyIfChanged:）
        [self qxq_storeUserInfoAndNotifyIfChanged:userInfo];
        if (successBlock) {
            successBlock(userInfo);
        }
    } error:^(int errCode, NSString * _Nonnull message) {
        if (errorBlock) errorBlock(errCode, message);
    }];
}


- (void)getUserInfo:(NSString *)userId
            inGroup:(NSString *)groupId
            refresh:(BOOL)refresh
            success:(void(^)(FootChatUserInfo *userInfo))successBlock
              error:(void(^)(int errorCode, NSString *message))errorBlock {
    if (!userId.length) {
        if (errorBlock) errorBlock(-1, @"userId 为空");
        return;
    }
    
    // 先从本地数据库查, 查询用户表
    FootChatUserInfo *user = [[FootChatUserStore sharedManager] getUserInfo:userId inGroup:groupId];
    // 回调本地数据（即使是空也先回调一次）
    if (successBlock) {
        dispatch_async(dispatch_get_main_queue(), ^{
            successBlock(user);
        });
    }

    // 如果需要刷新，从服务器拉取
    if (refresh) {
        [[AppService sharedAppService] getUserInfo:userId
                                           success:^(FootChatUserInfo * _Nonnull userInfo) {
            // 存数据库（资料有变化时通知，见 qxq_storeUserInfoAndNotifyIfChanged:）
            [self qxq_storeUserInfoAndNotifyIfChanged:userInfo];
            // 如果是群内，查群成员表，补充 groupAlias
            if (groupId.length > 0 && userInfo) {
                [[AppService sharedAppService] getGroupMember:groupId
                                                     memberId:userId
                                                      success:^(FootChatGroupMember * _Nonnull member) {
                    userInfo.groupAlias = member.alias;
                    if (successBlock) {
                        successBlock(userInfo);
                    }
                } error:^(int errCode, NSString * _Nonnull message) {
                    
                }];
            }
        } error:^(int errCode, NSString * _Nonnull message) {
            if (errorBlock) errorBlock(errCode, message);
        }];
    } else {

    }
}

//从群里批量获取个人信息
- (void)getUserInfos:(NSArray<NSString *> *)userIds
             inGroup:(NSString *)groupId
             refresh:(BOOL)refresh
             success:(void(^)(NSArray<FootChatUserInfo *> *users))successBlock
               error:(void(^)(int errorCode, NSString *message))errorBlock {
    if (refresh) {
        [[AppService sharedAppService] getUserInfos:userIds
                                            success:^(NSArray<FootChatUserInfo *> * _Nonnull users) {
            [[FootChatUserStore sharedManager] saveGroupMembers:groupId members:users];
            users = [[FootChatUserStore sharedManager] getUserInfos:userIds inGroup:groupId];
            if (successBlock) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    successBlock(users);
                });
            }
        } error:^(int errCode, NSString * _Nonnull message) {
            
        }];
    } else {
        // 先从本地数据库查, 查询用户表
        NSArray *users = [[FootChatUserStore sharedManager] getUserInfos:userIds inGroup:groupId];
        // 回调本地数据（即使是空也先回调一次）
        if (successBlock) {
            dispatch_async(dispatch_get_main_queue(), ^{
                successBlock(users);
            });
        }
    }
}
@end
