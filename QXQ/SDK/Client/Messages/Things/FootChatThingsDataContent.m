//
//  FootChatThingsDataContent.m
//  WFChatClient
//
//  Created by heavyrain on 2017/8/16.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatThingsDataContent.h"
#import "FootChatIMService.h"
#import "Common.h"


@implementation FootChatThingsDataContent
- (FootChatMessagePayload *)encode {
    FootChatMessagePayload *payload = [super encode];
    payload.binaryContent = self.data;
    return payload;
}

- (void)decode:(FootChatMessagePayload *)payload {
    [super decode:payload];
    self.data = payload.binaryContent;
}

+ (int)getContentType {
    return THINGS_CONTENT_TYPE_DATA;
}

+ (int)getContentFlags {
    return FootChatPersistFlag_NOT_PERSIST;
}



+ (void)load {
    [[FootChatIMService sharedWFCIMService] registerMessageContent:self];
}

- (NSString *)digest:(FootChatMessage *)message {
  return nil;
}
@end
