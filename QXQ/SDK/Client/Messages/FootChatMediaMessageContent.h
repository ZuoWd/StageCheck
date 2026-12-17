//
//  FootChatMediaMessageContent.h
//  WFChatClient
//
//  Created by heavyrain on 2017/9/6.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatMessageContent.h"

/**
 媒体消息
 */
@interface FootChatMediaMessageContent : FootChatMessageContent

/**
 媒体内容的本地存储路径
 */
@property (nonatomic, strong)NSString *localPath;

/**
 媒体内容的服务器路径
 */
@property (nonatomic, strong)NSString *remoteUrl;

/**
 * 图文/视频文字备注，读取自消息 extra.extMsg。
 */
- (NSString *)mediaCaptionText;
@end
