//
//  FootChatChangeGroupNameNotificationContent.m
//  WFChatClient
//
//  Created by heavyrain on 2017/9/20.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatChangeGroupNameNotificationContent.h"
#import "FootChatIMService.h"
#import "FootChatNetworkService.h"
#import "Common.h"

@implementation FootChatChangeGroupNameNotificationContent
- (FootChatMessagePayload *)encode {
    FootChatMessagePayload *payload = [super encode];
    
    NSMutableDictionary *dataDict = [NSMutableDictionary dictionary];
    if (self.operateUser) {
        [dataDict setObject:self.operateUser forKey:@"o"];
    }
    if (self.name) {
        [dataDict setObject:self.name forKey:@"n"];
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
            self.operateUser = dictionary[@"o"];
            self.name = dictionary[@"n"];
            if (self.name == nil) {
                self.name = @"";
            }
            self.groupId = dictionary[@"g"];
        }
    }
}

+ (int)getContentType {
    return MESSAGE_CONTENT_TYPE_CHANGE_GROUP_NAME;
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
    if ([[FootChatNetworkService sharedInstance].userId isEqualToString:self.operateUser]) {
        formatMsg = [NSString stringWithFormat:@"%@%@",(isChinese?@"你 修改群名称为：":@"You change the group name to: "), self.name];
    } else {
        FootChatUserInfo *userInfo = [[FootChatUserStore sharedManager] getUserInfo:self.operateUser inGroup:self.groupId];
        if (userInfo.alias.length > 0) {
            formatMsg = [NSString stringWithFormat:@"%@%@", userInfo.alias, (isChinese?@" 修改群名称为：":@" Changes the group name to ")];
        } else if(userInfo.groupAlias.length > 0) {
            formatMsg = [NSString stringWithFormat:@"%@%@", userInfo.groupAlias, (isChinese?@" 修改群名称为：":@" Changes the group name to ")];
        } else if (userInfo.displayName.length > 0) {
            formatMsg = [NSString stringWithFormat:@"%@%@", userInfo.displayName, (isChinese?@" 修改群名称为：":@" Changes the group name to ")];
        } else {
            formatMsg = [NSString stringWithFormat:@"%@%@", self.operateUser, (isChinese?@" 修改群名称为：":@" Changes the group name to ")];
        }
        
        formatMsg = [formatMsg stringByAppendingString:self.name];
    }
    
    return formatMsg;
}
@end
