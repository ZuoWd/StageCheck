//
//  FootChatUserVC.m
//  WUHOIBDK
//
//  Created by Ruby on 11/14/23.
//  Copyright © 2023 WildFireChat. All rights reserved.
//

#import "FootChatUserinfoVC.h"

#import "FootChatNormalQrcodeVC.h"
#import "FootChatTextModifyVC.h"
#import "FootChatAvatarVC.h"
#import "FootChatGenderPickerView.h"
#import "FootChatBirthdayPickerView.h"


@interface FootChatUserinfoVC ()<UIImagePickerControllerDelegate, UINavigationControllerDelegate>
{
    BOOL _isChinese;
}
@property (weak, nonatomic) IBOutlet UIImageView *iconView;
@property (weak, nonatomic) IBOutlet UILabel *nicktzboeuNameLabel;
@property (weak, nonatomic) IBOutlet UILabel *birthdayLabel;
@property (weak, nonatomic) IBOutlet UILabel *genderLabel;

@property (strong, nonatomic) UIImagePickerController *pickerController;

@property (nonatomic, strong) FootChatUserInfo *userInfo;


@property (weak, nonatomic) IBOutlet UILabel *iconV;
@property (weak, nonatomic) IBOutlet UILabel *nicknameL;
@property (weak, nonatomic) IBOutlet UILabel *accountL;
@property (weak, nonatomic) IBOutlet UILabel *signL;
@property (weak, nonatomic) IBOutlet UILabel *qrL;
@property (weak, nonatomic) IBOutlet UILabel *loginTimeLabel;

@end

@implementation FootChatUserinfoVC


- (void)viewDidLoad {
    [super viewDidLoad];
    _isChinese = [CommonHelper.main isChinese];
    if (_isChinese) {
        self.navigationItem.title = @"我的资料";
    }else {
        self.navigationItem.title = @"My Profile";
        _iconV.text = @"Avatar";
        _nicknameL.text = @"Nickname";
        _accountL.text = @"Gender";
        _qrL.text = @"Last Login time";
        
    }
    _signL.text = LLLLLL(@"Birthday");
    _iconView.layer.cornerRadius = 20.0;
    
    
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(userdataUpdated) name:@"kUserDataUpdated" object:nil];
}

// 进入 / 返回本页时刷新资料。当前代码里缺少这个方法（旧代码 QXQ-IOS-main、main 2 都有，调用 refreshUI），
// 导致页面一直显示 xib 里的占位文字"AAA"，只有收到 kUserDataUpdated 才会刷新。
// 改为：先显示本地资料，再向服务器取最新的（注册时刚设置的昵称、头像本地库里可能还没有）。
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refreshUI];
    [self userdataUpdated];
}


- (void)refreshUI {
    NSString *savedUserId = [[NSUserDefaults standardUserDefaults] stringForKey:@"savedUserId"];
    _userInfo = [[FootChatUserStore sharedManager] getUserInfo:savedUserId];
    
    [_iconView sd_setImageWithURL:URL(_userInfo.portrait) placeholderImage:[FootChatImage imageNamed:@"PersonalChat"] options:SDWebImageScaleDownLargeImages
                          context:@{SDWebImageContextImageForceDecodePolicy : @(SDImageForceDecodePolicyNever), SDWebImageContextStoreCacheType : @(SDImageCacheTypeDisk)}];
    _nicktzboeuNameLabel.text = _userInfo.displayName;
    _genderLabel.text = @[LLLLLL(@"Male"),LLLLLL(@"Female"),LLLLLL(@"Other")][_userInfo.gender];
    if ([FootChatUserProfileExtra mj_objectWithKeyValues:_userInfo.extra].birthday == 0) {
        _birthdayLabel.text = LLLLLL(@"Notperfect");
    } else {
        _birthdayLabel.text = [UNString(@"%lld", [FootChatUserProfileExtra mj_objectWithKeyValues:_userInfo.extra].birthday) timeIntervalDateFormat:@"yyyy-MM-dd"];
    }
    NSString *logintime = [UNString(@"%lld", [FootChatUserProfileExtra mj_objectWithKeyValues:_userInfo.extra].lastLoginTime) timeIntervalDateFormat:@"yyyy-MM-dd HH:mm:ss"];
    _loginTimeLabel.text = logintime;
    //    _signLabel.text = [FootChatUserProfileExtra mj_objectWithKeyValues:_userInfo.extra].sign;
}

- (void)userdataUpdated {
    NSString *savedUserId = [[NSUserDefaults standardUserDefaults] stringForKey:@"savedUserId"];
    [[FootChatUserService shared] getUserInfo:savedUserId
                              refresh:YES
                              success:^(FootChatUserInfo * _Nonnull userInfo) {
        self.userInfo = userInfo;
        [self refreshUI];
    } error:^(int errorCode, NSString * _Nonnull message) {
        
    }];

}

