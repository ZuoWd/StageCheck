//
//  FootChatGroupService.m
//  WildFireChat
//
//  Created by wtb on 2025/9/4.
//  Copyright © 2025 WildFireChat. All rights reserved.
//

#import "FootChatGroupService.h"
#import "FootChatNetworkService.h"
#import <WFChatClient/FootChatSocketService.h>
#import "WFCConfig.h"
static FootChatGroupService *sharedton = nil;

@interface FootChatGroupService ()
@property (nonatomic, strong) NSMutableDictionary *memberRequests;
@property (nonatomic, strong) NSMutableDictionary *memberRefreshTimes;
@property (nonatomic, strong) NSMutableDictionary *memberGenerations;
// 请求期间成员变化导致的补查次数，防止大群成员频繁变动时无限重拉（每次数 MB）
@property (nonatomic, strong) NSMutableDictionary *memberRetryCounts;
// 2026-11-16 本会话里拉过完整名单（接口确认过 hash，一致或全量都算）的群，用于让 forceUpdate:YES 跳过短期内重复请求
// 和安卓端一致：成员变更的推送不触发整群重拉，等下一次用户主动操作拉取
@property (nonatomic, strong) NSMutableSet<NSString *> *memberFullSnapshotGroups;
@end

@implementation FootChatGroupService
- (instancetype)init {
    if ((self = [super init])) {
        _memberRequests = [NSMutableDictionary dictionary];
        _memberRefreshTimes = [NSMutableDictionary dictionary];
        _memberGenerations = [NSMutableDictionary dictionary];
        _memberRetryCounts = [NSMutableDictionary dictionary];
        _memberFullSnapshotGroups = [NSMutableSet set];
        // 远端成员通知只标记本群需要下次同步，不在通知回调里发网络请求。
        // 各页面的通知处理只读本地；页面再次进入时由 getCachedGroupMembers 统一决定是否同步。
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(onRemoteGroupMemberUpdated:)
                                                     name:kGroupMemberUpdated
                                                   object:nil];
    }
    return self;
}

- (void)onRemoteGroupMemberUpdated:(NSNotification *)notification {
    NSString *groupId = [notification.object isKindOfClass:NSString.class] ? notification.object : nil;
    if (groupId.length == 0) return;
    // 只使缓存失效，不调用任何网络接口。页面通知处理器仍可安全地刷新本地 UI。
    [self markGroupMembersSnapshotStale:groupId];
}

- (NSString *)memberCacheKey:(NSString *)groupId {
    return [NSString stringWithFormat:@"%@|%@|/group/members|gid=%@", APP_SERVER_ADDRESS,
            [[NSUserDefaults standardUserDefaults] stringForKey:@"savedUserId"] ?: @"", groupId];
}

// 2026-11-16 用于转让群主、解散群、本端发起的加人/踢人成功后清除快照，强制下次打开相关页面时重新拉取。
// 单条群通知不调用这个方法（避免大群连续通知导致雪崩）。
- (void)markGroupMembersSnapshotStale:(NSString *)groupId {
    if (groupId.length == 0) return;
    NSString *key = [self memberCacheKey:groupId];
    @synchronized (self) {
        [self.memberRefreshTimes removeObjectForKey:key];
        [self.memberFullSnapshotGroups removeObject:key];
        self.memberGenerations[key] = @([self.memberGenerations[key] unsignedIntegerValue] + 1);
    }
}

// 2026-11-16 当前会话内是否已经拉过该群的完整名单（或接口确认过 hash 没变）。
- (BOOL)hasRecentFullMemberSnapshot:(NSString *)groupId {
    if (groupId.length == 0) return NO;
    NSString *key = [self memberCacheKey:groupId];
    @synchronized (self) {
        return [self.memberFullSnapshotGroups containsObject:key];
    }
}

