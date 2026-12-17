//
//  FootChatLoginVC.m
//  WUHOIBDK
//
//  Created by Ruby on 12/22/23.
//  Copyright © 2023 WildFireChat. All rights reserved.
//

#import "FootChatLoginVC.h"
#import "FootChatAuthenticatorCodeVC.h"
#import "KeyChainTool.h"
#import "WFCConfig.h"


#import <QXQAppServices/QXQRootRouter.h>
#import "FootChatRetrievePswdVC.h"
#import "FootChatNumberVC.h"
#import "FootChatRegisterVC.h"
#import "FootChatAreacodeVC.h"
#import "FootChatMessageVC.h"
#import <WFChatClient/FootChatSocketService.h>
#import <WFChatClient/WKDB.h>
#import <WFChatClient/FootChatMessageStore.h>
#import <WFChatClient/FootChatConversationStore.h>



@interface FootChatLoginVC ()<UITextFieldDelegate, UIScrollViewDelegate, XWCountryCodeControllerDelegate>
{
    NSInteger _eogcsaioxType; // 手机 or 邮箱
    
    NSString *_qoynruArea_name; // 手机区号
    CGFloat _area_view_width; // 手机区号的宽度
    
    BOOL _isChinese;
}
@property (weak, nonatomic) IBOutlet UIScrollView *scrollView;
@property (nonatomic) NSInteger environmentTapCount;
@property (nonatomic) NSTimeInterval lastEnvironmentTapTime;
@property (nonatomic, strong) UIView *environmentOverlay;
@property (nonatomic, copy) NSArray<UIButton *> *environmentOptions;

@property (weak, nonatomic) IBOutlet UIButton *qoynruLoginTypeAButton;
@property (weak, nonatomic) IBOutlet UIButton *qoynruLoginTypeBButton;
@property (weak, nonatomic) IBOutlet UIImageView *qoynruLoginTypeBgView;


@property (weak, nonatomic) IBOutlet UITextField *qoynruAccountTF;
@property (weak, nonatomic) IBOutlet UITextField *qoynruPasswordTF;
@property (weak, nonatomic) IBOutlet UIButton *qoynruSendcodeButton;

@property (weak, nonatomic) IBOutlet UIView *qoynruAreaView;
@property (weak, nonatomic) IBOutlet NSLayoutConstraint *qoynruAreaViewWidth;
@property (weak, nonatomic) IBOutlet UILabel *qoynruAreaLabel;

@property (weak, nonatomic) IBOutlet UIImageView *qoynruAccountImgView;
@property (weak, nonatomic) IBOutlet UILabel *qoynruAccountLabel;
@property (weak, nonatomic) IBOutlet UIImageView *qoynruAasswordImgView;
@property (weak, nonatomic) IBOutlet UILabel *qoynruPasswordLabel;

@property (weak, nonatomic) IBOutlet UIButton *qoynruForgetPswButton;

@property (weak, nonatomic) IBOutlet UIButton *qoynruLoginButton;

// 登录方式  密码登录 or 验证码登录
@property (weak, nonatomic) IBOutlet UIButton *qoynruWayButton;


// 需要转语言的view
@property (weak, nonatomic) IBOutlet UILabel *qoynruNoAmountL;
@property (weak, nonatomic) IBOutlet UILabel *qoynruGoRegisterL;
@property (weak, nonatomic) IBOutlet UIButton *qoynruCustomerBtn;

@property (weak, nonatomic) IBOutlet UIButton *qoynruEyeBtn;


// 2026-11-27 双重验证：登录返回 1201 时，动态码验证通过后用它完成原登录流程。用完置 nil。
@property (nonatomic, copy) void (^qxqLoginSuccessBlock)(NSString *userId, NSString *token, NSString *websocketToken, BOOL newUser, NSString *resetCode);

@end

@implementation FootChatLoginVC

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [UIApplication sharedApplication].statusBarStyle = UIStatusBarStyleLightContent;
    self.navigationController.navigationBar.subviews[0].alpha = 0.0;
}
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [UIApplication sharedApplication].statusBarStyle = UIStatusBarStyleDefault;
    self.navigationController.navigationBar.subviews[0].alpha = 1.0;
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if(self.isKickedOff) {
        self.isKickedOff = NO;
        [CommonHelper.main loyout];
        UIAlertController *actionSheet = [UIAlertController alertControllerWithTitle:nil message:(_isChinese ? @"您的账号已在其他手机登录" : @"Your account has been logged in on another phone.") preferredStyle:UIAlertControllerStyleAlert];
        UIAlertAction *actionCancel = [UIAlertAction actionWithTitle:LLLLLL(@"iGotIt") style:UIAlertActionStyleCancel handler:^(UIAlertAction * _Nonnull action) {
        }];
        [actionSheet addAction:actionCancel];
        [self presentViewController:actionSheet animated:YES completion:nil];
    }
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _isChinese = [CommonHelper.main isChinese];
    _eogcsaioxType = 1;
    _qoynruLoginTypeBgView.image = IMAGENAME((UNString(@"LoginType%ld", _eogcsaioxType)));
    
    _qoynruArea_name = @"+86";
    _area_view_width = 55.0;
    _qoynruAreaViewWidth.constant = _area_view_width;
    _qoynruSendcodeButton.hidden = YES;
    
    _scrollView.delegate = self;
    [_scrollView addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(close)]];
    
    _qoynruAccountTF.delegate = self;
    _qoynruPasswordTF.delegate = self;
    _qoynruPasswordTF.returnKeyType = UIReturnKeyDone;
    [_qoynruAccountTF addTarget:self action:@selector(eogcsaioxTextField:) forControlEvents:UIControlEventEditingChanged];
    [_qoynruPasswordTF addTarget:self action:@selector(eogcsaioxTextField:) forControlEvents:UIControlEventEditingChanged];
    
    [self preferredStatusBarStyle];
    
    _qoynruLoginButton.userInteractionEnabled = NO;
