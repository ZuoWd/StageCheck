//
//  FootChatAuthenticatorCodeVC.m
//  WildFireChat
//

#import "FootChatAuthenticatorCodeVC.h"
#import <CoreImage/CoreImage.h>
#import "MBProgressHUD.h"

static UIImage *FootChatAuthenticatorQRImage(NSString *text, CGFloat side) {
    NSData *data = [text dataUsingEncoding:NSUTF8StringEncoding];
    if (data.length == 0) return nil;
    CIFilter *filter = [CIFilter filterWithName:@"CIQRCodeGenerator"];
    [filter setValue:data forKey:@"inputMessage"];
    [filter setValue:@"M" forKey:@"inputCorrectionLevel"];
    CIImage *image = filter.outputImage;
    if (!image || image.extent.size.width <= 0) return nil;
    CGFloat scale = side * UIScreen.mainScreen.scale / image.extent.size.width;
    CIImage *scaled = [image imageByApplyingTransform:CGAffineTransformMakeScale(scale, scale)];
    CGImageRef cgImage = [[CIContext contextWithOptions:nil] createCGImage:scaled fromRect:scaled.extent];
    if (!cgImage) return nil;
    UIImage *result = [UIImage imageWithCGImage:cgImage scale:UIScreen.mainScreen.scale orientation:UIImageOrientationUp];
    CGImageRelease(cgImage);
    return result;
}

@interface FootChatAuthenticatorCodeVC () <UITextFieldDelegate>
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIStackView *stackView;
@property (nonatomic, strong) UITextField *codeField;
@property (nonatomic, strong) UIButton *submitButton;
@property (nonatomic, assign) BOOL submitting;
// 2026-11-27 过期刷新
@property (nonatomic, strong) UIImageView *qrView;
@property (nonatomic, strong) UILabel *secretLabel;
@property (nonatomic, strong) UILabel *expireLabel;
@property (nonatomic, strong) UIButton *refreshButton;
@property (nonatomic, strong) NSTimer *countdownTimer;
@property (nonatomic, strong) NSDate *deadline;
@property (nonatomic, assign) BOOL expired;
@property (nonatomic, assign) BOOL refreshing;
@end

@implementation FootChatAuthenticatorCodeVC

- (void)dealloc {
    [_countdownTimer invalidate];
}

+ (NSString *)messageForErrorCode:(int)errCode message:(NSString *)message {
    switch (errCode) {
        case 1203: return @"动态码错误或已使用，请等 Authenticator 显示新的动态码后再试";
        case 1202: return @"验证已失效，请重新操作";
        case 429:  return @"尝试次数过多，请 5 分钟后再试";
        case 503:  return @"双重验证服务暂不可用，请稍后再试";
        case -1:   return @"网络错误，请检查网络后重试";
        default:   return message.length ? message : @"操作失败，请稍后再试";
    }
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.96 green:0.96 blue:0.97 alpha:1.0];
    self.navigationItem.title = self.pageTitle.length ? self.pageTitle : @"双重验证";
    [self setupUI];
    [self startCountdown];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    // 页面被移出导航栈后停止倒计时（push 到下一页时不停，返回后还要继续算）
    if (!self.navigationController) {
        [self.countdownTimer invalidate];
        self.countdownTimer = nil;
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.navigationController.navigationBar.hidden = NO;
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (self.secret.length == 0) {
        [self.codeField becomeFirstResponder];
    }
}

#pragma mark - UI

- (UILabel *)labelWithText:(NSString *)text font:(UIFont *)font color:(UIColor *)color {
    UILabel *label = [[UILabel alloc] init];
    label.text = text;
    label.font = font;
    label.textColor = color;
    label.numberOfLines = 0;
    return label;
}

