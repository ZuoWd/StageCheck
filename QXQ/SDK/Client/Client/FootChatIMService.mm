//
//  FootChatIMService.mm
//  WFChatClient
//
//  Created by heavyrain on 2017/11/5.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import <AVFoundation/AVFoundation.h>
#import "FootChatIMService.h"
#import "FootChatMediaMessageContent.h"
#import <objc/runtime.h>
// 2026-11-22 占位消息真正发出时改用发出那一刻的时间（sendHttpMessage: 里用、qxq_sendMedia 里设）
static char kQXQUseSendMomentTimeKey;
#import "FootChatNetworkService.h"
#import "FootChatGroupSearchInfo.h"
#import "FootChatUnknownMessageContent.h"
#import "FootChatRecallMessageContent.h"
#import "FootChatMarkUnreadMessageContent.h"
#import "wav_amr.h"
#import "FootChatUserOnlineState.h"
#import "WFAFNetworking.h"
#import "FootChatRawMessageContent.h"
#import "FootChatTextMessageContent.h"
#import "FootChatImageMessageContent.h"
#import "FootChatFileMessageContent.h"
#import "FootChatNetworkService.h"
#import <MobileCoreServices/MobileCoreServices.h>
#import <ImageIO/ImageIO.h>
#import <objc/message.h>
#import "FootChatClientService.h"
#import "FootChatTypingMessageContent.h"
#import "FootChatConversationStore.h"
#import "FootChatSocketService.h"
#import "FootChatMessageContentFactory.h"
#import "FootChatVideoMessageContent.h"
#import "FootChatFileMessageContent.h"
#import "FootChatStickerMessageContent.h"
#import "FootChatJSONHelper.h"
#import "Common.h"
#import "FootChatCardMessageContent.h"
#import "FootChatCardMessageContent.h"
#import "FootChatSoundMessageContent.h"
#import "FootChatCompositeMessageContent.h"
#import "FootChatUtilities.h"

NSString *kSendingMessageStatusUpdated = @"kSendingMessageStatusUpdated";
NSString *kUploadMediaMessageProgresse = @"kUploadMediaMessageProgresse";
NSString *kConnectionStatusChanged = @"kConnectionStatusChanged";
NSString *kReceiveMessages = @"kReceiveMessages";
NSString *kRecallMessages = @"kRecallMessages";
NSString *kDeleteMessages = @"kDeleteMessages";

static void FootChatPostMediaUploadProgress(FootChatMessage *message, float progress) {
    if (!message || message.messageId == 0) {
        return;
    }
    float normalizedProgress = MAX(0.0f, MIN(1.0f, progress));
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:kUploadMediaMessageProgresse
                                                            object:@(message.messageId)
                                                          userInfo:@{@"progress": @(normalizedProgress),
                                                                     @"finish": @NO}];
    });
}
NSString *kMessageDelivered = @"kMessageDelivered";
NSString *kMessageReaded = @"kMessageReaded";
NSString *kMessageUpdated = @"kMessageUpdated";

// errorMessage 为服务端返回的失败原因（如"对方不是你的好友"），可为 nil；通过 userInfo[@"errorMessage"] 下发给界面。
static void PostSendingFailureStatusWithMessage(FootChatMessage *message, int errorCode, NSString *errorMessage) {
    if (!message.messageId) {
        return;
    }
    NSMutableDictionary *userInfo = [@{
        @"status": @(Message_Status_Send_Failure),
        @"message": message,
        @"errorCode": @(errorCode)
    } mutableCopy];
    if ([errorMessage isKindOfClass:NSString.class] && errorMessage.length > 0) {
        userInfo[@"errorMessage"] = errorMessage;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:kSendingMessageStatusUpdated
                                                            object:@(message.messageId)
                                                          userInfo:userInfo];
    });
}

static void PostSendingFailureStatus(FootChatMessage *message, int errorCode) {
    PostSendingFailureStatusWithMessage(message, errorCode, nil);
}

static NSString *FootChatUserSettingStorageKey(UserSettingScope scope, NSString *key) {
    NSString *userId = [FootChatNetworkService sharedInstance].userId ?: @"";
    return [NSString stringWithFormat:@"FootChatUserSetting_%@_%ld_%@", userId, (long)scope, key ?: @""];
}

static NSString *FootChatUserSettingStoragePrefix(UserSettingScope scope) {
    NSString *userId = [FootChatNetworkService sharedInstance].userId ?: @"";
    return [NSString stringWithFormat:@"FootChatUserSetting_%@_%ld_", userId, (long)scope];
}

static NSMutableDictionary *FootChatExtraDictionaryForContent(FootChatMessageContent *content) {
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    if (content.extra.length == 0) {
        return result;
    }

    id extraObject = [FootChatJSONHelper jsonObjectFromString:content.extra];
    if ([extraObject isKindOfClass:NSDictionary.class]) {
        [result addEntriesFromDictionary:(NSDictionary *)extraObject];
    }
    return result;
}

// 从待上传文件降采样，避免完整解码大图；尺寸使用像素，不受屏幕 scale 影响。
static NSData *FootChatCreateImageMessageThumbnail(NSString *localPath, CGSize *originalSize) {
    if (localPath.length == 0) {
        return nil;
    }
    CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:localPath],
                                                       (__bridge CFDictionaryRef)@{(id)kCGImageSourceShouldCache: @NO});
    if (!source) {
        return nil;
    }
    NSDictionary *properties = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source, 0, NULL));
    CGFloat width = [properties[(id)kCGImagePropertyPixelWidth] doubleValue];
    CGFloat height = [properties[(id)kCGImagePropertyPixelHeight] doubleValue];
    NSInteger orientation = [properties[(id)kCGImagePropertyOrientation] integerValue];
    if (width <= 0 || height <= 0) {
        CFRelease(source);
        return nil;
    }
    NSDictionary *options = @{
        (id)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
        (id)kCGImageSourceCreateThumbnailWithTransform: @YES,
        // 气泡最大 220×240pt，3x 屏需约 720px；200px 会被放大 3 倍以上导致模糊。
        (id)kCGImageSourceThumbnailMaxPixelSize: @(MIN(720, MAX(width, height)))
    };
    CGImageRef thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)options);
    CFRelease(source);
    if (!thumbnail) {
        return nil;
    }
    NSMutableData *data = [NSMutableData data];
    CGImageDestinationRef destination = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)data,
                                                                        kUTTypeJPEG, 1, NULL);
    BOOL encoded = NO;
    if (destination) {
        CGImageDestinationAddImage(destination, thumbnail,
                                  (__bridge CFDictionaryRef)@{(id)kCGImageDestinationLossyCompressionQuality: @0.8});
        encoded = CGImageDestinationFinalize(destination);
        CFRelease(destination);
    }
    CGImageRelease(thumbnail);
    if (!encoded) {
        return nil;
    }
    if (originalSize) {
        // EXIF 5–8 的显示方向交换宽高，与生成的缩略图方向保持一致。
        *originalSize = (orientation >= 5 && orientation <= 8) ? CGSizeMake(height, width) : CGSizeMake(width, height);
    }
    return data;
}

static void FootChatFailMediaMessage(FootChatMessage *message, int errorCode, void(^errorBlock)(int)) {
    message.status = Message_Status_Send_Failure;
    [[FootChatIMService sharedWFCIMService] updateMessage:message.messageId status:Message_Status_Send_Failure];
    PostSendingFailureStatus(message, errorCode);
    if (errorBlock) {
        errorBlock(errorCode);
    }
}

@interface FootChatIMService ()
@property(nonatomic, strong)NSMutableDictionary<NSNumber *, Class> *MessageContentMaps;
@property(nonatomic, assign)BOOL defaultSilentWhenPCOnline;

@property(nonatomic, strong)NSMutableDictionary<NSString *, FootChatUserOnlineState*> *useOnlineCacheMap;
@property(nonatomic, strong)NSMutableDictionary<NSString *, FootChatUserOnlineStateModel*> *useOnlineCacheMap1;
// 2026-12-08 WS type=3 在线事件修订号（仅主线程读写），用于不让发出较早的 HTTP 查询覆盖期间收到的事件。
@property(nonatomic, assign)unsigned long long presenceRevision;
@property(nonatomic, strong)NSMutableDictionary<NSString *, NSNumber *> *presenceEventRevisions;
// 2026-12-10 每个用户已应用的最大 presence version（WS 和 /queryOtherDevices 共用），主线程。
@property(nonatomic, strong)NSMutableDictionary<NSString *, NSNumber *> *presenceAppliedVersions;

@property(nonatomic, assign)BOOL rawMessage;

//UploadModel or UploadTask
@property(nonatomic, strong)NSMutableDictionary<NSNumber *, NSObject *> *uploadingModelMap;
@end

static FootChatIMService *sharedSingleton = nil;


// 从本地视频文件截取第 0.5 秒附近的一帧，最长边不超过 720 像素，JPEG 0.8。失败返回 nil。
static NSData *FootChatSharpVideoCoverData(NSString *localPath) {
    if (localPath.length == 0) return nil;
    NSURL *url = [localPath hasPrefix:@"file://"] ? [NSURL URLWithString:localPath] : [NSURL fileURLWithPath:localPath];
    if (![[NSFileManager defaultManager] fileExistsAtPath:url.path]) return nil;
    AVAssetImageGenerator *gen = [AVAssetImageGenerator assetImageGeneratorWithAsset:[AVURLAsset assetWithURL:url]];
    gen.appliesPreferredTrackTransform = YES;
    gen.maximumSize = CGSizeMake(720, 720);
    NSError *error = nil;
    CGImageRef cg = [gen copyCGImageAtTime:CMTimeMakeWithSeconds(0.5, 600) actualTime:NULL error:&error];
    if (!cg) return nil;
    UIImage *image = [UIImage imageWithCGImage:cg];
    CGImageRelease(cg);
    return UIImageJPEGRepresentation(image, 0.8);
}

@implementation FootChatIMService
+ (instancetype)main { // 0308新增
    static dispatch_once_t once;
    static FootChatIMService *instance;
    dispatch_once(&once, ^{
        instance = [[FootChatIMService alloc] init];
    });
    return instance;
}
- (BOOL)isChinese {
    NSInteger language = [NSUserDefaults.standardUserDefaults integerForKey:@"CurrentLanguage"];
    if (language == 0) { // 0 跟随系统   1 中文   2 英文
        return [self systemLanguage];
    }else if (language == 1) {
        return YES;
    }else {
        return NO;
    }
}
- (BOOL)systemLanguage {
    NSArray *languages = [NSUserDefaults.standardUserDefaults objectForKey:@"AppleLanguages"];
    NSString *currentLang = [languages objectAtIndex:0];
    if ([currentLang containsString:@"zh-Hans"] || [currentLang containsString:@"zh-Hant"]) {
        return YES;
    }else {
        return NO;
    }
}
+ (FootChatIMService *)sharedWFCIMService {
    if (sharedSingleton == nil) {
        @synchronized (self) {
            if (sharedSingleton == nil) {
                sharedSingleton = [[FootChatIMService alloc] init];
                sharedSingleton.MessageContentMaps = [[NSMutableDictionary alloc] init];
                sharedSingleton.defaultSilentWhenPCOnline = YES;
                sharedSingleton.useOnlineCacheMap = [[NSMutableDictionary alloc] init];
                sharedSingleton.uploadingModelMap = [[NSMutableDictionary alloc] init];
                sharedSingleton.useOnlineCacheMap1 = [[NSMutableDictionary alloc] init];
            }
        }
    }

    return sharedSingleton;
}

- (void)useRawMessage {
    self.rawMessage = YES;
}

- (UIImage *)defaultThumbnailImage {
    if(!_defaultThumbnailImage) {
        NSData *thumbData = [[NSData alloc] initWithBase64EncodedString:@"/9j/4AAQSkZJRgABAQAAkACQAAD/4QCARXhpZgAATU0AKgAAAAgABQESAAMAAAABAAEAAAEaAAUAAAABAAAASgEbAAUAAAABAAAAUgEoAAMAAAABAAIAAIdpAAQAAAABAAAAWgAAAAAAAACQAAAAAQAAAJAAAAABAAKgAgAEAAAAAQAAAGSgAwAEAAAAAQAAAGQAAAAA/+0AOFBob3Rvc2hvcCAzLjAAOEJJTQQEAAAAAAAAOEJJTQQlAAAAAAAQ1B2M2Y8AsgTpgAmY7PhCfv/iEaxJQ0NfUFJPRklMRQABAQAAEZxhcHBsAgAAAG1udHJHUkFZWFlaIAfcAAgAFwAPAC4AD2Fjc3BBUFBMAAAAAG5vbmUAAAAAAAAAAAAAAAAAAAAAAAD21gABAAAAANMtYXBwbAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABWRlc2MAAADAAAAAeWRzY20AAAE8AAAIGmNwcnQAAAlYAAAAI3d0cHQAAAl8AAAAFGtUUkMAAAmQAAAIDGRlc2MAAAAAAAAAH0dlbmVyaWMgR3JheSBHYW1tYSAyLjIgUHJvZmlsZQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABtbHVjAAAAAAAAAB8AAAAMc2tTSwAAAC4AAAGEZGFESwAAADoAAAGyY2FFUwAAADgAAAHsdmlWTgAAAEAAAAIkcHRCUgAAAEoAAAJkdWtVQQAAACwAAAKuZnJGVQAAAD4AAALaaHVIVQAAADQAAAMYemhUVwAAABoAAANMa29LUgAAACIAAANmbmJOTwAAADoAAAOIY3NDWgAAACgAAAPCaGVJTAAAACQAAAPqcm9STwAAACoAAAQOZGVERQAAAE4AAAQ4aXRJVAAAAE4AAASGc3ZTRQAAADgAAATUemhDTgAAABoAAAUMamFKUAAAACYAAAUmZWxHUgAAACoAAAVMcHRQTwAAAFIAAAV2bmxOTAAAAEAAAAXIZXNFUwAAAEwAAAYIdGhUSAAAADIAAAZUdHJUUgAAACQAAAaGZmlGSQAAAEYAAAaqaHJIUgAAAD4AAAbwcGxQTAAAAEoAAAcuYXJFRwAAACwAAAd4cnVSVQAAADoAAAekZW5VUwAAADwAAAfeAFYBYQBlAG8AYgBlAGMAbgDhACAAcwBpAHYA4QAgAGcAYQBtAGEAIAAyACwAMgBHAGUAbgBlAHIAaQBzAGsAIABnAHIA5QAgADIALAAyACAAZwBhAG0AbQBhAC0AcAByAG8AZgBpAGwARwBhAG0AbQBhACAAZABlACAAZwByAGkAcwBvAHMAIABnAGUAbgDoAHIAaQBjAGEAIAAyAC4AMgBDHqUAdQAgAGgA7ABuAGgAIABNAOAAdQAgAHgA4QBtACAAQwBoAHUAbgBnACAARwBhAG0AbQBhACAAMgAuADIAUABlAHIAZgBpAGwAIABHAGUAbgDpAHIAaQBjAG8AIABkAGEAIABHAGEAbQBhACAAZABlACAAQwBpAG4AegBhAHMAIAAyACwAMgQXBDAEMwQwBDsETAQ9BDAAIABHAHIAYQB5AC0EMwQwBDwEMAAgADIALgAyAFAAcgBvAGYAaQBsACAAZwDpAG4A6QByAGkAcQB1AGUAIABnAHIAaQBzACAAZwBhAG0AbQBhACAAMgAsADIAwQBsAHQAYQBsAOEAbgBvAHMAIABzAHoA/AByAGsAZQAgAGcAYQBtAG0AYQAgADIALgAykBp1KHBwlo5RSV6mADIALgAygnJfaWPPj/DHfLwYACDWjMDJACCsELnIACAAMgAuADIAINUEuFzTDMd8AEcAZQBuAGUAcgBpAHMAawAgAGcAcgDlACAAZwBhAG0AbQBhACAAMgAsADIALQBwAHIAbwBmAGkAbABPAGIAZQBjAG4A4QAgAWEAZQBkAOEAIABnAGEAbQBhACAAMgAuADIF0gXQBd4F1AAgBdAF5AXVBegAIAXbBdwF3AXZACAAMgAuADIARwBhAG0AYQAgAGcAcgBpACAAZwBlAG4AZQByAGkAYwEDACAAMgAsADIAQQBsAGwAZwBlAG0AZQBpAG4AZQBzACAARwByAGEAdQBzAHQAdQBmAGUAbgAtAFAAcgBvAGYAaQBsACAARwBhAG0AbQBhACAAMgAsADIAUAByAG8AZgBpAGwAbwAgAGcAcgBpAGcAaQBvACAAZwBlAG4AZQByAGkAYwBvACAAZABlAGwAbABhACAAZwBhAG0AbQBhACAAMgAsADIARwBlAG4AZQByAGkAcwBrACAAZwByAOUAIAAyACwAMgAgAGcAYQBtAG0AYQBwAHIAbwBmAGkAbGZukBpwcF6mfPtlcAAyAC4AMmPPj/Blh072TgCCLDCwMOwwpDCsMPMw3gAgADIALgAyACAw1zDtMNUwoTCkMOsDkwO1A70DuQO6A8wAIAOTA7oDwQO5ACADkwOsA7wDvAOxACAAMgAuADIAUABlAHIAZgBpAGwAIABnAGUAbgDpAHIAaQBjAG8AIABkAGUAIABjAGkAbgB6AGUAbgB0AG8AcwAgAGQAYQAgAEcAYQBtAG0AYQAgADIALAAyAEEAbABnAGUAbQBlAGUAbgAgAGcAcgBpAGoAcwAgAGcAYQBtAG0AYQAgADIALAAyAC0AcAByAG8AZgBpAGUAbABQAGUAcgBmAGkAbAAgAGcAZQBuAOkAcgBpAGMAbwAgAGQAZQAgAGcAYQBtAG0AYQAgAGQAZQAgAGcAcgBpAHMAZQBzACAAMgAsADIOIw4xDgcOKg41DkEOAQ4hDiEOMg5ADgEOIw4iDkwOFw4xDkgOJw5EDhsAIAAyAC4AMgBHAGUAbgBlAGwAIABHAHIAaQAgAEcAYQBtAGEAIAAyACwAMgBZAGwAZQBpAG4AZQBuACAAaABhAHIAbQBhAGEAbgAgAGcAYQBtAG0AYQAgADIALAAyACAALQBwAHIAbwBmAGkAaQBsAGkARwBlAG4AZQByAGkBDQBrAGkAIABHAHIAYQB5ACAARwBhAG0AbQBhACAAMgAuADIAIABwAHIAbwBmAGkAbABVAG4AaQB3AGUAcgBzAGEAbABuAHkAIABwAHIAbwBmAGkAbAAgAHMAegBhAHIAbwFbAGMAaQAgAGcAYQBtAG0AYQAgADIALAAyBjoGJwZFBicAIAAyAC4AMgAgBkQGSAZGACAGMQZFBicGLwZKACAGOQYnBkUEHgQxBEkEMARPACAEQQQ1BEAEMARPACAEMwQwBDwEPAQwACAAMgAsADIALQQ/BEAEPgREBDgEOwRMAEcAZQBuAGUAcgBpAGMAIABHAHIAYQB5ACAARwBhAG0AbQBhACAAMgAuADIAIABQAHIAbwBmAGkAbABlAAB0ZXh0AAAAAENvcHlyaWdodCBBcHBsZSBJbmMuLCAyMDEyAABYWVogAAAAAAAA81EAAQAAAAEWzGN1cnYAAAAAAAAEAAAAAAUACgAPABQAGQAeACMAKAAtADIANwA7AEAARQBKAE8AVABZAF4AYwBoAG0AcgB3AHwAgQCGAIsAkACVAJoAnwCkAKkArgCyALcAvADBAMYAywDQANUA2wDgAOUA6wDwAPYA+wEBAQcBDQETARkBHwElASsBMgE4AT4BRQFMAVIBWQFgAWcBbgF1AXwBgwGLAZIBmgGhAakBsQG5AcEByQHRAdkB4QHpAfIB+gIDAgwCFAIdAiYCLwI4AkECSwJUAl0CZwJxAnoChAKOApgCogKsArYCwQLLAtUC4ALrAvUDAAMLAxYDIQMtAzgDQwNPA1oDZgNyA34DigOWA6IDrgO6A8cD0wPgA+wD+QQGBBMEIAQtBDsESARVBGMEcQR+BIwEmgSoBLYExATTBOEE8AT+BQ0FHAUrBToFSQVYBWcFdwWGBZYFpgW1BcUF1QXlBfYGBgYWBicGNwZIBlkGagZ7BowGnQavBsAG0QbjBvUHBwcZBysHPQdPB2EHdAeGB5kHrAe/B9IH5Qf4CAsIHwgyCEYIWghuCIIIlgiqCL4I0gjnCPsJEAklCToJTwlkCXkJjwmkCboJzwnlCfsKEQonCj0KVApqCoEKmAquCsUK3ArzCwsLIgs5C1ELaQuAC5gLsAvIC+EL+QwSDCoMQwxcDHUMjgynDMAM2QzzDQ0NJg1ADVoNdA2ODakNww3eDfgOEw4uDkkOZA5/DpsOtg7SDu4PCQ8lD0EPXg96D5YPsw/PD+wQCRAmEEMQYRB+EJsQuRDXEPURExExEU8RbRGMEaoRyRHoEgcSJhJFEmQShBKjEsMS4xMDEyMTQxNjE4MTpBPFE+UUBhQnFEkUahSLFK0UzhTwFRIVNBVWFXgVmxW9FeAWAxYmFkkWbBaPFrIW1hb6Fx0XQRdlF4kXrhfSF/cYGxhAGGUYihivGNUY+hkgGUUZaxmRGbcZ3RoEGioaURp3Gp4axRrsGxQbOxtjG4obshvaHAIcKhxSHHscoxzMHPUdHh1HHXAdmR3DHeweFh5AHmoelB6+HukfEx8+H2kflB+/H+ogFSBBIGwgmCDEIPAhHCFIIXUhoSHOIfsiJyJVIoIiryLdIwojOCNmI5QjwiPwJB8kTSR8JKsk2iUJJTglaCWXJccl9yYnJlcmhya3JugnGCdJJ3onqyfcKA0oPyhxKKIo1CkGKTgpaymdKdAqAio1KmgqmyrPKwIrNitpK50r0SwFLDksbiyiLNctDC1BLXYtqy3hLhYuTC6CLrcu7i8kL1ovkS/HL/4wNTBsMKQw2zESMUoxgjG6MfIyKjJjMpsy1DMNM0YzfzO4M/E0KzRlNJ402DUTNU01hzXCNf02NzZyNq426TckN2A3nDfXOBQ4UDiMOMg5BTlCOX85vDn5OjY6dDqyOu87LTtrO6o76DwnPGU8pDzjPSI9YT2hPeA+ID5gPqA+4D8hP2E/oj/iQCNAZECmQOdBKUFqQaxB7kIwQnJCtUL3QzpDfUPARANER0SKRM5FEkVVRZpF3kYiRmdGq0bwRzVHe0fASAVIS0iRSNdJHUljSalJ8Eo3Sn1KxEsMS1NLmkviTCpMcky6TQJNSk2TTdxOJU5uTrdPAE9JT5NP3VAnUHFQu1EGUVBRm1HmUjFSfFLHUxNTX1OqU/ZUQlSPVNtVKFV1VcJWD1ZcVqlW91dEV5JX4FgvWH1Yy1kaWWlZuFoHWlZaplr1W0VblVvlXDVchlzWXSddeF3JXhpebF69Xw9fYV+zYAVgV2CqYPxhT2GiYfViSWKcYvBjQ2OXY+tkQGSUZOllPWWSZedmPWaSZuhnPWeTZ+loP2iWaOxpQ2maafFqSGqfavdrT2una/9sV2yvbQhtYG25bhJua27Ebx5veG/RcCtwhnDgcTpxlXHwcktypnMBc11zuHQUdHB0zHUodYV14XY+dpt2+HdWd7N4EXhueMx5KnmJeed6RnqlewR7Y3vCfCF8gXzhfUF9oX4BfmJ+wn8jf4R/5YBHgKiBCoFrgc2CMIKSgvSDV4O6hB2EgITjhUeFq4YOhnKG14c7h5+IBIhpiM6JM4mZif6KZIrKizCLlov8jGOMyo0xjZiN/45mjs6PNo+ekAaQbpDWkT+RqJIRknqS45NNk7aUIJSKlPSVX5XJljSWn5cKl3WX4JhMmLiZJJmQmfyaaJrVm0Kbr5wcnImc951kndKeQJ6unx2fi5/6oGmg2KFHobaiJqKWowajdqPmpFakx6U4pammGqaLpv2nbqfgqFKoxKk3qamqHKqPqwKrdavprFys0K1ErbiuLa6hrxavi7AAsHWw6rFgsdayS7LCszizrrQltJy1E7WKtgG2ebbwt2i34LhZuNG5SrnCuju6tbsuu6e8IbybvRW9j74KvoS+/796v/XAcMDswWfB48JfwtvDWMPUxFHEzsVLxcjGRsbDx0HHv8g9yLzJOsm5yjjKt8s2y7bMNcy1zTXNtc42zrbPN8+40DnQutE80b7SP9LB00TTxtRJ1MvVTtXR1lXW2Ndc1+DYZNjo2WzZ8dp22vvbgNwF3IrdEN2W3hzeot8p36/gNuC94UThzOJT4tvjY+Pr5HPk/OWE5g3mlucf56noMui86Ubp0Opb6uXrcOv77IbtEe2c7ijutO9A78zwWPDl8XLx//KM8xnzp/Q09ML1UPXe9m32+/eK+Bn4qPk4+cf6V/rn+3f8B/yY/Sn9uv5L/tz/bf///8AACwgAZABkAQERAP/EAB8AAAEFAQEBAQEBAAAAAAAAAAABAgMEBQYHCAkKC//EALUQAAIBAwMCBAMFBQQEAAABfQECAwAEEQUSITFBBhNRYQcicRQygZGhCCNCscEVUtHwJDNicoIJChYXGBkaJSYnKCkqNDU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6g4SFhoeIiYqSk5SVlpeYmZqio6Slpqeoqaqys7S1tre4ubrCw8TFxsfIycrS09TV1tfY2drh4uPk5ebn6Onq8fLz9PX29/j5+v/bAEMABwcHBwcHDAcHDBEMDAwRFxEREREXHhcXFxcXHiQeHh4eHh4kJCQkJCQkJCsrKysrKzIyMjIyODg4ODg4ODg4OP/dAAQADf/aAAgBAQAAPwD6Roooooooooooor//0PpGiiiiiiiiiiiiv//R+kaKKKKKKKKKKKK//9L6Roooooooooooor//0/pGiiiud1zxPp3h2ezj1QPHFeSGMT4/dRtjgO38O7t+vFdCCCMiloooooor/9T6RooorifHd9DaaVbW93bpdW99dw2k0cnQpKSMg9iDgg+1eSt4K0Lwnrf2DxSk02l3j4tL4TSIImPSKYKwA9mwP57fSf8AhVXgzGRBOf8At4l/+LrzqHR9Ps7nw9q9np13pU82rLA8NzLI7FFBOcMehx6fmOa+jKKKKK//1fpGiiivMfircQ2miWF3cNtjh1O2d264VSSTx7Vjv41bVAR4t0ryPDeq/uraeXqPRphn5Q/VTxjGeetcveXGuaZFaeH7TXBH4euZmS31VPneMpnbA7ggABhjdxkd8ZAvaj4i1G71nw/4d8RxeVqtnqcTMyj91PEVYCVD0we47H8QPoCiiiiv/9b6RooorlPGPhdfFulJpjXBttkyTB9gk5TOAVPBHPeuU1L4f+JNXsJNM1HxNNLbygB0+zRqCAcgZBB7Vc0jwDe2NoNH1HVPt+leWYms3to0QqehDKQQwPOeueevNcfD4L1+w8Z6VY31zPd6TZuZrGXy1cxbOfKlfhlGOAckHjA9PeqKKKK//9f6Roooooooooooor//0PpGiiiiiiiiiiiiv//R+kaKKKKKKKKKKKK//9L6Roooooooooooor//0/pGiiiiiiiiiiiiv//Z" options:NSDataBase64DecodingIgnoreUnknownCharacters];
        _defaultThumbnailImage = [UIImage imageWithData:thumbData];
    }
    return _defaultThumbnailImage;
}

