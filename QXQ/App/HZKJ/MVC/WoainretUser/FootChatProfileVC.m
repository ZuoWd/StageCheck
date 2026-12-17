//
//  FootChatProfileVC.m
//  WUHOIBDK
//
//  Created by Loooooo on 7/22/24.
//

#import "FootChatProfileVC.h"
#import <MessageUI/MessageUI.h>
//#import "FootChatNormalVC.h"
#import "FootChatSafetyVC.h"
#import "FootChatUserinfoVC.h"
#import "FootChatPrivacyVC.h"
#import "FootChatNoticeVC.h"
#import "FootChatFontsizeVC.h"
#import "FootChatLangugeVC.h"
#import "FootChatAboutVC.h"
#import "FootChatNormalQrcodeVC.h"
#import "FootChatTextModifyVC.h"
#import "FootChatUserQrcodeVC.h"
#import "FootChatAvatarVC.h"
#import "FootChatAppearanceVC.h"
#import "FootChatWalletCenterVC.h"
#import "FootChatDailyCheckInVC.h"


@interface FootChatProfileVC ()
{
    BOOL _isChinese;
}
@property (weak, nonatomic) IBOutlet UIImageView *waxiouvIconV;
@property (weak, nonatomic) IBOutlet UILabel *waxiouvNameL;
@property (weak, nonatomic) IBOutlet UILabel *waxiouvIdL;
@property (weak, nonatomic) IBOutlet UIView *qrView;

@property (weak, nonatomic) IBOutlet UILabel *waxiouvSignL;

@property (weak, nonatomic) IBOutlet UIView *waxiouvMbV;
@property (weak, nonatomic) IBOutlet UILabel *waxiouvNotiL;
@property (weak, nonatomic) IBOutlet UILabel *waxiouvChatL;
@property (weak, nonatomic) IBOutlet UILabel *waxiouvPrivacyL;
@property (weak, nonatomic) IBOutlet UILabel *waxiouvSecurityL;
@property (weak, nonatomic) IBOutlet UIView *waxiouvLanguageV;
@property (weak, nonatomic) IBOutlet NSLayoutConstraint *waxiouvLanguageHeigt;
@property (weak, nonatomic) IBOutlet UILabel *waxiouvLanguageL;
@property (weak, nonatomic) IBOutlet UILabel *waxiouvSkinL;
@property (weak, nonatomic) IBOutlet UILabel *waxiouvFontL;
@property (weak, nonatomic) IBOutlet UILabel *waxiouvAboutL;

@property (strong, nonatomic) FootChatUserInfo *userInfo;
@property IBOutlet UILabel *mywalletL;
@property IBOutlet UILabel *mycheckInL;

@end

@implementation FootChatProfileVC

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self userdataUpdated];
    if ([NSUserDefaults.standardUserDefaults integerForKey:@"kIsReview"] == 1) {
        _waxiouvLanguageV.hidden = YES;
        _waxiouvLanguageHeigt.constant = 0.0;
    }else {
        _waxiouvLanguageV.hidden = NO;
        _waxiouvLanguageHeigt.constant = 60.0;
    }
}
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    // 顶部绿色背景图要透出导航栏和状态栏：本页导航栏背景透明。
    // 原来在 viewWillAppear/viewWillDisappear 里改导航栏私有子视图 subviews[0] 的 alpha。
    // 返回手势滑到一半取消后，系统会重新应用导航栏外观，把 alpha 恢复成 1，再次返回时顶部被白色盖住。
    // 改用 iOS 13+ 的 navigationItem 外观：只作用于本页，转场（含取消的手势）由系统正确切换，二级页面仍用全局白色导航栏。
    if (@available(iOS 13.0, *)) {
        UINavigationBarAppearance *clear = [[UINavigationBarAppearance alloc] init];
        [clear configureWithTransparentBackground];
        clear.shadowColor = UIColor.clearColor;
        clear.titleTextAttributes = UINavigationBar.appearance.standardAppearance.titleTextAttributes ?: @{NSForegroundColorAttributeName: UIColor.blackColor};
        self.navigationItem.standardAppearance = clear;
        self.navigationItem.scrollEdgeAppearance = clear;
        self.navigationItem.compactAppearance = clear;
    }
    _isChinese = [CommonHelper.main isChinese];
    _waxiouvIconV.layer.cornerRadius = 35.0;
    _qrView.layer.cornerRadius = 4.0;
    _waxiouvMbV.layer.cornerRadius = 30.0;
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(userdataUpdated) name:@"kUserDataUpdated" object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(userdataUpdated) name:kUserInfoUpdated object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(userdataUpdated) name:kFriendListUpdated object:nil];

    [self updateADFLanguage];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(updateADFLanguage) name:kLanguageNoti object:nil];
}


