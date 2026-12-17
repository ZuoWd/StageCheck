//
//  FootChatMemberInfoVC.m
//  QXQ
//
//  Created by Loooooo on 10/18/23.
//

#import "UIImageView+FootChatAvatar.h"
#import <objc/runtime.h>
#import "FootChatMemberInfoVC.h"
#import <WFChatClient/FootChatSocketService.h>
#import <WFChatClient/FootChatMessageStore.h>
#import "FootChatMessageVC.h"

#import "FootChatContactVC.h"
#import "FootChatTextModifyVC.h"
#import "FootChatCommonGroupVC.h"
#import "FootChatShareCardVC.h"


@interface FootChatMemberInfoVC ()
{
    NSArray *_groupIds;
    BOOL _isChinese;
}
@property (weak, nonatomic) IBOutlet UIScrollView *raeuionjyScrollView;

@property (weak, nonatomic) IBOutlet UIImageView *raeuionjyIconView;
@property (weak, nonatomic) IBOutlet UILabel *raeuionjytzboeuNameLabel;

@property (weak, nonatomic) IBOutlet UIView *raeuionjyIDView;
@property (weak, nonatomic) IBOutlet UILabel *raeuionjyIdLabel;
@property (weak, nonatomic) IBOutlet UILabel *raeuionjySignLabel;

@property (weak, nonatomic) IBOutlet UIView *muteView;
@property (weak, nonatomic) IBOutlet UISwitch *muteSW;

@property (weak, nonatomic) IBOutlet NSLayoutConstraint *sexTop;
@property (weak, nonatomic) IBOutlet UILabel *raeuionjySexLabel;
@property (weak, nonatomic) IBOutlet UILabel *raeuionjyPhoneLabel;
@property (weak, nonatomic) IBOutlet UILabel *raeuionjyRemarkLabel;

@property (weak, nonatomic) IBOutlet UILabel *raeuionjyNumLabel;

@property (weak, nonatomic) IBOutlet UISwitch *raeuionjyDisturbSW;

@property (weak, nonatomic) IBOutlet UIButton *raeuionjyStarButton;
@property (weak, nonatomic) IBOutlet UIButton *raeuionjyMsgButton;


@property (nonatomic, strong) FootChatUserInfo *userInfo;
@property (nonatomic, strong) FootChatConversation *conversation;
@property (nonatomic, strong) FootChatConversationInfo *conversationInfo;
@property (nonatomic, strong) FootChatUserProfileExtra *extraInfo;

@property (nonatomic, strong) FootChatGroupInfo *groupInfo;

@property (weak, nonatomic) IBOutlet UILabel *muteL;
@property (weak, nonatomic) IBOutlet UILabel *sexL;
@property (weak, nonatomic) IBOutlet UILabel *phoneL;
@property (weak, nonatomic) IBOutlet UILabel *remarkL;
@property (weak, nonatomic) IBOutlet UILabel *commonGroupL;
@property (weak, nonatomic) IBOutlet UILabel *shareL;
@property (weak, nonatomic) IBOutlet UILabel *disturbL;

@property (weak, nonatomic) IBOutlet UILabel *voiceL;
@property (weak, nonatomic) IBOutlet UILabel *videoL;
@property (weak, nonatomic) IBOutlet UILabel *starL;


// 上次 loadData 显示内容的指纹，网络返回内容相同时不重复刷新
@property (nonatomic, copy) NSString *shownSignature;
@property (nonatomic, assign) BOOL onlineStateQueryInFlight;
@end

@implementation FootChatMemberInfoVC

