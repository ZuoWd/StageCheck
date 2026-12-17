//
//  ConversationTableViewCell.m
//  WFChat UIKit
//
//  Created by WF Chat on 2017/8/29.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatUIKitConversationTVCell.h"
#import "FootChatUIKitUtilities.h"
#import <WFChatClient/WFCChatClient.h>
#import <SDWebImage/SDWebImage.h>
#import "FootChatConfigManager.h"
#import <WFChatUIKit/UIColor+YH.h>
#import <WFChatUIKit/UIFont+YH.h>
#import "FootChatImage.h"
#import <WFChatUIKit/FootChatTextCell.h>

@interface FootChatUIKitConversationTVCell ()

@property (strong, nonatomic) UIView *tzboeuOnlineView; // 0129新增
@property (strong, nonatomic) FootChatUserInfo *userInfo; // 0129新增

@end


@implementation FootChatUIKitConversationTVCell
- (void)awakeFromNib {
    [super awakeFromNib];
    
}

- (void)setSelected:(BOOL)selected animated:(BOOL)animated {
    [super setSelected:selected animated:animated];

}
- (void)layoutSubviews {
    [super layoutSubviews];
    if (!self.isBig) {
        [self tzboeuOnlineView];
        _wsedcPotraitView.frame = CGRectMake(16, 10, 40, 40);
        _wsedcPotraitView.layer.cornerRadius = 20.0;
        _wsedcTargetLabel.frame = CGRectMake(16 + 40 + 20, 11, [UIScreen mainScreen].bounds.size.width - (16 + 40 + 20 + 100), 16);
        _wsedcTargetLabel.font = [UIFont pingFangSCWithWeight:FontWeightStyleRegular size:15];
        _wsedcDigestLabel.frame = CGRectMake(16 + 40 + 20, 11 + 16 + 8, [UIScreen mainScreen].bounds.size.width - (16 + 40 + 20 + 20), 19);
    }

}

- (void)updateUserInfo:(FootChatUserInfo *)userInfo {
    _userInfo = userInfo;
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onUserInfoUpdated:) name:kUserInfoUpdated object:nil];
    if ([userInfo.userId isEqualToString:@"group_message"]) {
        self.wsedcPotraitView.image = [FootChatImage imageNamed:@"GroupNotiIcon"];
        self.wsedcTargetLabel.text = @"群通知";
    }else {
        [self.wsedcPotraitView sd_setImageWithURL:[NSURL URLWithString:[userInfo.portrait stringByAddingPercentEscapesUsingEncoding:NSUTF8StringEncoding]] placeholderImage: [FootChatImage imageNamed:@"PersonalChat"] options:SDWebImageScaleDownLargeImages
                                          context:@{SDWebImageContextImageForceDecodePolicy : @(SDImageForceDecodePolicyNever), SDWebImageContextStoreCacheType : @(SDImageCacheTypeDisk)}];

        if (userInfo.alias.length) {
            self.wsedcTargetLabel.text = userInfo.alias;
        } else if(userInfo.displayName.length > 0) {
            self.wsedcTargetLabel.text = userInfo.displayName;
        } else {
            // 2026-12-05 会话列表不显示 UID
            self.wsedcTargetLabel.text = @"用户";
        }
    }
    
    [self updateOnlineState];
}
- (void)updateOnlineState {
    // 在线状态
    if ([FootChatIMService.sharedWFCIMService isEnableUserOnlineState]) { // 是否开启了在线状态
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(updateOnlineState) name:kUserOnlineStateUpdated object:nil];
        
        NSError *__error = nil;
        // 2026-11-11 extra 为空时 JSONObjectWithData:nil 会抛异常；解析出来不是字典时下标取值会崩。
        NSData *extraData = [_userInfo.extra isKindOfClass:[NSString class]] ? [_userInfo.extra dataUsingEncoding:NSUTF8StringEncoding] : nil;
        NSDictionary *dictionary = extraData ? [NSJSONSerialization JSONObjectWithData:extraData options:kNilOptions error:&__error] : nil;
        if (![dictionary isKindOfClass:[NSDictionary class]]) dictionary = nil;
        if (extraData && !__error) { // extra 为空时按解析失败处理（隐藏），和 extra 为空字符串时一致
            // 0 所有人    1 仅通讯录联系人    2 不显示在线时间
            NSInteger disableShowLastLoginTime = [dictionary[@"disableShowLastLoginTime"] integerValue];
            if (disableShowLastLoginTime == 0) {
                [self onlineState];
            }else if (disableShowLastLoginTime == 1) {
//                if ([CommonHelper.main isAddressBookContact:userInfo.mobile]) {
//                    [self onlineState];
//                }else {
//                    self.tzboeuOnlineView.hidden = YES;
//                }
            }else {
                self.tzboeuOnlineView.hidden = YES;
            }
        }else {
            self.tzboeuOnlineView.hidden = YES;
        }
    }else {
        self.tzboeuOnlineView.hidden = YES;
    }
}
- (void)onlineState {
    FootChatUserOnlineStateModel *state = [[FootChatIMService sharedWFCIMService] getUserOnlineState1:self.info.conversation.target];
    self.tzboeuOnlineView.hidden = ![state.online isEqualToString:@"1"];

//    BOOL online = NO;
//    if (state.clientStates.count) { //有设备在线
//        if(state.customState.state != 4) { //没有设置为隐身
//            for (FootChatClientState *cs in state.clientStates) {
//                if(cs.state == 0) { // 设备的在线状态，0是在线，1是有session但不在线，其它不在线。
//                    online = YES;
//                    break;
//                }
//            }
//        }
//    }
//    self.tzboeuOnlineView.hidden = !online;
}

