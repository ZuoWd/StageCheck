//
//  FootChatMultiCallOngoingMessageContent.m
//  WFChatClient
//
//  Created by heavyrain on 2017/8/16.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatMultiCallOngoingMessageContent.h"
#import "FootChatIMService.h"
#import "Common.h"


@implementation FootChatMultiCallOngoingMessageContent
- (FootChatMessagePayload *)encode {
    FootChatMessagePayload *payload = [super encode];
    payload.content = self.callId;
    
    NSMutableDictionary *dict = [[NSMutableDictionary alloc] init];
    [dict setObject:self.initiator forKey:@"initiator"];
    [dict setObject:self.targetIds forKey:@"targetIds"];
    [dict setObject:@(self.audioOnly == YES ? 1:0) forKey:@"audioOnly"];
    payload.binaryContent = [NSJSONSerialization dataWithJSONObject:dict
                                                   options:kNilOptions
                                                     error:nil];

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
        self.initiator = dictionary[@"initiator"];
        self.targetIds = dictionary[@"targetIds"];
        self.audioOnly = [dictionary[@"audioOnly"] boolValue];
    }
}

+ (int)getContentType {
    return VOIP_CONTENT_MULTI_CALL_ONGOING;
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
