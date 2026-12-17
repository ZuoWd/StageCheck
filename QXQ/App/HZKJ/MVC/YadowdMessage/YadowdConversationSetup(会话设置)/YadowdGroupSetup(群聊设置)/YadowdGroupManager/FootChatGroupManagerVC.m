//
//  FootChatGroupManagerVC.m
//  WUHOIBDK
//
//  Created by Ruby on 12/5/23.
//  Copyright © 2023 WildFireChat. All rights reserved.
//

#import "FootChatGroupManagerVC.h"

#import "FootChatContactsVC.h"
#import "FootChatAdministratorVC.h"

#import "FootChatMessageBurnTimePopView.h"
#import "FootChatGroupMemberManageVC.h"
#import "FootChatGroupAddMemberView.h"
#import "FootChatGroupQueryView.h"
#import "FootChatGroupHistoryView.h"
#import "UIImageView+FootChatAvatar.h"
#import "FootChatGroupService.h"

// 禁言名单（群管理 → 成员权限下面）。写在本文件里，不新增文件，不用改 Xcode 工程。
@interface FootChatGroupMuteListVC : UITableViewController
@property (nonatomic, strong) FootChatGroupInfo *groupInfo;
@end

@interface FootChatGroupManagerVC ()
{
    NSInteger _burnSelectIndex;
    BOOL _isChinese;
}
@property (weak, nonatomic) IBOutlet UISwitch *addFriendsSW;
@property (weak, nonatomic) IBOutlet UISwitch *muteSW;
@property (weak, nonatomic) IBOutlet UISwitch *yzdoajBurnSW;

@property (weak, nonatomic) IBOutlet UIView *burnwsedcTimeLabel;
@property (weak, nonatomic) IBOutlet NSLayoutConstraint *burnwsedcTimeLabelHeight; // 52.0
@property (weak, nonatomic) IBOutlet UILabel *yzdoajBurnTimeLabel;
@property (weak, nonatomic) IBOutlet NSLayoutConstraint *yuehouLabelHeight; // 52.0

@property (weak, nonatomic) IBOutlet UIView *reviewView;
@property (weak, nonatomic) IBOutlet NSLayoutConstraint *addFriendsTop;
@property (weak, nonatomic) IBOutlet UIView *transferOfView;


@property (nonatomic, strong) NSMutableArray *yzdoajBurnTimes;

@property (nonatomic, strong) GroupExtraInfo *groupExtra;



@property (weak, nonatomic) IBOutlet UILabel *managerL;
@property (weak, nonatomic) IBOutlet UILabel *memberL;
// "成员权限"那一行，以及它下面"群基本设置"标题的顶部约束；"禁言名单"插在两者之间
@property (weak, nonatomic) IBOutlet UIView *memberPermissionRow;
@property (weak, nonatomic) IBOutlet NSLayoutConstraint *basicSettingTop;
@property (weak, nonatomic) IBOutlet UILabel *needReviewL;
@property (weak, nonatomic) IBOutlet UILabel *addGroupTypeL;
@property (weak, nonatomic) IBOutlet UILabel *queryL;
@property (weak, nonatomic) IBOutlet UILabel *historyL;
@property (weak, nonatomic) IBOutlet UILabel *queryTitL;
@property (weak, nonatomic) IBOutlet UILabel *historyTitL;


@property (weak, nonatomic) IBOutlet UILabel *addFirdentL;
@property (weak, nonatomic) IBOutlet UILabel *allMuteL;
@property (weak, nonatomic) IBOutlet UILabel *burnL;
@property (weak, nonatomic) IBOutlet UILabel *burnDescL;
@property (weak, nonatomic) IBOutlet UILabel *burnTimeL;

@property (weak, nonatomic) IBOutlet UILabel *disbandL;
@end

