//
//  FootChatUserStore.h
//  WFChatClient
//
//  Created by wtb on 2025/9/4.
//  Copyright © 2025 WildFireChat. All rights reserved.
//

#import <Foundation/Foundation.h>
#import "WKDB.h"
#import "FootChatUserInfo.h"

NS_ASSUME_NONNULL_BEGIN

@interface FootChatUserStore : NSObject
+ (instancetype)sharedManager;
// 初始化数据库
- (void)setupDB;

// 插入或更新
- (void)insertOrUpdateUserInfo:(FootChatUserInfo *)userInfo;

// 批量插入或更新
- (void)insertOrUpdateUserInfos:(NSArray<FootChatUserInfo *> *)userInfos;


//批量保存好友
- (void)saveFriends:(NSArray<FootChatUserInfo *> *)friends;

/// 后台替换好友快照：绑定账号数据库，小事务导入用户，最后原子替换好友关系。
/// includeSpecialUsers=NO 时同时剔除系统会话账号与黑名单，与联系人刷新口径一致。
- (nullable NSArray<FootChatUserInfo *> *)replaceFriendSnapshot:(NSArray<FootChatUserInfo *> *)friends
                                          includeSpecialUsers:(BOOL)includeSpecialUsers
                                                       userId:(NSString *)userId
                                                databaseQueue:(WKFMDatabaseQueue *)queue;

//保存好友
- (void)saveFriend:(FootChatUserInfo *)user;

//删除所有好友
- (void)deleteAllFriends;

//获取所有好友（剔除自己）,用在联系人列表
- (NSArray<FootChatUserInfo *> *)getAllFriendInfos;

//获取所有的好友ids
- (NSArray<NSString *> *)getMyFriendList;


// 获取单个用户
- (FootChatUserInfo *)getUserInfo:(NSString *)userId;

// 获取多个用户
- (NSArray<FootChatUserInfo *> *)getUserInfos:(NSArray<NSString *> *)userIds;

- (NSArray<FootChatUserInfo *> *)getUserInfos:(NSArray<NSString *> *)userIds inGroup:(NSString *)groupId;

//查询群里成员的用户详情
- (FootChatUserInfo *)getUserInfo:(NSString *)userId inGroup:(NSString *)groupId;

//保存群里成员信息
- (void)saveGroupMembers:(NSString *)groupId members:(NSArray<FootChatUserInfo *> *)members;

//黑名单插入
- (void)insertOrUpdateBlacklistUser:(NSString *)userId
                              state:(int)state
                           updateDt:(long long)updateDt;

//是否是黑名单
- (BOOL)isBlackListed:(NSString *)userId;

//是不是我的好友
- (BOOL)isMyFriend:(NSString *)userId;

@end

NS_ASSUME_NONNULL_END