- (void)onGroupMemberUpdated:(NSNotification *)notification {
    if ([self.conversation.target isEqualToString:notification.object]) {
        
        [[FootChatGroupService shared] getGroupMember:_groupId
                                     memberId:_userId
                                      success:^(FootChatGroupMember * _Nonnull member) {
            
        } error:^(int code, NSString * _Nonnull msg) {
            
        }];
    }
}
- (void)onGroupInfoUpdated:(NSNotification *)notification {
    NSArray<FootChatGroupInfo *> *groupInfoList = notification.userInfo[@"groupInfoList"];
    for (FootChatGroupInfo *groupInfo in groupInfoList) {
        if ([self.conversation.target isEqualToString:groupInfo.target]) {

            break;
        }
    }
}
//- (void)onGroupMemberUpdated:(NSNotification *)notification {
//    if ([self.groupId isEqualToString:notification.object]) {
//        _memberList = [[FootChatIMService sharedWFCIMService] getGroupMembers:_groupId forceUpdate:NO].mutableCopy;
//    }
//}
//- (void)onGroupInfoUpdated:(NSNotification *)notification {
//    NSArray<FootChatGroupInfo *> *groupInfoList = notification.userInfo[@"groupInfoList"];
//    for (FootChatGroupInfo *groupInfo in groupInfoList) {
//        if ([self.groupId isEqualToString:groupInfo.target]) {
//            _groupInfo = [[FootChatIMService sharedWFCIMService] getGroupInfo:_groupId refresh:NO];
//        }
//    }
//}
// 名字：备注名 > 群昵称（从群里进来时）> 昵称。自己没有备注。
- (NSString *)qxq_displayName {
    FootChatUserInfo *u = self.userInfo;
    BOOL isMe = [_userId isEqualToString:[[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"]];
    if (!isMe && u.alias.length) return u.alias;
    if (_groupId.length) {
        NSString *groupNick = [[FootChatGroupStore sharedManager] getGroupMember:_groupId memberId:_userId].alias;
        if (groupNick.length == 0) groupNick = u.groupAlias;
        if (groupNick.length) return groupNick;
    }
    return u.displayName ?: @"";
}

// 资料页显示内容的指纹：头像、名字（备注/群昵称/昵称）、账号、性别、签名、手机。内容没变就不刷新。
- (NSString *)qxq_displaySignature {
    FootChatUserInfo *u = self.userInfo;
    NSString *groupNick = _groupId.length ? [[FootChatGroupStore sharedManager] getGroupMember:_groupId memberId:_userId].alias : nil;
    return [NSString stringWithFormat:@"%@|%@|%@|%@|%@|%@|%d|%@|%@",
            u.portrait ?: @"", u.alias ?: @"", groupNick ?: u.groupAlias ?: @"", u.displayName ?: @"",
            u.finalName ?: @"", u.name ?: @"", u.gender, u.extra ?: @"", u.mobile ?: @""];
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
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithCustomView:[self itemImage:@"xaicosgoeMore" action:@selector(raeuionjyMore)]];
    
    _isChinese = [CommonHelper.main isChinese];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onUserInfoUpdated:) name:kUserInfoUpdated object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(updateOnlineState) name:kUserOnlineStateUpdated object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(qxq_onPresenceNotification:) name:kUserOnlineStateUpdated object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(qxq_onPresenceResync:) name:kQXQPresenceResyncNotification object:nil];
    
    _groupIds = NSArray.new;
    // 先用本地数据（用户表、群信息、群成员表）立即显示头像、名字、性别等，不等网络、不转圈。
    // 网络返回后只有显示内容变了才刷新（qxq_reloadIfChanged），避免同样的内容重复刷新、头像名字跳动。
    // 原来：先转圈，等 /group/query → /group/member → /user/info 三个接口依次返回，每个都刷新一次。
    self.userInfo = _groupId.length ? [[FootChatUserStore sharedManager] getUserInfo:_userId inGroup:_groupId]
                                     : [[FootChatUserStore sharedManager] getUserInfo:_userId];
    if (_groupId.length > 0) {
        self.groupInfo = [[FootChatGroupStore sharedManager] getGroupInfoFromDB:_groupId];
    }
    if (self.userInfo) {
        [self loadData];
        [self muteStatus];
    }
    WS(weakself)
    if (_groupId.length > 0) {
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onGroupMemberUpdated:) name:kGroupMemberUpdated object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onGroupInfoUpdated:) name:kGroupInfoUpdated object:nil];
        if (!self.userInfo) [SVProgressHUD show];
        // 群信息、成员记录（群昵称、禁言等）、个人资料（头像、昵称、性别）三个请求并行，谁回来就合并，内容有变化才刷新。
        [[FootChatGroupService shared] getGroupInfo:_groupId success:^(FootChatGroupInfo * _Nonnull groupInfo) {
            if (groupInfo) weakself.groupInfo = groupInfo;
            [weakself muteStatus];
        } error:^(int code, NSString * _Nonnull msg) {
        }];
        [[FootChatGroupService shared] getGroupMember:_groupId memberId:_userId success:^(FootChatGroupMember * _Nonnull member) {
            [SVProgressHUD dismiss];
            // 成员记录主要用于群昵称；已写入本地群成员表，loadData 从表里取。用户资料为空时用成员记录里的。
            if (!weakself.userInfo && member.userInfo) weakself.userInfo = member.userInfo;
            if (member.alias.length) weakself.userInfo.groupAlias = member.alias;
            [weakself qxq_reloadIfChanged];
            [weakself muteStatus];
        } error:^(int code, NSString * _Nonnull msg) {
            [SVProgressHUD dismiss];
        }];
        // 我的成员记录：我是否管理员决定能否设置对方禁言（muteStatus），取网络最新。只拉这一条，不拉整个群。
        NSString *me = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
        if (me.length && ![me isEqualToString:_userId]) {
            [[FootChatGroupService shared] getGroupMember:_groupId memberId:me success:^(FootChatGroupMember * _Nonnull member) {
                [weakself muteStatus];
            } error:^(int code, NSString * _Nonnull msg) {
            }];
        }
    } else if (!self.userInfo) {
        [SVProgressHUD show];
    }
    // 个人资料以 /user/info 为准（头像、昵称、性别、签名、备注）。保留群昵称（接口不带）。
    [[FootChatUserService shared] getUserInfo:_userId success:^(FootChatUserInfo * _Nonnull fresh) {
        [SVProgressHUD dismiss];
        if (!fresh) return;
        NSString *groupAlias = weakself.userInfo.groupAlias;
        weakself.userInfo = fresh;
        if (groupAlias.length && fresh.groupAlias.length == 0) fresh.groupAlias = groupAlias;
        [weakself qxq_reloadIfChanged];
        [weakself muteStatus];
    } error:^(int errorCode, NSString * _Nonnull message) {
        [SVProgressHUD dismiss];
    }];
    [self getFriendGroups];

    ViewRadius(_raeuionjyIconView, 38.0);
    [self qxq_showLocalAvatar];
    ViewRadius(_raeuionjyIDView, 15.0)
    ViewRadius(_raeuionjyMsgButton, 20.0);

    // 顶部在线状态原来只在 /queryOtherDevices 返回后才设置，进入页面要等一个网络请求，标题明显晚出现。
    // 内存里有这个人的在线状态（之前在聊天页、会话列表等查过）时先直接显示，接口返回后再按最新的更新。
    // 没有缓存时不先显示"离线"，避免先显示离线、再跳成在线。
    if (self.userInfo && [[FootChatIMService sharedWFCIMService] getUserOnlineState1:self.userId]) {
        [self updateOnlineState];
    }
    [self queryOtherDevices];
    if (_isChinese) {
        
    }else {
        _phoneL.text = @"Tel";
        _remarkL.text = @"Note name";
        _commonGroupL.text = @"Group chat";
        _shareL.text = @"Share contacts";
        _disturbL.text = @"Do not disturb";
        
        _voiceL.text = @"Voice call";
        _videoL.text = @"Video call";
        _starL.text = @"Starmark";
        
        [_raeuionjyMsgButton setTitle:@"Send" forState:UIControlStateNormal];
    }
    _muteL.text = LLLLLL(@"Mute");
    _sexL.text = LLLLLL(@"Gender");
    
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