//    _qoynruLoginButton.selected = YES;
//    _qoynruLoginButton.userInteractionEnabled = YES;
    
    _qoynruLoginTypeAButton.titleLabel.font = PINGFANG_M(20);
    _qoynruWayButton.selected = YES; // 默认情况下：手机号+验证码
    [self qoynruType];
    
    [self updateADFLanguage];
    UIButton *environmentButton = [UIButton buttonWithType:UIButtonTypeCustom];
    environmentButton.translatesAutoresizingMaskIntoConstraints = NO;
    [environmentButton addTarget:self action:@selector(environmentEntryTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:environmentButton];
    [NSLayoutConstraint activateConstraints:@[
        [environmentButton.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [environmentButton.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [environmentButton.widthAnchor constraintEqualToConstant:100],
        [environmentButton.heightAnchor constraintEqualToConstant:88]
    ]];
    // 导航栏即使透明也会拦截触摸，顶部入口同时放在导航栏中。
    UIButton *navigationEntry = [UIButton buttonWithType:UIButtonTypeCustom];
    navigationEntry.frame = CGRectMake(0, 0, 100, 44);
    navigationEntry.accessibilityLabel = @"环境设置入口";
    [navigationEntry addTarget:self action:@selector(environmentEntryTapped) forControlEvents:UIControlEventTouchUpInside];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithCustomView:navigationEntry];
}

- (void)environmentEntryTapped {
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    if (now - self.lastEnvironmentTapTime > 5.0) self.environmentTapCount = 0;
    self.lastEnvironmentTapTime = now;
    if (++self.environmentTapCount <= 10) return;
    self.environmentTapCount = 0;
    [self.view endEditing:YES];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"环境切换" message:@"请输入密码" preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.secureTextEntry = YES;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        if ([alert.textFields.firstObject.text isEqualToString:@"86chat"]) {
            [weakSelf showEnvironmentSelection];
        } else {
            [weakSelf.view makeToast:@"密码错误" duration:1.5 position:CSToastPositionCenter];
        }
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)showEnvironmentSelection {
    if (self.environmentOverlay) return;
    UIView *host = self.navigationController.view ?: self.view;
    UIView *overlay = [[UIView alloc] init];
    overlay.backgroundColor = [UIColor colorWithWhite:0 alpha:0.35];
    overlay.translatesAutoresizingMaskIntoConstraints = NO;
    [host addSubview:overlay];
    self.environmentOverlay = overlay;
    UIView *panel = [[UIView alloc] init];
    panel.backgroundColor = UIColor.systemBackgroundColor;
    panel.layer.cornerRadius = 18;
    panel.clipsToBounds = YES;
    panel.translatesAutoresizingMaskIntoConstraints = NO;
    [overlay addSubview:panel];
    UILabel *title = [[UILabel alloc] init];
    title.text = @"环境切换";
    title.font = [UIFont boldSystemFontOfSize:20];
    title.textAlignment = NSTextAlignmentCenter;
    NSMutableArray<UIButton *> *options = [NSMutableArray array];
    BOOL test = QXQUsesTestEnvironment(); // 2026-12-03 APP_SERVER_ADDRESS 可能已切到备用线路，不能按地址判断环境
    for (NSInteger i = 0; i < 2; i++) {
        UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
        NSString *name = i == 0 ? @"正式环境" : @"测试环境";
        [button setTitle:[@"○  " stringByAppendingString:name] forState:UIControlStateNormal];
        [button setTitle:[@"●  " stringByAppendingString:name] forState:UIControlStateSelected];
        [button setTitleColor:UIColor.labelColor forState:UIControlStateNormal];
        [button setTitleColor:[UIColor systemGreenColor] forState:UIControlStateSelected];
        button.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightMedium];
        button.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        button.tag = i;
        button.selected = (i == (test ? 1 : 0));
        button.accessibilityTraits = UIAccessibilityTraitButton | (button.selected ? UIAccessibilityTraitSelected : 0);
        [button.heightAnchor constraintEqualToConstant:52].active = YES;
        [button addTarget:self action:@selector(selectEnvironmentOption:) forControlEvents:UIControlEventTouchUpInside];
        [options addObject:button];
    }
    self.environmentOptions = options;
    UIButton *cancel = [UIButton buttonWithType:UIButtonTypeSystem];
    [cancel setTitle:@"取消" forState:UIControlStateNormal];
    [cancel addTarget:self action:@selector(dismissEnvironmentSelection) forControlEvents:UIControlEventTouchUpInside];
    UIButton *confirm = [UIButton buttonWithType:UIButtonTypeSystem];
    [confirm setTitle:@"确定" forState:UIControlStateNormal];
    [confirm addTarget:self action:@selector(confirmEnvironmentSelection) forControlEvents:UIControlEventTouchUpInside];
    UIStackView *actions = [[UIStackView alloc] initWithArrangedSubviews:@[cancel, confirm]];
    actions.distribution = UIStackViewDistributionFillEqually;
    [actions.heightAnchor constraintEqualToConstant:48].active = YES;
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[title, options[0], options[1], actions]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 8;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [panel addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [overlay.topAnchor constraintEqualToAnchor:host.topAnchor],
        [overlay.bottomAnchor constraintEqualToAnchor:host.bottomAnchor],
        [overlay.leadingAnchor constraintEqualToAnchor:host.leadingAnchor],
        [overlay.trailingAnchor constraintEqualToAnchor:host.trailingAnchor],
        [panel.centerXAnchor constraintEqualToAnchor:overlay.centerXAnchor],
        [panel.centerYAnchor constraintEqualToAnchor:overlay.centerYAnchor],
        [panel.widthAnchor constraintEqualToAnchor:overlay.widthAnchor multiplier:0.8],
        [panel.widthAnchor constraintLessThanOrEqualToConstant:360],
        [stack.topAnchor constraintEqualToAnchor:panel.topAnchor constant:24],
        [stack.bottomAnchor constraintEqualToAnchor:panel.bottomAnchor constant:-12],
        [stack.leadingAnchor constraintEqualToAnchor:panel.leadingAnchor constant:24],
        [stack.trailingAnchor constraintEqualToAnchor:panel.trailingAnchor constant:-24]
    ]];
    overlay.accessibilityViewIsModal = YES;
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, title);
}

