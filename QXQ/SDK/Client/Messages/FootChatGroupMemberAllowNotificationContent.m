//
//  FootChatCreateGroupNotificationContent.m
//  WFChatClient
//
//  Created by heavyrain on 2017/9/19.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatGroupMemberAllowNotificationContent.h"
#import "FootChatIMService.h"
#import "FootChatNetworkService.h"
#import "Common.h"

@implementation FootChatGroupMemberAllowNotificationContent
- (FootChatMessagePayload *)encode {
    FootChatMessagePayload *payload = [super encode];
    
    NSMutableDictionary *dataDict = [NSMutableDictionary dictionary];
    if (self.creator) {
        [dataDict setObject:self.creator forKey:@"o"];
    }
    if (self.type) {
        [dataDict setObject:self.type forKey:@"n"];
    }
    
    if (self.groupId) {
        [dataDict setObject:self.groupId forKey:@"g"];
    }
    
    if (self.targetIds) {
        [dataDict setObject:self.targetIds forKey:@"ms"];
    }
    
    payload.binaryContent = [NSJSONSerialization dataWithJSONObject:dataDict
                                                                           options:kNilOptions
                                                                             error:nil];
    
    return payload;
}

- (void)decode:(FootChatMessagePayload *)payload {
    [super decode:payload];
    if (payload.binaryContent) {
        NSError *__error = nil;
        NSDictionary *dictionary = [NSJSONSerialization JSONObjectWithData:payload.binaryContent
                                                                   options:kNilOptions
                                                                     error:&__error];
        if (!__error && [dictionary isKindOfClass:[NSDictionary class]]) {
            self.creator = dictionary[@"o"];
            self.type = dictionary[@"n"];
            self.groupId = dictionary[@"g"];
            self.targetIds = dictionary[@"ms"];
        }

    }
}

+ (int)getContentType {
    return MESSAGE_CONTENT_TYPE_ALLOW_MEMBER;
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

// 备注 > 群昵称 > 昵称 > userId（原来只用昵称）。
- (NSString *)qxq_nameForUser:(NSString *)userId {
    FootChatUserInfo *userInfo = [[FootChatUserStore sharedManager] getUserInfo:userId inGroup:self.groupId];
    if (userInfo.alias.length > 0) return userInfo.alias;
    if (userInfo.groupAlias.length > 0) return userInfo.groupAlias;
    if (userInfo.displayName.length > 0) return userInfo.displayName;
    return userId ?: @"";
}

- (NSString *)formatNotification:(FootChatMessage *)message {
    BOOL isChinese = [FootChatIMService.main isChinese];
    NSString *formatMsg;

    if ([[FootChatNetworkService sharedInstance].userId isEqualToString:self.creator]) {
        formatMsg = (isChinese?@"你":@"You");
    } else {
        formatMsg = [self qxq_nameForUser:self.creator];
    }
    
    if ([self.type isEqualToString:@"1"]) {
        formatMsg = [NSString stringWithFormat:@"%@ %@", formatMsg, (isChinese?@"允许了":@"allowed ")];
    } else {
        formatMsg = [NSString stringWithFormat:@"%@ %@", formatMsg, (isChinese?@"取消了":@"called off ")];
    }
    
    int count = 0;
    if([self.targetIds containsObject:[FootChatNetworkService sharedInstance].userId]) {
        formatMsg = [formatMsg stringByAppendingString:(isChinese?@" 你":@" you")];
        count++;
    }
    
    for (NSString *member in self.targetIds) {
        if ([member isEqualToString:[FootChatNetworkService sharedInstance].userId]) {
            continue;
        } else {
            formatMsg = [formatMsg stringByAppendingFormat:@" %@", [self qxq_nameForUser:member]];
        }
        count++;
        if(count >= 4) {
            break;
        }
    }
    
    if(self.targetIds.count > count) {
        if (isChinese) {
            formatMsg = [formatMsg stringByAppendingFormat:@" 等%ld名成员", self.targetIds.count];
        }else {
            formatMsg = [formatMsg stringByAppendingFormat:@" %ld members", self.targetIds.count];
        }
    }

    formatMsg = [formatMsg stringByAppendingString:(isChinese?@"群组禁言时的发言权限":@"The right to speak when the group is banned")];

    return formatMsg;
}
@end
