//
//  FootChatChannelMenuEventMessageContent.m
//  WFChatClient
//
//  Created by heavyrain on 2017/8/16.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatChannelMenuEventMessageContent.h"
#import "FootChatIMService.h"
#import "Common.h"
#import "FootChatChannelMenu.h"


@implementation FootChatChannelMenuEventMessageContent
- (FootChatMessagePayload *)encode {
    FootChatMessagePayload *payload = [super encode];
    payload.content = [self.menu toJsonStr];
    return payload;
}

- (void)decode:(FootChatMessagePayload *)payload {
    [super decode:payload];
}

+ (int)getContentType {
    return MESSAGE_CONTENT_TYPE_CHANNEL_MENU_EVENT;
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
