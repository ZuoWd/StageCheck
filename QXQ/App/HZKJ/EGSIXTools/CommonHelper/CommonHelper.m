//
//  CommonHelper.m
//  QXQ
//
//  Created by Loooooo on 10/8/23.
//

#import "CommonHelper.h"
#import "WFCConfig.h"
#import <Contacts/Contacts.h>
#import <objc/runtime.h>
#import <WebKit/WebKit.h>

#import "FootChatUpdatedVersionPopView.h"

@interface CommonHelper ()<UIImagePickerControllerDelegate,UINavigationControllerDelegate>

@end

@implementation CommonHelper

+ (instancetype)main {
    static dispatch_once_t once;
    static CommonHelper *instance;
    dispatch_once(&once, ^{
        instance = [[CommonHelper alloc] init];
    });
    return instance;
}
- (BOOL)isChinese {
    if (LANGUAGE == 0) { // 0 跟随系统   1 中文   2 英文
        return [self systemLanguage];
    }else if (LANGUAGE == 1) {
        return YES;
    }else {
        return NO;
    }
}
- (BOOL)systemLanguage {
    NSArray *languages = [NSUserDefaults.standardUserDefaults objectForKey:@"AppleLanguages"];
    NSString *currentLang = [languages objectAtIndex:0];
//    [currentLang compare:@"zh-Hant" options:NSCaseInsensitiveSearch] == NSOrderedSame
    if ([currentLang containsString:@"zh-Hans"] || [currentLang containsString:@"zh-Hant"]) {
        return YES;
    }else {
        return NO;
    }
}
- (NSString*)currentLanguage {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSArray *languages = [defaults objectForKey:@"AppleLanguages"];
    NSString *currentLang = [languages objectAtIndex:0];
    return currentLang;
}


