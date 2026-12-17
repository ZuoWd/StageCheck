//
//  FootChatFriendInfoVC.m
//  WUHOIBDK
//
//  Created by Ruby on 12/13/23.
//  Copyright © 2023 WildFireChat. All rights reserved.
//

#import "UIImageView+FootChatAvatar.h"
#import <objc/runtime.h>
#import "FootChatFriendInfoVC.h"
#import <WFChatClient/FootChatSocketService.h>

#import "FootChatTextModifyVC.h"
#import "FootChatAddValidationVC.h"


@interface FootChatFriendInfoVC ()
{
    BOOL _isChinese;
}
@property (weak, nonatomic) IBOutlet UIScrollView *raeuionjyScrollView;

@property (weak, nonatomic) IBOutlet UIImageView *raeuionjyIconView;
@property (weak, nonatomic) IBOutlet UILabel *raeuionjytzboeuNameLabel;

@property (weak, nonatomic) IBOutlet UIView *raeuionjyIDView;
@property (weak, nonatomic) IBOutlet UILabel *raeuionjyIdLabel;

@property (weak, nonatomic) IBOutlet UIView *muteView;
@property (weak, nonatomic) IBOutlet UISwitch *muteSW;

@property (weak, nonatomic) IBOutlet NSLayoutConstraint *lineViewTop;

@property (weak, nonatomic) IBOutlet UIView *raeuionjy86IDView;
@property (weak, nonatomic) IBOutlet UILabel *raeuionjyIDLabel;
@property (weak, nonatomic) IBOutlet UILabel *raeuionjySexLabel;
@property (weak, nonatomic) IBOutlet NSLayoutConstraint *raeuionjySexTop;
@property (weak, nonatomic) IBOutlet UILabel *raeuionjySignLabel;
@property (weak, nonatomic) IBOutlet NSLayoutConstraint *raeuionjySignLabelRight;

@property (weak, nonatomic) IBOutlet UIButton *signButton;
@property (weak, nonatomic) IBOutlet UIButton *addFriendButton;


@property (nonatomic, strong) FootChatUserInfo *userInfo;
@property (nonatomic, strong) FootChatUserProfileExtra *extraInfo;

@property (nonatomic, strong) NSMutableArray<FootChatGroupMember *> *memberList;
@property (nonatomic, strong) FootChatGroupInfo *groupInfo;


@property (weak, nonatomic) IBOutlet UILabel *muteL;
@property (weak, nonatomic) IBOutlet UILabel *sexL;
@property (weak, nonatomic) IBOutlet UILabel *signL;

// 上次 loadData 显示内容的指纹，网络返回内容相同时不重复刷新
@property (nonatomic, copy) NSString *shownSignature;
@property (nonatomic, assign) BOOL onlineStateQueryInFlight;
@end

@implementation FootChatFriendInfoVC