- (void)getCachedGroupMembers:(NSString *)groupId success:(void(^)(NSArray<FootChatGroupMember *> *))successBlock error:(void(^)(int, NSString *))errorBlock {
    if (groupId.length == 0) return;
    NSString *key = [self memberCacheKey:groupId];
    BOOL fresh;
    @synchronized (self) {
        NSNumber *time = self.memberRefreshTimes[key];
        fresh = !self.memberRequests[key] && time && NSDate.date.timeIntervalSince1970 - time.doubleValue < 30;
    }
    if (fresh) {
        if (successBlock) successBlock([[FootChatGroupStore sharedManager] getGroupMembers:groupId]);
        return;
    }
    [self getGroupMembers:groupId success:successBlock error:errorBlock];
}
+ (FootChatGroupService *)shared {
    if (sharedton == nil) {
        @synchronized (self) {
            if (sharedton == nil) {
                sharedton = [[FootChatGroupService alloc] init];                
            }
        }
    }

    return sharedton;
}

- (void)receiveNotif {
    [[FootChatGroupService shared] loadAllGroups];
}

//登录后就默认加载一次
- (void)loadAllGroups {
    [[AppService sharedAppService] groupListQuery:^(NSArray<FootChatGroupInfo *> * _Nonnull groups) {
        [[FootChatGroupStore sharedManager] deleteAllGroup];
        [[FootChatGroupStore sharedManager] insertOrUpdateGroupInfos:groups];
        [[NSNotificationCenter defaultCenter] postNotificationName:kMessageUpdated object:nil];
    } error:^(int errCode, NSString * _Nonnull message) {
        
    }];
}

// 2026-12-08 /group/query 对已解散的群返回的提示（PC 端按同样文字判断，后端没有单独的错误码）。
+ (BOOL)qxq_isGroupNotFoundMessage:(NSString *)message {
    if (![message isKindOfClass:NSString.class]) return NO;
    return [message isEqualToString:@"群组不存在"] || [message isEqualToString:@"群聊不存在"];
}

- (void)getGroupInfo:(NSString *)groupId
             refresh:(BOOL)refresh
             success:(void(^)(FootChatGroupInfo *groupInfo))successBlock
               error:(void(^)(int code, NSString *msg))errorBlock {
    if (!groupId) {
        if (errorBlock) errorBlock(-1, @"invalid groupId");
        return;
    }
    
    // 直接从数据库取
    FootChatGroupInfo *local = [[FootChatGroupStore sharedManager] getGroupInfoFromDB:groupId];
    if (local) {
        if (successBlock) successBlock(local);
    }
    
    if (refresh) {
        [[AppService sharedAppService] getGroupInfo:groupId success:^(FootChatGroupInfo *groupInfo) {
            [[FootChatGroupStore sharedManager] insertOrUpdateGroupInfo:groupInfo];
            [[NSNotificationCenter defaultCenter] postNotificationName:kGroupInfoUpdated
                                                                object:groupId
                                                              userInfo:@{@"groupInfoList":groupInfo ? @[groupInfo] : @[]}];
            if (successBlock) successBlock(groupInfo);
        } error:^(int errCode, NSString *message) {
            NSLog(@"[GroupDismiss] query fail gid=%@ code=%d msg=%@", groupId, errCode, message);
            // 2026-12-08 服务端确认群已解散（与 PC GroupInfoMgr.isGroupNotFoundError 一致）：
            // 普通成员删除会话和聊天记录，群主保留只读。用于解散时离线、没收到解散通知的情况。
            if ([FootChatGroupService qxq_isGroupNotFoundMessage:message]) {
                BOOL isOwner = [[FootChatSocketService sharedInstance] applyGroupDismissed:groupId ownerUid:nil];
                if (!isOwner) {
                    if (errorBlock) errorBlock(errCode, message);
                    return;
                }
            }
            // 从 DB 兜底
            FootChatGroupInfo *local = [[FootChatGroupStore sharedManager] getGroupInfoFromDB:groupId];
            if (local) {
                if (successBlock) successBlock(local);
            } else {
                if (errorBlock) errorBlock(errCode, message);
            }
        }];
    }
}

