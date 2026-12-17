//
//  FootChatSafetyVC.m
//  WUHOIBDK
//
//  Created by Ruby on 11/8/23.
//  Copyright © 2023 WildFireChat. All rights reserved.
//

#import "FootChatSafetyVC.h"
#import "OrgService.h"

#import "FootChatDestroyVC.h"
#import "FootChatTextModifyVC.h"
#import "FootChatLoginpswVC.h"
#import "FootChatLockVC.h"

#import "FootChatModityPswVC.h"
#import "FootChatMobileEmailVerityVC.h"
#import "FootChatMobileBindingVC.h"
#import "FootChatEmailBindingVC.h"
#import "FootChatDeviceVC.h"
#import "FootChatAuthenticatorSettingsVC.h"
#import <WFChatClient/FootChatSocketService.h>
#import "FootChatConversationDeleteManager.h"

@interface FootChatSafetyVC ()

@property (weak, nonatomic) IBOutlet UILabel *loginPswLabel;
@property (weak, nonatomic) IBOutlet UIImageView *loginPswRedView;

@property (weak, nonatomic) IBOutlet UILabel *phoneLabel;
@property (weak, nonatomic) IBOutlet UIImageView *phoneRedView;

@property (weak, nonatomic) IBOutlet UILabel *emailLabel;
@property (weak, nonatomic) IBOutlet UIImageView *emailRedView;

@property (nonatomic, strong) FootChatUserInfo *userInfo;


@property (weak, nonatomic) IBOutlet UILabel *loginPswL;
@property (weak, nonatomic) IBOutlet UILabel *phoneL;
@property (weak, nonatomic) IBOutlet UILabel *emailL;

@property (weak, nonatomic) IBOutlet UILabel *equipmentL;
@property (weak, nonatomic) IBOutlet UILabel *safetyLockL;
@property (weak, nonatomic) IBOutlet UILabel *clearAccountL;
@property (weak, nonatomic) IBOutlet UILabel *deactivateAccountL;

@property (weak, nonatomic) IBOutlet UILabel *waxiouvAccountSetL;
@property (weak, nonatomic) IBOutlet UILabel *waxiouvOtherSetL;
@property (weak, nonatomic) IBOutlet UIButton *waxiouvLogoutBtn;

@end

@implementation FootChatSafetyVC

- (void)viewDidLoad {
    [super viewDidLoad];
    
    NSString *savedUserId = [[NSUserDefaults standardUserDefaults] stringForKey:@"savedUserId"];
//    _userInfo = [[FootChatUserStore sharedManager] getUserInfo:savedUserId];
    
    [SVProgressHUD show];
    [[AppService sharedAppService] getUserSelf:savedUserId
                                       success:^(FootChatUserInfo * _Nonnull userInfo) {
        [SVProgressHUD dismiss];
        self.userInfo = userInfo;
        
        [[FootChatUserStore sharedManager] insertOrUpdateUserInfo:userInfo];
        [self setMobile];
        [self setEmail];
        [self setPassword];
    } error:^(int errCode, NSString * _Nonnull message) {
        
    }];

    
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(userdataUpdated) name:@"kUserDataUpdated" object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(modityData:) name:kMODITY_MOBILE_EMAIL_NOTI object:nil];
    
    [self updateADFLanguage];
    
    _waxiouvLogoutBtn.layer.cornerRadius = 15.0;
}


//LLLLLL(@"Logout");
- (void)updateADFLanguage {
    self.navigationItem.title = LLLLLL(@"SecuritySetting");
    _loginPswL.text = LLLLLL(@"LoginPassword");
    _phoneL.text = LLLLLL(@"MobileNumbers");
    _emailL.text = LLLLLL(@"E-mail");
    _equipmentL.text = LLLLLL(@"Equipment");
    _safetyLockL.text = LLLLLL(@"SafetyLock");
    _clearAccountL.text = LLLLLL(@"ClearAccount");
    _deactivateAccountL.text = LLLLLL(@"DeactivateAccount");
    
    _waxiouvAccountSetL.text = LLLLLL(@"AccountSetting");
    _waxiouvOtherSetL.text = LLLLLL(@"OtherSetting");
    [_waxiouvLogoutBtn setTitle:LLLLLL(@"Logout") forState:UIControlStateNormal];
}

