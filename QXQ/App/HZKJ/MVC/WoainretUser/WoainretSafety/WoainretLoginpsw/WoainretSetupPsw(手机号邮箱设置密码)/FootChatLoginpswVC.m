//
//  FootChatLoginpswVC.m
//  WUHOIBDK
//
//  Created by Ruby on 11/15/23.
//  Copyright © 2023 WildFireChat. All rights reserved.
//

#import "FootChatLoginpswVC.h"


@interface FootChatLoginpswVC ()<UITextFieldDelegate>
{
    NSInteger _login_type; // 登录方式 0 手机号码    1 邮箱
    BOOL _isSendCode;
}
@property (weak, nonatomic) IBOutlet UILabel *phoneLabel;

@property (weak, nonatomic) IBOutlet UIView *aBgView;

@property (weak, nonatomic) IBOutlet UITextField *qoynruCodeTF;

@property (weak, nonatomic) IBOutlet UIButton *qoynruSendcodeButton;
@property (weak, nonatomic) IBOutlet UIButton *okButton;

@property (nonatomic, strong) FootChatUserInfo *userInfo;


@property (weak, nonatomic) IBOutlet UILabel *yanMingL;


@end

@implementation FootChatLoginpswVC


- (void)viewDidLoad {
    [super viewDidLoad];
    
    self.userInfo = [[FootChatAppCache sharedAppCache] getMyInfo];
    // 登录方式 0 手机号码    1 邮箱
    _login_type = [[NSUserDefaults standardUserDefaults] integerForKey:kLOGIN_TYPE];
    if (_login_type == 0) {
        NSArray *phones = [_userInfo.mobile componentsSeparatedByString:@" "];
        NSString *mobile = phones.lastObject;
        NSMutableString *star = NSMutableString.new;
        for (NSInteger i = 0; i < mobile.length-7; i ++) {
            [star appendString:@"*"];
        }
        _phoneLabel.text = [NSString stringWithFormat:@"%@ %@",self.userInfo.area, [mobile stringByReplacingCharactersInRange:NSMakeRange(3, mobile.length - 7) withString:UNString(@" %@ ", star)]];
    }else {
        NSArray *emails = [_userInfo.email componentsSeparatedByString:@"@"];
//        _phoneLabel.text = UNString(@"******@%@", emails.lastObject);
        NSString *emailFront = emails.firstObject; // 类似于->Loooooo
        if (emailFront.length <= 4) {
            if (emailFront.length <= 2) {
                _phoneLabel.text = _userInfo.email;
            }else {
                _phoneLabel.text = [NSString stringWithFormat:@"%@**%@@%@",[emailFront substringToIndex:1], [emailFront substringFromIndex:(emailFront.length-1)], emails.lastObject];
            }
        }else {
            _phoneLabel.text = [NSString stringWithFormat:@"%@****%@@%@",[emailFront substringToIndex:2], [emailFront substringFromIndex:(emailFront.length-2)], emails.lastObject];
        }
    }

    _isSendCode = NO;
    _aBgView.layer.cornerRadius = 10.0;
    _okButton.layer.cornerRadius = 12.0;
    _okButton.userInteractionEnabled = false;
    
    _qoynruCodeTF.delegate = self;
    [_qoynruCodeTF addTarget:self action:@selector(textField:) forControlEvents:UIControlEventEditingChanged];
    
    [self updateADFLanguage];
    // 2026-11-11 上次发送的验证码还没到 60 秒：接着倒计时，按钮不可点
    [CommonHelper.main resumeCodeCountdownForKey:[self qxq_codeCountdownKey] button:_qoynruSendcodeButton];
}

// 2026-11-11 验证码倒计时 key：同一场景（scene）的手机/邮箱验证码共用一个 60 秒倒计时，
// 退出页面再进来（或修改密码/设置密码两个页面之间切换）仍然有效。
- (NSString *)qxq_codeCountdownKey {
    return (_login_type == 0 ? @"scene1_mobile" : @"scene1_email");
}
- (void)updateADFLanguage {
    self.navigationItem.title = LLLLLL(@"SetPassword");
    if ([CommonHelper.main isChinese]) {
        _yanMingL.text = @"为了账户安全，我们需要验证身份";
    }else {
        _yanMingL.text = @"For account security, we need to verify your identity.";
    }
    _qoynruCodeTF.placeholder = LLLLLL(@"VerificationCode");
    [_qoynruSendcodeButton setTitle:LLLLLL(@"ObtainCode") forState:UIControlStateNormal];
    [_okButton setTitle:LLLLLL(@"Next") forState:UIControlStateNormal];
}


