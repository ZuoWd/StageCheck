//
//  QXQServiceRegistry.h
//  QXQ
//
//  Centralizes process-wide service setup used during application launch.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface QXQServiceRegistry : NSObject

/// Configures chat, socket and application service providers.
- (void)configureCoreServicesWithDelegate:(id)delegate;

/// Starts optional process-wide services such as analytics and cache cleanup.
- (void)startAuxiliaryServices;

/// Stops services that need an explicit shutdown hook.
- (void)stopServices;

/// 2026-11-17 根据当前 savedUserId 更新 Sentry 的 user.id，登录成功和退出登录后调用。
+ (void)updateSentryUserFromCurrentLogin;

@end

NS_ASSUME_NONNULL_END