- (void)loadData {
    self.shownSignature = [self qxq_displaySignature];
    self.conversation = [FootChatConversation conversationWithType:Single_Type target:_userId line:0];
    self.conversationInfo = [FootChatIMService.sharedWFCIMService getConversationInfo:_conversation];
    
    self.extraInfo = [FootChatUserProfileExtra mj_objectWithKeyValues:self.userInfo.extra];
    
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
    // 名字优先级：备注名 > 群昵称（从群里进来时）> 昵称。
    // 原来不从群里进来时先显示昵称，备注名排在后面。
    _raeuionjytzboeuNameLabel.text = [self qxq_displayName];

    // 2026-12-05 规则：只有「对方是好友」或「群主/管理员看群成员」时才显示 UID。
    // 普通群成员看别人的资料不显示。自己始终显示。
    _raeuionjyIdLabel.text = _userInfo.name;
    NSString *myUserId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    BOOL isMe = [_userId isEqualToString:myUserId];
    BOOL canSeeId = isMe;
    if (!canSeeId) {
        if (_groupId.length == 0) {
            // 不在群里来的：好友或自己的资料页，显示
            canSeeId = YES;
        } else {
            // 从群里来的：只有群主/管理员能看
            FootChatGroupMember *me = [[FootChatGroupStore sharedManager] getGroupMember:_groupId memberId:myUserId];
            canSeeId = (me.type == Member_Type_Owner || me.type == Member_Type_Manager);
        }
    }
    _raeuionjyIDView.hidden = !canSeeId;
    NSString *gender = LLLLLL(@"Other");
    if (_userInfo.gender == 0) {
        gender = LLLLLL(@"Male");
    } else if (_userInfo.gender == 1) {
        gender = LLLLLL(@"Female");
    }
    _raeuionjySexLabel.text = gender;
    _raeuionjyRemarkLabel.text = _userInfo.alias;
    
    _raeuionjyDisturbSW.on = _conversationInfo.isSilent;
    
    
    _raeuionjySignLabel.text = _extraInfo.sign.length ? _extraInfo.sign : (_isChinese?@"对方什么都没有写":@"Nothing written");
    _raeuionjyPhoneLabel.text = (_extraInfo.disableShowPhone == 1 ? _userInfo.mobile : (_isChinese?@"联系人不展示电话":@"Contacts do not display phone numbers"));
    
    _raeuionjyStarButton.selected = [FootChatIMService.sharedWFCIMService isFavUser:self.userId];
}

