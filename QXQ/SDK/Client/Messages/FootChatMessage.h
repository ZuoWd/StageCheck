//
//  FootChatMessage.h
//  WFChatClient
//
//  Created by heavyrain on 2017/8/16.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import <Foundation/Foundation.h>
#import "FootChatConversation.h"
#import "FootChatMessageContent.h"
#import "FootChatJsonSerializer.h"
#import "FootChatProtocol.h"
/**
 消息方向

 - MessageDirection_Send: 发送
 - MessageDirection_Receive: 接收
 */
typedef NS_ENUM(NSInteger, FootChatMessageDirection) {
    MessageDirection_Send,
    MessageDirection_Receive
};

/**
 消息状态

 - Message_Status_Sending: 发送中
 - Message_Status_Sent: 发送成功
 - Message_Status_Send_Failure: 发送失败
 - Message_Status_Unread: 未读
 - Message_Status_Readed: 已读
 - Message_Status_Played: 已播放(媒体消息)
 */
typedef NS_ENUM(NSInteger, FootChatMessageStatus) {
    Message_Status_Sending,
    Message_Status_Sent,
    Message_Status_Send_Failure,
    Message_Status_Mentioned,
    Message_Status_AllMentioned,
    Message_Status_Unread,
    Message_Status_Readed,
    Message_Status_Played
};

/**
 消息实体
 */
@interface FootChatMessage : FootChatJsonSerializer <FootChatDuplicatable>

/**
 消息ID，当前用户本地唯一
 */
@property (nonatomic, assign)long messageId;

/**
 消息UID，所有用户全局唯一
 */
@property (nonatomic, assign)long long messageUid;

/**
 消息所属的会话
 */
@property (nonatomic, strong)FootChatConversation *conversation;

/**
 消息发送者的用户ID
 */
@property (nonatomic, strong)NSString * fromUser;

/**
 消息在会话中定向发送给该用户的
 */
@property (nonatomic, strong)NSArray<NSString *> *toUsers;

/**
 消息内容
 */
@property (nonatomic, strong)FootChatMessageContent *content;

/**
 消息方向
 */
@property (nonatomic, assign)FootChatMessageDirection direction;

/**
 消息状态
 */
@property (nonatomic, assign)FootChatMessageStatus status;

/**
 消息的发送时间
 */
@property (nonatomic, assign)long long serverTime;

/**
 服务端会话内序号（2026-12-03 加，与 PC 端 chat_messages.seq 一致）。
 nil 表示服务端没给（老消息、本地发送未回显），不能当 0。
 */
@property (nonatomic, strong)NSNumber *seq;

/**
 消息本地附加信息
 */
@property (nonatomic, strong)NSString * localExtra;

- (NSString *)digest;

@end
