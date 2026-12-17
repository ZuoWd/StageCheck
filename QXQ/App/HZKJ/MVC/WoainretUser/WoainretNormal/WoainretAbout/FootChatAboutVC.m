//
//  FootChatAboutVC.m
//  WUHOIBDK
//
//  Created by Ruby on 11/24/23.
//  Copyright © 2023 WildFireChat. All rights reserved.
//

#import "FootChatAboutVC.h"

#import "FootChatWebviewVC.h"
#import "FootChatProtocolVC.h"

@interface FootChatAboutVC ()

@property (weak, nonatomic) IBOutlet UIImageView *logoView;
@property (weak, nonatomic) IBOutlet UILabel *nameLabel;
@property (weak, nonatomic) IBOutlet UILabel *versionLabel;

@property (weak, nonatomic) IBOutlet UILabel *waxiouvJCGXL;
@property (weak, nonatomic) IBOutlet UILabel *waxiouvYHFWXYL;
@property (weak, nonatomic) IBOutlet UILabel *waxiouvYSZCL;
@property (weak, nonatomic) IBOutlet UILabel *waxiouvFLSML;

@property (weak, nonatomic) IBOutlet UILabel *waxiouvGWL;
@property (weak, nonatomic) IBOutlet UILabel *waxiouvSYBZL;
@property (weak, nonatomic) IBOutlet UILabel *waxiouvYJFKL;
@property (weak, nonatomic) IBOutlet UILabel *waxiouvSJQLL;

@property (weak, nonatomic) IBOutlet UILabel *waxiouvWebsiteL;
// 2026-11-12 清除缓存一行右侧的缓存大小
@property (nonatomic, strong) UILabel *qxqCacheSizeLabel;

@end

@implementation FootChatAboutVC

- (void)viewDidLoad {
    [super viewDidLoad];
    
    _logoView.layer.cornerRadius = 20.0;
    
    [self updateADFLanguage];
    [self submitUpgradeLinks];
    // 2026-12-09 官网地址原来只在启动/检查更新时保存，进关于页时可能还没存上，一直显示内置默认地址。进页面时再拉一次。
    __weak typeof(self) weakSelf = self;
    [CommonHelper.main refreshWebsiteLinks:^{
        [weakSelf submitUpgradeLinks];
    }];
    [self qxq_refreshCacheSize];
    
    _versionLabel.text = UNString(@"V%@", VersionNUM);
}


// 2026-11-12 "清除缓存"一行右侧显示可清理的缓存大小（与"官网"一行右侧文字同样样式，放在箭头左边）。
- (void)qxq_setupCacheSizeLabel {
    if (self.qxqCacheSizeLabel || !self.waxiouvSJQLL.superview) return;
    UIView *row = self.waxiouvSJQLL.superview;
    UILabel *label = [[UILabel alloc] init];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.font = [UIFont fontWithName:@"PingFangSC-Medium" size:13] ?: [UIFont systemFontOfSize:13];
    label.textColor = [UIColor colorWithRed:0.533 green:0.533 blue:0.533 alpha:1];
    label.textAlignment = NSTextAlignmentRight;
    label.userInteractionEnabled = NO; // 不挡住整行按钮的点击
    [row addSubview:label];
    [NSLayoutConstraint activateConstraints:@[
        [label.centerYAnchor constraintEqualToAnchor:self.waxiouvSJQLL.centerYAnchor],
        [row.trailingAnchor constraintEqualToAnchor:label.trailingAnchor constant:35],
        [label.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.waxiouvSJQLL.trailingAnchor constant:10],
    ]];
    self.qxqCacheSizeLabel = label;
}

- (void)qxq_refreshCacheSize {
    [self qxq_setupCacheSizeLabel];
    __weak typeof(self) weakSelf = self;
    [CommonHelper.main calculateAppCacheSizeCompletion:^(unsigned long long bytes) {
        weakSelf.qxqCacheSizeLabel.text = [CommonHelper.main cacheSizeText:bytes];
    }];
}

- (void)submitUpgradeLinks {
    NSString *websiteUrl = [self currentWebsiteUrl];
    self.waxiouvWebsiteL.text = websiteUrl;
    NSLog(@"当前语言官网地址：%@", websiteUrl);
}

- (NSString *)currentWebsiteUrl {
    // 2026-11-12 语言改用 App 内设置（与本页其他文字、"通用"页一致）；原来用系统语言，App 设成英文而系统是中文时取错地址。
    BOOL isChinese = [CommonHelper.main isChinese];

    NSString *key = isChinese ? kWebsiteUrlChinese : kWebsiteUrlEnglish;

    NSString *url = [NSUserDefaults.standardUserDefaults stringForKey:key];

    // 2026-11-12 后台没配置官网地址时（/global_config 的 links 为 "{}"，本地没存过），用内置默认地址。
    // 原来这里返回 nil：官网一栏被清成空白，点击也没反应（11-03 的 500.0.0 包没有这段代码，显示正常）。
    if (url.length == 0) {
        url = LLLLLL(@"OFFICIAL_WEBSITE");
    }

    // 补全 URL 协议
    if (url.length > 0 &&
        ![url hasPrefix:@"http://"] &&
        ![url hasPrefix:@"https://"]) {
        url = [@"https://" stringByAppendingString:url];
    }
    NSLog(@"%@", url);
    return url;
}