- (void)selectEnvironmentOption:(UIButton *)sender {
    for (UIButton *option in self.environmentOptions) {
        option.selected = option == sender;
        option.accessibilityTraits = UIAccessibilityTraitButton | (option.selected ? UIAccessibilityTraitSelected : 0);
    }
}

- (void)dismissEnvironmentSelection {
    [self.environmentOverlay removeFromSuperview];
    self.environmentOverlay = nil;
    self.environmentOptions = nil;
}

- (void)confirmEnvironmentSelection {
    QXQSetTestEnvironment(self.environmentOptions[1].selected);
    [self dismissEnvironmentSelection];
}
- (void)updateADFLanguage {
    [_qoynruLoginTypeAButton setTitle:LLLLLL(@"Tel") forState:UIControlStateNormal];
    [_qoynruLoginTypeBButton setTitle:LLLLLL(@"E-mail") forState:UIControlStateNormal];
    
    [_qoynruForgetPswButton setTitle:[NSString stringWithFormat:@"%@?",LLLLLL(@"ForgotPassword")] forState:UIControlStateNormal];
    
    [_qoynruLoginButton setTitle:LLLLLL(@"SignIn") forState:UIControlStateNormal];
    
    [_qoynruWayButton setTitle:LLLLLL(@"PasswordLogin") forState:UIControlStateNormal];
    [_qoynruWayButton setTitle:LLLLLL(@"CodeLogin") forState:UIControlStateSelected];
    
    _qoynruNoAmountL.text = (_isChinese ? @"还没账户？" : @"No account? ");
    _qoynruGoRegisterL.text = (_isChinese ? @"去注册" : @"Sign up");
    
    [_qoynruCustomerBtn setTitle:LLLLLL(@"CustomerService") forState:UIControlStateNormal];
}