- (void)sendArea:(NSString *)area phone:(NSString *)phone  button:(UIButton *)btn {
    if (phone.length <= 0) {
        [SVProgressHUD showErrorWithStatus:([self isChinese]?@"请输入手机号":@"Please enter your phone number")];
        [SVProgressHUD dismissWithDelay:1.0];
        return ;
    }
    if (phone.length < 6) {
        [SVProgressHUD showErrorWithStatus:([self isChinese]?@"手机号码格式有误":@"The mobile number format is incorrect")];
        [SVProgressHUD dismissWithDelay:1.0];
        return ;
    }
    WS(weakself)
    NSMutableDictionary *params = NSMutableDictionary.new;
    params[@"mobile"] = phone;
    if (area.length) {
        params[@"area"] = area;
    }
    params[@"opt"] = @"1";
    btn.userInteractionEnabled = NO;
//    [AppService.sharedAppService sendLoginCode:params success:^{
//        btn.userInteractionEnabled = NO;
//        [SVProgressHUD showSuccessWithStatus:LLLLLL(@"SentSuccessfully")];
//        [SVProgressHUD dismissWithDelay:1.0];
//        [weakself handleTimer:btn];
//    } error:^(NSString * _Nonnull message) {
//        btn.userInteractionEnabled = YES;
//        [SVProgressHUD showErrorWithStatus:message];
//        [SVProgressHUD dismissWithDelay:1.0];
//    }];
    
    [AppService.sharedAppService sendLoginMobileCode:params success:^{
        btn.userInteractionEnabled = NO;
        [SVProgressHUD showSuccessWithStatus:LLLLLL(@"SentSuccessfully")];
        [SVProgressHUD dismissWithDelay:1.0];
        [weakself handleTimer:btn];
    } error:^(int errCode, NSString * _Nonnull message) {
        btn.userInteractionEnabled = YES;
        [SVProgressHUD showErrorWithStatus:message];
        [SVProgressHUD dismissWithDelay:1.0];
    }];
}
// 注册登录专用
- (void)sendEmailCode:(NSString *)email button:(UIButton *)btn {
    if (email.length <= 0) {
        [SVProgressHUD showErrorWithStatus:([self isChinese]?@"请输入邮箱地址":@"Please enter email")];
        [SVProgressHUD dismissWithDelay:1.0];
        return ;
    }
    // 本地邮箱格式校验
    NSString *emailRegex = @"[A-Z0-9a-z._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}";
    NSPredicate *emailPredicate = [NSPredicate predicateWithFormat:@"SELF MATCHES %@", emailRegex];
    if (![emailPredicate evaluateWithObject:email]) {
        [SVProgressHUD showErrorWithStatus:([self isChinese]?@"邮箱格式不正确":@"Invalid email format")];
        [SVProgressHUD dismissWithDelay:1.0];
        return;
    }
    WS(weakself)
    btn.userInteractionEnabled = NO;
//    [AppService.sharedAppService requestUrlNoLogin:@"/sendEmailCode" params:@{@"email":email,@"opt":@"1"} success:^(NSDictionary * _Nonnull dict) {
//        btn.userInteractionEnabled = NO;
//        [SVProgressHUD showSuccessWithStatus:LLLLLL(@"SentSuccessfully")];
//        [SVProgressHUD dismissWithDelay:1.0];
//        [weakself handleTimer:btn];
//    } error:^(int errCode, NSString * _Nonnull message) {
//        btn.userInteractionEnabled = YES;
//        NSString *text = @"";
//        if ([weakself isChinese]) {
//            text = message;
//        }else {
//            if ([message containsString:@"验证码错误"]) {
//                text = @"Verification code error";
//            }else if ([message containsString:@"错误"]) {
//                text = @"Error...";
//            }else {
//                text = @"Error...";
//            }
//        }
//        [SVProgressHUD showErrorWithStatus:text];
//        [SVProgressHUD dismissWithDelay:1.0];
//    }];
    
    [AppService.sharedAppService sendLoginEmailCode:@{@"email":email,@"opt":@"1"} success:^ {
        btn.userInteractionEnabled = NO;
        [SVProgressHUD showSuccessWithStatus:LLLLLL(@"SentSuccessfully")];
        [SVProgressHUD dismissWithDelay:1.0];
        [weakself handleTimer:btn];
    } error:^(int errCode, NSString * _Nonnull message) {
        btn.userInteractionEnabled = YES;
        NSString *text = @"";
        if ([weakself isChinese]) {
            text = message;
        }else {
            if ([message containsString:@"验证码错误"]) {
                text = @"Verification code error";
            }else if ([message containsString:@"错误"]) {
                text = @"Error...";
            }else {
                text = @"Error...";
            }
        }
        [SVProgressHUD showErrorWithStatus:text];
        [SVProgressHUD dismissWithDelay:1.0];
    }];

}
// 忘记邮箱登录密码 用于找回其登录密码
- (void)sendEmailCodeForForget:(NSString *)email button:(UIButton *)btn {
    if (email.length <= 0) {
        [SVProgressHUD showErrorWithStatus:([self isChinese]?@"请输入邮箱地址":@"Please enter email")];
        [SVProgressHUD dismissWithDelay:1.0];
        return ;
    }
    WS(weakself)
    btn.userInteractionEnabled = NO;
    [AppService.sharedAppService requestUrlNoLogin:@"/sendEmailCode" params:@{@"email":email,@"opt":@"1"} success:^(NSDictionary * _Nonnull dict) {
        btn.userInteractionEnabled = NO;
        [SVProgressHUD showSuccessWithStatus:LLLLLL(@"SentSuccessfully")];
        [SVProgressHUD dismissWithDelay:1.0];
        [weakself handleTimer:btn];
    } error:^(int errCode, NSString * _Nonnull message) {
        btn.userInteractionEnabled = YES;
        NSString *text = @"";
        if ([weakself isChinese]) {
            text = message;
        }else {
            if ([message containsString:@"验证码错误"]) {
                text = @"Verification code error";
            }else if ([message containsString:@"错误"]) {
                text = @"Error...";
            }else {
                text = @"Error...";
            }
        }
        [SVProgressHUD showErrorWithStatus:text];
        [SVProgressHUD dismissWithDelay:1.0];
    }];
}
- (void)loyout {
    // 2026-11-27 改用 NoLogin：两者都带令牌请求头；requestUrl 会把响应里的鉴权信息存回本地，退出时可能把刚清掉的登录信息写回去。
    [AppService.sharedAppService requestUrlNoLogin:@"/logout" params:@{} success:^(NSDictionary * _Nonnull dict) {
        
    } error:^(int errCode, NSString * _Nonnull message) {
    }];
}
- (void)sendResetCode:(NSString *)phone button:(UIButton *)btn {
    WS(weakself)
    btn.userInteractionEnabled = NO;
    [[AppService sharedAppService] sendResetCode:phone success:^{
        btn.userInteractionEnabled = NO;
        [SVProgressHUD showSuccessWithStatus:LLLLLL(@"SentSuccessfully")];
        [SVProgressHUD dismissWithDelay:1.0];
        [weakself handleTimer:btn];
    } error:^(NSString * _Nonnull message) {
        btn.userInteractionEnabled = YES;
        [SVProgressHUD showErrorWithStatus:message];
        [SVProgressHUD dismissWithDelay:1.0];
    }];
}
// 忘记密码用户发送验证码
- (void)sendForgetCode:(NSString *)phone button:(UIButton *)btn {
    WS(weakself)
    btn.userInteractionEnabled = NO;
    [[AppService sharedAppService] sendForgetCode:phone success:^{
        btn.userInteractionEnabled = NO;
        [SVProgressHUD showSuccessWithStatus:LLLLLL(@"SentSuccessfully")];
        [SVProgressHUD dismissWithDelay:1.0];
        [weakself handleTimer:btn];
    } error:^(NSString * _Nonnull message) {
        btn.userInteractionEnabled = YES;
        [SVProgressHUD showErrorWithStatus:message];
        [SVProgressHUD dismissWithDelay:1.0];
    }];
}
// 忘记密码用户发送验证码2  0108
- (void)sendForgetCode:(NSString *)phone area:(NSString *)area button:(UIButton *)btn {
    WS(weakself)
    btn.userInteractionEnabled = NO;
    [SVProgressHUD show];
    [AppService.sharedAppService requestUrlNoLogin:@"/sendMobileCode" params:@{@"mobile":phone, @"area":area} success:^(NSDictionary * _Nonnull dict) {
        [SVProgressHUD dismiss];
        btn.userInteractionEnabled = NO;
        [SVProgressHUD showSuccessWithStatus:LLLLLL(@"SentSuccessfully")];
        [SVProgressHUD dismissWithDelay:1.0];
        [weakself handleTimer:btn];
    } error:^(int errCode, NSString * _Nonnull message) {
        [SVProgressHUD dismiss];
        btn.userInteractionEnabled = YES;
        NSString *text = @"";
        if ([weakself isChinese]) {
            text = message;
        }else {
            if ([message containsString:@"验证码错误"]) {
                text = @"Verification code error";
            }else if ([message containsString:@"错误"]) {
                text = @"Error...";
            }else {
                text = @"Error...";
            }
        }
        [SVProgressHUD showErrorWithStatus:text];
        [SVProgressHUD dismissWithDelay:1.0];
    }];
}


