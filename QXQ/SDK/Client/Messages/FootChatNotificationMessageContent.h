//
//  FootChatNotificationMessageContent.h
//  WFChatClient
//
//  Created by heavyrain on 2017/9/19.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatMessageContent.h"


@class FootChatMessage;
/**
 通知消息的协议
 */
@protocol FootChatNotificationMessageContent <FootChatMessageContent>

/**
 获取通知的提示内容

 @return 提示内容
 */
- (NSString *)formatNotification:(FootChatMessage *)message;
@end

/**
 通知消息
 */
@interface FootChatNotificationMessageContent : FootChatMessageContent <FootChatNotificationMessageContent>

@end