- (void)loadData {
    self.shownSignature = [self qxq_displaySignature];
    // 用户资料可能来自成员记录、本地用户表或网络，后两者不带群昵称（groupAlias）。
    // 统一用刚拉到的群成员列表补上，名片上显示最新的群昵称。
    if (_groupId.length > 0 && _userInfo) {
        for (FootChatGroupMember *m in self.memberList) {
            if ([m.memberId isEqualToString:self.userId]) {
                if (m.alias.length > 0) _userInfo.groupAlias = m.alias;
                break;
            }
        }
    }
    self.extraInfo = [FootChatUserProfileExtra mj_objectWithKeyValues:self.userInfo.extra];
//    NSLog(@"userInfo2===%@",_userInfo.mj_JSONObject);
    
    // 与会话列表、通讯录共用缩略图缓存，已加载过的头像直接显示，不再先闪默认头像。
    // 资料还没回来（或回来的资料没带头像）时不要设置空地址：空地址会把头像重置成默认头像，
    // 群信息先返回时就会出现"先默认头像、再真实头像"。这时用本地已有的头像。
    if (_userInfo.portrait.length > 0) {
        [_raeuionjyIconView sd_setAvatarWithURLString:_userInfo.portrait
                                          placeholder:[FootChatImage imageNamed:@"PersonalChat"]
                                               userId:_userInfo.userId ?: self.userId
                                         cornerRadius:0];
    } else {
        [self qxq_showLocalAvatar];
    }
    [self limitNameLabelWidth];
    if (_groupId.length > 0) {
        // 从群里进来：备注名 > 群昵称 > 昵称（自己没有备注）。群昵称直接取本地群成员表，保证是最新的。
        NSString *groupNick = [[FootChatGroupStore sharedManager] getGroupMember:_groupId memberId:self.userId].alias;
        if (groupNick.length == 0) groupNick = _userInfo.groupAlias;
        BOOL isMe = [self.userId isEqualToString:[[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"]];
        if (!isMe && _userInfo.alias.length) {
            _raeuionjytzboeuNameLabel.text = _userInfo.alias;
        } else if (groupNick.length) {
            _raeuionjytzboeuNameLabel.text = groupNick;
        } else {
            _raeuionjytzboeuNameLabel.text = _userInfo.displayName ?: @"";
        }
    } else if (_userInfo.alias.length && ![self.userId isEqualToString:[[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"]]) {
        // 名字优先级：备注名 > 群昵称（从群里进来时，见上）> 昵称
        _raeuionjytzboeuNameLabel.text = _userInfo.alias;
    } else if (_userInfo.displayName.length) {
        _raeuionjytzboeuNameLabel.text = _userInfo.displayName;
    } else {
        _raeuionjytzboeuNameLabel.text = @"";
    }
    _raeuionjyIdLabel.text = _userInfo.name;
    _raeuionjyIDLabel.text = _userInfo.name;
    NSString *gender = LLLLLL(@"Other");
    if (_userInfo.gender == 0) {
        gender = LLLLLL(@"Male");
    } else if (_userInfo.gender == 1) {
        gender = LLLLLL(@"Female");
    }
    _raeuionjySexLabel.text = gender;
    
    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    BOOL isImy = [self.userId isEqualToString:userId]; // 是否是本人
    _raeuionjySignLabel.text = _extraInfo.sign.length ? _extraInfo.sign : (isImy ? (_isChinese?@"我什么都没写":@"Nothing written") : (_isChinese?@"对方什么都没有写":@"Nothing written"));
    
    if ([self isGroupOwner:userId] || [self isGroupManager:userId] || isImy) {
        // 是群主或管理员或者本人
        
    }else { // 非本人 非好友
        BOOL isMyFriend = [[FootChatIMService sharedWFCIMService] isMyFriend:self.userId];
        if (!isMyFriend) {
            _raeuionjyIDView.hidden = YES;
            _lineViewTop.constant = 20.0;
            _raeuionjy86IDView.hidden = YES;
            _raeuionjySexTop.constant = 0.0;
        }
    }
    if (isImy) { // 本人
        _addFriendButton.hidden = YES;
    }else {
        _signButton.hidden = YES;
        _raeuionjySignLabelRight.constant = 20.0;
        
        if (_groupId.length > 0) { // 通过群聊过来的、要判断群扩展字段(是否允许群成员互加好友)
            if (_isCardEnter) { // 名片消息进来的
                _addFriendButton.hidden = NO;
            }else {
                FootChatGroupInfo *groupInfo = [FootChatGroupStore.sharedManager getGroupInfoFromDB:_groupId];
                GroupExtraInfo *groupExtra = [GroupExtraInfo mj_objectWithKeyValues:groupInfo.extra];
                if (groupExtra.disableAddFriend == 1) { // 是否禁止群成员互加好友
                    // 规则：禁止互加好友时，普通成员仍可以加群主/管理员；只是不能加其他普通成员。
                    // 原来只判断"我"的身份，没判断对方，普通成员查看群主/管理员资料时也看不到"添加"按钮。
                    if ([self isGroupOwner:self.userId] || [self isGroupManager:self.userId]) {
                        _addFriendButton.hidden = NO;
                    } else if ([self isGroupOwner:userId]) {
                        _addFriendButton.hidden = NO;
                    } else if ([self isGroupManager:userId]) {
                        FootChatGroupMember *myPermissionMember = [self currentGroupMemberPermission:userId];
                        _addFriendButton.hidden = (myPermissionMember.disableAddFriend.intValue == 1);
                    } else {
                        _addFriendButton.hidden = YES;
                    }
                }else {
                    _addFriendButton.hidden = NO;
                }
            }
        }else {
            _addFriendButton.hidden = NO;
        }
    }
    if (_userInfo == nil) {
        _addFriendButton.hidden = YES;
    }
#if DEBUG
    // 诊断"添加"按钮为何隐藏：只记录身份判断结果和数量，不含资料内容。
    if (_groupId.length > 0 && !isImy) {
        GroupExtraInfo *dbgExtra = [GroupExtraInfo mj_objectWithKeyValues:[FootChatGroupStore.sharedManager getGroupInfoFromDB:_groupId].extra];
        NSLog(@"[AddFriend btn] hidden=%d hasUserInfo=%d hasGroupInfo=%d members=%lu targetOwner=%d targetManager=%d meOwner=%d meManager=%d disableAddFriend=%d card=%d friend=%d",
              _addFriendButton.hidden, _userInfo != nil, _groupInfo != nil, (unsigned long)self.memberList.count,
              [self isGroupOwner:self.userId], [self isGroupManager:self.userId],
              [self isGroupOwner:userId], [self isGroupManager:userId],
              (int)dbgExtra.disableAddFriend, _isCardEnter,
              [[FootChatIMService sharedWFCIMService] isMyFriend:self.userId]);
    }
#endif
}
- (void)onGroupMemberUpdated:(NSNotification *)notification {
    if ([self.groupId isEqualToString:notification.object]) {
        [self qxq_loadLocalMembers]; // 只重读对方和我两条
        [self qxq_reloadIfChanged];
    }
}
- (void)onGroupInfoUpdated:(NSNotification *)notification {
    NSArray<FootChatGroupInfo *> *groupInfoList = notification.userInfo[@"groupInfoList"];
    for (FootChatGroupInfo *groupInfo in groupInfoList) {
        if ([self.groupId isEqualToString:groupInfo.target]) {
            _groupInfo = [[FootChatGroupStore sharedManager] getGroupInfoFromDB:_groupId];
        }
    }
}

// 本页只用到两条群成员记录：对方（群昵称、身份、禁言）和我（身份、权限，决定"添加"按钮）。
// 只读这两条，不读整个群的成员。
- (void)qxq_loadLocalMembers {
    NSMutableArray<FootChatGroupMember *> *list = [NSMutableArray array];
    if (_groupId.length) {
        NSString *me = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
        FootChatGroupMember *target = [[FootChatGroupStore sharedManager] getGroupMember:_groupId memberId:_userId];
        if (target) [list addObject:target];
        if (me.length && ![me isEqualToString:_userId]) {
            FootChatGroupMember *mine = [[FootChatGroupStore sharedManager] getGroupMember:_groupId memberId:me];
            if (mine) [list addObject:mine];
        }
    }
    self.memberList = list;
}

// 用网络返回的成员记录替换 memberList 里同一个人的记录
- (void)qxq_mergeMember:(FootChatGroupMember *)member {
    if (member.memberId.length == 0) return;
    if (!self.memberList) self.memberList = [NSMutableArray array];
    NSUInteger idx = [self.memberList indexOfObjectPassingTest:^BOOL(FootChatGroupMember *m, NSUInteger i, BOOL *stop) {
        return [m.memberId isEqualToString:member.memberId];
    }];
    if (idx != NSNotFound) self.memberList[idx] = member; else [self.memberList addObject:member];
}

// 资料页显示内容的指纹：头像、名字、账号、性别、签名、群身份 / 禁止互加好友（影响"添加"按钮）。内容没变就不刷新。
- (NSString *)qxq_displaySignature {
    FootChatUserInfo *u = self.userInfo;
    NSString *groupNick = _groupId.length ? [[FootChatGroupStore sharedManager] getGroupMember:_groupId memberId:_userId].alias : nil;
    NSString *me = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    FootChatGroupMember *myPerm = [self currentGroupMemberPermission:me];
    return [NSString stringWithFormat:@"%@|%@|%@|%@|%@|%@|%d|%@|%@|%d%d%d%d|%@|%@",
            u.portrait ?: @"", u.alias ?: @"", groupNick ?: u.groupAlias ?: @"", u.displayName ?: @"",
            u.finalName ?: @"", u.name ?: @"", u.gender, u.extra ?: @"", self.groupInfo.owner ?: @"",
            [self isGroupOwner:_userId], [self isGroupManager:_userId], [self isGroupOwner:me], [self isGroupManager:me],
            self.groupInfo.extra ?: @"", myPerm.disableAddFriend ?: @""];
}

- (void)qxq_reloadIfChanged {
    if (!self.userInfo) return;
    NSString *sig = [self qxq_displaySignature];
    if ([sig isEqualToString:self.shownSignature]) return;
    [self loadData];
}

// 进入页面立即用本地已有的头像显示，不等网络。群聊里看到的头像就是本地用户表里的这个地址，
// 资料页直接显示同一张图，网络返回后若对方换了头像再替换（见 loadData）。
- (void)qxq_showLocalAvatar {
    FootChatUserInfo *local = self.userInfo;
    if (local.portrait.length == 0) {
        local = _groupId.length ? [[FootChatUserStore sharedManager] getUserInfo:self.userId inGroup:_groupId] : nil;
        if (local.portrait.length == 0) local = [[FootChatUserStore sharedManager] getUserInfo:self.userId];
    }
    if (local.portrait.length == 0) return;
    [_raeuionjyIconView sd_setAvatarWithURLString:local.portrait
                                      placeholder:[FootChatImage imageNamed:@"PersonalChat"]
                                           userId:local.userId ?: self.userId
                                     cornerRadius:0];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _isChinese = [CommonHelper.main isChinese];
    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    if (![self.userId isEqualToString:userId]) {
        self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithCustomView:[self itemImage:@"xaicosgoeMore" action:@selector(raeuionjyMore)]];
    }
    
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onUserInfoUpdated:) name:kUserInfoUpdated object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(updateOnlineState) name:kUserOnlineStateUpdated object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(qxq_onPresenceNotification:) name:kUserOnlineStateUpdated object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(qxq_onPresenceResync:) name:kQXQPresenceResyncNotification object:nil];
    
    _raeuionjyIconView.layer.cornerRadius = 38.0;
    [self qxq_showLocalAvatar];
    _raeuionjyIDView.layer.cornerRadius = 15.0;
    _addFriendButton.layer.cornerRadius = 25.0;
    

    // 先用本地数据（用户表、群信息、群成员表）立即显示头像、名字、性别、添加按钮等，不等网络。
    // 网络返回后只有显示内容变了才刷新（qxq_reloadIfChanged）。
    // 原来：强制全量拉群成员（大群一次 3~4MB）+ 群信息（本地、网络各回调一次）+ 个人资料，每个回调都刷新一次。
    self.userInfo = _groupId.length ? [[FootChatUserStore sharedManager] getUserInfo:_userId inGroup:_groupId]
                                     : [[FootChatUserStore sharedManager] getUserInfo:_userId];
    if (_groupId.length > 0) {
        self.groupInfo = [[FootChatGroupStore sharedManager] getGroupInfoFromDB:_groupId];
        [self qxq_loadLocalMembers];
    }
    if (self.userInfo) {
        [self loadData];
        [self muteStatus];
    }
    __weak typeof(self) weakself = self;
    if (_groupId.length > 0) {
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onGroupMemberUpdated:) name:kGroupMemberUpdated object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onGroupInfoUpdated:) name:kGroupInfoUpdated object:nil];
        // 群信息：本地已显示，这里只取网络最新（群主、禁止互加好友等）。
        [[FootChatGroupService shared] getGroupInfo:_groupId success:^(FootChatGroupInfo * _Nonnull groupInfo) {
            if (groupInfo) weakself.groupInfo = groupInfo;
            [weakself qxq_reloadIfChanged];
            [weakself muteStatus];
        } error:^(int code, NSString * _Nonnull msg) {
        }];
        // 只拉对方和我两条成员记录（/group/member），不再全量拉群成员；结果写回本地群成员表并更新 memberList。
        [[FootChatGroupService shared] getGroupMember:_groupId memberId:_userId success:^(FootChatGroupMember * _Nonnull member) {
            if (!member) return;
            [weakself qxq_mergeMember:member];
            if (!weakself.userInfo && member.userInfo) weakself.userInfo = member.userInfo;
            [weakself qxq_reloadIfChanged];
            [weakself muteStatus];
        } error:^(int code, NSString * _Nonnull msg) {
        }];
        NSString *me = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
        if (me.length && ![me isEqualToString:_userId]) {
            // 我的身份（管理员）和权限（是否允许加管理员为好友）影响"添加"按钮，取网络最新
            [[FootChatGroupService shared] getGroupMember:_groupId memberId:me success:^(FootChatGroupMember * _Nonnull member) {
                if (!member) return;
                [weakself qxq_mergeMember:member];
                [weakself qxq_reloadIfChanged];
            } error:^(int code, NSString * _Nonnull msg) {
            }];
        }
    }
    // 个人资料以 /user/info 为准（头像、昵称、性别、签名）。保留群昵称（接口不带）。
    [[FootChatUserService shared] getUserInfo:_userId success:^(FootChatUserInfo * _Nonnull fresh) {
        if (!fresh) return;
        NSString *groupAlias = weakself.userInfo.groupAlias;
        weakself.userInfo = fresh;
        if (groupAlias.length && fresh.groupAlias.length == 0) fresh.groupAlias = groupAlias;
        [weakself qxq_reloadIfChanged];
        [weakself muteStatus];
    } error:^(int errorCode, NSString * _Nonnull message) {
    }];
    
//    [self loadData];
//    [self muteStatus];
    
    [self queryOtherDevices];

    _muteL.text = LLLLLL(@"Mute");
    _sexL.text = LLLLLL(@"Gender");
    _signL.text = LLLLLL(@"PersonalSignature");
    [_addFriendButton setTitle:(_isChinese ? @"添加" : @"Add") forState:UIControlStateNormal];
}

