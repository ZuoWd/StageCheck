//
//  FootChatTransferGroupOwnerNotificationContent.h
//  WFChatClient
//
//  Created by heavyrain on 2017/9/20.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatNotificationMessageContent.h"

/**
 转让群主的通知消息
 */
@interface FootChatTransferGroupOwnerNotificationContent : FootChatNotificationMessageContent

/**
 群组ID
 */
@property (nonatomic, strong)NSString *groupId;

/**
 操作者的ID
 */
@property (nonatomic, strong)NSString *operateUser;

/**
 新的群主ID
 */
@property (nonatomic, strong)NSString *owner;

@end