- (UIButton *)buttonWithTitle:(NSString *)title filled:(BOOL)filled action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setTitle:title forState:UIControlStateNormal];
    button.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
    button.layer.cornerRadius = 8;
    if (filled) {
        button.backgroundColor = [UIColor colorWithRed:0.20 green:0.62 blue:0.36 alpha:1.0];
        [button setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    } else {
        button.backgroundColor = UIColor.whiteColor;
        button.layer.borderWidth = 1;
        button.layer.borderColor = [UIColor colorWithWhite:0.85 alpha:1.0].CGColor;
        [button setTitleColor:[UIColor colorWithWhite:0.2 alpha:1.0] forState:UIControlStateNormal];
    }
    [button.heightAnchor constraintEqualToConstant:46].active = YES;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (void)setupUI {
    self.scrollView = [[UIScrollView alloc] init];
    self.scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    self.scrollView.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    self.scrollView.alwaysBounceVertical = YES;
    [self.view addSubview:self.scrollView];

    self.stackView = [[UIStackView alloc] init];
    self.stackView.translatesAutoresizingMaskIntoConstraints = NO;
    self.stackView.axis = UILayoutConstraintAxisVertical;
    self.stackView.spacing = 14;
    [self.scrollView addSubview:self.stackView];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.scrollView.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [self.scrollView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.scrollView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.scrollView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [self.stackView.topAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.topAnchor constant:20],
        [self.stackView.bottomAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.bottomAnchor constant:-30],
        [self.stackView.leadingAnchor constraintEqualToAnchor:self.scrollView.frameLayoutGuide.leadingAnchor constant:20],
        [self.stackView.trailingAnchor constraintEqualToAnchor:self.scrollView.frameLayoutGuide.trailingAnchor constant:-20],
    ]];

    if (self.secret.length > 0) {
        [self setupBindingSection];
    }
    [self setupCodeSection];

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self.view action:@selector(endEditing:)];
    tap.cancelsTouchesInView = NO;
    [self.view addGestureRecognizer:tap];
}
- (void)setupBindingSection {
    UIColor *dark = [UIColor colorWithWhite:0.15 alpha:1.0];
    UIColor *gray = [UIColor colorWithWhite:0.45 alpha:1.0];
    [self.stackView addArrangedSubview:[self labelWithText:@"第 1 步：在 Authenticator 中添加本账号"
                                                      font:[UIFont systemFontOfSize:16 weight:UIFontWeightSemibold] color:dark]];
    [self.stackView addArrangedSubview:[self labelWithText:@"可用 Google Authenticator、Microsoft Authenticator 等应用。用另一台设备扫描下方二维码；如果 Authenticator 装在本机，点“在 Authenticator 中添加”或复制密钥手动添加。"
                                                      font:[UIFont systemFontOfSize:14] color:gray]];

    self.qrView = [[UIImageView alloc] init];
    self.qrView.contentMode = UIViewContentModeScaleAspectFit;
    self.qrView.backgroundColor = UIColor.whiteColor;
    self.qrView.layer.magnificationFilter = kCAFilterNearest;
    [self.qrView.heightAnchor constraintEqualToConstant:200].active = YES;
    [self.stackView addArrangedSubview:self.qrView];

    self.secretLabel = [self labelWithText:@"" font:[UIFont monospacedDigitSystemFontOfSize:15 weight:UIFontWeightRegular] color:dark];
    self.secretLabel.textAlignment = NSTextAlignmentCenter;
    [self.stackView addArrangedSubview:self.secretLabel];
    [self updateBindingContent];

    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[
        [self buttonWithTitle:@"复制密钥" filled:NO action:@selector(copySecret)],
        [self buttonWithTitle:@"在 Authenticator 中添加" filled:NO action:@selector(openAuthenticator)],
    ]];
    row.spacing = 12;
    row.distribution = UIStackViewDistributionFillEqually;
    [self.stackView addArrangedSubview:row];

    UIView *gap = [[UIView alloc] init];
    [gap.heightAnchor constraintEqualToConstant:10].active = YES;
    [self.stackView addArrangedSubview:gap];
    [self.stackView addArrangedSubview:[self labelWithText:@"第 2 步：输入 Authenticator 显示的 6 位动态码"
                                                      font:[UIFont systemFontOfSize:16 weight:UIFontWeightSemibold] color:dark]];
}

- (void)setupCodeSection {
    if (self.hintText.length) {
        [self.stackView addArrangedSubview:[self labelWithText:self.hintText font:[UIFont systemFontOfSize:14]
                                                         color:[UIColor colorWithWhite:0.45 alpha:1.0]]];
    }
    self.codeField = [[UITextField alloc] init];
    self.codeField.placeholder = @"6 位动态码";
    self.codeField.keyboardType = UIKeyboardTypeNumberPad;
    self.codeField.textAlignment = NSTextAlignmentCenter;
    self.codeField.font = [UIFont monospacedDigitSystemFontOfSize:24 weight:UIFontWeightMedium];
    self.codeField.backgroundColor = UIColor.whiteColor;
    self.codeField.layer.cornerRadius = 8;
    self.codeField.delegate = self;
    [self.codeField.heightAnchor constraintEqualToConstant:52].active = YES;
    [self.codeField addTarget:self action:@selector(codeChanged) forControlEvents:UIControlEventEditingChanged];
    [self.stackView addArrangedSubview:self.codeField];

    self.submitButton = [self buttonWithTitle:(self.submitTitle.length ? self.submitTitle : @"确定") filled:YES action:@selector(submit)];
    [self.stackView addArrangedSubview:self.submitButton];

    // 有效期倒计时；过期后显示刷新按钮
    // 倒计时用橙色，最后 60 秒和过期后用红色
    self.expireLabel = [self labelWithText:@"" font:[UIFont systemFontOfSize:14 weight:UIFontWeightMedium] color:UIColor.systemOrangeColor];
    self.expireLabel.textAlignment = NSTextAlignmentCenter;
    [self.stackView addArrangedSubview:self.expireLabel];
    self.refreshButton = [self buttonWithTitle:@"刷新" filled:NO action:@selector(refreshTapped)];
    self.refreshButton.hidden = YES;
    [self.stackView addArrangedSubview:self.refreshButton];
    [self codeChanged];
}

