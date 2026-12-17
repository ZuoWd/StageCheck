//
//  FootChatConversationSearchInfo.h
//  WFChatClient
//
//  Created by heavyrain on 2017/10/22.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import <Foundation/Foundation.h>
#import "FootChatConversation.h"
#import "FootChatMessage.h"
#import "FootChatJsonSerializer.h"
/**
 会话搜索信息
 */
@interface FootChatConversationSearchInfo : FootChatJsonSerializer

/**
 会话
 */
@property (nonatomic, strong)FootChatConversation *conversation;

/**
 命中的消息
 */
@property (nonatomic, strong)FootChatMessage *marchedMessage;

/**
 命中数量
 */
@property (nonatomic, assign)int marchedCount;

/**
 搜索关键字
 */
@property (nonatomic, strong)NSString *keyword;

/**
 会话时间
 */
@property (nonatomic, assign)int64_t timestamp;
@end
