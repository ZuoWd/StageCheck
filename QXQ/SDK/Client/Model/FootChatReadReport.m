//
//  FootChatConversation.m
//  WFChatClient
//
//  Created by heavyrain on 2017/8/16.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatReadReport.h"

@implementation FootChatReadReport
+(instancetype)readed:(FootChatConversation *)conversation
               userId:(NSString *)userId
            timestamp:(long long)timestamp {
    FootChatReadReport *d = [[FootChatReadReport alloc] init];
    d.conversation = conversation;
    d.userId = userId;
    d.timestamp = timestamp;
    return d;;
}
- (id)toJsonObj {
    NSMutableDictionary *dict = [[NSMutableDictionary alloc] init];
    dict[@"userId"] = self.userId;
    dict[@"conversation"] = [self.conversation toJsonObj];
    dict[@"timestamp"] = @(self.timestamp);
    return dict;
}
@end
