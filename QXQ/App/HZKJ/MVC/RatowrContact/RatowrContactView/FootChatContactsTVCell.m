//
//  FootChatContactsTVCell.m
//  WUHOIBDK
//
//  Created by Ruby on 12/4/23.
//  Copyright © 2023 WildFireChat. All rights reserved.
//

#import "FootChatContactsTVCell.h"
#import "UIImageView+FootChatAvatar.h"
#import "FootChatGroupStore.h"

@interface FootChatContactsTVCell ()

@property (weak, nonatomic) IBOutlet UIImageView *trewqPortraitView;
@property (weak, nonatomic) IBOutlet UILabel *tzboeuNameLabel;
@property (weak, nonatomic) IBOutlet NSLayoutConstraint *nameTop;
@property (weak, nonatomic) IBOutlet UILabel *onlineLabel;
@property (weak, nonatomic) IBOutlet UIView *tzboeuOnlineView;

@property (nonatomic, assign) BOOL isEnableOnline;

@property (nonatomic, strong) FootChatUserInfo *userInfo;
@property (nonatomic, strong) NSString *userId;
@property (nonatomic, strong) NSString *groupId;

@property (weak, nonatomic) IBOutlet UILabel *groupOwenLabel;
@property (nonatomic, strong) UIImageView *badgeImageView;


// 新增头像缓存和复用控制属性
@property (nonatomic, copy) NSString *cachedAvatarURL;
@property (nonatomic, copy) NSString *cachedUserId;
@property (nonatomic, copy) NSString *cachedNameText;
@property (nonatomic, copy) NSString *cachedOnlineText;
@property (nonatomic, assign) BOOL cachedOnlineHidden;
@property (nonatomic, assign) CGFloat cachedNameTop;
@property (nonatomic, assign) BOOL isChinese;
// 昵称/在线状态右侧不越过"群主/管理员"标签，仅标签可见时启用。
@property (nonatomic, strong) NSLayoutConstraint *nameBeforeRoleConstraint;
@property (nonatomic, strong) NSLayoutConstraint *onlineBeforeRoleConstraint;

@end

static char kAvatarIdentifierKey;

@implementation FootChatContactsTVCell