@implementation FootChatGroupManagerVC

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.title = LLLLLL(@"GroupManage");
    _isChinese = [CommonHelper.main isChinese];
    
    // 当前账号非群主
    if (![_groupInfo.owner isEqualToString:FootChatNetworkService.sharedInstance.userId]) {
        _reviewView.hidden = YES;
        _addFriendsTop.constant = 0.0;
        _transferOfView.hidden = YES;
    }
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onReceiveMessages:) name:kReceiveMessages object:nil];
    
    [self addMuteListRow];
    [self initUiData];
    
    if (_isChinese) {
    }else {
        _managerL.text = @"Administrator";
        _needReviewL.text = @"Join group permission";
        _addFirdentL.text = @"Prohibit members from adding each other";
        _allMuteL.text = @"All mute";
        _burnL.text = @"Burning after reading";
        _burnDescL.text = @"After opening, read messages will be destroyed within the specified time";
        _burnTimeL.text = @"Message destruction time";
        _disbandL.text = @"Transfer group chat";
        _memberL.text = @"Member permissions";
        _queryTitL.text = LLLLLL(@"GroupCanbeSearchTitle");
        _historyTitL.text = LLLLLL(@"GroupVisiable");

    }
}
- (void)initUiData {
    _muteSW.on = self.groupInfo.mute;
    
    _groupExtra = [GroupExtraInfo mj_objectWithKeyValues:self.groupInfo.extra];
    if (self.groupInfo.joinType == 0) {
        _addGroupTypeL.text = LLLLLL(@"Free2Join") ;
    } else if (self.groupInfo.joinType == 1) {
        _addGroupTypeL.text = LLLLLL(@"MemberInviteOnly") ;
    } else if (self.groupInfo.joinType == 2) {
        _addGroupTypeL.text = LLLLLL(@"ManagerInviteOnly") ;
    }
    if (self.groupInfo.searchable == 0) {
        self.queryL.text = LLLLLL(@"GroupCanbeSearch");
    } else if (self.groupInfo.searchable == 1) {
        self.queryL.text = LLLLLL(@"GroupCannotSearch");
    }
    if (self.groupInfo.historyMessage == 0) {
        self.historyL.text = LLLLLL(@"GroupHistoryMessageNotAviable");
    } else if (self.groupInfo.historyMessage == 1) {
        self.historyL.text = LLLLLL(@"GroupHistoryMessageAviable");
    }

    _addFriendsSW.on = (_groupExtra.disableAddFriend == 1);
    _yzdoajBurnSW.on = (_groupExtra.autoDelete != 0);
    _yzdoajBurnTimeLabel.text = UNString(@"%@", [self tranfrom:_groupExtra.waitTime]);
    self.yuehouLabelHeight.constant = 0;
    [self burnStatus];
    
    BOOL isHaved = NO;
    NSInteger i = 0;
    for (; i < BURN_TIMES.count; i ++) {
        if ([BURN_TIMES[i] integerValue] == _groupExtra.waitTime) {
            isHaved = YES;
            break;
        }
    }
    if (isHaved) {
        _burnSelectIndex = i;
    }else {
        _burnSelectIndex = 0;
    }
}

- (void)onReceiveMessages:(NSNotification *)notification {
    // 只在本群收到消息时刷新群信息。原来任何会话来消息都会请求一次 /group/query。
    BOOL fromThisGroup = NO;
    for (FootChatMessage *msg in notification.object) {
        if (![msg isKindOfClass:FootChatMessage.class]) continue;
        if (msg.conversation.type == Group_Type && [msg.conversation.target isEqualToString:_groupInfo.target]) {
            fromThisGroup = YES;
            break;
        }
    }
    if (!fromThisGroup) return;
    [[FootChatGroupService shared] getGroupInfo:_groupInfo.target
                                             success:^(FootChatGroupInfo * _Nonnull groupInfo) {
        self.groupInfo = groupInfo;
    }
                                               error:^(int code, NSString * _Nonnull msg) {
        
    }];
}

// 管理员
- (IBAction)administrator:(UIButton *)sender {
    FootChatAdministratorVC *mtvc = [[FootChatAdministratorVC alloc] init];
    mtvc.groupInfo = self.groupInfo;
    [self.navigationController pushViewController:mtvc animated:YES];
}