//从服务器获取刷新
- (void)getGroupInfo:(NSString *)groupId
             success:(void(^)(FootChatGroupInfo *groupInfo))successBlock
               error:(void(^)(int code, NSString *msg))errorBlock {
    [[AppService sharedAppService] getGroupInfo:groupId success:^(FootChatGroupInfo *groupInfo) {
        [[FootChatGroupStore sharedManager] insertOrUpdateGroupInfo:groupInfo];
        [[NSNotificationCenter defaultCenter] postNotificationName:kGroupInfoUpdated
                                                            object:groupId
                                                          userInfo:@{@"groupInfoList":groupInfo ? @[groupInfo] : @[]}];
        if (successBlock) successBlock(groupInfo);
    } error:^(int errCode, NSString *message) {
        // 2026-12-08 服务端确认群已解散：同上。
        if ([FootChatGroupService qxq_isGroupNotFoundMessage:message]) {
            BOOL isOwner = [[FootChatSocketService sharedInstance] applyGroupDismissed:groupId ownerUid:nil];
            if (!isOwner) {
                if (errorBlock) errorBlock(errCode, message);
                return;
            }
        }
        // 从 DB 兜底
        FootChatGroupInfo *local = [[FootChatGroupStore sharedManager] getGroupInfoFromDB:groupId];
        if (local) {
            if (successBlock) successBlock(local);
        } else {
            if (errorBlock) errorBlock(errCode, message);
        }
    }];
}


- (void)getGroupMembers:(NSString *)groupId
            forceUpdate:(BOOL)forceUpdate
                success:(void(^)(NSArray<FootChatGroupMember *> *members))successBlock
                  error:(void(^)(int code, NSString *msg))errorBlock {

    if (!groupId) return;

    if (forceUpdate) {
        // 2026-11-16 本会话内已经拉过完整名单且没被标记过期，就直接走本地数据库；
        // 否则再发网络请求。对齐安卓端做法：成员变更的 WS 推送不再触发整群重拉，等调用方真正需要时再拉。
        if ([self hasRecentFullMemberSnapshot:groupId]) {
            NSArray *result = [[FootChatGroupStore sharedManager] getGroupMembers:groupId];
            if (successBlock) successBlock(result);
            return;
        }
        [self getGroupMembers:groupId success:successBlock error:errorBlock];
    } else {
        // 先从本地数据库查
        NSArray *result = [[FootChatGroupStore sharedManager] getGroupMembers:groupId];
        if (successBlock) successBlock(result);
    }
}