- (void)awakeFromNib {
    [super awakeFromNib];
    _trewqPortraitView.layer.cornerRadius = 25.0;
    _trewqPortraitView.layer.masksToBounds = YES;
    _tzboeuOnlineView.layer.cornerRadius = 5.0;
    _tzboeuOnlineView.layer.masksToBounds = YES;
    _tzboeuOnlineView.layer.borderColor = UIColor.whiteColor.CGColor;
    _tzboeuOnlineView.layer.borderWidth = 2.0;
    _tzboeuOnlineView.hidden = YES;
    _cachedOnlineHidden = YES;
    // xib 里 nameTop=3（靠上，给在线状态留位），但 isEnableOnline 初始为 NO；
    // setter 因值未变直接 return，首次显示停在靠上，之后切换才变居中，表现为昵称跳动。这里与初始状态对齐。
    _nameTop.constant = (50.0 - 21.0) / 2.0;
    _cachedNameTop = _nameTop.constant;

    // 初始化语言设置
    _isChinese = [CommonHelper.main isChinese];
    
    self.badgeImageView = [[UIImageView alloc] init];
    self.badgeImageView.hidden = YES;
    [self.contentView addSubview:self.badgeImageView];

    // xib 中昵称、在线状态 label 只有 leading 约束，长昵称会越出屏幕；在代码里补 trailing，不改 xib。
    for (UILabel *label in @[_tzboeuNameLabel, _onlineLabel]) {
        if (!label) continue;
        label.lineBreakMode = NSLineBreakByTruncatingTail;
        [label setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
        [label.trailingAnchor constraintLessThanOrEqualToAnchor:self.contentView.trailingAnchor constant:-20].active = YES;
    }
    // 显示"群主/管理员"标签时，昵称不能压到标签上；标签隐藏时该约束停用，好友列表等页面可用满宽度。
    if (_groupOwenLabel) {
        self.nameBeforeRoleConstraint = [_tzboeuNameLabel.trailingAnchor constraintLessThanOrEqualToAnchor:_groupOwenLabel.leadingAnchor constant:-8];
        self.onlineBeforeRoleConstraint = [_onlineLabel.trailingAnchor constraintLessThanOrEqualToAnchor:_groupOwenLabel.leadingAnchor constant:-8];
    }
}

- (void)setRoleLabelVisible:(BOOL)visible {
    self.nameBeforeRoleConstraint.active = visible;
    self.onlineBeforeRoleConstraint.active = visible && self.onlineLabel != nil;
}


//显示管理员
- (void)showGroupManager {
    _groupOwenLabel.hidden = NO;
    _groupOwenLabel.text = LLLLLL(@"Manager");
    _groupOwenLabel.clipsToBounds = YES;
    _groupOwenLabel.layer.cornerRadius = 5;
    _groupOwenLabel.font = [UIFont systemFontOfSize:12];
    _groupOwenLabel.backgroundColor = [UIColor colorWithHexString:@"#4DA5FF"];
    [self setRoleLabelVisible:YES];
    [self updateBadgeImageNamed:@"管理员"];
}

//显示群主
- (void)showGroupOwn {
    _groupOwenLabel.hidden = NO;
    _groupOwenLabel.text = LLLLLL(@"Owner");
    _groupOwenLabel.clipsToBounds = YES;
    _groupOwenLabel.layer.cornerRadius = 5;
    _groupOwenLabel.font = [UIFont systemFontOfSize:12];
    _groupOwenLabel.backgroundColor = [UIColor colorWithHexString:@"#F8C21F"];
    [self setRoleLabelVisible:YES];
    [self updateBadgeImageNamed:@"群主"];
}

//普通成员
- (void)showMember {
    _groupOwenLabel.hidden = YES;
    [self setRoleLabelVisible:NO];
    [self updateBadgeImageNamed:nil];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat badgeWidth = 15;
    CGFloat badgeHeight = 15;
    self.badgeImageView.frame = CGRectMake(CGRectGetMaxX(self.trewqPortraitView.frame) - badgeWidth + 2.0,
                                           CGRectGetMaxY(self.trewqPortraitView.frame) - badgeHeight + 2.0,
                                           badgeWidth,
                                           badgeHeight);
}

- (void)updateBadgeImageNamed:(NSString *)imageName {
    self.badgeImageView.image = imageName.length ? [UIImage imageNamed:imageName] : nil;
    self.badgeImageView.hidden = (imageName.length == 0);
}

- (void)setSelected:(BOOL)selected animated:(BOOL)animated {
    [super setSelected:selected animated:animated];
}

- (void)onUserInfoUpdated:(NSNotification *)notification {
    NSArray<FootChatUserInfo *> *userInfoList = notification.userInfo[@"userInfoList"];
    
    // 优化：检查当前cell是否仍然显示相同的用户
    NSString *currentUserId = [self.trewqPortraitView avatarIdentifier];
    if (!currentUserId) return;
    
    for (FootChatUserInfo *userInfo in userInfoList) {
        if ([currentUserId isEqualToString:userInfo.userId]) {
            [self updateUserInfo:userInfo];
            break;
        }
    }
}

- (void)setUserId:(NSString *)userId groupId:(NSString *)groupId {
    _userId = userId;
    _groupId = groupId;
    
    // 优化：统一管理通知
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onUserInfoUpdated:) name:kUserInfoUpdated object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(qxq_onUserOnlineStateUpdated:) name:kUserOnlineStateUpdated object:nil];
    
    FootChatUserInfo *userInfo = [[FootChatUserStore sharedManager] getUserInfo:userId inGroup:groupId];
    if(userInfo.userId.length == 0) {
        userInfo = [[FootChatUserInfo alloc] init];
        userInfo.userId = userId;
    }
    [self updateUserInfo:userInfo];
}

- (void)updateOnlineState {
    [self updateUserInfo:_userInfo];
}