- (void)send_reset_device_code_button:(UIButton *)btn type:(int)type {
    WS(weakself)
    btn.userInteractionEnabled = NO;
//    [AppService.sharedAppService requestUrlNoLogin:@"/device_lock/send_reset_device_code" params:@{} success:^(NSDictionary * _Nonnull dict) {
//        btn.userInteractionEnabled = NO;
//        [SVProgressHUD showSuccessWithStatus:LLLLLL(@"SentSuccessfully")];
//        [SVProgressHUD dismissWithDelay:1.0];
//        [weakself handleTimer:btn];
//    } error:^(int errCode, NSString * _Nonnull message) {
//        btn.userInteractionEnabled = YES;
//        NSString *text = @"";
//        if ([weakself isChinese]) {
//            text = message;
//        }else {
//            if ([message containsString:@"验证码错误"]) {
//                text = @"Verification code error";
//            }else if ([message containsString:@"错误"]) {
//                text = @"Error...";
//            }else {
//                text = @"Error...";
//            }
//        }
//        [SVProgressHUD showErrorWithStatus:text];
//        [SVProgressHUD dismissWithDelay:1.0];
//    }];
    
    
    if (type == 0) {
        [AppService.sharedAppService sendMobileCodeWithScene:@{@"scene":@"3"} success:^ {
            btn.userInteractionEnabled = NO;
            [SVProgressHUD showSuccessWithStatus:LLLLLL(@"SentSuccessfully")];
            [SVProgressHUD dismissWithDelay:1.0];
            [weakself handleTimer:btn];
        } error:^(int errCode, NSString * _Nonnull message) {
            btn.userInteractionEnabled = YES;
            NSString *text = @"";
            if ([weakself isChinese]) {
                text = message;
            }else {
                if ([message containsString:@"验证码错误"]) {
                    text = @"Verification code error";
                }else if ([message containsString:@"错误"]) {
                    text = @"Error...";
                }else {
                    text = @"Error...";
                }
            }
            [SVProgressHUD showErrorWithStatus:text];
            [SVProgressHUD dismissWithDelay:1.0];
        }];

    } else {
        [AppService.sharedAppService sendEmailCodeWithScene:@{@"scene":@"3"} success:^{
            btn.userInteractionEnabled = NO;
            [SVProgressHUD showSuccessWithStatus:LLLLLL(@"SentSuccessfully")];
            [SVProgressHUD dismissWithDelay:1.0];
            [weakself handleTimer:btn];
        } error:^(int errCode, NSString * _Nonnull message) {
            btn.userInteractionEnabled = YES;
            NSString *text = @"";
            if ([weakself isChinese]) {
                text = message;
            }else {
                if ([message containsString:@"验证码错误"]) {
                    text = @"Verification code error";
                }else if ([message containsString:@"错误"]) {
                    text = @"Error...";
                }else {
                    text = @"Error...";
                }
            }
            [SVProgressHUD showErrorWithStatus:text];
            [SVProgressHUD dismissWithDelay:1.0];
        }];

    }

}

- (void)updateAppSuccess:(void(^)(BOOL isUpdate))success {
    WS(weakself)
    [AppService.sharedAppService requestUrlNoLogin:@"/global_config" params:@{} success:^(NSDictionary * _Nonnull dict) {
        // 2026-11-11 启动时调用，后台配置格式不对会让所有人一启动就崩。只做类型判断，类型不对按"没有这项"处理，流程不变。
        id configResult = [dict isKindOfClass:[NSDictionary class]] ? dict[@"result"] : nil;
        NSArray *versions = [configResult isKindOfClass:[NSDictionary class]] ? configResult[@"version"] : nil;
        if (![versions isKindOfClass:[NSArray class]] || ![versions.firstObject isKindOfClass:[NSDictionary class]]) return;
        if (versions.count <= 0) {
            return;
        }
        NSDictionary *version1Dic = versions.firstObject;
        QXQUpdateBackupDomains(version1Dic[@"backupDomains"]); // 2026-12-03 备用线路表随版本检查一起更新
        NSString *links = [version1Dic[@"links"] isKindOfClass:[NSString class]] ? version1Dic[@"links"] : nil;
        if (links.length) {
            [weakself saveLinks:links];
        }
        NSString *versionNum = [version1Dic[@"iosVersion"] isKindOfClass:[NSString class]] ? version1Dic[@"iosVersion"] : nil;
//        NSLog(@"%@", links);
        NSString *iosInfo = @"";
        if (![version1Dic[@"iosInfo"] isKindOfClass:NSString.class]) {
            iosInfo = @"";
        }else {
            iosInfo = version1Dic[@"iosInfo"];
        }
        NSString *iosPath = [version1Dic[@"iosPath"] isKindOfClass:[NSString class]] ? version1Dic[@"iosPath"] : nil;
        BOOL forceEnabled = [version1Dic[@"force"] boolValue];
        NSString *iosForceVersion = [version1Dic[@"iosForceVersion"] isKindOfClass:NSString.class]
            ? version1Dic[@"iosForceVersion"]
            : @"";
        NSInteger isReview = [version1Dic[@"isReview"] integerValue];
        NSInteger isIosTips = [version1Dic[@"isIosTips"] integerValue]; // 0 不提示 1 提示
        
        [NSUserDefaults.standardUserDefaults setInteger:isReview forKey:@"kIsReview"];
        [NSUserDefaults.standardUserDefaults synchronize];
        
        weakself.iosVersion = versionNum;
        weakself.iosPath = iosPath;
        
        if (isReview == 1 || isIosTips == 0) {
            success ? success(NO) : nil;
            return;
        }
        NSString *localFixedVersion = VersionNUM;
        if (localFixedVersion.length > 0 &&
            versionNum.length > 0 &&
            [localFixedVersion compare:versionNum options:NSNumericSearch] != NSOrderedAscending) {
            success ? success(NO) : nil;
            return;
        }

        // 普通更新允许取消；只有开启强更且本地版本低于 iOS 强更基线时才禁止取消。
        BOOL shouldForceUpdate = forceEnabled &&
            iosForceVersion.length > 0 &&
            [localFixedVersion compare:iosForceVersion options:NSNumericSearch] == NSOrderedAscending;
        
        FootChatUpdatedVersionPopView *popView = [[FootChatUpdatedVersionPopView alloc] init];
        popView.isForce = shouldForceUpdate;
        [popView showVersion:versionNum info:iosInfo download:iosPath];
        success ? success(YES) : nil;
    } error:^(int errCode, NSString * _Nonnull message) {
    }];
}
- (void)refreshWebsiteLinks:(void(^)(void))completion {
    WS(weakself)
    [AppService.sharedAppService requestUrlNoLogin:@"/global_config" params:@{} success:^(NSDictionary * _Nonnull dict) {
        id configResult = [dict isKindOfClass:[NSDictionary class]] ? dict[@"result"] : nil;
        NSArray *versions = [configResult isKindOfClass:[NSDictionary class]] ? configResult[@"version"] : nil;
        NSDictionary *first = [versions isKindOfClass:[NSArray class]] && [versions.firstObject isKindOfClass:[NSDictionary class]] ? versions.firstObject : nil;
        NSString *links = [first[@"links"] isKindOfClass:[NSString class]] ? first[@"links"] : nil;
        if (links.length) [weakself saveLinks:links];
        dispatch_async(dispatch_get_main_queue(), ^{ if (completion) completion(); });
    } error:^(int errCode, NSString * _Nonnull message) {
    }];
}