// "成员权限"下面加一行"禁言名单"（与 xib 里的行样式一致：52pt、左侧标题、右侧箭头）
- (void)addMuteListRow {
    UIView *above = self.memberPermissionRow;
    UIView *container = above.superview;
    if (!above || !container) return;
    UIView *row = [[UIView alloc] init];
    row.translatesAutoresizingMaskIntoConstraints = NO;
    row.backgroundColor = above.backgroundColor;
    [container addSubview:row];

    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    button.contentHorizontalAlignment = UIControlContentHorizontalAlignmentRight;
    [button setImage:[UIImage imageNamed:@"eogcsaioxArrow"] forState:UIControlStateNormal];
    button.imageEdgeInsets = UIEdgeInsetsMake(0, 0, 0, 16);
    button.accessibilityLabel = _isChinese ? @"禁言名单" : @"Muted members";
    [button addTarget:self action:@selector(muteList:) forControlEvents:UIControlEventTouchUpInside];
    [row addSubview:button];

    UILabel *label = [[UILabel alloc] init];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.text = _isChinese ? @"禁言名单" : @"Muted members";
    label.font = self.memberL.font ?: [UIFont fontWithName:@"PingFangSC-Medium" size:15];
    label.textColor = self.memberL.textColor;
    label.isAccessibilityElement = NO;
    [row addSubview:label];

    [NSLayoutConstraint activateConstraints:@[
        [row.topAnchor constraintEqualToAnchor:above.bottomAnchor],
        [row.leadingAnchor constraintEqualToAnchor:above.leadingAnchor],
        [row.trailingAnchor constraintEqualToAnchor:above.trailingAnchor],
        [row.heightAnchor constraintEqualToConstant:52],
        [button.topAnchor constraintEqualToAnchor:row.topAnchor],
        [button.bottomAnchor constraintEqualToAnchor:row.bottomAnchor],
        [button.leadingAnchor constraintEqualToAnchor:row.leadingAnchor],
        [button.trailingAnchor constraintEqualToAnchor:row.trailingAnchor],
        [label.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:20],
        [label.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
    ]];
    // 下面"群基本设置"原来贴着"成员权限"（basicSettingTop：群基本设置.top = 成员权限.bottom）。
    // 只把间距改成新行的高度，让出一行，不停用这条约束。
    // 之前的写法先停用约束再取 firstItem：outlet 是 weak，停用后约束被释放、firstItem 为空，
    // 新约束没加上，"群基本设置"及下面所有选项失去纵向位置，被挤到上方遮住，看起来像被删了。
    self.basicSettingTop.constant = 52;
}

// 禁言名单
- (IBAction)muteList:(UIButton *)sender {
    FootChatGroupMuteListVC *vc = [FootChatGroupMuteListVC new];
    vc.groupInfo = self.groupInfo;
    [self.navigationController pushViewController:vc animated:YES];
}

//成员
- (IBAction)memberSet:(UIButton*)sender {
    FootChatGroupMemberManageVC *vc = [FootChatGroupMemberManageVC new];
    vc.groupInfo = self.groupInfo;
    [self.navigationController pushViewController:vc animated:YES];
}

// 转让群聊
- (IBAction)transferOf:(UIButton *)sender {
    FootChatContactsVC *pvc = [[FootChatContactsVC alloc] init];
    pvc.selectContact = YES;
    pvc.multiSelect = NO;
    WS(weakself)
    pvc.selectResult = ^(NSArray<NSString *> *contacts) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (contacts.count) {
                [weakself transferGroup:contacts.firstObject];
            }
        });
    };
    NSMutableArray *candidateUsers = [[NSMutableArray alloc] init];
    NSArray *memberList = [[FootChatGroupStore sharedManager] getGroupMembers:self.groupInfo.target];
    for (FootChatGroupMember *member in memberList) {
        if (![member.memberId isEqualToString:self.groupInfo.owner]) {
            [candidateUsers addObject:member.memberId];
        }
    }
    pvc.candidateUsers = candidateUsers;
    UINavigationController *navi = [[UINavigationController alloc] initWithRootViewController:pvc];
    [self.navigationController presentViewController:navi animated:YES completion:nil];
}

