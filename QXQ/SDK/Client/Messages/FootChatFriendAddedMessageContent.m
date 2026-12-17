//
//  FootChatFriendAddedMessageContent.m
//  WFChatClient
//
//  Created by heavyrain on 2017/9/19.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatFriendAddedMessageContent.h"
#import "FootChatIMService.h"
#import "FootChatNetworkService.h"
#import "Common.h"

@implementation FootChatFriendAddedMessageContent
- (FootChatMessagePayload *)encode {
    FootChatMessagePayload *payload = [super encode];
    return payload;
}

- (void)decode:(FootChatMessagePayload *)payload {
    [super decode:payload];
}

+ (int)getContentType {
    return MESSAGE_FRIEND_ADDED_NOTIFICATION;
}

+ (int)getContentFlags {
    return FootChatPersistFlag_PERSIST;
}



+ (void)load {
    [[FootChatIMService sharedWFCIMService] registerMessageContent:self];
}

- (NSString *)formatNotification:(FootChatMessage *)message {
    return ([FootChatIMService.main isChinese]?@"你们已经是好友了，可以开始聊天了。":@"Now that you're friends, you can start talking.");
}

- (NSString *)digest:(FootChatMessage *)message {
    return [self formatNotification:message];
}
@end