- (void)updateUserInfo:(FootChatUserInfo *)userInfo {
    if(!userInfo) {
        return;
    }
    
    _userInfo = userInfo;
    
    // 优化2：移除旧的通知监听，添加新的
    [[NSNotificationCenter defaultCenter] removeObserver:self name:kUserInfoUpdated object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onUserInfoUpdated:) name:kUserInfoUpdated object:nil];
    
    // 优化3：处理特殊用户（客服、机器人等）- 这些需要立即设置，不参与缓存检查
    if ([self handleSpecialUsers:userInfo]) {
        [self updateOnlineStateIfNeeded];
        return;
    }
    
    // 优化4：普通用户的头像缓存检查
    if ([_cachedAvatarURL isEqualToString:userInfo.portrait] &&
        [_cachedUserId isEqualToString:userInfo.userId]) {
        // 头像信息未变化，跳过加载
        NSLog(@"🔄 头像缓存命中，跳过加载: %@", userInfo.userId);
    } else {
        _cachedAvatarURL = userInfo.portrait;
        _cachedUserId = userInfo.userId;
        
        if (userInfo.portrait && userInfo.portrait.length > 0) {
            [self.trewqPortraitView sd_setAvatarWithURLString:userInfo.portrait
                                                 placeholder:[FootChatImage imageNamed:@"PersonalChat"]
                                                      userId:userInfo.userId
                                                cornerRadius:0];
        } else {
            [self.trewqPortraitView setAvatarIdentifier:userInfo.userId ?: @""];
            self.trewqPortraitView.image = [FootChatImage imageNamed:@"PersonalChat"];
        }
    }
    
    // 优化5：设置用户名
    [self setupUserName:userInfo];
    [self updateOnlineStateIfNeeded];
}

// 新增方法：处理特殊用户
- (BOOL)handleSpecialUsers:(FootChatUserInfo *)userInfo {
    NSString *userId = userInfo.userId;
    
    [self.trewqPortraitView setAvatarIdentifier:userId ?: @""];
    
    if ([userId isEqualToString:@"customer_service"]) {
        self.trewqPortraitView.image = IMAGENAME(@"customerService");
        self.tzboeuNameLabel.text = LLLLLL(@"AppCustomerService");
        return YES;
    } else if ([userId isEqualToString:@"group_message"]) {
        self.trewqPortraitView.image = [FootChatImage imageNamed:@"GroupNotiIcon"];
        self.tzboeuNameLabel.text = LLLLLL(@"GroupNotifications");
        return YES;
    } else if ([userId isEqualToString:@"FireRobot"]) {
        if (userInfo.portrait.length <= 0) {
            self.trewqPortraitView.image = IMAGENAME(@"QXQ IM");
        }
        self.tzboeuNameLabel.text = @"QXQ IM";
        return YES;
    } else if ([userId isEqualToString:@"wfc_file_transfer"]) {
        self.tzboeuNameLabel.text = _isChinese ? @"文件传输助手" : @"Transmission Assistant";
        // 文件传输助手可能也需要特殊头像处理
        if (!userInfo.portrait || userInfo.portrait.length == 0) {
            self.trewqPortraitView.image = [FootChatImage imageNamed:@"PersonalChat"];
        }
        return YES;
    }
    
    return NO;
}

// 新增方法：设置用户名
- (void)setupUserName:(FootChatUserInfo *)userInfo {
    NSString *nameText = nil;
    // 2026-12-04 与 PC DisplayNameMgr 一致：群里 群昵称 > 好友备注 > 群成员记录的 finalName > 昵称；
    // 单聊 好友备注 > 昵称。不用用户表的 finalName。
    NSString *memberFinalName = nil;
    if (_groupId.length > 0 && userInfo.userId.length) {
        memberFinalName = [[FootChatGroupStore sharedManager] getGroupMember:_groupId memberId:userInfo.userId].finalName;
    }
    if (_groupId.length > 0) {
        // 群聊场景
        if (userInfo.groupAlias.length) {
            nameText = userInfo.groupAlias;
        } else if (userInfo.alias.length) {
            nameText = userInfo.alias;
        } else if (memberFinalName.length) {
            nameText = memberFinalName;
        } else if(userInfo.displayName.length > 0) {
            nameText = userInfo.displayName;
        } else if(userInfo.finalName.length > 0) {
            nameText = userInfo.finalName; // 2026-12-05 兜底
        } else {
            nameText = LLLLLL(@"User"); // 2026-12-05 通讯录不显示 UID
        }
    } else {
        // 非群聊场景
        if (userInfo.alias.length) {
            nameText = userInfo.alias;
        } else if(userInfo.displayName.length > 0) {
            nameText = userInfo.displayName;
        } else if(userInfo.finalName.length > 0) {
            nameText = userInfo.finalName; // 2026-12-05 兜底
        } else {
            nameText = LLLLLL(@"User"); // 2026-12-05 通讯录不显示 UID
        }
    }

    if ([self.cachedNameText isEqualToString:nameText]) {
        return;
    }
    self.cachedNameText = nameText;
    self.tzboeuNameLabel.text = nameText;
}

