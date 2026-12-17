//
//  FootChatJoinCallRequestMessageContent.h
//  WFChatClient
//
//  Created by heavyrain on 2017/8/16.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatMessageContent.h"

/**
 通话正在进行消息
 */
@interface FootChatJoinCallRequestMessageContent : FootChatMessageContent
@property (nonatomic, strong)NSString *callId;
@property (nonatomic, strong)NSString *clientId;
@end