- (void)userdataUpdated {
    NSString *savedUserId = [[NSUserDefaults standardUserDefaults] stringForKey:@"savedUserId"];
    [[FootChatUserService shared] getUserInfo:savedUserId refresh:YES success:^(FootChatUserInfo * _Nonnull userInfo) {
        self.userInfo = userInfo;
        [[FootChatUserStore sharedManager] insertOrUpdateUserInfo:userInfo];
        [self setMobile];
        [self setEmail];
        [self setPassword];
    } error:^(int errorCode, NSString * _Nonnull message) {
        
    }];
}
- (void)setMobile {
    if (_userInfo.mobile.length > 0) {
        _phoneRedView.hidden = YES;
        
        NSArray *phones = [_userInfo.mobile componentsSeparatedByString:@" "];
        NSString *mobile = phones.lastObject;
        NSMutableString *star = NSMutableString.new;
        for (NSInteger i = 0; i < mobile.length-7; i ++) {
            [star appendString:@"*"];
        }
        _phoneLabel.text = [NSString stringWithFormat:@"%@ %@",self.userInfo.area, [mobile stringByReplacingCharactersInRange:NSMakeRange(3, mobile.length - 7) withString:UNString(@" %@ ", star)]];
    }else {
        _phoneLabel.text = LLLLLL(@"NotYetBound");
        _phoneRedView.hidden = NO;
    }
}
- (void)setEmail {
    if (_userInfo.email.length > 0) {
        _emailRedView.hidden = YES;
        NSArray *emails = [_userInfo.email componentsSeparatedByString:@"@"];
        NSString *emailFront = emails.firstObject; // 类似于->Loooooo
        if (emailFront.length <= 4) {
            if (emailFront.length <= 2) {
                _emailLabel.text = _userInfo.email;
            }else {
                _emailLabel.text = [NSString stringWithFormat:@"%@**%@@%@",[emailFront substringToIndex:1], [emailFront substringFromIndex:(emailFront.length-1)], emails.lastObject];
            }
        }else {
            _emailLabel.text = [NSString stringWithFormat:@"%@****%@@%@",[emailFront substringToIndex:2], [emailFront substringFromIndex:(emailFront.length-2)], emails.lastObject];
        }
    }else {
        _emailLabel.text = LLLLLL(@"NotYetBound");
        _emailRedView.hidden = NO;
    }
}
- (void)setPassword {
    if (self.userInfo.password) {
        _loginPswLabel.text = LLLLLL(@"AlreadySet");
        _loginPswRedView.hidden = YES;
    }else {
        _loginPswLabel.text = LLLLLL(@"NotSet");
        _loginPswRedView.hidden = NO;
    }
}
- (void)modityData:(NSNotification *)noti {
    if ([noti.object[@"mobile"] length]) {
        _userInfo.mobile = noti.object[@"mobile"];
        self.userInfo.area = [_userInfo.mobile componentsSeparatedByString:@" "][0];
        [self setMobile];
    }
    if ([noti.object[@"email"] length]) {
        _userInfo.email = noti.object[@"email"];
        [self setEmail];
    }
    if ([noti.object[@"loginPsw"] integerValue] == 1) {
        [self setPassword];
    }
}

- (IBAction)loginPsw:(UIButton *)sender {
    if (_userInfo.password) { // 已设置了密码
        FootChatModityPswVC *vc = FootChatModityPswVC.new;
        [self.navigationController pushViewController:vc animated:YES];
    }else { // 未设置密码
        FootChatLoginpswVC *vc = FootChatLoginpswVC.new;
        [self.navigationController pushViewController:vc animated:YES];
    }
}

- (IBAction)phone:(UIButton *)sender {
    if (_userInfo.mobile.length > 0) {
        FootChatMobileEmailVerityVC *vc = FootChatMobileEmailVerityVC.new;
        vc.type = 0;
        [self.navigationController pushViewController:vc animated:YES];
    }else {
        FootChatMobileBindingVC *vc = FootChatMobileBindingVC.new;
        [self.navigationController pushViewController:vc animated:YES];
    }
//    FootChatTextModifyVC *vc = FootChatTextModifyVC.new;
//    vc.modifyType = Modify_Mobile;
//    vc.defaultValue = (_userInfo.mobile.length > 0) ? _userInfo.mobile : @"";
//    WS(weakself)
//    [vc setOnModified:^(NSString * _Nonnull value) {
//        weakself.phoneLabel.text = value;
//    }];
//    [self.navigationController pushViewController:vc animated:YES];
}

- (IBAction)email:(UIButton *)sender {
    if (_userInfo.email.length > 0) {
        FootChatMobileEmailVerityVC *vc = FootChatMobileEmailVerityVC.new;
        vc.type = 1;
        [self.navigationController pushViewController:vc animated:YES];
    }else {
        FootChatEmailBindingVC *vc = FootChatEmailBindingVC.new;
        [self.navigationController pushViewController:vc animated:YES];
    }
//    FootChatTextModifyVC *vc = FootChatTextModifyVC.new;
//    vc.modifyType = Modify_Email;
//    vc.defaultValue = (_userInfo.email.length > 0) ? _userInfo.email : @"";
//    WS(weakself)
//    [vc setOnModified:^(NSString * _Nonnull value) {
//        weakself.emailLabel.text = value;
//        weakself.emailRedView.hidden = YES;
//    }];
//    [self.navigationController pushViewController:vc animated:YES];
}

