//
//  FootChatCompositeUnknownCell.h.h
//  WFChatUIKit
//
//  Created by Tom Lee on 2020/10/4.
//  Copyright © 2020 WildFireChat. All rights reserved.
//

#import "FootChatCompositeBaseCell.h"

NS_ASSUME_NONNULL_BEGIN

@interface FootChatCompositeUnknownCell : FootChatCompositeBaseCell
@property(nonatomic, strong)UILabel *contentLabel;
/// 语音消息是否正在播放（由聊天记录页设置，用于显示"播放中"）
@property(nonatomic, assign)BOOL voicePlaying;
@end

NS_ASSUME_NONNULL_END
