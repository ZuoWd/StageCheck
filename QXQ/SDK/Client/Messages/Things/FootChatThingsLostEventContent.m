//
//  FootChatThingsLostEventContent.m
//  WFChatClient
//
//  Created by heavyrain on 2017/8/16.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatThingsLostEventContent.h"
#import "FootChatIMService.h"
#import "Common.h"


@implementation FootChatThingsLostEventContent
- (FootChatMessagePayload *)encode {
    FootChatMessagePayload *payload = [super encode];
    return payload;
}

- (void)decode:(FootChatMessagePayload *)payload {
    [super decode:payload];
}

+ (int)getContentType {
    return THINGS_CONTENT_TYPE_LOST_EVENT;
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