- (void)getGroupMembers:(NSString *)groupId
                success:(void(^)(NSArray<FootChatGroupMember *> *members))successBlock
                  error:(void(^)(int code, NSString *msg))errorBlock {
    if (groupId.length == 0) return;
    NSString *key = [self memberCacheKey:groupId];
    __block NSUInteger generation;
    NSDictionary *callback = @{ @"success": successBlock ? [successBlock copy] : (id)NSNull.null,
                                @"error": errorBlock ? [errorBlock copy] : (id)NSNull.null };
    @synchronized (self) {
        NSMutableArray *pending = self.memberRequests[key];
        if (pending) { [pending addObject:callback]; return; }
        self.memberRequests[key] = [NSMutableArray arrayWithObject:callback];
        generation = [self.memberGenerations[key] unsignedIntegerValue];
    }
    NSDictionary *syncState = [[FootChatGroupStore sharedManager] groupMemberSyncState:key];
    NSString *sentHash = [syncState[@"hash"] length] > 0 ? syncState[@"hash"] : @"0";
    [[AppService sharedAppService] queryGroupMembers:groupId hash:sentHash timestamp:syncState[@"timestamp"] success:^(NSArray<FootChatGroupMember *> *members, BOOL hasResult, BOOL incremental, NSString *hash, NSString *timestamp) {
        // 请求期间成员再次变化，旧快照不能作为新状态，合并的调用一起等待补查。
        NSArray *callbacks;
        @synchronized (self) {
            callbacks = [self.memberRequests[key] copy];
            [self.memberRequests removeObjectForKey:key];
        }
        // 登录账号或服务器已切换，旧请求不能写入当前账号的数据库。
        if (![key isEqualToString:[self memberCacheKey:groupId]]) {
            for (NSDictionary *entry in callbacks) {
                void (^failure)(int, NSString *) = entry[@"error"] == NSNull.null ? nil : entry[@"error"];
                if (failure) failure(-2, @"登录状态已变化");
            }
            return;
        }
        BOOL invalidated;
        BOOL shouldRetry = NO;
        @synchronized (self) {
            invalidated = generation != [self.memberGenerations[key] unsignedIntegerValue];
            // 请求期间成员有变化：最多补查 1 次，且延迟 2 秒合并后续变化。
            // 原来是立即无限补查，大群（几千人）成员持续变动时每秒拉两次 3~4MB，主线程卡 10 秒（Rustrak App Hang）。
            if (invalidated && [self.memberRetryCounts[key] integerValue] < 1) {
                self.memberRetryCounts[key] = @([self.memberRetryCounts[key] integerValue] + 1);
                shouldRetry = YES;
            } else {
                [self.memberRetryCounts removeObjectForKey:key];
            }
        }
        if (shouldRetry) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                for (NSDictionary *entry in callbacks) {
                    [self getGroupMembers:groupId success:entry[@"success"] == NSNull.null ? nil : entry[@"success"] error:entry[@"error"] == NSNull.null ? nil : entry[@"error"]];
                }
            });
            return;
        }
        // 写库和读回全量成员（几千条）放到后台，避免阻塞主线程；回调回主线程。
        // 补查次数用完仍有变化时，先保存这次快照；不记录刷新时间，下次进入页面会再拉一次。
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            BOOL saved = [[FootChatGroupStore sharedManager] applyGroupMemberSync:members groupId:groupId cacheKey:key hasResult:hasResult incremental:incremental hash:hash timestamp:timestamp];
            // 调用方始终拿到本地完整列表，不会把增量子集误当成群总人数。
            NSArray *completeMembers = saved ? [[FootChatGroupStore sharedManager] getGroupMembers:groupId] : nil;
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!saved) {
                    for (NSDictionary *entry in callbacks) {
                        void (^failure)(int, NSString *) = entry[@"error"] == NSNull.null ? nil : entry[@"error"];
                        if (failure) failure(-2, @"群成员同步保存失败，请重试");
                    }
                    return;
                }
                if (!invalidated) {
                    @synchronized (self) {
                        self.memberRefreshTimes[key] = @(NSDate.date.timeIntervalSince1970);
                        // 2026-11-16 本次全量拿到（或 hash 一致，说明 hasResult=NO 但 incremental=YES）就算有完整快照；
                        // 本会话内后续 forceUpdate:YES 调用（群详情、管理员、二维码）直接用本地库，不再重拉。
                        [self.memberFullSnapshotGroups addObject:key];
                    }
                }
                for (NSDictionary *entry in callbacks) {
                    void (^completion)(NSArray *) = entry[@"success"] == NSNull.null ? nil : entry[@"success"];
                    if (completion) completion(completeMembers);
                }
            });
        });
    } error:^(int code, NSString *msg) {
        NSLog(@"fetch group members error: %d, %@", code, msg);
        BOOL sameContext = [key isEqualToString:[self memberCacheKey:groupId]];
        NSArray *result = sameContext ? [[FootChatGroupStore sharedManager] getGroupMembers:groupId] : nil;
        NSArray *callbacks;
        @synchronized (self) {
            callbacks = [self.memberRequests[key] copy];
            [self.memberRequests removeObjectForKey:key];
        }
        for (NSDictionary *entry in callbacks) {
            void (^completion)(NSArray *) = entry[@"success"] == NSNull.null ? nil : entry[@"success"];
            void (^failure)(int, NSString *) = entry[@"error"] == NSNull.null ? nil : entry[@"error"];
            if (result.count > 0 && completion) completion(result);
            else if (failure) failure(code, msg);
        }
    }];
}

//从服务器获取单个群成员
- (void)getGroupMember:(NSString *)groupId
              memberId:(NSString *)memberId
               success:(void(^)(FootChatGroupMember *member))successBlock
                 error:(void(^)(int code, NSString *msg))errorBlock {
    if (!groupId) return;
    
    [[AppService sharedAppService] getGroupMember:groupId
                                         memberId:memberId
                                          success:^(FootChatGroupMember * _Nonnull member) {
        [[FootChatGroupStore sharedManager] insertOrUpdateGroupMembers:@[member] groupId:groupId];
        if (successBlock) successBlock(member);
    } error:^(int errCode, NSString * _Nonnull message) {
        NSLog(@"fetch group members error: %d, %@", errCode, message);
        FootChatGroupMember *m = [[FootChatGroupStore sharedManager] getGroupMember:groupId memberId:memberId];
        if (m) {
            if (successBlock) successBlock(m);
        } else {
            if (errorBlock) errorBlock(-2, @"group not found in db");
        }
    }];
}

@end
