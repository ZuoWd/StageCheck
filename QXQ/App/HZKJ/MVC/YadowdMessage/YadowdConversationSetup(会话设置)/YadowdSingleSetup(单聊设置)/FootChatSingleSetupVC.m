//
//  FootChatSingleSetupVC.m
//  WUHOIBDK
//
//  Created by Ruby on 12/12/23.
//  Copyright © 2023 WildFireChat. All rights reserved.
//

#import "FootChatSingleSetupVC.h"

#import "FootChatMessageBurnTimePopView.h"

#import "FootChatMemberInfoVC.h"
#import "FootChatComplaintVC.h"
#import "FootChatMessageVC.h"
#import "FootChatFriendInfoVC.h"
#import "FootChatConversationSearchVC.h"

#import "FootChatSingleSaveTimeView.h"
#import "FootChatConversationDeleteManager.h"

@interface FootChatSingleSetupVC ()
{
    NSInteger _burnSelectIndex;
    BOOL _isChinese;
}

@property (weak, nonatomic) IBOutlet UIScrollView *scrollView;

@property (weak, nonatomic) IBOutlet UIImageView *iconView;
@property (weak, nonatomic) IBOutlet UILabel *tzboeuNameLabel;

@property (weak, nonatomic) IBOutlet UISwitch *yzdoajBurnSW;
@property (weak, nonatomic) IBOutlet UIView *burnwsedcTimeLabel;
@property (weak, nonatomic) IBOutlet UILabel *yzdoajBurnTimeLabel;
@property (nonatomic, strong) NSMutableArray *yzdoajBurnTimes;

@property (weak, nonatomic) IBOutlet NSLayoutConstraint *findChatViewHeight;

@property (weak, nonatomic) IBOutlet UISwitch *topChatSW;
@property (weak, nonatomic) IBOutlet UISwitch *noDisturbingSW;


@property (nonatomic, strong) FootChatUserInfo *userInfo;
@property (nonatomic, strong) FootChatChannelInfo *channelInfo;
@property (nonatomic, strong) NSString *userId;


@property (weak, nonatomic) IBOutlet UILabel *burnL;
@property (weak, nonatomic) IBOutlet UILabel *burnDescL;
@property (weak, nonatomic) IBOutlet UILabel *burnTimeL;
@property (weak, nonatomic) IBOutlet UILabel *chatContentL;
@property (weak, nonatomic) IBOutlet UILabel *topChatL;
@property (weak, nonatomic) IBOutlet UILabel *noDisturbingL;
@property (weak, nonatomic) IBOutlet UILabel *complaintL;

@property (weak, nonatomic) IBOutlet UILabel *clearChatL;
@property (weak, nonatomic) IBOutlet UILabel *saveDayL;
@property (weak, nonatomic) IBOutlet UILabel *chatsaveL;
@property (weak, nonatomic) IBOutlet UILabel *chatsaveInfoL;
@property (weak, nonatomic) IBOutlet UILabel *deletchatL;

@end

@implementation FootChatSingleSetupVC

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (self.conversation.type == Single_Type) {
        _userId = self.conversation.target;
        self.userInfo = [[FootChatUserStore sharedManager] getUserInfo:self.conversation.target];
    }else if (self.conversation.type == Channel_Type) {
        _userId = self.conversation.target;
        self.channelInfo = [[FootChatIMService sharedWFCIMService] getChannelInfo:self.conversation.target refresh:NO];
    }else if (self.conversation.type == SecretChat_Type) {
        FootChatSecretChatInfo *secretChatInfo = [[FootChatIMService sharedWFCIMService] getSecretChatInfo:self.conversation.target];
        if(!secretChatInfo) {
            [self.navigationController popViewControllerAnimated:YES];
        }
        _userId = secretChatInfo.userId;
        [[FootChatUserService shared] getUserInfo:_userId
                                  refresh:YES
                                  success:^(FootChatUserInfo * _Nonnull userInfo) {
            self.userInfo = userInfo;
        } error:^(int errorCode, NSString * _Nonnull message) {
            
        }];
    }