- (void)updateChannelInfo:(FootChatChannelInfo *)channelInfo {
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onChannelInfoUpdated:) name:kChannelInfoUpdated object:nil];
    
    [self.wsedcPotraitView sd_setImageWithURL:[NSURL URLWithString:[channelInfo.portrait stringByAddingPercentEscapesUsingEncoding:NSUTF8StringEncoding]] placeholderImage:[FootChatImage imageNamed:@"channel_default_portrait"] options:SDWebImageScaleDownLargeImages
                                      context:@{SDWebImageContextImageForceDecodePolicy : @(SDImageForceDecodePolicyNever), SDWebImageContextStoreCacheType : @(SDImageCacheTypeDisk)}];
    
    if(channelInfo.name.length > 0) {
        self.wsedcTargetLabel.text = channelInfo.name;
    } else {
        self.wsedcTargetLabel.text = @"频道";
    }
}

- (void)updateGroupInfo:(FootChatGroupInfo *)groupInfo {
    [[NSNotificationCenter defaultCenter] removeObserver:self name:@"GroupPortraitChanged" object:nil];
    
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onGroupInfoUpdated:) name:kGroupInfoUpdated object:nil];
    
    if(groupInfo.type == GroupType_Organization) {
        if(groupInfo.portrait.length) {
            [self.wsedcPotraitView sd_setImageWithURL:[NSURL URLWithString:[groupInfo.portrait stringByAddingPercentEscapesUsingEncoding:NSUTF8StringEncoding]] placeholderImage:[FootChatImage imageNamed:@"organization_icon"] options:SDWebImageScaleDownLargeImages
                                              context:@{SDWebImageContextImageForceDecodePolicy : @(SDImageForceDecodePolicyNever), SDWebImageContextStoreCacheType : @(SDImageCacheTypeDisk)}];
        } else {
            self.wsedcPotraitView.image = [FootChatImage imageNamed:@"organization_icon"];
        }
    } else { // 群头像  群聊头像
        if (groupInfo.portrait.length) { // 未传群头像 将会生成以9个用户头像组成的群头像、 FootChatIMService 里2277行被注视，实现未传群头像进行显示默认群头像的功能
            [self.wsedcPotraitView sd_setImageWithURL:[NSURL URLWithString:[groupInfo.portrait stringByAddingPercentEscapesUsingEncoding:NSUTF8StringEncoding]] placeholderImage:[FootChatImage imageNamed:@"groupIcon"] options:SDWebImageScaleDownLargeImages
                                              context:@{SDWebImageContextImageForceDecodePolicy : @(SDImageForceDecodePolicyNever), SDWebImageContextStoreCacheType : @(SDImageCacheTypeDisk)}];
        } else {
            __weak typeof(self)ws = self;
            NSString *groupId = groupInfo.target;
            
            [[NSNotificationCenter defaultCenter] addObserverForName:@"GroupPortraitChanged" object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification * _Nonnull note) {
                NSString *path = [note.userInfo objectForKey:@"path"];
                if ([groupId isEqualToString:note.object] && 
                    ((ws.info.conversation.type == Group_Type && [ws.info.conversation.target isEqualToString:groupId]) ||
                     (ws.searchInfo.conversation.type == Group_Type  && [ws.searchInfo.conversation.target isEqualToString:groupId]))) {
                    [ws.wsedcPotraitView sd_setImageWithURL:[NSURL fileURLWithPath:path] placeholderImage:[FootChatImage imageNamed:@"groupIcon"] options:SDWebImageScaleDownLargeImages
                                                    context:@{SDWebImageContextImageForceDecodePolicy : @(SDImageForceDecodePolicyNever), SDWebImageContextStoreCacheType : @(SDImageCacheTypeDisk)}];
                }
            }];
            
//            NSString *path = [FootChatUtilities getGroupGridPortrait:groupInfo.target width:80 generateIfNotExist:YES defaultUserPortrait:^UIImage *(NSString *userId) {
//                return [FootChatImage imageNamed:@"PersonalChat"];
//            }];
//            if (path) {
//                [self.wsedcPotraitView sd_setImageWithURL:[NSURL fileURLWithPath:path] placeholderImage:[FootChatImage imageNamed:@"groupIcon"]];
//            } else {
//                [self.wsedcPotraitView setImage:[FootChatImage imageNamed:@"groupIcon"]];
//            }
            [self.wsedcPotraitView setImage:[FootChatImage imageNamed:@"groupIcon"]];
        }
    }
  
  if(groupInfo.displayName.length > 0) {
    self.wsedcTargetLabel.text = groupInfo.displayName;
  } else {
    self.wsedcTargetLabel.text = @"群聊";
  }
}

