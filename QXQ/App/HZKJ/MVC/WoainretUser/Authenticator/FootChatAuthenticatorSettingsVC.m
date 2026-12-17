//
//  FootChatAuthenticatorSettingsVC.m
//  WildFireChat
//

#import "FootChatAuthenticatorSettingsVC.h"
#import "FootChatAuthenticatorCodeVC.h"

@interface FootChatAuthenticatorSettingsVC ()
@property (nonatomic, strong) UISwitch *enableSwitch;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UIButton *bindButton;
@property (nonatomic, assign) BOOL loaded;
@property (nonatomic, assign) BOOL enabled;
@property (nonatomic, assign) BOOL bound;
@property (nonatomic, assign) BOOL forced;
@property (nonatomic, assign) BOOL configOff;
@end

@implementation FootChatAuthenticatorSettingsVC

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.96 green:0.96 blue:0.97 alpha:1.0];
    self.navigationItem.title = @"双重验证";
    [self setupUI];
    [self render];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.navigationController.navigationBar.hidden = NO;
    [self reloadSettings];
}

#pragma mark - UI

- (void)setupUI {
    UIView *card = [[UIView alloc] init];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.backgroundColor = UIColor.whiteColor;
    [self.view addSubview:card];

    UILabel *titleLabel = [[UILabel alloc] init];
    titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    titleLabel.text = @"Authenticator 双重验证";
    titleLabel.font = [UIFont fontWithName:@"PingFangSC-Medium" size:14] ?: [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    [card addSubview:titleLabel];

    self.enableSwitch = [[UISwitch alloc] init];
    self.enableSwitch.translatesAutoresizingMaskIntoConstraints = NO;
    [self.enableSwitch addTarget:self action:@selector(switchChanged) forControlEvents:UIControlEventValueChanged];
    [card addSubview:self.enableSwitch];

    self.statusLabel = [[UILabel alloc] init];
    self.statusLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.statusLabel.numberOfLines = 0;
    self.statusLabel.font = [UIFont systemFontOfSize:13];
    self.statusLabel.textColor = [UIColor colorWithWhite:0.45 alpha:1.0];
    [self.view addSubview:self.statusLabel];

    self.bindButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.bindButton.translatesAutoresizingMaskIntoConstraints = NO;
    self.bindButton.backgroundColor = UIColor.whiteColor;
    self.bindButton.titleLabel.font = [UIFont systemFontOfSize:15];
    [self.bindButton addTarget:self action:@selector(bindTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.bindButton];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [card.topAnchor constraintEqualToAnchor:safe.topAnchor constant:12],
        [card.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [card.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [card.heightAnchor constraintEqualToConstant:56],
        [titleLabel.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:20],
        [titleLabel.centerYAnchor constraintEqualToAnchor:card.centerYAnchor],
        [self.enableSwitch.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-20],
        [self.enableSwitch.centerYAnchor constraintEqualToAnchor:card.centerYAnchor],
        [self.statusLabel.topAnchor constraintEqualToAnchor:card.bottomAnchor constant:10],
        [self.statusLabel.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:20],
        [self.statusLabel.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-20],
        [self.bindButton.topAnchor constraintEqualToAnchor:self.statusLabel.bottomAnchor constant:20],
        [self.bindButton.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.bindButton.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.bindButton.heightAnchor constraintEqualToConstant:52],
    ]];
}

- (void)render {
    self.enableSwitch.on = self.enabled;
    // 全局暂停、管理员强制、还没加载到状态时都不能操作开关
    self.enableSwitch.enabled = self.loaded && !self.configOff && !self.forced;

    NSString *status;
    if (!self.loaded) {
        status = @"正在获取状态…";
    } else if (self.configOff) {
        status = @"管理员已暂停双重验证，暂时无法设置。";
    } else if (self.forced) {
        status = self.bound ? @"管理员要求开启双重验证，不能自行关闭。登录时需要输入 Authenticator 动态码。"
                            : @"管理员要求开启双重验证，不能自行关闭。请立即绑定，否则下次登录时需要先绑定。";
    } else if (self.enabled) {
        status = self.bound ? @"已开启。登录时除了密码或验证码，还需要输入 Authenticator 动态码。"
                            : @"已开启但还没有绑定，请立即绑定，否则下次登录时需要先绑定。";
    } else {
        status = @"开启后，登录时除了密码或验证码，还需要输入 Authenticator 动态码。请先安装 Google Authenticator 或 Microsoft Authenticator。\n开启后请使用最新版本 App 登录，旧版本将无法登录。";
    }
    self.statusLabel.text = status;

    // 已开启时提供换绑；开启但未绑定（如管理员重置）时提供立即绑定
    BOOL showBind = self.loaded && !self.configOff && self.enabled;
    self.bindButton.hidden = !showBind;
    [self.bindButton setTitle:(self.bound ? @"更换验证器" : @"立即绑定") forState:UIControlStateNormal];
}
#pragma mark - Data

static NSString *FootChatAuthString(id value) {
    return [value isKindOfClass:NSString.class] ? value : @"";
}

- (void)applySettings:(NSDictionary *)result {
    self.loaded = YES;
    self.enabled = [result[@"enabled"] boolValue];
    self.bound = [result[@"bound"] boolValue];
    self.forced = [result[@"forced"] boolValue];
    self.configOff = [result[@"configOff"] boolValue];
    [self render];
}

- (void)reloadSettings {
    __weak typeof(self) weakSelf = self;
    [[AppService sharedAppService] authenticatorSettings:^(NSDictionary *result) {
        [weakSelf applySettings:result];
    } error:^(int errCode, NSString *message) {
        if (weakSelf.loaded) return; // 已有状态时保留，不覆盖
        weakSelf.statusLabel.text = [NSString stringWithFormat:@"获取状态失败：%@",
                                     [FootChatAuthenticatorCodeVC messageForErrorCode:errCode message:message]];
    }];
}

- (void)showError:(NSString *)message {
    [SVProgressHUD showErrorWithStatus:message];
    [SVProgressHUD dismissWithDelay:2.0];
}

- (void)finishWithMessage:(NSString *)message result:(NSDictionary *)result {
    [self applySettings:result];
    [self.navigationController popToViewController:self animated:YES];
    [SVProgressHUD showSuccessWithStatus:message];
    [SVProgressHUD dismissWithDelay:1.5];
}

#pragma mark - Actions

- (void)switchChanged {
    BOOL wantOn = self.enableSwitch.on;
    // 开关以服务端状态为准，操作完成后再刷新
    self.enableSwitch.on = self.enabled;
    if (wantOn && !self.enabled) {
        [self startBindingWithOldCode:self.bound];
    } else if (!wantOn && self.enabled) {
        [self startDisable];
    }
}

- (void)bindTapped {
    [self startBindingWithOldCode:self.bound];
}

/// 开启或换绑。已有绑定时必须先验证当前动态码，再生成新二维码。
- (void)startBindingWithOldCode:(BOOL)needOldCode {
    __weak typeof(self) weakSelf = self;
    if (needOldCode) {
        FootChatAuthenticatorCodeVC *vc = [[FootChatAuthenticatorCodeVC alloc] init];
        vc.pageTitle = @"验证当前动态码";
        vc.hintText = @"更换验证器前，请输入当前 Authenticator 显示的 6 位动态码。手机丢失或验证器已删除时，请联系客服重置。";
        vc.submitTitle = @"下一步";
        vc.submitHandler = ^(NSString *code, FootChatAuthenticatorSubmitDone done) {
            [[AppService sharedAppService] authenticatorPrepareBinding:code success:^(NSDictionary *result) {
                done(YES, nil);
                [weakSelf showBindingPage:result rebind:YES];
            } error:^(int errCode, NSString *message) {
                done(NO, [FootChatAuthenticatorCodeVC messageForErrorCode:errCode message:message]);
            }];
        };
        [self.navigationController pushViewController:vc animated:YES];
        return;
    }
    [SVProgressHUD show];
    [[AppService sharedAppService] authenticatorPrepareBinding:nil success:^(NSDictionary *result) {
        [SVProgressHUD dismiss];
        [weakSelf showBindingPage:result rebind:NO];
    } error:^(int errCode, NSString *message) {
        [SVProgressHUD dismiss];
        [weakSelf showError:[FootChatAuthenticatorCodeVC messageForErrorCode:errCode message:message]];
        [weakSelf reloadSettings];
    }];
}

/// rebind=YES 表示换绑（生成二维码前验证过当前动态码）。
- (void)showBindingPage:(NSDictionary *)challenge rebind:(BOOL)rebind {
    NSString *challengeToken = FootChatAuthString(challenge[@"challengeToken"]);
    NSString *secret = FootChatAuthString(challenge[@"secret"]);
    if (challengeToken.length == 0 || secret.length == 0) {
        [self.navigationController popToViewController:self animated:YES];
        [self showError:@"获取绑定二维码失败，请重试"];
        return;
    }
    __weak typeof(self) weakSelf = self;
    FootChatAuthenticatorCodeVC *vc = [[FootChatAuthenticatorCodeVC alloc] init];
    __weak FootChatAuthenticatorCodeVC *weakVC = vc;
    vc.pageTitle = @"绑定 Authenticator";
    vc.challengeToken = challengeToken;
    vc.expiresIn = [challenge[@"expiresIn"] integerValue];
    vc.secret = secret;
    vc.otpauthUri = FootChatAuthString(challenge[@"otpauthUri"]);
    vc.hintText = @"添加完成后输入 Authenticator 新显示的动态码。";
    vc.submitTitle = @"完成绑定";
    vc.submitHandler = ^(NSString *code, FootChatAuthenticatorSubmitDone done) {
        // 刷新后挑战会变，提交时读页面上当前的
        [[AppService sharedAppService] authenticatorConfirmBinding:weakVC.challengeToken code:code success:^(NSDictionary *result) {
            done(YES, nil);
            [weakSelf finishWithMessage:@"绑定成功，双重验证已开启" result:result];
        } error:^(int errCode, NSString *message) {
            if (errCode == 1202) { // 挑战过期或状态已变：页面进入过期状态，由用户刷新
                done(NO, nil);
                [weakVC markExpired];
                return;
            }
            done(NO, [FootChatAuthenticatorCodeVC messageForErrorCode:errCode message:message]);
        }];
    };
    vc.refreshHandler = ^(void (^completion)(NSDictionary *, NSString *)) {
        if (rebind) {
            // 换绑要先验证当前动态码才能生成新二维码，回到上一步重新输入（上一个码已用过，不能重复用）
            completion(nil, nil);
            [weakVC.navigationController popViewControllerAnimated:YES];
            [weakSelf showError:@"请重新输入当前 Authenticator 的动态码"];
            return;
        }
        [[AppService sharedAppService] authenticatorPrepareBinding:nil success:^(NSDictionary *result) {
            completion(result, nil);
        } error:^(int errCode, NSString *message) {
            completion(nil, [FootChatAuthenticatorCodeVC messageForErrorCode:errCode message:message]);
            if (errCode == 403) [weakSelf reloadSettings]; // 管理员暂停等，状态变了
        }];
    };
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)startDisable {
    __weak typeof(self) weakSelf = self;
    FootChatAuthenticatorCodeVC *vc = [[FootChatAuthenticatorCodeVC alloc] init];
    vc.pageTitle = @"关闭双重验证";
    vc.hintText = @"请输入 Authenticator 显示的 6 位动态码。关闭后绑定会被清除，请同时在 Authenticator 中删除本账号的条目，以后再开启需要重新扫码。";
    vc.submitTitle = @"关闭";
    vc.submitHandler = ^(NSString *code, FootChatAuthenticatorSubmitDone done) {
        [[AppService sharedAppService] authenticatorDisable:code success:^(NSDictionary *result) {
            done(YES, nil);
            [weakSelf finishWithMessage:@"已关闭双重验证" result:result];
        } error:^(int errCode, NSString *message) {
            done(NO, [FootChatAuthenticatorCodeVC messageForErrorCode:errCode message:message]);
        }];
    };
    [self.navigationController pushViewController:vc animated:YES];
}

@end