- (void)transferGroup:(NSString *)newOwner {
    FootChatUserInfo *userinfo = [[FootChatUserStore sharedManager] getUserInfo:newOwner];
    NSString *name = (userinfo.groupAlias.length > 0 ? userinfo.groupAlias : (userinfo.alias.length > 0 ? userinfo.alias : userinfo.displayName));
    if (userinfo.finalName.length > 0) {
        name = userinfo.finalName;
    }
    
    NSString *message = @"";
    if (_isChinese) {
        message = UNString(@"\n转让群聊后将自动成为普通成员，失去所有群主权利，%@成为新群主", name);
    }else {
        message = UNString(@"\nAfter transferring the group chat, it will automatically become an ordinary member, lose all the rights of the group master, and %@ will become the new group master", name);
    }
    UIAlertController* actionSheet = [UIAlertController alertControllerWithTitle:LLLLLL(@"Tips") message:message preferredStyle:UIAlertControllerStyleAlert];
    UIAlertAction *cancelAct = [UIAlertAction actionWithTitle:LLLLLL(@"Cancel") style:UIAlertActionStyleCancel handler:^(UIAlertAction * _Nonnull action) {
    }];
    UIAlertAction *okAct = [UIAlertAction actionWithTitle:LLLLLL(@"AlertButton") style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        
        [[AppService sharedAppService] groupTransfer:@{@"gid":self.groupInfo.target, @"ownerId": newOwner}
                                             success:^{
            [self.view makeToast:LLLLLL(@"SuccessfulOperation") duration:1.0 position:CSToastPositionCenter];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [self.navigationController popViewControllerAnimated:YES];
            });
        } error:^(int errCode, NSString * _Nonnull message) {
            
        }];
//        [FootChatIMService.sharedWFCIMService transferGroup:self.groupInfo.target to:newOwner notifyLines:@[@(0)] notifyContent:nil success:^{
//            [self.view makeToast:LLLLLL(@"SuccessfulOperation") duration:1.0 position:CSToastPositionCenter];
//            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
//                [self.navigationController popViewControllerAnimated:YES];
//            });
//        } error:^(int error_code) {
//            
//        }];
    }];
    [actionSheet addAction:cancelAct];
    [actionSheet addAction:okAct];
    [self presentViewController:actionSheet animated:YES completion:nil];
}

- (IBAction)addGroupAct:(UIButton *)sender {
    FootChatGroupAddMemberView *alert = [[FootChatGroupAddMemberView alloc] init];
    [alert show];
    [alert setDefaultData:self.groupInfo.joinType];
    
    __weak typeof(self)ws = self;
    [alert setTypeB:^(int type) {
        [[AppService sharedAppService] groupExtraUpdate:@{@"gid":ws.groupInfo.target,@"joinType":@(type)}
                                                success:^{
            ws.groupInfo.joinType = type;
            if (ws.groupInfo.joinType == 0) {
                ws.addGroupTypeL.text = LLLLLL(@"Free2Join") ;
            } else if (self.groupInfo.joinType == 1) {
                ws.addGroupTypeL.text = LLLLLL(@"MemberInviteOnly") ;
            } else if (self.groupInfo.joinType == 2) {
                ws.addGroupTypeL.text = LLLLLL(@"ManagerInviteOnly") ;
            }
        } error:^(int errCode, NSString * _Nonnull message) {
            
        }];
//        [[FootChatIMService sharedWFCIMService] modifyGroupInfo:ws.groupInfo.target type:Modify_Group_JoinType newValue:[NSString stringWithFormat:@"%d",type] notifyLines:@[@(0)] notifyContent:nil success:^{
//            ws.groupInfo.joinType = type;
//            if (ws.groupInfo.joinType == 0) {
//                ws.addGroupTypeL.text = LLLLLL(@"Free2Join") ;
//            } else if (self.groupInfo.joinType == 1) {
//                ws.addGroupTypeL.text = LLLLLL(@"MemberInviteOnly") ;
//            } else if (self.groupInfo.joinType == 2) {
//                ws.addGroupTypeL.text = LLLLLL(@"ManagerInviteOnly") ;
//            }
//        } error:^(int error_code) {
//            [ws.view makeToast:@"设置失败"];
//        }];
        
    }];
}

