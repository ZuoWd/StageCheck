//
//  FootChatImageMessageContent.m
//  WFChatClient
//
//  Created by heavyrain on 2017/9/2.
//  Copyright © 2024 wildfire chat. All rights reserved.
//

#import "FootChatImageMessageContent.h"
#import "FootChatNetworkService.h"
#import "FootChatIMService.h"
#import "FootChatUtilities.h"
#import "FootChatJSONHelper.h"
#import "Common.h"


@implementation FootChatImageMessageContent

static const CGFloat FootChatImageMaximumPixelSize = 2048.0;
static const CGFloat FootChatImageInitialJPEGQuality = 0.85;
static const CGFloat FootChatImageMinimumJPEGQuality = 0.70;
static const NSUInteger FootChatImageMaximumFileSize = 3 * 1024 * 1024;

// 图片消息统一生成一份适合网络传输的高清图。这里明确使用 scale=1，避免在
// Retina 设备上把 2048 point 的绘图上下文再次放大为 2/3 倍像素。
static UIImage *FootChatResizeImageToMaximumPixelSize(UIImage *image, CGFloat maximumPixelSize) {
    if (!image || image.size.width <= 0 || image.size.height <= 0) {
        return image;
    }
    CGFloat longestSide = MAX(image.size.width, image.size.height);
    if (longestSide <= maximumPixelSize) {
        return image;
    }
    CGFloat ratio = maximumPixelSize / longestSide;
    CGSize targetSize = CGSizeMake(MAX(1, floor(image.size.width * ratio)),
                                   MAX(1, floor(image.size.height * ratio)));
    // 2026-12-03 Rustrak QXQ-IOS-1-23：内存紧张时 UIGraphicsBeginImageContext 申请位图失败会直接断言闪退
    // （"failed to allocate CGBitampContext"，系统提示改用 UIGraphicsImageRenderer）。renderer 失败时不会断言。
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = 1.0;
    format.opaque = YES;
    format.preferredRange = UIGraphicsImageRendererFormatRangeStandard; // 与原来一样 8 位色，不用宽色域多占内存
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:targetSize format:format];
    UIImage *resizedImage = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [image drawInRect:(CGRect){CGPointZero, targetSize}];
    }];
    return resizedImage ?: image;
}

static NSData *FootChatEncodeImageForSending(UIImage *sourceImage, UIImage **encodedImage) {
    UIImage *workingImage = FootChatResizeImageToMaximumPixelSize(sourceImage, FootChatImageMaximumPixelSize);
    NSData *data = UIImageJPEGRepresentation(workingImage, FootChatImageInitialJPEGQuality);

    // 优先只降低编码质量，避免不必要地损失分辨率。
    if (data.length > FootChatImageMaximumFileSize) {
        CGFloat low = FootChatImageMinimumJPEGQuality;
        CGFloat high = FootChatImageInitialJPEGQuality;
        NSData *bestData = nil;
        for (NSUInteger i = 0; i < 7; i++) {
            CGFloat quality = (low + high) / 2.0;
            NSData *candidate = UIImageJPEGRepresentation(workingImage, quality);
            if (candidate.length <= FootChatImageMaximumFileSize) {
                bestData = candidate;
                low = quality;
            } else {
                high = quality;
            }
        }
        data = bestData ?: UIImageJPEGRepresentation(workingImage, FootChatImageMinimumJPEGQuality);
    }

    // 极端复杂图片在最低质量下仍超限时，再逐级缩小尺寸。
    while (data.length > FootChatImageMaximumFileSize &&
           MAX(workingImage.size.width, workingImage.size.height) > 1024.0) {
        CGFloat nextMaximum = MAX(1024.0, floor(MAX(workingImage.size.width, workingImage.size.height) * 0.85));
        workingImage = FootChatResizeImageToMaximumPixelSize(workingImage, nextMaximum);
        data = UIImageJPEGRepresentation(workingImage, FootChatImageMinimumJPEGQuality);
    }

    if (encodedImage) {
        *encodedImage = workingImage;
    }
    return data;
}

