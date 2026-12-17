//
//  FootChatCreateGroupNotificationContent.m
//  WFChatClient
//
//  Created by heavyrain on 2017/9/19.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatGroupSetManagerNotificationContent.h"
#import "FootChatIMService.h"
#import "FootChatNetworkService.h"
#import "Common.h"
#import "FootChatGroupStore.h"

@implementation FootChatGroupSetManagerNotificationContent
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
    
    if (self.memberIds) {
        [dataDict setObject:self.memberIds forKey:@"ms"];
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
        self.memberIds = dictionary[@"ms"];
    }
}

+ (int)getContentType {
    return MESSAGE_CONTENT_TYPE_SET_MANAGER;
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
    NSString *from;
    NSString *targets = @"";
    // 服务端没下发操作人时，本地补：只有群主能设置/取消管理员，操作人就是群主（这条通知也只有群主能看到）。
    NSString *operatorId = self.operatorId;
    if (operatorId.length == 0 && self.groupId.length > 0) {
        operatorId = [[FootChatGroupStore sharedManager] getGroupInfoFromDB:self.groupId].owner;
    }
    if ([[FootChatNetworkService sharedInstance].userId isEqualToString:operatorId]) {
        from = (isChinese?@"你":@"You");
    } else {
        FootChatUserInfo *fromUserInfo = [[FootChatUserStore sharedManager] getUserInfo:operatorId inGroup:self.groupId];
        if (fromUserInfo.groupAlias.length > 0) {
            from = fromUserInfo.groupAlias;
        } else if (fromUserInfo.alias.length > 0) {
            from = fromUserInfo.alias;
        } else if (fromUserInfo.displayName.length > 0) {
            from = fromUserInfo.displayName;
        } else {
            from = (isChinese?@"用户":@"User"); // 2026-12-05 不显示 UID
        }
    }

    // 服务端没下发被设置的成员：本地无法得知是谁，不再显示"用户<(null)>"，只说明发生了什么。
    if (self.memberIds.count == 0) {
        BOOL setManager = (self.type && [self.type intValue] == 1);
        if (isChinese) {
            return [NSString stringWithFormat:setManager ? @"%@ 设置了管理员" : @"%@ 取消了管理员", from];
        }
        return [NSString stringWithFormat:setManager ? @"%@ set an administrator" : @"%@ removed an administrator", from];
    }
    
    int count = 0;
    if([self.memberIds containsObject:[FootChatNetworkService sharedInstance].userId]) {
        targets = [targets stringByAppendingString:(isChinese?@" 你":@" you")];
        count++;
    }
    
    for (NSString *memberId in self.memberIds) {
        NSString *target;
        if ([[FootChatNetworkService sharedInstance].userId isEqualToString:memberId]) {
            continue;
        } else {
            FootChatUserInfo *memberUserInfo = [[FootChatUserStore sharedManager] getUserInfo:memberId inGroup:self.groupId];
            if (memberUserInfo.alias.length > 0) {
                target = memberUserInfo.alias;
            } else if(memberUserInfo.groupAlias.length > 0) {
                target = memberUserInfo.groupAlias;
            } else if (memberUserInfo.displayName.length > 0) {
                target = memberUserInfo.displayName;
            } else {
                target = (isChinese?@"用户":@"User"); // 2026-12-05 不显示 UID
            }
        }
        if (targets.length <= 0) {
            targets = target;
        } else {
            targets = [NSString stringWithFormat:@"%@,%@", targets, target];
        }
        count++;
        if(count >= 4) {
            break;
        }
    }
    
    if(self.memberIds.count > count) {
        if (isChinese) {
            targets = [targets stringByAppendingFormat:@" 等%ld名成员", self.memberIds.count];
        }else {
            targets = [targets stringByAppendingFormat:@" %ld members", self.memberIds.count];
        }
    }
    
    int typeI = 0;
    if (self.type) {
        typeI = [self.type intValue];
    }
    if (typeI == 1) {
        if (isChinese) {
            return [NSString stringWithFormat:@"%@ 设置 %@ 为管理员", from, targets];
        }else {
            return [NSString stringWithFormat:@"%@ Sets the %@ as the administrator", from, targets];
        }
    } else {
        if (isChinese) {
            return [NSString stringWithFormat:@"%@ 取消 %@ 管理员权限", from, targets];
        }else {
            return [NSString stringWithFormat:@"%@ cancels the administrator rights of the %@", from, targets];
        }
    }
}
@end