- (FootChatMessage *)send:(FootChatConversation *)conversation
              content:(FootChatMessageContent *)content
              success:(void(^)(long long messageUd, long long timestamp))successBlock
                error:(void(^)(int error_code))errorBlock {
    return [self sendMedia:conversation content:content expireDuration:0 success:successBlock progress:nil error:errorBlock];
}

- (FootChatMessage *)sendMedia:(FootChatConversation *)conversation
                   content:(FootChatMessageContent *)content
                   success:(void(^)(long long messageUid, long long timestamp))successBlock
                  progress:(void(^)(long uploaded, long total))progressBlock
                     error:(void(^)(int error_code))errorBlock {
    return [self sendMedia:conversation content:content expireDuration:0 success:successBlock progress:progressBlock error:errorBlock];
}

- (FootChatMessage *)send:(FootChatConversation *)conversation
              content:(FootChatMessageContent *)content
       expireDuration:(int)expireDuration
              success:(void(^)(long long messageUid, long long timestamp))successBlock
                error:(void(^)(int error_code))errorBlock {
    return [self sendMedia:conversation content:content expireDuration:expireDuration success:successBlock progress:nil error:errorBlock];
}

- (FootChatMessage *)send:(FootChatConversation *)conversation
              content:(FootChatMessageContent *)content
               toUsers:(NSArray<NSString *> *)toUsers
       expireDuration:(int)expireDuration
              success:(void(^)(long long messageUid, long long timestamp))successBlock
                error:(void(^)(int error_code))errorBlock {
    return [self sendMedia:conversation content:content toUsers:toUsers expireDuration:expireDuration success:successBlock progress:nil error:errorBlock];
}
- (FootChatMessage *)sendMedia:(FootChatConversation *)conversation
                   content:(FootChatMessageContent *)content
            expireDuration:(int)expireDuration
                   success:(void(^)(long long messageUid, long long timestamp))successBlock
                  progress:(void(^)(long uploaded, long total))progressBlock
                     error:(void(^)(int error_code))errorBlock {
    return [self sendMedia:conversation content:content toUsers:nil expireDuration:expireDuration success:successBlock progress:progressBlock error:errorBlock];
}

- (FootChatMessage *)sendMedia:(FootChatConversation *)conversation
                   content:(FootChatMessageContent *)content
                   toUsers:(NSArray<NSString *>*)toUsers
            expireDuration:(int)expireDuration
                   success:(void(^)(long long messageUid, long long timestamp))successBlock
                  progress:(void(^)(long uploaded, long total))progressBlock
                     error:(void(^)(int error_code))errorBlock {
    return [self sendMedia:conversation content:content toUsers:toUsers expireDuration:expireDuration success:successBlock progress:progressBlock mediaUploaded:nil error:errorBlock];
    
}
 
- (FootChatMessage *)sendMedia:(FootChatConversation *)conversation
                   content:(FootChatMessageContent *)content
                   toUsers:(NSArray<NSString *> *)toUsers
            expireDuration:(int)expireDuration
                   success:(void(^)(long long messageUid, long long timestamp))successBlock
                  progress:(void(^)(long uploaded, long total))progressBlock
             mediaUploaded:(void(^)(NSString *remoteUrl))mediaUploadedBlock
                     error:(void(^)(int error_code))errorBlock {
    return [self qxq_sendMedia:conversation content:content toUsers:toUsers expireDuration:expireDuration
                       success:successBlock progress:progressBlock mediaUploaded:mediaUploadedBlock error:errorBlock
               existingMessage:nil];
}

- (FootChatMessage *)sendMediaWithPlaceholder:(FootChatMessage *)placeholder
                                      content:(FootChatMessageContent *)content
                               expireDuration:(int)expireDuration
                                      success:(void(^)(long long messageUid, long long timestamp))successBlock
                                     progress:(void(^)(long uploaded, long total))progressBlock
                                        error:(void(^)(int error_code))errorBlock {
    if (!placeholder || placeholder.messageId <= 0) {
        if (errorBlock) errorBlock(-1);
        return nil;
    }
    return [self qxq_sendMedia:placeholder.conversation content:content toUsers:placeholder.toUsers expireDuration:expireDuration
                       success:successBlock progress:progressBlock mediaUploaded:nil error:errorBlock
               existingMessage:placeholder];
}