- (IBAction)userinfoAct:(UIButton *)sender {
    if (sender.tag == 0) { // 头像
//        WS(weakself)
//        [CommonHelper.main showImagePikerWithimageBlock:^(UIImage * _Nonnull image) {
//            [weakself modityIconData:UIImageJPEGRepresentation(image, 0.01)];
//        }];
        FootChatAvatarVC *vc = FootChatAvatarVC.new;
        [self.navigationController pushViewController:vc animated:YES];
    }else if (sender.tag == 1) { // 昵称
        FootChatTextModifyVC *vc = FootChatTextModifyVC.new;
        vc.modifyType = Modify_DisplayName;
        vc.defaultValue = _nicktzboeuNameLabel.text;
        WS(weakself)
        [vc setOnModified:^(NSString * _Nonnull value) {
            weakself.nicktzboeuNameLabel.text = value;
        }];
        [self.navigationController pushViewController:vc animated:YES];
    }else if (sender.tag == 2) { // 账号
        FootChatGenderPickerView *genderV = [[FootChatGenderPickerView alloc] init];
        [genderV show:_userInfo.gender];
        [genderV setSelectB:^(NSInteger index) {
            [self update:Modify_Gender value:index];
        }];
        
//        [self.view makeToast:(_isChinese ? @"暂不提供更改" : @"Changes are not provided yet") duration:1.0 position:CSToastPositionCenter];
//        FootChatTextModifyVC *vc = FootChatTextModifyVC.new;
//        vc.modifyType = 100;
//        vc.defaultValue = _qoynruAccountLabel.text;
//        WS(weakself)
//        [vc setOnModified:^(NSString * _Nonnull value) {
//            weakself.qoynruAccountLabel.text = value;
//        }];
//        [self.navigationController pushViewController:vc animated:YES];
    }else if (sender.tag == 3) { // 二维码
        
        /**

        FootChatNormalQrcodeVC *vc = FootChatNormalQrcodeVC.new;
        vc.qrType = 0;
        vc.target = _userInfo.userId;
        [self.navigationController pushViewController:vc animated:YES];
         
         **/

    }else if (sender.tag ==4) { // 个性签名
        
        FootChatBirthdayPickerView *birV = [FootChatBirthdayPickerView new];
        [birV show];
        [birV setInitialDateWithTimestamp:[FootChatUserProfileExtra mj_objectWithKeyValues:_userInfo.extra].birthday];
        [birV setSelectD:^(NSTimeInterval time) {
            [self updateBirthday:time];
        }];

        /**

        FootChatTextModifyVC *vc = FootChatTextModifyVC.new;
        vc.modifyType = Modify_Sign;
//        vc.defaultValue = _signLabel.text;
        WS(weakself)
        [vc setOnModified:^(NSString * _Nonnull value) {
//            weakself.signLabel.text = value;
        }];
        [self.navigationController pushViewController:vc animated:YES];
         
         **/

    }
}

- (void)update:(ModifyMyInfoType)modifyType value:(NSInteger)value {
    __block MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:self.view animated:YES];
    hud.label.text = LLLLLL(@"OperationInProgress");
    [hud showAnimated:YES];
    
    WS(weakself)
    NSDictionary *param;
    if (modifyType == Modify_Gender) {
        param = @{@"gender": [NSString stringWithFormat:@"%ld",(long)value]};
    }
    
    [[AppService sharedAppService] userUpdate:param
                                      success:^{
        [hud hideAnimated:YES];
        self->_userInfo.gender = value;
        weakself.genderLabel.text = @[LLLLLL(@"Male"),LLLLLL(@"Female"),LLLLLL(@"Other")][self->_userInfo.gender];
        [[NSNotificationCenter defaultCenter] postNotificationName:@"kUserDataUpdated" object:nil];
    } error:^(int error_code, NSString * _Nonnull message) {
        [hud hideAnimated:YES];
        
        hud = [MBProgressHUD showHUDAddedTo:weakself.view animated:YES];
        hud.mode = MBProgressHUDModeText;
        hud.label.text = (error_code == ERROR_CODE_NOT_MODIFIED ? (self->_isChinese ? @"未修改成功！" : @"Not modified successfully") : (self->_isChinese ? @"更新失败！" : @"Update failed!"));
        hud.offset = CGPointMake(0.f, MBProgressMaxOffset);
        [hud hideAnimated:YES afterDelay:1.f];

    }];