- (void)updateADFLanguage {
    _waxiouvNotiL.text = LLLLLL(@"NotificationSetting");
    _waxiouvChatL.text = LLLLLL(@"ChatSetting");
    _waxiouvPrivacyL.text = LLLLLL(@"PrivacySetting");
    _waxiouvSecurityL.text = LLLLLL(@"SecuritySetting");
    _waxiouvLanguageL.text = LLLLLL(@"Language");
    _waxiouvSkinL.text = LLLLLL(@"Appearance");
    _waxiouvFontL.text = LLLLLL(@"FontSize");
    _waxiouvAboutL.text = LLLLLL(@"About");
    _mywalletL.text = LLLLLL(@"MyWallet");
    _mycheckInL.text = LLLLLL(@"MyCheckIn");

//    for (NSInteger i = 0; i < self.tabBarController.viewControllers.count; i ++) {
//        NSString *title = @[LLLLLL(@"Message"), LLLLLL(@"Contacts"), LLLLLL(@"Community"), LLLLLL(@"Call"), LLLLLL(@"Mine"), @"", @"", @""][i];
//        UINavigationController *navc = self.tabBarController.viewControllers[i];
//        navc.title = title;
//    }
    for (NSInteger i = 0; i < self.tabBarController.viewControllers.count; i ++) {
        NSString *title = @[LLLLLL(@"Message"), LLLLLL(@"Contacts"), LLLLLL(@"Community"), @"AI", LLLLLL(@"Mine"), @"", @"", @""][i];
        UINavigationController *navc = self.tabBarController.viewControllers[i];
        navc.title = title;
    }
}

- (void)userdataUpdated {
    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    [[AppService sharedAppService] getUserInfo:userId
                                       success:^(FootChatUserInfo * _Nonnull userInfo) {
        self.userInfo = userInfo;
        [[FootChatUserStore sharedManager] insertOrUpdateUserInfo:userInfo];
        [[FootChatAppCache sharedAppCache] saveMyInfo:userInfo];
    } error:^(int errCode, NSString * _Nonnull message) {
        
    }];
}

- (void)setUserInfo:(FootChatUserInfo *)userInfo {
    _userInfo = userInfo;
    // 2026-12-05 切到「我的」头像闪一下：原来只存磁盘缓存（SDImageCacheTypeDisk），每次 viewWillAppear 重设时
    // 先同步显示占位图，再异步从磁盘读回头像。改为同一地址且已显示时不重设；缓存同时进内存，换头像时也直接命中。
    NSURL *portraitURL = URL(userInfo.portrait);
    if (!(_waxiouvIconV.image && portraitURL && [_waxiouvIconV.sd_imageURL isEqual:portraitURL])) {
        [_waxiouvIconV sd_setImageWithURL:portraitURL placeholderImage:[FootChatImage imageNamed:@"PersonalChat"] options:SDWebImageScaleDownLargeImages
                                  context:@{SDWebImageContextImageForceDecodePolicy : @(SDImageForceDecodePolicyNever), SDWebImageContextStoreCacheType : @(SDImageCacheTypeAll)}];
    }
    _waxiouvNameL.text = userInfo.displayName;
    _waxiouvIdL.text = userInfo.name;
    
    NSString *waxiouvSign = [FootChatUserProfileExtra mj_objectWithKeyValues:_userInfo.extra].sign;
    _waxiouvSignL.text = (waxiouvSign.length > 0 ? waxiouvSign : (_isChinese ? @"这个用户很懒，暂无签名~" : @"This user is lazy and has no signature"));
}

