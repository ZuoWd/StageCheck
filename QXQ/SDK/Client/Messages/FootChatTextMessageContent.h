//
//  FootChatTextMessageContent.h
//  WFChatClient
//
//  Created by heavyrain on 2017/8/16.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatMessageContent.h"
#import "FootChatQuoteInfo.h"
/**
 文本消息
 */
@interface FootChatTextMessageContent : FootChatMessageContent

/**
 构造方法

 @param text 文本
 @return 文本消息
 */
+ (instancetype)contentWith:(NSString *)text;
/// 最多500个用户可见字符，组合 emoji 按一个字符计算。
+ (BOOL)isTextWithinSendLimit:(NSString *)text;

/**
 文本内容
 */
@property (nonatomic, strong)NSString *text;


/**
 提醒类型，1，提醒部分对象（mentinedTarget）。2，提醒全部。其他不提醒
 */
@property (nonatomic, assign)int mentionedType;

/**
 提醒对象，mentionedType 1时有效
 */
@property (nonatomic, strong)NSArray<NSString *> *mentionedTargets;

/**
 引用信息
 */
@property (nonatomic, strong)FootChatQuoteInfo *quoteInfo;
@end