/// 二维码图片和密钥文字跟着 secret/otpauthUri 走，刷新后重新生成
- (void)updateBindingContent {
    if (!self.qrView) return;
    UIImage *qr = self.otpauthUri.length ? FootChatAuthenticatorQRImage(self.otpauthUri, 200) : nil;
    self.qrView.image = qr;
    self.qrView.hidden = (qr == nil);
    self.qrView.alpha = 1.0;
    // 密钥每 4 位加一个空格方便手动输入，复制时用原值
    NSMutableString *grouped = [NSMutableString string];
    for (NSUInteger i = 0; i < self.secret.length; i += 4) {
        if (grouped.length) [grouped appendString:@" "];
        [grouped appendString:[self.secret substringWithRange:NSMakeRange(i, MIN(4, self.secret.length - i))]];
    }
    self.secretLabel.text = [NSString stringWithFormat:@"密钥：%@", grouped];
    self.secretLabel.alpha = 1.0;
}

#pragma mark - 过期与刷新（2026-11-27）

- (void)startCountdown {
    [self.countdownTimer invalidate];
    self.countdownTimer = nil;
    self.expired = NO;
    self.refreshButton.hidden = YES;
    if (self.expiresIn <= 0) {
        self.deadline = nil;
        self.expireLabel.hidden = YES;
        [self codeChanged];
        return;
    }
    // 用截止时间而不是递减计数，App 进后台再回来也准
    self.deadline = [NSDate dateWithTimeIntervalSinceNow:self.expiresIn];
    self.expireLabel.hidden = NO;
    __weak typeof(self) weakSelf = self;
    self.countdownTimer = [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *timer) {
        [weakSelf tick];
    }];
    [self tick];
}

- (void)tick {
    NSInteger remain = (NSInteger)ceil([self.deadline timeIntervalSinceNow]);
    if (remain <= 0) {
        [self markExpired];
        return;
    }
    self.expireLabel.textColor = remain <= 60 ? UIColor.systemRedColor : UIColor.systemOrangeColor;
    self.expireLabel.text = [NSString stringWithFormat:@"%@有效期剩余 %ld:%02ld",
                             self.secret.length ? @"二维码" : @"", (long)(remain / 60), (long)(remain % 60)];
    [self codeChanged];
}

- (void)markExpired {
    [self.countdownTimer invalidate];
    self.countdownTimer = nil;
    self.expired = YES;
    self.codeField.text = @"";
    [self.view endEditing:YES];
    self.qrView.alpha = 0.15;
    self.secretLabel.alpha = 0.3;
    self.expireLabel.hidden = NO;
    self.expireLabel.textColor = UIColor.systemRedColor;
    self.expireLabel.text = self.secret.length ? @"二维码已过期，请刷新后重新扫描" : @"验证已过期";
    [self.refreshButton setTitle:(self.refreshHandler ? (self.secret.length ? @"刷新二维码" : @"重新获取") : @"返回重新操作")
                        forState:UIControlStateNormal];
    self.refreshButton.hidden = NO;
    [self codeChanged];
}

- (void)refreshTapped {
    if (self.refreshing) return;
    if (!self.refreshHandler) {
        [self.navigationController popViewControllerAnimated:YES];
        return;
    }
    self.refreshing = YES;
    MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:self.view animated:YES];
    __weak typeof(self) weakSelf = self;
    self.refreshHandler(^(NSDictionary *challenge, NSString *errorMessage) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [hud hideAnimated:YES];
            weakSelf.refreshing = NO;
            if (challenge) {
                [weakSelf applyChallenge:challenge];
            } else if (errorMessage.length) {
                [SVProgressHUD showErrorWithStatus:errorMessage];
                [SVProgressHUD dismissWithDelay:2.0];
            }
        });
    });
}