- (void)saveLinks:(NSString *)links {
    NSDictionary *resultDic = links.mj_JSONObject;
    if (![resultDic isKindOfClass:[NSDictionary class]]) return; // 2026-11-11 不是字典时下标会崩
    NSLog(@"resultDic======%@",resultDic);
    if (resultDic.count > 0) {
        if (resultDic[@"zh"] != nil) {
            [NSUserDefaults.standardUserDefaults setObject:resultDic[@"zh"] forKey:kWebsiteUrlChinese];
        }
        if (resultDic[@"en"] != nil) {
            [NSUserDefaults.standardUserDefaults setObject:resultDic[@"en"] forKey:kWebsiteUrlEnglish];
        }
        [NSUserDefaults.standardUserDefaults synchronize];
    }
}
- (void)exit {
    UIWindow *window = ShareAppDelegate.window;
    [UIView animateWithDuration:0.35 animations:^{
        window.alpha = 0.0;
        window.frame = CGRectMake(CGRectGetWidth(window.frame)/2, CGRectGetHeight(window.frame)/2,1,1);
    } completion:^(BOOL finished) {
        exit(0);
    }];
}

- (NSString *)getAudioOrVideoPath {
    NSString *path = [NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES) firstObject];
    path = [path stringByAppendingPathComponent:@"EGAudioVideo"];
    if (![[NSFileManager defaultManager] fileExistsAtPath:path]) {
        [[NSFileManager defaultManager] createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:nil];
    }
    return path;
}



- (NSString *)onlineStatusDesc:(long long)mobileLastSeen {
    NSString *strSeenTime = nil;
    long long duration = [[[NSDate alloc] init] timeIntervalSince1970] - (mobileLastSeen/1000);
    int days = (int)(duration / 86400);
    if (days >= 1) {
//        strSeenTime = [NSString stringWithFormat:@"%d天前", days];
        strSeenTime = [UNString(@"%lld", mobileLastSeen) timeIntervalDateFormat:@"yyyy-MM-dd"];
    } else {
        int hours = (int)(duration/3600);
        if(hours) {
            strSeenTime = [NSString stringWithFormat:@"%d%@",hours, ([self isChinese]?@"小时前":@" hours ago")];
        } else {
            int mins = (int)(duration/60);
            if(mins) {
                strSeenTime = [NSString stringWithFormat:@"%d%@",mins, ([self isChinese]?@"分前":@" minutes ago")];
            } else {
                strSeenTime = [NSString stringWithFormat:@""];
            }
        }
    }
    return strSeenTime;
}

- (NSString *)contactOnlineStatusDesc:(long long)mobileLastSeen {
    // 毫秒转秒
    NSTimeInterval time = mobileLastSeen / 1000.0;
    NSDate *date = [NSDate dateWithTimeIntervalSince1970:time];
    
    // 当前时间
    NSDate *now = [NSDate date];
    
    NSCalendar *calendar = [NSCalendar currentCalendar];
    NSInteger yearOfDate = [calendar component:NSCalendarUnitYear fromDate:date];
    NSInteger yearOfNow  = [calendar component:NSCalendarUnitYear fromDate:now];
    
    NSString *format = nil;
    if (yearOfDate == yearOfNow) {
        format = @"MM-dd HH:mm";
    } else {
        format = @"yyyy-MM-dd HH:mm";
    }
    
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    formatter.dateFormat = format;
    
    return [formatter stringFromDate:date];
}

// 服务端平台号：0 Windows, 1 Android, 2 iOS, 3 Mac
- (NSString *)onlineTextWithPlatform:(NSString *)plt {
    NSString *online = LLLLLL(@"Online");
    // 有几端在线显示几端，按优先级排列：iOS > Android > Mac > Windows。
    // 顺序由 FootChatIMService putUseOnlineStates1: 合并时排好，这里按顺序转换后用"、"连接。
    NSString *devices = [self customerPlatform:plt];
    if (devices.length == 0) return online;
    return [self isChinese] ? [NSString stringWithFormat:@"%@（%@）", online, devices]
                            : [NSString stringWithFormat:@"%@ (%@)", online, devices];
}

