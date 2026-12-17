//
//  FootChatCreateGroupNotificationContent.h
//  WFChatClient
//
//  Created by heavyrain on 2017/9/19.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatNotificationMessageContent.h"

/**
 群成员禁言的通知消息
 */
@interface FootChatGroupMemberAllowNotificationContent : FootChatNotificationMessageContent

/**
 群组ID
 */
@property (nonatomic, strong)NSString *groupId;

/**
 操作者ID
 */
@property (nonatomic, strong)NSString *creator;

/**
 操作
 */
@property (nonatomic, strong)NSString *type;

/**
 被禁言/取消禁言者ID列表
 */
@property (nonatomic, strong)NSArray<NSString *> *targetIds;
@end