// 优化 updateOnlineStateIfNeeded 方法
// 2026-12-08 WS 在线事件（字典数组，带 userId）只处理与本行用户有关的；
// 好友上万时每批事件会通知所有存活的 cell，无关的 cell 直接返回，不解析 extra。HTTP 查询发出的通知（模型数组）照常刷新。
- (void)qxq_onUserOnlineStateUpdated:(NSNotification *)notification {
    NSArray *events = [notification.object isKindOfClass:NSArray.class] ? notification.object : nil;
    if (events.count && [events.firstObject isKindOfClass:NSDictionary.class]) {
        NSString *myUid = self->_userInfo.userId;
        BOOL related = NO;
        for (NSDictionary *e in events) {
            if ([e isKindOfClass:NSDictionary.class] && [[e[@"userId"] description] isEqualToString:myUid]) { related = YES; break; }
        }
        if (!related) return;
    }
    [self updateOnlineStateIfNeeded];
}

- (void)updateOnlineStateIfNeeded {
    if (![FootChatIMService.sharedWFCIMService isEnableUserOnlineState]) {
        self.isEnableOnline = NO;
        [self updateOnlineLabelText:nil showDot:NO];
        return;
    }

    FootChatUserProfileExtra *extraInfo = [FootChatUserProfileExtra mj_objectWithKeyValues:self->_userInfo.extra];
    if ([self.cachedUserId isEqualToString:self->_userInfo.userId]) {
        [self updateOnlineViewWithExtraInfo:extraInfo];
    }
}

- (void)updateOnlineLabelText:(NSString *)text showDot:(BOOL)showDot {
    BOOL hidden = !self.isEnableOnline || !showDot;
    BOOL labelHidden = !self.isEnableOnline || text.length == 0;
    [UIView performWithoutAnimation:^{
        if (self.cachedOnlineHidden != hidden) {
            self.cachedOnlineHidden = hidden;
            self.tzboeuOnlineView.hidden = hidden;
        }

        if (self.onlineLabel.hidden != labelHidden) {
            self.onlineLabel.hidden = labelHidden;
        }

        if ((text == nil && self.cachedOnlineText != nil) ||
            (text != nil && ![self.cachedOnlineText isEqualToString:text])) {
            self.cachedOnlineText = text;
            self.onlineLabel.text = text;
        }
    }];
}

- (BOOL)qxq_canShowOnlineState {
    if (!self.groupId.length) return YES;
    FootChatGroupInfo *groupInfo = [[FootChatGroupStore sharedManager] getGroupInfoFromDB:self.groupId];
    BOOL isOwner = [groupInfo.owner isEqualToString:self.userId];
    FootChatGroupMember *member = [[FootChatGroupStore sharedManager] getGroupMember:self.groupId memberId:self.userId];
    BOOL isManager = member.type == Member_Type_Manager;
    BOOL isFriend = [[FootChatIMService sharedWFCIMService] isMyFriend:self.userId];
    BOOL isSelf = [[FootChatNetworkService sharedInstance].userId isEqualToString:self.userId];
    return !isSelf && (isOwner || isManager || isFriend);
}