- (void)updateADFLanguage {
    self.navigationItem.title = LLLLLL(@"About");
    _nameLabel.text = LLLLLL(@"CFBundleName");
    
    _waxiouvYHFWXYL.text = LLLLLL(@"UserAgreement");
    _waxiouvYSZCL.text = LLLLLL(@"PrivacyPolicy");
    
    _waxiouvGWL.text = LLLLLL(@"OfficialWebsite");
    _waxiouvSYBZL.text = LLLLLL(@"UseHelp");
    _waxiouvYJFKL.text = LLLLLL(@"Feedback");
    _waxiouvSJQLL.text = LLLLLL(@"ClearCache");
    
    if ([CommonHelper.main isChinese]) {
    }else {
        _waxiouvJCGXL.text = @"Check for updates";
        _waxiouvFLSML.text = @"Legal statement";
    }
    
    NSString *websiteUrl = [NSUserDefaults.standardUserDefaults objectForKey:([CommonHelper.main isChinese] ? kWebsiteUrlChinese : kWebsiteUrlEnglish)];
    if (websiteUrl.length > 0) {
        _waxiouvWebsiteL.text = websiteUrl;
    }else {
        _waxiouvWebsiteL.text = LLLLLL(@"OFFICIAL_WEBSITE");
    }
}

- (IBAction)version:(UIButton *)sender {
    WS(weakself)
    [CommonHelper.main updateAppSuccess:^(BOOL isUpdate) {
        if (!isUpdate) {
            [self.view makeToast:LLLLLL(@"NoNewVersionAvailable") duration:1 position:CSToastPositionCenter];
        }else {
            weakself.versionLabel.text = UNString(@"V%@", CommonHelper.main.iosVersion);
        }
    }];
}

// 0  QXQ官网    1 使用帮助  2 用户服务协议  3 隐私协议  4 法律申明
- (IBAction)waxiouvServicePrivateFalvs:(UIButton *)sender {
    if (sender.tag == 0) { // 用户服务协议
//        FootChatProtocolVC *vc = FootChatProtocolVC.new;
//        vc.eogcsaioxType = 0;
//        [self.navigationController pushViewController:vc animated:YES];
    }else if (sender.tag == 1) { // 隐私政策
//        FootChatProtocolVC *vc = FootChatProtocolVC.new;
//        vc.eogcsaioxType = 1;
//        [self.navigationController pushViewController:vc animated:YES];
    }else if (sender.tag == 2) { // 法律申明
        
    }
    FootChatWebviewVC *vc = FootChatWebviewVC.new;
    vc.type = sender.tag + 2;
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)QXQQFootChatopenWebsite {
    NSString *urlString = [self currentWebsiteUrl];
    if (urlString.length == 0) {
        return;
    }
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) {
        return;
    }

    [[UIApplication sharedApplication] openURL:url
                                       options:@{}
                             completionHandler:^(BOOL success) {
        if (!success) {
        }
    }];
}

- (IBAction)waxiouvGWUserFeedbackClears:(UIButton *)sender {
    if (sender.tag <= 1) {
        [self QXQQFootChatopenWebsite];
//        FootChatWebviewVC *vc = FootChatWebviewVC.new;
//        vc.type = sender.tag;
//        [self.navigationController pushViewController:vc animated:YES];
    }else if (sender.tag == 2) {
//        FootChatFeedbackVC *vc = FootChatFeedbackVC.new;
//        [self.navigationController pushViewController:vc animated:YES];
    }else if (sender.tag == 3) {
        // 2026-11-11 清除缓存只清图片/临时文件等缓存，不再删除聊天记录
        UIAlertController *actionSheet = [UIAlertController alertControllerWithTitle:LLLLLL(@"ClearCache") message:([CommonHelper.main isChinese] ? @"将清除图片、视频等缓存文件，聊天记录不受影响，是否继续？" : @"Cached images, videos and temporary files will be cleared. Chat history will not be affected. Continue?") preferredStyle:UIAlertControllerStyleAlert];
        UIAlertAction *actionCancel = [UIAlertAction actionWithTitle:LLLLLL(@"Cancel") style:UIAlertActionStyleCancel handler:^(UIAlertAction * _Nonnull action) {
        }];
        WS(weakself)
        UIAlertAction *actionClear = [UIAlertAction actionWithTitle:LLLLLL(@"AlertButton") style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull action) {
            MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:weakself.view animated:YES];
            hud.label.text = LLLLLL(@"OperationInProgress");
            [hud showAnimated:YES];
            [CommonHelper.main clearAppCacheCompletion:^{
                [hud hideAnimated:YES];
                [weakself qxq_refreshCacheSize]; // 2026-11-12 清完重新计算显示
                [weakself.view makeToast:LLLLLL(@"SuccessfulOperation") duration:1.0 position:CSToastPositionCenter];
            }];
        }];
        [actionSheet addAction:actionCancel];
        [actionSheet addAction:actionClear];
        [self presentViewController:actionSheet animated:YES completion:nil];
    }
}




- (IBAction)share:(UIButton *)sender {
    UIActivityViewController *avc = [[UIActivityViewController alloc] initWithActivityItems:@[_logoView.image, LLLLLL(@"CFBundleName")] applicationActivities:nil];
    [self presentViewController:avc animated:YES completion:nil];
}

@end