- (void)setSearchInfo:(FootChatConversationSearchInfo *)searchInfo {
    _searchInfo = searchInfo;
    self.tzboeuBubbleView.hidden = YES;
    self.wsedcTimeLabel.hidden = YES;
    [self update:searchInfo.conversation];
    if (searchInfo.marchedCount > 1) {
        self.wsedcDigestLabel.text = [NSString stringWithFormat:WFCString(@"NumberOfRecords"), searchInfo.marchedCount];
    } else {
        // 2026-12-05 群消息 @{userId} 占位符要换成名字，与聊天页一致
        NSString *strContent = searchInfo.marchedMessage.digest;
        if (searchInfo.conversation.type == Group_Type && [strContent rangeOfString:@"@{"].location != NSNotFound) {
            strContent = [FootChatTextCell resolveMentionTokens:strContent inGroup:searchInfo.conversation.target];
        }
        NSMutableAttributedString *attrStr = [[NSMutableAttributedString alloc] initWithString:strContent];
        NSRange range = [strContent rangeOfString:searchInfo.keyword options:NSCaseInsensitiveSearch];
        [attrStr addAttribute:NSForegroundColorAttributeName value:[UIColor greenColor] range:range];
        self.wsedcDigestLabel.attributedText = attrStr;
    }
}