+ (instancetype)contentFrom:(UIImage *)image cachePath:(NSString *)path {
    return [FootChatImageMessageContent contentFrom:image cachePath:path fullImage:NO];
}

+ (instancetype)contentFrom:(UIImage *)image cachePath:(NSString *)path fullImage:(BOOL)fullImage {
    FootChatImageMessageContent *content = [[FootChatImageMessageContent alloc] init];
    UIImage *encodedImage = nil;
    NSData *imgData = nil;
    if (fullImage) {
        // 非相册入口无法取到原始文件字节时，仍保留完整像素尺寸。
        // 相册的“原图”会走 contentFromOriginalData: 直接保存原始文件。
        encodedImage = image;
        imgData = UIImageJPEGRepresentation(image, 1.0);
    } else {
        imgData = FootChatEncodeImageForSending(image, &encodedImage);
    }
    image = encodedImage ?: image;
    [imgData writeToFile:path atomically:YES];
    
    content.localPath = path;
    content.size = image.size;
//    content.thumbnail = image;
    content.thumbnail = [FootChatUtilities generateThumbnail:image withWidth:301 withHeight:301];
    return content;
}

+ (instancetype)contentFromOriginalData:(NSData *)imageData
                                  image:(UIImage *)image
                          fileExtension:(NSString *)fileExtension
                         cacheDirectory:(NSString *)cacheDirectory {
    if (imageData.length == 0 || !image || cacheDirectory.length == 0) {
        return nil;
    }

    NSString *extension = fileExtension.lowercaseString;
    NSCharacterSet *invalidCharacters = [[NSCharacterSet alphanumericCharacterSet] invertedSet];
    if (extension.length == 0 || [extension rangeOfCharacterFromSet:invalidCharacters].location != NSNotFound) {
        extension = @"jpg";
    }
    [[NSFileManager defaultManager] createDirectoryAtPath:cacheDirectory
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:nil];
    NSString *fileName = [NSString stringWithFormat:@"img_%@.%@", NSUUID.UUID.UUIDString, extension];
    NSString *path = [cacheDirectory stringByAppendingPathComponent:fileName];
    if (![imageData writeToFile:path atomically:YES]) {
        return nil;
    }

    FootChatImageMessageContent *content = [[FootChatImageMessageContent alloc] init];
    content.localPath = path;
    content.size = image.size;
    content.thumbnail = [FootChatUtilities generateThumbnail:image withWidth:301 withHeight:301];
    return content;
}

- (FootChatMessagePayload *)encode {
    FootChatMediaMessagePayload *payload = (FootChatMediaMessagePayload *)[super encode];
    payload.searchableContent = [self digest:nil];
    
    NSMutableDictionary *dataDict = nil;
    if (self.size.width > 0 && self.size.height > 0) {
        dataDict = [NSMutableDictionary dictionary];
        [dataDict setValue:@(self.size.width) forKey:@"w"];
        [dataDict setValue:@(self.size.height) forKey:@"h"];
        if (self.thumbParameter.length) {
            [dataDict setValue:self.thumbParameter forKey:@"tp"];
        }
    } else if (![[FootChatIMService sharedWFCIMService] imageThumbPara]) {
        dataDict = nil;
        if(!self.thumbnail && self.localPath.length) {
            UIImage *image = [UIImage imageWithContentsOfFile:self.localPath];
            if(image) {
                self.thumbnail = [FootChatUtilities generateThumbnail:image withWidth:120 withHeight:120];
            }
        }
        payload.binaryContent = UIImageJPEGRepresentation(self.thumbnail, 0.45);
    } else {
        dataDict = [NSMutableDictionary dictionary];
        UIImage *image = [UIImage imageWithContentsOfFile:self.localPath];
        if (image) {
            [dataDict setValue:[[FootChatIMService sharedWFCIMService] imageThumbPara] forKey:@"tp"];
            [dataDict setValue:@(image.size.width) forKey:@"w"];
            [dataDict setValue:@(image.size.height) forKey:@"h"];
        } else {
            payload.binaryContent = UIImageJPEGRepresentation(self.thumbnail, 0.45);
            dataDict = nil;
        }
    }
    
    if (dataDict) {
        NSData *data = [NSJSONSerialization dataWithJSONObject:dataDict
                                                       options:kNilOptions
                                                         error:nil];
        payload.content = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    }
    
    payload.mediaType = Media_Type_IMAGE;
    payload.remoteMediaUrl = self.remoteUrl;
    payload.localMediaPath = self.localPath;
    return payload;
}

