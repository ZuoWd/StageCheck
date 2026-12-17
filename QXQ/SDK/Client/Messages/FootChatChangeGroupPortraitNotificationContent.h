//
//  FootChatChangeGroupNameNotificationContent.h
//  WFChatClient
//
//  Created by heavyrain on 2017/9/20.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatNotificationMessageContent.h"

/**
 修改群头像的通知消息
 */
@interface FootChatChangeGroupPortraitNotificationContent : FootChatNotificationMessageContent

/**
 群组ID
 */
@property (nonatomic, strong)NSString *groupId;

/**
 操作者ID
 */
@property (nonatomic, strong)NSString *operateUser;

@end