- (IBAction)queryAct:(UIButton *)sender {
    FootChatGroupQueryView *alert = [[FootChatGroupQueryView alloc] init];
    [alert show];
    [alert setDefaultData:self.groupInfo.searchable];

    __weak typeof(self)ws = self;
    [alert setTypeB:^(int type) {
        
        [[AppService sharedAppService] groupExtraUpdate:@{@"gid":ws.groupInfo.target,@"searchable":@(type)}
                                                success:^{
            ws.groupInfo.searchable = type;
            
            if (ws.groupInfo.searchable == 0) {
                ws.queryL.text = LLLLLL(@"GroupCanbeSearch");
            } else if (ws.groupInfo.searchable == 1) {
                ws.queryL.text = LLLLLL(@"GroupCannotSearch");
            }

        } error:^(int errCode, NSString * _Nonnull message) {
            
        }];

        
//        [[FootChatIMService sharedWFCIMService] modifyGroupInfo:ws.groupInfo.target type:Modify_Group_Searchable newValue:[NSString stringWithFormat:@"%d",type] notifyLines:@[@(0)] notifyContent:nil success:^{
//            ws.groupInfo.searchable = 1;
//            
//            if (ws.groupInfo.searchable == 0) {
//                ws.queryL.text = LLLLLL(@"GroupCanbeSearch");
//            } else if (ws.groupInfo.searchable == 1) {
//                ws.queryL.text = LLLLLL(@"GroupCannotSearch");
//            }
//
//        } error:^(int error_code) {
//            [ws.view makeToast:@"设置失败"];
//        }];
    }];

}

- (IBAction)historyAct:(UIButton *)sender {
    FootChatGroupHistoryView *alert = [[FootChatGroupHistoryView alloc] init];
    [alert show];
    [alert setDefaultData:self.groupInfo.historyMessage];

    __weak typeof(self)ws = self;
    [alert setTypeB:^(int type) {
        
        [[AppService sharedAppService] groupExtraUpdate:@{@"gid":ws.groupInfo.target,@"historyMessage":@(type)}
                                                success:^{
            ws.groupInfo.historyMessage = type;
            if (ws.groupInfo.historyMessage == 0) {
                ws.historyL.text = LLLLLL(@"GroupHistoryMessageNotAviable");
            } else if (ws.groupInfo.historyMessage == 1) {
                ws.historyL.text = LLLLLL(@"GroupHistoryMessageAviable");
            }

        } error:^(int errCode, NSString * _Nonnull message) {
            
        }];
        
//        [[FootChatIMService sharedWFCIMService] modifyGroupInfo:ws.groupInfo.target type:Modify_Group_History_Message newValue:[NSString stringWithFormat:@"%d",type] notifyLines:@[@(0)] notifyContent:nil success:^{
//            ws.groupInfo.historyMessage = 1;
//            if (ws.groupInfo.historyMessage == 0) {
//                ws.historyL.text = LLLLLL(@"GroupHistoryMessageNotAviable");
//            } else if (ws.groupInfo.historyMessage == 1) {
//                ws.historyL.text = LLLLLL(@"GroupHistoryMessageAviable");
//            }
//
//        } error:^(int error_code) {
//            [ws.view makeToast:@"设置失败"];
//        }];
    }];

}

- (IBAction)acctionSW:(UISwitch *)sender {
//    if ([sender isEqual:_reviewSW]) {
//        [self requestStateSW:sender params:@{@"needReview":@(sender.on ? 1 : 0)}];
//    }else
    if ([sender isEqual:_addFriendsSW]) {
        [self requestStateSW:sender params:@{@"disableAddFriend":@(sender.on ? 1 : 0)}];
    }else if ([sender isEqual:_muteSW]) {
        WS(weakself)  // 群禁言状态，0 关闭群禁言；1 开启群禁言
        
        [[AppService sharedAppService] groupExtraUpdate:@{@"gid":self.groupInfo.target,@"mute":(_muteSW.on ? @"1" : @"0")}
                                                success:^{
            weakself.groupInfo.mute = weakself.muteSW.on;
            [weakself burnStatus];
        } error:^(int errCode, NSString * _Nonnull message) {
            
        }];

        
//        [[FootChatIMService sharedWFCIMService] modifyGroupInfo:self.groupInfo.target type:Modify_Group_Mute newValue:(_muteSW.on ? @"1" : @"0") notifyLines:@[@(0)] notifyContent:nil success:^{
//            weakself.groupInfo.mute = weakself.muteSW.on;
//            [weakself burnStatus];
//        } error:^(int error_code) {
//        }];
    }else if ([sender isEqual:_yzdoajBurnSW]) {
        NSDictionary *params = @{@"autoDelete":@(sender.on ? 1 : 0)};
        if (sender.on == NO) {
            params = @{@"autoDelete":@(sender.on ? 1 : 0), @"waitTime":@(0)};
        }
        [self requestStateSW:sender params:params];
        [self burnStatus];
    }
}

