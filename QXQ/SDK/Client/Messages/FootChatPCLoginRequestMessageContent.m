//
//  FootChatPCLoginRequestMessageContent.m
//  WFChatClient
//
//  Created by heavyrain on 2017/9/19.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatPCLoginRequestMessageContent.h"

#import "FootChatNetworkService.h"
#import "Common.h"

@implementation FootChatPCLoginRequestMessageContent
- (FootChatMessagePayload *)encode {
    FootChatMessagePayload *payload = [super encode];
    
    NSMutableDictionary *dataDict = [NSMutableDictionary dictionary];
    if (self.sessionId) {
        [dataDict setObject:self.sessionId forKey:@"t"];
    }
    if (self.platform) {
        [dataDict setObject:@(self.platform) forKey:@"p"];
    }
    
    
    payload.binaryContent = [NSJSONSerialization dataWithJSONObject:dataDict
                                                                           options:kNilOptions
                                                                             error:nil];
    
    return payload;
}

- (void)decode:(FootChatMessagePayload *)payload {
    [super decode:payload];
    if (!payload.binaryContent) {
        return;
    }
    NSError *__error = nil;
    NSDictionary *dictionary = [NSJSONSerialization JSONObjectWithData:payload.binaryContent
                                                               options:kNilOptions
                                                                 error:&__error];
    if (!__error && [dictionary isKindOfClass:[NSDictionary class]]) {
        self.sessionId = dictionary[@"t"];
        self.platform = [dictionary[@"p"] intValue];
    }
}

+ (int)getContentType {
    return MESSAGE_PC_LOGIN_REQUSET;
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
