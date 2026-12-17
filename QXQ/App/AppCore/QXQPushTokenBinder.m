//
//  QXQPushTokenBinder.m
//  QXQ
//

#import "QXQPushTokenBinder.h"

#import "AppService.h"

@implementation QXQPushTokenBinder

- (void)registerDeviceToken:(NSData *)deviceToken {
    if (deviceToken.length == 0) {
        return;
    }

    const unsigned char *bytes = deviceToken.bytes;
    NSMutableString *hexToken = [NSMutableString stringWithCapacity:deviceToken.length * 2];
    for (NSUInteger index = 0; index < deviceToken.length; index++) {
        [hexToken appendFormat:@"%02x", bytes[index]];
    }

    [FootChatNetworkService sharedInstance].pushToken = hexToken;
    if ([[NSUserDefaults standardUserDefaults] objectForKey:@"savedToken"]) {
        NSString *bundleIdentifier = NSBundle.mainBundle.bundleIdentifier ?: @"";
        [[AppService sharedAppService] userBindIos:@{@"deviceToken": hexToken,
                                                     @"topic": bundleIdentifier}
                                           success:^{
        } error:^(int errCode, NSString *message) {
        }];
    }
}

@end