// 2026-12-08 在线状态不做定时轮询（原 15 秒），靠 WS type=3 推送实时更新；
// WS 重连后服务端不补发断线期间的事件，页面可见时查一次。
- (void)qxq_onPresenceResync:(NSNotification *)notification {
    if (!self.viewIfLoaded.window) return;
    [self queryOtherDevices];
}

- (void)queryOtherDevices {
    if (self.groupId.length > 0 && ![self qxq_canShowGroupOnlineState]) return;
    if (self.onlineStateQueryInFlight) return;
    self.onlineStateQueryInFlight = YES;
    [[AppService sharedAppService] queryOtherDevices:@[self.userId]
                                             success:^(NSArray<FootChatUserOnlineStateModel *> * _Nonnull onlineState) {
        self.onlineStateQueryInFlight = NO;
        if (self.viewIfLoaded.window == nil) return;
        [[FootChatIMService sharedWFCIMService] putUseOnlineStates1:onlineState];
        [self updateOnlineState];
    } error:^(int errCode, NSString * _Nonnull message) {
        self.onlineStateQueryInFlight = NO;
        
    }];
}

- (BOOL)qxq_canShowGroupOnlineState {
    NSString *myUserId = [FootChatNetworkService sharedInstance].userId;
    if (!self.userId.length || [self.userId isEqualToString:myUserId]) return NO;
    FootChatGroupInfo *groupInfo = self.groupInfo ?: [[FootChatGroupStore sharedManager] getGroupInfoFromDB:self.groupId];
    BOOL isOwner = [groupInfo.owner isEqualToString:self.userId];
    FootChatGroupMember *member = [[FootChatGroupStore sharedManager] getGroupMember:self.groupId memberId:self.userId];
    BOOL isManager = member.type == Member_Type_Manager;
    BOOL isFriend = [[FootChatIMService sharedWFCIMService] isMyFriend:self.userId];
    return isOwner || isManager || isFriend;
}

