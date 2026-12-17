//
//  FootChatGroupService.h
//  WildFireChat
//
//  Created by wtb on 2025/9/4.
//  Copyright © 2025 WildFireChat. All rights reserved.
//

#import <Foundation/Foundation.h>

@class FootChatGroupMember;
@class FootChatGroupInfo;

NS_ASSUME_NONNULL_BEGIN

@interface FootChatGroupService : NSObject
+ (FootChatGroupService *)shared;
// 本会话已有完整名单时读本地；首次同步或本端成员操作后标记过期时才请求服务器。
- (void)getCachedGroupMembers:(NSString *)groupId success:(void(^)(NSArray<FootChatGroupMember *> *members))successBlock error:(void(^)(int code, NSString *msg))errorBlock;

/// 2026-11-16 本端操作（转让群主、解散群、本端发起的加人/踢人成功等）后调用，清除本会话内的完整名单标记，
/// 以便相关页面下一次 forceUpdate:YES 时重新拉取。单条 WS 群通知不应调用这个方法。
- (void)markGroupMembersSnapshotStale:(NSString *)groupId;

//登录后就默认加载一次
- (void)loadAllGroups;

//先从数据库返回，再从服务器获取刷新
- (void)getGroupInfo:(NSString *)groupId
             refresh:(BOOL)refresh
             success:(void(^)(FootChatGroupInfo *groupInfo))successBlock
               error:(void(^)(int code, NSString *msg))errorBlock;

//从服务器获取刷新
- (void)getGroupInfo:(NSString *)groupId
             success:(void(^)(FootChatGroupInfo *groupInfo))successBlock
               error:(void(^)(int code, NSString *msg))errorBlock;

- (void)getGroupMembers:(NSString *)groupId
            forceUpdate:(BOOL)forceUpdate
                success:(void(^)(NSArray<FootChatGroupMember *> *members))successBlock
                  error:(void(^)(int code, NSString *msg))errorBlock;

//从服务器获取刷新
- (void)getGroupMembers:(NSString *)groupId
                success:(void(^)(NSArray<FootChatGroupMember *> *members))successBlock
                  error:(void(^)(int code, NSString *msg))errorBlock;

- (void)getGroupMember:(NSString *)groupId
              memberId:(NSString *)memberId
               success:(void(^)(FootChatGroupMember *member))successBlock
                 error:(void(^)(int code, NSString *msg))errorBlock;

@end

NS_ASSUME_NONNULL_END