- (IBAction)eogcsaioxLogin:(UIButton *)sender {
    [self.view endEditing:YES];
//    _qoynruAccountTF.text = @"18508248863"; // +1 8147311174
//    _qoynruPasswordTF.text = @"123456";

    if ([self isValid]) {
        return;
    }
    MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:self.view animated:YES];
    hud.label.text = _isChinese ? @"登录中..." : @"Logging in...";
    [hud showAnimated:YES];
    
    ConnectionStatus status = [FootChatNetworkService.sharedInstance currentConnectionStatus];
    if (status >= 0) { // 说明进了客服的界面、证明该im已被连接、需要断开连接才能再次进行连接 3秒
        [FootChatNetworkService.sharedInstance disconnect:YES clearSession:NO];
        [[FootChatSocketService sharedInstance] disconnect:YES clearSession:NO];
        WS(weakself) // 链接客服后、立马进行账号登录、未到3秒、也不会奔溃  奇怪、、、
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakself login:hud];
        });
    }else {
        [self login:hud];
    }
}
- (void)login:(MBProgressHUD *)hud {
    WS(weakself)
    void(^errorBlock)(int errCode, NSString *message) = ^(int errCode, NSString *message) {
      dispatch_async(dispatch_get_main_queue(), ^{
          [hud hideAnimated:YES];
          // 2026-11-27 主凭据正确，但账号开启了双重验证：进入动态码页
          NSDictionary *challenge = AppService.sharedAppService.pendingAuthenticatorChallenge;
          if (errCode == 1201 && challenge) {
              AppService.sharedAppService.pendingAuthenticatorChallenge = nil;
              [weakself qxq_showAuthenticatorForChallenge:challenge];
              return;
          }
        
          NSString *text = @"";
          if (self->_isChinese) {
              text = message;
          }else {
              if ([message containsString:@"验证码错误"]) {
                  text = @"Verification code error";
              }else if ([message containsString:@"错误"]) {
                  text = @"Error...";
              }else if ([message containsString:@"封禁"]) {
                  text = @"The user is blocked...";
              }
              else {
                  text = @"Error...";
              }
          }
          [weakself.view makeToast:text duration:1.2 position:CSToastPositionCenter];
      });
    };
    void(^successBlock)(NSString *userId, NSString *token,NSString *websocketToken, BOOL newUser, NSString *resetCode) = ^(NSString *userId, NSString *token,NSString *websocketToken, BOOL newUser, NSString *resetCode) {
        [hud hideAnimated:YES];
//        [[NSUserDefaults standardUserDefaults] setObject:weakself.qoynruAccountTF.text forKey:@"savedName"];
        [[NSUserDefaults standardUserDefaults] setObject:token forKey:@"savedToken"];
        [[NSUserDefaults standardUserDefaults] setObject:userId forKey:@"savedUserId"];
        [[NSUserDefaults standardUserDefaults] setObject:websocketToken forKey:@"savedwebsocketToken"];
        [[NSUserDefaults standardUserDefaults] setInteger:self->_eogcsaioxType forKey:kLOGIN_TYPE]; // 登录方式 0 手机号码    1 邮箱
        [[NSUserDefaults standardUserDefaults] synchronize];
        
        // 用户资料和本地数据库准备完成后，由 enterMainVc 统一建立连接。
        
        // pushToken 在系统回调 deviceToken 之前（或用户关闭了通知）为 nil，直接放进字典字面量会闪退（Rustrak QXQ-IOS-1-6）。
        // 没有 token 时跳过：拿到 token 后 QXQPushTokenBinder registerDeviceToken: 会再绑定。
        NSString *qxqPushToken = [FootChatNetworkService sharedInstance].pushToken;
        if (qxqPushToken.length > 0) {
            [[AppService sharedAppService] userBindIos:@{@"deviceToken": qxqPushToken,@"topic":[[[NSBundle mainBundle] infoDictionary] objectForKey:@"CFBundleIdentifier"] ?: @""}
                                               success:^{
                
            } error:^(int errCode, NSString * _Nonnull message) {
                
            }];
        }

        
        [[AppService sharedAppService] getUserInfo:userId success:^(FootChatUserInfo * _Nonnull userInfo) {
            [[FootChatAppCache sharedAppCache] saveMyInfo:userInfo];
            // 切换数据库
            if([[WKDB sharedDB] needSwitchDB:userInfo.userId]) {
                [[WKDB sharedDB] switchDB:userInfo.userId];
                [[FootChatMessageStore sharedManager] setupDB];
                [[FootChatConversationStore sharedManager] setupDB];
                [[FootChatGroupStore sharedManager] setupDB];
                [[FootChatUserStore sharedManager] setupDB];
            }
            [FootChatNetworkService sharedInstance].userId = userId;
            [[FootChatUserStore sharedManager] insertOrUpdateUserInfo:userInfo];
            [[FootChatGroupService shared] loadAllGroups];
            [[FootChatUserService shared] loadAllFriend];
            
            
            LockStatus *lock = FootChatLockStatusManager.main.lockStatus;
            if (lock.status == 1) {
                [FootChatLockStatusManager.main reWriteLockInfo:@(0) ForKey:@"backgroundTime"];
                FootChatNumberVC *vc = FootChatNumberVC.new;
                vc.type = 5; // 5 跟 4一样的。只是有一点区别
                WS(weakself)
                [vc setPswBlock:^(NSString * _Nonnull psw) {
                    if ([psw isEqualToString:@"OK"]) {
                        [weakself enterMainVc];
                    }else if ([psw isEqualToString:@"ACCOUNT"]) { // 切换账号  这儿不会回调
                        
                    }else if ([psw isEqualToString:@"FORGET"]) { // 成功清除聊天数据  不会走这儿
                        
                    }
                }];
                [self.navigationController pushViewController:vc animated:NO];
            }else {
                [weakself enterMainVc];
            }
            [FootChatLockStatusManager.main getLockStatusData:^(BOOL isSuccess) {
            }]; // 获取安全锁相关配置
            
        } error:^(int errCode, NSString * _Nonnull message) {
        
        }];
                
    };
    
    self.qxqLoginSuccessBlock = successBlock;
    if (_eogcsaioxType == 0) { // 手机 -> 密码登录 and 通过手机号码获取验证码登录
        if (_qoynruWayButton.selected) { // 密码登录
            [[AppService sharedAppService] loginWithMobile:_qoynruAccountTF.text password:_qoynruPasswordTF.text area:_qoynruArea_name success:^(NSString *userId, NSString *token, NSString *websocketToken, BOOL newUser) {
                successBlock(userId, token, websocketToken, newUser, nil);
            } error:errorBlock];
        } else { // 手机->验证码登录
            [[AppService sharedAppService] loginWithMobile:_qoynruAccountTF.text verifyCode:_qoynruPasswordTF.text area:_qoynruArea_name success:successBlock error:errorBlock];
        }
    }else {
        if (_qoynruWayButton.selected) { // 邮箱->密码登录
        } else { // 邮箱->验证码登录
        }
        [AppService.sharedAppService loginWithEmail:_qoynruAccountTF.text pswCode:_qoynruPasswordTF.text type:(_qoynruWayButton.selected ? 0 : 1) success:successBlock error:errorBlock];
    }
}

