//
//  FootChatPCLoginRequestMessageContent.h
//  WFChatClient
//
//  Created by heavyrain on 2017/9/19.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatNotificationMessageContent.h"
#import "FootChatIMService.h"

/**
 建群的通知消息
 */
@interface FootChatPCLoginRequestMessageContent : FootChatMessageContent

/**
 PC登录SessionID
 */
@property (nonatomic, strong)NSString *sessionId;

/**
 PC登录类型
 */
@property (nonatomic, assign)FootChatPlatformType platform;

@end
