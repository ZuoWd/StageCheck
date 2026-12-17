//
//  FootChatMarkUnreadMessageContent.m
//  WFChatClient
//
//  Created by heavyrain on 2017/8/16.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatMarkUnreadMessageContent.h"
#import "FootChatIMService.h"
#import "Common.h"


@implementation FootChatMarkUnreadMessageContent
- (FootChatMessagePayload *)encode {
    FootChatMessagePayload *payload = [super encode];

    NSMutableDictionary *dataDict = [NSMutableDictionary dictionary];
    if (self.messageUid) {
        [dataDict setObject:@(self.messageUid) forKey:@"u"];
        [dataDict setObject:@(self.timestamp) forKey:@"t"];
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
        self.messageUid = [dictionary[@"u"] longLongValue];
        self.timestamp = [dictionary[@"t"] longLongValue];
    }
}

+ (int)getContentType {
    return MESSAGE_CONTENT_TYPE_MARK_UNREAD_SYNC;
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