- (void)setInfo:(FootChatConversationInfo *)info {
    _info = info;
    if (info.unreadCount.unread == 0) {
        self.tzboeuBubbleView.hidden = YES;
    } else {
        self.tzboeuBubbleView.hidden = NO;
        if (info.isSilent) {
            self.tzboeuBubbleView.isShowNotificationNumber = NO;
        } else {
            self.tzboeuBubbleView.isShowNotificationNumber = YES;
        }
        [self.tzboeuBubbleView setBubbleTipNumber:info.unreadCount.unread];
    }
    
    if (info.isSilent) {
        self.wsedcSilentImgView.hidden = NO;
    } else {
        _wsedcSilentImgView.hidden = YES;
    }
  
    [self update:info.conversation];
    self.wsedcTimeLabel.hidden = NO;
    self.wsedcTimeLabel.text = [FootChatUIKitUtilities formatTimeLabel:info.timestamp];
    
    BOOL darkMode = NO;
    if (@available(iOS 13.0, *)) {
        if(UITraitCollection.currentTraitCollection.userInterfaceStyle == UIUserInterfaceStyleDark) {
            darkMode = YES;
        }
    }
    if (darkMode) {
        if (info.isTop) {
            [self.contentView setBackgroundColor:[UIColor colorWithRed:0.3 green:0.3 blue:0.3 alpha:1.f]];
        } else {
            self.contentView.backgroundColor = [FootChatConfigManager globalManager].backgroudColor;
        }
    } else {
        if (info.isTop) {
            [self.contentView setBackgroundColor:[UIColor colorWithHexString:@"0xf7f7f7"]];
        } else {
            self.contentView.backgroundColor = [UIColor whiteColor];
        }
    }
    
    if (info.lastMessage && info.lastMessage.direction == MessageDirection_Send) {
        if (info.lastMessage.status == Message_Status_Sending) {
            self.wsedcStatusView.image = [FootChatImage imageNamed:@"conversation_message_sending"];
            self.wsedcStatusView.hidden = NO;
        } else if(info.lastMessage.status == Message_Status_Send_Failure) {
            self.wsedcStatusView.image = [FootChatImage imageNamed:@"MessageSendError"];
            self.wsedcStatusView.hidden = NO;
        } else {
            self.wsedcStatusView.hidden = YES;
        }
    } else {
        self.wsedcStatusView.hidden = YES;
    }
    [self updateDigestFrame:!self.wsedcStatusView.hidden];
}

- (void)updateDigestFrame:(BOOL)isSending {
    if (isSending) {
        _wsedcDigestLabel.frame = CGRectMake(16 + 48 + 12 + 18, 40, [UIScreen mainScreen].bounds.size.width - 76 - 16 - 16 - 18, 19);
    } else {
        _wsedcDigestLabel.frame = CGRectMake(16 + 48 + 12, 40, [UIScreen mainScreen].bounds.size.width - 76 - 16 - 16, 19);
    }
}