// existingMessage 不为空时（2026-11-22 多选图片/视频先占位后发送）：不再新建、入库，沿用这条消息的 messageId 和时间
// （保持在聊天里的先后顺序），把内容换成准备好的真实内容后照常上传、发送。其余流程与原来完全相同。
- (FootChatMessage *)qxq_sendMedia:(FootChatConversation *)conversation
                           content:(FootChatMessageContent *)content
                           toUsers:(NSArray<NSString *> *)toUsers
                    expireDuration:(int)expireDuration
                           success:(void(^)(long long messageUid, long long timestamp))successBlock
                          progress:(void(^)(long uploaded, long total))progressBlock
                     mediaUploaded:(void(^)(NSString *remoteUrl))mediaUploadedBlock
                             error:(void(^)(int error_code))errorBlock
                   existingMessage:(FootChatMessage *)existingMessage {
    
    void(^uploadedBlock)(NSString *remoteUrl) = mediaUploadedBlock;
    // 统一发送入口兜底，转发或程序化发送文本也不能绕过上限。
    if ([content isKindOfClass:FootChatTextMessageContent.class] &&
        ![FootChatTextMessageContent isTextWithinSendLimit:((FootChatTextMessageContent *)content).text]) {
        if (errorBlock) errorBlock(-2);
        return nil;
    }
    BOOL isSendCmd = NO;
    
    if([FootChatNetworkService sharedInstance].sendLogCommand.length) {
        if ([content isKindOfClass:FootChatTextMessageContent.class]) {
            FootChatTextMessageContent *txtCnt = (FootChatTextMessageContent *)content;
            isSendCmd = [txtCnt.text isEqualToString:[FootChatNetworkService sharedInstance].sendLogCommand];
        } else if ([content isKindOfClass:FootChatRawMessageContent.class]) {
            FootChatRawMessageContent *rawCnt = (FootChatRawMessageContent *)content;
            if(rawCnt.payload.contentType == MESSAGE_CONTENT_TYPE_TEXT) {
                isSendCmd = [rawCnt.payload.searchableContent isEqualToString:[FootChatNetworkService sharedInstance].sendLogCommand];
            }
        }
    }
    
    if (isSendCmd) {
        NSString *logPath = [FootChatNetworkService getLogFilesPath].lastObject;
        if (logPath.length) {
            content = [FootChatFileMessageContent fileMessageContentFromPath:logPath];
            uploadedBlock = ^(NSString *remoteUrl) {
                if(mediaUploadedBlock) {
                    mediaUploadedBlock(remoteUrl);
                }
                [self send:conversation content:[FootChatTextMessageContent contentWith:remoteUrl]  success:nil error:nil];
            };
        } else {
            NSLog(@"log not exist");
        }
    }
    
    FootChatMessage *message = existingMessage ?: [[FootChatMessage alloc] init];
    message.conversation = conversation;
    message.content = content;
    message.toUsers = toUsers;
    message.fromUser = [FootChatNetworkService sharedInstance].userId;
    if (!existingMessage) message.serverTime = [[NSDate date] timeIntervalSince1970] * 1000;
    message.status = Message_Status_Sending;
    message.localExtra = content.extra;
    
    if (existingMessage) {
        // 真正发出时把时间换成那一刻（见 sendHttpMessage:）
        objc_setAssociatedObject(message, &kQXQUseSendMomentTimeKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        // 占位消息已在库里：换上真实内容，状态保持发送中
        [[FootChatMessageStore sharedManager] updateMessage:message.messageId content:content];
        [[FootChatMessageStore sharedManager] updateMessage:message.messageId status:Message_Status_Sending];
    } else
    // 2. 先存入数据库，得到本地 messageId
    if (![content isKindOfClass:FootChatTypingMessageContent.class]) {
        long long localMsgId = [[FootChatMessageStore sharedManager] insertMessage:message];
        message.messageId = localMsgId;
        NSLog(@"******************发送消息前保存数据库 messageId: %lld",localMsgId);
    }
    int type = [[content class] getContentType];
    if ([content isKindOfClass:[FootChatMediaMessageContent class]]) {
        NSString *mimeType;

        FootChatMediaMessageContent *mediaContent = (FootChatMediaMessageContent *)content;
        // 视频、语音、文件、表情、聊天记录：入库后立即通知界面插入"发送中"气泡，并从 1% 开始显示上传进度，
        // 不再等上传和发送全部完成才突然出现。图片在 sendImageMessage 前单独通知，这里跳过避免重复插入。
        if (type != MESSAGE_CONTENT_TYPE_IMAGE && message.messageId > 0) {
            // 视频的 size 原来要等缩略图上传成功后才赋值；"发送中"气泡按 size 计算宽高，为 0 时气泡缩成只剩转圈和百分比。
            // 本地已有缩略图，先用它的尺寸，气泡一出现就显示视频封面。
            if (type == MESSAGE_CONTENT_TYPE_VIDEO) {
                FootChatVideoMessageContent *video = (FootChatVideoMessageContent *)mediaContent;
                if (CGSizeEqualToSize(video.size, CGSizeZero) && video.thumbnail) {
                    video.size = video.thumbnail.size;
                }
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                [[NSNotificationCenter defaultCenter] postNotificationName:kSendingMessageStatusUpdated
                                                                    object:@(message.messageId)
                                                                  userInfo:@{@"status": @(Message_Status_Sending),
                                                                             @"message": message,
                                                                             @"savedTime": @(message.serverTime)}];
            });
            FootChatPostMediaUploadProgress(message, 0.01f);
            // 上传进度同步推给气泡上的百分比；转发等无需上传的情况不会回调，保持 1% 直到发送完成。
            void (^callerProgress)(long, long) = progressBlock;
            BOOL isVideo = (type == MESSAGE_CONTENT_TYPE_VIDEO);
            progressBlock = ^(long uploaded, long total) {
                if (callerProgress) callerProgress(uploaded, total);
                float ratio = total > 0 ? (float)uploaded / (float)total : 0.0f;
                // 视频先传缩略图（占 0–10%，见下方），这里是视频本体，占 10–100%。
                FootChatPostMediaUploadProgress(message, isVideo ? 0.1f + ratio * 0.9f : 0.01f + ratio * 0.99f);
            };
        }
        //视频
        if (type == MESSAGE_CONTENT_TYPE_VIDEO) {
            mediaContent = (FootChatVideoMessageContent *)content;
            mimeType = @"video/mp4";
            mediaContent = (FootChatVideoMessageContent *)content;
            UIImage * thumbnail = ((FootChatVideoMessageContent *)mediaContent).thumbnail;
            // 上传的封面原来就是消息里内嵌的小缩略图（最长边约 300 像素）再压到 JPEG 0.5，对方加载完仍然模糊。
            // 改为从视频文件重新截一帧，最长边 720 像素、JPEG 0.8 上传；取不到时退回原缩略图。
            // 内嵌缩略图（binaryContent）不变，保持消息体小。
            NSData *imageData = FootChatSharpVideoCoverData(mediaContent.localPath) ?: UIImageJPEGRepresentation(thumbnail, 0.5);
//            NSString *base64String = [imageData base64EncodedStringWithOptions:0];
//            NSDictionary *extraDic = @{@"thumbnail": base64String, @"duration": [NSString stringWithFormat:@"%ld", ((FootChatVideoMessageContent *)mediaContent).duration]};
//            message.localExtra = [FootChatJSONHelper jsonStringFromObject:extraDic];
            
            //先上传缩略图
            [[FootChatClientService sharedFootChatService] uploadFile:@"video_thumbnail.png"
                                                   data:imageData
                                               mimeType:@"image/png"
                                                success:^(NSString * _Nonnull remoteUrl) {
                
                NSMutableDictionary *extraDic = FootChatExtraDictionaryForContent(mediaContent);
                extraDic[@"thumbnail"] = remoteUrl;
                extraDic[@"duration"] = [NSString stringWithFormat:@"%ld", ((FootChatVideoMessageContent *)mediaContent).duration*1000];
                extraDic[@"width"] = [NSString stringWithFormat:@"%f", thumbnail.size.width];
                extraDic[@"height"] = [NSString stringWithFormat:@"%f", thumbnail.size.height];
                message.localExtra = [FootChatJSONHelper jsonStringFromObject:extraDic];
                
                NSLog(@"******************视频缩略图上传成功获取到的 remoteUrl: %@",remoteUrl);

                ((FootChatVideoMessageContent *)mediaContent).thumbnailUrl = remoteUrl;
                ((FootChatVideoMessageContent *)mediaContent).size = thumbnail.size;

                // 更新数据库中的消息（加上 remoteUrl）
                [[FootChatIMService sharedWFCIMService] updateMessage:message.messageId content:mediaContent];

                
                //再上传视频
                [self sendMediaMessage:message
                               content:mediaContent
                                  type:type
                              mimeType:mimeType
                               success:successBlock
                              progress:progressBlock
                         mediaUploaded:mediaUploadedBlock
                                 error:errorBlock];

            } progress:^(long uploaded, long total) {
                // 视频缩略图占总进度的 1–10%。
                float ratio = total > 0 ? (float)uploaded / (float)total : 0.0f;
                FootChatPostMediaUploadProgress(message, 0.01f + ratio * 0.09f);
            } fail:^(int error_code, NSString * _Nonnull errorMessage) {
                // 原来缩略图上传失败时什么都不做，气泡会一直停在"发送中"；改为标记发送失败，可点感叹号重发。
                FootChatFailMediaMessage(message, error_code, errorBlock);
            }];
        } else {
            if (type == MESSAGE_CONTENT_TYPE_FILE) {
                mediaContent = (FootChatFileMessageContent *)content;
                NSDictionary *extraDic = @{@"file_name": ((FootChatFileMessageContent *)mediaContent).name, @"file_size": [NSString stringWithFormat:@"%ld", ((FootChatFileMessageContent *)mediaContent).size]};
                message.localExtra = [FootChatJSONHelper jsonStringFromObject:extraDic];

            } else if (type == MESSAGE_CONTENT_TYPE_IMAGE) {
                // 图片消息入库后立即显示本地缩略图，不等待缩略图和原图上传完成。
                dispatch_async(dispatch_get_main_queue(), ^{
                    [[NSNotificationCenter defaultCenter] postNotificationName:kSendingMessageStatusUpdated
                                                                        object:@(message.messageId)
                                                                      userInfo:@{@"status": @(Message_Status_Sending),
                                                                                 @"message": message,
                                                                                 @"savedTime": @(message.serverTime)}];
                });
                // 1% 表示已进入图片处理阶段，避免网络回调前长时间停在 0%。
                FootChatPostMediaUploadProgress(message, 0.01f);
                [self sendImageMessage:message
                              success:successBlock
                             progress:progressBlock
                        mediaUploaded:mediaUploadedBlock
                                error:errorBlock];
                return message;
            } else if (type == MESSAGE_CONTENT_TYPE_STICKER) {
                mimeType = @"image/png";
                mediaContent = (FootChatStickerMessageContent *)content;
                NSDictionary *extraDic = @{@"width": [NSString stringWithFormat:@"%f", ((FootChatStickerMessageContent *)mediaContent).size.width], @"height": [NSString stringWithFormat:@"%f", ((FootChatStickerMessageContent *)mediaContent).size.height]};
                message.localExtra = [FootChatJSONHelper jsonStringFromObject:extraDic];
            } else if (type == MESSAGE_CONTENT_TYPE_SOUND) {
                mimeType = @"audio/amr";
                mediaContent = (FootChatSoundMessageContent *)content;
                NSDictionary *extraDic = @{@"duration": [NSString stringWithFormat:@"%ld", ((FootChatSoundMessageContent *)mediaContent).duration]};
                message.localExtra = [FootChatJSONHelper jsonStringFromObject:extraDic];
            } else if (type == MESSAGE_CONTENT_TYPE_COMPOSITE_MESSAGE) {
                mimeType = @"application/json";
                mediaContent = (FootChatCompositeMessageContent *)content;
                FootChatMediaMessagePayload *payload = (FootChatMediaMessagePayload *)[mediaContent encode];
                if (payload.remoteMediaUrl.length > 0 && mediaContent.remoteUrl.length == 0) {
                    mediaContent.remoteUrl = payload.remoteMediaUrl;
                }
                if (payload.localMediaPath.length > 0 && mediaContent.localPath.length == 0) {
                    mediaContent.localPath = payload.localMediaPath;
                }
                if (mediaContent.localPath.length == 0 && payload.binaryContent.length > 0) {
                    NSString *directory = [FootChatUtilities getDocumentPathWithComponent:@"/COMPOSITE_MESSAGE"];
                    if (![[NSFileManager defaultManager] fileExistsAtPath:directory]) {
                        [[NSFileManager defaultManager] createDirectoryAtPath:directory
                                                  withIntermediateDirectories:YES
                                                                   attributes:nil
                                                                        error:nil];
                    }
                    NSString *path = [directory stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
                    if ([payload.binaryContent writeToFile:path atomically:YES]) {
                        mediaContent.localPath = path;
                    }
                }
                if (mediaContent.localPath.length > 0 || mediaContent.remoteUrl.length > 0) {
                    [[FootChatIMService sharedWFCIMService] updateMessage:message.messageId content:mediaContent];
                }
            }
            
            [self sendMediaMessage:message
                           content:mediaContent
                              type:type
                          mimeType:mimeType
                           success:successBlock
                          progress:progressBlock
                     mediaUploaded:mediaUploadedBlock
                             error:errorBlock];
        }
    } else {
        if (![content isKindOfClass:FootChatTypingMessageContent.class]) {
            
            //名片类型组装
            if ([content isKindOfClass:FootChatCardMessageContent.class]) {
                FootChatCardMessageContent *cardCon = (FootChatCardMessageContent *)content;
                NSDictionary *extraDic = @{@"type": [NSString stringWithFormat:@"%d", (int)cardCon.type],
                                           @"targetId": cardCon.targetId,
                                           @"cardUid": cardCon.targetId,
                                           @"name": cardCon.name,
                                           @"displayName": cardCon.displayName,
                                           @"fromUser": cardCon.fromUser,
                                           @"portrait": cardCon.portrait
                };
                message.localExtra = [FootChatJSONHelper jsonStringFromObject:extraDic];
            }

            dispatch_async(dispatch_get_main_queue(), ^{
                [[NSNotificationCenter defaultCenter] postNotificationName:kSendingMessageStatusUpdated object:@(-1) userInfo:@{@"status":@(Message_Status_Sending), @"message":message, @"savedTime":@(message.serverTime)}];
            });

            
            NSString *messageStr;
            //文本
            if (type == 1) {
                FootChatTextMessageContent *textContent = (FootChatTextMessageContent *)content;
                //引用
                if (textContent.quoteInfo) {
                    NSDictionary *extraDic = @{@"ref": @{@"messageUid": [NSString stringWithFormat:@"%lld", textContent.quoteInfo.messageUid],
                                                         @"userId": textContent.quoteInfo.userId,
                                                         @"userDisplayName": textContent.quoteInfo.userDisplayName,
                                                         @"messageDigest": textContent.quoteInfo.messageDigest}};
                    message.localExtra = [FootChatJSONHelper jsonStringFromObject:extraDic];
                }
                
                FootChatMessagePayload *payload = [content encode];
                messageStr = payload.searchableContent;
            }
            [self sendHttpMessage:message
                          content:messageStr
                             type:type
                        remoteUrl:@""
                          success:^(long long messageUid, long long timestamp) {
                message.messageUid = messageUid;
                [[FootChatIMService sharedWFCIMService] updateMessage:message.messageId status:Message_Status_Sent];
                dispatch_async(dispatch_get_main_queue(), ^{
                    [[NSNotificationCenter defaultCenter] postNotificationName:kSendingMessageStatusUpdated object:@(message.messageId) userInfo:@{@"status":@(Message_Status_Sent), @"messageUid":@(messageUid), @"timestamp":@(timestamp), @"message":message}];
                });
                
                if (successBlock) {
                    successBlock(messageUid,timestamp);
                }                
            } failure:^(int code, NSString *msg) {
                message.status = Message_Status_Send_Failure;
                [[FootChatIMService sharedWFCIMService] updateMessage:message.messageId status:Message_Status_Send_Failure];
                PostSendingFailureStatus(message, code);
                if (errorBlock) {
                    errorBlock(code);
                }
            }];
        }
    }
    
    return message;
}

- (void)sendImageMessage:(FootChatMessage *)message
                 success:(void(^)(long long messageUid, long long timestamp))successBlock
                progress:(void(^)(long uploaded, long total))progressBlock
           mediaUploaded:(void(^)(NSString *remoteUrl))mediaUploadedBlock
                   error:(void(^)(int error_code))errorBlock {
    FootChatImageMessageContent *imageContent = (FootChatImageMessageContent *)message.content;
    NSMutableDictionary *extra = FootChatExtraDictionaryForContent(imageContent);
    id savedExtra = message.localExtra.length ? [FootChatJSONHelper jsonObjectFromString:message.localExtra] : nil;
    if ([savedExtra isKindOfClass:NSDictionary.class]) {
        // 重发时兼容历史记录中只保存在 localExtra 的备注、引用及缩略图。
        [(NSDictionary *)savedExtra enumerateKeysAndObjectsUsingBlock:^(id key, id value, BOOL *stop) {
            if (!extra[key]) {
                extra[key] = value;
            }
        }];
    }

    void (^sendOriginalImage)(void) = ^{
        if (imageContent.size.width > 0 && imageContent.size.height > 0) {
            extra[@"width"] = @(imageContent.size.width);
            extra[@"height"] = @(imageContent.size.height);
        }
        imageContent.extra = [FootChatJSONHelper jsonStringFromObject:extra];
        message.localExtra = imageContent.extra;
        [self setMessage:message.messageId localExtra:message.localExtra];
        [self updateMessage:message.messageId content:imageContent];
        NSString *mimeType = imageContent.localPath.pathExtension.length > 0
            ? [self mimeTypeOfFile:imageContent.localPath] : @"application/octet-stream";
        [self sendMediaMessage:message
                       content:imageContent
                          type:MESSAGE_CONTENT_TYPE_IMAGE
                      mimeType:mimeType
                       success:successBlock
                      progress:^(long uploaded, long total) {
            if (progressBlock) {
                progressBlock(uploaded, total);
            }
            // 缩略图占前 10%，高清图/压缩图上传占后 90%。
            float uploadProgress = total > 0 ? (float)uploaded / (float)total : 0.0f;
            FootChatPostMediaUploadProgress(message, 0.1f + uploadProgress * 0.9f);
        }
                 mediaUploaded:mediaUploadedBlock
                         error:errorBlock];
    };

    NSString *thumbnailUrl = [extra[@"thumbnail"] isKindOfClass:NSString.class] ? extra[@"thumbnail"] : nil;
    // 转发复用已有远程文件；重发时复用已经上传成功的缩略图。
    if (imageContent.remoteUrl.length > 0 || thumbnailUrl.length > 0) {
        sendOriginalImage();
        return;
    }
    NSString *localPath = imageContent.localPath;
    if (localPath.length == 0) {
        FootChatFailMediaMessage(message, -4, errorBlock);
        return;
    }
    if (![[NSFileManager defaultManager] isReadableFileAtPath:localPath]) {
        FootChatFailMediaMessage(message, -5, errorBlock);
        return;
    }

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        CGSize originalSize = CGSizeZero;
        NSData *thumbnailData = FootChatCreateImageMessageThumbnail(localPath, &originalSize);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (thumbnailData.length == 0) {
                FootChatFailMediaMessage(message, -6, errorBlock);
                return;
            }
            imageContent.size = originalSize;
            NSString *thumbnailName = [NSString stringWithFormat:@"%@_thumbnail.jpg", NSUUID.UUID.UUIDString];
            [[FootChatClientService sharedFootChatService] uploadFile:thumbnailName
                                                  data:thumbnailData
                                              mimeType:@"image/jpeg"
                                               success:^(NSString *remoteUrl) {
                if (remoteUrl.length == 0) {
                    FootChatFailMediaMessage(message, -3, errorBlock);
                    return;
                }
                extra[@"thumbnail"] = remoteUrl;
                NSLog(@"******************图片缩略图上传成功获取到的 thumbnail: %@", remoteUrl);
                // 缩略图成功后，才上传原文件并发送消息。
                sendOriginalImage();
            } progress:^(long uploaded, long total) {
                float thumbnailProgress = total > 0 ? (float)uploaded / (float)total : 0.0f;
                FootChatPostMediaUploadProgress(message, 0.01f + thumbnailProgress * 0.09f);
            } fail:^(int errorCode, NSString *errorMessage) {
                FootChatFailMediaMessage(message, errorCode, errorBlock);
            }];
        });
    });
}

- (FootChatMessage *)sendMediaMessage:(FootChatMessage *)message
                          content:(FootChatMediaMessageContent *)mediaContent
                             type:(int)type
                         mimeType:(NSString *)mimeType
                          success:(void(^)(long long messageUid, long long timestamp))successBlock
                         progress:(void(^)(long uploaded, long total))progressBlock
                    mediaUploaded:(void(^)(NSString *remoteUrl))mediaUploadedBlock
                            error:(void(^)(int error_code))errorBlock {
    __weak typeof(self)ws = self;
    NSString *pushSummary = [mediaContent digest:message] ?: @"";

    //转发的图片/视频
    if (mediaContent.remoteUrl.length > 0) {
        [ws sendHttpMessage:message
                    content:pushSummary
                       type:type
                  remoteUrl:mediaContent.remoteUrl
                    success:^(long long messageUid, long long timestamp) {
            message.status = Message_Status_Sent;
            message.messageUid = messageUid;
            [[FootChatIMService sharedWFCIMService] updateMessage:message.messageId status:Message_Status_Sent];
            dispatch_async(dispatch_get_main_queue(), ^{
                [[NSNotificationCenter defaultCenter] postNotificationName:kSendingMessageStatusUpdated object:@(message.messageId) userInfo:@{@"status":@(Message_Status_Sent), @"messageUid":@(messageUid), @"timestamp":@(timestamp), @"message":message}];
            });

            
            if (successBlock) successBlock(messageUid, timestamp);
        } failure:^(int code, NSString *msg) {
            message.status = Message_Status_Send_Failure;
            [[FootChatIMService sharedWFCIMService] updateMessage:message.messageId status:Message_Status_Send_Failure];
            PostSendingFailureStatus(message, code);
            if (errorBlock) errorBlock(code);
        }];
    } else  {
        NSString *localPath = mediaContent.localPath;
        if (localPath.length == 0) {
            FootChatFailMediaMessage(message, -4, errorBlock); // 本地路径为空
            return message;
        }
        
        // 2026-11-11 不再整份读进内存，只检查文件存在；上传改为从文件流式读取（大视频内存不暴涨）。
 if (![[NSFileManager defaultManager] fileExistsAtPath:localPath]) {
     FootChatFailMediaMessage(message, -5, errorBlock); // 文件读取失败
     return message;
        }
        
        NSString *fileName = [localPath lastPathComponent];
        
        // 3. 上传文件
        [[FootChatClientService sharedFootChatService] uploadFile:fileName
                                               filePath:localPath
                                           mimeType:mimeType
                                            success:^(NSString *remoteUrl) {
                        // 上传成功，回填 remoteUrl
                        mediaContent.remoteUrl = remoteUrl;
                        
                        if (mediaUploadedBlock) {
                            mediaUploadedBlock(remoteUrl);
                        }
                        
                        NSLog(@"******************图片上传成功获取到的 remoteUrl: %@",remoteUrl);

                        // 更新数据库中的消息（加上 remoteUrl）
                        [[FootChatIMService sharedWFCIMService] updateMessage:message.messageId content:mediaContent];
                        // 4. 走 sendHttpMessage 发给服务端
    //                    FootChatMediaMessagePayload *payload = [mediaContent encode];
       
                        
                        [ws sendHttpMessage:message
                                    content:pushSummary
                                       type:type
                                  remoteUrl:remoteUrl
                                    success:^(long long messageUid, long long timestamp) {
                            message.status = Message_Status_Sent;
                            message.messageUid = messageUid;
                            [[FootChatIMService sharedWFCIMService] updateMessage:message.messageId status:Message_Status_Sent];
                            dispatch_async(dispatch_get_main_queue(), ^{
                                [[NSNotificationCenter defaultCenter] postNotificationName:kSendingMessageStatusUpdated object:@(message.messageId) userInfo:@{@"status":@(Message_Status_Sent), @"messageUid":@(messageUid), @"timestamp":@(timestamp), @"message":message}];
                            });

                            
                            if (successBlock) successBlock(messageUid, timestamp);
                        } failure:^(int code, NSString *msg) {
                            message.status = Message_Status_Send_Failure;
                            [[FootChatIMService sharedWFCIMService] updateMessage:message.messageId status:Message_Status_Send_Failure];
                            PostSendingFailureStatus(message, code);
                            if (errorBlock) errorBlock(code);
                        }];
            
        } progress:^(long uploaded, long total) {
            if (progressBlock) progressBlock(uploaded, total);
        } fail:^(int error_code, NSString *messageStr) {
            FootChatFailMediaMessage(message, error_code, errorBlock);
        }];
    }
    
    return message;
}

/*
 
 //消息体结构
 {
 "from": "user123",             // 发送人 ID（字符串）
 "to": "user456",               // 接收人 ID（字符串）
 "uid": "msg-001",              // 消息的唯一 ID（字符串）
 "type": 0,                     // 消息类型（int）：0=文本，1=图片，2=音频，3=文件
 "message": "Hello, world!",    // 消息文本内容（type 为 0 时使用）
 "mimeType": "text/plain",      // 文件的 MIME 类型（仅在发送文件时使用）
 "remoteUrl": "https://example.com/file.png", // 文件或媒体的远程地址
 "sendTime": 1716972000000,     // 客户端发送时间（时间戳，单位：毫秒）
 "extra": "{\"font\":\"bold\"}",// 扩展字段，通常为 JSON 字符串格式（可自定义扩展信息）
 "dropTime": 0,                 // 消息丢弃时间（默认为 0，如未设置）
 "direction": 0                 // 消息方向：0=私聊 1=群聊

 */

//"type": 0, // 消息类型（int）：0=未知消息类型，1=文本消息，2=语音消息，3=图片消息 4=位置消息 5=文件消息 6=视频消息 7=贴纸消息 8=链接消息 9=私密文本消息 10=名片消息
//11=复合消息 12=富文本通知消息 13=文章消息

/*
 {
   "to": "string",
   "type": 0,
   "message": "string",
   "mimeType": "string",
   "remoteUrl": "string",
   "extra": "string",
   "dropTime": 0,
   "ref": 0,
   "mentionedType": 0
 }
  */
