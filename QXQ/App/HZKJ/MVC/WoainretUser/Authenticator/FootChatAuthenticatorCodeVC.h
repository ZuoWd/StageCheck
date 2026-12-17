//
//  FootChatAuthenticatorCodeVC.h
//  WildFireChat
//
//  2026-11-27 Authenticator 双重验证：输入 6 位动态码的页面。
//  传了 secret/otpauthUri 时，上方先显示绑定二维码和密钥（首次绑定、换绑）。
//  登录第二步、设置页开启/换绑/关闭共用这个页面，提交后做什么由 submitHandler 决定。
//

#import "QABWJEFDOCYMainVC.h"

NS_ASSUME_NONNULL_BEGIN

/// success=YES 时页面不做任何事（由调用方负责跳转）；NO 时显示 errorMessage（可为 nil），清空输入，允许重试。
typedef void (^FootChatAuthenticatorSubmitDone)(BOOL success, NSString * _Nullable errorMessage);

@interface FootChatAuthenticatorCodeVC : QABWJEFDOCYMainVC

@property (nonatomic, copy) NSString *pageTitle;
/// 绑定密钥（BASE32）。不为空时显示二维码区域。只在内存里用，不打印、不保存。
@property (nonatomic, copy, nullable) NSString *secret;
@property (nonatomic, copy, nullable) NSString *otpauthUri;
/// 输入框上方的说明文字
@property (nonatomic, copy, nullable) NSString *hintText;
@property (nonatomic, copy, nullable) NSString *submitTitle;
@property (nonatomic, copy, nullable) void (^submitHandler)(NSString *code, FootChatAuthenticatorSubmitDone done);

/// 2026-11-27 二维码/挑战过期刷新。
/// 当前挑战。刷新后会被替换，submitHandler 里请读 vc.challengeToken，不要提前保存。
@property (nonatomic, copy, nullable) NSString *challengeToken;
/// 有效期（秒），对应接口的 expiresIn。<=0 时不倒计时。
@property (nonatomic, assign) NSInteger expiresIn;
/// 过期后点“刷新”时调用。completion 传新挑战（challengeToken、secret、otpauthUri、expiresIn）就地刷新；
/// 传 errorMessage 提示错误；两者都传 nil 表示调用方已自行处理（如返回上一页）。为 nil 时按钮改为“返回重新操作”。
@property (nonatomic, copy, nullable) void (^refreshHandler)(void (^completion)(NSDictionary * _Nullable challenge, NSString * _Nullable errorMessage));

/// 服务端返回 1202（挑战过期/已失效）时由调用方调用，进入过期状态并显示刷新按钮。
- (void)markExpired;

/// 把双重验证接口的业务码转成提示文字
+ (NSString *)messageForErrorCode:(int)errCode message:(nullable NSString *)message;

@end

NS_ASSUME_NONNULL_END