- (void)update:(FootChatConversation *)conversation {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    
    self.wsedcTargetLabel.textColor = [FootChatConfigManager globalManager].textColor;
    FootChatGroupInfo *groupInfo;
    if(conversation.type == Single_Type) {
        FootChatUserInfo *userInfo = [[FootChatUserStore sharedManager] getUserInfo:conversation.target];
        if(userInfo.userId.length == 0) {
            userInfo = [[FootChatUserInfo alloc] init];
            userInfo.userId = conversation.target;
        }
        [self updateUserInfo:userInfo];
    } else if (conversation.type == Group_Type) {
        groupInfo = [[FootChatIMService sharedWFCIMService] getGroupInfo:conversation.target refresh:NO];
        if(groupInfo.target.length == 0) {
            groupInfo = [[FootChatGroupInfo alloc] init];
            groupInfo.target = conversation.target;
        }
        [self updateGroupInfo:groupInfo];
        self.tzboeuOnlineView.hidden = YES;
    } else if(conversation.type == Channel_Type) {
        FootChatChannelInfo *channelInfo = [[FootChatIMService sharedWFCIMService] getChannelInfo:conversation.target refresh:NO];
        if (channelInfo.channelId.length == 0) {
            channelInfo = [[FootChatChannelInfo alloc] init];
            channelInfo.channelId = conversation.target;
        }
        [self updateChannelInfo:channelInfo];
        self.tzboeuOnlineView.hidden = YES;
    } else if(conversation.type == SecretChat_Type){
//        FootChatSecretChatInfo *secretInfo = [[FootChatIMService sharedWFCIMService] getSecretChatInfo:conversation.target];
        NSString *userId = [[FootChatIMService sharedWFCIMService] getSecretChatInfo:conversation.target].userId;
        FootChatUserInfo *userInfo = [[FootChatUserStore sharedManager] getUserInfo:userId];
        [self updateUserInfo:userInfo];
    } else {
        self.wsedcTargetLabel.text = @"聊天室";
        self.tzboeuOnlineView.hidden = YES;
    }
    
    CGSize size = [FootChatUIKitUtilities getTextDrawingSize:self.wsedcTargetLabel.text font:self.wsedcTargetLabel.font constrainedSize:CGSizeMake([UIScreen mainScreen].bounds.size.width - 76  - 68 - 24, 8000)];
    
    if(conversation.type == SecretChat_Type) {
        self.secretChatView.hidden = NO;
        self.wsedcTargetLabel.frame = CGRectMake(16 + 48 + 12 + 24, 16, size.width, 20);
    } else {
        self.secretChatView.hidden = YES;
        self.wsedcTargetLabel.frame = CGRectMake(16 + 48 + 12, 16, size.width, 20);
    }
    
    if(conversation.type == Group_Type && groupInfo.type == GroupType_Organization) {
        CGRect frame = self.offcialView.frame;
        CGRect targetFrame = self.wsedcTargetLabel.frame;
        frame.origin.x = targetFrame.origin.x + targetFrame.size.width + 4;
        frame.origin.y = targetFrame.origin.y;
        self.offcialView.frame = frame;
        self.offcialView.hidden = NO;
    } else {
        _offcialView.hidden = YES;
    }
    
    self.wsedcPotraitView.layer.cornerRadius = self.wsedcPotraitView.frame.size.height/2.0;
    self.wsedcDigestLabel.attributedText = nil;
    
    NSString *secretChatStateText = nil;
    if(conversation.type == SecretChat_Type) {
        FootChatSecretChatState secretChatState = [[FootChatIMService sharedWFCIMService] getSecretChatInfo:conversation.target].state;
        if (secretChatState == SecretChatState_Starting) {
            secretChatStateText = @"密聊会话建立中，正在等待对方响应。";
        } else if(secretChatState == SecretChatState_Canceled) {
            secretChatStateText = @"密聊会话已取消！";
        }
    }
    
    if(secretChatStateText) {
        self.wsedcDigestLabel.text = secretChatStateText;
    } else if (_info.draft.length) { // 草稿
        NSMutableAttributedString *attString = [[NSMutableAttributedString alloc] initWithString:WFCString(@"[Draft]") attributes:@{NSForegroundColorAttributeName : [UIColor redColor]}];
        
        NSError *__error = nil;
        NSDictionary *dictionary = [NSJSONSerialization JSONObjectWithData:[_info.draft dataUsingEncoding:NSUTF8StringEncoding]
                                                                   options:kNilOptions
                                                                     error:&__error];
        
        // 2026-11-11 草稿内容恰好是 JSON 数组时不是字典，下标取值会崩。
        if (![dictionary isKindOfClass:[NSDictionary class]]) dictionary = nil;
        NSString *text = _info.draft;
        if (!__error) {
            //兼容android/web端
            if([dictionary[@"content"] isKindOfClass:[NSString class]]) {
                text = dictionary[@"content"];
            } else if([dictionary[@"text"] isKindOfClass:[NSString class]]) {
                text = dictionary[@"text"];
            }
        }
        
        [attString appendAttributedString:[[NSAttributedString alloc] initWithString:text]];

        if (_info.conversation.type == Group_Type && _info.unreadCount.unreadMentionAll + _info.unreadCount.unreadMention > 0) {
            NSMutableAttributedString *tmp = [[NSMutableAttributedString alloc] initWithString:@"[有人@你]" attributes:@{NSForegroundColorAttributeName : [UIColor redColor]}];
            [tmp appendAttributedString:attString];
            attString = tmp;
        }
        self.wsedcDigestLabel.attributedText = attString;
    } else if (_info.lastMessage.direction == MessageDirection_Receive && _info.conversation.type == Group_Type) { // 接收
        NSString *groupId = nil;
        if (_info.conversation.type == Group_Type) {
            groupId = _info.conversation.target;
        }
        FootChatUserInfo *sender = [[FootChatUserStore sharedManager] getUserInfo:_info.lastMessage.fromUser inGroup:groupId];
        // 2026-12-05 与 PC 一致：群昵称 > 好友备注 > displayName > finalName（初次同步时本地只有 finalName）；
        // 正文里的 @{userId} 也换成名字，不再显示 UID。
        NSString *senderName = nil;
        if (sender.groupAlias.length) {
            senderName = sender.groupAlias;
        } else if (sender.alias.length) {
            senderName = sender.alias;
        } else if (sender.displayName.length) {
            senderName = sender.displayName;
        } else if (sender.finalName.length) {
            senderName = sender.finalName;
        }
        NSString *digest = _info.lastMessage.digest ?: @"";
        if ([digest rangeOfString:@"@{"].location != NSNotFound) {
            digest = [FootChatTextCell resolveMentionTokens:digest inGroup:groupId];
        }
        if (senderName.length && ![_info.lastMessage.content isKindOfClass:[FootChatNotificationMessageContent class]]) {
            self.wsedcDigestLabel.text = [NSString stringWithFormat:@"%@:%@", senderName, digest];
        } else {
            self.wsedcDigestLabel.text = digest;
        }
        
        if (_info.unreadCount.unreadMentionAll + _info.unreadCount.unreadMention > 0) {
            NSMutableAttributedString *attString = [[NSMutableAttributedString alloc] initWithString:@"[有人@你]" attributes:@{NSForegroundColorAttributeName : [UIColor redColor]}];
            if (self.wsedcDigestLabel.text.length) {
                [attString appendAttributedString:[[NSAttributedString alloc] initWithString:self.wsedcDigestLabel.text]];
            }
            
            self.wsedcDigestLabel.attributedText = attString;
        }
    } else { // FootChatGroupSetManagerNotificationContent      子类重写：- (NSString *)digest:(FootChatMessage *)message
//        if ([_info.lastMessage.content.class isEqual:NSClassFromString(@"FootChatGroupSetManagerNotificationContent")]) {
//            self.wsedcDigestLabel.text = @"";
//            return;
//        }
        NSString *digest = _info.lastMessage.digest ?: @"";
        if (_info.conversation.type == Group_Type && [digest rangeOfString:@"@{"].location != NSNotFound) {
            digest = [FootChatTextCell resolveMentionTokens:digest inGroup:_info.conversation.target];
        }
        self.wsedcDigestLabel.text = digest;
    }
}

