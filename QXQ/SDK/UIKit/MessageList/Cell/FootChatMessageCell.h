//
//  MessageCell.h
//  WFChat UIKit
//
//  Created by WF Chat on 2017/9/1.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import <UIKit/UIKit.h>
#import "FootChatMessageCellBase.h"

@class FootChatQuoteInfo;

@interface FootChatMessageCell : FootChatMessageCellBase
+ (CGSize)sizeForClientArea:(FootChatMessageModel *)msgModel withViewWidth:(CGFloat)width;
+ (FootChatQuoteInfo *)quoteInfoForModel:(FootChatMessageModel *)msgModel;
@property (nonatomic, strong)UIImageView *trewqPortraitView;
@property (nonatomic, strong)UIButton *tzboeuUnreadButton;
@property (nonatomic, strong)UILabel *tzboeuNameLabel;
@property (nonatomic, strong)UIImageView *tzboeuBubbleView;
@property (nonatomic, strong)UIView *tzboeuContentArea;
@property (nonatomic, strong)UIView *tzboeuQuoteContainer;
@property (nonatomic, strong)UILabel *tzboeuQuoteLabel;

@property (nonatomic, copy) NSString *cachedAvatarURL;
@property (nonatomic, copy) NSString *cachedUserId;
- (void)setMaskImage:(UIImage *)maskImage;
/// 只刷新已读/送达标识，避免为回执变化重建整条消息 Cell。
- (void)updateReceiptView;
/// 2026-11-06 发送人资料（先查内存缓存，没有再查库）。groupId 为空时不查群成员表。
+ (FootChatUserInfo *)qxq_cachedUserInfo:(NSString *)userId inGroup:(NSString *)groupId;
@end