- (void)decode:(FootChatMessagePayload *)payload {
    [super decode:payload];
    if ([payload isKindOfClass:[FootChatMediaMessagePayload class]]) {
        FootChatMediaMessagePayload *mediaPayload = (FootChatMediaMessagePayload *)payload;
        if ([payload.binaryContent length]) {
            self.thumbnail = [UIImage imageWithData:payload.binaryContent];
        }
        self.remoteUrl = mediaPayload.remoteMediaUrl;
        self.localPath = mediaPayload.localMediaPath;
        self.name = mediaPayload.searchableContent;
        if([self.name rangeOfString:([FootChatIMService.main isChinese]?@"[图片]":@"[Picture]")].location == 0) {
            self.name = [self.name substringFromIndex:([FootChatIMService.main isChinese]?@"[图片]":@"[Picture]").length];
        }
        if (mediaPayload.content.length) {
            NSError *__error = nil;
            NSDictionary *dictionary = [NSJSONSerialization JSONObjectWithData:[payload.content dataUsingEncoding:NSUTF8StringEncoding]
                                                                       options:kNilOptions
                                                                         error:&__error];
            if (!__error && [dictionary isKindOfClass:[NSDictionary class]]) {
                NSString *str1 = dictionary[@"w"];
                NSString *str2 = dictionary[@"h"];
                self.thumbParameter = dictionary[@"tp"];
                self.size = CGSizeMake([str1 intValue], [str2 intValue]);
            }
        }
        if (CGSizeEqualToSize(self.size, CGSizeZero) && self.extra.length) {
            NSDictionary *extraDic = [FootChatJSONHelper jsonObjectFromString:self.extra];
            if ([extraDic isKindOfClass:[NSDictionary class]] && extraDic[@"width"] && extraDic[@"height"]) {
                self.size = CGSizeMake([extraDic[@"width"] floatValue], [extraDic[@"height"] floatValue]);
            }
        }
    }
}

- (UIImage *)thumbnail {
    if(_thumbnail == [FootChatIMService sharedWFCIMService].defaultThumbnailImage) {
        _thumbnail = nil;
    }
    
    if (!_thumbnail && self.localPath.length && [[NSFileManager defaultManager] isReadableFileAtPath:self.localPath]) {
        UIImage *image = [UIImage imageWithContentsOfFile:self.localPath];
        _thumbnail = [FootChatUtilities generateThumbnail:image withWidth:120 withHeight:120];
    }
    if (!_thumbnail) {
        _thumbnail = [FootChatIMService sharedWFCIMService].defaultThumbnailImage;
    }
    
    return _thumbnail;
}

+ (int)getContentType {
    return MESSAGE_CONTENT_TYPE_IMAGE;
}

+ (int)getContentFlags {
    return FootChatPersistFlag_PERSIST_AND_COUNT;
}

+ (void)load {
    [[FootChatIMService sharedWFCIMService] registerMessageContent:self];
}

- (NSString *)digest:(FootChatMessage *)message {
    NSString *prefix = [FootChatIMService.main isChinese] ? @"[图片]" : @"[Picture]";
    NSString *caption = [self mediaCaptionText];
    if (caption.length > 0) {
        return [prefix stringByAppendingString:caption];
    }
    return [prefix stringByAppendingString:(self.name.length > 0 ? self.name : @"")];
}
@end