//    [[FootChatIMService sharedWFCIMService] modifyMyInfo:@{@(modifyType):[NSString stringWithFormat:@"%ld",(long)value]} success:^{
//        [hud hideAnimated:YES];
//        self->_userInfo.gender = value;
//        weakself.genderLabel.text = @[LLLLLL(@"Male"),LLLLLL(@"Female"),LLLLLL(@"Other")][self->_userInfo.gender];
//  
//    } error:^(int error_code) { // FootChatErrorCode
//        [hud hideAnimated:YES];
//        
//        hud = [MBProgressHUD showHUDAddedTo:weakself.view animated:YES];
//        hud.mode = MBProgressHUDModeText;
//        hud.label.text = (error_code == ERROR_CODE_NOT_MODIFIED ? (self->_isChinese ? @"未修改成功！" : @"Not modified successfully") : (self->_isChinese ? @"更新失败！" : @"Update failed!"));
//        hud.offset = CGPointMake(0.f, MBProgressMaxOffset);
//        [hud hideAnimated:YES afterDelay:1.f];
//    }];
}

- (void)updateBirthday:(long long)birthday {
    __block MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:self.view animated:YES];
    hud.label.text = LLLLLL(@"OperationInProgress");
    [hud showAnimated:YES];
    
    WS(weakself)
    [AppService.sharedAppService userExtra:@{@"birthday":UNString(@"%lld",(long long)birthday)} success:^ {
        [hud hideAnimated:YES];
        
        NSString *savedUserId = [[NSUserDefaults standardUserDefaults] stringForKey:@"savedUserId"];
        [[FootChatUserService shared] getUserInfo:savedUserId refresh:YES success:^(FootChatUserInfo * _Nonnull userInfo) {
            weakself.userInfo = userInfo;
        } error:^(int errorCode, NSString * _Nonnull message) {
            
        }];
        weakself.birthdayLabel.text = [UNString(@"%lld", birthday) timeIntervalDateFormat:@"yyyy-MM-dd"];
    } error:^(int errCode, NSString * _Nonnull message) {
        [hud hideAnimated:YES];
        
        hud = [MBProgressHUD showHUDAddedTo:weakself.view animated:YES];
        hud.mode = MBProgressHUDModeText;
        hud.label.text = (errCode == ERROR_CODE_NOT_MODIFIED ? (self->_isChinese ? @"未修改成功！" : @"Not modified successfully") : (self->_isChinese ? @"更新失败！" : @"Update failed!"));
        hud.offset = CGPointMake(0.f, MBProgressMaxOffset);
        [hud hideAnimated:YES afterDelay:1.f];
    }];

}

- (void)modityIconData:(NSData *)imgData {
    __block MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:self.view animated:YES];
    hud.label.text = LLLLLL(@"OperationInProgress");
    [hud showAnimated:YES];
    
    WS(weakself)
      [[FootChatIMService sharedWFCIMService] uploadMedia:nil mediaData:imgData mediaType:Media_Type_PORTRAIT success:^(NSString *remoteUrl) {
          [[FootChatIMService sharedWFCIMService] modifyMyInfo:@{@(Modify_Portrait):remoteUrl} success:^{
            dispatch_async(dispatch_get_main_queue(), ^{
              [weakself.iconView sd_setImageWithURL:URL(remoteUrl) placeholderImage:weakself.iconView.image options:SDWebImageScaleDownLargeImages
                                            context:@{SDWebImageContextImageForceDecodePolicy : @(SDImageForceDecodePolicyNever), SDWebImageContextStoreCacheType : @(SDImageCacheTypeDisk)}];
                
                [hud hideAnimated:YES];
                MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:self.view animated:YES];
                hud.mode = MBProgressHUDModeText;
                hud.label.text = LLLLLL(@"SuccessfulOperation");
                hud.offset = CGPointMake(0.f, MBProgressMaxOffset);
                [hud hideAnimated:YES afterDelay:1.f];
                
                [[NSNotificationCenter defaultCenter] postNotificationName:@"kUserDataUpdated" object:nil];
            });
          } error:^(int error_code) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [hud hideAnimated:YES];
                MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:self.view animated:YES];
                hud.mode = MBProgressHUDModeText;
                hud.label.text = LLLLLL(@"OperationFailure");
                hud.offset = CGPointMake(0.f, MBProgressMaxOffset);
                [hud hideAnimated:YES afterDelay:1.f];
            });
          }];
          } progress:^(long uploaded, long total) {
        } error:^(int error_code) {
          dispatch_async(dispatch_get_main_queue(), ^{
              [hud hideAnimated:YES];
              MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:self.view animated:YES];
              hud.mode = MBProgressHUDModeText;
              hud.label.text = LLLLLL(@"UploadFailure");
              hud.offset = CGPointMake(0.f, MBProgressMaxOffset);
              [hud hideAnimated:YES afterDelay:1.f];
          });
    }];
}


- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

@end