- (void)applyChallenge:(NSDictionary *)challenge {
    NSString *token = [challenge[@"challengeToken"] isKindOfClass:NSString.class] ? challenge[@"challengeToken"] : nil;
    if (token.length == 0) {
        [SVProgressHUD showErrorWithStatus:@"刷新失败，请重试"];
        [SVProgressHUD dismissWithDelay:2.0];
        return;
    }
    self.challengeToken = token;
    if (self.qrView) { // 绑定页才换密钥；已绑定账号的登录挑战不带 secret
        NSString *secret = [challenge[@"secret"] isKindOfClass:NSString.class] ? challenge[@"secret"] : nil;
        if (secret.length) {
            self.secret = secret;
            self.otpauthUri = [challenge[@"otpauthUri"] isKindOfClass:NSString.class] ? challenge[@"otpauthUri"] : nil;
        }
        [self updateBindingContent];
    }
    self.expiresIn = [challenge[@"expiresIn"] integerValue];
    [self startCountdown];
    [SVProgressHUD showSuccessWithStatus:(self.qrView ? @"已刷新，请重新扫描二维码" : @"已刷新")];
    [SVProgressHUD dismissWithDelay:1.2];
}

#pragma mark - Actions

- (void)copySecret {
    if (self.secret.length == 0) return;
    if (self.expired) { [self showExpiredTip]; return; }
    // 只留在本机剪贴板，2 分钟后自动失效
    [UIPasteboard.generalPasteboard setItems:@[@{@"public.utf8-plain-text": self.secret}]
                                     options:@{UIPasteboardOptionLocalOnly: @YES,
                                               UIPasteboardOptionExpirationDate: [NSDate dateWithTimeIntervalSinceNow:120]}];
    [SVProgressHUD showSuccessWithStatus:@"已复制，2 分钟内有效"];
    [SVProgressHUD dismissWithDelay:1.2];
}

- (void)showExpiredTip {
    [SVProgressHUD showErrorWithStatus:@"二维码已过期，请先刷新"];
    [SVProgressHUD dismissWithDelay:1.5];
}

- (void)openAuthenticator {
    if (self.expired) { [self showExpiredTip]; return; }
    NSURL *url = self.otpauthUri.length ? [NSURL URLWithString:self.otpauthUri] : nil;
    if (!url) {
        [self copySecret];
        return;
    }
    [UIApplication.sharedApplication openURL:url options:@{} completionHandler:^(BOOL success) {
        if (!success) {
            [SVProgressHUD showErrorWithStatus:@"没有找到 Authenticator，请先安装，或复制密钥手动添加"];
            [SVProgressHUD dismissWithDelay:2.0];
        }
    }];
}

- (NSString *)currentCode {
    NSCharacterSet *nonDigits = NSCharacterSet.decimalDigitCharacterSet.invertedSet;
    return [[self.codeField.text componentsSeparatedByCharactersInSet:nonDigits] componentsJoinedByString:@""];
}

- (void)codeChanged {
    BOOL ready = self.currentCode.length == 6 && !self.submitting && !self.expired;
    self.codeField.enabled = !self.expired;
    self.submitButton.enabled = ready;
    self.submitButton.alpha = ready ? 1.0 : 0.5;
}

- (BOOL)textField:(UITextField *)textField shouldChangeCharactersInRange:(NSRange)range replacementString:(NSString *)string {
    NSString *text = [textField.text stringByReplacingCharactersInRange:range withString:string];
    return text.length <= 6 || string.length == 0;
}

- (void)submit {
    NSString *code = self.currentCode;
    // 后端对格式不对的动态码返回通用 500，这里先拦住
    if (code.length != 6 || self.submitting || self.expired || !self.submitHandler) return;
    self.submitting = YES;
    [self codeChanged];
    [self.view endEditing:YES];
    MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:self.view animated:YES];
    __weak typeof(self) weakSelf = self;
    self.submitHandler(code, ^(BOOL success, NSString *errorMessage) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [hud hideAnimated:YES];
            weakSelf.submitting = NO;
            // 动态码只能用一次，成功或失败都清空（例如换绑时从下一页返回，不能再提交同一个码）
            weakSelf.codeField.text = @"";
            if (!success) {
                if (errorMessage.length) {
                    [SVProgressHUD showErrorWithStatus:errorMessage];
                    [SVProgressHUD dismissWithDelay:2.0];
                }
            }
            [weakSelf codeChanged];
        });
    });
}

@end
