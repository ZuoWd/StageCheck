//
//  FootChatRegisterAvatarVC.m
//  WildFireChat
//
//  Created by wtb on 2025/3/29.
//  Copyright © 2025 WildFireChat. All rights reserved.
//

#import "FootChatRegisterAvatarVC.h"
#import "FootChatAvatarVC.h"
#import <QXQAppServices/QXQRootRouter.h>
#import "SDWebImage/SDWebImage.h"

@interface FootChatRegisterAvatarVC ()<UITextFieldDelegate>
@property (weak, nonatomic) IBOutlet UIButton *avatarB;
@property (weak, nonatomic) IBOutlet UILabel *titleL;
@property (weak, nonatomic) IBOutlet UILabel *avatarL;
@property (weak, nonatomic) IBOutlet UILabel *nicknameL;
@property (weak, nonatomic) IBOutlet UITextField *nicknameT;
@property (weak, nonatomic) IBOutlet UILabel *nickNameTipL;
@property (weak, nonatomic) IBOutlet UIButton *finishB;
@property NSArray *avatars;
@property UIImage *selectavatar;
/// 在"更换头像"页保存成功后服务器返回的头像地址（已通过 /user/update 设置到服务器）
@property (nonatomic, copy) NSString *savedPortraitUrl;

@end

@implementation FootChatRegisterAvatarVC

- (void)viewDidLoad {
    [super viewDidLoad];
    [self setDefaultData];
    [self setupUI];
}

- (void)setDefaultData {
    self.avatars = @[@"waxiouvAvatar1_0",@"waxiouvAvatar1_1",@"waxiouvAvatar1_2",
                     @"waxiouvAvatar1_3",@"waxiouvAvatar1_4",@"waxiouvAvatar1_5",
                     @"waxiouvAvatar1_6",@"waxiouvAvatar1_7",@"waxiouvAvatar1_8",@"waxiouvAvatar1_9",
                     @"waxiouvAvatar2_0",@"waxiouvAvatar2_1",@"waxiouvAvatar2_2",
                     @"waxiouvAvatar2_3",@"waxiouvAvatar2_4",@"waxiouvAvatar2_5",
                     @"waxiouvAvatar2_6",@"waxiouvAvatar2_7",@"waxiouvAvatar2_8",@"waxiouvAvatar2_9",
                     @"waxiouvAvatar3_0",@"waxiouvAvatar3_1",@"waxiouvAvatar3_2",
                     @"waxiouvAvatar3_3",@"waxiouvAvatar3_4",@"waxiouvAvatar3_5",
                     @"waxiouvAvatar3_6",@"waxiouvAvatar3_7",@"waxiouvAvatar3_8",@"waxiouvAvatar3_9"];
    
    NSUInteger randomIndex = arc4random_uniform((uint32_t)self.avatars.count);
    self.selectavatar = [UIImage imageNamed:self.avatars[randomIndex]];
    [self.avatarB setBackgroundImage:self.selectavatar forState:UIControlStateNormal];
    
}

- (void)setupUI {
    [self.finishB setTitle:LLLLLL(@"register_setavatar_done_btn") forState:UIControlStateNormal];
    self.titleL.text = LLLLLL(@"register_setavatar_title");
    self.avatarL.text = LLLLLL(@"register_setavatar_tip");
    self.nicknameL.text = LLLLLL(@"register_setavatar_nickname_title");
    self.nickNameTipL.text = LLLLLL(@"register_setavatar_nickname_tip");
    
    self.avatarB.clipsToBounds = YES;
    self.avatarB.layer.cornerRadius = 125/2;
    
    self.nicknameT.delegate = self;
    self.nicknameT.returnKeyType = UIReturnKeyDone;
    UIView *leftV = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 15, 44)];
    self.nicknameT.leftView = leftV;
    self.nicknameT.leftViewMode = UITextFieldViewModeAlways;
    NSDictionary *attributes = @{
        NSForegroundColorAttributeName: [UIColor colorWithHexString:@"#ACACAC"],
        NSFontAttributeName: [UIFont systemFontOfSize:14]
    };
    self.nicknameT.attributedPlaceholder = [[NSAttributedString alloc] initWithString:LLLLLL(@"register_setavatar_nickname_placehold") attributes:attributes];
}

- (IBAction)doneA:(UIButton *)sender {
    [self.view endEditing:YES];

    if ([self.nicknameT.text length] == 0) {
        [SVProgressHUD showErrorWithStatus:LLLLLL(@"register_setavatar_nickname_placehold")];
        return;
    }
    
    if ([self.nicknameT.text length] < 4 || [self.nicknameT.text length] > 15) {
        [SVProgressHUD showErrorWithStatus:LLLLLL(@"register_setavatar_nickname_tip_msg")];
        return;
    }
    
    if (self.selectavatar) {
        [self uploadServiceImg:UIImageJPEGRepresentation(self.selectavatar, 0.1)];
    } else {
        [self setNickName];
    }
}