- (void)requestStateSW:(UISwitch *)sw params:(NSDictionary *)dic {
    NSMutableDictionary *params = [NSMutableDictionary dictionaryWithDictionary:dic];
    [params setObject:_groupInfo.target forKey:@"gid"];
    
    [AppService.sharedAppService groupExtraUpdate:params success:^ {
//        long long currentTime = [NSDate.date timeIntervalSince1970] * 1000;
//        NSLog(@"currentTime======%lld",currentTime);
    } error:^(int errCode, NSString * _Nonnull message) {

    }];
}

- (void)burnStatus {
    if (_yzdoajBurnSW.on) {
        _burnwsedcTimeLabel.hidden = NO;
        _burnwsedcTimeLabelHeight.constant = 52.0;
    }else {
        _burnwsedcTimeLabel.hidden = YES;
        _burnwsedcTimeLabelHeight.constant = 0.0;
    }
}



// 消息销毁时间
- (IBAction)destructioTime:(UIButton *)sender {
    FootChatMessageBurnTimePopView *popView = [[FootChatMessageBurnTimePopView alloc] init];
    WS(weakself)
    [popView setTimeBlock:^(NSInteger row) {
        self->_burnSelectIndex = row;
        weakself.yzdoajBurnTimeLabel.text = weakself.yzdoajBurnTimes[row];
        [weakself requestStateSW:nil params:@{@"waitTime":BURN_TIMES[row]}];
    }];
    [popView showIndex:_burnSelectIndex datas:self.yzdoajBurnTimes];
}

- (NSMutableArray *)yzdoajBurnTimes {
    if (!_yzdoajBurnTimes) {
        _yzdoajBurnTimes = NSMutableArray.new;
        for (NSNumber *number in BURN_TIMES) {
            [_yzdoajBurnTimes addObject:[self tranfrom:number.integerValue]];
        }
    }return _yzdoajBurnTimes;
}

- (NSString *)tranfrom:(NSInteger)sec {
    NSString *value = @"";
    if (sec < 60) {
        value = [NSString stringWithFormat:@"%ld%@",sec, (_isChinese?@"秒":@"s")];
    }else if (sec < 60*60) {
        value = [NSString stringWithFormat:@"%ld%@",sec/60, (_isChinese?@"分钟":@" min")];
    }else if (sec < 24*3600) {
        value = [NSString stringWithFormat:@"%ld%@",sec/3600, (_isChinese?@"小时":@" hour")];
    }else if (sec <= 30*24*3600) {
        value = [NSString stringWithFormat:@"%ld%@",sec/24/3600, (_isChinese?@"天":@" day")];
    }
    return value;
}


- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

@end

#pragma mark - 禁言名单

@interface QXQMuteMemberCell : UITableViewCell
@property (nonatomic, strong) UIImageView *avatarView;
@property (nonatomic, strong) UILabel *nameLabel;
@end

@implementation QXQMuteMemberCell
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if ((self = [super initWithStyle:style reuseIdentifier:reuseIdentifier])) {
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        _avatarView = [UIImageView new];
        _avatarView.translatesAutoresizingMaskIntoConstraints = NO;
        _avatarView.layer.cornerRadius = 20;
        _avatarView.clipsToBounds = YES;
        _avatarView.contentMode = UIViewContentModeScaleAspectFill;
        _nameLabel = [UILabel new];
        _nameLabel.translatesAutoresizingMaskIntoConstraints = NO;
        _nameLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
        _nameLabel.adjustsFontForContentSizeCategory = YES;
        _nameLabel.textColor = UIColor.labelColor;
        [self.contentView addSubview:_avatarView];
        [self.contentView addSubview:_nameLabel];
        [NSLayoutConstraint activateConstraints:@[
            [_avatarView.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16],
            [_avatarView.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor],
            [_avatarView.widthAnchor constraintEqualToConstant:40],
            [_avatarView.heightAnchor constraintEqualToConstant:40],
            [_nameLabel.leadingAnchor constraintEqualToAnchor:_avatarView.trailingAnchor constant:12],
            [_nameLabel.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor],
            [_nameLabel.trailingAnchor constraintLessThanOrEqualToAnchor:self.contentView.trailingAnchor constant:-8],
        ]];
    }
    return self;
}
@end

