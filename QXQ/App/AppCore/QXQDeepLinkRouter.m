//
//  QXQDeepLinkRouter.m
//  QXQ
//

#import "QXQDeepLinkRouter.h"

#import "FootChatFriendInfoVC.h"
#import "FootChatGroupInfoQrVC.h"
#import "FootChatMemberInfoVC.h"
#import "FootChatNormalQrcodeVC.h"
#import "FootChatScanQrVC.h"
#import "PCLoginConfirmViewController.h"

@implementation QXQDeepLinkRouter

- (BOOL)handleURLString:(NSString *)urlString
   navigationController:(UINavigationController *)navigationController {
    NSLog(@"扫码结束后==%@", urlString);
    BOOL isChinese = [CommonHelper.main isChinese];

    if ([urlString rangeOfString:@"wildfirechat://user" options:NSCaseInsensitiveSearch].location == 0) {
        NSArray<NSString *> *results = [urlString componentsSeparatedByString:@"####"];
        if (results.count <= 1) {
            [SVProgressHUD showErrorWithStatus:(isChinese ? @"该二维码已过期，请重新生成" : @"The QR code has expired. Please re-create it")];
            [SVProgressHUD dismissWithDelay:1.0];
            return YES;
        }
        if (results.count == 2) {
            NSInteger expirationTime = results.lastObject.integerValue;
            NSInteger currentTime = NSDate.date.timeIntervalSince1970;
            if (currentTime > expirationTime) {
                [SVProgressHUD showErrorWithStatus:(isChinese ? @"该二维码已过期，请重新生成" : @"The QR code has expired. Please re-create it")];
                [SVProgressHUD dismissWithDelay:1.0];
                return YES;
            }
        }

        NSURLComponents *components = [NSURLComponents componentsWithString:results.firstObject];
        NSString *userId = components.path.lastPathComponent;
        if (userId.length == 0) {
            [SVProgressHUD showErrorWithStatus:(isChinese ? @"该二维码存在问题" : @"There are problems with the QR code")];
            [SVProgressHUD dismissWithDelay:1.0];
            return YES;
        }

        if ([[FootChatIMService sharedWFCIMService] isMyFriend:userId]) {
            FootChatMemberInfoVC *controller = FootChatMemberInfoVC.new;
            controller.hidesBottomBarWhenPushed = YES;
            controller.userId = userId;
            [navigationController pushViewController:controller animated:YES];
        } else {
            FootChatFriendInfoVC *controller = FootChatFriendInfoVC.new;
            controller.hidesBottomBarWhenPushed = YES;
            controller.userId = userId;
            [navigationController pushViewController:controller animated:YES];
        }
        return YES;
    }

    if ([urlString rangeOfString:@"wildfirechat://group" options:NSCaseInsensitiveSearch].location == 0) {
        NSURLComponents *components = [NSURLComponents componentsWithString:urlString];
        NSString *groupId = components.path.lastPathComponent;

        FootChatGroupInfoQrVC *controller = FootChatGroupInfoQrVC.new;
        controller.groupId = groupId;
        controller.sourceType = GroupMemberSource_QrCode;
        controller.hidesBottomBarWhenPushed = YES;
        [navigationController pushViewController:controller animated:YES];
        return YES;
    }

    if ([urlString rangeOfString:@"wildfirechat://pcsession" options:NSCaseInsensitiveSearch].location == 0) {
        NSURL *url = [NSURL URLWithString:urlString];
        NSString *sessionId = url.lastPathComponent;
        NSMutableDictionary<NSString *, NSString *> *parameters = [[NSMutableDictionary alloc] initWithCapacity:2];
        NSURLComponents *components = [[NSURLComponents alloc] initWithString:urlString];
        [components.queryItems enumerateObjectsUsingBlock:^(NSURLQueryItem *item, NSUInteger idx, BOOL *stop) {
            if (item.name && item.value) {
                parameters[item.name] = item.value;
            }
        }];

        PCLoginConfirmViewController *controller = [[PCLoginConfirmViewController alloc] init];
        controller.sessionId = sessionId;
        controller.platform = [parameters[@"platform"] intValue];
        controller.modalPresentationStyle = UIModalPresentationFullScreen;
        [navigationController presentViewController:controller animated:YES completion:nil];
        return YES;
    }

    return NO;
}

- (void)showQRCodeFromNavigationController:(UINavigationController *)navigationController
                                      type:(int)type
                                    target:(NSString *)target {
    FootChatNormalQrcodeVC *controller = FootChatNormalQrcodeVC.new;
    controller.qrType = type;
    controller.target = target;
    [navigationController pushViewController:controller animated:YES];
}

- (void)scanQRCodeFromNavigationController:(UINavigationController *)navigationController {
    FootChatScanQrVC *controller = FootChatScanQrVC.new;
    controller.libraryType = SLT_Native;
    controller.scanCodeType = SCT_QRCode;
    controller.style = [StyleDIY qqStyle];
    controller.isVideoZoom = YES;
    controller.hidesBottomBarWhenPushed = YES;

    __weak typeof(self) weakSelf = self;
    controller.scanResult = ^(NSString *result) {
        [weakSelf handleURLString:result navigationController:navigationController];
    };
    [navigationController pushViewController:controller animated:YES];
}

@end