- (void)setNickName {
    __block MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:self.view animated:YES];
    hud.label.text = LLLLLL(@"OperationInProgress");
    [hud showAnimated:YES];

    NSString *text = self.nicknameT.text;
    WS(weakself)
    [[AppService sharedAppService] userUpdate:@{@"displayName":text} success:^{
        [hud hideAnimated:YES];
        
        [[NSNotificationCenter defaultCenter] postNotificationName:QXQAuthenticationDidCompleteNotification object:nil];

    } error:^(int error_code, NSString * _Nonnull message) {
        [hud hideAnimated:YES];
        
        BOOL isChinese = [CommonHelper.main isChinese];
        hud = [MBProgressHUD showHUDAddedTo:weakself.view animated:YES];
        hud.mode = MBProgressHUDModeText;
        hud.label.text = (error_code == ERROR_CODE_NOT_MODIFIED ? (isChinese ? @"未修改成功！" : @"Not modified successfully") : (isChinese ? @"更新失败！" : @"Update failed!"));
        hud.offset = CGPointMake(0.f, MBProgressMaxOffset);
        [hud hideAnimated:YES afterDelay:1.f];

    }];
    
    
//    [[FootChatIMService sharedWFCIMService] modifyMyInfo:@{@(0):text} success:^{
//        [hud hideAnimated:YES];
//        
//        QABWJEFDOCYTabBarVC *tabBarVC = QABWJEFDOCYTabBarVC.new;
//        [UIApplication sharedApplication].delegate.window.rootViewController =  tabBarVC;
//
//    } error:^(int error_code) { // FootChatErrorCode
//        [hud hideAnimated:YES];
//        
//        BOOL isChinese = [CommonHelper.main isChinese];
//        hud = [MBProgressHUD showHUDAddedTo:weakself.view animated:YES];
//        hud.mode = MBProgressHUDModeText;
//        hud.label.text = (error_code == ERROR_CODE_NOT_MODIFIED ? (isChinese ? @"未修改成功！" : @"Not modified successfully") : (isChinese ? @"更新失败！" : @"Update failed!"));
//        hud.offset = CGPointMake(0.f, MBProgressMaxOffset);
//        [hud hideAnimated:YES afterDelay:1.f];
//    }];

}

- (IBAction)selectAvatarA:(UIButton *)sender {
    FootChatAvatarVC *vc = [[FootChatAvatarVC alloc] init];
    vc.isRegister = YES;
    // 把当前头像传过去：已保存过就用保存的地址，否则用本页随机给的默认头像。
    // 原来不传，更换头像页读本地"我的资料"缓存（注册时还没有头像），再次进入总是显示默认头像。
    vc.initialPortraitUrl = self.savedPortraitUrl;
    vc.initialImage = [self.avatarB backgroundImageForState:UIControlStateNormal];
    __weak typeof(self) ws = self;
    [vc setSetBlock:^(NSString * url) {
        ws.selectavatar = nil;
        ws.savedPortraitUrl = url;
        [ws.avatarB sd_setBackgroundImageWithURL:[NSURL URLWithString:url] forState:UIControlStateNormal];
    }];
    [self.navigationController pushViewController:vc animated:YES];
}


- (void)uploadServiceImg:(NSData *)imgData { // 这一步是更改本地的头像  必须上传至服务器，再通过IM进行更改
    __block MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:self.view animated:YES];
    hud.label.text = LLLLLL(@"OperationInProgress");
    [hud showAnimated:YES];
    WS(weakself)
    // 2026-12-08 改走分片上传通道（能走 CDN）；原来 PUT 失败时 fail 为空，HUD 一直转。
    [[AppService sharedAppService] uploadImageData:imgData fileName:@"avatar"
                                           success:^(NSString * _Nonnull remoteUrl) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [hud hideAnimated:YES];
            [weakself modityAvatarWithIM:remoteUrl];
        });
    } error:^(int errCode, NSString * _Nonnull message) {
          dispatch_async(dispatch_get_main_queue(), ^{
            [hud hideAnimated:YES];
            MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:self.view animated:YES];
            hud.mode = MBProgressHUDModeText;
            hud.label.text = LLLLLL(@"UploadFailure");
            hud.offset = CGPointMake(0.f, MBProgressMaxOffset);
            [hud hideAnimated:YES afterDelay:1.f];
        });
    }];
    
//      [[FootChatIMService sharedWFCIMService] uploadMedia:nil mediaData:imgData mediaType:Media_Type_PORTRAIT success:^(NSString *remoteUrl) {
//          dispatch_async(dispatch_get_main_queue(), ^{
//              [hud hideAnimated:YES];
//              [weakself modityAvatarWithIM:remoteUrl];
//          });
//      } progress:^(long uploaded, long total) {
//      } error:^(int error_code) {
//          dispatch_async(dispatch_get_main_queue(), ^{
//            [hud hideAnimated:YES];
//            MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:self.view animated:YES];
//            hud.mode = MBProgressHUDModeText;
//            hud.label.text = LLLLLL(@"UploadFailure");
//            hud.offset = CGPointMake(0.f, MBProgressMaxOffset);
//            [hud hideAnimated:YES afterDelay:1.f];
//        });
//    }];
}

- (void)modityAvatarWithIM:(NSString *)remoteUrl {
    WS(weakself)
    [[AppService sharedAppService] userUpdate:@{@"portrait":remoteUrl}
                                      success:^{
        [self setNickName];
    } error:^(int errCode, NSString * _Nonnull message) {
        [weakself.view makeToast:LLLLLL(@"OperationFailure") duration:1.0 position:CSToastPositionCenter];
    }];
//    [AppService.sharedAppService requestUrl:@"/update/avatar" params:@{@"portrait":remoteUrl} success:^(NSDictionary * _Nonnull dict) {
//        [self setNickName];
//    } error:^(int errCode, NSString * _Nonnull message) {
//        [weakself.view makeToast:LLLLLL(@"OperationFailure") duration:1.0 position:CSToastPositionCenter];
//    }];
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [self.view endEditing:YES];
    return YES;
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self.view endEditing:YES];
}


@end