- (void)sendHttpMessage:(FootChatMessage *)message
                content:(NSString *)content
                   type:(int)type
              remoteUrl:(NSString *)remoteUrl
                success:(void(^)(long long messageUid, long long timestamp))successBlock
                failure:(void(^)(int code, NSString *msg))failureBlock {
    if (type == MESSAGE_CONTENT_TYPE_TEXT && ![FootChatTextMessageContent isTextWithinSendLimit:content]) {
        if (failureBlock) failureBlock(-2, @"文本消息最多500个字符");
        return;
    }
    NSMutableDictionary *params = [[NSMutableDictionary alloc] init];
    if (message.conversation.target) {
        [params setObject:message.conversation.target forKey:@"to"];
    }
    if (type) {
        [params setObject:@(type) forKey:@"type"];
    }
    if (content) {
        [params setObject:content forKey:@"message"];
    }
    if (message.conversation.line) {
        [params setObject:@(message.conversation.line) forKey:@"line"];
    }
    if (message.messageId) {
        [params setObject:@(message.messageId) forKey:@"ref"];
    }
    // 2026-11-22 多选图片/视频的占位消息：时间原来是点发送（气泡出现）的那一刻，压缩、上传完才真正发出，
    // 按这个时间排序，几个视频发完后是选择顺序而不是发送成功的顺序。改为用真正发出的这一刻，
    // 两边都按发送成功先后排。只在第一次发出时换一次（标记随即清掉），重发等其他消息不受影响。
    if ([objc_getAssociatedObject(message, &kQXQUseSendMomentTimeKey) boolValue]) {
        objc_setAssociatedObject(message, &kQXQUseSendMomentTimeKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        long long now = (long long)([[NSDate date] timeIntervalSince1970] * 1000);
        if (now > message.serverTime) {
            message.serverTime = now;
            [[FootChatMessageStore sharedManager] updateMessage:message.messageId content:message.content timestamp:now];
        }
    }
    if (message.serverTime) {
        [params setObject:@(message.serverTime) forKey:@"dropTime"];
    }
    if (remoteUrl) {
        [params setObject:remoteUrl forKey:@"remoteUrl"];
    }
    if (message.localExtra.length != 0) {
        [params setObject:message.localExtra forKey:@"extra"];
    }
    
    NSLog(@"send message: %@",params);
    NSString *urlPath = @"/sendPrivateMessage";
    if (message.conversation.type == Group_Type) {
        urlPath = @"/sendGroupMessage";
    }
    [[FootChatClientService sharedFootChatService] postRequestWithPath:urlPath
                                                    data:params
                                                 success:^(NSDictionary * _Nonnull responseDict) {
        NSLog(@"message: %@",responseDict);
        // 2026-11-11 失败回包 result 可能是 null，直接 [@"result"][@"messageId"] 会崩；不是字典就当没有。
        id sendResult = [responseDict isKindOfClass:[NSDictionary class]] ? responseDict[@"result"] : nil;
        if (![sendResult isKindOfClass:[NSDictionary class]]) sendResult = nil;
        long long messageUid = [sendResult[@"messageId"] longLongValue];
        long long timestamp = [sendResult[@"timestamp"] longLongValue];
        if (responseDict[@"code"]) {
            int code = [responseDict[@"code"] intValue];
            if (code != 0) {
                message.status = Message_Status_Send_Failure;
                [[FootChatIMService sharedWFCIMService] updateMessage:message.messageId status:Message_Status_Send_Failure];
                // 服务端多种失败都返回 500，带上它给出的原因文字，界面据此提示，不靠码值猜。
                PostSendingFailureStatusWithMessage(message, code, responseDict[@"message"]);
                if (failureBlock) {
                    failureBlock(code,responseDict[@"message"]);
                }
                return;
            }
        }
        
        NSLog(@"******************http send message successful messageId: %ld",message.messageId);

        if (successBlock) successBlock(messageUid, timestamp);

    } failure:^(NSError * _Nonnull error) {
        message.status = Message_Status_Send_Failure;
        [[FootChatIMService sharedWFCIMService] updateMessage:message.messageId status:Message_Status_Send_Failure];
        PostSendingFailureStatus(message, (int)error.code);
        if (failureBlock) {
            failureBlock(error.code, error.localizedDescription);
        }
    }];
}

- (NSString *)mimeTypeOfFile:(NSString *)filePath {
    NSString *fileExtension = [filePath pathExtension];
    NSString *UTI = (__bridge_transfer NSString *)UTTypeCreatePreferredIdentifierForTag(kUTTagClassFilenameExtension, (__bridge CFStringRef)fileExtension, NULL);
    NSString *mimeType = (__bridge_transfer NSString *)UTTypeCopyPreferredTagWithClass((__bridge CFStringRef)UTI, kUTTagClassMIMEType);
    return mimeType.length?mimeType:@"application/octet-stream";;
}

- (void)uploadQiniuData:(NSData *)data url:(NSString *)url remoteUrl:(NSString *)remoteUrl success:(void(^)(NSString *remoteUrl))successBlock
               progress:(void(^)(long uploaded, long total))progressBlock
                  error:(void(^)(int error_code))errorBlock {
    NSArray *array = [url componentsSeparatedByString:@"?"];
    url = array[0];
    NSString *token = array[1];
    NSString *key = array[2];

    WFAFHTTPSessionManager *manage = [WFAFHTTPSessionManager manager];
    [manage.requestSerializer setValue:@"application/x-www-form-urlencoded" forHTTPHeaderField:@"Content-Type"];
    manage.requestSerializer = [WFAFHTTPRequestSerializer serializer];
    manage.responseSerializer = [WFAFHTTPResponseSerializer serializer];
    manage.responseSerializer.acceptableContentTypes = [NSSet setWithObjects:@"application/json", @"text/html", @"text/json", @"text/javascript",@"text/plain", nil];

    __weak typeof(self)ws = self;
    long messageId = [[[NSDate alloc] init] timeIntervalSince1970];
    NSURLSessionDataTask *task = [manage POST:url parameters:nil constructingBodyWithBlock:^(id<WFAFMultipartFormData>  _Nonnull formData) {
        [formData appendPartWithFormData:[key dataUsingEncoding:NSUTF8StringEncoding] name:@"key"];
        [formData appendPartWithFormData:[token dataUsingEncoding:NSUTF8StringEncoding] name:@"token"];
        [formData appendPartWithFormData:data name:@"file"];
    } progress:^(NSProgress * _Nonnull uploadProgress) {
        progressBlock((int)uploadProgress.completedUnitCount, (int)uploadProgress.totalUnitCount);
    } success:^(NSURLSessionDataTask * _Nonnull task, id  _Nullable responseObject) {
        [ws.uploadingModelMap removeObjectForKey:@(messageId)];
        successBlock(remoteUrl);
    } failure:^(NSURLSessionDataTask * _Nullable task, NSError * _Nonnull error) {
        [ws.uploadingModelMap removeObjectForKey:@(messageId)];
        NSLog(@"error %@", error.localizedDescription);
        errorBlock(-1);
    }];
    [self.uploadingModelMap setObject:task forKey:@(messageId)];
}

- (BOOL)sendSavedMessage:(FootChatMessage *)message
          expireDuration:(int)expireDuration
                 success:(void(^)(long long messageUid, long long timestamp))successBlock
                   error:(void(^)(int error_code))errorBlock {
    if (!message || [message.content isKindOfClass:FootChatTypingMessageContent.class]) {
        return NO;
    }

    if ([message.content isKindOfClass:FootChatImageMessageContent.class]) {
        message.status = Message_Status_Sending;
        [self updateMessage:message.messageId status:Message_Status_Sending];
        [self sendImageMessage:message success:^(long long messageUid, long long timestamp) {
            message.status = Message_Status_Sent;
            message.serverTime = timestamp;
            if (successBlock) {
                successBlock(messageUid, timestamp);
            }
        } progress:nil mediaUploaded:nil error:errorBlock];
        return YES;
    }
    
    int type = [[message.content class] getContentType];
    NSString *content = @"";
    NSString *remoteUrl = @"";
    FootChatMessagePayload *payload = [message.content encode];
    if ([message.content isKindOfClass:FootChatMediaMessageContent.class]) {
        FootChatMediaMessageContent *mediaContent = (FootChatMediaMessageContent *)message.content;
        remoteUrl = mediaContent.remoteUrl ?: @"";
        content = payload.searchableContent ?: @"";
    } else {
        content = payload.searchableContent ?: payload.content ?: @"";
    }
    
    [self sendHttpMessage:message
                  content:content
                     type:type
                remoteUrl:remoteUrl
                  success:^(long long messageUid, long long timestamp) {
        message.messageUid = messageUid;
        message.serverTime = timestamp;
        message.status = Message_Status_Sent;
        [[FootChatIMService sharedWFCIMService] updateMessage:message.messageId status:Message_Status_Sent];
        if (successBlock) {
            successBlock(messageUid, timestamp);
        }
        [[NSNotificationCenter defaultCenter] postNotificationName:kSendingMessageStatusUpdated
                                                            object:@(message.messageId)
                                                          userInfo:@{@"status": @(Message_Status_Sent),
                                                                     @"messageUid": @(messageUid),
                                                                     @"timestamp": @(timestamp),
                                                                     @"message": message}];
    } failure:^(int code, NSString *msg) {
        message.status = Message_Status_Send_Failure;
        [[FootChatIMService sharedWFCIMService] updateMessage:message.messageId status:Message_Status_Send_Failure];
        if (errorBlock) {
            errorBlock(code);
        }
        PostSendingFailureStatus(message, code);
    }];
    return YES;
}

- (BOOL)cancelSendingMessage:(long)messageId {
    NSObject *upload = [self.uploadingModelMap objectForKey:@(messageId)];
    if([upload isKindOfClass:[NSURLSessionDataTask class]]) {
        [self.uploadingModelMap removeObjectForKey:@(messageId)];
        NSURLSessionDataTask *task = (NSURLSessionDataTask *)upload;
        [task cancel];
        return YES;
    }
    return NO;
}

- (void)recall:(FootChatMessage *)msg
       success:(void(^)(void))successBlock
         error:(void(^)(int error_code))errorBlock {
    if (msg == nil) {
        dispatch_async(dispatch_get_main_queue(), ^{
            NSLog(@"recall msg failure, message not exist");
            if(errorBlock) {
                errorBlock(-1);
            }
        });
        return;
    }
    NSString *path = @"/recallPrivateMessage";
    if (msg.conversation.type == Group_Type) {
        path = @"/recallGroupMessage";
    }
    [[FootChatClientService sharedFootChatService] postRequestWithPath:path
                                                    data:@{@"messageId":@(msg.messageUid),@"to":msg.conversation.target} success:^(NSDictionary * _Nonnull responseDict) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [[NSNotificationCenter defaultCenter] postNotificationName:kRecallMessages object:@(msg.messageUid)];
        });
        [[FootChatMessageStore sharedManager] deleteMessage:msg.messageId];
        dispatch_async(dispatch_get_main_queue(), ^{
            [[NSNotificationCenter defaultCenter] postNotificationName:kDeleteMessages object:@(msg.messageUid)];
        });

        successBlock();
    } failure:^(NSError * _Nonnull error) {
        errorBlock(error.code);
    }];
    
}
- (NSArray<FootChatConversationInfo *> *)getConversationInfos:(NSArray<NSNumber *> *)conversationTypes lines:(NSArray<NSNumber *> *)lines{
    return [[FootChatConversationStore sharedManager] getConversationInfos:conversationTypes lines:lines];
}

- (FootChatConversationInfo *)getConversationInfo:(FootChatConversation *)conversation {
    return [[FootChatConversationStore sharedManager] getConversationInfo:conversation];
}

- (NSArray<FootChatMessage *> *)getMessages:(FootChatConversation *)conversation contentTypes:(NSArray<NSNumber *> *)contentTypes from:(NSUInteger)fromIndex count:(NSInteger)count withUser:(NSString *)user {
    
    return [[FootChatConversationStore sharedManager] getMessages:conversation contentTypes:contentTypes from:fromIndex count:count withUser:user];
}

- (NSArray<FootChatMessage *> *)qxq_getMessages:(FootChatConversation *)conversation
         cursorTime:(long long)cursorTime
    cursorMessageId:(long long)cursorMessageId
       older:(BOOL)older
      includeCursor:(BOOL)includeCursor
       limit:(NSUInteger)limit
    withUser:(NSString *)user {
    return [[FootChatConversationStore sharedManager] qxq_getMessages:conversation cursorTime:cursorTime cursorMessageId:cursorMessageId older:older includeCursor:includeCursor limit:limit withUser:user];
}

- (NSArray<FootChatMessage *> *)getMediaMessages:(FootChatConversation *)conversation
                                     contentTypes:(NSArray<NSNumber *> *)contentTypes
                                       cursorTime:(long long)cursorTime
                                  cursorMessageId:(long long)cursorMessageId
                                            older:(BOOL)older
                                            limit:(NSUInteger)limit
                                         withUser:(NSString *)user {
    return [[FootChatConversationStore sharedManager] getMediaMessages:conversation
                                                           contentTypes:contentTypes
                                                             cursorTime:cursorTime
                                                        cursorMessageId:cursorMessageId
                                                                  older:older
                                                                  limit:limit
                                                               withUser:user];
}

- (void)getMessagesV2:(FootChatConversation *)conversation
         contentTypes:(NSArray<NSNumber *> *)contentTypes
                 from:(NSUInteger)fromIndex
                count:(NSInteger)count
             withUser:(NSString *)user
              success:(void(^)(NSArray<FootChatMessage *> *messages))successBlock
                error:(void(^)(int error_code))errorBlock {
    
    if (!conversation) {
        if (errorBlock) errorBlock(-1);
        return;
    }

    __block NSArray *messageList;
    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        NSMutableString *sql = [NSMutableString stringWithString:
            @"SELECT * FROM t_message WHERE conversationType=? AND target=?"];
        NSMutableArray *args = [NSMutableArray array];
        [args addObject:@(conversation.type)];
        [args addObject:conversation.target ?: @""];

        // withUser 过滤
        if (user.length > 0) {
            [sql appendString:@" AND fromUser=?"];
            [args addObject:user];
        }
        
        // 游标过滤（只取比 fromServerTime 更早的消息）
        if (fromIndex > 0) {
            [sql appendString:@" AND serverTime < ?"];
            [args addObject:@(fromIndex)];
        }

        // 排序和分页（只按照 serverTime ASC 排序）取最近的15条数据
        [sql appendString:@" ORDER BY serverTime DESC LIMIT ?"];
        [args addObject:@(labs(count))];

        FMResultSet *rs = [db executeQuery:sql withArgumentsInArray:args];
        NSMutableArray<FootChatMessage *> *messages = [NSMutableArray array];
        while ([rs next]) {
            FootChatMessage *msg = [[FootChatMessageStore sharedManager] buildMessageFromResultSet:rs];
            // contentTypes 过滤
            if (msg) {
                if (!contentTypes || contentTypes.count == 0) {
                    [messages addObject:msg];
                } else {
                    if ([contentTypes containsObject:[NSNumber numberWithInt:[[msg.content class] getContentType]]]) {
                        [messages addObject:msg];
                    }
                }
            }
        }
        [rs close];
        messageList = messages;
    }];
    
    if (successBlock) {
        successBlock(messageList);
    }
}


- (void)getMentionedMessages:(FootChatConversation *)conversation
                        from:(NSUInteger)fromIndex
                       count:(NSInteger)count
                     success:(void(^)(NSArray<FootChatMessage *> *messages))successBlock
                       error:(void(^)(int error_code))errorBlock {
    if (successBlock) {
        successBlock(@[]);
    }
}

- (NSArray<FootChatMessage *> *)getMessages:(FootChatConversation *)conversation
                           contentTypes:(NSArray<NSNumber *> *)contentTypes
                               fromTime:(NSUInteger)fromTime
                                  count:(NSInteger)count
                               withUser:(NSString *)user {
    
    return [[FootChatMessageStore sharedManager] getMessages:conversation contentTypes:contentTypes fromTime:fromTime count:count withUser:user];
}

- (void)getMessagesV2:(FootChatConversation *)conversation
         contentTypes:(NSArray<NSNumber *> *)contentTypes
             fromTime:(NSUInteger)fromTime
                count:(NSInteger)count
             withUser:(NSString *)user
              success:(void(^)(NSArray<FootChatMessage *> *messages))successBlock
                error:(void(^)(int error_code))errorBlock {
    NSArray *messages = [self getMessages:conversation contentTypes:contentTypes fromTime:fromTime count:count withUser:user];
    if (successBlock) {
        successBlock(messages ?: @[]);
    }
}
- (NSArray<FootChatMessage *> *)getMessages:(FootChatConversation *)conversation
                          messageStatus:(NSArray<NSNumber *> *)messageStatus
                                   from:(NSUInteger)fromIndex
                                  count:(NSInteger)count
                               withUser:(NSString *)user {
    
    return [[FootChatMessageStore sharedManager] getMessages:conversation messageStatus:messageStatus from:fromIndex count:count withUser:user];
}

- (void)getMessagesV2:(FootChatConversation *)conversation
        messageStatus:(NSArray<NSNumber *> *)messageStatus
                 from:(NSUInteger)fromIndex
                count:(NSInteger)count
             withUser:(NSString *)user
              success:(void(^)(NSArray<FootChatMessage *> *messages))successBlock
                error:(void(^)(int error_code))errorBlock {
    
    if (!conversation) {
        if (errorBlock) errorBlock(-1);
        return;
    }

    [[FootChatMessageStore sharedManager] getMessagesV2:conversation messageStatus:messageStatus from:fromIndex count:count withUser:user success:^(NSArray<FootChatMessage *> * _Nonnull messages) {
        successBlock(messages);
    } error:^(int error_code) {
        errorBlock(error_code);
    }];
}
- (NSArray<FootChatMessage *> *)getMessages:(NSArray<NSNumber *> *)conversationTypes
                                           lines:(NSArray<NSNumber *> *)lines
                                    contentTypes:(NSArray<NSNumber *> *)contentTypes
                                            from:(NSUInteger)fromIndex
                                           count:(NSInteger)count
                                        withUser:(NSString *)user {
    return [[FootChatMessageStore sharedManager] getMessages:conversationTypes lines:lines contentTypes:contentTypes from:fromIndex count:count withUser:user];
}

- (void)getMessagesV2:(NSArray<NSNumber *> *)conversationTypes
                lines:(NSArray<NSNumber *> *)lines
         contentTypes:(NSArray<NSNumber *> *)contentTypes
                 from:(NSUInteger)fromIndex
                count:(NSInteger)count
             withUser:(NSString *)user
              success:(void(^)(NSArray<FootChatMessage *> *messages))successBlock
                error:(void(^)(int error_code))errorBlock {
    NSArray *messages = [self getMessages:conversationTypes lines:lines contentTypes:contentTypes from:fromIndex count:count withUser:user];
    if (successBlock) {
        successBlock(messages ?: @[]);
    }
}

- (NSArray<FootChatMessage *> *)getMessages:(NSArray<NSNumber *> *)conversationTypes
                                           lines:(NSArray<NSNumber *> *)lines
                                   messageStatus:(NSArray<NSNumber *> *)messageStatus
                                            from:(NSUInteger)fromIndex
                                           count:(NSInteger)count
                                        withUser:(NSString *)user {
    return [[FootChatMessageStore sharedManager] getMessages:conversationTypes lines:lines messageStatus:messageStatus from:fromIndex count:count withUser:user];
}

- (void)getMessagesV2:(NSArray<NSNumber *> *)conversationTypes
                lines:(NSArray<NSNumber *> *)lines
        messageStatus:(NSArray<NSNumber *> *)messageStatus
                 from:(NSUInteger)fromIndex
                count:(NSInteger)count
             withUser:(NSString *)user
              success:(void(^)(NSArray<FootChatMessage *> *messages))successBlock
                error:(void(^)(int error_code))errorBlock {
    NSArray *messages = [self getMessages:conversationTypes lines:lines messageStatus:messageStatus from:fromIndex count:count withUser:user];
    if (successBlock) {
        successBlock(messages ?: @[]);
    }
}

- (NSArray<FootChatMessage *> *)getUserMessages:(NSString *)userId
                               conversation:(FootChatConversation *)conversation
                               contentTypes:(NSArray<NSNumber *> *)contentTypes
                                       from:(NSUInteger)fromIndex
                                      count:(NSInteger)count {
    return [[FootChatMessageStore sharedManager] getUserMessages:userId conversation:conversation contentTypes:contentTypes from:fromIndex count:count];
}

- (void)getUserMessagesV2:(NSString *)userId
             conversation:(FootChatConversation *)conversation
             contentTypes:(NSArray<NSNumber *> *)contentTypes
                     from:(NSUInteger)fromIndex
                    count:(NSInteger)count
                  success:(void(^)(NSArray<FootChatMessage *> *messages))successBlock
                    error:(void(^)(int error_code))errorBlock {
    NSArray *messages = [self getUserMessages:userId conversation:conversation contentTypes:contentTypes from:fromIndex count:count];
    if (successBlock) {
        successBlock(messages ?: @[]);
    }
}

- (NSArray<FootChatMessage *> *)getUserMessages:(NSString *)userId
                          conversationTypes:(NSArray<NSNumber *> *)conversationTypes
                                      lines:(NSArray<NSNumber *> *)lines
                               contentTypes:(NSArray<NSNumber *> *)contentTypes
                                       from:(NSUInteger)fromIndex
                                      count:(NSInteger)count {
    
    return [[FootChatMessageStore sharedManager] getUserMessages:userId conversationTypes:conversationTypes lines:lines contentTypes:contentTypes from:fromIndex count:count];
}

