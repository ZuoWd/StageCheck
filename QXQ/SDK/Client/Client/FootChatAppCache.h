//
//  FootChatAppCache.h
//  WildFireChat
//
//  Created by wtb on 2025/8/25.
//  Copyright © 2025 WildFireChat. All rights reserved.
//

#import <Foundation/Foundation.h>
#import "FootChatUserInfo.h"

NS_ASSUME_NONNULL_BEGIN

@interface FootChatAppCache : NSObject
+ (FootChatAppCache *)sharedAppCache;

- (void)saveMyInfo:(FootChatUserInfo *)user;
- (FootChatUserInfo *)getMyInfo;
//- (void)saveFriendInfo:(FootChatUserInfo *)user;
//- (FootChatUserInfo *)getFriendInfo:(NSString *)userId;

//- (void)saveMyFriends:(NSArray<FootChatUserInfo *> *)friends;
//- (NSArray<FootChatUserInfo *> *)getMyFriends;
//- (BOOL)isMyFriend:(NSString *)userId;

@end

NS_ASSUME_NONNULL_END
