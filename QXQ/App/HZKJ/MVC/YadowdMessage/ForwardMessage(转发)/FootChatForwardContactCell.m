//
//  FootChatForwardContactCell.m
//  WildFireChat
//
//  Created by wtb on 2025/4/23.
//  Copyright © 2025 WildFireChat. All rights reserved.
//

#import "FootChatForwardContactCell.h"

@interface FootChatForwardContactCell ()
@property (weak, nonatomic) IBOutlet UIImageView *portraitImgView;
@property (weak, nonatomic) IBOutlet UILabel *tzboeuNameLabel;
@property IBOutlet UIImageView *selectImg;
// 群名后的红色禁言图标，仅在当前用户于该群被禁言时显示。
@property (nonatomic, strong) UIImageView *muteIconView;
@property (nonatomic, strong) UIColor *normalNameColor;
@end


@implementation FootChatForwardContactCell

- (void)awakeFromNib{
    [super awakeFromNib];
    _portraitImgView.layer.cornerRadius = 20.0;
    self.selectionStyle = UITableViewCellSelectionStyleNone;
    self.normalNameColor = _tzboeuNameLabel.textColor;

    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightSemibold];
    UIImageView *muteIcon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"mic.slash.fill" withConfiguration:config]];
    muteIcon.tintColor = UIColor.systemRedColor;
    muteIcon.translatesAutoresizingMaskIntoConstraints = NO;
    muteIcon.hidden = YES;
    [muteIcon setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [muteIcon setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [self.contentView addSubview:muteIcon];
    self.muteIconView = muteIcon;

    // xib 中名字 label 没有 trailing 约束：补上，长群名截断而不是压住禁言图标或越出屏幕。
    _tzboeuNameLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [_tzboeuNameLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    [NSLayoutConstraint activateConstraints:@[
        [muteIcon.leadingAnchor constraintEqualToAnchor:_tzboeuNameLabel.trailingAnchor constant:4],
        [muteIcon.centerYAnchor constraintEqualToAnchor:_tzboeuNameLabel.centerYAnchor],
        [muteIcon.trailingAnchor constraintLessThanOrEqualToAnchor:self.contentView.trailingAnchor constant:-20],
        [_tzboeuNameLabel.trailingAnchor constraintLessThanOrEqualToAnchor:self.contentView.trailingAnchor constant:-20],
    ]];
}

- (void)setMutedDisabled:(BOOL)muted {
    _mutedDisabled = muted;
    self.muteIconView.hidden = !muted;
    CGFloat alpha = muted ? 0.4 : 1.0;
    self.portraitImgView.alpha = alpha;
    self.selectImg.alpha = alpha;
    self.tzboeuNameLabel.textColor = muted ? UIColor.systemGrayColor : self.normalNameColor;
    // VoiceOver：读出"已禁言"并标记为不可用。
    self.accessibilityTraits = muted ? (UIAccessibilityTraitButton | UIAccessibilityTraitNotEnabled) : UIAccessibilityTraitButton;
    self.accessibilityLabel = muted ? [NSString stringWithFormat:@"%@，%@", self.tzboeuNameLabel.text ?: @"", LLLLLL(@"ForwardGroupMuted")] : nil;
}

- (void)prepareForReuse {
    [super prepareForReuse];
    self.mutedDisabled = NO;
}

- (void)isselectImg:(BOOL)sel {
    self.selectImg.image = sel ? [UIImage imageNamed:@"zhuanfaGroup_select"] :[UIImage imageNamed:@"zhuanfaGroup_"];
}

- (void)setUseInfo:(FootChatUserInfo *)userInfo {
    [_portraitImgView sd_setImageWithURL:URL(userInfo.portrait) placeholderImage: [FootChatImage imageNamed:@"PersonalChat"]  options:SDWebImageScaleDownLargeImages
                                       context:@{SDWebImageContextImageForceDecodePolicy : @(SDImageForceDecodePolicyNever), SDWebImageContextStoreCacheType : @(SDImageCacheTypeDisk)}];
    if (userInfo.finalName.length) {
        self.tzboeuNameLabel.text = userInfo.finalName;
    } else if (userInfo.alias.length) {
        self.tzboeuNameLabel.text = userInfo.alias;
    } else if (userInfo.groupAlias.length) {
        self.tzboeuNameLabel.text = userInfo.groupAlias;
    } else if(userInfo.displayName.length > 0) {
        self.tzboeuNameLabel.text = userInfo.displayName;
    } else {
        // 2026-12-05 转发选人不显示 UID
        self.tzboeuNameLabel.text = LLLLLL(@"User");
    }

}

- (void)setGroupInfo:(FootChatGroupInfo *)groupInfo {
    _groupInfo = groupInfo;
    
    if (groupInfo.displayName.length == 0) {
        _tzboeuNameLabel.text = [NSString stringWithFormat:@"%@(%d)",LLLLLL(@"GroupChat") ,(int)groupInfo.memberCount];
    } else {
        _tzboeuNameLabel.text = [NSString stringWithFormat:@"%@(%d)", groupInfo.displayName, (int)groupInfo.memberCount];
    }

    [_portraitImgView sd_setImageWithURL:URL(groupInfo.portrait) placeholderImage:[FootChatImage imageNamed:@"groupIcon"] options:SDWebImageScaleDownLargeImages
                                     context:@{SDWebImageContextImageForceDecodePolicy : @(SDImageForceDecodePolicyNever), SDWebImageContextStoreCacheType : @(SDImageCacheTypeDisk)}];
}

@end
