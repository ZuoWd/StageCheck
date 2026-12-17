//
//  FootChatPTextMessageContent.m
//  WFChatClient
//
//  Created by heavyrain on 2017/8/16.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatPTextMessageContent.h"
#import "FootChatIMService.h"
#import "Common.h"


@implementation FootChatPTextMessageContent
- (FootChatMessagePayload *)encode {
    FootChatMessagePayload *payload = [super encode];
    payload.searchableContent = self.text;
    return payload;
}

- (void)decode:(FootChatMessagePayload *)payload {
    [super decode:payload];
    self.text = payload.searchableContent;
}

+ (int)getContentType {
    return MESSAGE_CONTENT_TYPE_P_TEXT;
}

+ (int)getContentFlags {
    return FootChatPersistFlag_PERSIST;
}


+ (instancetype)contentWith:(NSString *)text {
    FootChatPTextMessageContent *content = [[FootChatPTextMessageContent alloc] init];
    content.text = text;
    return content;
}

+ (void)load {
    [[FootChatIMService sharedWFCIMService] registerMessageContent:self];
}

- (NSString *)digest:(FootChatMessage *)message {
  return self.text;
}
@end
