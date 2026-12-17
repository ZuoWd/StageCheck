//
//  FootChatCreateGroupNotificationContent.m
//  WFChatClient
//
//  Created by heavyrain on 2017/9/19.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatGroupPrivateChatNotificationContent.h"
#import "FootChatIMService.h"
#import "FootChatNetworkService.h"
#import "Common.h"

@implementation FootChatGroupPrivateChatNotificationContent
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
    return MESSAGE_CONTENT_TYPE_CHANGE_PRIVATECHAT;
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
    if ([[FootChatNetworkService sharedInstance].userId isEqualToString:self.operatorId]) {
        return [self.type isEqualToString:@"0"] ? (isChinese?@"你 开启了成员私聊":@"You started a private group chat") : (isChinese?@"你 关闭了成员私聊":@"You have disabled member private chat");
    } else {
        FootChatUserInfo *userInfo = [[FootChatUserStore sharedManager] getUserInfo:self.operatorId inGroup:self.groupId];
        if (userInfo.alias.length > 0) {
            return [NSString stringWithFormat:[self.type isEqualToString:@"0"] ? (isChinese?@"%@ 开启了成员私聊":@"%@ started a private member chat") : (isChinese?@"%@ 关闭了成员私聊":@"%@ closed member private chat"), userInfo.alias];
        } else if(userInfo.groupAlias.length > 0) {
            return [NSString stringWithFormat:[self.type isEqualToString:@"0"] ? (isChinese?@"%@ 开启了成员私聊":@"%@ started a private member chat") : (isChinese?@"%@ 关闭了成员私聊":@"%@ closed member private chat"), userInfo.groupAlias];
        } else if (userInfo.displayName.length > 0) {
            return [NSString stringWithFormat:[self.type isEqualToString:@"0"] ? (isChinese?@"%@ 开启了成员私聊":@"%@ started a private member chat") : (isChinese?@"%@ 关闭了成员私聊":@"%@ closed member private chat"), userInfo.displayName];
        } else {
            return [NSString stringWithFormat:[self.type isEqualToString:@"0"] ? (isChinese?@"%@ 开启了成员私聊":@"%@ started a private member chat") : (isChinese?@"%@ 关闭了成员私聊":@"%@ closed member private chat"), self.operatorId];
        }
    }
}
@end

