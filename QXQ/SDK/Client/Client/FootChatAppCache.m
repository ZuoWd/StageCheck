//
//  FootChatAppCache.m
//  WildFireChat
//
//  Created by wtb on 2025/8/25.
//  Copyright © 2025 WildFireChat. All rights reserved.
//

#import "FootChatAppCache.h"
static FootChatAppCache *sharedSingleton = nil;

@implementation FootChatAppCache
+ (FootChatAppCache *)sharedAppCache {
    if (sharedSingleton == nil) {
        @synchronized (self) {
            if (sharedSingleton == nil) {
                sharedSingleton = [[FootChatAppCache alloc] init];
            }
        }
    }

    return sharedSingleton;
}

- (void)saveMyInfo:(FootChatUserInfo *)user {
    [self saveFriendInfo:user];
}

- (FootChatUserInfo *)getMyInfo {
    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    return [self getFriendInfo:userId];
}

- (void)saveFriendInfo:(FootChatUserInfo *)user {
    NSString *myId = [NSString stringWithFormat:@"friend_user_%@",user.userId];
    [[NSUserDefaults standardUserDefaults] setObject:[user mj_JSONData] forKey:myId];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

- (FootChatUserInfo *)getFriendInfo:(NSString *)userId {
    NSString *myId = [NSString stringWithFormat:@"friend_user_%@",userId];
    FootChatUserInfo *user = [FootChatUserInfo mj_objectWithKeyValues:[[NSUserDefaults standardUserDefaults] objectForKey:myId]];
    return user;
}


- (void)saveMyFriends:(NSArray<FootChatUserInfo *> *)friends {
    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    NSString *myId = [NSString stringWithFormat:@"friends_%@",userId];
    [[NSUserDefaults standardUserDefaults] setObject:[FootChatUserInfo mj_keyValuesArrayWithObjectArray:friends] forKey:myId];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

- (NSArray<FootChatUserInfo *> *)getMyFriends {
    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    NSString *myId = [NSString stringWithFormat:@"friends_%@",userId];
    NSArray *list = [FootChatUserInfo mj_objectArrayWithKeyValuesArray:[[NSUserDefaults standardUserDefaults] objectForKey:myId]];
    return list;
}

- (BOOL)isMyFriend:(NSString *)userId {
    NSArray *myFriends = [[FootChatAppCache sharedAppCache] getMyFriends];
    for (FootChatUserInfo *user in myFriends) {
        if ([user.userId isEqualToString:userId]) {
            return YES;
        }
    }
    return NO;
}
@end
