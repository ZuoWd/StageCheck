//
//  ConversationSearchTableViewCell.m
//  WFChat UIKit
//
//  Created by WF Chat on 2017/8/29.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatConversationSearchTVCell.h"
#import "FootChatUIKitUtilities.h"
#import <WFChatClient/WFCChatClient.h>
#import <SDWebImage/SDWebImage.h>
#import "FootChatConfigManager.h"
#import "FootChatImage.h"
#import <WFChatUIKit/FootChatTextCell.h>

@implementation FootChatConversationSearchTVCell
- (void)awakeFromNib {
    [super awakeFromNib];
    
}

- (void)setSelected:(BOOL)selected animated:(BOOL)animated {
    [super setSelected:selected animated:animated];

}
  

  
- (void)updateUserInfo:(FootChatUserInfo *)userInfo {
  [self.wsedcPotraitView sd_setImageWithURL:[NSURL URLWithString:[userInfo.portrait stringByAddingPercentEscapesUsingEncoding:NSUTF8StringEncoding]] placeholderImage: [FootChatImage imageNamed:@"PersonalChat"] options:SDWebImageScaleDownLargeImages
                                    context:@{SDWebImageContextImageForceDecodePolicy : @(SDImageForceDecodePolicyNever), SDWebImageContextStoreCacheType : @(SDImageCacheTypeDisk)}];
  
    // 2026-12-05 与 PC 一致：群昵称 > 好友备注 > displayName > finalName，都没有才显示 <ID>
    NSString *groupId = self.message.conversation.type == Group_Type ? self.message.conversation.target : nil;
    NSString *name = nil;
    if (groupId.length && userInfo.groupAlias.length) {
        name = userInfo.groupAlias;
    } else if (userInfo.alias.length) {
        name = userInfo.alias;
    } else if (userInfo.displayName.length) {
        name = userInfo.displayName;
    } else if (userInfo.finalName.length) {
        name = userInfo.finalName;
    }
    // 2026-12-05 搜索结果不显示 UID
    self.wsedcTargetLabel.text = name.length ? name : @"用户";
}

- (void)setMessage:(FootChatMessage *)message {
    _message = message;
    
    FootChatUserInfo *userInfo = [[FootChatUserStore sharedManager] getUserInfo:message.fromUser];
    if(userInfo.userId.length == 0) {
        userInfo = [[FootChatUserInfo alloc] init];
        userInfo.userId = message.fromUser;
    }
    [self updateUserInfo:userInfo];
    
    // 2026-12-05 搜索结果显示 UID：群消息正文里存的是 @{userId} 占位符，原样显示成了 @数字。
    // 与聊天页、通知同一套替换规则（见 2026-11-27 群通知那条）。
    NSString *strContent = message.digest;
    if (message.conversation.type == Group_Type && [strContent rangeOfString:@"@{"].location != NSNotFound) {
        strContent = [FootChatTextCell resolveMentionTokens:strContent inGroup:message.conversation.target];
    }
    NSMutableAttributedString *attrStr = [[NSMutableAttributedString alloc] initWithString:strContent];
    NSRange range = [strContent rangeOfString:self.keyword options:NSCaseInsensitiveSearch];
    [attrStr addAttribute:NSForegroundColorAttributeName value:[UIColor blueColor] range:range];
    self.wsedcDigestLabel.attributedText = attrStr;
    
    self.wsedcTimeLabel.hidden = NO;
    self.wsedcTimeLabel.text = [FootChatUIKitUtilities formatTimeLabel:message.serverTime];
    self.contentView.backgroundColor = [FootChatConfigManager globalManager].backgroudColor;
}

- (UIImageView *)wsedcPotraitView {
    if (!_wsedcPotraitView) {
        _wsedcPotraitView = [[UIImageView alloc] initWithFrame:CGRectMake(19, 19, 30, 30)];
        _wsedcPotraitView.clipsToBounds = YES;
        _wsedcPotraitView.layer.cornerRadius = 5.0;
        [self.contentView addSubview:_wsedcPotraitView];
    }
    return _wsedcPotraitView;
}

- (UILabel *)wsedcTargetLabel {
    if (!_wsedcTargetLabel) {
        _wsedcTargetLabel = [[UILabel alloc] initWithFrame:CGRectMake(16 + 28 + 16, 19, [UIScreen mainScreen].bounds.size.width - 68  - 68, 10)];
        _wsedcTargetLabel.font = [UIFont systemFontOfSize:10];
        _wsedcTargetLabel.textColor = [UIColor grayColor];
        [self.contentView addSubview:_wsedcTargetLabel];
    }
    return _wsedcTargetLabel;
}

- (UILabel *)wsedcDigestLabel {
    if (!_wsedcDigestLabel) {
        _wsedcDigestLabel = [[UILabel alloc] initWithFrame:CGRectMake(16 + 28 + 16, 34, [UIScreen mainScreen].bounds.size.width - 60  - 16, 14)];
        _wsedcDigestLabel.font = [UIFont systemFontOfSize:14];
        _wsedcDigestLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self.contentView addSubview:_wsedcDigestLabel];
    }
    return _wsedcDigestLabel;
}

- (UILabel *)wsedcTimeLabel {
    if (!_wsedcTimeLabel) {
        _wsedcTimeLabel = [[UILabel alloc] initWithFrame:CGRectMake([UIScreen mainScreen].bounds.size.width - 52  - 8, 18, 52, 12)];
        _wsedcTimeLabel.font = [UIFont systemFontOfSize:11];
        _wsedcTimeLabel.textAlignment = NSTextAlignmentRight;
        _wsedcTimeLabel.textColor = [UIColor grayColor];
        [self.contentView addSubview:_wsedcTimeLabel];
    }
    return _wsedcTimeLabel;
}

- (void)prepareForReuse {
    [super prepareForReuse];
    [self.wsedcPotraitView sd_cancelCurrentImageLoad];
    self.wsedcPotraitView.image = nil;
}

@end
