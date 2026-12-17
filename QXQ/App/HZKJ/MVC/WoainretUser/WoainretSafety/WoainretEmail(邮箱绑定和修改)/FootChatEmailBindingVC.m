//
//  FootChatEmailBindingVC.m
//  WUHOIBDK
//
//  Created by Ruby on 1/24/24.
//

#import "FootChatEmailBindingVC.h"

@interface FootChatEmailBindingVC ()<UITextFieldDelegate>

@property (weak, nonatomic) IBOutlet UIView *aBgView;
@property (weak, nonatomic) IBOutlet UIView *bBgView;

@property (weak, nonatomic) IBOutlet UITextField *emailTF;
@property (weak, nonatomic) IBOutlet UITextField *qoynruCodeTF;

@property (weak, nonatomic) IBOutlet UIButton *qoynruSendcodeButton;

@property (weak, nonatomic) IBOutlet UIButton *okButton;

@end

@implementation FootChatEmailBindingVC

- (void)viewDidLoad {
    [super viewDidLoad];
    _aBgView.layer.cornerRadius = 10.0;
    _bBgView.layer.cornerRadius = 10.0;
    _okButton.layer.cornerRadius = 12.0;
    _okButton.userInteractionEnabled = NO;
    
    _qoynruCodeTF.delegate = self;
    _emailTF.delegate = self;
    [_qoynruCodeTF addTarget:self action:@selector(textField:) forControlEvents:UIControlEventEditingChanged];
    [_emailTF addTarget:self action:@selector(textField:) forControlEvents:UIControlEventEditingChanged];
    
    [self updateADFLanguage];
    // 2026-11-11 上次发送的验证码还没到 60 秒：接着倒计时，按钮不可点
    [CommonHelper.main resumeCodeCountdownForKey:[self qxq_codeCountdownKey] button:_qoynruSendcodeButton];
}
- (void)updateADFLanguage {
    self.navigationItem.title = LLLLLL(@"SetEmail");
    
    _emailTF.placeholder = LLLLLL(@"E-mail");
    _qoynruCodeTF.placeholder = LLLLLL(@"VerificationCode");
    [_qoynruSendcodeButton setTitle:LLLLLL(@"ObtainCode") forState:UIControlStateNormal];
    [_okButton setTitle:LLLLLL(@"Binding") forState:UIControlStateNormal];
}

- (IBAction)ok:(UIButton *)sender {
    [self.view endEditing:YES];
    if (_emailTF.text.length <= 0) {
        [SVProgressHUD showErrorWithStatus:_emailTF.placeholder];
        [SVProgressHUD dismissWithDelay:1.0];
        return ;
    }
    if (_qoynruCodeTF.text.length <= 0) {
        [SVProgressHUD showErrorWithStatus:_qoynruCodeTF.placeholder];
        [SVProgressHUD dismissWithDelay:1.0];
        return ;
    }
    MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:self.view animated:YES];
    hud.label.text = LLLLLL(@"OperationInProgress");
    [hud showAnimated:YES];
    
    WS(weakself)
    [AppService.sharedAppService userbindEmail:@{@"email":_emailTF.text, @"code":_qoynruCodeTF.text} success:^ {
        [hud hideAnimated:YES];
        [weakself.view makeToast:LLLLLL(@"SuccessfulOperation") duration:1.0 position:CSToastPositionCenter];
        
        [NSNotificationCenter.defaultCenter postNotificationName:kMODITY_MOBILE_EMAIL_NOTI object:@{@"email":weakself.emailTF.text}];
        
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            for (UIViewController *vc in self.navigationController.viewControllers) {
                if ([vc isKindOfClass:NSClassFromString(@"FootChatSafetyVC")]) {
                    [weakself.navigationController popToViewController:vc animated:YES];
                    break;
                }
            }
        });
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

- (IBAction)send:(UIButton *)sender {
    [self.view endEditing:YES];
    NSString *email = [_emailTF.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (email.length <= 0) {
        [SVProgressHUD showErrorWithStatus:_emailTF.placeholder];
        [SVProgressHUD dismissWithDelay:1.0];
        return ;
    }
    // 2026-11-11 上次发送的验证码还没到 60 秒：不再发送（退出页面再进来也有效）
    NSString *codeKey = [self qxq_codeCountdownKey];
    if ([CommonHelper.main codeCountdownRemainingForKey:codeKey] > 0) {
        [CommonHelper.main resumeCodeCountdownForKey:codeKey button:sender];
        return;
    }
    WS(weakself)
    sender.userInteractionEnabled = NO;
    [SVProgressHUD show];
    // 2026-11-11 先查邮箱是否已被使用，已被使用直接提示，不发验证码。
    // 原来直接发验证码，输入正确验证码点绑定后才提示"邮箱已被使用"。
    [AppService.sharedAppService checkEmailExists:email success:^(BOOL exists) {
        if (exists) {
            [SVProgressHUD dismiss];
            sender.userInteractionEnabled = YES;
            NSString *text = [CommonHelper.main isChinese] ? @"该邮箱已被使用，请更换其他邮箱" : @"This email is already in use. Please use another one.";
            [weakself.view makeToast:text duration:1.5 position:CSToastPositionCenter];
            return;
        }
        [weakself qxq_sendBindEmailCode:email button:sender codeKey:codeKey];
    } error:^(int errCode, NSString * _Nonnull message) {
        // 查询失败（网络错误、返回格式不对等）：不发验证码，提示后可重试
        [SVProgressHUD dismiss];
        sender.userInteractionEnabled = YES;
        NSString *text = nil;
        if ([CommonHelper.main isChinese]) {
            text = message.length ? message : @"网络异常，请稍后重试";
        } else {
            text = @"Network error, please try again later.";
        }
        [weakself.view makeToast:text duration:1.0 position:CSToastPositionCenter];
    }];
}

// 邮箱未被使用后才发送验证码
- (void)qxq_sendBindEmailCode:(NSString *)email button:(UIButton *)sender codeKey:(NSString *)codeKey {
    WS(weakself)
    [AppService.sharedAppService sendEmailCodeWithScene:@{@"email":email,@"scene":@"2"}
                                                success:^{
        sender.userInteractionEnabled = NO;
        [SVProgressHUD showSuccessWithStatus:LLLLLL(@"SentSuccessfully")];
        [SVProgressHUD dismissWithDelay:1.0];
        [CommonHelper.main startCodeCountdownForKey:codeKey button:sender];
        weakself.qoynruCodeTF.text = @"";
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

// 2026-11-11 验证码倒计时 key（跨页面保留，见 CommonHelper startCodeCountdownForKey:）
- (NSString *)qxq_codeCountdownKey {
    return @"scene2_email";
}

- (void)textField:(UITextField *)textField {
    if (_emailTF.text.length >= 6 && _qoynruCodeTF.text.length >= 4) {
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
    if (_emailTF == textField) {
        return (length <= 50);
    }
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

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

@end