- (IBAction)ok:(UIButton *)sender {
    [self.view endEditing:YES];
    if (_qoynruCodeTF.text.length <= 0) {
        [SVProgressHUD showErrorWithStatus:_qoynruCodeTF.placeholder];
        [SVProgressHUD dismissWithDelay:1.0];
        return ;
    }
    
    MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:self.view animated:YES];
    hud.label.text = LLLLLL(@"InValidation");
    [hud showAnimated:YES];
    
    NSString *url = @"";
    NSDictionary *params = @{};
    if (_login_type == 0) {
        url = @"/validMobileCode";
        params = @{@"area":self.userInfo.area, @"mobile":self.userInfo.mobile, @"code":_qoynruCodeTF.text};
    }else {
        url = @"/validEmailCode";
        params = @{@"email":_userInfo.email, @"code":_qoynruCodeTF.text};
    }
    WS(weakself)
    [AppService.sharedAppService requestUrl:url params:params success:^(NSDictionary * _Nonnull dict) {
        [hud hideAnimated:YES];
        
        FootChatLoginpswOkVC *vc = FootChatLoginpswOkVC.new;
        vc.code = dict[@"result"];
        [weakself.navigationController pushViewController:vc animated:YES];
    } error:^(int errCode, NSString * _Nonnull message) {
        [hud hideAnimated:YES];
        NSString *text = @"";
        if ([CommonHelper.main isChinese]) {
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
        [self.view makeToast:text duration:1.0 position:CSToastPositionCenter];
    }];
}


//- (IBAction)sendCode:(UIButton *)sender {
//    [self.view endEditing:YES];
//    NSString *url = @"";
//    NSDictionary *params = @{};
//    if (_login_type == 0) {
//        url = @"/sendMobileCode";
//        params = @{@"area":_userInfo.area, @"mobile":_userInfo.mobile,@"opt":@"1"};
//    }else {
//        url = @"/sendEmailCode";
//        params = @{@"email":_userInfo.email,@"opt":@"1"};
//    }
//    WS(weakself)
//    sender.userInteractionEnabled = NO;
//    [SVProgressHUD show];
//    [AppService.sharedAppService requestUrl:url params:params success:^(NSDictionary * _Nonnull dict) {
//        [SVProgressHUD dismiss];
//        sender.userInteractionEnabled = NO;
//        [SVProgressHUD showSuccessWithStatus:LLLLLL(@"SentSuccessfully")];
//        [SVProgressHUD dismissWithDelay:1.0];
//        [CommonHelper.main handleTimer:sender];
//    } error:^(int errCode, NSString * _Nonnull message) {
//        [SVProgressHUD dismiss];
//        sender.userInteractionEnabled = YES;
//        NSString *text = @"";
//        if ([CommonHelper.main isChinese]) {
//            text = message;
//        }else {
//            if ([message containsString:@"失败"]) {
//                text = @"Failure...";
//            }else if ([message containsString:@"错误"]) {
//                text = @"Error...";
//            }else {
//                text = @"Error...";
//            }
//        }
//        [self.view makeToast:text duration:1.0 position:CSToastPositionCenter];
//    }];
//    _qoynruCodeTF.text = @"";
//}