// 2026-11-27 双重验证第二步。bindingRequired=YES 时先显示绑定二维码（管理员强制开启但用户还没绑定）。
- (void)qxq_showAuthenticatorForChallenge:(NSDictionary *)challenge {
    NSString *challengeToken = [challenge[@"challengeToken"] isKindOfClass:NSString.class] ? challenge[@"challengeToken"] : @"";
    if (challengeToken.length == 0) {
        [self.view makeToast:@"登录失败，请重试" duration:1.2 position:CSToastPositionCenter];
        return;
    }
    // 密码登录过期后可以用输入框里的账号密码重新取挑战；验证码登录的验证码第一步已用掉，只能回去重新获取
    BOOL passwordLogin = self.qoynruWayButton.selected;
    BOOL bindingRequired = [challenge[@"bindingRequired"] boolValue];
    FootChatAuthenticatorCodeVC *vc = [[FootChatAuthenticatorCodeVC alloc] init];
    vc.submitTitle = @"登录";
    vc.challengeToken = challengeToken;
    vc.expiresIn = [challenge[@"expiresIn"] integerValue];
    NSString *expireTip = passwordLogin ? @"" : @"过期后需返回重新获取验证码。";
    if (bindingRequired) {
        vc.pageTitle = @"绑定 Authenticator";
        vc.secret = [challenge[@"secret"] isKindOfClass:NSString.class] ? challenge[@"secret"] : nil;
        vc.otpauthUri = [challenge[@"otpauthUri"] isKindOfClass:NSString.class] ? challenge[@"otpauthUri"] : nil;
        vc.hintText = [@"本账号需要双重验证，请先绑定 Authenticator。" stringByAppendingString:expireTip];
    } else {
        vc.pageTitle = @"双重验证";
        vc.hintText = [@"请打开 Authenticator，输入本账号显示的 6 位动态码。" stringByAppendingString:expireTip];
    }
    WS(weakself)
    __weak FootChatAuthenticatorCodeVC *weakVC = vc;
    vc.submitHandler = ^(NSString *code, FootChatAuthenticatorSubmitDone done) {
        // 刷新后挑战会变，提交时读页面上当前的
        [[AppService sharedAppService] authenticatorVerifyLogin:weakVC.challengeToken code:code success:^(NSString *userId, NSString *token, NSString *websocketToken) {
            done(YES, nil);
            [weakself qxq_finishLoginFromAuthenticator:userId token:token websocketToken:websocketToken];
        } error:^(int errCode, NSString *message) {
            if (errCode == 1202) { // 挑战过期、已用过或策略变了：页面进入过期状态，由用户刷新或返回
                done(NO, nil);
                [weakVC markExpired];
                return;
            }
            done(NO, [FootChatAuthenticatorCodeVC messageForErrorCode:errCode message:message]);
        }];
    };
    if (passwordLogin) {
        vc.refreshHandler = ^(void (^completion)(NSDictionary *, NSString *)) {
            [weakself qxq_refreshAuthenticatorChallenge:completion];
        };
    }
    [self.navigationController pushViewController:vc animated:YES];
}