- (IBAction)device:(UIButton *)sender {
    FootChatDeviceVC *vc = FootChatDeviceVC.new;
    [self.navigationController pushViewController:vc animated:YES];
}


- (IBAction)safetyLock:(UIButton *)sender {
    FootChatLockVC *vc = FootChatLockVC.new;
    [self.navigationController pushViewController:vc animated:YES];
}

// 2026-11-27 双重验证入口（xib 中"解锁设置"下面一行）
- (IBAction)authenticator:(UIButton *)sender {
    FootChatAuthenticatorSettingsVC *vc = [[FootChatAuthenticatorSettingsVC alloc] init];
    [self.navigationController pushViewController:vc animated:YES];
}

- (IBAction)clearAccount:(UIButton *)sender {
    FootChatDestroyVC *destroyVC = FootChatDestroyVC.new;
    [self.navigationController pushViewController:destroyVC animated:YES];
}

//删除所有消息
- (IBAction)waxiouvClearAccount:(UIButton *)sender {
    UIAlertController *actionSheet = [UIAlertController alertControllerWithTitle:LLLLLL(@"Record_save_time_alert_title") message:LLLLLL(@"Delete_all_message_alert_info") preferredStyle:UIAlertControllerStyleAlert];
    [actionSheet addAction:[UIAlertAction actionWithTitle:LLLLLL(@"Cancel") style:UIAlertActionStyleCancel handler:^(UIAlertAction * _Nonnull action) {
        
    }]];
    [actionSheet addAction:[UIAlertAction actionWithTitle:LLLLLL(@"AlertButton") style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        
        NSArray *conversations = [[FootChatIMService sharedWFCIMService] getConversationInfos:@[@(Single_Type), @(Group_Type), @(Channel_Type), @(SecretChat_Type), @(Chatroom_Type), @(Things_Type)] lines:@[@(0)]];
        for (FootChatConversationInfo *conv in conversations) {
            [[FootChatConversationDeleteManager shared] deleteScheduleWithTarget:conv.conversation.target];
        }
        // 2026-11-11 原来逐个 removeConversation 删除会话行，群/单聊的置顶、免打扰一起被删，之后来消息都变成默认值。
        // 现在删除全部消息但保留会话行和置顶/免打扰（非置顶会话隐藏，来新消息自动出现）。
        [[FootChatIMService sharedWFCIMService] clearAllMessages:YES];
       
    }]];
    [self presentViewController:actionSheet animated:YES completion:nil];
}

- (IBAction)waxiouvLogout:(UIButton *)sender {
    UIAlertController *actionSheet = [UIAlertController alertControllerWithTitle:LLLLLL(@"Quit") message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    
    UIAlertAction *actionCancel = [UIAlertAction actionWithTitle:LLLLLL(@"Cancel") style:UIAlertActionStyleCancel handler:^(UIAlertAction * _Nonnull action) {
        
    }];
    UIAlertAction *actionLogout = [UIAlertAction actionWithTitle:LLLLLL(@"Logout") style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        // 2026-11-27 先调 /logout 再删令牌：请求头在调用时读取 savedToken，原来先删后调，/logout 不带令牌，
        // 后端不知道是谁退出，推送不解绑，退出后仍收到推送。
        [CommonHelper.main loyout];
        [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"savedName"];
        [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"savedToken"];
        [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"savedUserId"];
        [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"savedwebsocketToken"];
        [[AppService sharedAppService] clearAppServiceAuthInfos];
        [[OrgService sharedOrgService] clearOrgServiceAuthInfos];
        [[NSUserDefaults standardUserDefaults] synchronize];
        //退出后就不需要推送了，第一个参数为YES
        //如果希望再次登录时能够保留历史记录，第二个参数为NO。如果需要清除掉本地历史记录第二个参数用YES
        [[FootChatNetworkService sharedInstance] disconnect:YES clearSession:NO];
        [[FootChatSocketService sharedInstance] disconnect:YES clearSession:NO];
        [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"lastLoadRemoteMessageTs"];
    }];
    
    UIAlertAction *actionDestroy = [UIAlertAction actionWithTitle:LLLLLL(@"DestroyAccount") style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull action) {
        FootChatDestroyVC *destroyVC = [[FootChatDestroyVC alloc] init];
        [self.navigationController pushViewController:destroyVC animated:YES];
    }];
    
    //把action添加到actionSheet里
    [actionSheet addAction:actionLogout];
    [actionSheet addAction:actionDestroy];
    [actionSheet addAction:actionCancel];
    
    //相当于之前的[actionSheet show];
    [self presentViewController:actionSheet animated:YES completion:nil];
}



- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}


@end