- (void)raeuionjyMore {
    UIAlertController *actionSheet = [UIAlertController alertControllerWithTitle:nil message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    UIAlertAction *actionCancel = [UIAlertAction actionWithTitle:LLLLLL(@"Cancel") style:UIAlertActionStyleCancel handler:^(UIAlertAction * _Nonnull action) {
    }];
    WS(weakself)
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
    UIAlertAction *deleteFriendAction = [UIAlertAction actionWithTitle:(_isChinese?@"删除联系人":@"Delete contacts") style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull action) {
        MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:weakself.view animated:YES];
        hud.label.text = LLLLLL(@"Loading");
        [hud showAnimated:YES];
        
        [[AppService sharedAppService] friendDelete:weakself.userId
                                            success:^{
            dispatch_async(dispatch_get_main_queue(), ^{
                [hud hideAnimated:YES];

                MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:weakself.view animated:YES];
                hud.mode = MBProgressHUDModeText;
                hud.label.text = LLLLLL(@"SuccessfulOperation");
                hud.offset = CGPointMake(0.f, MBProgressMaxOffset);
                [hud hideAnimated:YES afterDelay:1.f];
                // 接口成功后立即清理本地好友、单聊会话和消息。原来只等服务端推送"删除好友"回来才清理，
                // 推送没到时本地仍是好友，看起来删除无效。推送随后到达时重复清理没有影响。
                [[FootChatMessageStore sharedManager] deleteFriendAndRelatedData:weakself.userId];
                [[NSNotificationCenter defaultCenter] postNotificationName:kFriendListUpdated object:nil];
                [weakself.navigationController popViewControllerAnimated:YES];
            });
        } error:^(int errCode, NSString * _Nonnull message) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [hud hideAnimated:YES];

                MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:weakself.view animated:YES];
                hud.mode = MBProgressHUDModeText;
                hud.label.text = LLLLLL(@"LoadFailure");
                hud.offset = CGPointMake(0.f, MBProgressMaxOffset);
                [hud hideAnimated:YES afterDelay:1.f];
            });
        }];
        
