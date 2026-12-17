//
//  FootChatThingsDataContent.h
//  WFChatClient
//
//  Created by heavyrain on 2017/8/16.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatMessageContent.h"

/**
 物联网数据
 */
@interface FootChatThingsDataContent : FootChatMessageContent
/**
 二进制数据内容
 */
@property (nonatomic, strong)NSData *data;
@end
