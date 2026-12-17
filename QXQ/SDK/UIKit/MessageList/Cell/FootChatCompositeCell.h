//
//  FootChatCardCell.h
//  WFChat UIKit
//
//  Created by WF Chat on 2017/9/1.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatMessageCell.h"

/// 聊天记录内容加载完成（object 为消息 messageId 的 NSNumber），聊天页据此刷新这条消息的卡片
extern NSString * const kQXQCompositeContentLoaded;

@interface FootChatCompositeCell : FootChatMessageCell
/// 聊天记录内容在服务器文件里（remoteUrl）、本机还没有时，下载、解析并写回本机。
/// 同一个地址同时只下载一次，多个调用方一起等结果。完成后在主线程回调并发 kQXQCompositeContentLoaded。
/// 聊天页卡片显示时、聊天记录详情页打开时都用它。
+ (void)loadContentOfMessage:(FootChatMessage *)message completion:(void (^)(BOOL success))completion;
@end
