//
//  QXQPushTokenBinder.h
//  QXQ
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Converts and binds the APNs device token used by the messaging service.
@interface QXQPushTokenBinder : NSObject
- (void)registerDeviceToken:(NSData *)deviceToken;
@end

NS_ASSUME_NONNULL_END
