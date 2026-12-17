//
//  TypingMessageContent.m
//  WFChatClient
//
//  Created by heavyrain on 2017/8/16.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatEnterChannelChatMessageContent.h"
#import "FootChatIMService.h"
#import "Common.h"


@implementation FootChatEnterChannelChatMessageContent
- (FootChatMessagePayload *)encode {
    FootChatMessagePayload *payload = [super encode];
    return payload;
}

- (void)decode:(FootChatMessagePayload *)payload {
    [super decode:payload];
}

+ (int)getContentType {
    return MESSAGE_CONTENT_TYPE_ENTER_CHANNEL_CHAT;
}

+ (int)getContentFlags {
    return FootChatPersistFlag_TRANSPARENT;
}

+ (void)load {
    [[FootChatIMService sharedWFCIMService] registerMessageContent:self];
}

- (NSString *)digest:(FootChatMessage *)message {
  return nil;
}
@end
