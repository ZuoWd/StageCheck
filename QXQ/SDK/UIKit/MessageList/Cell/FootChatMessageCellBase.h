//
//  MessageCellBase.h
//  WFChat UIKit
//
//  Created by WF Chat on 2017/9/1.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import <UIKit/UIKit.h>
#import "FootChatMessageModel.h"

@class FootChatMessageCellBase;

@protocol FootChatMessageCellDelegate <NSObject>
- (void)didTapMessageCell:(FootChatMessageCellBase *)cell withModel:(FootChatMessageModel *)model;
- (void)didTapMessagePortrait:(FootChatMessageCellBase *)cell withModel:(FootChatMessageModel *)model;
- (void)didLongPressMessageCell:(FootChatMessageCellBase *)cell withModel:(FootChatMessageModel *)model;
- (void)didLongPressMessagePortrait:(FootChatMessageCellBase *)cell withModel:(FootChatMessageModel *)model;
- (void)didTapResendBtn:(FootChatMessageModel *)model;

- (void)didSelectUrl:(FootChatMessageCellBase *)cell withModel:(FootChatMessageModel *)model withUrl:(NSString *)urlString;
- (void)didSelectPhoneNumber:(FootChatMessageCellBase *)cell withModel:(FootChatMessageModel *)model withPhoneNumber:(NSString *)phoneNumber;
- (void)reeditRecalledMessage:(FootChatMessageCellBase *)cell withModel:(FootChatMessageModel *)model;

@optional
- (void)didTapReceiptView:(FootChatMessageCellBase *)cell withModel:(FootChatMessageModel *)model;
- (void)didDoubleTapMessageCell:(FootChatMessageCellBase *)cell withModel:(FootChatMessageModel *)model;
- (void)didTaptzboeuQuoteLabel:(FootChatMessageCellBase *)cell withModel:(FootChatMessageModel *)model;
- (void)didTapArticleCell:(FootChatMessageCellBase *)cell withModel:(FootChatMessageModel *)model withArticle:(FootChatArticle *)article;
@end

@interface FootChatMessageCellBase : UICollectionViewCell
@property (nonatomic, strong)UILabel *timeLabel;
@property (nonatomic, strong)UIView *lastReadContainerView;
@property (nonatomic, strong)FootChatMessageModel *model;
@property (nonatomic, weak)id<FootChatMessageCellDelegate> delegate;
+ (CGSize)sizeForCell:(FootChatMessageModel *)msgModel withViewWidth:(CGFloat)width;
+ (CGFloat)hightForHeaderArea:(FootChatMessageModel *)msgModel;

- (void)onTaped:(id)sender;
- (void)onLongPressed:(id)sender;
@end
