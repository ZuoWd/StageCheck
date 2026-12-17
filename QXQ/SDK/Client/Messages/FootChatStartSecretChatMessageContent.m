//
//  FootChatMarkUnreadMessageContent.m
//  WFChatClient
//
//  Created by heavyrain on 2017/8/16.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatStartSecretChatMessageContent.h"
#import "FootChatIMService.h"
#import "Common.h"


@implementation FootChatStartSecretChatMessageContent
- (FootChatMessagePayload *)encode {
    FootChatMessagePayload *payload = [super encode];
    
    return payload;
}

- (void)decode:(FootChatMessagePayload *)payload {
    [super decode:payload];
}

+ (int)getContentType {
    return MESSAGE_CONTENT_TYPE_CREATE_SECRET_CHAT;
}

+ (int)getContentFlags {
    return FootChatPersistFlag_PERSIST;
}

+ (void)load {
    [[FootChatIMService sharedWFCIMService] registerMessageContent:self];
}

- (NSString *)digest:(FootChatMessage *)message {
    BOOL isChinese = [FootChatIMService.main isChinese];
    FootChatSecretChatInfo *info = [[FootChatIMService sharedWFCIMService] getSecretChatInfo:message.conversation.target];
    if (!info) {
        return (isChinese?@"密聊会话不可用":@"Secret chat session unavailable");
    }
    
    FootChatSecretChatState state = info.state;
    if(state == SecretChatState_Starting) {
        return (isChinese?@"等待对方响应":@"Wait for response");
    } else if(state == SecretChatState_Accepting) {
        return (isChinese?@"密聊会话建立中":@"Secret chat session is being established");
    } else if(state == SecretChatState_Established) {
        return (isChinese?@"密聊会话已建立":@"A secret chat session has been established");
    } else if(state == SecretChatState_Canceled) {
        return (isChinese?@"密聊会话已取消":@"Secret Chat session has been cancelled");
    } else {
        return (isChinese?@"密聊会话不可用":@"Secret chat session unavailable");
    }
}
@end
