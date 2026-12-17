//
//  FootChatCreateGroupNotificationContent.m
//  WFChatClient
//
//  Created by heavyrain on 2017/9/19.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatGroupJoinTypeNotificationContent.h"
#import "FootChatIMService.h"
#import "FootChatNetworkService.h"
#import "Common.h"

@implementation FootChatGroupJoinTypeNotificationContent
- (FootChatMessagePayload *)encode {
    FootChatMessagePayload *payload = [super encode];
    
    NSMutableDictionary *dataDict = [NSMutableDictionary dictionary];
    if (self.operatorId) {
        [dataDict setObject:self.operatorId forKey:@"o"];
    }
    if (self.type) {
        [dataDict setObject:self.type forKey:@"n"];
    }
    
    if (self.groupId) {
        [dataDict setObject:self.groupId forKey:@"g"];
    }
    
    payload.binaryContent = [NSJSONSerialization dataWithJSONObject:dataDict
                                                                           options:kNilOptions
                                                                             error:nil];
    
    return payload;
}

- (void)decode:(FootChatMessagePayload *)payload {
    [super decode:payload];
    if (!payload.binaryContent) {
        return;
    }
    NSError *__error = nil;
    NSDictionary *dictionary = [NSJSONSerialization JSONObjectWithData:payload.binaryContent
                                                               options:kNilOptions
                                                                 error:&__error];
    if (!__error && [dictionary isKindOfClass:[NSDictionary class]]) {
        self.operatorId = dictionary[@"o"];
        self.type = dictionary[@"n"];
        self.groupId = dictionary[@"g"];
    }
}

+ (int)getContentType {
    return MESSAGE_CONTENT_TYPE_CHANGE_JOINTYPE;
}

+ (int)getContentFlags {
    return FootChatPersistFlag_PERSIST;
}



+ (void)load {
    [[FootChatIMService sharedWFCIMService] registerMessageContent:self];
}

- (NSString *)digest:(FootChatMessage *)message {
    return [self formatNotification:message];
}

- (NSString *)formatNotification:(FootChatMessage *)message {
    BOOL isChinese = [FootChatIMService.main isChinese];
    NSString *user = (isChinese?@"你":@"You");
    if (![[FootChatNetworkService sharedInstance].userId isEqualToString:self.operatorId]) {
        FootChatUserInfo *userInfo = [[FootChatUserStore sharedManager] getUserInfo:self.operatorId inGroup:self.groupId];
        if (userInfo.alias.length > 0) {
            user = userInfo.alias;
        } else if(userInfo.groupAlias.length > 0) {
            user = userInfo.groupAlias;
        } else if (userInfo.displayName.length > 0) {
            user = userInfo.displayName;
        } else {
            user = (isChinese?@"管理员":@"Administrator"); // 2026-12-05 不显示 UID
        }
    }
    
    if ([self.type isEqualToString:@"0"]) {
        return [NSString stringWithFormat:@"%@%@", user, (isChinese?@" 开放了加入群组功能":@" has enabled the function of joining groups")];
    } else if ([self.type isEqualToString:@"1"]) {
        return [NSString stringWithFormat:@"%@%@", user, (isChinese?@" 仅允许群成员邀请加入群组":@" only allows group members to invite you to join the group")];
    } else {
        return [NSString stringWithFormat:@"%@%@", user, (isChinese?@" 关闭了加入群组功能":@" disables the group joining function")];
    }
    
}
@end
