//
//  TypingMessageContent.h
//  WFChatClient
//
//  Created by heavyrain on 2017/8/16.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatMessageContent.h"

/**
 正在输入类型
 
 - Typing_TEXT : 正在输入文本
 - Typing_VOICE : 正在输入语音
 - Typing_CAMERA : 正在拍摄
 - Typing_LOCATION : 正在选取位置
 - Typing_FILE : 正在选取文件
 */
typedef NS_ENUM(NSInteger, FootChatTypingType) {
    Typing_TEXT = 0,
    Typing_VOICE = 1,
    Typing_CAMERA = 2,
    Typing_LOCATION = 3,
    Typing_FILE = 4
};


/**
 正在输入消息
 */
@interface FootChatTypingMessageContent : FootChatMessageContent

/**
 构造方法

 @param type 输入类型类型。
 @return 正在输入消息
 */
+ (instancetype)contentType:(FootChatTypingType)type;

/**
 输入类型类型。0 文本；1 语言。
 */
@property (nonatomic, assign)FootChatTypingType type;
@end