//    NSLog(@"userInfo===%@",_userInfo.mj_JSONObject);
    
    FootChatConversationInfo *conversationInfo = [FootChatIMService.sharedWFCIMService getConversationInfo:_conversation];
    _topChatSW.on = conversationInfo.isTop;
    _noDisturbingSW.on = conversationInfo.isSilent;
    
    
    WS(weakself)
    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    [AppService.sharedAppService requestUrl:@"/single/get_option" params:@{@"current":userId, @"target":_userId} success:^(NSDictionary * _Nonnull dict) {
#if DEBUG
        id result = dict[@"result"];
        NSLog(@"[Burn option] get ok resultType=%@ keys=%@ autoDelete=%@ waitTime=%@",
              NSStringFromClass([result class]),
              [result isKindOfClass:NSDictionary.class] ? [[(NSDictionary *)result allKeys] componentsJoinedByString:@","] : @"-",
              [result isKindOfClass:NSDictionary.class] ? result[@"autoDelete"] : nil,
              [result isKindOfClass:NSDictionary.class] ? result[@"waitTime"] : nil);
#endif
        weakself.autoDelete = [dict[@"result"][@"autoDelete"] longLongValue];
        weakself.waitTime = [dict[@"result"][@"waitTime"] integerValue];
        
        [weakself burnData];
    } error:^(int errCode, NSString * _Nonnull message) {
#if DEBUG
        NSLog(@"[Burn option] get fail code=%d msg=%@", errCode, message);
#endif
    }];
    [self burnData];
}
- (void)burnData {
    self.yzdoajBurnSW.on = (self.autoDelete != 0);
    self.yzdoajBurnTimeLabel.text = UNString(@"%@", [self tranfrom:self.waitTime]);
    [self burnStatus];
    
    BOOL isHaved = NO;
    NSInteger i = 0;
    for (; i < BURN_TIMES.count; i ++) {
        if ([BURN_TIMES[i] integerValue] == self.waitTime) {
            isHaved = YES;
            break;
        }
    }
    if (isHaved) {
        self->_burnSelectIndex = i;
    }else {
        self->_burnSelectIndex = 0;
    }
}


- (void)viewDidLoad {
    [super viewDidLoad];
    _isChinese = [CommonHelper.main isChinese];
    
    if (self.conversation.type == Channel_Type) {
        self.navigationItem.title = LLLLLL(@"ChannelDesc");
    }else {
        self.navigationItem.title = LLLLLL(@"ConversationDetail");
    }
    
    _iconView.layer.cornerRadius = 22.0;
    _burnSelectIndex = 0;
    
    if (_isChinese) {
        
    }else {
        _burnL.text = @"Burning after reading";
        _burnDescL.text = @"After opening, read messages will be destroyed within the specified time";
        _burnTimeL.text = @"Message destruction time";
        _chatContentL.text = @"Find chat content";
        _topChatL.text = @"Top chat";
        _noDisturbingL.text = @"Message no disturbance";
        
        _chatsaveL.text = @"Chat history retention time";
        _chatsaveInfoL.text = @"Automatically clear chat records that have expired";
        _deletchatL.text = @"Clear chat history";

    }
    _complaintL.text = LLLLLL(@"Complain");
    _clearChatL.text = LLLLLL(@"ClearChatHistory");
    
    NSString *type = [[FootChatConversationDeleteManager shared] getTypeForTarget:self.conversation.target];
    if (type != nil) {
        self.saveDayL.text = [type isEqualToString:@"7"] ? LLLLLL(@"Record_save_time_seven") : LLLLLL(@"Record_save_time_thirty");
    }
}

- (void)setUserInfo:(FootChatUserInfo *)userInfo {
    _userInfo = userInfo;
    [_iconView sd_setImageWithURL:URL(_userInfo.portrait) placeholderImage:[FootChatImage imageNamed:@"PersonalChat"] options:SDWebImageScaleDownLargeImages
                          context:@{SDWebImageContextImageForceDecodePolicy : @(SDImageForceDecodePolicyNever), SDWebImageContextStoreCacheType : @(SDImageCacheTypeDisk)}];
    _tzboeuNameLabel.text = (_userInfo.alias.length > 0 ? _userInfo.alias : _userInfo.displayName);
    if (userInfo.finalName.length > 0) {
        _tzboeuNameLabel.text = userInfo.finalName;
    }
}
- (void)setChannelInfo:(FootChatChannelInfo *)channelInfo {
    _channelInfo = channelInfo;
    [_iconView sd_setImageWithURL:URL(_channelInfo.portrait) placeholderImage:[FootChatImage imageNamed:@"PersonalChat"] options:SDWebImageScaleDownLargeImages
                          context:@{SDWebImageContextImageForceDecodePolicy : @(SDImageForceDecodePolicyNever), SDWebImageContextStoreCacheType : @(SDImageCacheTypeDisk)}];
    _tzboeuNameLabel.text = _channelInfo.name;
}