- (void)getUserMessagesV2:(NSString *)userId
        conversationTypes:(NSArray<NSNumber *> *)conversationTypes
                    lines:(NSArray<NSNumber *> *)lines
             contentTypes:(NSArray<NSNumber *> *)contentTypes
                     from:(NSUInteger)fromIndex
                    count:(NSInteger)count
                  success:(void(^)(NSArray<FootChatMessage *> *messages))successBlock
                    error:(void(^)(int error_code))errorBlock {
    NSArray *messages = [self getUserMessages:userId conversationTypes:conversationTypes lines:lines contentTypes:contentTypes from:fromIndex count:count];
    if (successBlock) {
        successBlock(messages ?: @[]);
    }
}

- (void)getRemoteMessages:(FootChatConversation *)conversation
                   before:(long long)beforeMessageUid
                    count:(NSUInteger)count
             contentTypes:(NSArray<NSNumber *> *)contentTypes
                  success:(void(^)(NSArray<FootChatMessage *> *messages))successBlock
                    error:(void(^)(int error_code))errorBlock {
    // 2026-12-08 SEQ 阶段：本地已经没有更早的消息时，向服务器拉一页（/message/loadHistoryMessage），落库后从本地读出返回。
    // 接口未部署或失败时返回空，和原来一样。
    if (!conversation.target.length || beforeMessageUid <= 0 || contentTypes.count > 0) {
        if (successBlock) successBlock(@[]);
        return;
    }
    NSInteger pageCount = MIN(MAX((NSInteger)count, 1), 20);
    [[FootChatSocketService sharedInstance] loadHistoryMessages:conversation msgId:beforeMessageUid offset:-pageCount
                                                     completion:^(NSInteger fetched, BOOL hasMore) {
        if (fetched <= 0) {
            if (successBlock) successBlock(@[]);
            return;
        }
        FootChatMessage *anchor = [[FootChatMessageStore sharedManager] getDBMessageByUid:beforeMessageUid];
        NSArray<FootChatMessage *> *older = anchor ?
            [[FootChatConversationStore sharedManager] qxq_getMessages:conversation cursorTime:anchor.serverTime cursorMessageId:anchor.messageId
                                                                 older:YES includeCursor:NO limit:pageCount withUser:nil] : @[];
        // qxq_getMessages 返回旧到新；调用方按服务器顺序（新到旧）逐条插到最前面，这里倒过来
        if (successBlock) successBlock([[older ?: @[] reverseObjectEnumerator] allObjects]);
    }];
}

- (void)getRemoteMessage:(long long)messageUid
                 success:(void(^)(FootChatMessage *message))successBlock
                   error:(void(^)(int error_code))errorBlock {
    if (successBlock) {
        successBlock([[FootChatMessageStore sharedManager] getDBMessageByUid:messageUid]);
    }
}

- (FootChatMessage *)getMessage:(long)messageId {
    return [[FootChatMessageStore sharedManager] getDBMessage:messageId];
}

- (FootChatMessage *)getMessageByUid:(long long)messageUid {
    return [[FootChatMessageStore sharedManager] getDBMessageByUid:messageUid];
}

- (FootChatUnreadCount *)getUnreadCount:(FootChatConversation *)conversation {
    return [[FootChatMessageStore sharedManager] getUnreadCount:conversation];
}

- (FootChatUnreadCount *)getUnreadCount:(NSArray<NSNumber *> *)conversationTypes lines:(NSArray<NSNumber *> *)lines {
    return [[FootChatMessageStore sharedManager] getUnreadCount:conversationTypes lines:lines];
}

- (void)clearUnreadStatus:(FootChatConversation *)conversation {
    return [[FootChatMessageStore sharedManager] clearUnreadStatus:conversation];
}

- (void)clearUnreadStatus:(NSArray<NSNumber *> *)conversationTypes
                    lines:(NSArray<NSNumber *> *)lines {
    [[FootChatMessageStore sharedManager] clearUnreadStatus:conversationTypes lines:lines];
}
- (void)clearAllUnreadStatus {
    [[FootChatMessageStore sharedManager] clearAllUnreadStatus];
}

- (void)clearMessageUnreadStatus:(long)messageId {
    [[FootChatMessageStore sharedManager] clearMessageUnreadStatus:messageId];
}

- (void)clearMessageUnreadStatusBefore:(long)messageId conversation:(FootChatConversation *)conversation {
    [[FootChatMessageStore sharedManager] clearMessageUnreadStatusBefore:messageId conversation:conversation];
}

- (BOOL)markAsUnRead:(FootChatConversation *)conversation syncToOtherClient:(BOOL)sync {
    return [[FootChatConversationStore sharedManager] markAsUnRead:conversation syncToOtherClient:sync];
}

- (void)setMediaMessagePlayed:(long)messageId {
    [[FootChatMessageStore sharedManager] setMediaMessagePlayed:messageId];
}

- (BOOL)setMessage:(long)messageId localExtra:(NSString *)extra {
    return [[FootChatMessageStore sharedManager] setMessage:messageId localExtra:extra];
}

- (NSMutableDictionary<NSString *, NSNumber *> *)getConversationRead:(FootChatConversation *)conversation {
    return [[FootChatConversationStore sharedManager] getConversationRead:conversation];
}

- (NSMutableDictionary<NSString *, NSNumber *> *)getMessageDelivery:(FootChatConversation *)conversation {
    return [[FootChatMessageStore sharedManager] getMessageDelivery:conversation];
}

- (BOOL)updateMessage:(long)messageId status:(FootChatMessageStatus)status {
    return [[FootChatMessageStore sharedManager] updateMessage:messageId status:status];
}

- (void)removeConversation:(FootChatConversation *)conversation clearMessage:(BOOL)clearMessage {
    [[FootChatConversationStore sharedManager] removeConversation:conversation clearMessage:clearMessage];
}

- (void)clearMessages:(FootChatConversation *)conversation {
    [[FootChatConversationStore sharedManager] clearMessages:conversation];
}

- (void)clearMessages:(FootChatConversation *)conversation before:(int64_t)before {
    [[FootChatConversationStore sharedManager] clearMessages:conversation before:before];
}

- (void)clearMessages:(NSString *)userId start:(int64_t)start end:(int64_t)end {
    [[FootChatMessageStore sharedManager] clearMessages:userId start:start end:end];
}

- (void)clearAllMessages:(BOOL)removeConversation {
    [[FootChatConversationStore sharedManager] clearAllMessages:removeConversation];
}

- (void)setConversation:(FootChatConversation *)conversation top:(int)top
                success:(void(^)(void))successBlock
                  error:(void(^)(int error_code))errorBlock {
    [[FootChatConversationStore sharedManager] setConversation:conversation top:top == 1];
    if (successBlock) successBlock();
}

- (void)setConversation:(FootChatConversation *)conversation draft:(NSString *)draft {
    [[FootChatConversationStore sharedManager] setConversation:conversation draft:draft];
}

- (void)setConversation:(FootChatConversation *)conversation
              timestamp:(long long)timestamp {
    [[FootChatConversationStore sharedManager] setConversation:conversation timestamp:timestamp];
}

- (long)getFirstUnreadMessageId:(FootChatConversation *)conversation {
    return [[FootChatConversationStore sharedManager] getFirstUnreadMessageId:conversation];
}

- (void)clearRemoteConversationMessage:(FootChatConversation *)conversation
                               success:(void(^)(void))successBlock
                                 error:(void(^)(int error_code))errorBlock {
    if (successBlock) {
        successBlock();
    }
}

- (void)searchUser:(NSString *)keyword
        searchType:(FootChatSearchUserType)searchType
              page:(int)page
           success:(void(^)(NSArray<FootChatUserInfo *> *machedUsers))successBlock
             error:(void(^)(int errorCode))errorBlock {
    
    if(keyword.length == 0) {
        successBlock(@[]);
    }
    
    if (self.userSource) {
        [self.userSource searchUser:keyword searchType:searchType page:page success:successBlock error:errorBlock];
        return;
    }
    
    if (successBlock) {
        successBlock(@[]);
    }
}

- (void)getUserInfo:(NSString *)userId
            refresh:(BOOL)refresh
            success:(void(^)(FootChatUserInfo *userInfo))successBlock
              error:(void(^)(int errorCode))errorBlock {
    if (!userId.length) {
        return;
    }
    
    if ([self.userSource respondsToSelector:@selector(getUserInfo:refresh:success:error:)]) {
        [self.userSource getUserInfo:userId refresh:refresh success:successBlock error:errorBlock];
        return;
    }
        
    FootChatUserInfo *userInfo = [[FootChatUserStore sharedManager] getUserInfo:userId];
    if (!userInfo) {
        userInfo = [[FootChatUserInfo alloc] init];
        userInfo.userId = userId;
    }
    if (successBlock) {
        successBlock(userInfo);
    }
}

- (BOOL)isMyFriend:(NSString *)userId {
    if(!userId)
        return NO;
    
    return [[FootChatUserStore sharedManager] isMyFriend:userId];
}

- (NSArray<NSString *> *)getMyFriendList:(BOOL)refresh {
    NSMutableArray *ret = [[NSMutableArray alloc] init];
    
    return [[FootChatUserStore sharedManager] getMyFriendList];
    return ret;
}

- (NSArray<FootChatFriend *> *)getFriendList:(BOOL)refresh {
    NSMutableArray *ret = [[NSMutableArray alloc] init];
    for (NSString *userId in [[FootChatUserStore sharedManager] getMyFriendList]) {
        FootChatFriend *f = [[FootChatFriend alloc] init];
        f.userId = userId;
        [ret addObject:f];
    }
    return ret;
}

- (NSArray<FootChatUserInfo *> *)searchFriends:(NSString *)keyword {
    if(!keyword)
        return nil;
    NSMutableArray<FootChatUserInfo *> *ret = [[NSMutableArray alloc] init];
    for (FootChatUserInfo *userInfo in [[FootChatUserStore sharedManager] getAllFriendInfos]) {
        if ([userInfo.userId containsString:keyword] || [userInfo.displayName containsString:keyword] || [userInfo.name containsString:keyword]) {
            [ret addObject:userInfo];
        }
    }
  return ret;
}

// 原来是空实现（直接返回空数组），"消息"页搜索里永远搜不到群。改为搜索本地群列表的群名和群备注。
- (NSArray<FootChatGroupSearchInfo *> *)searchGroups:(NSString *)keyword {
    if(!keyword)
        return nil;
    NSMutableArray<FootChatGroupSearchInfo *> *infos = [NSMutableArray array];
    for (FootChatGroupInfo *group in [[FootChatGroupStore sharedManager] searchGroupInfosWithKeyword:keyword limit:50]) {
        FootChatGroupSearchInfo *info = [[FootChatGroupSearchInfo alloc] init];
        info.groupInfo = group;
        info.keyword = keyword;
        int mask = 0;
        if (group.name.length && [group.name rangeOfString:keyword options:NSCaseInsensitiveSearch].location != NSNotFound) mask |= GroupSearchMarchTypeMask_Group_Name;
        if (group.remark.length && [group.remark rangeOfString:keyword options:NSCaseInsensitiveSearch].location != NSNotFound) mask |= GroupSearchMarchTypeMask_Group_Remark;
        info.marchType = mask ?: GroupSearchMarchTypeMask_Group_Name;
        [infos addObject:info];
    }
    return infos;
}


- (void)loadFriendRequestFromRemote {
}

- (NSArray<FootChatFriendRequest *> *)getIncommingFriendRequest {
    return @[];
}

- (NSArray<FootChatFriendRequest *> *)getOutgoingFriendRequest {
    return @[];
}

- (NSArray<FootChatFriendRequest *> *)getAllFriendRequest {
    return @[];
}

- (FootChatFriendRequest *)getFriendRequest:(NSString *)userId direction:(int)direction {
    if(!userId)
        return nil;
    return nil;
}

- (BOOL)clearFriendRequest:(int)direction beforeTime:(int64_t)beforeTime {
    return YES;
}

- (BOOL)deleteFriendRequest:(NSString *)userId direction:(int)direction {
    if(!userId.length)
        return false;
    return YES;
}

- (void)clearUnreadFriendRequestStatus {
}

- (int)getUnreadFriendRequestStatus {
    return 0;
}

- (void)sendFriendRequest:(NSString *)userId
                   reason:(NSString *)reason
                    extra:(NSString *)extra
                  success:(void(^)())successBlock
                    error:(void(^)(int error_code))errorBlock {
    if(!userId) {
        if(errorBlock) {
            errorBlock(-1);
        }
        return;
    }
    if (successBlock) {
        successBlock();
    }
}


- (void)handleFriendRequest:(NSString *)userId
                     accept:(BOOL)accpet
                      extra:(NSString *)extra
                    success:(void(^)())successBlock
                      error:(void(^)(int error_code))errorBlock {
    if(!userId) {
        if(errorBlock) {
            errorBlock(-1);
        }
        return;
    }
    if (successBlock) {
        successBlock();
    }
}

- (void)deleteFriend:(NSString *)userId
             success:(void(^)())successBlock
               error:(void(^)(int error_code))errorBlock {
    if(!userId) {
        if(errorBlock) {
            errorBlock(-1);
        }
        return;
    }
    if (successBlock) {
        successBlock();
    }
}

- (NSString *)getFriendAlias:(NSString *)friendId {
    if(!friendId) {
        return nil;
    }
    
    return [self getUserSetting:(UserSettingScope)(UserSettingScope_Custom_Begin + 1) key:friendId];
}

- (void)setFriend:(NSString *)friendId
            alias:(NSString *)alias
          success:(void(^)(void))successBlock
            error:(void(^)(int error_code))errorBlock {
    if(!friendId) {
        if(errorBlock) {
            errorBlock(-1);
        }
        return;
    }
    [self setUserSetting:(UserSettingScope)(UserSettingScope_Custom_Begin + 1) key:friendId value:alias ?: @"" success:successBlock error:errorBlock];
}

- (NSString *)getFriendExtra:(NSString *)friendId {
    if(!friendId)
        return nil;
    return [self getUserSetting:(UserSettingScope)(UserSettingScope_Custom_Begin + 2) key:friendId];
}

- (BOOL)isBlackListed:(NSString *)userId {
    if(!userId)
        return NO;
    return [[FootChatUserStore sharedManager] isBlackListed:userId] || [[self getUserSetting:(UserSettingScope)(UserSettingScope_Custom_Begin + 3) key:userId] isEqualToString:@"1"];
}

- (NSArray<NSString *> *)getBlackList:(BOOL)refresh {
    NSMutableArray *ret = [[NSMutableArray alloc] init];
    NSDictionary *settings = [self getUserSettings:(UserSettingScope)(UserSettingScope_Custom_Begin + 3)];
    [settings enumerateKeysAndObjectsUsingBlock:^(NSString *key, NSString *obj, BOOL *stop) {
        if ([obj isEqualToString:@"1"]) {
            [ret addObject:key];
        }
    }];
    return ret;
}

- (void)setBlackList:(NSString *)userId
       isBlackListed:(BOOL)isBlackListed
             success:(void(^)(void))successBlock
               error:(void(^)(int error_code))errorBlock {
    if(!userId) {
        if(errorBlock) {
            errorBlock(-1);
        }
        return;
    }
    [self setUserSetting:(UserSettingScope)(UserSettingScope_Custom_Begin + 3) key:userId value:isBlackListed ? @"1" : @"0" success:successBlock error:errorBlock];
}
- (FootChatUserInfo *)getUserInfo:(NSString *)userId refresh:(BOOL)refresh {
    if (!userId) {
        return nil;
    }
    
    if ([self.userSource respondsToSelector:@selector(getUserInfo:refresh:)]) {
        return [self.userSource getUserInfo:userId refresh:refresh];
    }
    
    return [self getUserInfo:userId inGroup:nil refresh:refresh];
}

- (FootChatUserInfo *)getUserInfo:(NSString *)userId inGroup:(NSString *)groupId refresh:(BOOL)refresh {
    if (!userId) {
        return nil;
    }
    
    if ([self.userSource respondsToSelector:@selector(getUserInfo:inGroup:refresh:)]) {
        return [self.userSource getUserInfo:userId inGroup:groupId refresh:refresh];
    }
    
    FootChatUserInfo *userInfo = groupId.length ? [[FootChatUserStore sharedManager] getUserInfo:userId inGroup:groupId] : [[FootChatUserStore sharedManager] getUserInfo:userId];
    if (!userInfo) {
        userInfo = [[FootChatUserInfo alloc] init];
        userInfo.userId = userId;
    }
    return userInfo;
}

- (NSArray<FootChatUserInfo *> *)getUserInfos:(NSArray<NSString *> *)userIds inGroup:(NSString *)groupId {
    if ([userIds count] == 0) {
        return nil;
    }
    
    if ([self.userSource respondsToSelector:@selector(getUserInfos:inGroup:)]) {
        return [self.userSource getUserInfos:userIds inGroup:groupId];;
    }
    
    NSMutableArray<FootChatUserInfo *> *ret = [[NSMutableArray alloc] init];
    NSArray<FootChatUserInfo *> *infos = groupId.length ? [[FootChatUserStore sharedManager] getUserInfos:userIds inGroup:groupId] : [[FootChatUserStore sharedManager] getUserInfos:userIds];
    for (FootChatUserInfo *userInfo in infos) {
        if ([userInfo.name isEqualToString:@"FireRobot"] || [userInfo.userId isEqualToString:@"FireRobot"] || // 86 Messenger
            [userInfo.name isEqualToString:@"wfc_file_transfer"] || // 文件传输助手
            [userInfo.name isEqualToString:@"group_message"]) { // 群通知
            continue;
        } // PGWPAMAO
        if ([self isBlackListed:userInfo.userId]) {
            continue;
        }
        [ret addObject:userInfo];
    }
    return ret;
}

- (void)uploadMedia:(NSString *)fileName
          mediaData:(NSData *)mediaData
          mediaType:(FootChatMediaType)mediaType
            success:(void(^)(NSString *remoteUrl))successBlock
           progress:(void(^)(long uploaded, long total))progressBlock
              error:(void(^)(int error_code))errorBlock {
    NSString *mimeType = @"application/octet-stream";
    if (mediaType == Media_Type_IMAGE) {
        mimeType = @"image/png";
    } else if (mediaType == Media_Type_VOICE) {
        mimeType = @"audio/amr";
    } else if (mediaType == Media_Type_VIDEO) {
        mimeType = @"video/mp4";
    }
    [[FootChatClientService sharedFootChatService] uploadFile:fileName ?: @"file"
                                           data:mediaData
                                       mimeType:mimeType
                                        success:successBlock
                                       progress:progressBlock
                                           fail:^(int error_code, NSString *message) {
        if (errorBlock) {
            errorBlock(error_code);
        }
    }];
}

- (BOOL)syncUploadMedia:(NSString *)fileName
              mediaData:(NSData *)mediaData
              mediaType:(FootChatMediaType)mediaType
                success:(void(^)(NSString *remoteUrl))successBlock
            progress:(void(^)(long uploaded, long total))progressBlock
                  error:(void(^)(int error_code))errorBlock {
    NSCondition *condition = [[NSCondition alloc] init];
    __block BOOL success = NO;

    [condition lock];
    [[FootChatIMService sharedWFCIMService] uploadMedia:fileName mediaData:mediaData mediaType:mediaType success:^(NSString *remoteUrl) {
        successBlock(remoteUrl);
        
        success = YES;
        [condition lock];
        [condition signal];
        [condition unlock];
    } progress:^(long uploaded, long total) {
        progressBlock(uploaded, total);
    } error:^(int error_code) {
        errorBlock(error_code);
        success = NO;
        [condition lock];
        [condition signal];
        [condition unlock];
    }];
    
    [condition wait];
    [condition unlock];
    
    return success;
}

- (void)getUploadUrl:(NSString *)fileName
           mediaType:(FootChatMediaType)mediaType
         contentType:(NSString *)contentType
            success:(void(^)(NSString *uploadUrl, NSString *downloadUrl, NSString *backupUploadUrl, int type))successBlock
               error:(void(^)(int error_code))errorBlock {
    if (errorBlock) {
        errorBlock(-1);
    }
}