- (void)reloadCell {
    [self setInfo:self.info];
}

- (void)onUserInfoUpdated:(NSNotification *)notification {
    NSArray<FootChatUserInfo *> *userInfoList = notification.userInfo[@"userInfoList"];
    FootChatConversationInfo *conv = self.info;
    
    for (FootChatUserInfo *userInfo in userInfoList) {
        if (conv.conversation.type == Single_Type || conv.conversation.type == SecretChat_Type) {
            if([userInfo.userId isEqualToString:conv.conversation.target]) {
                [self reloadCell];
                break;
            }
        }
     
        if ([conv.lastMessage.fromUser isEqualToString:userInfo.userId]) {
            [self reloadCell];
            break;
        }
    }
}

- (void)onGroupInfoUpdated:(NSNotification *)notification {
    NSArray<FootChatGroupInfo *> *groupInfoList = notification.userInfo[@"groupInfoList"];
    FootChatConversationInfo *conv = self.info;
    if(conv.conversation.type == Group_Type) {
        for (FootChatGroupInfo *groupInfo in groupInfoList) {
            if ([conv.conversation.target isEqualToString:groupInfo.target]) {
                [self reloadCell];
                break;
            }
        }
    }
}

- (void)onChannelInfoUpdated:(NSNotification *)notification {
    NSArray<FootChatChannelInfo *> *channelInfoList = notification.userInfo[@"channelInfoList"];
    FootChatConversationInfo *conv = self.info;
    if(conv.conversation.type == Channel_Type) {
        for (FootChatChannelInfo *channelInfo in channelInfoList) {
            if ([conv.conversation.target isEqualToString:channelInfo.channelId]) {
                [self reloadCell];
                break;
            }
        }
    }
}