// 2026-12-08 WS 推送对方上线不带设备，单独查一次补设备名（已有在途请求时跳过）。
- (void)qxq_onPresenceNotification:(NSNotification *)notification {
    if (![FootChatSocketService isPresenceOnlineNotification:notification forUser:self.userId]) return;
    [self queryOtherDevices];
}

- (void)updateOnlineState {
    if (self.groupId.length > 0 && ![self qxq_canShowGroupOnlineState]) {
        self.navigationItem.title = nil;
        return;
    }
    if ([FootChatIMService.sharedWFCIMService isEnableUserOnlineState]) { // 是否开启了在线状态
        
        FootChatUserProfileExtra *extraInfo = [FootChatUserProfileExtra mj_objectWithKeyValues:_userInfo.extra];
        if (extraInfo.disableShowLastLoginTime == 0) { // 0 所有人    1 仅通讯录联系人    2 不显示在线时间
            [self onlineState];
        }else if (extraInfo.disableShowLastLoginTime == 1) {
            if ([CommonHelper.main isAddressBookContact:_userInfo.mobile]) {
                [self onlineState];
            }else {
                
            }
        }else {
            
        }
        
    }
}
// 名字在头像下方水平居中，xib 里没有左右边界，名字很长时向两边超出屏幕。
// 补左右各 20pt 的边界，最多两行，超出用"…"。只加一次。
- (void)limitNameLabelWidth {
    UILabel *label = _raeuionjytzboeuNameLabel;
    UIView *host = label.superview;
    if (!host || objc_getAssociatedObject(label, @selector(limitNameLabelWidth))) return;
    objc_setAssociatedObject(label, @selector(limitNameLabelWidth), @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    label.numberOfLines = 2;
    label.textAlignment = NSTextAlignmentCenter;
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    [label.leadingAnchor constraintGreaterThanOrEqualToAnchor:host.leadingAnchor constant:20].active = YES;
    [label.trailingAnchor constraintLessThanOrEqualToAnchor:host.trailingAnchor constant:-20].active = YES;
}

- (void)onlineState {
    FootChatUserOnlineStateModel *state = [[FootChatIMService sharedWFCIMService] getUserOnlineState1:self.userId];
    NSString *platformStr = [CommonHelper.main customerPlatform:state.platform];

    if ([[state.online description] isEqualToString:@"1"] ||
        [[state.online description].lowercaseString isEqualToString:@"true"] ||
        [[state.online description].lowercaseString isEqualToString:@"online"]) {
        self.navigationItem.title = [CommonHelper.main onlineTextWithPlatform:state.platform];
    } else {
        self.navigationItem.title = LLLLLL(@"Offline");
        if (state) {
            NSString *strSeenTime = [CommonHelper.main contactOnlineStatusDesc:[state.updateTimeStamp longLongValue]];
            if (strSeenTime.length) {
                NSString *device = [CommonHelper.main customerPlatform:state.platform];
                self.navigationItem.title = device.length
                    ? [NSString stringWithFormat:@"%@ %@（%@）", strSeenTime, LLLLLL(@"Offline"), device]
                    : [NSString stringWithFormat:@"%@ %@", strSeenTime, LLLLLL(@"Offline")];
            }
        }
    }
    
//    BOOL online = NO;
//    BOOL hasMobileSession = NO;
//    long long mobileLastSeen = 0;
//    if(state.clientStates.count) { //有设备在线
//        if(state.customState.state != 4) { //没有设置为隐身
//            for (FootChatClientState *cs in state.clientStates) {
//                if(cs.state == 0) { // 设备的在线状态，0是在线，1是有session但不在线，其它不在线。
//                    online = YES;
//                    break;
//                }
//                if (cs.state == 1 && (cs.platform == 1 || cs.platform == 2)) {
//                    hasMobileSession = YES;
//                    if(mobileLastSeen < cs.lastSeen) {
//                        mobileLastSeen = cs.lastSeen;
//                    }
//                }
//            }
//        }
//    }
//    if (!online) {
//        if (hasMobileSession && mobileLastSeen > 0) {
//            NSString *strSeenTime = [CommonHelper.main onlineStatusDesc:mobileLastSeen];
//            if (strSeenTime.length) {
//                self.navigationItem.title = [NSString stringWithFormat:@"%@ %@",strSeenTime, LLLLLL(@"Online")];
//            }else {
//                self.navigationItem.title = LLLLLL(@"JustOffTheLine");
//            }
//        }
//    }else {
//        self.navigationItem.title = LLLLLL(@"Online");
//    }
}

- (void)raeuionjyMore {
    UIAlertController *actionSheet = [UIAlertController alertControllerWithTitle:nil message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    UIAlertAction *actionCancel = [UIAlertAction actionWithTitle:LLLLLL(@"Cancel") style:UIAlertActionStyleCancel handler:^(UIAlertAction * _Nonnull action) {
    }];
    UIAlertAction *blackListAction = [UIAlertAction actionWithTitle:LLLLLL(@"JoinTheBlacklist") style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull action) {
        
        UIAlertController *actionSheet = [UIAlertController alertControllerWithTitle:(self->_isChinese?@"加入黑名单后，你将不再接收到对方的任何消息":@"After you are added to the blacklist, you will not receive any messages from the other party") message:nil preferredStyle:UIAlertControllerStyleAlert];
        UIAlertAction *cancelAct = [UIAlertAction actionWithTitle:LLLLLL(@"Cancel") style:UIAlertActionStyleCancel handler:^(UIAlertAction * _Nonnull action) {
        }];
        WS(weakself)
        UIAlertAction *okAct = [UIAlertAction actionWithTitle:LLLLLL(@"AlertButton") style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull action) {
            [weakself addBlackList];
        }];
        [actionSheet addAction:cancelAct];
        [actionSheet addAction:okAct];
        [self presentViewController:actionSheet animated:YES completion:nil];
        
    }];
    [actionSheet addAction:blackListAction];
    [actionSheet addAction:actionCancel];
    [self presentViewController:actionSheet animated:YES completion:nil];
}
- (void)addBlackList {
    MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:self.view animated:YES];
    hud.label.text = LLLLLL(@"Loading");
    [hud showAnimated:YES];
    
    [[AppService sharedAppService] friendBlack:self.userId
                                       success:^{
        [hud hideAnimated:YES];

        MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:self.view animated:YES];
        hud.mode = MBProgressHUDModeText;
        hud.label.text = LLLLLL(@"SuccessfulOperation");
        hud.offset = CGPointMake(0.f, MBProgressMaxOffset);
        [hud hideAnimated:YES afterDelay:1.f];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self.navigationController popViewControllerAnimated:YES];
        });

    } error:^(int errCode, NSString * _Nonnull message) {
        [hud hideAnimated:YES];

        MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:self.view animated:YES];
        hud.mode = MBProgressHUDModeText;
        hud.label.text = LLLLLL(@"LoadFailure");
        hud.offset = CGPointMake(0.f, MBProgressMaxOffset);
        [hud hideAnimated:YES afterDelay:1.f];

    }];
    