- (BOOL)isSupportBigFilesUpload {
    return NO;
}

-(void)modifyMyInfo:(NSDictionary<NSNumber */*ModifyMyInfoType*/, NSString *> *)values
            success:(void(^)())successBlock
              error:(void(^)(int error_code))errorBlock {
    if (self.userSource) {
        [self.userSource modifyMyInfo:values success:successBlock error:errorBlock];
        return;
    }
    
    if (errorBlock) {
        errorBlock(-1);
    }
}

- (BOOL)isGlobalSilent {
    NSString *strValue = [[FootChatIMService sharedWFCIMService] getUserSetting:UserSettingScope_Global_Silent key:@""];
    return [strValue isEqualToString:@"1"];
}

- (void)setGlobalSilent:(BOOL)silent
                success:(void(^)(void))successBlock
                  error:(void(^)(int error_code))errorBlock {
    [[FootChatIMService sharedWFCIMService] setUserSetting:UserSettingScope_Global_Silent key:@"" value:silent?@"1":@"0" success:^{
        if (successBlock) {
            successBlock();
        }
    } error:^(int error_code) {
        if (errorBlock) {
            errorBlock(error_code);
        }
    }];
}

- (BOOL)isVoipNotificationSilent {
    NSString *strValue = [[FootChatIMService sharedWFCIMService] getUserSetting:UserSettingScope_Voip_Silent key:@""];
    return [strValue isEqualToString:@"1"];
}

- (void)setVoipNotificationSilent:(BOOL)silent
                          success:(void(^)(void))successBlock
                            error:(void(^)(int error_code))errorBlock {
    [[FootChatIMService sharedWFCIMService] setUserSetting:UserSettingScope_Voip_Silent key:@"" value:silent?@"1":@"0" success:^{
        if (successBlock) {
            successBlock();
        }
    } error:^(int error_code) {
        if (errorBlock) {
            errorBlock(error_code);
        }
    }];
}
- (BOOL)isEnableSyncDraft {
    NSString *strValue = [[FootChatIMService sharedWFCIMService] getUserSetting:UserSettingScope_Disable_Sync_Draft key:@""];
    return ![strValue isEqualToString:@"1"];
}

- (void)setEnableSyncDraft:(BOOL)enable
                    success:(void(^)(void))successBlock
                      error:(void(^)(int error_code))errorBlock {
    [[FootChatIMService sharedWFCIMService] setUserSetting:UserSettingScope_Disable_Sync_Draft key:@"" value:enable?@"0":@"1" success:^{
        if (successBlock) {
            successBlock();
        }
    } error:^(int error_code) {
        if (errorBlock) {
            errorBlock(error_code);
        }
    }];
}

- (BOOL)isUserEnableReceipt {
    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    NSString *key = [NSString stringWithFormat:@"%@_%@",@"Receipt",userId];
    return  [[[NSUserDefaults standardUserDefaults] objectForKey:key] boolValue];
    
    NSString *strValue = [[FootChatIMService sharedWFCIMService] getUserSetting:UserSettingScope_DisableRecipt key:@""];
    return ![strValue isEqualToString:@"1"];
}

- (void)setUserEnableReceipt:(BOOL)enable
                success:(void(^)(void))successBlock
                  error:(void(^)(int error_code))errorBlock {
    [[FootChatIMService sharedWFCIMService] setUserSetting:UserSettingScope_DisableRecipt key:@"" value:enable?@"0":@"1" success:^{
        if (successBlock) {
            successBlock();
        }
    } error:^(int error_code) {
        if (errorBlock) {
            errorBlock(error_code);
        }
    }];
}

- (void)getNoDisturbingTimes:(void(^)(int startMins, int endMins))resultBlock
                       error:(void(^)(int error_code))errorBlock {
    NSString *strValue = [[FootChatIMService sharedWFCIMService] getUserSetting:UserSettingScope_No_Disturbing key:@""];
    if (strValue.length) {
        NSArray<NSString *> *arrs = [strValue componentsSeparatedByString:@"|"];
        if (arrs.count == 2) {
            int startMins = [arrs[0] intValue];
            int endMins = [arrs[1] intValue];
            resultBlock(startMins, endMins);
        } else {
            if(errorBlock) {
                errorBlock(-1);
            }
        }
    } else {
        if(errorBlock) {
            errorBlock(-1);
        }
    }
}

- (void)setNoDisturbingTimes:(int)startMins
                     endMins:(int)endMins
                     success:(void(^)(void))successBlock
                       error:(void(^)(int error_code))errorBlock {
    [[FootChatIMService sharedWFCIMService] setUserSetting:UserSettingScope_No_Disturbing key:@"" value:[NSString stringWithFormat:@"%d|%d", startMins, endMins] success:successBlock error:errorBlock];
}

- (void)clearNoDisturbingTimes:(void(^)(void))successBlock
                         error:(void(^)(int error_code))errorBlock {
    [[FootChatIMService sharedWFCIMService] setUserSetting:UserSettingScope_No_Disturbing key:@"" value:@"" success:successBlock error:errorBlock];
}

- (BOOL)isNoDisturbing {
    __block BOOL isNoDisturbing = NO;
    [self getNoDisturbingTimes:^(int startMins, int endMins) {
        NSCalendar *calendar = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];
        NSDateComponents *nowCmps = [calendar components:NSCalendarUnitHour|NSCalendarUnitMinute fromDate:[NSDate date]];
        int nowMins = (int)(nowCmps.hour * 60 + nowCmps.minute);
        if (endMins > startMins) {
            if (endMins > nowMins && nowMins > startMins) {
                isNoDisturbing = YES;
            }
        } else {
            if (endMins > nowMins || nowMins > startMins) {
                isNoDisturbing = YES;
            }
        }
        
    } error:^(int error_code) {
        
    }];
    return isNoDisturbing;
}

- (BOOL)isHiddenNotificationDetail {
    NSString *strValue = [[FootChatIMService sharedWFCIMService] getUserSetting:UserSettingScope_Hidden_Notification_Detail key:@""];
    return [strValue isEqualToString:@"1"];
}

- (void)setHiddenNotificationDetail:(BOOL)hidden
                success:(void(^)(void))successBlock
                  error:(void(^)(int error_code))errorBlock {
    [[FootChatIMService sharedWFCIMService] setUserSetting:UserSettingScope_Hidden_Notification_Detail key:@"" value:hidden?@"1":@"0" success:^{
        if (successBlock) {
            successBlock();
        }
    } error:^(int error_code) {
        if (errorBlock) {
            errorBlock(error_code);
        }
    }];
}

//UserSettingScope_Hidden_Notification_Detail = 4,
- (BOOL)isHiddenGroupMemberName:(NSString *)groupId {
    NSString *strValue = [[FootChatIMService sharedWFCIMService] getUserSetting:UserSettingScope_Group_Hide_Nickname key:groupId];
    return [strValue isEqualToString:@"1"];
}

- (void)setHiddenGroupMemberName:(BOOL)hidden
                           group:(NSString *)groupId
                            success:(void(^)(void))successBlock
                              error:(void(^)(int error_code))errorBlock {
    [[FootChatIMService sharedWFCIMService] setUserSetting:UserSettingScope_Group_Hide_Nickname key:groupId value:hidden?@"1":@"0" success:^{
        if (successBlock) {
            successBlock();
        }
    } error:^(int error_code) {
        if (errorBlock) {
            errorBlock(error_code);
        }
    }];
}

-(void)getMyGroups:(void(^)(NSArray<NSString *> *))successBlock
                error:(void(^)(int error_code))errorBlock {
    if (successBlock) {
        successBlock(@[]);
    }
}

- (void)getCommonGroups:(NSString *)userId
                success:(void(^)(NSArray<NSString *> *))successBlock
                  error:(void(^)(int error_code))errorBlock {
    if (successBlock) {
        successBlock(@[]);
    }
}

- (BOOL)deleteMessage:(long)messageId {
    FootChatMessage *msg = [[FootChatMessageStore sharedManager] getDBMessage:messageId];
    NSString *path = @"/deletePrivateMessage";
    if (msg.conversation.type == Group_Type) {
        path = @"/deleteGroupMessage";
    }
    if (msg.messageUid) {
        [[FootChatClientService sharedFootChatService] postRequestWithPath:path
                                                        data:@{@"messageId":@(msg.messageUid),@"to":msg.conversation.target}
                                                     success:^(NSDictionary * _Nonnull responseDict) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [[NSNotificationCenter defaultCenter] postNotificationName:kDeleteMessages object:@(msg.messageUid)];
            });

        } failure:^(NSError * _Nonnull error) {
            
        }];
    }
    return [[FootChatMessageStore sharedManager] deleteMessage:messageId];
}

- (BOOL)batchDeleteMessages:(NSArray<NSNumber *> *)messageUids {
    
    
    return [[FootChatMessageStore sharedManager] batchDeleteMessages:messageUids];
}

- (void)deleteRemoteMessage:(long long)messageUid
                    success:(void(^)(void))successBlock
                      error:(void(^)(int error_code))errorBlock  {
    if (successBlock) {
        successBlock();
    }
}

- (void)updateRemoteMessage:(long long)messageUid
                    content:(FootChatMessageContent *)content
                 distribute:(BOOL)distribute
                updateLocal:(BOOL)updateLocal
                    success:(void(^)(void))successBlock
                      error:(void(^)(int error_code))errorBlock {
    if (successBlock) {
        successBlock();
    }
}

- (NSArray<FootChatConversationSearchInfo *> *)searchConversation:(NSString *)keyword inConversation:(NSArray<NSNumber *> *)conversationTypes lines:(NSArray<NSNumber *> *)lines {
    return [self searchConversation:keyword inConversation:conversationTypes lines:lines startTime:0 endTime:0 desc:YES limit:50 offset:0];
}

- (NSArray<FootChatConversationSearchInfo *> *)searchConversation:(NSString *)keyword inConversation:(NSArray<NSNumber *> *)conversationTypes lines:(NSArray<NSNumber *> *)lines startTime:(int64_t)startTime endTime:(int64_t)endTime desc:(BOOL)desc limit:(int)limit offset:(int)offset {
    return [[FootChatMessageStore sharedManager] searchConversation:keyword inConversation:conversationTypes lines:lines startTime:startTime endTime:endTime desc:desc limit:limit offset:offset];
}

- (NSArray<FootChatConversationSearchInfo *> *)searchConversation:(NSString *)keyword
                                               inConversation:(NSArray<NSNumber *> *)conversationTypes
                                                        lines:(NSArray<NSNumber *> *)lines
                                                     cntTypes:(NSArray<NSNumber *> *)cntTypes
                                                    startTime:(int64_t)startTime
                                                      endTime:(int64_t)endTime
                                                         desc:(BOOL)desc
                                                        limit:(int)limit
                                                       offset:(int)offset
                                             onlyMentionedMsg:(BOOL)onlyMentionedMsg {
    
    return [[FootChatMessageStore sharedManager] searchConversation:keyword inConversation:conversationTypes lines:lines cntTypes:cntTypes startTime:startTime endTime:endTime desc:desc limit:limit offset:offset onlyMentionedMsg:onlyMentionedMsg];
}

- (NSArray<FootChatMessage *> *)searchMessage:(FootChatConversation *)conversation
                                  keyword:(NSString *)keyword
                                    order:(BOOL)desc
                                    limit:(int)limit
                                   offset:(int)offset
                                 withUser:(NSString *)withUser {
    
    return [[FootChatMessageStore sharedManager] searchMessage:conversation keyword:keyword order:desc limit:limit offset:offset withUser:withUser];
}

- (NSArray<FootChatMessage *> *)searchMessage:(FootChatConversation *)conversation
                                  keyword:(NSString *)keyword
                             contentTypes:(NSArray<NSNumber *> *)contentTypes
                                    order:(BOOL)desc
                                    limit:(int)limit
                                   offset:(int)offset
                                 withUser:(NSString *)withUser {
    return [[FootChatMessageStore sharedManager] searchMessage:conversation keyword:keyword contentTypes:contentTypes order:desc limit:limit offset:offset withUser:withUser];
}

- (NSArray<FootChatMessage *> *)searchMessage:(FootChatConversation *)conversation
                                  keyword:(NSString *)keyword
                             contentTypes:(NSArray<NSNumber *> *)contentTypes
                                startTime:(int64_t)startTime
                                  endTime:(int64_t)endTime
                                    order:(BOOL)desc
                                    limit:(int)limit
                                   offset:(int)offset
                                 withUser:(NSString *)withUser {
    return [[FootChatMessageStore sharedManager] searchMessage:conversation keyword:keyword contentTypes:contentTypes startTime:startTime endTime:endTime order:desc limit:limit offset:offset withUser:withUser];
}

- (NSArray<FootChatMessage *> *)searchMentionedMessages:(FootChatConversation *)conversation
                                            keyword:(NSString *)keyword
                                              order:(BOOL)desc
                                              limit:(int)limit
                                             offset:(int)offset {
    return [[FootChatMessageStore sharedManager] searchMentionedMessages:conversation keyword:keyword order:desc limit:limit offset:offset];
}

- (NSArray<FootChatMessage *> *)searchMessage:(NSArray<NSNumber *> *)conversationTypes
                                    lines:(NSArray<NSNumber *> *)lines
                             contentTypes:(NSArray<NSNumber *> *)contentTypes
                                  keyword:(NSString *)keyword
                                     from:(NSUInteger)fromIndex
                                    count:(NSInteger)count
                                 withUser:(NSString *)withUser {
    
    return [[FootChatMessageStore sharedManager] searchMessage:conversationTypes lines:lines contentTypes:contentTypes keyword:keyword from:fromIndex count:count withUser:withUser];
}

- (NSArray<FootChatMessage *> *)searchMentionedMessage:(NSArray<NSNumber *> *)conversationTypes
                                             lines:(NSArray<NSNumber *> *)lines
                                           keyword:(NSString *)keyword
                                             order:(BOOL)desc
                                             limit:(int)limit
                                            offset:(int)offset {
    return [[FootChatMessageStore sharedManager] searchMentionedMessage:conversationTypes lines:lines keyword:keyword order:desc limit:limit offset:offset];
}

- (void)createGroup:(NSString *)groupId
               name:(NSString *)groupName
           portrait:(NSString *)groupPortrait
               type:(FootChatGroupType)type
         groupExtra:(NSString *)groupExtra
            members:(NSArray *)groupMembers
        memberExtra:(NSString *)memberExtra
        notifyLines:(NSArray<NSNumber *> *)notifyLines
      notifyContent:(FootChatMessageContent *)notifyContent
            success:(void(^)(NSString *groupId))successBlock
              error:(void(^)(int error_code))errorBlock {

    if (successBlock) {
        successBlock(groupId ?: @"");
    }
}

- (void)addMembers:(NSArray *)members
           toGroup:(NSString *)groupId
       memberExtra:(NSString *)memberExtra
       notifyLines:(NSArray<NSNumber *> *)notifyLines
     notifyContent:(FootChatMessageContent *)notifyContent
           success:(void(^)())successBlock
             error:(void(^)(int error_code))errorBlock {
    if(groupId.length == 0) {
        if(errorBlock) {
            errorBlock(-1);
        }
        return;
    }

    if (successBlock) {
        successBlock();
    }
}

- (void)kickoffMembers:(NSArray *)members
             fromGroup:(NSString *)groupId
           notifyLines:(NSArray<NSNumber *> *)notifyLines
         notifyContent:(FootChatMessageContent *)notifyContent
               success:(void(^)())successBlock
                 error:(void(^)(int error_code))errorBlock {

    if(groupId.length == 0) {
        if(errorBlock) {
            errorBlock(-1);
        }
        return;
    }
    
    if (successBlock) {
        successBlock();
    }
}

- (void)quitGroup:(NSString *)groupId
      notifyLines:(NSArray<NSNumber *> *)notifyLines
    notifyContent:(FootChatMessageContent *)notifyContent
          success:(void(^)())successBlock
            error:(void(^)(int error_code))errorBlock {

    if(groupId.length == 0) {
        if(errorBlock) {
            errorBlock(-1);
        }
        return;
    }
    
    if (successBlock) {
        successBlock();
    }
}

- (void)dismissGroup:(NSString *)groupId
         notifyLines:(NSArray<NSNumber *> *)notifyLines
       notifyContent:(FootChatMessageContent *)notifyContent
             success:(void(^)())successBlock
               error:(void(^)(int error_code))errorBlock {

    if(groupId.length == 0) {
        if(errorBlock) {
            errorBlock(-1);
        }
        return;
    }
    
    if (successBlock) {
        successBlock();
    }
}

- (void)modifyGroupInfo:(NSString *)groupId
                   type:(ModifyGroupInfoType)type
               newValue:(NSString *)newValue
            notifyLines:(NSArray<NSNumber *> *)notifyLines
          notifyContent:(FootChatMessageContent *)notifyContent
                success:(void(^)(void))successBlock
                  error:(void(^)(int error_code))errorBlock {
    
    if(groupId.length == 0) {
        if(errorBlock) {
            errorBlock(-1);
        }
        return;
    }
    
    if (successBlock) {
        successBlock();
    }
}

- (void)modifyGroupAlias:(NSString *)groupId
                   alias:(NSString *)newAlias
             notifyLines:(NSArray<NSNumber *> *)notifyLines
           notifyContent:(FootChatMessageContent *)notifyContent
                 success:(void(^)())successBlock
                   error:(void(^)(int error_code))errorBlock {
    
    if(groupId.length == 0) {
        if(errorBlock) {
            errorBlock(-1);
        }
        return;
    }
    
    if (successBlock) {
        successBlock();
    }
}

- (void)modifyGroupMemberAlias:(NSString *)groupId
                      memberId:(NSString *)memberId
                         alias:(NSString *)newAlias
                   notifyLines:(NSArray<NSNumber *> *)notifyLines
                 notifyContent:(FootChatMessageContent *)notifyContent
                       success:(void(^)(void))successBlock
                         error:(void(^)(int error_code))errorBlock {
    if(groupId.length == 0) {
        if(errorBlock) {
            errorBlock(-1);
        }
        return;
    }
    
    if (successBlock) {
        successBlock();
    }
}

- (void)modifyGroupMemberExtra:(NSString *)groupId
                         extra:(NSString *)extra
                   notifyLines:(NSArray<NSNumber *> *)notifyLines
                 notifyContent:(FootChatMessageContent *)notifyContent
                       success:(void(^)(void))successBlock
                         error:(void(^)(int error_code))errorBlock {
    [self modifyGroupMemberExtra:groupId memberId:[FootChatNetworkService sharedInstance].userId extra:extra notifyLines:notifyLines notifyContent:notifyContent success:successBlock error:errorBlock];
}

- (void)modifyGroupMemberExtra:(NSString *)groupId
                      memberId:(NSString *)memberId
                         extra:(NSString *)extra
                   notifyLines:(NSArray<NSNumber *> *)notifyLines
                 notifyContent:(FootChatMessageContent *)notifyContent
                       success:(void(^)(void))successBlock
                         error:(void(^)(int error_code))errorBlock {
    if(groupId.length == 0) {
        if(errorBlock) {
            errorBlock(-1);
        }
        return;
    }
    if (successBlock) {
        successBlock();
    }
}

- (NSArray<FootChatGroupMember *> *)getGroupMembers:(NSString *)groupId
                             forceUpdate:(BOOL)refresh {
    if(groupId.length == 0) {
        return nil;
    }
    NSMutableArray *output = [[NSMutableArray alloc] init];
    for(FootChatGroupMember *member in [[FootChatGroupStore sharedManager] getGroupMembers:groupId]) {
        if ([member.memberId isEqualToString:@"FireRobot"] || [member.memberId isEqualToString:@"wfc_file_transfer"]) {
            continue;
        }
        [output addObject:member];
    }
    return output;
}

- (NSArray<FootChatGroupMember *> *)getGroupMembers:(NSString *)groupId
                             type:(FootChatGroupMemberType)memberType {
    if(groupId.length == 0) {
        return nil;
    }
    NSMutableArray *output = [[NSMutableArray alloc] init];
    for(FootChatGroupMember *member in [[FootChatGroupStore sharedManager] getGroupMembers:groupId]) {
        if (member.type == memberType) {
            [output addObject:member];
        }
    }
    return output;
}

