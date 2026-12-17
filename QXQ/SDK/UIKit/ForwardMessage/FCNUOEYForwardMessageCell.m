//
//  ForwardMessageCell.m
//  WUHOIBDK
//
//  Created by heavyrain lee on 2018/9/27.
//  Copyright © 2018 WildFireChat. All rights reserved.
//

#import "FCNUOEYForwardMessageCell.h"
#import <SDWebImage/SDWebImage.h>
#import "FootChatImage.h"

@interface FCNUOEYForwardMessageCell()
@property (strong, nonatomic) UIImageView *portrait;
@property (strong, nonatomic) UILabel *name;
@end

@implementation FCNUOEYForwardMessageCell

- (void)awakeFromNib {
    [super awakeFromNib];
    // Initialization code
}

- (void)setSelected:(BOOL)selected animated:(BOOL)animated {
    [super setSelected:selected animated:animated];

    // Configure the view for the selected state
}

- (void)setConversation:(FootChatConversation *)conversation {
    _conversation = conversation;
    NSString *name;
    NSString *portrait;
    
    if (conversation.type == Single_Type) {
        FootChatUserInfo *userInfo = [[FootChatUserStore sharedManager] getUserInfo:conversation.target];
        if (userInfo) {
            name = (userInfo.alias.length > 0 ? userInfo.alias : userInfo.displayName);
            portrait = userInfo.portrait;
        } else {
            name = @"用户"; // 2026-12-05 不显示 UID
        }
        [self.portrait sd_setImageWithURL:[NSURL URLWithString:[portrait stringByAddingPercentEscapesUsingEncoding:NSUTF8StringEncoding]] placeholderImage:[FootChatImage imageNamed:@"PersonalChat"] options:SDWebImageScaleDownLargeImages
                                  context:@{SDWebImageContextImageForceDecodePolicy : @(SDImageForceDecodePolicyNever), SDWebImageContextStoreCacheType : @(SDImageCacheTypeDisk)}];
    } else if (conversation.type == Group_Type) {
        FootChatGroupInfo *groupInfo = [[FootChatIMService sharedWFCIMService] getGroupInfo:conversation.target refresh:NO];
        if (groupInfo) {
            name = groupInfo.displayName;
//            if (groupInfo.portrait.length) {
                [self.portrait sd_setImageWithURL:[NSURL URLWithString:[groupInfo.portrait stringByAddingPercentEscapesUsingEncoding:NSUTF8StringEncoding]] placeholderImage:[FootChatImage imageNamed:@"groupIcon"] options:SDWebImageScaleDownLargeImages
                                          context:@{SDWebImageContextImageForceDecodePolicy : @(SDImageForceDecodePolicyNever), SDWebImageContextStoreCacheType : @(SDImageCacheTypeDisk)}];
//            } else {
//                NSString *path = [FootChatUtilities getGroupGridPortrait:groupInfo.target width:80 generateIfNotExist:YES defaultUserPortrait:^UIImage *(NSString *userId) {
//                    return [FootChatImage imageNamed:@"PersonalChat"];
//                }];
//                
//                if (path) {
//                    [self.portrait sd_setImageWithURL:[NSURL fileURLWithPath:path] placeholderImage:[FootChatImage imageNamed:@"groupIcon"]];
//                }
//            }
        } else {
            name = @"群聊";
            [self.portrait setImage:[FootChatImage imageNamed:@"groupIcon"]];
        }
    } else if (conversation.type == Channel_Type) {
        FootChatChannelInfo *channelInfo = [[FootChatIMService sharedWFCIMService] getChannelInfo:conversation.target refresh:NO];
        if (channelInfo) {
            name = channelInfo.name;
            portrait = channelInfo.portrait;
        } else {
            name = @"频道";
        }
        [self.portrait sd_setImageWithURL:[NSURL URLWithString:[portrait stringByAddingPercentEscapesUsingEncoding:NSUTF8StringEncoding]] placeholderImage:[FootChatImage imageNamed:@"channel_default_portrait"] options:SDWebImageScaleDownLargeImages
                                  context:@{SDWebImageContextImageForceDecodePolicy : @(SDImageForceDecodePolicyNever), SDWebImageContextStoreCacheType : @(SDImageCacheTypeDisk)}];
    } else if (conversation.type == SecretChat_Type) {
        NSString *userId = [[FootChatIMService sharedWFCIMService] getSecretChatInfo:conversation.target].userId;
        FootChatUserInfo *userInfo = [[FootChatUserStore sharedManager] getUserInfo:userId];
        if (userInfo) {
            name = (userInfo.alias.length > 0 ? userInfo.alias : userInfo.displayName);
            portrait = userInfo.portrait;
        } else {
            name = @"用户"; // 2026-12-05 不显示 UID
        }
        [self.portrait sd_setImageWithURL:[NSURL URLWithString:[portrait stringByAddingPercentEscapesUsingEncoding:NSUTF8StringEncoding]] placeholderImage:[FootChatImage imageNamed:@"PersonalChat"] options:SDWebImageScaleDownLargeImages
                                  context:@{SDWebImageContextImageForceDecodePolicy : @(SDImageForceDecodePolicyNever), SDWebImageContextStoreCacheType : @(SDImageCacheTypeDisk)}];
    }
    
    
    self.name.text = name;
}

- (UIImageView *)portrait {
    if (!_portrait) {
        _portrait = [[UIImageView alloc] initWithFrame:CGRectMake(8, 8, 40, 40)];
        [self.contentView addSubview:_portrait];
    }
    return _portrait;
}

- (UILabel *)name {
    if (!_name) {
        _name = [[UILabel alloc] initWithFrame:CGRectMake(56, 16, [UIScreen mainScreen].bounds.size.width - 64, 24)];
        [self.contentView addSubview:_name];
    }
    return _name;
}

- (void)prepareForReuse {
    [super prepareForReuse];
    [self.portrait sd_cancelCurrentImageLoad];
    self.portrait.image = nil;
}

@end