- (UIImageView *)wsedcPotraitView {
    if (!_wsedcPotraitView) {
        _wsedcPotraitView = [[UIImageView alloc] initWithFrame:CGRectMake(16, 12, 48, 48)]; // CGRectMake(16, 10, 40, 40);
        _wsedcPotraitView.clipsToBounds = YES;
        _wsedcPotraitView.layer.cornerRadius = 24.0; // _wsedcPotraitView.layer.cornerRadius = 20.0;
        [self.contentView addSubview:_wsedcPotraitView];
    }
    return _wsedcPotraitView;
}

- (UIImageView *)wsedcStatusView {
    if (!_wsedcStatusView) {
        _wsedcStatusView = [[UIImageView alloc] initWithFrame:CGRectMake(16 + 48 + 12, 42, 16, 16)];
        _wsedcStatusView.image = [FootChatImage imageNamed:@"conversation_message_sending"];
        [self.contentView addSubview:_wsedcStatusView];
    }
    return _wsedcStatusView;
}

- (UILabel *)wsedcTargetLabel {
    if (!_wsedcTargetLabel) {
        // CGRectMake(16 + 40 + 20, 11, [UIScreen mainScreen].bounds.size.width - (16 + 40 + 20 + 100), 16);
        _wsedcTargetLabel = [[UILabel alloc] initWithFrame:CGRectMake(16 + 48 + 12, 16, [UIScreen mainScreen].bounds.size.width - 76  - 68, 20)];
        _wsedcTargetLabel.font = [UIFont pingFangSCWithWeight:FontWeightStyleRegular size:17]; // [UIFont pingFangSCWithWeight:FontWeightStyleRegular size:15];
        _wsedcTargetLabel.textColor = [FootChatConfigManager globalManager].textColor;
        [self.contentView addSubview:_wsedcTargetLabel];
    }
    return _wsedcTargetLabel;
}

- (UILabel *)offcialView {
    if(!_offcialView) {
        _offcialView = [[UILabel alloc] initWithFrame:CGRectZero];
        _offcialView.font = [UIFont pingFangSCWithWeight:FontWeightStyleRegular size:10];
        _offcialView.layer.cornerRadius = 3;
        _offcialView.layer.masksToBounds = YES;
        _offcialView.textColor = [UIColor whiteColor];
        _offcialView.backgroundColor = [UIColor blueColor];
        _offcialView.textAlignment = NSTextAlignmentCenter;
        _offcialView.text = @"官方";
        CGSize size = [FootChatUIKitUtilities getTextDrawingSize:_offcialView.text font:_offcialView.font constrainedSize:CGSizeMake(200, 200)];
        _offcialView.frame = CGRectMake(0, 0, size.width+4, size.height);
        [self.contentView addSubview:_offcialView];
    }
    return _offcialView;
}