- (NSArray<FootChatGroupMember *> *)getGroupMembers:(NSString *)groupId
                                          count:(int)count {
    if(groupId.length == 0) {
        return nil;
    }
    NSArray *members = [[FootChatGroupStore sharedManager] getGroupMembers:groupId];
    NSMutableArray *output = [[NSMutableArray alloc] init];
    for (NSInteger i = 0; i < members.count && i < count; i++) {
        [output addObject:members[i]];
    }
    return output;
}

- (void)getGroupMembers:(NSString *)groupId
                refresh:(BOOL)refresh
                success:(void(^)(NSString *groupId, NSArray<FootChatGroupMember *> *))successBlock
                  error:(void(^)(int errorCode))errorBlock {
    if(groupId.length == 0) {
        if(errorBlock) {
            errorBlock(-1);
        }
        return;
    }
    if (successBlock) {
        successBlock(groupId, [[FootChatGroupStore sharedManager] getGroupMembers:groupId]);
    }
}

- (FootChatGroupMember *)getGroupMember:(NSString *)groupId
                           memberId:(NSString *)memberId {
    if (!groupId || !memberId) {
        return nil;
    }
    return [[FootChatGroupStore sharedManager] getGroupMember:groupId memberId:memberId];
}

- (void)transferGroup:(NSString *)groupId
                   to:(NSString *)newOwner
          notifyLines:(NSArray<NSNumber *> *)notifyLines
        notifyContent:(FootChatMessageContent *)notifyContent
              success:(void(^)())successBlock
                error:(void(^)(int error_code))errorBlock {
    if(groupId.length == 0) {
        if(errorBlock) {
            errorBlock(-1);
        }
        return;
    }
    if (successBlock) {
        successBlock();
    }
}

- (void)setGroupManager:(NSString *)groupId
                  isSet:(BOOL)isSet
              memberIds:(NSArray<NSString *> *)memberIds
            notifyLines:(NSArray<NSNumber *> *)notifyLines
          notifyContent:(FootChatMessageContent *)notifyContent
                success:(void(^)(void))successBlock
                  error:(void(^)(int error_code))errorBlock {
    
    if(groupId.length == 0) {
        if(errorBlock) {
            errorBlock(-1);
        }
        return;
    }
    
    if (successBlock) {
        successBlock();
    }
}
- (void)muteGroupMember:(NSString *)groupId
                     isSet:(BOOL)isSet
                 memberIds:(NSArray<NSString *> *)memberIds
               notifyLines:(NSArray<NSNumber *> *)notifyLines
             notifyContent:(FootChatMessageContent *)notifyContent
                   success:(void(^)(void))successBlock
                     error:(void(^)(int error_code))errorBlock {
    if(groupId.length == 0) {
        if(errorBlock) {
            errorBlock(-1);
        }
        return;
    }
    
    if (successBlock) {
        successBlock();
    }
}

- (void)allowGroupMember:(NSString *)groupId
                     isSet:(BOOL)isSet
                 memberIds:(NSArray<NSString *> *)memberIds
               notifyLines:(NSArray<NSNumber *> *)notifyLines
             notifyContent:(FootChatMessageContent *)notifyContent
                   success:(void(^)(void))successBlock
                     error:(void(^)(int error_code))errorBlock {
    if(!groupId.length) {
        if(errorBlock) {
            errorBlock(-1);
        }
        return;
    }
    
    if (successBlock) {
        successBlock();
    }
}

- (NSString *)getGroupRemark:(NSString *)groupId {
    return [self getUserSetting:UserSettingScope_Group_Remark key:groupId];
}

- (void)setGroup:(NSString *)groupId
          remark:(NSString *)remark
         success:(void(^)(void))successBlock
           error:(void(^)(int error_code))errorBlock {
    [self setUserSetting:UserSettingScope_Group_Remark key:groupId value:remark ?: @"" success:successBlock error:errorBlock];
}

- (NSArray<NSString *> *)getFavGroups {
    NSDictionary *favGroupDict = [[FootChatIMService sharedWFCIMService] getUserSettings:UserSettingScope_Favourite_Group];
    NSMutableArray *ids = [[NSMutableArray alloc] init];
    [favGroupDict enumerateKeysAndObjectsUsingBlock:^(id  _Nonnull key, id  _Nonnull obj, BOOL * _Nonnull stop) {
        if ([obj isEqualToString:@"1"]) {
            [ids addObject:key];
        }
    }];
    return ids;
}

- (BOOL)isFavGroup:(NSString *)groupId {
    NSString *strValue = [[FootChatIMService sharedWFCIMService] getUserSetting:UserSettingScope_Favourite_Group key:groupId];
    if ([strValue isEqualToString:@"1"]) {
        return YES;
    }
    return NO;
}

- (void)setFavGroup:(NSString *)groupId fav:(BOOL)fav success:(void(^)(void))successBlock error:(void(^)(int errorCode))errorBlock {
    [[FootChatIMService sharedWFCIMService] setUserSetting:UserSettingScope_Favourite_Group key:groupId value:fav? @"1" : @"0" success:successBlock error:errorBlock];
}
- (FootChatGroupInfo *)getGroupInfo:(NSString *)groupId refresh:(BOOL)refresh {
    if (!groupId) {
        return nil;
    }
    if(![groupId isKindOfClass:NSString.class]) {
        return nil;
    }
    FootChatGroupInfo *group = [[FootChatGroupStore sharedManager] getGroupInfoFromDB:groupId];
    return group;
}

- (NSArray<FootChatGroupInfo *> *)getGroupInfos:(NSArray<NSString *> *)groupIds
                                    refresh:(BOOL)refresh {
    if (![groupIds count]) {
        return nil;
    }
    return [[FootChatGroupStore sharedManager] getGroupInfos:groupIds];
}

- (void)getGroupInfo:(NSString *)groupId
             refresh:(BOOL)refresh
             success:(void(^)(FootChatGroupInfo *groupInfo))successBlock
               error:(void(^)(int errorCode))errorBlock {
    if(!groupId.length) {
        if(errorBlock) {
            errorBlock(-1);
        }
        return;
    }
    FootChatGroupInfo *group = [[FootChatGroupStore sharedManager] getGroupInfoFromDB:groupId];
    if (successBlock) {
        successBlock(group);
    }
}

- (NSString *)getUserSetting:(UserSettingScope)scope key:(NSString *)key {
    if (!key) {
        key = @"";
    }
    NSString *value = [[NSUserDefaults standardUserDefaults] stringForKey:FootChatUserSettingStorageKey(scope, key)];
    return value ?: @"";
}

- (NSDictionary<NSString *, NSString *> *)getUserSettings:(UserSettingScope)scope {
    NSMutableDictionary *result = [[NSMutableDictionary alloc] init];
    NSString *prefix = FootChatUserSettingStoragePrefix(scope);
    NSDictionary *allSettings = [[NSUserDefaults standardUserDefaults] dictionaryRepresentation];
    [allSettings enumerateKeysAndObjectsUsingBlock:^(NSString *storageKey, id obj, BOOL *stop) {
        if ([storageKey hasPrefix:prefix] && [obj isKindOfClass:NSString.class]) {
            NSString *key = [storageKey substringFromIndex:prefix.length];
            result[key] = obj;
        }
    }];
    return result;
}

- (void)setUserSetting:(UserSettingScope)scope key:(NSString *)key value:(NSString *)value
               success:(void(^)())successBlock
                 error:(void(^)(int error_code))errorBlock {
    if(!key) {
        key = @"";
    }
    if(!value) {
        value = @"";
    }
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setObject:value forKey:FootChatUserSettingStorageKey(scope, key)];
    [defaults synchronize];
    if(successBlock) {
        successBlock();
    }
    [[NSNotificationCenter defaultCenter] postNotificationName:kSettingUpdated object:nil];
}

- (void)setConversation:(FootChatConversation *)conversation silent:(BOOL)silent
                success:(void(^)())successBlock
                  error:(void(^)(int error_code))errorBlock {
    [[FootChatConversationStore sharedManager] setConversation:conversation silent:silent];
    if (successBlock) successBlock();
}

- (BOOL)isConversationSilent:(FootChatConversation *)conversation {
    return [[FootChatConversationStore sharedManager] getConversationInfo:conversation].isSilent;
}

- (FootChatMessageContent *)messageContentFromPayload:(FootChatMessagePayload *)payload {
    if(self.rawMessage && (payload.contentType < 400 || payload.contentType >= 500)) {
        FootChatRawMessageContent *rawContent = [[FootChatRawMessageContent alloc] init];
        rawContent.payload = payload;
        return rawContent;
    }
    
    int contenttype = payload.contentType;
    Class contentClass = self.MessageContentMaps[@(contenttype)];
    if (contentClass != nil) {
        id messageInstance = [[contentClass alloc] init];
        
        if ([contentClass conformsToProtocol:@protocol(FootChatMessageContent)]) {
            if ([messageInstance respondsToSelector:@selector(decode:)]) {
                [messageInstance performSelector:@selector(decode:)
                                      withObject:payload];
            }
        }
        return messageInstance;
    }
    FootChatUnknownMessageContent *unknownMsg = [[FootChatUnknownMessageContent alloc] init];
    [unknownMsg decode:payload];
    return unknownMsg;
}

- (FootChatMessage *)insert:(FootChatConversation *)conversation
                 sender:(NSString *)sender
                content:(FootChatMessageContent *)content
                 status:(FootChatMessageStatus)status
                 notify:(BOOL)notify
                toUsers:(NSArray<NSString *> *)toUsers
             serverTime:(long long)serverTime {
    return [[FootChatConversationStore sharedManager] insert:conversation sender:sender content:content status:status notify:notify toUsers:toUsers serverTime:serverTime];
}

- (void)updateMessage:(long)messageId
              content:(FootChatMessageContent *)content {
    [[FootChatMessageStore sharedManager] updateMessage:messageId content:content];
}

- (void)updateMessage:(long)messageId
              content:(FootChatMessageContent *)content
            timestamp:(long long)timestamp {
    [[FootChatMessageStore sharedManager] updateMessage:messageId content:content timestamp:timestamp];
}

- (void)registerMessageContent:(Class)contentClass {
    int contenttype;
    if (class_getClassMethod(contentClass, @selector(getContentType))) {
        contenttype = [contentClass getContentType];
        if(self.MessageContentMaps[@(contenttype)] && ![contentClass isEqual:self.MessageContentMaps[@(contenttype)]]) {
            NSLog(@"****************************************");
            NSLog(@"Error, duplicate message content type %d", contenttype);
            NSLog(@"****************************************");
#if DEBUG
            @throw [[NSException alloc] initWithName:@"重复定义消息" reason:[NSString stringWithFormat:@"消息类型(%d)重复定义在消息(%@)和(%@)中", contenttype, NSStringFromClass(contentClass), NSStringFromClass(self.MessageContentMaps[@(contenttype)])] userInfo:nil];
#endif
        }
        self.MessageContentMaps[@(contenttype)] = contentClass;
        int contentflag = [contentClass getContentFlags];
        
        [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
            BOOL success = [db executeUpdate:
                            @"REPLACE INTO t_message_flag (content_type, content_flag) VALUES (?, ?)",
                            @(contenttype), @(contentflag)];
            if (!success) {
                NSLog(@"[DB] Failed to register message flag for type %d", contenttype);
            }
        }];
    } else {
        return;
    }
}

- (void)registerMessageFlag:(int)contentType flag:(int)contentFlag {
    [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
        BOOL success = [db executeUpdate:
                        @"REPLACE INTO t_message_flag (content_type, content_flag) VALUES (?, ?)",
                        @(contentType), @(contentFlag)];
        if (!success) {
            NSLog(@"[DB] Failed to register message flag. type=%d flag=%d", contentType, contentFlag);
        }
    }];
}

- (void)joinChatroom:(NSString *)chatroomId
             success:(void(^)(void))successBlock
               error:(void(^)(int error_code))errorBlock {
    if(!chatroomId) {
        if(errorBlock) {
            errorBlock(-1);
        }
        return;
    }
    if (successBlock) {
        successBlock();
    }
}

- (void)quitChatroom:(NSString *)chatroomId
             success:(void(^)(void))successBlock
               error:(void(^)(int error_code))errorBlock {
    if(!chatroomId) {
        if(errorBlock) {
            errorBlock(-1);
        }
        return;
    }
    if (successBlock) {
        successBlock();
    }
}

- (void)getChatroomInfo:(NSString *)chatroomId
                upateDt:(long long)updateDt
                success:(void(^)(FootChatChatroomInfo *chatroomInfo))successBlock
                  error:(void(^)(int error_code))errorBlock {
    if(!chatroomId) {
        if(errorBlock) {
            errorBlock(-1);
        }
        return;
    }
    if (successBlock) {
        successBlock(nil);
    }
}

- (void)getChatroomMemberInfo:(NSString *)chatroomId
                     maxCount:(int)maxCount
                      success:(void(^)(FootChatChatroomMemberInfo *memberInfo))successBlock
                        error:(void(^)(int error_code))errorBlock {
    if (maxCount <= 0) {
        maxCount = 30;
    }
    if(!chatroomId) {
        if(errorBlock) {
            errorBlock(-1);
        }
        return;
    }
    if (successBlock) {
        successBlock(nil);
    }
}

- (NSString *)getJoinedChatroomId {
    return nil;
}

- (void)createChannel:(NSString *)channelName
             portrait:(NSString *)channelPortrait
                 desc:(NSString *)desc
                extra:(NSString *)extra
              success:(void(^)(FootChatChannelInfo *channelInfo))successBlock
                error:(void(^)(int error_code))errorBlock {
    if (!extra) {
        extra = @"";
    }
    if (errorBlock) {
        errorBlock(-1);
    }
}

- (void)destoryChannel:(NSString *)channelId
              success:(void(^)(void))successBlock
                error:(void(^)(int error_code))errorBlock {
    if(!channelId) {
        if(errorBlock) {
            errorBlock(-1);
        }
        return;
    }
    if (successBlock) {
        successBlock();
    }
}

- (FootChatChannelInfo *)getChannelInfo:(NSString *)channelId
                            refresh:(BOOL)refresh {
    if(!channelId) {
        return nil;
    }
    return nil;
}

- (void)modifyChannelInfo:(NSString *)channelId
                     type:(ModifyChannelInfoType)type
                 newValue:(NSString *)newValue
                  success:(void(^)(void))successBlock
                    error:(void(^)(int error_code))errorBlock {
    if(!channelId || !newValue) {
        if(errorBlock) {
            errorBlock(-1);
        }
        return;
    }
    if (successBlock) {
        successBlock();
    }
}

- (void)searchChannel:(NSString *)keyword success:(void(^)(NSArray<FootChatChannelInfo *> *machedChannels))successBlock error:(void(^)(int errorCode))errorBlock {
    
    if(!keyword.length) {
        successBlock(@[]);
        return;
    }
    if (successBlock) {
        successBlock(@[]);
    }
}

- (BOOL)isListenedChannel:(NSString *)channelId {
    if([@"1" isEqualToString:[self getUserSetting:UserSettingScope_Listened_Channel key:channelId]]) {
        return YES;
    }
    return NO;
}

- (void)listenChannel:(NSString *)channelId listen:(BOOL)listen success:(void(^)(void))successBlock error:(void(^)(int errorCode))errorBlock {
    if(!channelId) {
        if(errorBlock) {
            errorBlock(-1);
        }
        return;
    }
    [self setUserSetting:UserSettingScope_Listened_Channel key:channelId value:listen ? @"1" : @"0" success:successBlock error:errorBlock];
}

- (NSArray<NSString *> *)getMyChannels {
    NSDictionary *myChannelDict = [[FootChatIMService sharedWFCIMService] getUserSettings:UserSettingScope_My_Channel];
    NSMutableArray *ids = [[NSMutableArray alloc] init];
    [myChannelDict enumerateKeysAndObjectsUsingBlock:^(id  _Nonnull key, id  _Nonnull obj, BOOL * _Nonnull stop) {
        if ([obj isEqualToString:@"1"]) {
            [ids addObject:key];
        }
    }];
    return ids;
}
- (NSArray<NSString *> *)getListenedChannels {
    NSDictionary *myChannelDict = [[FootChatIMService sharedWFCIMService] getUserSettings:UserSettingScope_Listened_Channel];
    NSMutableArray *ids = [[NSMutableArray alloc] init];
    [myChannelDict enumerateKeysAndObjectsUsingBlock:^(id  _Nonnull key, id  _Nonnull obj, BOOL * _Nonnull stop) {
        if ([obj isEqualToString:@"1"]) {
            [ids addObject:key];
        }
    }];
    return ids;
}

- (void)getRemoteListenedChannels:(void(^)(NSArray<NSString *> *))successBlock error:(void(^)(int errorCode))errorBlock {
    if (successBlock) {
        successBlock([self getListenedChannels]);
    }
}

- (void)createSecretChat:(NSString *)userId
                success:(void(^)(NSString *targetId, int line))successBlock
                  error:(void(^)(int error_code))errorBlock {
    if (errorBlock) {
        errorBlock(-1);
    }
}

- (void)destroySecretChat:(NSString *)targetId
                  success:(void(^)(void))successBlock
                    error:(void(^)(int error_code))errorBlock {
    if (successBlock) {
        successBlock();
    }
}

- (FootChatSecretChatInfo *)getSecretChatInfo:(NSString *)targetId {
    return nil;
}

- (NSData *)encodeSecretChat:(NSString *)targetId mediaData:(NSData *)data {
    return data;
}

- (NSData *)decodeSecretChat:(NSString *)targetId mediaData:(NSData *)encryptData {
    return encryptData;
}

- (void)setSecretChat:(NSString *)targetId burnTime:(int)millisecond {
}

- (NSArray<FootChatPCOnlineInfo *> *)getPCOnlineInfos {
    NSString *pcOnline = [self getUserSetting:UserSettingScope_PC_Online key:@"PC"];
    NSString *webOnline = [self getUserSetting:UserSettingScope_PC_Online key:@"Web"];
    NSString *wxOnline = [self getUserSetting:UserSettingScope_PC_Online key:@"WX"];
    NSString *padOnline = [self getUserSetting:UserSettingScope_PC_Online key:@"Pad"];
    
    NSMutableArray *output = [[NSMutableArray alloc] init];
    if (pcOnline.length) {
        [output addObject:[FootChatPCOnlineInfo infoFromStr:pcOnline withType:PC_Online]];
    }
    if (webOnline.length) {
        [output addObject:[FootChatPCOnlineInfo infoFromStr:webOnline withType:Web_Online]];
    }
    if (wxOnline.length) {
        [output addObject:[FootChatPCOnlineInfo infoFromStr:wxOnline withType:WX_Online]];
    }
    if (padOnline.length) {
        [output addObject:[FootChatPCOnlineInfo infoFromStr:padOnline withType:Pad_Online]];
    }
    return output;
}

- (void)kickoffPCClient:(NSString *)pcClientId
                success:(void(^)(void))successBlock
                  error:(void(^)(int error_code))errorBlock {
    if(!pcClientId) {
        if(errorBlock) {
            errorBlock(-1);
        }
        return;
    }
    if (successBlock) {
        successBlock();
    }
}

- (BOOL)isMuteNotificationWhenPcOnline {
    NSString *strValue = [[FootChatIMService sharedWFCIMService] getUserSetting:UserSettingScope_Mute_When_PC_Online key:@""];
    if ([strValue isEqualToString:@"1"]) {
        return !self.defaultSilentWhenPCOnline;
    }
    return self.defaultSilentWhenPCOnline;
}

- (void)setDefaultSilentWhenPcOnline:(BOOL)defaultSilent {
    self.defaultSilentWhenPCOnline = defaultSilent;
}

- (void)muteNotificationWhenPcOnline:(BOOL)isMute
                             success:(void(^)(void))successBlock
                               error:(void(^)(int error_code))errorBlock {
    if(!self.defaultSilentWhenPCOnline) {
        isMute = !isMute;
    }
    [[FootChatIMService sharedWFCIMService] setUserSetting:UserSettingScope_Mute_When_PC_Online key:@"" value:isMute? @"0" : @"1" success:successBlock error:errorBlock];
}