- (NSString *)customerPlatform:(NSString *)plt {
    // 多台设备同时在线时 plt 为逗号分隔（见 FootChatIMService putUseOnlineStates1:），逐个转换后用"、"连接。
    plt = [plt isKindOfClass:NSString.class] ? plt : [plt description];
    if ([plt containsString:@","]) {
        NSMutableArray<NSString *> *names = [NSMutableArray array];
        for (NSString *one in [plt componentsSeparatedByString:@","]) {
            NSString *name = [self customerPlatform:one];
            if (name.length && ![names containsObject:name]) [names addObject:name];
        }
        return names.count ? [names componentsJoinedByString:@"、"] : nil;
    }
    NSString *platformStr;
    plt = [plt stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    // 兼容服务端/PC 端以字符串名称上报平台（如 "windows"、"pc"、"mac"）
    NSString *lower = plt.lowercaseString;
    if (lower.length && [lower rangeOfCharacterFromSet:NSCharacterSet.letterCharacterSet].location != NSNotFound) {
        if ([lower containsString:@"win"] || [lower isEqualToString:@"pc"]) return @"Windows";
        if ([lower containsString:@"mac"] || [lower containsString:@"osx"]) return @"Mac";
        if ([lower containsString:@"ipad"]) return @"iPad";
        if ([lower containsString:@"iphone"] || [lower isEqualToString:@"ios"]) return @"iPhone";
        if ([lower containsString:@"android"]) return @"Android";
        if ([lower containsString:@"linux"]) return @"Linux";
        if ([lower containsString:@"web"]) return @"Web";
        return nil;
    }
    // 服务端平台号（2026-10-31 后端确认）：0 Windows、1 Android、2 iOS、3 Mac。其他值不识别，只显示"在线"。
    // 0 是有效值（Windows），空值不能当成 0。
    if (plt.length == 0) return nil;
    NSScanner *scanner = [NSScanner scannerWithString:plt];
    int platform = -1;
    if (![scanner scanInt:&platform] || !scanner.isAtEnd) return nil;
    if (platform == 0) {
        platformStr = @"Windows";
    } else if (platform == 1) {
        platformStr = @"Android";
    } else if (platform == 2) {
        platformStr = @"iPhone";
    } else if (platform == 3) {
        platformStr = @"Mac";
    }
    return platformStr;
}


#pragma mark - 图片选择器
- (void)showImagePikerWithimageBlock:(ImagePikerBlock)imageBlock {
    self.imagePikerCallBack = imageBlock;
    WS(weakself)
    BOOL isChinese = [self isChinese];
    UIAlertController *alertController = [UIAlertController alertControllerWithTitle:(isChinese?@"请选择...":@"Please select...") message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    UIAlertAction *photographicAction = [UIAlertAction actionWithTitle:(isChinese?@"拍照":@"Take a picture") style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        [weakself openSystemPhotoAlbum:UIImagePickerControllerSourceTypeCamera];
    }];
    UIAlertAction *photoAction = [UIAlertAction actionWithTitle:(isChinese?@"从手机相册中选择":@"Open the album") style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        [weakself openSystemPhotoAlbum:UIImagePickerControllerSourceTypePhotoLibrary];
    }];
    UIAlertAction *cancelAction = [UIAlertAction actionWithTitle:LLLLLL(@"Cancel") style:UIAlertActionStyleCancel handler:nil];
    [alertController addAction:photographicAction];
    [alertController addAction:photoAction];
    [alertController addAction:cancelAction];
    [[self myViewController] presentViewController:alertController animated:YES completion:nil];
}
- (void)openSystemPhotoAlbum:(UIImagePickerControllerSourceType)sourceType {
    UIViewController *vc = [self myViewController];
    if (sourceType == UIImagePickerControllerSourceTypeCamera && ![UIImagePickerController isSourceTypeAvailable:UIImagePickerControllerSourceTypeCamera]) {
        UIAlertController* actionSheet = [UIAlertController alertControllerWithTitle:LLLLLL(@"Tips") message:([self isChinese]?@"该设备不支持拍照！":@"The device does not support taking pictures!") preferredStyle:UIAlertControllerStyleAlert];
        UIAlertAction *cancelAct = [UIAlertAction actionWithTitle:LLLLLL(@"AlertButton") style:UIAlertActionStyleCancel handler:^(UIAlertAction * _Nonnull action) {
        }];
        [actionSheet addAction:cancelAct];
        [vc presentViewController:actionSheet animated:YES completion:nil];
        return;
    }
    // 相机权限只对"拍照"判断（原来对"相册"也判断相机权限，相机被拒后连相册都打不开）。
    if (sourceType == UIImagePickerControllerSourceTypeCamera) {
        AVAuthorizationStatus authStatus = [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeVideo];
        if (authStatus == AVAuthorizationStatusRestricted || authStatus == AVAuthorizationStatusDenied) {
            [self qxq_showCameraDeniedAlertOn:vc];
            return;
        }
        // 第一次使用：原来不等用户选择就直接打开相机，用户点"不允许"后相机仍然打开，黑屏、拍照无效。
        // 改为先弹系统权限框，允许后才打开相机；不允许就不打开，并提示去设置里开启。
        if (authStatus == AVAuthorizationStatusNotDetermined) {
            __weak typeof(self) ws = self;
            [AVCaptureDevice requestAccessForMediaType:AVMediaTypeVideo completionHandler:^(BOOL granted) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (granted) {
                        [ws qxq_presentImagePicker:sourceType on:[ws myViewController]];
                    } else {
                        [ws qxq_showCameraDeniedAlertOn:[ws myViewController]];
                    }
                });
            }];
            return;
        }
    }
    [self qxq_presentImagePicker:sourceType on:vc];
}

