//
//  FootChatFriendGreetingMessageContent.m
//  WFChatClient
//
//  Created by heavyrain on 2017/9/19.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatFriendGreetingMessageContent.h"
#import "FootChatIMService.h"
#import "FootChatNetworkService.h"
#import "Common.h"

@implementation FootChatFriendGreetingMessageContent
- (FootChatMessagePayload *)encode {
    FootChatMessagePayload *payload = [super encode];
    return payload;
}

- (void)decode:(FootChatMessagePayload *)payload {
    [super decode:payload];
}

+ (int)getContentType {
    return MESSAGE_FRIEND_GREETING;
}

+ (int)getContentFlags {
    return FootChatPersistFlag_PERSIST;
}



+ (void)load {
    [[FootChatIMService sharedWFCIMService] registerMessageContent:self];
}

- (NSString *)formatNotification:(FootChatMessage *)message {
    return ([FootChatIMService.main isChinese]?@"以上是打招呼的内容":@"Above is the content of the greeting");
}

- (NSString *)digest:(FootChatMessage *)message {
    return [self formatNotification:message];
}
@end
