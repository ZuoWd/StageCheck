//
//  FootChatNotificationMessageContent.m
//  WFChatClient
//
//  Created by heavyrain on 2017/9/19.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatTipNotificationMessageContent.h"
#import "FootChatIMService.h"
#import "FootChatNetworkService.h"
#import "Common.h"

@implementation FootChatTipNotificationContent
- (FootChatMessagePayload *)encode {
    FootChatMessagePayload *payload = [super encode];
    
    payload.content = self.tip;
    return payload;
}

- (void)decode:(FootChatMessagePayload *)payload {
    [super decode:payload];
    self.tip = payload.content;
}

+ (int)getContentType {
    return MESSAGE_CONTENT_TYPE_TIP;
}

+ (int)getContentFlags {
    return FootChatPersistFlag_PERSIST;
}



+ (void)load {
    [[FootChatIMService sharedWFCIMService] registerMessageContent:self];
}

- (NSString *)formatNotification:(FootChatMessage *)message {
    return self.tip;
}

- (NSString *)digest:(FootChatMessage *)message {
    return self.tip;
}
@end
