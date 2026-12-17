//
//  TextCell.h
//  WFChat UIKit
//
//  Created by WF Chat on 2017/9/1.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatMessageCell.h"
#import "FootChatAttributedLabel.h"

@interface FootChatTextCell : FootChatMessageCell
@property (strong, nonatomic) FootChatAttributedLabel *yzdoajTextLabel;
/// 气泡里实际显示的文字：群聊 @{userId} 占位符换成本地昵称。详情页等地方要和气泡一致时用它。
+ (NSString *)displayTextForMessage:(FootChatMessage *)message;
/// 只替换字符串里的 @{userId} 占位符（如引用摘要）。非群聊传 nil 原样返回。
+ (NSString *)resolveMentionTokens:(NSString *)text inGroup:(NSString *)groupId;
@end
