//
//  FootChatAddGroupeMemberNotificationContent.m
//  WFChatClient
//
//  Created by heavyrain on 2017/9/20.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatAddGroupeMemberNotificationContent.h"
#import "FootChatIMService.h"
#import "FootChatNetworkService.h"
#import "Common.h"


@implementation FootChatAddGroupeMemberNotificationContent
- (NSString *)resolvedInvitorNameInGroup:(NSString *)groupId {
    if (self.invitor.length == 0) {
        return nil;
    }

    FootChatUserInfo *userInfo = [[FootChatUserStore sharedManager] getUserInfo:self.invitor inGroup:groupId];
    if (userInfo.alias.length > 0) {
        return userInfo.alias;
    }
    if (userInfo.groupAlias.length > 0) {
        return userInfo.groupAlias;
    }
    if (userInfo.displayName.length > 0) {
        return userInfo.displayName;
    }
    return self.invitor.length > 0 ? self.invitor : nil;
}

- (NSString *)resolvedInvitorName {
    if (self.invitor.length == 0) {
        return nil;
    }

    // 原来只用昵称（displayName），没用你给对方设的备注。与 resolvedInvitorNameInGroup: 一致：备注 > 群昵称 > 昵称。
    return [self displayNameForUser:self.invitor];
}

- (NSString *)displayNameForUser:(NSString *)userId {
    FootChatUserInfo *userInfo = [[FootChatUserStore sharedManager] getUserInfo:userId inGroup:self.groupId];
    if (userInfo.alias.length > 0) return userInfo.alias;
    if (userInfo.groupAlias.length > 0) return userInfo.groupAlias;
    if (userInfo.displayName.length > 0) return userInfo.displayName;
    return userId;
}

- (FootChatMessagePayload *)encode {
    FootChatMessagePayload *payload = [super encode];
    
    NSMutableDictionary *dataDict = [NSMutableDictionary dictionary];
    if (self.invitor) {
        [dataDict setObject:self.invitor forKey:@"o"];
    }
    
    if (self.invitees) {
        [dataDict setObject:self.invitees forKey:@"ms"];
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
    if (payload.binaryContent) {
        NSError *__error = nil;
        NSDictionary *dictionary = [NSJSONSerialization JSONObjectWithData:payload.binaryContent
                                                                   options:kNilOptions
                                                                     error:&__error];
        if (!__error && [dictionary isKindOfClass:[NSDictionary class]]) {
            self.invitor = dictionary[@"o"];
            self.invitees = dictionary[@"ms"];
            self.groupId = dictionary[@"g"];
        }
    }
}

+ (int)getContentType {
    return MESSAGE_CONTENT_TYPE_ADD_GROUP_MEMBER;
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
    NSString *formatMsg;
    if ([self.invitees count] == 1 && [[self.invitees objectAtIndex:0] isEqualToString:self.invitor]) {
        if ([[FootChatNetworkService sharedInstance].userId isEqualToString:self.invitor]) {
            formatMsg = (isChinese?@"你加入了群聊":@"You joined the group chat");
        } else {
            NSString *invitorName = [self resolvedInvitorNameInGroup:self.groupId];
            if (invitorName.length > 0) {
                formatMsg = [NSString stringWithFormat:@"%@%@", invitorName, (isChinese?@"加入了群聊":@" joined the group chat")];
            } else {
                formatMsg = (isChinese?@"加入了群聊":@"Joined the group chat");
            }
        }
        return formatMsg;
    }
    
    if ([[FootChatNetworkService sharedInstance].userId isEqualToString:self.invitor]) {
        formatMsg = (isChinese?@"你 邀请":@"You invite");
    } else {
        NSString *invitorName = [self resolvedInvitorName];
        if (invitorName.length > 0) {
            formatMsg = [NSString stringWithFormat:@"%@%@", invitorName, (isChinese?@" 邀请":@" Invite")];
        } else {
            formatMsg = (isChinese?@"邀请":@"Invite");
        }
    }
    
    int count = 0;
    if([self.invitees containsObject:[FootChatNetworkService sharedInstance].userId]) {
        formatMsg = [formatMsg stringByAppendingString:(isChinese?@" 你":@" you")];
        count++;
    }

    for (NSString *member in self.invitees) {
        if ([member isEqualToString:[FootChatNetworkService sharedInstance].userId]) {
            continue;
        } else {
            formatMsg = [formatMsg stringByAppendingFormat:@" %@", [self displayNameForUser:member]];
            
            count++;
            if(count >= 4) {
                break;
            }
        }
    }
    
    if (self.invitees.count > count) {
        if (isChinese) {
            formatMsg = [formatMsg stringByAppendingFormat:@" 等%ld名成员", self.invitees.count];
        }else {
            formatMsg = [formatMsg stringByAppendingFormat:@" %ld members", self.invitees.count];
        }
    }
    formatMsg = [formatMsg stringByAppendingString:(isChinese?@"加入了群聊":@" joined the group chat")];
    return formatMsg;
}
@end