- (UIImageView *)secretChatView {
    if(!_secretChatView) {
        _secretChatView = [[UIImageView alloc] initWithFrame:CGRectMake(16 + 48 + 12, 16, 20, 20)];
        _secretChatView.image = [FootChatImage imageNamed:@"secret_chat_icon"];
        [self.contentView addSubview:_secretChatView];
    }
    return _secretChatView;
}
- (UILabel *)wsedcDigestLabel { // 摘要 ---> 第二行小字
    if (!_wsedcDigestLabel) {
        // CGRectMake(16 + 40 + 20, 11 + 16 + 8, [UIScreen mainScreen].bounds.size.width - (16 + 40 + 20 + 20), 19);
        _wsedcDigestLabel = [[UILabel alloc] initWithFrame:CGRectMake(16 + 48 + 12, 42, [UIScreen mainScreen].bounds.size.width - 76  - 16 - 16, 19)];
        _wsedcDigestLabel.font = [UIFont pingFangSCWithWeight:FontWeightStyleRegular size:14];
        _wsedcDigestLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _wsedcDigestLabel.textColor = [UIColor colorWithHexString:@"b3b3b3"];
        [self.contentView addSubview:_wsedcDigestLabel];
    }
    return _wsedcDigestLabel;
}

- (UIImageView *)wsedcSilentImgView {
    if (!_wsedcSilentImgView) { // 免打扰
        _wsedcSilentImgView = [[UIImageView alloc] initWithFrame:CGRectMake([UIScreen mainScreen].bounds.size.width - 12  - 20, 45, 12, 12)];
        _wsedcSilentImgView.image = [FootChatImage imageNamed:@"conversation_mute"];
        [self.contentView addSubview:_wsedcSilentImgView];
    }
    return _wsedcSilentImgView;
}

- (UILabel *)wsedcTimeLabel {
    if (!_wsedcTimeLabel) { // 时间label
        _wsedcTimeLabel = [[UILabel alloc] initWithFrame:CGRectMake([UIScreen mainScreen].bounds.size.width - 52  - 16, 20, 52, 12)];
        _wsedcTimeLabel.font = [UIFont pingFangSCWithWeight:FontWeightStyleRegular size:12];
        _wsedcTimeLabel.textAlignment = NSTextAlignmentRight;
        _wsedcTimeLabel.textColor = [UIColor colorWithHexString:@"b3b3b3"];
        [self.contentView addSubview:_wsedcTimeLabel];
    }

    return _wsedcTimeLabel;
}

- (FootChatBubbleTipView *)tzboeuBubbleView {
    if (!_tzboeuBubbleView) {
        if(self.wsedcPotraitView) {
            _tzboeuBubbleView = [[FootChatBubbleTipView alloc] initWithSuperView:self.contentView];
            _tzboeuBubbleView.hidden = YES;
        }
    }
    return _tzboeuBubbleView;
}


- (UIView *)tzboeuOnlineView {
    if (!_tzboeuOnlineView) {
        _tzboeuOnlineView = [[UIView alloc] initWithFrame:CGRectMake(CGRectGetMaxX(self.wsedcPotraitView.frame)-10, CGRectGetMaxY(self.wsedcPotraitView.frame)-10.0, 10.0, 10.0)];
        _tzboeuOnlineView.hidden = YES;
        _tzboeuOnlineView.layer.cornerRadius = 5.0;
        _tzboeuOnlineView.layer.masksToBounds = YES;
        _tzboeuOnlineView.layer.borderColor = UIColor.whiteColor.CGColor;
        _tzboeuOnlineView.layer.borderWidth = 2.0;
        _tzboeuOnlineView.backgroundColor = RGBCOLOR(43, 221, 48);
        [self.contentView addSubview:_tzboeuOnlineView];
        [self.contentView bringSubviewToFront:_tzboeuOnlineView];
    }return _tzboeuOnlineView;
}


- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)prepareForReuse {
    [super prepareForReuse];
    [self.wsedcPotraitView sd_cancelCurrentImageLoad];
    self.wsedcPotraitView.image = nil;
}

@end