- (void)qxq_showCameraDeniedAlertOn:(UIViewController *)vc {
    UIAlertController* actionSheet = [UIAlertController alertControllerWithTitle:LLLLLL(@"Tips") message:([self isChinese]?@"请在iPhone的”设置-隐私-相机“选项中允许零阅使用相机权限":@"Please allow zero access to the camera in the Settings - Privacy - Camera option on your iPhone") preferredStyle:UIAlertControllerStyleAlert];
    UIAlertAction *cancelAct = [UIAlertAction actionWithTitle:LLLLLL(@"AlertButton") style:UIAlertActionStyleCancel handler:^(UIAlertAction * _Nonnull action) {
    }];
    [actionSheet addAction:cancelAct];
    // 2026-11-11 加"去设置"按钮：拒绝过一次后系统不会再弹权限框，只能去设置里打开
    UIAlertAction *settingAct = [UIAlertAction actionWithTitle:LLLLLL(@"Settings") style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        NSURL *url = [NSURL URLWithString:UIApplicationOpenSettingsURLString];
        if (url) [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
    }];
    [actionSheet addAction:settingAct];
    [vc presentViewController:actionSheet animated:YES completion:nil];
}

- (void)qxq_presentImagePicker:(UIImagePickerControllerSourceType)sourceType on:(UIViewController *)vc {
    if (!vc) return;
    UIImagePickerController *pickerController = [[UIImagePickerController alloc] init];
    pickerController.delegate = self;
    pickerController.sourceType = sourceType;
    // 2026-11-11 头像、群头像、投诉、反馈都走这里，只允许图片：明确限定，避免选到视频
    pickerController.mediaTypes = @[@"public.image"];
    pickerController.allowsEditing = YES;
    pickerController.modalTransitionStyle = UIModalTransitionStyleFlipHorizontal;
    [vc presentViewController:pickerController animated:YES completion:nil];
}

- (void)imagePickerController:(UIImagePickerController *)picker didFinishPickingMediaWithInfo:(NSDictionary<NSString *,id> *)info {
    UIImage *img = info[UIImagePickerControllerEditedImage] ?: info[UIImagePickerControllerOriginalImage];
    // 2026-11-11 取不到图片（选到的不是图片）时不回调，原来会把 nil 交给上传，传上去一个空文件
    if (!img) {
        [picker dismissViewControllerAnimated:YES completion:nil];
        return;
    }
    WS(weakself)
    dispatch_async(dispatch_get_main_queue(), ^{
        if (weakself.imagePikerCallBack) {
            weakself.imagePikerCallBack(img);
        }
    });
    [picker dismissViewControllerAnimated:YES completion:nil];
}

- (void)imagePickerControllerDidCancel:(UIImagePickerController *)picker {
    [picker dismissViewControllerAnimated:YES completion:nil];
}


#pragma mark 获取当前屏幕显示的viewcontroller
- (UIViewController *)myViewController {
    // 定义一个变量存放当前屏幕显示的viewcontroller
    UIViewController *result = nil;
    // 得到当前应用程序的主要窗口
    UIWindow * window = [[UIApplication sharedApplication] keyWindow];
    // windowLevel是在 Z轴 方向上的窗口位置，默认值为UIWindowLevelNormal
    if (window.windowLevel != UIWindowLevelNormal)    {
        // 获取应用程序所有的窗口
        NSArray *windows = [[UIApplication sharedApplication] windows];
        for(UIWindow * tmpWin in windows)        {
            // 找到程序的默认窗口（正在显示的窗口）
            if (tmpWin.windowLevel == UIWindowLevelNormal)            {
                // 将关键窗口赋值为默认窗口
                window = tmpWin;
                break;
            }
        }
    }
    // 获取窗口的当前显示视图
    UIView *frontView = [[window subviews] objectAtIndex:0];
    // 获取视图的下一个响应者，UIView视图调用这个方法的返回值为UIViewController或它的父视图
    id nextResponder = [frontView nextResponder];
    // 判断显示视图的下一个响应者是否为一个UIViewController的类对象
    if ([nextResponder isKindOfClass:[UIViewController class]]) {
        result = nextResponder;
    } else {
        result = window.rootViewController;
    }
    return result;

}
/**
 *  验证码倒计时
 */                           
