//
//  FootChatGroupNotiAcceptVC.m
//  WUHOIBDK
//
//  Created by Ruby on 12/26/23.
//  Copyright © 2023 WildFireChat. All rights reserved.
//

#import "FootChatGroupNotiAcceptVC.h"

@interface FootChatGroupNotiAcceptVC ()
{
    BOOL _isChinese;
}
@property (weak, nonatomic) IBOutlet UIImageView *groupIconView;
@property (weak, nonatomic) IBOutlet UILabel *grouptzboeuNameLabel;

@property (weak, nonatomic) IBOutlet UIImageView *iconView;
@property (weak, nonatomic) IBOutlet UILabel *tzboeuNameLabel;

@property (weak, nonatomic) IBOutlet UIButton *acceptButton;
@property (weak, nonatomic) IBOutlet UIButton *rejectButton;

@property (weak, nonatomic) IBOutlet UILabel *inviteL;


@end

@implementation FootChatGroupNotiAcceptVC

- (void)viewDidLoad {
    [super viewDidLoad];
//    self.view.backgroundColor = UIColor.groupTableViewBackgroundColor;
    
    _isChinese = [CommonHelper.main isChinese];
    
    _groupIconView.layer.cornerRadius = 60.0;
    _iconView.layer.cornerRadius = 25.0;
    
    _acceptButton.layer.cornerRadius = 8.0;
    _rejectButton.layer.cornerRadius = 8.0;
    _rejectButton.layer.borderColor = MAINCOLOR.CGColor;
    _rejectButton.layer.borderWidth = 1.0;
    
    
    // 群名最多两行、左右各留 20pt，超出用"…"（xib 里只有水平居中，没有左右边界）。
    self.grouptzboeuNameLabel.numberOfLines = 2;
    self.grouptzboeuNameLabel.textAlignment = NSTextAlignmentCenter;
    self.grouptzboeuNameLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    UIView *nameHost = self.grouptzboeuNameLabel.superview;
    if (nameHost) {
        [self.grouptzboeuNameLabel.leadingAnchor constraintGreaterThanOrEqualToAnchor:nameHost.leadingAnchor constant:20].active = YES;
        [self.grouptzboeuNameLabel.trailingAnchor constraintLessThanOrEqualToAnchor:nameHost.trailingAnchor constant:-20].active = YES;
    }
    // 被邀请人还不是群成员，本地通常没有这个群的资料：先用本地（可能为空），再向服务器取一次。
    // 原来只读本地，新建群没设群名/头像时这里什么都不显示。
    [self applyGroupInfo:[FootChatIMService.sharedWFCIMService getGroupInfo:_acceptList.groupId refresh:NO]];
    if (_acceptList.groupId.length) {
        __weak typeof(self) ws = self;
        [[AppService sharedAppService] getGroupInfo:_acceptList.groupId success:^(FootChatGroupInfo * _Nonnull groupInfo) {
            dispatch_async(dispatch_get_main_queue(), ^{ [ws applyGroupInfo:groupInfo]; });
        } error:^(int errCode, NSString * _Nonnull message) {
        }];
    }
    
//    如果为邀请 requestUser 是邀请人 checkUser是被邀请人
    FootChatUserInfo *userInfo = [[FootChatUserStore sharedManager] getUserInfo:_acceptList.requestUserId];
    [self.iconView sd_setImageWithURL:URL(userInfo.portrait) placeholderImage:[FootChatImage imageNamed:@"PersonalChat"] options:SDWebImageScaleDownLargeImages
                              context:@{SDWebImageContextImageForceDecodePolicy : @(SDImageForceDecodePolicyNever), SDWebImageContextStoreCacheType : @(SDImageCacheTypeDisk)}];
    self.tzboeuNameLabel.text = (userInfo.alias.length > 0 ? userInfo.alias : userInfo.displayName);
    if (userInfo.finalName.length > 0) {
        self.tzboeuNameLabel.text = userInfo.finalName;
    }
    
    _inviteL.text = (_isChinese ? @"邀请你加入群聊" : @"Invite to join group chat");
    [_acceptButton setTitle:LLLLLL(@"Agree") forState:UIControlStateNormal];
    [_rejectButton setTitle:LLLLLL(@"Reject") forState:UIControlStateNormal];

    if ([_acceptList isExpiredGroupInvitation]) {
        [_acceptButton setTitle:(_isChinese ? @"已过期" : @"Expired") forState:UIControlStateNormal];
        _acceptButton.enabled = NO;
        _acceptButton.backgroundColor = RGBA(0xF6F6F6);
        _rejectButton.hidden = YES;
    }
}