//        [[FootChatIMService sharedWFCIMService] deleteFriend:weakself.userId success:^{
//            dispatch_async(dispatch_get_main_queue(), ^{
//                [hud hideAnimated:YES];
//
//                MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:weakself.view animated:YES];
//                hud.mode = MBProgressHUDModeText;
//                hud.label.text = LLLLLL(@"SuccessfulOperation");
//                hud.offset = CGPointMake(0.f, MBProgressMaxOffset);
//                [hud hideAnimated:YES afterDelay:1.f];
//                
//                [weakself.navigationController popViewControllerAnimated:YES];
//            });
//        } error:^(int error_code) {
//            dispatch_async(dispatch_get_main_queue(), ^{
//                [hud hideAnimated:YES];
//
//                MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:weakself.view animated:YES];
//                hud.mode = MBProgressHUDModeText;
//                hud.label.text = LLLLLL(@"LoadFailure");
//                hud.offset = CGPointMake(0.f, MBProgressMaxOffset);
//                [hud hideAnimated:YES afterDelay:1.f];
//            });
//        }];
    }];
    [actionSheet addAction:blackListAction];
    [actionSheet addAction:deleteFriendAction];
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
    if (_raeuionjyIDView.hidden) return; // 2026-12-05 无权限时不复制
    UIPasteboard *pasteboard = [UIPasteboard generalPasteboard];
    pasteboard.string = _raeuionjyIdLabel.text;
    
    [SVProgressHUD showSuccessWithStatus:LLLLLL(@"CopySuccessfully")];
    [SVProgressHUD dismissWithDelay:1.0];
}


// 备注名
- (IBAction)raeuionjyRemark:(UIButton *)sender {
    FootChatTextModifyVC *vc = FootChatTextModifyVC.new;
    vc.modifyType = Modify_FriendAlias;
    vc.userId = self.userId;
    vc.defaultValue = _raeuionjyRemarkLabel.text;
    WS(weakself)
    [vc setOnModified:^(NSString * _Nonnull value) {
        weakself.raeuionjyRemarkLabel.text = value;
//        if (value.length > 0) {
//            weakself.raeuionjytzboeuNameLabel.text = value;
//        }
    }];
    [self.navigationController pushViewController:vc animated:YES];
}


// 共同群聊
- (IBAction)raeuionjyGroupchat:(UIButton *)sender {
//    if (_groupIds.count <= 0) {
//        return;
//    }
    FootChatCommonGroupVC *groupsVC = FootChatCommonGroupVC.new;
    groupsVC.groupIds = _groupIds;
    groupsVC.userId = self.userId;
    [self.navigationController pushViewController:groupsVC animated:YES];
}
// 分享联系人
- (IBAction)raeuionjyShare:(UIButton *)sender {
//    FootChatContactVC *vc = FootChatContactVC.new;
//    vc.conversationType = Single_Type;
//    vc.type = 1;
//    vc.target = _userId;
//    vc.filterId = _userId;
//    [self.navigationController pushViewController:vc animated:YES];

    FootChatShareCardVC *vc = FootChatShareCardVC.new;
    vc.targetId = _userId;
    [self.navigationController pushViewController:vc animated:YES];
}

// 消息免打扰
- (IBAction)raeuionjyDisturb:(UISwitch *)sender {
    if (_conversation == nil) {
        return;
    }
    [[AppService sharedAppService] updateConversationSetting:_conversation top:nil disableSound:@(sender.isOn) success:nil error:^(int errCode, NSString *message) {
        sender.on = !sender.on;
        [self.view makeToast:message duration:1.5 position:CSToastPositionCenter];
    }];
}


// 语音通话
- (IBAction)raeuionjyVoice:(UIButton *)sender {
    [SVProgressHUD setDefaultMaskType:SVProgressHUDMaskTypeNone];
    [SVProgressHUD showInfoWithStatus:@"该功能即将上线！敬请期待！"];
}

// 视频通话
- (IBAction)raeuionjyVideo:(UIButton *)sender {
    [SVProgressHUD setDefaultMaskType:SVProgressHUDMaskTypeNone];
    [SVProgressHUD showInfoWithStatus:@"该功能即将上线！敬请期待！"];
}