- (IBAction)waxiouvUserinfo:(UIButton *)sender {
    FootChatUserinfoVC *vc = FootChatUserinfoVC.new;
//    FootChatAvatarVC *vc = FootChatAvatarVC.new;
    vc.hidesBottomBarWhenPushed = YES;
    [self.navigationController pushViewController:vc animated:YES];
}

- (IBAction)waxiouvCopyId:(UIButton *)sender {
    if (_waxiouvIdL.text.length <= 0) {
        return;
    }
    UIPasteboard *pasteboard = UIPasteboard.generalPasteboard;
    pasteboard.string = _waxiouvIdL.text;
    
    [SVProgressHUD showSuccessWithStatus:LLLLLL(@"CopySuccessfully")];
    [SVProgressHUD dismissWithDelay:1.0];
}

- (IBAction)waxiouvQr:(UIButton *)sender {
    FootChatUserQrcodeVC *vc = FootChatUserQrcodeVC.new;
    vc.hidesBottomBarWhenPushed = YES;
    [self.navigationController pushViewController:vc animated:YES];
}

- (IBAction)waxiouvSign:(UIButton *)sender {
    FootChatTextModifyVC *vc = FootChatTextModifyVC.new;
    vc.hidesBottomBarWhenPushed = YES;
    vc.modifyType = Modify_Sign;
    vc.defaultValue = _waxiouvSignL.text;
    WS(weakself)
    [vc setOnModified:^(NSString * _Nonnull value) {
        weakself.waxiouvSignL.text = value;
    }];
    [self.navigationController pushViewController:vc animated:YES];
}

- (IBAction)waxiouvItemAct:(UIButton *)sender {
    if (sender.tag == 0) { // 通知设置
        FootChatNoticeVC *vc = FootChatNoticeVC.new;
        vc.hidesBottomBarWhenPushed = YES;
        [self.navigationController pushViewController:vc animated:YES];
    }else if (sender.tag == 1) { // 聊天设置
        
    }else if (sender.tag == 2) { // 隐私设置
        FootChatPrivacyVC *vc = FootChatPrivacyVC.new;
        vc.hidesBottomBarWhenPushed = YES;
        [self.navigationController pushViewController:vc animated:YES];
    }else if (sender.tag == 3) { // 安全设置
        FootChatSafetyVC *vc = FootChatSafetyVC.new;
        vc.hidesBottomBarWhenPushed = YES;
        [self.navigationController pushViewController:vc animated:YES];
    }else if (sender.tag == 4) { // 语言
        FootChatLangugeVC *vc = FootChatLangugeVC.new;
        vc.hidesBottomBarWhenPushed = YES;
        [self.navigationController pushViewController:vc animated:YES];
    }else if (sender.tag == 5) { // 外观
        FootChatAppearanceVC *vc = FootChatAppearanceVC.new;
        vc.hidesBottomBarWhenPushed = YES;
        [self.navigationController pushViewController:vc animated:YES];
    }else if (sender.tag == 6) { // 字体
        FootChatFontsizeVC *vc = FootChatFontsizeVC.new;
        vc.hidesBottomBarWhenPushed = YES;
        [self.navigationController pushViewController:vc animated:YES];
    }else if (sender.tag == 7) { // 关于
        FootChatAboutVC *vc = FootChatAboutVC.new;
        vc.hidesBottomBarWhenPushed = YES;
        [self.navigationController pushViewController:vc animated:YES];
    }
    
//    FootChatNormalVC *vc = FootChatNormalVC.new; / 通用
//    vc.hidesBottomBarWhenPushed = YES;
//    [self.navigationController pushViewController:vc animated:YES];
}

- (IBAction)walletA:(UIButton *)sender {
    FootChatWalletCenterVC *vc = FootChatWalletCenterVC.new;
    vc.hidesBottomBarWhenPushed = YES;
    [self.navigationController pushViewController:vc animated:YES];
}

- (IBAction)checkInA:(UIButton *)sender {
    FootChatDailyCheckInVC *vc = FootChatDailyCheckInVC.new;
    vc.hidesBottomBarWhenPushed = YES;
    [self.navigationController pushViewController:vc animated:YES];
}

@end
