//
//  FootChatCompositeImageCell.h
//  WFChatUIKit
//
//  Created by Tom Lee on 2020/10/4.
//  Copyright © 2020 WildFireChat. All rights reserved.
//

#import "FootChatCompositeBaseCell.h"

NS_ASSUME_NONNULL_BEGIN

@interface FootChatCompositeImageCell : FootChatCompositeBaseCell
@property(nonatomic, strong)UIImageView *contentImageView;
@end

/// 2026-12-08 聊天记录（合并转发）里的动态表情：按远程地址加载并播放 GIF。原来没有对应格子，只显示「[动态表情]」文字。
@interface FootChatCompositeStickerCell : FootChatCompositeBaseCell
@end

NS_ASSUME_NONNULL_END
