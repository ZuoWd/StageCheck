//
//  FootChatGroupIconCVCell.m
//  WUHOIBDK
//
//  Created by Ruby on 12/11/23.
//  Copyright © 2023 WildFireChat. All rights reserved.
//

#import "UIImageView+FootChatAvatar.h"
#import "FootChatGroupIconCVCell.h"

@interface FootChatGroupIconCVCell ()
@property (nonatomic, strong) UIImageView *badgeImageView;
@end

@implementation FootChatGroupIconCVCell

- (void)awakeFromNib {
    [super awakeFromNib];
    _iconView.layer.cornerRadius = 22.0;
    _iconView.layer.masksToBounds = YES;
    
    self.badgeImageView = [[UIImageView alloc] init];
    self.badgeImageView.hidden = YES;
    [self.contentView addSubview:self.badgeImageView];
}

- (void)setMember:(FootChatGroupMember *)member {
    _member = member;
    
    FootChatUserInfo *userInfo = [[FootChatUserStore sharedManager] getUserInfo:_member.memberId inGroup:_member.groupId];
    
    // 与会话列表、通讯录共用缩略图缓存，已加载过的头像直接显示，不再先闪默认头像。
    [_iconView sd_setAvatarWithURLString:userInfo.portrait
                                  placeholder:[FootChatImage imageNamed:@"PersonalChat"]
                                       userId:_member.memberId
                                 cornerRadius:0];
    
    //优先显示群昵称，没有则显示
//    if (member.finalName.length > 0) {
//        _tzboeuNameLabel.text = member.finalName;
//    } else {
//        if (member.alias.length > 0) {
//            _tzboeuNameLabel.text = member.alias;
//        } else {
            // 自己：优先显示自己在本群的昵称（自己没有"备注"，alias 有值时会盖住刚改的群昵称）。
            // 别人：备注优先，其次群昵称、昵称（顺序不变）。
            BOOL isSelf = [_member.memberId isEqualToString:[[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"]];
            if (isSelf && userInfo.groupAlias.length) {
                _tzboeuNameLabel.text = userInfo.groupAlias;
            } else if (userInfo.alias.length) {
                _tzboeuNameLabel.text = userInfo.alias;
            } else if (userInfo.groupAlias.length) {
                _tzboeuNameLabel.text = userInfo.groupAlias;
            } else if (userInfo.displayName.length) {
                _tzboeuNameLabel.text = userInfo.displayName;
            }else {
                _tzboeuNameLabel.text = @"";
            }
//        }
//    }
    [self updateBadge];
}

- (void)setShowsOwnerBadge:(BOOL)showsOwnerBadge {
    _showsOwnerBadge = showsOwnerBadge;
    [self updateBadge];
}

- (void)setShowsManagerBadge:(BOOL)showsManagerBadge {
    _showsManagerBadge = showsManagerBadge;
    [self updateBadge];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat badgeWidth = 15;
    CGFloat badgeHeight = 15;
    self.badgeImageView.frame = CGRectMake(CGRectGetMaxX(self.iconView.frame) - badgeWidth + 2.0,
                                           CGRectGetMaxY(self.iconView.frame) - badgeHeight + 2.0,
                                           badgeWidth,
                                           badgeHeight);
}

- (void)updateBadge {
    NSString *badgeName = nil;
    if (self.showsOwnerBadge) {
        badgeName = @"群主";
    } else if (self.showsManagerBadge) {
        badgeName = @"管理员";
    }
    self.badgeImageView.image = badgeName.length ? [UIImage imageNamed:badgeName] : nil;
    self.badgeImageView.hidden = (badgeName.length == 0);
}

- (void)prepareForReuse {
    [super prepareForReuse];
    [self.iconView sd_cancelCurrentImageLoad];
    self.iconView.image = nil;
    self.showsOwnerBadge = NO;
    self.showsManagerBadge = NO;
    self.badgeImageView.image = nil;
    self.badgeImageView.hidden = YES;
}

@end