// 目标用户的详细信息
- (IBAction)targetUserinfo:(UIButton *)sender {
//    BOOL isIam = [_userId isEqualToString:FootChatNetworkService.sharedInstance.userId];
    BOOL isMyFriend = [[FootChatIMService sharedWFCIMService] isMyFriend:_userId]; // 本人与本人不是好友关系
    if (isMyFriend) { // 是好友关系
        FootChatMemberInfoVC *vc = FootChatMemberInfoVC.new;
        vc.userId = _userId;
        [self.navigationController pushViewController:vc animated:YES];
    }else { // 本人或者 非好友关系
        FootChatFriendInfoVC *vc = FootChatFriendInfoVC.new;
//        vc.isManager = NO;
        vc.userId = _userId;
        [self.navigationController pushViewController:vc animated:YES];
    }
}

// 添加用户即为创建群聊
- (IBAction)addMember:(UIButton *)sender {
    FootChatSeletedUserVC *pvc = [[FootChatSeletedUserVC alloc] init];
    pvc.disabledUserNotSelected = YES;
    pvc.type = Horizontal;
    
    NSMutableArray *disabledUser = [[NSMutableArray alloc] init];
    [disabledUser addObject:self.conversation.target];
    pvc.disableUserIds = disabledUser;
    
    WS(weakself)
    pvc.selectResult = ^(NSArray<NSString *> *contacts) {
        [weakself createGroup:contacts];
    };
    UINavigationController *navi = [[UINavigationController alloc] initWithRootViewController:pvc];
    navi.modalPresentationStyle = UIModalPresentationFullScreen;
    [self.navigationController presentViewController:navi animated:YES completion:nil];
}

- (void)createGroup:(NSArray<NSString *> *)contacts {
    __weak typeof(self) ws = self;
    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    NSMutableArray<NSString *> *memberIds = [contacts mutableCopy];
    if (![memberIds containsObject:self.conversation.target]) {
        [memberIds insertObject:self.conversation.target atIndex:0];
    }
    if (![memberIds containsObject:userId]) {
        [memberIds insertObject:userId atIndex:0];
    }
    
    NSString *name = LLLLLL(@"GroupChat");
    FootChatUserInfo *userInfo = [[FootChatUserStore sharedManager] getUserInfo:memberIds.firstObject];
    name = (userInfo.alias.length > 0 ? userInfo.alias : userInfo.displayName);
    if (userInfo.finalName.length > 0) {
        name = userInfo.finalName;
    }
    
    for (int i = 1; i < MIN(8, memberIds.count); i++) {
        userInfo = [[FootChatUserStore sharedManager] getUserInfo:memberIds[i]];
        NSString *aaName = (userInfo.alias.length > 0 ? userInfo.alias : userInfo.displayName);
        if (userInfo.finalName.length > 0) {
            aaName = userInfo.finalName;
        }
        if (name.length > 0) {
            if (name.length + aaName.length + 1 > 16) {
                name = [name stringByAppendingString:LLLLLL(@"Etc")];
                break;
            }
            name = [name stringByAppendingFormat:@", %@", aaName];
        }
    }
    
    [[FootChatIMService sharedWFCIMService] createGroup:nil name:name portrait:nil type:GroupType_Restricted groupExtra:nil members:memberIds memberExtra:nil notifyLines:@[@(0)] notifyContent:nil success:^(NSString *groupId) {
        
        dispatch_async(dispatch_get_main_queue(), ^{
            FootChatMessageVC *mvc = [[FootChatMessageVC alloc] init];
            mvc.conversation = [FootChatConversation conversationWithType:Group_Type target:groupId line:0];
            mvc.conversation.type = Group_Type;
            mvc.conversation.target = groupId;
            mvc.conversation.line = 0;
            
            UINavigationController *nav = self.navigationController;
            [self.navigationController popToRootViewControllerAnimated:NO];
            [nav pushViewController:mvc animated:YES];
        });
        
    } error:^(int error_code) {
        [ws.view makeToast:(self->_isChinese?@"创建群组失败":@"Failed to create a group") duration:2 position:CSToastPositionCenter];
    }];
}



- (IBAction)findChatHistory:(UIButton *)sender { // 查找聊天记录
    FootChatConversationSearchVC *mvc = FootChatConversationSearchVC.new;
    mvc.conversation = self.conversation;
    mvc.hidesBottomBarWhenPushed = YES;
    [self.navigationController pushViewController:mvc animated:YES];
}



- (IBAction)topChatSw:(UISwitch *)sender { // 置顶聊天
    [[AppService sharedAppService] updateConversationSetting:_conversation top:@(sender.on) disableSound:nil success:nil error:^(int errCode, NSString *message) {
        sender.on = !sender.on;
        [self.view makeToast:message duration:1.5 position:CSToastPositionCenter];
    }];
}