- (void)handleTimer:(UIButton*)sender {
//    __block int timeout = 60; //倒计时时间
//    dispatch_queue_t queue = dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0);
//    dispatch_source_t _timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0,queue);
//    dispatch_source_set_timer(_timer,dispatch_walltime(NULL, 0),1.0*NSEC_PER_SEC, 0); //每秒执行
//    dispatch_source_set_event_handler(_timer, ^{
//        if(timeout <= 0) { //倒计时结束，关闭
//            dispatch_source_cancel(_timer);
//            dispatch_async(dispatch_get_main_queue(), ^{
//                //设置界面的按钮显示 根据自己需求设置
//                [sender setTitle:@"重新获取" forState:UIControlStateNormal];
//                [sender setTitleColor:RGBA(0xff4845) forState:UIControlStateNormal];
//                sender.backgroundColor = [UIColor clearColor];
//                sender.userInteractionEnabled = YES;
//            });
//        }else {
//            int seconds = timeout % 61;
//            NSString *strTime = [NSString stringWithFormat:@"%.2d", seconds];
//            dispatch_async(dispatch_get_main_queue(), ^{
//                //设置界面的按钮显示 根据自己需求设置
//                [sender setTitle:[NSString stringWithFormat:@"%@s",strTime] forState:UIControlStateNormal];
//                [sender setTitleColor:RGBA(0x222222) forState:UIControlStateNormal];
//                sender.userInteractionEnabled = NO;
//                sender.backgroundColor = [UIColor clearColor];
//            });
//            timeout --;
//        }
//    });
//    dispatch_resume(_timer);
    
    __block int timeout = 60; //倒计时时间
    NSTimer *timer = [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer * _Nonnull timer) {
        if (timeout <= 0) {
            [sender setTitle:LLLLLL(@"Reacquire") forState:UIControlStateNormal];
            [sender setTitleColor:RGBA(0xff4845) forState:UIControlStateNormal];
            sender.backgroundColor = [UIColor clearColor];
            sender.userInteractionEnabled = YES;
            if (timer != nil) {
                [timer invalidate];
                timer = nil;
            }
        }else {
            [sender setTitle:UNString(@"%.2ds", timeout % 61) forState:UIControlStateNormal];
            [sender setTitleColor:RGBA(0x222222) forState:UIControlStateNormal];
            sender.userInteractionEnabled = NO;
            sender.backgroundColor = UIColor.clearColor;
        }
        timeout--;
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
    timer.fireDate = NSDate.distantPast;
}

#pragma mark - 清除缓存

// 2026-11-11 "清除缓存"原来调用 clearAllMessages:YES，把所有聊天记录和会话（含置顶/免打扰）都删了。
// 现在只清真正的缓存，聊天记录、会话设置、登录信息都不动：
// - 图片缓存（SDWebImage 内存 + 磁盘，头像/图片会按需重新下载）
// - Library/Caches 下的 download（媒体下载临时目录）、EGAudioVideo（音视频临时文件）
// - tmp 目录（视频导出、合并转发语音等临时文件）
// - 网络请求缓存（NSURLCache）、网页缓存（只清缓存类型，不清 Cookie/LocalStorage，不会导致网页登录失效）
// 不清：Library/Caches/Patch（表情贴纸，启动时从 bundle 拷贝过去，删了要重启 App 才恢复）、数据库、Documents 下的聊天文件。
- (void)clearAppCacheCompletion:(void (^)(void))completion {
    void (^finish)(void) = ^{
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion) completion();
        });
    };
    [[SDImageCache sharedImageCache] clearMemory];
    [[NSURLCache sharedURLCache] removeAllCachedResponses];
    NSSet *webTypes = [NSSet setWithArray:@[WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache]];
    [[WKWebsiteDataStore defaultDataStore] removeDataOfTypes:webTypes
                                             modifiedSince:[NSDate dateWithTimeIntervalSince1970:0]
                                         completionHandler:^{}];
    [[SDImageCache sharedImageCache] clearDiskOnCompletion:^{
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            NSFileManager *fm = [NSFileManager defaultManager];
            NSString *caches = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject;
            for (NSString *name in @[@"download", @"EGAudioVideo"]) {
                NSString *path = [caches stringByAppendingPathComponent:name];
                if ([fm fileExistsAtPath:path]) {
                    [fm removeItemAtPath:path error:nil];
                }
            }
            NSString *tmp = NSTemporaryDirectory();
            for (NSString *name in [fm contentsOfDirectoryAtPath:tmp error:nil] ?: @[]) {
                [fm removeItemAtPath:[tmp stringByAppendingPathComponent:name] error:nil];
            }
            finish();
        });
    }];
}

// 2026-11-12 计算"清除缓存"能清掉的大小，范围与 clearAppCacheCompletion: 完全一致：
// SDWebImage 磁盘缓存 + Library/Caches/download + Library/Caches/EGAudioVideo + tmp 目录。
// （内存缓存、NSURLCache、WebView 缓存不计入：前两者大小不准或很小，WebView 缓存拿不到大小。）
// 在后台线程遍历文件，completion 在主线程回调，参数为字节数。
- (void)calculateAppCacheSizeCompletion:(void (^)(unsigned long long bytes))completion {
    [[SDImageCache sharedImageCache] calculateSizeWithCompletionBlock:^(NSUInteger fileCount, NSUInteger imageBytes) {
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            unsigned long long total = imageBytes;
            NSString *caches = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject;
            NSMutableArray<NSString *> *dirs = [NSMutableArray array];
            if (caches.length) {
                [dirs addObject:[caches stringByAppendingPathComponent:@"download"]];
                [dirs addObject:[caches stringByAppendingPathComponent:@"EGAudioVideo"]];
            }
            if (NSTemporaryDirectory().length) {
                [dirs addObject:NSTemporaryDirectory()];
            }
            for (NSString *dir in dirs) {
                total += [self qxq_folderSizeAtPath:dir];
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                if (completion) completion(total);
            });
        });
    }];
}

- (unsigned long long)qxq_folderSizeAtPath:(NSString *)path {
    NSURL *url = [NSURL fileURLWithPath:path isDirectory:YES];
    NSArray<NSURLResourceKey> *keys = @[NSURLIsRegularFileKey, NSURLTotalFileAllocatedSizeKey, NSURLFileSizeKey];
    NSDirectoryEnumerator *en = [[NSFileManager defaultManager] enumeratorAtURL:url
                                                     includingPropertiesForKeys:keys
                                                                        options:0
                                                                   errorHandler:^BOOL(NSURL *u, NSError *e) { return YES; }];
    unsigned long long size = 0;
    for (NSURL *fileURL in en) {
        NSDictionary<NSURLResourceKey, id> *values = [fileURL resourceValuesForKeys:keys error:nil];
        if (![values[NSURLIsRegularFileKey] boolValue]) continue;
        NSNumber *n = values[NSURLTotalFileAllocatedSizeKey] ?: values[NSURLFileSizeKey];
        size += n.unsignedLongLongValue;
    }
    return size;
}

/// 2026-11-12 缓存大小显示文字：0 显示"0 KB"，不足 1MB 显示 KB，不足 1GB 显示 MB，其余显示 GB。
- (NSString *)cacheSizeText:(unsigned long long)bytes {
    double kb = bytes / 1024.0;
    if (kb < 1) return @"0 KB";
    if (kb < 1024) return [NSString stringWithFormat:@"%.0f KB", kb];
    double mb = kb / 1024.0;
    if (mb < 1024) return [NSString stringWithFormat:@"%.1f MB", mb];
    return [NSString stringWithFormat:@"%.2f GB", mb / 1024.0];
}