//    [[FootChatIMService sharedWFCIMService] setBlackList:self.userId isBlackListed:YES success:^{
//        [hud hideAnimated:YES];
//
//        MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:self.view animated:YES];
//        hud.mode = MBProgressHUDModeText;
//        hud.label.text = LLLLLL(@"SuccessfulOperation");
//        hud.offset = CGPointMake(0.f, MBProgressMaxOffset);
//        [hud hideAnimated:YES afterDelay:1.f];
//        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
//            [self.navigationController popViewControllerAnimated:YES];
//        });
//    } error:^(int error_code) {
//        [hud hideAnimated:YES];
//
//        MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:self.view animated:YES];
//        hud.mode = MBProgressHUDModeText;
//        hud.label.text = LLLLLL(@"LoadFailure");
//        hud.offset = CGPointMake(0.f, MBProgressMaxOffset);
//        [hud hideAnimated:YES afterDelay:1.f];
//    }];
}

// 复制ID
- (IBAction)raeuionjyCopy:(UIButton *)sender {
    UIPasteboard *pasteboard = [UIPasteboard generalPasteboard];
    pasteboard.string = _raeuionjyIdLabel.text;
    
    [SVProgressHUD showSuccessWithStatus:LLLLLL(@"CopySuccessfully")];
    [SVProgressHUD dismissWithDelay:1.0];
}