// 群名：群备注 > 群名称 > 默认"群聊"（与建群时没起名的默认名一致）。后面附群人数"(N人)"。
// 人数：服务器 memberCount 优先；取不到时至少按"邀请人 + 你"算 2 人。
- (void)applyGroupInfo:(FootChatGroupInfo *)groupInfo {
    if (groupInfo.portrait.length) {
        [self.groupIconView sd_setImageWithURL:URL(groupInfo.portrait) placeholderImage:[FootChatImage imageNamed:@"groupIcon"] options:SDWebImageScaleDownLargeImages
                                       context:@{SDWebImageContextImageForceDecodePolicy : @(SDImageForceDecodePolicyNever), SDWebImageContextStoreCacheType : @(SDImageCacheTypeDisk)}];
    } else if (!self.groupIconView.image) {
        self.groupIconView.image = [FootChatImage imageNamed:@"groupIcon"];
    }
    NSString *name = groupInfo.displayName.length ? groupInfo.displayName : (_isChinese ? @"群聊" : @"Group chat");
    NSUInteger count = groupInfo.memberCount > 0 ? groupInfo.memberCount : 2;
    self.grouptzboeuNameLabel.text = _isChinese ? [NSString stringWithFormat:@"%@(%lu人)", name, (unsigned long)count]
                                                : [NSString stringWithFormat:@"%@ (%lu)", name, (unsigned long)count];
}

- (IBAction)accept:(UIButton *)sender {
    [self statusAccept:1 sender:sender];
}

- (IBAction)reject:(UIButton *)sender {
    [self statusAccept:2 sender:sender];
}

- (void)statusAccept:(NSInteger)accept sender:(UIButton *)sender {
    if ([_acceptList isExpiredGroupInvitation]) {
        [self.view makeToast:(_isChinese ? @"该群邀请已过期" : @"This group invitation has expired")
                       duration:1.5
                       position:CSToastPositionCenter];
        return;
    }
    if (_acceptList.id.length == 0) {
        return;
    }
    __block MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:self.view animated:YES];
    hud.label.text = LLLLLL(@"Loading");
    [hud showAnimated:YES];
    
    NSDictionary *params = @{@"id":_acceptList.id, @"accept":@(accept)};
    WS(weakself)
    sender.userInteractionEnabled = NO;
    [AppService.sharedAppService groupAccept:params success:^ {
        [hud hideAnimated:YES];
        [weakself.view makeToast:LLLLLL(@"SuccessfulOperation") duration:1.5 position:CSToastPositionCenter];
        
        [[NSNotificationCenter defaultCenter] postNotificationName:kGroupNotificationOperate object:nil userInfo:nil];
        
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakself.navigationController popViewControllerAnimated:YES];
        });
    } error:^(int errCode, NSString * _Nonnull message) {
        [hud hideAnimated:YES];
        sender.userInteractionEnabled = YES;
        NSString *text = @"";
        if (self->_isChinese) {
            text = message;
        }else {
            if ([message containsString:@"失败"]) {
                text = @"Failure...";
            }else if ([message containsString:@"错误"]) {
                text = @"Error...";
            }else {
                text = @"Error...";
            }
        }
        [weakself.view makeToast:text duration:1.5 position:CSToastPositionCenter];
    }];
}

@end
