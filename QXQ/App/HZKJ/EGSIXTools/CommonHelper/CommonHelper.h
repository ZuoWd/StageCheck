//
//  CommonHelper.h
//  QXQ
//
//  Created by Loooooo on 10/8/23.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef void(^ImagePikerBlock)(UIImage *image);

@interface CommonHelper : NSObject

+ (instancetype)main;

- (BOOL)isChinese;

- (void)handleTimer:(UIButton*)sender;

/// 2026-11-11 清除缓存：只清图片缓存、临时文件、网络/网页缓存，不删聊天记录和会话设置。completion 在主线程回调。
- (void)clearAppCacheCompletion:(void (^)(void))completion;
/// 2026-11-12 计算清除缓存能清掉的大小（与 clearAppCacheCompletion: 范围一致），completion 在主线程回调。
- (void)calculateAppCacheSizeCompletion:(void (^)(unsigned long long bytes))completion;
/// 2026-11-12 把字节数转成 "12.3 MB" 这样的显示文字。
- (NSString *)cacheSizeText:(unsigned long long)bytes;

/// 2026-11-11 验证码倒计时（退出页面再进来仍然有效）。
/// 发送成功后调用 start：按 key 记下 60 秒截止时间（按当前登录用户区分，存 NSUserDefaults，杀掉 App 重进也有效）并开始倒计时。
/// 页面 viewDidLoad 里调用 resume：截止时间未到就接着倒计时，按钮不可点。
/// 定时器只弱引用按钮，页面释放后自动停止，不会因页面退出崩溃。
- (void)startCodeCountdownForKey:(NSString *)key button:(UIButton *)sender;
- (void)resumeCodeCountdownForKey:(NSString *)key button:(UIButton *)sender;
/// 剩余秒数，0 表示可以重新发送
- (NSInteger)codeCountdownRemainingForKey:(NSString *)key;

- (void)updateAppSuccess:(void(^)(BOOL isUpdate))success;
/// 2026-12-09 只拉 /global_config 的官网地址并保存（不弹更新），完成后主线程回调。
- (void)refreshWebsiteLinks:(void(^)(void))completion;
@property (nonatomic, strong) NSString *iosVersion;
@property (nonatomic, strong) NSString *iosPath;


- (void)sendArea:(NSString *)area phone:(NSString *)phone  button:(UIButton *)btn;
// 发送邮箱验证码
- (void)sendEmailCode:(NSString *)email  button:(UIButton *)btn;
- (void)sendEmailCodeForForget:(NSString *)email button:(UIButton *)btn;

- (void)sendResetCode:(NSString *)phone button:(UIButton *)btn;

- (void)sendForgetCode:(NSString *)phone button:(UIButton *)btn;
// 忘记密码用户发送验证码2  0108
- (void)sendForgetCode:(NSString *)phone area:(NSString *)area button:(UIButton *)btn;



// 安全锁  忘记数字密码
- (void)send_reset_device_code_button:(UIButton *)btn type:(int)type;


- (void)loyout;

#pragma mark - -------- 手机通讯录 模块  ----------


@property (nonatomic, strong) NSMutableArray *allContacts;
- (void)getMyAddressBook;
- (BOOL)isAddressBookContact:(NSString *)targetPhone;



#pragma mark - -------- 公共方法 模块  ----------

- (NSString *)onlineStatusDesc:(long long)mobileLastSeen;


- (NSString *)contactOnlineStatusDesc:(long long)mobileLastSeen;

- (NSString *)customerPlatform:(NSString *)plt;
/// 在线时的显示文字："在线（iPhone、Mac）"；取不到设备名时只显示"在线"。
- (NSString *)onlineTextWithPlatform:(NSString *)plt;

#pragma mark - -------- 通用 模块  ----------

- (NSString *)getAudioOrVideoPath;



@property (copy,nonatomic) ImagePikerBlock imagePikerCallBack;
/**
 *  打开相册或者相机
 */
- (void)showImagePikerWithimageBlock:(ImagePikerBlock)imageBlock;







#pragma mark - 安全锁相关接口



@end

NS_ASSUME_NONNULL_END
