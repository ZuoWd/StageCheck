//
//  FootChatConversationInfo.h
//  WFChatClient
//
//  Created by heavyrain on 2017/8/29.
//  Copyright © 2024 wildfire chat. All rights reserved.
//

#import <Foundation/Foundation.h>
#import "FootChatConversation.h"
#import "FootChatMessage.h"
#import "FootChatUnreadCount.h"
#import "FootChatJsonSerializer.h"

/**
 会话信息
 */
@interface FootChatConversationInfo : FootChatJsonSerializer

/**
 会话
 */
@property (nonatomic, strong)FootChatConversation *conversation;

/**
 最后一条消息
 */
@property (nonatomic, strong)FootChatMessage *lastMessage;

/**
 草稿
 */
@property (nonatomic, strong)NSString *draft;

/**
 最后一条消息的时间戳
 */
@property (nonatomic, assign)long long timestamp;

/**
 未读数
 */
@property (nonatomic, strong)FootChatUnreadCount *unreadCount;

/**
 是否置顶
 */
@property (nonatomic, assign)int isTop;

/**
 置顶时间戳。该值由服务器生成，用于置顶会话内部排序。
 */
@property (nonatomic, assign)long long topTime;

/**
 是否设置了免打扰
 */
@property (nonatomic, assign)BOOL isSilent;


// 0131 新增 标记编辑选择
@property (nonatomic, assign) BOOL    isSelect;

@end


