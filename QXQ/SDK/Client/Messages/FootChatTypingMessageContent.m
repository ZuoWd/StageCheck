//
//  TypingMessageContent.m
//  WFChatClient
//
//  Created by heavyrain on 2017/8/16.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatTypingMessageContent.h"
#import "FootChatIMService.h"
#import "Common.h"


@implementation FootChatTypingMessageContent
- (FootChatMessagePayload *)encode {
    FootChatMessagePayload *payload = [super encode];
    payload.content = [NSString stringWithFormat:@"%d", (int)self.type];
    return payload;
}

- (void)decode:(FootChatMessagePayload *)payload {
    [super decode:payload];
    self.type = [payload.content intValue];
}

+ (int)getContentType {
    return MESSAGE_CONTENT_TYPE_TYPING;
}

+ (int)getContentFlags {
    return FootChatPersistFlag_TRANSPARENT;
}


+ (instancetype)contentType:(FootChatTypingType)type {
    FootChatTypingMessageContent *content = [[FootChatTypingMessageContent alloc] init];
    content.type = type;
    return content;
}

+ (void)load {
    [[FootChatIMService sharedWFCIMService] registerMessageContent:self];
}

- (NSString *)digest:(FootChatMessage *)message {
  return nil;
}
@end