- (void)getConversationFiles:(FootChatConversation *)conversation
                    fromUser:(NSString *)userId
            beforeMessageUid:(long long)messageUid
                       order:(FootChatFileRecordOrder)order
                       count:(int)count
                     success:(void(^)(NSArray<FootChatFileRecord *> *files))successBlock
                       error:(void(^)(int error_code))errorBlock {
    if (successBlock) {
        successBlock(@[]);
    }
}

- (void)getMyFiles:(long long)beforeMessageUid
             order:(FootChatFileRecordOrder)order
             count:(int)count
           success:(void(^)(NSArray<FootChatFileRecord *> *files))successBlock
             error:(void(^)(int error_code))errorBlock {
    if (successBlock) {
        successBlock(@[]);
    }
}

- (void)searchMyFiles:(NSString *)keyword
     beforeMessageUid:(long long)beforeMessageUid
                order:(FootChatFileRecordOrder)order
                count:(int)count
              success:(void(^)(NSArray<FootChatFileRecord *> *files))successBlock
                error:(void(^)(int error_code))errorBlock {
    if (!keyword.length) {
        if(errorBlock) {
            errorBlock(-1);
        }
        return;
    }
    if (successBlock) {
        successBlock(@[]);
    }
}

- (void)deleteFileRecord:(long long)messageUid
                 success:(void(^)(void))successBlock
                   error:(void(^)(int error_code))errorBlock {
    if (successBlock) {
        successBlock();
    }
}
       
- (void)searchFiles:(NSString *)keyword
       conversation:(FootChatConversation *)conversation
           fromUser:(NSString *)userId
   beforeMessageUid:(long long)messageUid
              order:(FootChatFileRecordOrder)order
              count:(int)count
            success:(void(^)(NSArray<FootChatFileRecord *> *files))successBlock
              error:(void(^)(int error_code))errorBlock {
    if (!keyword.length) {
        if(errorBlock) {
            errorBlock(-1);
        }
        return;
    }
    if (successBlock) {
        successBlock(@[]);
    }
}

- (void)getAuthorizedMediaUrl:(long long)messageUid
                    mediaType:(FootChatMediaType)mediaType
                    mediaPath:(NSString *)mediaPath
                      success:(void(^)(NSString *authorizedUrl, NSString *backupAuthorizedUrl))successBlock
                        error:(void(^)(int error_code))errorBlock {
    if (successBlock) {
        successBlock(mediaPath, nil);
    }
}

- (void)getAuthCode:(NSString *)applicationId
               type:(int)type
               host:(NSString *)host
            success:(void(^)(NSString *authCode))successBlock
              error:(void(^)(int error_code))errorBlock {
    if (errorBlock) {
        errorBlock(-1);
    }
}

- (void)configApplication:(NSString *)applicationId
                     type:(int)type
                timestamp:(int64_t)timestamp
                    nonce:(NSString *)nonce
                signature:(NSString *)signature
            success:(void(^)(void))successBlock
                    error:(void(^)(int error_code))errorBlock {
    if (errorBlock) {
        errorBlock(-1);
    }
}

- (NSData *)getWavData:(NSString *)amrPath {
    if (![@"amr" isEqualToString:[amrPath pathExtension]]) {
        return [NSData dataWithContentsOfFile:amrPath];
    } else {
        NSMutableData *data = [[NSMutableData alloc] init];
        decode_amr([amrPath UTF8String], data);
        return data;
    }
}

- (NSString *)imageThumbPara {
    return nil;
}

- (long)insertMessage:(FootChatMessage *)message {
    return [[FootChatMessageStore sharedManager] insertMessage:message];
}

- (int)getMessageCount:(FootChatConversation *)conversation {
    return [[FootChatMessageStore sharedManager] getMessageCount:conversation];
}

- (BOOL)beginTransaction {
    __block BOOL success = NO;
    [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
        success = [db beginTransaction];
    }];
    return success;
}

- (BOOL)commitTransaction {
    __block BOOL success = NO;
    [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
        success = [db commit];
    }];
    return success;
}

- (BOOL)rollbackTransaction {
    __block BOOL success = NO;
     [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
         success = [db rollback];
     }];
     return success;
}

- (BOOL)isCommercialServer {
    return NO;
}

- (BOOL)isReceiptEnabled {
    return YES;
}

- (BOOL)isGlobalDisableSyncDraft {
    return NO;
}

- (FootChatUserOnlineState *)getUserOnlineState:(NSString *)userId {
    return self.useOnlineCacheMap[userId];
}

- (FootChatUserOnlineStateModel *)getUserOnlineState1:(NSString *)userId {
    return self.useOnlineCacheMap1[userId];
}

- (FootChatUserCustomState *)getMyCustomState {
    NSString *strValue = [[FootChatIMService sharedWFCIMService] getUserSetting:UserSettingScope_Custom_State key:@""];
    if(strValue.length) {
        NSRange range = [strValue rangeOfString:@"-"];
        if(range.location != NSNotFound) {
            FootChatUserCustomState *state = [[FootChatUserCustomState alloc] init];
            NSString *numStr = [strValue substringToIndex:range.length];
            NSString *text = [strValue substringFromIndex:range.length+1];
            state.state = [numStr intValue];
            state.text = text;
            return state;
        }
    }
    
    return nil;
}

- (void)setMyCustomState:(FootChatUserCustomState *)state
                 success:(void(^)(void))successBlock
                   error:(void(^)(int error_code))errorBlock {
    if (!state.text) {
        state.text = @"";
    }
    NSString *strValue = [NSString stringWithFormat:@"%d-%@", state.state, state.text];
    [self setUserSetting:UserSettingScope_Custom_State key:@"" value:strValue success:successBlock error:errorBlock];
}

- (BOOL)isEnableUserOnlineState {
    return YES;
}

- (BOOL)isEnableSecretChat {
    return NO;
}

- (BOOL)isUserEnableSecretChat {
    NSString *strValue = [[FootChatIMService sharedWFCIMService] getUserSetting:UserSettingScope_Disable_Secret_Chat key:@""];
    return ![strValue isEqualToString:@"1"];
}

- (void)setUserEnableSecretChat:(BOOL)enable
                    success:(void(^)(void))successBlock
                      error:(void(^)(int error_code))errorBlock {
    [[FootChatIMService sharedWFCIMService] setUserSetting:UserSettingScope_Disable_Secret_Chat key:@"" value:enable?@"0":@"1" success:successBlock error:errorBlock];
}

- (void)sendConferenceRequest:(long long)sessionId
                         room:(NSString *)roomId
                      request:(NSString *)request
                         data:(NSString *)data
                      success:(void(^)(NSString *authorizedUrl))successBlock
                        error:(void(^)(int error_code))errorBlock {
    [self sendConferenceRequest:sessionId room:roomId request:request data:data success:successBlock error:errorBlock];
}

- (void)sendConferenceRequest:(long long)sessionId
                         room:(NSString *)roomId
                      request:(NSString *)request
                     advanced:(BOOL)advanced
                         data:(NSString *)data
                      success:(void(^)(NSString *authorizedUrl))successBlock
                        error:(void(^)(int error_code))errorBlock {
    if (errorBlock) {
        errorBlock(-1);
    }
}

- (NSArray<NSString *> *)getFavUsers {
    NSDictionary *favUserDict = [[FootChatIMService sharedWFCIMService] getUserSettings:UserSettingScope_Favourite_User];
    NSMutableArray *ids = [[NSMutableArray alloc] init];
    [favUserDict enumerateKeysAndObjectsUsingBlock:^(id  _Nonnull key, id  _Nonnull obj, BOOL * _Nonnull stop) {
        if ([obj isEqualToString:@"1"]) {
            [ids addObject:key];
        }
    }];
    return ids;
}

- (BOOL)isFavUser:(NSString *)userId {
    NSString *strValue = [[FootChatIMService sharedWFCIMService] getUserSetting:UserSettingScope_Favourite_User key:userId];
    if ([strValue isEqualToString:@"1"]) {
        return YES;
    }
    return NO;
}

- (void)setFavUser:(NSString *)userId fav:(BOOL)fav success:(void(^)(void))successBlock error:(void(^)(int errorCode))errorBlock {
    [[FootChatIMService sharedWFCIMService] setUserSetting:UserSettingScope_Favourite_User key:userId value:fav? @"1" : @"0" success:successBlock error:errorBlock];
}

- (void)requireLock:(NSString *)lockId
           duration:(NSUInteger)duration
            success:(void(^)(void))successBlock
              error:(void(^)(int error_code))errorBlock {
    if (successBlock) {
        successBlock();
    }
}

- (void)releaseLock:(NSString *)lockId
            success:(void(^)(void))successBlock
              error:(void(^)(int error_code))errorBlock {
    if (successBlock) {
        successBlock();
    }
}

// 2026-12-08 WS type=3：服务端聚合后的用户整体在线状态，不带设备和离线时间。
// 只更新缓存里已有的用户：群成员页只查群主/管理员/好友，推送范围更大（含共同群普通成员），
// 不能因为推送把普通非好友成员的在线状态写进缓存显示出来。
- (BOOL)applyPresenceEventForUser:(NSString *)userId online:(BOOL)online changedAt:(long long)changedAt version:(unsigned long long)version {
    if (userId.length == 0) return NO;
    // 2026-12-10 HTTP 查询已带回更新的 version 时，旧事件不再覆盖。
    if (version > 0 && version <= [self.presenceAppliedVersions[userId] unsignedLongLongValue]) return NO;
    FootChatUserOnlineStateModel *old = self.useOnlineCacheMap1[userId];
    if (!old) return NO;
    FootChatUserOnlineStateModel *merged = [[FootChatUserOnlineStateModel alloc] init];
    merged.uid = userId;
    merged.deviceId = old.deviceId;
    merged.deviceToken = old.deviceToken;
    merged.topic = old.topic;
    merged.updateTime = old.updateTime;
    // 事件不带设备：沿用缓存里的设备，之后的 HTTP 查询会校准。离线只显示一台设备。
    NSString *platform = [old.platform description];
    if (!online && [platform containsString:@","]) {
        platform = [platform componentsSeparatedByString:@","].firstObject;
    }
    merged.platform = platform;
    merged.online = online ? @"1" : @"0";
    // changedAt 是服务端生成事件的时间，离线时用作「时间 离线」，不是设备真实下线时刻。
    merged.updateTimeStamp = changedAt > 0 ? [NSString stringWithFormat:@"%lld", changedAt] : old.updateTimeStamp;
    [self.useOnlineCacheMap1 setObject:merged forKey:userId];

    if (!self.presenceEventRevisions) self.presenceEventRevisions = [NSMutableDictionary dictionary];
    self.presenceRevision += 1;
    self.presenceEventRevisions[userId] = @(self.presenceRevision);
    if (version > 0) {
        if (!self.presenceAppliedVersions) self.presenceAppliedVersions = [NSMutableDictionary dictionary];
        self.presenceAppliedVersions[userId] = @(version);
    }
    return YES;
}

- (unsigned long long)currentPresenceRevision {
    return self.presenceRevision;
}

- (NSArray *)filterOnlineStates:(NSArray *)states queriedAtRevision:(unsigned long long)revision {
    // 2026-12-10 先按 version 判断新旧：同一用户取本次返回里最大的 version，
    // 比已应用的小 → 丢弃该用户全部记录；不小 → 保留并记下。没有 version 的记录按原来的修订号规则。
    NSMutableDictionary<NSString *, NSNumber *> *maxVersion = [NSMutableDictionary dictionary];
    for (FootChatUserOnlineStateModel *obj in states) {
        if (![obj isKindOfClass:FootChatUserOnlineStateModel.class]) continue;
        NSString *uid = [obj.uid description];
        NSString *vs = [obj.version description];
        if (uid.length == 0 || vs.length == 0) continue;
        unsigned long long v = 0;
        NSScanner *scanner = [NSScanner scannerWithString:vs];
        if (![scanner scanUnsignedLongLong:&v] || !scanner.isAtEnd || v == 0) continue;
        if (v > [maxVersion[uid] unsignedLongLongValue]) maxVersion[uid] = @(v);
    }
    if (!self.presenceAppliedVersions) self.presenceAppliedVersions = [NSMutableDictionary dictionary];
    NSMutableSet<NSString *> *staleUsers = [NSMutableSet set];
    [maxVersion enumerateKeysAndObjectsUsingBlock:^(NSString *uid, NSNumber *v, BOOL *stop) {
        if (v.unsignedLongLongValue < [self.presenceAppliedVersions[uid] unsignedLongLongValue]) {
            [staleUsers addObject:uid];
        } else {
            self.presenceAppliedVersions[uid] = v;
        }
    }];
    if (self.presenceEventRevisions.count == 0 && staleUsers.count == 0) return states;
    NSMutableArray *kept = [NSMutableArray arrayWithCapacity:states.count];
    for (FootChatUserOnlineStateModel *obj in states) {
        NSString *uid = [obj isKindOfClass:FootChatUserOnlineStateModel.class] ? [obj.uid description] : nil;
        if (uid.length && [staleUsers containsObject:uid]) continue;
        if (uid.length && maxVersion[uid]) {
            // 有 version 且不旧：以 version 为准，不再按修订号丢弃。
            [kept addObject:obj];
            continue;
        }
        if (uid.length && [self.presenceEventRevisions[uid] unsignedLongLongValue] > revision) {
            // 请求发出后收到过该用户的 WS 事件，保留事件结果。
            continue;
        }
        [kept addObject:obj];
    }
    return kept;
}

- (void)putUseOnlineStates:(NSArray<FootChatUserOnlineState *> *)states {
    [states enumerateObjectsUsingBlock:^(FootChatUserOnlineState * _Nonnull obj, NSUInteger idx, BOOL * _Nonnull stop) {
        [self.useOnlineCacheMap setObject:obj forKey:obj.userId];
    }];
}

// /queryOtherDevices 每台设备返回一条记录，同一个用户可能有多条（如 Mac 在线、PC 在线、安卓离线）。
// 原来按 uid 逐条覆盖，最后一条胜出：只要最后一条是离线设备，整个人就显示"不在线"。
// 现在按用户合并：任一设备在线 → 在线，platform 为所有在线设备（逗号分隔）；
// 全部离线 → 取最近活跃的那台设备（updateTimeStamp 最大）用于"x 分钟前在线"。
- (void)putUseOnlineStates1:(NSArray *)states {
    NSMutableDictionary<NSString *, NSMutableArray<FootChatUserOnlineStateModel *> *> *byUser = [NSMutableDictionary dictionary];
    for (FootChatUserOnlineStateModel *obj in states) {
        if (![obj isKindOfClass:FootChatUserOnlineStateModel.class]) continue;
        NSString *uid = [obj.uid description];
        if (uid.length == 0) continue;
        if (!byUser[uid]) byUser[uid] = [NSMutableArray array];
        [byUser[uid] addObject:obj];
    }
#if DEBUG
    // 2026-12-08 只在查少量用户（聊天页、资料页）时逐个打印，批量查询（会话列表、通讯录）不逐条打，避免日志拖慢主线程。
    BOOL verboseLog = byUser.count <= 3;
#endif
    [byUser enumerateKeysAndObjectsUsingBlock:^(NSString *uid, NSMutableArray<FootChatUserOnlineStateModel *> *devices, BOOL *stop) {
#if DEBUG
        // 排查 Windows 在线只显示"在线"：打印每台设备原始 platform / online 值（不含任何聊天内容）
        if (verboseLog) {
            for (FootChatUserOnlineStateModel *d in devices) {
                NSLog(@"[OnlineState] merge uid=%@ platform=%@ online=%@", uid, d.platform, d.online);
            }
        }
#endif
        NSMutableArray<FootChatUserOnlineStateModel *> *online = [NSMutableArray array];
        FootChatUserOnlineStateModel *latest = nil;
        for (FootChatUserOnlineStateModel *d in devices) {
            // 后端可能返回字符串、数字或布尔值，不能只比较 @"1"。
            id onlineValue = d.online;
            BOOL isOnline = [onlineValue isKindOfClass:NSNumber.class]
                ? [onlineValue boolValue]
                : ([[onlineValue description].lowercaseString isEqualToString:@"1"] ||
                   [[onlineValue description].lowercaseString isEqualToString:@"true"] ||
                   [[onlineValue description].lowercaseString isEqualToString:@"online"]);
            if (isOnline) [online addObject:d];
            if (!latest || [[d.updateTimeStamp description] longLongValue] > [[latest.updateTimeStamp description] longLongValue]) latest = d;
        }
        FootChatUserOnlineStateModel *old = self.useOnlineCacheMap1[uid];
        long long incomingTimestamp = [[latest.updateTimeStamp description] longLongValue];
        long long oldTimestamp = [[old.updateTimeStamp description] longLongValue];
        BOOL oldIsOnline = [[old.online description].lowercaseString isEqualToString:@"1"] ||
                           [[old.online description].lowercaseString isEqualToString:@"true"] ||
                           [[old.online description].lowercaseString isEqualToString:@"online"];
        // 不让较旧的“全离线”响应覆盖缓存里较新的在线状态。
        // 这样 PC 刚上线/发消息后，晚到的安卓旧离线记录不会把显示回滚。
        if (online.count == 0 && old && oldIsOnline && oldTimestamp > incomingTimestamp) {
            return;
        }
        FootChatUserOnlineStateModel *merged = [[FootChatUserOnlineStateModel alloc] init];
        // 多端同时在线时使用时间最新的在线设备作为基础记录，平台列表仍保留全部在线设备。
        FootChatUserOnlineStateModel *latestOnline = nil;
        for (FootChatUserOnlineStateModel *d in online) {
            if (!latestOnline || [[d.updateTimeStamp description] longLongValue] > [[latestOnline.updateTimeStamp description] longLongValue]) {
                latestOnline = d;
            }
        }
        FootChatUserOnlineStateModel *base = latestOnline ?: latest;
        if (!base) return;
        merged.uid = uid;
        merged.deviceId = base.deviceId;
        merged.deviceToken = base.deviceToken;
        merged.topic = base.topic;
        merged.updateTime = latest.updateTime;
        merged.updateTimeStamp = latest.updateTimeStamp;
        if (online.count) {
            merged.online = @"1";
            NSMutableOrderedSet<NSString *> *platforms = [NSMutableOrderedSet orderedSet];
            for (FootChatUserOnlineStateModel *d in online) {
                NSString *p = [d.platform description];
                if (p.length) [platforms addObject:p];
            }
            // 多端在线优先级：iOS > Android > Mac > Windows。
            // 服务端平台号（2026-10-31 后端确认）：iOS 2、Android 1、Mac 3、Windows 0。
            // 显示时按此顺序列出全部在线设备（CommonHelper onlineTextWithPlatform:）。
            NSArray<NSString *> *order = @[@"2", @"1", @"3", @"0"];
            // 兼容字符串平台名（如 "windows"、"pc"），换算成平台号参与排序
            NSString *(^rankKey)(NSString *) = ^NSString *(NSString *p) {
                NSString *l = [p stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].lowercaseString;
                if ([l containsString:@"iphone"] || [l containsString:@"ipad"] || [l isEqualToString:@"ios"]) return @"2";
                if ([l containsString:@"android"]) return @"1";
                if ([l containsString:@"mac"] || [l containsString:@"osx"]) return @"3";
                if ([l containsString:@"win"] || [l isEqualToString:@"pc"]) return @"0";
                return l;
            };
            NSArray<NSString *> *sorted = [platforms.array sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
                NSUInteger ia = [order indexOfObject:rankKey(a)], ib = [order indexOfObject:rankKey(b)];
                return ia == ib ? NSOrderedSame : (ia < ib ? NSOrderedAscending : NSOrderedDescending);
            }];
            merged.platform = [sorted componentsJoinedByString:@","];
        } else {
            merged.online = [base.online description] ?: @"0";
            merged.platform = [base.platform description];
        }
        [self.useOnlineCacheMap1 setObject:merged forKey:uid];
#if DEBUG
        if (verboseLog) {
            NSLog(@"[OnlineState][Merged] uid=%@ online=%@ platform=%@ updateTimeStamp=%@ sourceCount=%lu",
                  uid, merged.online, merged.platform, merged.updateTimeStamp, (unsigned long)devices.count);
        }
#endif
    }];
}
@end
