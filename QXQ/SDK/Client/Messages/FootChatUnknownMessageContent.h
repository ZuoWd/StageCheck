//
//  FootChatUnknownMessageContent.h
//  WFChatClient
//
//  Created by heavyrain on 2017/8/16.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatMessageContent.h"

/**
 未知消息。所有未注册的消息都会解析为为止消息，主要用于新旧版本兼容
 */
@interface FootChatUnknownMessageContent : FootChatMessageContent

/**
 原消息类型
 */
@property (nonatomic, assign)NSInteger orignalType;


/**
 原消息Payload
 */
@property (nonatomic, strong)FootChatMessagePayload *orignalPayload;

@end
