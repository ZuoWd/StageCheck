//
//  FootChatTextMessageContent.m
//  WFChatClient
//
//  Created by heavyrain on 2017/8/16.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatDeleteMessageContent.h"
#import "FootChatIMService.h"
#import "FootChatNetworkService.h"
#import "Common.h"


@implementation FootChatDeleteMessageContent
- (FootChatMessagePayload *)encode {
    //注意：在proto层收到撤回命令或主动撤回成功会直接更新被撤回的消息，如果修改encode&decode，需要同步修改
    FootChatMessagePayload *payload = [super encode];
    payload.content = self.operatorId;
    payload.binaryContent = [[[NSNumber numberWithLongLong:self.messageUid] stringValue] dataUsingEncoding:NSUTF8StringEncoding];
    return payload;
}

- (void)decode:(FootChatMessagePayload *)payload {
    [super decode:payload];
    //注意：在proto层收到撤回命令或主动撤回成功会直接更新被撤回的消息，如果修改encode&decode，需要同步修改
    self.operatorId = payload.content;
    self.messageUid = [[[NSString alloc] initWithData:payload.binaryContent encoding:NSUTF8StringEncoding] longLongValue];
}

+ (int)getContentType {
    return MESSAGE_CONTENT_TYPE_DELETE;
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