- (IBAction)sendCode:(UIButton *)sender {
    [self.view endEditing:YES];
    // 2026-11-11 倒计时未结束不允许再发（防止按钮状态被其他代码改回可点）
    // 先取好 key：请求返回前退出页面（self 已释放）也能记下倒计时
    NSString *codeKey = [self qxq_codeCountdownKey];
    if ([CommonHelper.main codeCountdownRemainingForKey:codeKey] > 0) {
        [CommonHelper.main resumeCodeCountdownForKey:codeKey button:sender];
        return;
    }
    NSString *url = @"";
    NSDictionary *params = @{};
    
    WS(weakself)
    sender.userInteractionEnabled = NO;
    [SVProgressHUD show];

    //手机号
    if (_login_type == 0) {
        [AppService.sharedAppService sendMobileCodeWithScene:@{@"scene":@"1"}
                                                     success:^{
            [SVProgressHUD dismiss];
            sender.userInteractionEnabled = NO;
            [SVProgressHUD showSuccessWithStatus:LLLLLL(@"SentSuccessfully")];
            [SVProgressHUD dismissWithDelay:1.0];
            [CommonHelper.main startCodeCountdownForKey:codeKey button:sender];
        } error:^(int errCode, NSString * _Nonnull message) {
            [SVProgressHUD dismiss];
            sender.userInteractionEnabled = YES;
            NSString *text = @"";
            if ([CommonHelper.main isChinese]) {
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
            [weakself.view makeToast:text duration:1.0 position:CSToastPositionCenter];
        }];
        
    }else {
        [AppService.sharedAppService sendEmailCodeWithScene:@{@"scene":@"1"}
                                                    success:^{
            [SVProgressHUD dismiss];
            sender.userInteractionEnabled = NO;
            [SVProgressHUD showSuccessWithStatus:LLLLLL(@"SentSuccessfully")];
            [SVProgressHUD dismissWithDelay:1.0];
            [CommonHelper.main startCodeCountdownForKey:codeKey button:sender];
        } error:^(int errCode, NSString * _Nonnull message) {
            [SVProgressHUD dismiss];
            sender.userInteractionEnabled = YES;
            NSString *text = @"";
            if ([CommonHelper.main isChinese]) {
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
            [weakself.view makeToast:text duration:1.0 position:CSToastPositionCenter];
        }];
    }
    _qoynruCodeTF.text = @"";
}


- (void)textField:(UITextField *)textField {
    if (_qoynruCodeTF.text.length >= 4) {
        if (_okButton.userInteractionEnabled) {
            return;
        }
        _okButton.userInteractionEnabled = YES;
        _okButton.backgroundColor = MAINCOLOR;
    }else {
        if (!_okButton.userInteractionEnabled) {
            return;
        }
        _okButton.userInteractionEnabled = NO;
        _okButton.backgroundColor = RGBA(0xD5D6DA);
    }
}

- (BOOL)textField:(UITextField *)textField shouldChangeCharactersInRange:(NSRange)range replacementString:(NSString *)string {
    NSInteger length = textField.text.length - range.length + string.length;
    if (_qoynruCodeTF == textField) {
        return (length <= 6);
    }
    return YES;
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [self.view endEditing:YES];
    return YES;
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self.view endEditing:YES];
}

@end












@interface FootChatLoginpswOkVC ()<UITextFieldDelegate>

@property (weak, nonatomic) IBOutlet UIView *aBgView;
@property (weak, nonatomic) IBOutlet UIView *bBgView;

@property (weak, nonatomic) IBOutlet UITextField *newsPswTF;
@property (weak, nonatomic) IBOutlet UITextField *newsPswATF;

@property (weak, nonatomic) IBOutlet UIButton *okButton;

@property (nonatomic, strong) FootChatUserInfo *userInfo;

@end


@implementation FootChatLoginpswOkVC

- (void)viewDidLoad {
    [super viewDidLoad];
    _aBgView.layer.cornerRadius = 10.0;
    _bBgView.layer.cornerRadius = 10.0;
    _okButton.layer.cornerRadius = 12.0;
    _okButton.userInteractionEnabled = false;
    
    _newsPswTF.delegate = self;
    _newsPswATF.delegate = self;
    [_newsPswTF addTarget:self action:@selector(textField:) forControlEvents:UIControlEventEditingChanged];
    [_newsPswATF addTarget:self action:@selector(textField:) forControlEvents:UIControlEventEditingChanged];
    
    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    self.userInfo = [[FootChatAppCache sharedAppCache] getMyInfo];
    [self updateADFLanguage];
}
- (void)updateADFLanguage {
    self.navigationItem.title = LLLLLL(@"SetLoginPassword");
    
    _newsPswTF.placeholder = LLLLLL(@"EnterLoginPassword");
    _newsPswATF.placeholder = LLLLLL(@"ModityLoginPassword");
    [_okButton setTitle:LLLLLL(@"Submit") forState:UIControlStateNormal];
}

- (IBAction)ok:(UIButton *)sender {
    [self.view endEditing:YES];
    if (_newsPswTF.text.length <= 0) {
        [SVProgressHUD showErrorWithStatus:_newsPswTF.placeholder];
        [SVProgressHUD dismissWithDelay:1.0];
        return ;
    }
    if (_newsPswATF.text.length <= 0) {
        [SVProgressHUD showErrorWithStatus:_newsPswATF.placeholder];
        [SVProgressHUD dismissWithDelay:1.0];
        return ;
    }
    if (![_newsPswTF.text isEqualToString:_newsPswATF.text]) {
        [SVProgressHUD showErrorWithStatus:LLLLLL(@"TheTwoPasswordsDoNotMatch")];
        [SVProgressHUD dismissWithDelay:1.0];
        return ;
    }
    
    MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:self.view animated:YES];
    hud.label.text = LLLLLL(@"OperationInProgress");
    [hud showAnimated:YES];
    
    // 登录方式 0 手机号码    1 邮箱
    NSInteger login_type = [[NSUserDefaults standardUserDefaults] integerForKey:kLOGIN_TYPE];
    if (login_type == 0) {
        NSMutableDictionary *params = NSMutableDictionary.new;
        params[@"area"] = self.userInfo.area;
        params[@"mobile"] = self.userInfo.mobile;
        params[@"code"] = _code;
        params[@"password"] = _newsPswTF.text;

        WS(weakself)
        [AppService.sharedAppService requestUrl:@"/reset" params:params success:^(NSDictionary * _Nonnull dict) {
            [hud hideAnimated:YES];
            [[NSUserDefaults standardUserDefaults] setInteger:1 forKey:@"kHasPassword"];
            [[NSUserDefaults standardUserDefaults] synchronize];
            
            [NSNotificationCenter.defaultCenter postNotificationName:kMODITY_MOBILE_EMAIL_NOTI object:@{@"loginPsw":@(1)}];
            for (UIViewController *vc in self.navigationController.viewControllers) {
                if ([vc isKindOfClass:NSClassFromString(@"FootChatSafetyVC")]) {
                    [weakself.navigationController popToViewController:vc animated:YES];
                    break;
                }
            }
        } error:^(int errCode, NSString * _Nonnull message) {
            [hud hideAnimated:YES];
            NSString *text = @"";
            if ([CommonHelper.main isChinese]) {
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
            [self.view makeToast:text duration:1.0 position:CSToastPositionCenter];
        }];
    } else {
        NSMutableDictionary *params = NSMutableDictionary.new;
        params[@"email"] = self.userInfo.email;
        params[@"code"] = _code;
        params[@"password"] = _newsPswTF.text;
        
        WS(weakself)
        [AppService.sharedAppService requestUrl:@"/resetWithEmail" params:params success:^(NSDictionary * _Nonnull dict) {
            [hud hideAnimated:YES];
            [[NSUserDefaults standardUserDefaults] setInteger:1 forKey:@"kHasPassword"];
            [[NSUserDefaults standardUserDefaults] synchronize];
            
            [NSNotificationCenter.defaultCenter postNotificationName:kMODITY_MOBILE_EMAIL_NOTI object:@{@"loginPsw":@(1)}];
            for (UIViewController *vc in self.navigationController.viewControllers) {
                if ([vc isKindOfClass:NSClassFromString(@"FootChatSafetyVC")]) {
                    [weakself.navigationController popToViewController:vc animated:YES];
                    break;
                }
            }
        } error:^(int errCode, NSString * _Nonnull message) {
            [hud hideAnimated:YES];
            NSString *text = @"";
            if ([CommonHelper.main isChinese]) {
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
            [self.view makeToast:text duration:1.0 position:CSToastPositionCenter];
        }];
    }
}

- (void)textField:(UITextField *)textField {
    if (_newsPswTF.text.length >= 6 && _newsPswATF.text.length >= 6) {
        if (_okButton.userInteractionEnabled) {
            return;
        }
        _okButton.userInteractionEnabled = YES;
        _okButton.backgroundColor = MAINCOLOR;
    }else {
        if (!_okButton.userInteractionEnabled) {
            return;
        }
        _okButton.userInteractionEnabled = NO;
        _okButton.backgroundColor = RGBA(0xD5D6DA);
    }
}

- (BOOL)textField:(UITextField *)textField shouldChangeCharactersInRange:(NSRange)range replacementString:(NSString *)string {
    NSInteger length = textField.text.length - range.length + string.length;
    if (_newsPswTF == textField || _newsPswATF == textField) {
        return (length <= 16);
    }
    return YES;
}


- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [self.view endEditing:YES];
    return YES;
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self.view endEditing:YES];
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}
@end