/// 动态码验证通过（或刷新时发现已不需要验证）后，关闭动态码页、走原登录成功流程。
- (void)qxq_finishLoginFromAuthenticator:(NSString *)userId token:(NSString *)token websocketToken:(NSString *)websocketToken {
    void (^success)(NSString *, NSString *, NSString *, BOOL, NSString *) = self.qxqLoginSuccessBlock;
    self.qxqLoginSuccessBlock = nil;
    [self.navigationController popToViewController:self animated:NO];
    if (success) success(userId, token, websocketToken, NO, nil);
}

/// 密码登录的挑战过期：用输入框里的账号密码重新登录一次，拿新挑战（不新建页面）。
- (void)qxq_refreshAuthenticatorChallenge:(void (^)(NSDictionary *challenge, NSString *errorMessage))completion {
    WS(weakself)
    void (^errorBlock)(int, NSString *) = ^(int errCode, NSString *message) {
        NSDictionary *challenge = AppService.sharedAppService.pendingAuthenticatorChallenge;
        AppService.sharedAppService.pendingAuthenticatorChallenge = nil;
        if (errCode == 1201 && challenge) {
            completion(challenge, nil);
        } else {
            completion(nil, message.length ? message : @"刷新失败，请返回重新登录");
        }
    };
    void (^directSuccess)(NSString *, NSString *, NSString *) = ^(NSString *userId, NSString *token, NSString *websocketToken) {
        // 期间管理员关闭了双重验证，直接登录成功
        completion(nil, nil);
        [weakself qxq_finishLoginFromAuthenticator:userId token:token websocketToken:websocketToken];
    };
    if (_eogcsaioxType == 0) {
        [[AppService sharedAppService] loginWithMobile:_qoynruAccountTF.text password:_qoynruPasswordTF.text area:_qoynruArea_name success:^(NSString *userId, NSString *token, NSString *websocketToken, BOOL newUser) {
            directSuccess(userId, token, websocketToken);
        } error:errorBlock];
    } else {
        [AppService.sharedAppService loginWithEmail:_qoynruAccountTF.text pswCode:_qoynruPasswordTF.text type:0 success:^(NSString *userId, NSString *token, NSString *websocketToken, BOOL newUser, NSString *resetCode) {
            directSuccess(userId, token, websocketToken);
        } error:errorBlock];
    }
}

- (void)enterMainVc {
    NSString *userId = [[NSUserDefaults standardUserDefaults] stringForKey:@"savedUserId"];
    NSString *savedwebsocketToken = [[NSUserDefaults standardUserDefaults] stringForKey:@"savedwebsocketToken"];
    //需要注意token跟clientId是强依赖的，一定要调用getClientId获取到clientId，然后用这个clientId获取token，这样connect才能成功，如果随便使用一个clientId获取到的token将无法链接成功。
//    [[FootChatNetworkService sharedInstance] connect:userId token:token];
    [[FootChatSocketService sharedInstance] connect:userId token:savedwebsocketToken];
    
    NSInteger isClear = [NSUserDefaults.standardUserDefaults integerForKey:UNString(@"isEnableClear%@", userId)];
    if (isClear == 100) {
        [FootChatIMService.sharedWFCIMService clearAllMessages:YES];
        // 清除聊天会话后、将该值设置为0
        [NSUserDefaults.standardUserDefaults setInteger:0 forKey:UNString(@"isEnableClear%@", userId)];
        [NSUserDefaults.standardUserDefaults synchronize];
    }
    
    [[NSNotificationCenter defaultCenter] postNotificationName:QXQAuthenticationDidCompleteNotification object:nil];
}



// 发送验证码
- (IBAction)eogcsaioxSendCode:(UIButton *)sender {
    [self.view endEditing:YES];
    _qoynruPasswordTF.text = @"";
    if (_eogcsaioxType == 0) { // 手机
        [CommonHelper.main sendArea:_qoynruArea_name phone:_qoynruAccountTF.text button:sender];
    }else {
        [CommonHelper.main sendEmailCode:_qoynruAccountTF.text button:sender];
    }
}