#pragma mark - 验证码倒计时（跨页面保留）

static const NSInteger kQXQCodeCountdownSeconds = 60;
static char kQXQCodeCountdownTimerKey;

- (NSString *)qxq_codeDeadlineDefaultsKey:(NSString *)key {
    NSString *uid = [NSUserDefaults.standardUserDefaults stringForKey:@"savedUserId"] ?: @"";
    return [NSString stringWithFormat:@"QXQCodeDeadline_%@_%@", uid, key ?: @""];
}

- (NSInteger)codeCountdownRemainingForKey:(NSString *)key {
    if (key.length == 0) return 0;
    NSTimeInterval deadline = [NSUserDefaults.standardUserDefaults doubleForKey:[self qxq_codeDeadlineDefaultsKey:key]];
    if (deadline <= 0) return 0;
    NSTimeInterval left = deadline - [NSDate date].timeIntervalSince1970;
    if (left <= 0) return 0;
    // 用户改了系统时间时不让剩余时间超过 60 秒
    return MIN((NSInteger)ceil(left), kQXQCodeCountdownSeconds);
}

- (void)startCodeCountdownForKey:(NSString *)key button:(UIButton *)sender {
    if (key.length) {
        NSTimeInterval deadline = [NSDate date].timeIntervalSince1970 + kQXQCodeCountdownSeconds;
        [NSUserDefaults.standardUserDefaults setDouble:deadline forKey:[self qxq_codeDeadlineDefaultsKey:key]];
    }
    [self resumeCodeCountdownForKey:key button:sender];
}

- (void)resumeCodeCountdownForKey:(NSString *)key button:(UIButton *)sender {
    if (!sender) return;
    if (![NSThread isMainThread]) {
        // 网络回调可能不在主线程，UI 和定时器统一放主线程
        dispatch_async(dispatch_get_main_queue(), ^{
            [self resumeCodeCountdownForKey:key button:sender];
        });
        return;
    }
    // 同一个按钮上已有的倒计时先停掉，避免两个定时器同时改按钮
    NSTimer *old = objc_getAssociatedObject(sender, &kQXQCodeCountdownTimerKey);
    [old invalidate];
    objc_setAssociatedObject(sender, &kQXQCodeCountdownTimerKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    if ([self codeCountdownRemainingForKey:key] <= 0) {
        return; // 没有进行中的倒计时，按钮保持原样
    }
    __weak typeof(self) weakSelf = self;
    __weak UIButton *weakButton = sender;
    void (^tick)(NSTimer *) = ^(NSTimer *t) {
        UIButton *btn = weakButton;
        if (!btn || !weakSelf) { // 页面已释放，停止
            [t invalidate];
            return;
        }
        NSInteger left = [weakSelf codeCountdownRemainingForKey:key];
        if (left <= 0) {
            [t invalidate];
            objc_setAssociatedObject(btn, &kQXQCodeCountdownTimerKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [btn setTitle:LLLLLL(@"Reacquire") forState:UIControlStateNormal];
            [btn setTitleColor:RGBA(0xff4845) forState:UIControlStateNormal];
            btn.backgroundColor = UIColor.clearColor;
            btn.userInteractionEnabled = YES;
        } else {
            [btn setTitle:UNString(@"%.2lds", (long)left) forState:UIControlStateNormal];
            [btn setTitleColor:RGBA(0x222222) forState:UIControlStateNormal];
            btn.userInteractionEnabled = NO;
            btn.backgroundColor = UIColor.clearColor;
        }
    };
    NSTimer *timer = [NSTimer timerWithTimeInterval:1.0 repeats:YES block:tick];
    // 按钮持有定时器（关联对象），定时器只弱引用按钮，不形成循环引用；按钮释放时下一次触发自动 invalidate
    objc_setAssociatedObject(sender, &kQXQCodeCountdownTimerKey, timer, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
    tick(timer); // 立即刷新一次，进入页面不闪"获取验证码"
}






#pragma mark - 手机通讯录相关


// 该手机号是否是通讯录的好友
- (BOOL)isAddressBookContact:(NSString *)targetPhone {
    if (self.allContacts.count <= 0) {
        return NO;
    }
    for (NSString *phone in self.allContacts) {
        if ([targetPhone isEqualToString:phone]) {
            return YES;
        }
    }
    return NO;
}

- (NSMutableArray *)allContacts {
    if (!_allContacts) {
        _allContacts = NSMutableArray.new;
    }return _allContacts;
}

- (void)getMyAddressBook {
    [self.allContacts removeAllObjects];
    dispatch_async(dispatch_get_global_queue(0, 0), ^{
        CNContactFetchRequest *fetchRequest = [[CNContactFetchRequest alloc] initWithKeysToFetch:@[CNContactPhoneNumbersKey]];
        WS(weakself)
        [CNContactStore.new enumerateContactsWithFetchRequest:fetchRequest error:nil usingBlock:^(CNContact * _Nonnull contact, BOOL * _Nonnull stop) {
            dispatch_async(dispatch_get_main_queue(), ^{
                for (CNLabeledValue *labelValue in contact.phoneNumbers) {
                    CNPhoneNumber *phoneNumber = labelValue.value;
                    NSString *phoneValue = phoneNumber.stringValue;
                    phoneValue = [phoneValue stringByReplacingOccurrencesOfString:@"+86" withString:@""];
                    phoneValue = [phoneValue stringByReplacingOccurrencesOfString:@"-" withString:@""];
                    phoneValue = [phoneValue stringByReplacingOccurrencesOfString:@" " withString:@""];
                    
                    [weakself.allContacts addObject:phoneValue];
                }
//                NSLog(@"allContacts====%@",weakself.allContacts);
            });
        }];
    });
}


@end