- (IBAction)sign:(UIButton *)sender { // 个性签名
    FootChatTextModifyVC *vc = FootChatTextModifyVC.new;
    vc.modifyType = Modify_Sign;
    vc.defaultValue = _extraInfo.sign;
    WS(weakself)
    [vc setOnModified:^(NSString * _Nonnull value) {
        weakself.raeuionjySignLabel.text = value;
    }];
    [self.navigationController pushViewController:vc animated:YES];
}


- (IBAction)addFriend:(UIButton *)sender { // 添加好友
    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    FootChatUserInfo *myUserInfo = [[FootChatUserStore sharedManager] getUserInfo:userId];
    
    FootChatAddValidationVC *vc = FootChatAddValidationVC.new;
    vc.userInfo = _userInfo;
    NSString *name = (myUserInfo.alias.length > 0 ? myUserInfo.alias : myUserInfo.displayName);
    if (myUserInfo.finalName.length > 0) {
        name = myUserInfo.finalName;
    }
    vc.name = name;
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)onUserInfoUpdated:(NSNotification *)notification {
    NSArray<FootChatUserInfo *> *userInfoList = notification.userInfo[@"userInfoList"];
    for (FootChatUserInfo *userInfo in userInfoList) {
        if ([self.userId isEqualToString:userInfo.userId]) {
            NSString *groupAlias = self.userInfo.groupAlias;
            self.userInfo = userInfo;
            if (groupAlias.length && userInfo.groupAlias.length == 0) userInfo.groupAlias = groupAlias;
            [self qxq_reloadIfChanged]; // 内容没变不刷新
            break;
        }
    }
}