- (IBAction)noDisturbingSw:(UISwitch *)sender { // 消息免打扰
    [[AppService sharedAppService] updateConversationSetting:_conversation top:nil disableSound:@(sender.on) success:nil error:^(int errCode, NSString *message) {
        sender.on = !sender.on;
        [self.view makeToast:message duration:1.5 position:CSToastPositionCenter];
    }];
}



- (IBAction)complaint:(UIButton *)sender { // 投诉
    FootChatComplaintVC *vc = FootChatComplaintVC.new;
    [self.navigationController pushViewController:vc animated:YES];
}

- (IBAction)saveRecord:(UIButton *)sender {
    FootChatSingleSaveTimeView *saveV = [[FootChatSingleSaveTimeView  alloc] init];
    [saveV setSaveTimeB:^(NSInteger tag) {
        
        UIAlertController *actionSheet = [UIAlertController alertControllerWithTitle:LLLLLL(@"Record_save_time_alert_title") message:LLLLLL(@"Record_save_time_alert_info") preferredStyle:UIAlertControllerStyleAlert];
        [actionSheet addAction:[UIAlertAction actionWithTitle:LLLLLL(@"Cancel") style:UIAlertActionStyleCancel handler:^(UIAlertAction * _Nonnull action) {
            
        }]];
        [actionSheet addAction:[UIAlertAction actionWithTitle:LLLLLL(@"AlertButton") style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
            self.saveDayL.text = tag == 1 ? LLLLLL(@"Record_save_time_seven") : LLLLLL(@"Record_save_time_thirty");
            [[FootChatConversationDeleteManager shared] saveScheduleWithTarget:self.conversation.target type:(tag == 1 ? @"7":@"30")];
            [self.view makeToast:LLLLLL(@"SaveSuccessfully") duration:2 position:CSToastPositionCenter];
        }]];
        [self presentViewController:actionSheet animated:YES completion:nil];
    }];
    [saveV setDefaultData:[[FootChatConversationDeleteManager shared] getTypeForTarget:self.conversation.target]];
    [saveV show];
}

- (IBAction)clearAllChatRecord:(UIButton *)sender { // 清空聊天记录
    WS(weakself)
    UIAlertController *actionSheet = [UIAlertController alertControllerWithTitle:LLLLLL(@"ConfirmDelete") message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    UIAlertAction *actionCancel = [UIAlertAction actionWithTitle:LLLLLL(@"Cancel") style:UIAlertActionStyleCancel handler:^(UIAlertAction * _Nonnull action) {
        
    }];
    UIAlertAction *actionLocalDelete = [UIAlertAction actionWithTitle:LLLLLL(@"DeleteLocalMsg") style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        
        [[FootChatConversationDeleteManager shared] deleteScheduleWithTarget:weakself.conversation.target];
        [[FootChatIMService sharedWFCIMService] clearMessages:weakself.conversation];
        //记录删除时间
        int64_t timestamp = (int64_t)([[NSDate date] timeIntervalSince1970] * 1000);
        NSString *myuserId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
        NSString *newkey = [NSString stringWithFormat:@"%@_%@",@"lastLoadRemoteMessageTs",myuserId];
        [[NSUserDefaults standardUserDefaults] setObject:[NSNumber numberWithLongLong:timestamp] forKey:newkey];

        [[NSNotificationCenter defaultCenter] postNotificationName:kMessageListChanged object:weakself.conversation];
        
//        [[FootChatIMService sharedWFCIMService] clearMessages:weakself.conversation];
//        MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:weakself.view animated:NO];
//        hud.label.text = LLLLLL(@"Deleted");
//        hud.mode = MBProgressHUDModeText;
//        hud.removeFromSuperViewOnHide = YES;
//        [hud hideAnimated:NO afterDelay:1.5];
//        
//        [[NSNotificationCenter defaultCenter] postNotificationName:kMessageListChanged object:weakself.conversation];
    }];
    
    UIAlertAction *actionRemoteDelete = [UIAlertAction actionWithTitle:LLLLLL(@"DeleteRemoteMsg") style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull action) {
        
        [[FootChatConversationDeleteManager shared] deleteScheduleWithTarget:weakself.conversation.target];
        [[FootChatIMService sharedWFCIMService] clearMessages:weakself.conversation];
        //记录删除时间
        int64_t timestamp = (int64_t)([[NSDate date] timeIntervalSince1970] * 1000);
        NSString *myuserId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
        NSString *newkey = [NSString stringWithFormat:@"%@_%@",@"lastLoadRemoteMessageTs",myuserId];
        [[NSUserDefaults standardUserDefaults] setObject:[NSNumber numberWithLongLong:timestamp] forKey:newkey];

        [[NSNotificationCenter defaultCenter] postNotificationName:kMessageListChanged object:weakself.conversation];
        
//        __block MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:weakself.view animated:YES];
//        hud.label.text = LLLLLL(@"Deleting");
//        [hud showAnimated:YES];
//
//        [[FootChatIMService sharedWFCIMService] clearRemoteConversationMessage:weakself.conversation success:^{
//            [hud hideAnimated:YES];
//            hud = [MBProgressHUD showHUDAddedTo:weakself.view animated:NO];
//            hud.label.text = LLLLLL(@"Deleted");
//            hud.mode = MBProgressHUDModeText;
//            hud.removeFromSuperViewOnHide = YES;
//            [hud hideAnimated:NO afterDelay:1.5];
//            [[NSNotificationCenter defaultCenter] postNotificationName:kMessageListChanged object:weakself.conversation];
//        } error:^(int error_code) {
//            [hud hideAnimated:YES];
//            hud = [MBProgressHUD showHUDAddedTo:weakself.view animated:NO];
//            hud.label.text = LLLLLL(@"DeleteFailed");
//            hud.mode = MBProgressHUDModeText;
//            hud.removeFromSuperViewOnHide = YES;
//            [hud hideAnimated:NO afterDelay:1.5];
//        }];
    }];
    
    [actionSheet addAction:actionLocalDelete];
    if(self.conversation.type != SecretChat_Type) {
        [actionSheet addAction:actionRemoteDelete];
    }
    [actionSheet addAction:actionCancel];
    
    dispatch_async(dispatch_get_main_queue(), ^{
        [self presentViewController:actionSheet animated:YES completion:nil];
    });
}