@interface FootChatGroupMuteListVC ()
@property (nonatomic, strong) NSArray<FootChatGroupMember *> *mutedMembers;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, assign) BOOL isChinese;
@end

@implementation FootChatGroupMuteListVC

- (instancetype)init {
    return [super initWithStyle:UITableViewStylePlain];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.isChinese = [CommonHelper.main isChinese];
    self.navigationItem.title = self.isChinese ? @"禁言名单" : @"Muted members";
    self.tableView.rowHeight = 64;
    self.tableView.tableFooterView = [UIView new];
    [self.tableView registerClass:QXQMuteMemberCell.class forCellReuseIdentifier:@"mute"];

    self.emptyLabel = [UILabel new];
    self.emptyLabel.text = self.isChinese ? @"没有被禁言的成员" : @"No muted members";
    self.emptyLabel.textColor = UIColor.secondaryLabelColor;
    self.emptyLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    self.emptyLabel.adjustsFontForContentSizeCategory = YES;
    self.emptyLabel.textAlignment = NSTextAlignmentCenter;

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onMembersChanged:) name:kGroupMemberUpdated object:nil];

    // 先显示本地群成员表里的禁言成员，再按 30 秒缓存规则向服务器取一次
    [self reloadFromMembers:[[FootChatGroupStore sharedManager] getGroupMembers:self.groupInfo.target]];
    __weak typeof(self) ws = self;
    [[FootChatGroupService shared] getCachedGroupMembers:self.groupInfo.target success:^(NSArray<FootChatGroupMember *> * _Nonnull members) {
        [ws reloadFromMembers:members];
    } error:^(int code, NSString * _Nonnull msg) {
    }];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)onMembersChanged:(NSNotification *)note {
    if (![note.object isKindOfClass:NSString.class] || ![note.object isEqualToString:self.groupInfo.target]) return;
    [self reloadFromMembers:[[FootChatGroupStore sharedManager] getGroupMembers:self.groupInfo.target]];
}

// 被单独禁言的成员：type == 被禁言，或 mute == "1"（与资料页禁言开关的判断一致）
+ (BOOL)isMemberMuted:(FootChatGroupMember *)m {
    return m.type == Member_Type_Muted || [m.mute isEqualToString:@"1"];
}

- (void)reloadFromMembers:(NSArray<FootChatGroupMember *> *)members {
    NSMutableArray *list = [NSMutableArray array];
    for (FootChatGroupMember *m in members) {
        if (m.memberId.length && [FootChatGroupMuteListVC isMemberMuted:m]) [list addObject:m];
    }
    self.mutedMembers = list;
    self.tableView.backgroundView = list.count ? nil : self.emptyLabel;
    [self.tableView reloadData];
}

