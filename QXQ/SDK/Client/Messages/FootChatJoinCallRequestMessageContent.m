//
//  FootChatJoinCallRequestMessageContent.m
//  WFChatClient
//
//  Created by heavyrain on 2017/8/16.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatJoinCallRequestMessageContent.h"
#import "FootChatIMService.h"
#import "Common.h"


@implementation FootChatJoinCallRequestMessageContent
- (FootChatMessagePayload *)encode {
    FootChatMessagePayload *payload = [super encode];
    payload.content = self.callId;
    
    if (self.clientId) {
        NSMutableDictionary *dict = [[NSMutableDictionary alloc] init];
        [dict setObject:self.clientId forKey:@"clientId"];
        payload.binaryContent = [NSJSONSerialization dataWithJSONObject:dict
                                                       options:kNilOptions
                                                         error:nil];
    }
    
    return payload;
}

- (void)decode:(FootChatMessagePayload *)payload {
    [super decode:payload];
    self.callId = payload.content;
    if (!payload.binaryContent) {
        return;
    }
    NSError *__error = nil;
    NSDictionary *dictionary = [NSJSONSerialization JSONObjectWithData:payload.binaryContent
                                                               options:kNilOptions
                                                                 error:&__error];
    if (!__error && [dictionary isKindOfClass:[NSDictionary class]]) {
        self.clientId = [self getString:dictionary ofKey:@"clientId"];
    }
}

+ (int)getContentType {
    return VOIP_CONTENT_JOIN_CALL_REQUEST;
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