- (IBAction)pswOrCodeLogin:(UIButton *)sender {
    [self.view endEditing:YES];
    sender.selected = !sender.selected;
    _qoynruPasswordTF.text = @"";
    [self qoynruType];
}
- (IBAction)loginType:(UIButton *)sender {
    [self.view endEditing:YES];
    if (_eogcsaioxType == sender.tag) {
        return;
    }
    _eogcsaioxType = sender.tag;
    _qoynruAccountTF.text = @"";
    _qoynruPasswordTF.text = @"";
    
    self.qoynruLoginTypeAButton.selected = (sender.tag == 0);
    self.qoynruLoginTypeBButton.selected = (sender.tag == 1);
    _qoynruLoginTypeBgView.image = IMAGENAME((UNString(@"LoginType%ld", _eogcsaioxType)));
    [self qoynruType];
}
- (void)qoynruType {
    if (!_qoynruWayButton.selected) { // _qoynruWayButton.selected 是反的     YES 代表当前是密码登录  而非验证码登录
        _qoynruPasswordTF.secureTextEntry = NO;
        _qoynruPasswordTF.placeholder = LLLLLL(@"VerificationCode");
        _qoynruPasswordTF.keyboardType = UIKeyboardTypeNumberPad;
        _qoynruSendcodeButton.hidden = NO;
        _qoynruAasswordImgView.image = IMAGENAME(@"eogcsaioxCode2");
        _qoynruPasswordLabel.text = LLLLLL(@"Code");
        _qoynruForgetPswButton.hidden = YES;
        
        [_qoynruSendcodeButton setTitle:LLLLLL(@"ObtainCode") forState:UIControlStateNormal];
        [_qoynruSendcodeButton setTitleColor:MAINCOLOR forState:UIControlStateNormal];
        _qoynruEyeBtn.hidden = YES;
    }else { // 密码登录
        _qoynruPasswordTF.secureTextEntry = !_qoynruEyeBtn.selected;
        _qoynruPasswordTF.placeholder = LLLLLL(@"Password");
        _qoynruPasswordTF.keyboardType = UIKeyboardTypeDefault;
        _qoynruSendcodeButton.hidden = YES;
        _qoynruAasswordImgView.image = IMAGENAME(@"eogcsaioxPsw");
        _qoynruPasswordLabel.text = LLLLLL(@"Password");
        _qoynruForgetPswButton.hidden = NO;
        _qoynruEyeBtn.hidden = NO;
    }
    
    if (_eogcsaioxType == 0) { // 手机
        _qoynruAccountLabel.text = LLLLLL(@"MobileNumber");
        _qoynruAreaView.hidden = NO;
        _qoynruAreaViewWidth.constant = _area_view_width;
        _qoynruAccountTF.placeholder = LLLLLL(@"MobileNumber");
        _qoynruAccountTF.keyboardType = UIKeyboardTypeNumberPad;
        _qoynruAreaLabel.text = _qoynruArea_name;
        _qoynruAccountImgView.image = IMAGENAME(@"phoneIcon");
        self.qoynruLoginTypeAButton.titleLabel.font = PINGFANG_M(20);
        self.qoynruLoginTypeBButton.titleLabel.font = PINGFANG_R(15);
    }else { // 邮箱
        _qoynruAccountLabel.text = LLLLLL(@"Email");
        _qoynruAreaView.hidden = YES;
        _qoynruAreaViewWidth.constant = 0.0;
        _qoynruAccountTF.placeholder = LLLLLL(@"Email");
        _qoynruAccountTF.keyboardType = UIKeyboardTypeEmailAddress;
        _qoynruAreaLabel.text = @"";
        _qoynruAccountImgView.image = IMAGENAME(@"eogcsaioxEmail");
        self.qoynruLoginTypeAButton.titleLabel.font = PINGFANG_R(15);
        self.qoynruLoginTypeBButton.titleLabel.font = PINGFANG_M(20);
    }
}
- (IBAction)eye:(UIButton *)sender {
    [self.view endEditing:YES];
    sender.selected = !sender.selected;
    _qoynruPasswordTF.secureTextEntry = !sender.selected;
}

- (IBAction)registerForgetPsw:(UIButton *)sender {
    [self.view endEditing:YES];
    if (sender.tag == 0) {
        FootChatRegisterVC *vc = FootChatRegisterVC.new;
        [self.navigationController pushViewController:vc animated:YES];
        return;
    }
    FootChatRetrievePswdVC *vc = FootChatRetrievePswdVC.new;
    [self.navigationController pushViewController:vc animated:YES];
}

// 手机号码的区号
- (IBAction)phoneArea:(UIButton *)sender {
    [self.view endEditing:YES];
    FootChatAreacodeVC *vc = FootChatAreacodeVC.new;
    vc.hidesBottomBarWhenPushed = YES;
    vc.deleagete = self;
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)returnCountryName:(NSString *)countryName code:(NSString *)code {
    _qoynruAccountTF.text = @"";
    _qoynruArea_name = UNString(@"+%@", code);
    _qoynruAreaLabel.text = _qoynruArea_name;
    
    CGSize size = [FootChatUIKitUtilities getTextDrawingSize:_qoynruArea_name font:[UIFont pingFangSCWithWeight:FontWeightStyleMedium size:15.0] constrainedSize:CGSizeMake(WIDTH, 8000)];
    _area_view_width = size.width + 27.0;
    _qoynruAreaViewWidth.constant = _area_view_width;
}