#pragma mark - 禁言相关

- (IBAction)mute:(UISwitch *)sender {
    if (self.groupInfo.mute) {
        NSString *speakWhenMuted = sender.isOn ? @"0" : @"1";
        [[AppService sharedAppService] groupMemberExtra:@{@"groupId": _groupId,
                                                          @"gid": _groupId,
                                                          @"uid": _userId,
                                                          @"speakWhenMuted": speakWhenMuted} success:^{
            
        } error:^(int errCode, NSString * _Nonnull message) {
            sender.on = !sender.isOn;
        }];
    } else {
        NSString *mute = sender.isOn ? @"1" : @"0";
        [[AppService sharedAppService] groupMemberUpdate:@{@"gid":_groupId, @"uid":_userId, @"mute": mute} success:^{
            
        } error:^(int error_code, NSString * _Nonnull message) {
            sender.on = !sender.isOn;
            if (error_code == ERROR_CODE_NOT_IMPLEMENT) {
                [self.view makeToast:LLLLLL(@"Unrealized")];
            }
        }];
    }
    
//    [FootChatIMService.sharedWFCIMService muteGroupMember:_groupId isSet:(sender.isOn) memberIds:@[_userId] notifyLines:@[@(0)] notifyContent:nil success:^{
//        
//    } error:^(int error_code) {
//        if (error_code == ERROR_CODE_NOT_IMPLEMENT) {
//            [self.view makeToast:LLLLLL(@"Unrealized")];
//        }
//    }];
}