// 设为星标
- (IBAction)raeuionjyStar:(UIButton *)sender {
    MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:self.view animated:YES];
    hud.label.text = LLLLLL(@"Loading");
    [hud showAnimated:YES];
    [[FootChatIMService sharedWFCIMService] setFavUser:_userId fav:!_raeuionjyStarButton.selected success:^{
        dispatch_async(dispatch_get_main_queue(), ^{
            [hud hideAnimated:YES];
            sender.selected = !sender.selected;

            MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:self.view animated:YES];
            hud.mode = MBProgressHUDModeText;
            hud.label.text = LLLLLL(@"SuccessfulOperation");
            hud.offset = CGPointMake(0.f, MBProgressMaxOffset);
            [hud hideAnimated:YES afterDelay:1.f];
        });
    } error:^(int errorCode) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [hud hideAnimated:YES];

            MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:self.view animated:YES];
            hud.mode = MBProgressHUDModeText;
            hud.label.text = LLLLLL(@"LoadFailure");
            hud.offset = CGPointMake(0.f, MBProgressMaxOffset);
            [hud hideAnimated:YES afterDelay:1.f];
        });
    }];
}

// 发消息
- (IBAction)raeuionjyMsg:(UIButton *)sender {
    FootChatMessageVC *mvc = FootChatMessageVC.new;
    mvc.hidesBottomBarWhenPushed = YES;
    mvc.conversation = _conversation;
    [self.navigationController pushViewController:mvc animated:YES];
}




#pragma mark - 禁言相关

// 禁言   isSet    设置或取消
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
    NSString *myuserId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    if ([self isGroupOwner:myuserId]) { // 判断当前登录账号是否是群主
        isShowMute = YES;
    }else { // 如果不是群主  进一步判断是否是管理员
        if ([self isGroupManager:myuserId]) { // 是管理员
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
        FootChatGroupMember *member = [[FootChatGroupStore sharedManager] getGroupMember:self.groupId memberId:self.userId];
        if (self.groupInfo.mute) {
            _muteSW.on = ![self canSpeakWhenGroupMuted:member];
        } else {
            _muteSW.on = [member.mute isEqualToString:@"1"];
        }
    }else {
        _muteSW.on = NO;
    }
}

- (void)isShowMute:(BOOL)isShow {
    if (isShow) {
        _muteView.hidden = NO;
        _sexTop.constant = 66.0 + 20.0;
    }else {
        _muteView.hidden = YES;
        _sexTop.constant = 20.0;
    }
}

- (BOOL)isGroupOwner:(NSString *)userId {
    return [self.groupInfo.owner isEqualToString:userId];
}
- (BOOL)isGroupManager:(NSString *)userId {
    return [[FootChatGroupStore sharedManager] getGroupMember:self.groupId memberId:userId].type == Member_Type_Manager;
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


- (void)getFriendGroups {
    [[AppService sharedAppService] groupListQueryUser:@{@"id": self.userId}
                                              success:^(NSArray<FootChatGroupInfo *> * _Nonnull friendgroups) {
        
        [[AppService sharedAppService] groupListQuery:^(NSArray<FootChatGroupInfo *> * _Nonnull mygroups) {
            [self getCommGroups:friendgroups myGroups:mygroups];
        } error:^(int errCode, NSString * _Nonnull message) {
        }];

    } error:^(int errCode, NSString * _Nonnull message) {
    }];
}

- (void)getCommGroups:(NSArray *)friendgroups myGroups:(NSArray *)mygroups {
    NSMutableArray *comms = [NSMutableArray new];
    for (FootChatGroupInfo *group1 in friendgroups) {
        for (FootChatGroupInfo *group2 in mygroups) {
            if ([group1.target isEqualToString:group2.target]) {
                [comms addObject:group1];
                break;
            }
        }
    }
    
    self.raeuionjyNumLabel.text = [NSString stringWithFormat:@"%ld%@",comms.count, (self->_isChinese?@"个":@"")];
}


@end
