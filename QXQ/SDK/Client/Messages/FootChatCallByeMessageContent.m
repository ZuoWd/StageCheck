//
//  FootChatCallByeMessageContent.m
//  Chat86AVEngineKit
//
//  Created by heavyrain on 17/9/27.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatCallByeMessageContent.h"

@implementation FootChatCallByeMessageContent

- (FootChatMessagePayload *)encode {
    FootChatMessagePayload *payload = [[FootChatMessagePayload alloc] init];
    payload.contentType = [self.class getContentType];
    payload.content = self.callId;
    NSMutableDictionary *dict = [[NSMutableDictionary alloc] init];
    [dict setObject:@(self.endReason) forKey:@"r"];
    [dict setObject:@(self.inviteMsgUid) forKey:@"u"];
    payload.binaryContent = [NSJSONSerialization dataWithJSONObject:dict
                                                   options:kNilOptions
                                                     error:nil];
    payload.pushData = [[NSString alloc] initWithData:payload.binaryContent encoding:NSUTF8StringEncoding];
    return payload;
}

- (void)decode:(FootChatMessagePayload *)payload {
    self.callId = payload.content;
    if (!payload.binaryContent) {
        return;
    }
    NSError *__error = nil;
    NSDictionary *dictionary = [NSJSONSerialization JSONObjectWithData:payload.binaryContent
                                                               options:kNilOptions
                                                                 error:&__error];
    if (!__error && [dictionary isKindOfClass:[NSDictionary class]]) {
        self.endReason = [dictionary[@"r"] intValue];
        self.inviteMsgUid = [dictionary[@"u"] longLongValue];
    }
}

+ (int)getContentType {
    return VOIP_CONTENT_TYPE_END;
}

+ (int)getContentFlags {
    return FootChatPersistFlag_NOT_PERSIST;
}

- (NSString *)digest:(FootChatMessage *)message {
    return @"Bye";
}

@end