/** 禁言 -> 禁言遵循的原则：
* 群主可以设置所有人禁言(包括管理员)、管理员可以设置普通用户禁言
 */
- (void)muteStatus {
    if (_isCardEnter) {
        [self isShowMute:NO];
        return;
    }
    if (_groupId.length <= 0) {
        [self isShowMute:NO];
        return;
    }
    BOOL isShowMute = NO;
    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    if ([self isGroupOwner:userId]) { // 判断当前登录账号是否是群主
        isShowMute = YES;
        if ([self.userId isEqualToString:userId]) { // 是否进入自己的信息页面
            isShowMute = NO;
        }
    }else { // 如果不是群主  进一步判断是否是管理员
        if ([self isGroupManager:userId]) { // 是管理员
            // 必须得判断对方是否是管理员或者群主
            if ([self isGroupOwner:_userId] || [self isGroupManager:_userId]) { // 如果对方是管理员或者群组 -> 无权设置对方禁言
                isShowMute = NO;
            }else {
                isShowMute = YES;
            }
        }else {
            isShowMute = NO;
        }
    }
    [self isShowMute:isShowMute];
    
    if (isShowMute) {
        for (FootChatGroupMember *member in _memberList) {
            if ([member.memberId isEqualToString:_userId]) {
                if (self.groupInfo.mute) {
                    _muteSW.on = ![self canSpeakWhenGroupMuted:member];
                } else if (member.type == Member_Type_Muted || [member.mute isEqualToString:@"1"]) {
                    _muteSW.on = YES;
                }else {
                    _muteSW.on = NO;
                }
                break;
            }
        }
//        _muteSW.enabled = (_groupInfo.mute == 0);
    }else {
        _muteSW.on = NO;
    }
}

- (void)isShowMute:(BOOL)isShow {
    if (isShow) {
        _muteView.hidden = NO;
        _lineViewTop.constant = 66.0 + 20.0;
    }else {
        _muteView.hidden = YES;
        _lineViewTop.constant = 20.0;
    }
}


- (BOOL)isGroupOwner:(NSString *)userId {
    return [self.groupInfo.owner isEqualToString:userId];
}
- (BOOL)isGroupManager:(NSString *)userId {
    __block BOOL isManager = false;
    [self.memberList enumerateObjectsUsingBlock:^(FootChatGroupMember * _Nonnull obj, NSUInteger idx, BOOL * _Nonnull stop) {
        if ([obj.memberId isEqualToString:userId]) {
            if (obj.type == Member_Type_Manager) {
                isManager = YES;
            }
            *stop = YES;
        }
    }];
    return isManager;
}

- (FootChatGroupMember *)currentGroupMemberPermission:(NSString *)userId {
    for (FootChatGroupMember *member in self.memberList) {
        if ([member.memberId isEqualToString:userId]) {
            if (!member.extra.length) {
                return member;
            }
            FootChatGroupMember *permissionMember = [FootChatGroupMember mj_objectWithKeyValues:member.extra];
            return permissionMember ?: member;
        }
    }
    return nil;
}

- (BOOL)canSpeakWhenGroupMuted:(FootChatGroupMember *)member {
    if (!member.extra.length) {
        return NO;
    }
    NSDictionary *extraDict = member.extra.mj_JSONObject;
    if (![extraDict isKindOfClass:NSDictionary.class]) {
        return NO;
    }
    return [extraDict[@"speakWhenMuted"] integerValue] == 1;
}



@end
