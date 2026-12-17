//
//  FootChatDeleteMessageContent.h
//  WFChatClient
//
//  Created by heavyrain on 2017/8/16.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatMessageContent.h"

/**
 文本消息
 */
@interface FootChatDeleteMessageContent : FootChatMessageContent

/**
 被删除消息的Uid
 */
@property (nonatomic, assign)long long messageUid;

/**
 撤回用户Id
 */
@property (nonatomic, strong)NSString *operatorId;
@end
