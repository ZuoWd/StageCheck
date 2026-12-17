//
//  FootChatModifyGroupMemberExtraNotificationContent.m
//  WFChatClient
//
//  Created by heavyrain on 2017/9/20.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatModifyGroupMemberExtraNotificationContent.h"
#import "FootChatIMService.h"
#import "FootChatNetworkService.h"
#import "Common.h"

@implementation FootChatModifyGroupMemberExtraNotificationContent
- (FootChatMessagePayload *)encode {
    FootChatMessagePayload *payload = [super encode];
    
    NSMutableDictionary *dataDict = [NSMutableDictionary dictionary];
    if (self.operateUser) {
        [dataDict setObject:self.operateUser forKey:@"o"];
    }
    if (self.groupMemberExtra) {
        [dataDict setObject:self.groupMemberExtra forKey:@"n"];
    }
    
    if (self.groupId) {
        [dataDict setObject:self.groupId forKey:@"g"];
    }
    
    if (self.memberId) {
        [dataDict setObject:self.memberId forKey:@"m"];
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
            self.groupMemberExtra = dictionary[@"n"];
            self.groupId = dictionary[@"g"];
            self.memberId = dictionary[@"m"];
        }

    }
}

+ (int)getContentType {
    return MESSAGE_CONTENT_TYPE_MODIFY_GROUP_MEMBER_EXTRA;
}

+ (int)getContentFlags {
    return FootChatPersistFlag_NOT_PERSIST;
}



+ (void)load {
    [[FootChatIMService sharedWFCIMService] registerMessageContent:self];
}

- (NSString *)digest:(FootChatMessage *)message {
    return [self formatNotification:message];
}

- (NSString *)formatNotification:(FootChatMessage *)message {
    return nil;
}
@end
