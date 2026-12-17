//
//  FootChatGroupStore.h
//  WFChatClient
//
//  Created by wtb on 2025/9/4.
//  Copyright © 2025 WildFireChat. All rights reserved.
//

#import <Foundation/Foundation.h>
#import "WKDB.h"
#import "FootChatGroupInfo.h"
#import "FootChatGroupMember.h"

NS_ASSUME_NONNULL_BEGIN

@interface FootChatGroupStore : NSObject
+ (instancetype)sharedManager;

// 初始化数据库
- (void)setupDB;
- (nullable NSDictionary *)groupMemberSyncState:(NSString *)cacheKey;
- (BOOL)applyGroupMemberSync:(NSArray<FootChatGroupMember *> *)members groupId:(NSString *)groupId cacheKey:(NSString *)cacheKey hasResult:(BOOL)hasResult incremental:(BOOL)incremental hash:(nullable NSString *)hash timestamp:(nullable NSString *)timestamp;

/// 群头像按微信逻辑保留：本地已有群头像时，服务端返回新地址不立即替换，
/// 只有群主/管理员改了群头像（调用下面方法标记）、或上次更新超过 7 天才接受新地址。
/// 写库时会把 groupInfo.portrait 就地改成实际采用的地址，调用方后续显示的就是保留的头像。
- (void)allowGroupPortraitUpdate:(NSString *)groupId;
- (void)insertOrUpdateGroupInfo:(FootChatGroupInfo *)groupInfo;
- (void)insertOrUpdateGroupInfos:(NSArray<FootChatGroupInfo *> *)groupInfos;
// 2026-12-08 群解散：记录已解散的群（持久化，按账号）。
- (void)markGroupDismissed:(NSString *)groupId;
- (BOOL)isGroupDismissed:(NSString *)groupId;
- (BOOL)deleteGroupFromDB:(NSString *)groupId;
//删除所有群
- (void)deleteAllGroup;

//删除群里所有成员
- (void)deleteGroupMembers:(NSString *)groupId;

- (FootChatGroupInfo *)getGroupInfoFromDB:(NSString *)groupId;
- (NSArray<FootChatGroupInfo *> *)getGroupInfos:(NSArray<NSString *> *)groupIds;
/// 本地群列表中按群名或群备注模糊搜索（不区分英文大小写），最多 limit 条。
- (NSArray<FootChatGroupInfo *> *)searchGroupInfosWithKeyword:(NSString *)keyword limit:(int)limit;

- (void)insertOrUpdateGroupMembers:(NSArray<FootChatGroupMember *> *)members groupId:(NSString *)groupId;
- (NSArray<FootChatGroupMember *> *)getGroupMembers:(NSString *)groupId;
- (FootChatGroupMember *)getGroupMember:(NSString *)groupId
                           memberId:(NSString *)memberId;
//获取群成员ids
- (NSArray<NSString *> *)getGroupMemberUserIds:(NSString *)groupId;
@end

NS_ASSUME_NONNULL_END