- (void)updateOnlineViewWithExtraInfo:(FootChatUserProfileExtra *)extraInfo {
    if (![self qxq_canShowOnlineState]) {
        self.isEnableOnline = NO;
        [self updateOnlineLabelText:nil showDot:NO];
        return;
    }
    if (extraInfo != nil) {
        // 0 所有人    1 仅通讯录联系人    2 不显示在线时间
        if (extraInfo.disableShowLastLoginTime == 0) {
            self.isEnableOnline = YES;
            [self onlineState];
        } else if (extraInfo.disableShowLastLoginTime == 1) {
            if ([[FootChatIMService sharedWFCIMService] isMyFriend:_userInfo.userId]) {
                self.isEnableOnline = YES;
                [self onlineState];
            } else {
                self.isEnableOnline = NO;
                [self updateOnlineLabelText:nil showDot:NO];
            }
        } else {
            self.isEnableOnline = NO;
            [self updateOnlineLabelText:nil showDot:NO];
        }
    } else {
        self.isEnableOnline = NO;
        [self updateOnlineLabelText:nil showDot:NO];
    }
}

// 优化 onlineState 方法
- (void)onlineState {
    // 检查复用
    if (![[self.trewqPortraitView avatarIdentifier] isEqualToString:_userInfo.userId]) {
        return;
    }
    FootChatUserOnlineStateModel *state = [[FootChatIMService sharedWFCIMService] getUserOnlineState1:_userInfo.userId];
    if (state) {
        // 2026-12-08 与聊天页（12-07 修改）统一：在线「在线（设备）」，离线「时间 离线（设备）」，全角括号。
        NSString *online = [state.online description].lowercaseString;
        if ([online isEqualToString:@"1"] || [online isEqualToString:@"true"] || [online isEqualToString:@"online"]) {
            [self updateOnlineLabelText:[CommonHelper.main onlineTextWithPlatform:state.platform] showDot:YES];
        } else {
            NSString *strSeenTime = [CommonHelper.main contactOnlineStatusDesc:[state.updateTimeStamp longLongValue]];
            NSString *text = nil;
            if (strSeenTime.length) {
                NSString *device = [CommonHelper.main customerPlatform:state.platform];
                text = device.length
                    ? [NSString stringWithFormat:@"%@ %@（%@）", strSeenTime, LLLLLL(@"Offline"), device]
                    : [NSString stringWithFormat:@"%@ %@", strSeenTime, LLLLLL(@"Offline")];
            } else {
                text = LLLLLL(@"Offline");
            }
            [self updateOnlineLabelText:text showDot:NO];
        }
    } else {
        self.isEnableOnline = NO;
        [self updateOnlineLabelText:nil showDot:NO];
    }
}

- (void)setIsEnableOnline:(BOOL)isEnableOnline {
    if (_isEnableOnline == isEnableOnline) {
        return;
    }
    _isEnableOnline = isEnableOnline;

    [UIView performWithoutAnimation:^{
        CGFloat targetTop = _isEnableOnline ? 3.0 : (50.0-21.0)/2.0;
        if (fabs(_nameTop.constant - targetTop) > 0.1) {
            _nameTop.constant = targetTop;
        }

        if (!_isEnableOnline && _tzboeuOnlineView.hidden != YES) {
            _tzboeuOnlineView.hidden = YES;
            _cachedOnlineHidden = YES;
        }
        [self.contentView layoutIfNeeded];
    }];
}

- (void)prepareForReuse {
    [super prepareForReuse];

    // 保留已显示内容，避免复用时文字闪烁
    self.groupOwenLabel.hidden = YES;
    [self setRoleLabelVisible:NO];
    [self updateBadgeImageNamed:nil];

    // 复用时不清空文本，新的 setUserId 会同步刷新
    _userInfo = nil;

    // 移除通知监听
    [[NSNotificationCenter defaultCenter] removeObserver:self name:kUserInfoUpdated object:nil];

    // 取消图片加载
    [self.trewqPortraitView sd_cancelCurrentImageLoad];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    
    // 清理关联对象
    id observer = objc_getAssociatedObject(self, &kAvatarIdentifierKey);
    if (observer) {
        [[NSNotificationCenter defaultCenter] removeObserver:observer];
    }
}

@end