- (NSString *)myUserId {
    return [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"] ?: @"";
}

- (BOOL)isOwner:(NSString *)uid {
    return uid.length && [self.groupInfo.owner isEqualToString:uid];
}

- (BOOL)isManager:(NSString *)uid {
    return [[FootChatGroupStore sharedManager] getGroupMember:self.groupInfo.target memberId:uid].type == Member_Type_Manager;
}

// 与资料页禁言规则一致：群主可以解除任何人；管理员只能解除普通成员（不能解除群主、其他管理员）
- (BOOL)canUnmute:(FootChatGroupMember *)m {
    NSString *me = [self myUserId];
    if ([self isOwner:me]) return YES;
    if ([self isManager:me]) return !([self isOwner:m.memberId] || [self isManager:m.memberId]);
    return NO;
}

// 名字：备注名 > 群昵称 > 昵称
- (NSString *)displayNameForMember:(FootChatGroupMember *)m {
    FootChatUserInfo *u = [[FootChatUserStore sharedManager] getUserInfo:m.memberId inGroup:self.groupInfo.target];
    if (u.alias.length) return u.alias;
    if (m.alias.length) return m.alias;
    if (u.groupAlias.length) return u.groupAlias;
    if (u.displayName.length) return u.displayName;
    return m.memberId;
}

#pragma mark UITableView

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.mutedMembers.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    QXQMuteMemberCell *cell = [tableView dequeueReusableCellWithIdentifier:@"mute" forIndexPath:indexPath];
    FootChatGroupMember *m = self.mutedMembers[indexPath.row];
    FootChatUserInfo *u = [[FootChatUserStore sharedManager] getUserInfo:m.memberId inGroup:self.groupInfo.target];
    NSString *name = [self displayNameForMember:m];
    cell.nameLabel.text = name;
    // 与会话列表、通讯录共用头像缓存，加载过的直接显示
    [cell.avatarView sd_setAvatarWithURLString:u.portrait
                                   placeholder:[FootChatImage imageNamed:@"PersonalChat"]
                                        userId:m.memberId
                                  cornerRadius:0];

    if ([self canUnmute:m]) {
        UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
        [btn setTitle:(self.isChinese ? @"解除禁言" : @"Unmute") forState:UIControlStateNormal];
        btn.titleLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
        btn.titleLabel.adjustsFontForContentSizeCategory = YES;
        btn.tag = indexPath.row;
        btn.accessibilityLabel = [NSString stringWithFormat:(self.isChinese ? @"解除 %@ 的禁言" : @"Unmute %@"), name];
        [btn addTarget:self action:@selector(onUnmute:) forControlEvents:UIControlEventTouchUpInside];
        [btn sizeToFit];
        btn.frame = CGRectMake(0, 0, MAX(btn.frame.size.width + 16, 44), 44);
        cell.accessoryView = btn;
    } else {
        cell.accessoryView = nil;
    }
    return cell;
}

- (void)onUnmute:(UIButton *)sender {
    if (sender.tag >= (NSInteger)self.mutedMembers.count) return;
    FootChatGroupMember *m = self.mutedMembers[sender.tag];
    NSString *name = [self displayNameForMember:m];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:nil
                                                                   message:[NSString stringWithFormat:(self.isChinese ? @"解除 %@ 的禁言？" : @"Unmute %@?"), name]
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:LLLLLL(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) ws = self;
    [alert addAction:[UIAlertAction actionWithTitle:(self.isChinese ? @"解除" : @"Unmute") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [ws unmuteMember:m];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

// 与资料页关闭禁言开关相同：/group/member/update {gid, uid, mute:"0"}
- (void)unmuteMember:(FootChatGroupMember *)m {
    NSString *gid = self.groupInfo.target;
    if (gid.length == 0 || m.memberId.length == 0) return;
    [SVProgressHUD show];
    __weak typeof(self) ws = self;
    [[AppService sharedAppService] groupMemberUpdate:@{@"gid": gid, @"uid": m.memberId, @"mute": @"0"} success:^{
        [SVProgressHUD dismiss];
        // 本地先更新，名单里立即去掉；服务器推送的成员变动到达后会再刷新一次
        m.mute = @"0";
        if (m.type == Member_Type_Muted) m.type = Member_Type_Normal;
        [[FootChatGroupStore sharedManager] insertOrUpdateGroupMembers:@[m] groupId:gid];
        [ws reloadFromMembers:[[FootChatGroupStore sharedManager] getGroupMembers:gid]];
        [SVProgressHUD showSuccessWithStatus:(ws.isChinese ? @"已解除禁言" : @"Unmuted")];
        [SVProgressHUD dismissWithDelay:1.0];
        [[NSNotificationCenter defaultCenter] postNotificationName:kGroupMemberUpdated object:gid];
    } error:^(int errCode, NSString * _Nonnull message) {
        [SVProgressHUD dismiss];
        NSString *tip = message.length ? message : (errCode == ERROR_CODE_NOT_IMPLEMENT ? LLLLLL(@"Unrealized") : LLLLLL(@"OperationFailure"));
        [SVProgressHUD showErrorWithStatus:tip];
        [SVProgressHUD dismissWithDelay:1.5];
    }];
}

@end