#pragma mark - 阅后即焚


- (IBAction)yzdoajBurnSW:(UISwitch *)sender {
    NSMutableDictionary *params = NSMutableDictionary.new;
    params[@"autoDelete"] = @(sender.on ? 1 : 0);
    if (sender.on == NO) {
        params[@"waitTime"] = @(0);
    }
    [self requestStateParams:params];
    [self burnStatus];
}

- (void)requestStateParams:(NSMutableDictionary *)params {
    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    params[@"id"] = @{@"current":userId, @"target":_userId};
    
#if DEBUG
    NSLog(@"[Burn option] set keys=%@ autoDelete=%@ waitTime=%@",
          [params.allKeys componentsJoinedByString:@","], params[@"autoDelete"], params[@"waitTime"]);
#endif
    WS(weakself)
    [AppService.sharedAppService requestUrl:@"/single/set_option" params:params success:^(NSDictionary * _Nonnull dict) {
#if DEBUG
        NSLog(@"[Burn option] set ok");
#endif
        [[NSNotificationCenter defaultCenter] postNotificationName:kBurnAfterReadingUpdated object:nil];
    } error:^(int errCode, NSString * _Nonnull message) {
#if DEBUG
        NSLog(@"[Burn option] set fail code=%d msg=%@", errCode, message);
#endif
        // 原来失败时不提示也不还原，开关看起来打开了、服务器其实没保存，重新进入又变回关闭。
        if (params[@"autoDelete"]) {
            weakself.yzdoajBurnSW.on = !weakself.yzdoajBurnSW.on;
            [weakself burnStatus];
        }
        [weakself.view makeToast:message.length ? message : @"设置失败" duration:1.5 position:CSToastPositionCenter];
    }];
}

// 消息销毁时间
- (IBAction)destructioTime:(UIButton *)sender {
    FootChatMessageBurnTimePopView *popView = [[FootChatMessageBurnTimePopView alloc] init];
    WS(weakself)
    [popView setTimeBlock:^(NSInteger row) {
        self->_burnSelectIndex = row;
        weakself.yzdoajBurnTimeLabel.text = weakself.yzdoajBurnTimes[row];
        
        NSMutableDictionary *params = NSMutableDictionary.new;
        params[@"waitTime"] = BURN_TIMES[row];
        [weakself requestStateParams:params];
    }];
    [popView showIndex:_burnSelectIndex datas:self.yzdoajBurnTimes];
}

- (void)burnStatus {
    if (_yzdoajBurnSW.on) {
        _burnwsedcTimeLabel.hidden = NO;
        _findChatViewHeight.constant = 52.0;
    }else {
        _burnwsedcTimeLabel.hidden = YES;
        _findChatViewHeight.constant = 0.0;
    }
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



- (void)didReceiveMemoryWarning {
    [super didReceiveMemoryWarning];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

@end