- (BOOL)isValid {
    if (_qoynruAccountTF.text.length <= 0) {
        [SVProgressHUD showErrorWithStatus:_qoynruAccountTF.placeholder];
        [SVProgressHUD dismissWithDelay:1.0];
        return YES;
    }
//    if (![_qoynruAccountTF.text checkPhoneNum]) {
//        [SVProgressHUD showErrorWithStatus:@"手机号码格式有误"];
//        [SVProgressHUD dismissWithDelay:1.0];
//        return YES;
//    }
    if (_qoynruPasswordTF.text.length < 4) {
        [SVProgressHUD showErrorWithStatus:_qoynruPasswordTF.placeholder];
        [SVProgressHUD dismissWithDelay:1.0];
        return YES;
    }
//    if (![_eogcsaioxqoynruPasswordTF.text checkPassword]) {
//        [SVProgressHUD showErrorWithStatus:@"请输入6-16位数字、字母组合"];
//        [SVProgressHUD dismissWithDelay:1.0];
//        return YES;
//    }
    return NO;
}


- (void)eogcsaioxTextField:(UITextField *)textField {
    BOOL account = (_eogcsaioxType == 0 ? _qoynruAccountTF.text.length >= 6 : _qoynruAccountTF.text.length >= 6);
    BOOL pswd = (!_qoynruWayButton.selected ? _qoynruPasswordTF.text.length >= 4 : _qoynruPasswordTF.text.length >= 6);
    if (account && pswd) {
        if (_qoynruLoginButton.userInteractionEnabled) {
            return;
        }
        _qoynruLoginButton.userInteractionEnabled = YES;
        [_qoynruLoginButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
        [_qoynruLoginButton setBackgroundImage:IMAGENAME(@"eogcsaioxBtnS")  forState:UIControlStateNormal];
    }else {
        if (!_qoynruLoginButton.userInteractionEnabled) {
            return;
        }
        _qoynruLoginButton.userInteractionEnabled = NO;
        [_qoynruLoginButton setTitleColor:MAINCOLOR forState:UIControlStateNormal];
        [_qoynruLoginButton setBackgroundImage:IMAGENAME(@"eogcsaioxBtnN")  forState:UIControlStateNormal];
    }
}

- (BOOL)textField:(UITextField *)textField shouldChangeCharactersInRange:(NSRange)range replacementString:(NSString *)string {
    NSInteger length = textField.text.length - range.length + string.length;
    if (_qoynruAccountTF == textField) {
        if (_eogcsaioxType == 0) {
            if ([_qoynruArea_name isEqualToString:@"+86"]) {
                return (length <= 11);
            }
            return (length <= 15);
        }
        return (length <= 50);
    }
    if (_qoynruPasswordTF == textField) {
        if (!_qoynruWayButton.selected) { // 密码登录
            return (length <= 6);
        }
        return (length <= 16);
    }
    return YES;
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [self.view endEditing:YES];
    return YES;
}

- (void)scrollViewWillBeginDragging:(UIScrollView *)scrollView {
    [self.view endEditing:true];
}

- (void)eogcsaioxClose {
    [self.view endEditing:true];
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)close {
    [self.view endEditing:true];
}



// 客服
- (IBAction)customerService:(UIButton *)sender {
    ConnectionStatus status = [FootChatNetworkService.sharedInstance currentConnectionStatus];
    if (status >= 0) { // 已连接
        [self enterMessageVC];
        return;
    }
    
    NSString *userId = [KeyChainTool readData:@"kCustomerService_UserId"];
    
    MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:self.view animated:YES];
    hud.label.text = LLLLLL(@"Loading");
    [hud showAnimated:YES];
    
    NSMutableDictionary *params = NSMutableDictionary.new;
    params[@"clientId"] = FootChatSocketService.sharedInstance.getClientId;
    params[@"platform"] = @(Platform_iOS);
    
    if (userId.length > 0) {
        params[@"userId"] = userId; // 0cgqmws2k
    }
    params[@"deviceUId"] = [KeyChainTool readData:kUUIDStringValue];
    params[@"deviceType"] = UIDevice.currentDevice.name;
    WS(weakself)
    [AppService.sharedAppService requestUrl:@"/register_temp" params:params success:^(NSDictionary * _Nonnull dict) {
        [hud hideAnimated:YES];
        NSDictionary *resultDic = dict[@"result"];
        NSString *userId = resultDic[@"userId"];
        NSString *token = resultDic[@"token"];
        if (userId.length > 0 && token.length > 0) {
            [KeyChainTool saveData:userId withIdentifier:@"kCustomerService_UserId"];
            
            [FootChatNetworkService.sharedInstance connect:userId token:token];
            [weakself enterMessageVC];
        }
    } error:^(int errCode, NSString * _Nonnull message) {
        [hud hideAnimated:YES];
    }];
}
- (void)enterMessageVC {
    FootChatMessageVC *mvc = FootChatMessageVC.new;
    mvc.hidesBottomBarWhenPushed = YES;
    mvc.conversation = [FootChatConversation conversationWithType:Single_Type target:@"customer_service" line:0];
    [self.navigationController pushViewController:mvc animated:YES];
}


- (void)dealloc {
    NSLog(@"%@ --- dealloc",NSStringFromClass(self.class));
}

@end
