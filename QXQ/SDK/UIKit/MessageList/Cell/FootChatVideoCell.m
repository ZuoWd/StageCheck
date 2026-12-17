//
//  VideoCell.m
//  WFChat UIKit
//
//  Created by WF Chat on 2017/9/2.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatVideoCell.h"
#import <WFChatClient/WFCChatClient.h>
#import "FootChatImage.h"
#import <SDWebImage/SDWebImage.h>
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>

@interface FootChatVideoCell ()
@property(nonatomic, strong) UIImageView *shadowMaskView;
@property(nonatomic, strong) UILabel *captionLabel;
@end

// 视频封面专用内存缓存：只存缩小到 720px 以内的封面，上限 30MB / 60 张，超出自动淘汰。
// 不放进 SDImageCache sharedImageCache 的内存（那里没有上限，1080p 封面一张约 8MB）。磁盘缓存仍用 shared。
static NSCache<NSString *, UIImage *> *QXQVideoCoverMemoryCache(void) {
    static NSCache *cache;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        cache = [[NSCache alloc] init];
        cache.totalCostLimit = 30 * 1024 * 1024;
        cache.countLimit = 60;
    });
    return cache;
}

// 按最长边 720px 缩小（与图片消息缩略图一致），返回图片和解码后约占的字节数。
static UIImage *QXQDownscaledVideoCover(UIImage *image, NSUInteger *cost) {
    CGFloat maxPixel = 720.0;
    CGSize pixelSize = CGSizeMake(image.size.width * image.scale, image.size.height * image.scale);
    CGFloat longest = MAX(pixelSize.width, pixelSize.height);
    UIImage *result = image;
    if (longest > maxPixel) {
        CGFloat ratio = maxPixel / longest;
        CGSize target = CGSizeMake(floor(pixelSize.width * ratio), floor(pixelSize.height * ratio));
        UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
        format.scale = 1;
        format.opaque = YES;
        result = [[[UIGraphicsImageRenderer alloc] initWithSize:target format:format] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
            [image drawInRect:CGRectMake(0, 0, target.width, target.height)];
        }];
        pixelSize = target;
    }
    if (cost) *cost = (NSUInteger)(pixelSize.width * pixelSize.height * 4);
    return result;
}

@implementation FootChatVideoCell

#pragma mark - 封面共享给大图/视频浏览器（2026-11-22）

+ (NSString *)qxq_localCoverKeyForContent:(FootChatVideoMessageContent *)content {
    NSString *path = content.localPath;
    if (path.length == 0) return nil;
    NSURL *url = [path hasPrefix:@"file://"] ? [NSURL URLWithString:path] : [NSURL fileURLWithPath:path];
    return url.path.length ? [@"local:" stringByAppendingString:url.path] : nil;
}

+ (UIImage *)qxq_cachedCoverForContent:(FootChatVideoMessageContent *)content {
    if (![content isKindOfClass:FootChatVideoMessageContent.class]) return nil;
    NSString *localKey = [self qxq_localCoverKeyForContent:content];
    UIImage *image = localKey ? [QXQVideoCoverMemoryCache() objectForKey:localKey] : nil;
    if (image) return image;
    NSString *urlKey = content.thumbnailUrl.length ? [NSURL URLWithString:content.thumbnailUrl].absoluteString : nil;
    return urlKey.length ? [QXQVideoCoverMemoryCache() objectForKey:urlKey] : nil;
}

+ (NSURL *)qxq_localVideoFileURLForContent:(FootChatVideoMessageContent *)content {
    NSString *path = content.localPath;
    if (path.length == 0) return nil;
    NSURL *url = [path hasPrefix:@"file://"] ? [NSURL URLWithString:path] : [NSURL fileURLWithPath:path];
    return [[NSFileManager defaultManager] fileExistsAtPath:url.path] ? url : nil;
}

+ (BOOL)qxq_needsLocalCoverForContent:(FootChatVideoMessageContent *)content {
    NSURL *url = [self qxq_localVideoFileURLForContent:content];
    return url && ![QXQVideoCoverMemoryCache() objectForKey:[@"local:" stringByAppendingString:url.path]];
}

+ (UIImage *)qxq_generateLocalCoverForContent:(FootChatVideoMessageContent *)content {
    NSURL *url = [self qxq_localVideoFileURLForContent:content];
    if (!url) return nil;
    NSString *key = [@"local:" stringByAppendingString:url.path];
    UIImage *cached = [QXQVideoCoverMemoryCache() objectForKey:key];
    if (cached) return cached;
    AVAssetImageGenerator *gen = [AVAssetImageGenerator assetImageGeneratorWithAsset:[AVURLAsset assetWithURL:url]];
    gen.appliesPreferredTrackTransform = YES;
    gen.maximumSize = CGSizeMake(720, 720);
    CGImageRef cg = [gen copyCGImageAtTime:CMTimeMakeWithSeconds(0.5, 600) actualTime:NULL error:NULL];
    if (!cg) return nil;
    UIImage *image = [UIImage imageWithCGImage:cg];
    CGImageRelease(cg);
    NSUInteger cost = (NSUInteger)(image.size.width * image.size.height * 4);
    [QXQVideoCoverMemoryCache() setObject:image forKey:key cost:cost];
    return image;
}

+ (void)qxq_loadCoverForContent:(FootChatVideoMessageContent *)content completion:(void (^)(UIImage *image))completion {
    NSURL *url = content.thumbnailUrl.length ? [NSURL URLWithString:content.thumbnailUrl] : nil;
    if (!url) {
        if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(nil); });
        return;
    }
    NSString *cacheKey = url.absoluteString;
    // 与聊天列表 cell 加载封面的参数一致，命中同一份磁盘缓存
    [[SDWebImageManager sharedManager] loadImageWithURL:url
                                                options:SDWebImageScaleDownLargeImages
                                                context:@{ SDWebImageContextStoreCacheType : @(SDImageCacheTypeDisk) }
                                               progress:nil
                                              completed:^(UIImage * _Nullable image, NSData * _Nullable data, NSError * _Nullable error, SDImageCacheType cacheType, BOOL finished, NSURL * _Nullable imageURL) {
        UIImage *result = nil;
        if (image) {
            NSUInteger cost = 0;
            result = QXQDownscaledVideoCover(image, &cost);
            if (cacheKey.length) [QXQVideoCoverMemoryCache() setObject:result forKey:cacheKey cost:cost];
        }
        if (!completion) return;
        if (NSThread.isMainThread) completion(result);
        else dispatch_async(dispatch_get_main_queue(), ^{ completion(result); });
    }];
}

// 本地有视频文件（自己发的、或已下载过）时，从视频截一帧（最长边 720 像素）替换模糊的封面。
// 远程封面和消息里内嵌的缩略图都很小（旧版本发的约 300 像素），放大到气泡里很糊。
// 结果按本地路径缓存在 QXQVideoCoverMemoryCache，截帧在后台线程；复用 cell 时按消息 ID 校验，避免贴错。
- (void)upgradeCoverFromLocalVideo:(FootChatVideoMessageContent *)content {
    NSString *path = content.localPath;
    if (path.length == 0) return;
    NSURL *url = [path hasPrefix:@"file://"] ? [NSURL URLWithString:path] : [NSURL fileURLWithPath:path];
    if (![[NSFileManager defaultManager] fileExistsAtPath:url.path]) return;
    NSString *key = [@"local:" stringByAppendingString:url.path];
    UIImage *cached = [QXQVideoCoverMemoryCache() objectForKey:key];
    if (cached) {
        [self.tzboeuThumbnailView sd_cancelCurrentImageLoad];
        self.tzboeuThumbnailView.alpha = 1.0;
        self.tzboeuThumbnailView.image = cached;
        return;
    }
    long messageId = self.model.message.messageId;
    __weak typeof(self) ws = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        // 与浏览器共用同一个生成方法（2026-11-22），两边的封面是同一张图
        UIImage *image = [FootChatVideoCell qxq_generateLocalCoverForContent:content];
        if (!image) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!ws || ws.model.message.messageId != messageId) return;
            [ws.tzboeuThumbnailView sd_cancelCurrentImageLoad];
            ws.tzboeuThumbnailView.alpha = 1.0;
            ws.tzboeuThumbnailView.image = image;
        });
    });
}

- (void)refreshLayoutForLoadedThumbnail:(UIImage *)image {
    if (!image) {
        return;
    }

    FootChatVideoMessageContent *videoContent = (FootChatVideoMessageContent *)self.model.message.content;
    if (!CGSizeEqualToSize(videoContent.size, CGSizeZero)) {
        return;
    }
    videoContent.size = image.size;

    UICollectionView *collectionView = nil;
    UIView *view = self;
    while (view) {
        if ([view isKindOfClass:UICollectionView.class]) {
            collectionView = (UICollectionView *)view;
            break;
        }
        view = view.superview;
    }
    if (!collectionView) {
        return;
    }

    dispatch_async(dispatch_get_main_queue(), ^{
        [UIView performWithoutAnimation:^{
            [collectionView.collectionViewLayout invalidateLayout];
            [collectionView performBatchUpdates:nil completion:nil];
            [collectionView layoutIfNeeded];
        }];
    });
}

+ (CGSize)baseVideoSizeForModel:(FootChatMessageModel *)msgModel withViewWidth:(CGFloat)width {
    FootChatVideoMessageContent *imgContent = (FootChatVideoMessageContent *)msgModel.message.content;
    
    CGSize size = imgContent.size;
    
//    if (size.height > width || size.width > width) {
//        float scale = MIN(width/size.height, width/size.width);
//        size = CGSizeMake(size.width * scale, size.height * scale);
//        isCustom = NO;
//    }

    // 该逻辑0126新增 主要是为视频缩略图压缩成120规格所定义
    if (size.height == 750 || size.width == 750) {
        if (size.height == 750) {
            size = CGSizeMake(size.width/750.0*120.0, 120.0);
        }else {
            size = CGSizeMake(120.0, size.height/750.0*120.0);
        }
    }else {
        if (size.height > width || size.width > width) {
            float scale = MIN(width/size.height, width/size.width);
            size = CGSizeMake(size.width * scale, size.height * scale);
        }
    }
    
    return size;
}

+ (CGSize)sizeForClientArea:(FootChatMessageModel *)msgModel withViewWidth:(CGFloat)width {
    // 与图片消息（FootChatImageCell）用同一套尺寸规则：最大 220×240 按比例缩放。
    // 原来无文字说明时用 baseVideoSizeForModel，边长为 750 的封面会被缩到 120，比图片小一圈。
    FootChatVideoMessageContent *videoContent = (FootChatVideoMessageContent *)msgModel.message.content;
    CGSize sourceSize = videoContent.size;
    if (CGSizeEqualToSize(sourceSize, CGSizeZero) && videoContent.thumbnail) {
        sourceSize = videoContent.thumbnail.size;
    }
    CGSize displaySize = [FootChatMediaMessageCell mediaDisplaySizeForSourceSize:sourceSize
                                                               constrainedWidth:width];
    NSString *caption = [FootChatMediaMessageCell mediaCaptionForModel:msgModel];
    if (!caption.length) {
        return displaySize;
    }

    CGFloat displayWidth = MIN(width, MAX(180.0, displaySize.width));
    CGSize captionSize = [FootChatMediaMessageCell mediaCaptionSizeForModel:msgModel
                                                          constrainedWidth:displayWidth - 24.0];
    return CGSizeMake(displayWidth, displaySize.height + 8.0 + captionSize.height + 8.0);
}

- (void)setModel:(FootChatMessageModel *)model {
    [super setModel:model];

    FootChatVideoMessageContent *imgContent = (FootChatVideoMessageContent *)model.message.content;
    NSString *caption = [FootChatMediaMessageCell mediaCaptionForModel:model];
    if (caption.length) {
        CGSize clientSize = self.tzboeuContentArea.bounds.size;
        CGSize captionSize = [FootChatMediaMessageCell mediaCaptionSizeForModel:model
                                                              constrainedWidth:clientSize.width - 24.0];
        CGSize sourceSize = CGSizeEqualToSize(imgContent.size, CGSizeZero) ? imgContent.thumbnail.size : imgContent.size;
        CGSize displaySize = [FootChatMediaMessageCell mediaDisplaySizeForSourceSize:sourceSize
                                                                   constrainedWidth:clientSize.width];
        CGFloat horizontalInset = model.message.direction == MessageDirection_Send ? 8.0 : 16.0;
        CGFloat mediaX = horizontalInset + MAX(0, (clientSize.width - displaySize.width) / 2.0);
        self.tzboeuThumbnailView.frame = CGRectMake(mediaX, 6.0, displaySize.width, displaySize.height);
        self.captionLabel.hidden = NO;
        self.captionLabel.text = caption;
        UIColor *captionColor = [UIColor colorWithWhite:0.12 alpha:1.0];
        if (model.message.direction == MessageDirection_Receive) {
            if (@available(iOS 13.0, *)) {
                captionColor = UIColor.labelColor;
            }
        }
        self.captionLabel.textColor = captionColor;
        self.captionLabel.frame = CGRectMake(horizontalInset + 12.0,
                                             CGRectGetMaxY(self.tzboeuThumbnailView.frame) + 6.0,
                                             clientSize.width - 24.0,
                                             captionSize.height);
    } else {
        self.tzboeuThumbnailView.frame = self.tzboeuBubbleView.bounds;
        self.captionLabel.hidden = YES;
        self.captionLabel.text = nil;
    }
    
    self.tzboeuThumbnailView.contentMode = caption.length ? UIViewContentModeScaleAspectFit : UIViewContentModeScaleAspectFill;
    self.tzboeuThumbnailView.clipsToBounds = YES;
    
    if (imgContent.thumbnailUrl && imgContent.thumbnailUrl.length > 0) {
        // 构造 URL（注意要对 URL 编码）
        NSURL *url = [NSURL URLWithString:imgContent.thumbnailUrl];

        if (!url) {
            self.tzboeuThumbnailView.image = imgContent.thumbnail;
        } else {
            // 列表每次重建（进群时会有好几次）都会重新设置封面。原来占位图是 nil、只存磁盘缓存，
            // 每次都先变空白、再从磁盘读回来，表现为视频封面连续闪烁。
            // 现在：专用内存缓存里已有就同步直接显示；否则先显示本地缩略图占位；加载完缩小后存入专用缓存，下次重建直接命中。
            NSString *cacheKey = url.absoluteString;
            UIImage *memoryImage = cacheKey.length ? [QXQVideoCoverMemoryCache() objectForKey:cacheKey] : nil;
            if (memoryImage) {
                [self.tzboeuThumbnailView sd_cancelCurrentImageLoad];
                self.tzboeuThumbnailView.alpha = 1.0;
                self.tzboeuThumbnailView.image = memoryImage;
                [self refreshLayoutForLoadedThumbnail:memoryImage];
            } else {
            if (imgContent.thumbnail && !self.tzboeuThumbnailView.image) {
                self.tzboeuThumbnailView.image = imgContent.thumbnail;
            }
            // 使用 AvoidAutoSetImage 避免闪烁
            [self.tzboeuThumbnailView sd_setImageWithURL:url
                                     placeholderImage:nil
                                              options:SDWebImageAvoidAutoSetImage | SDWebImageScaleDownLargeImages
                                              context:@{
                SDWebImageContextImageForceDecodePolicy : @(SDImageForceDecodePolicyNever),
                SDWebImageContextStoreCacheType : @(SDImageCacheTypeDisk)
            }
                                             progress:^(NSInteger receivedSize, NSInteger expectedSize, NSURL * _Nullable targetURL) {
                
            } completed:^(UIImage * _Nullable image, NSError * _Nullable error, SDImageCacheType cacheType, NSURL * _Nullable imageURL) {
                NSString *localPath = imgContent.localPath;
                if (localPath.length) {
                    NSURL *lu = [localPath hasPrefix:@"file://"] ? [NSURL URLWithString:localPath] : [NSURL fileURLWithPath:localPath];
                    if ([QXQVideoCoverMemoryCache() objectForKey:[@"local:" stringByAppendingString:lu.path]]) return; // 已用本地视频截出更清晰的封面
                }
                if (image) {
                    NSUInteger cost = 0;
                    image = QXQDownscaledVideoCover(image, &cost);
                    if (cacheKey.length) [QXQVideoCoverMemoryCache() setObject:image forKey:cacheKey cost:cost];
                    [self refreshLayoutForLoadedThumbnail:image];
                    // 使用淡入动画只在非缓存加载时（避免闪烁）
                    if (cacheType == SDImageCacheTypeNone) {
                        self.tzboeuThumbnailView.alpha = 0.0;
                        self.tzboeuThumbnailView.image = image;
                        [UIView animateWithDuration:0.2 animations:^{
                            self.tzboeuThumbnailView.alpha = 1.0;
                        }];
                    } else {
                        // 缓存加载的图片，直接显示
                        self.tzboeuThumbnailView.image = image;
                    }
                } else {
                    // 失败时保留本地缩略图，不清空成白块
                    self.tzboeuThumbnailView.image = imgContent.thumbnail;
                }
            }];
            }
        }
    } else {
        self.tzboeuThumbnailView.image = imgContent.thumbnail;
    }
    [self upgradeCoverFromLocalVideo:imgContent];
//    NSURL *url = [NSURL URLWithString:imgContent.thumbnailUrl];
//    SDImageCache *cache = [SDImageCache sharedImageCache];
//    NSString *cacheKey = url.absoluteString;
//    UIImage *cachedImage = [cache imageFromCacheForKey:cacheKey];
//    if (cachedImage) {
//        // 有缓存，直接显示，避免闪烁
//        self.tzboeuThumbnailView.image = cachedImage;
//        // 这里依然可以后台刷新（可选）
//        [self.tzboeuThumbnailView sd_setImageWithURL:url
//                                  placeholderImage:nil
//                                           options:SDWebImageRetryFailed|SDWebImageLowPriority
//                                           context:@{SDWebImageContextImageForceDecodePolicy : @(SDImageForceDecodePolicyNever),
//                                                     SDWebImageContextStoreCacheType : @(SDImageCacheTypeDisk)}];
//    } else {
//        // 没有缓存：用占位图，必然有一次切换
//        [self.tzboeuThumbnailView sd_setImageWithURL:url
//                                  placeholderImage:nil
//                                           options:SDWebImageRetryFailed|SDWebImageLowPriority|SDWebImageScaleDownLargeImages
//                                           context:@{SDWebImageContextImageForceDecodePolicy : @(SDImageForceDecodePolicyNever),
//                                                     SDWebImageContextStoreCacheType : @(SDImageCacheTypeDisk)}];
//    }
    
    self.tzboeuVideoCoverView.frame = CGRectMake(CGRectGetMidX(self.tzboeuThumbnailView.frame) - 20.0,
                                                 CGRectGetMidY(self.tzboeuThumbnailView.frame) - 20.0,
                                                 40.0,
                                                 40.0);
    self.tzboeuVideoCoverView.image = [FootChatImage imageNamed:@"video_msg_cover_w"];
    self.tzboeuVideoCoverView.hidden = NO;
    self.tzboeuVideoCoverView.alpha = 1.0;
    [self.tzboeuBubbleView bringSubviewToFront:self.tzboeuVideoCoverView];

    NSString *durationText = [[self class] qxq_durationText:[[self class] qxq_displaySecondsForVideo:imgContent]];
    UILabel *durationLabel = [self qxq_durationLabel];
    durationLabel.hidden = durationText.length == 0;
    durationLabel.text = durationText;
    if (durationText.length) {
        CGRect cover = self.tzboeuThumbnailView.frame;
        CGFloat w = MIN(80.0, MAX(0, cover.size.width - 12.0));
        durationLabel.frame = CGRectMake(CGRectGetMaxX(cover) - 6.0 - w, CGRectGetMaxY(cover) - 6.0 - 16.0, w, 16.0);
        durationLabel.accessibilityLabel = durationText;
        [self.tzboeuBubbleView bringSubviewToFront:durationLabel];
    }
    // 父类在 [super setModel:] 里就画了进度环，那时播放图标还没定位；重新布局一次让环对准图标。
    [self setNeedsLayout];
}

// 视频上传进度画在播放图标外圈（微信样式），不显示被白色图标挡住的百分比数字。
- (UIView *)progressRingAnchorView {
    // 用 getter 而不是 ivar：新建的 cell 在父类画进度时图标还没创建，ivar 为 nil 会退回显示百分比。
    return self.tzboeuVideoCoverView;
}

- (UIImageView *)tzboeuThumbnailView {
    if (!_tzboeuThumbnailView) {
        _tzboeuThumbnailView = [[UIImageView alloc] init];
        [self.tzboeuBubbleView addSubview:_tzboeuThumbnailView];
    }
    return _tzboeuThumbnailView;
}

// 封面右下角的时长（如 0:15），参照微信：白色等宽数字 + 阴影，任何画面上都看得清。
- (UILabel *)qxq_durationLabel {
    static char kKey;
    UILabel *label = objc_getAssociatedObject(self, &kKey);
    if (!label) {
        label = [[UILabel alloc] init];
        label.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightMedium];
        label.textColor = UIColor.whiteColor;
        label.textAlignment = NSTextAlignmentRight;
        label.layer.shadowColor = UIColor.blackColor.CGColor;
        label.layer.shadowOpacity = 0.6;
        label.layer.shadowRadius = 2.0;
        label.layer.shadowOffset = CGSizeZero;
        [self.tzboeuBubbleView addSubview:label];
        objc_setAssociatedObject(self, &kKey, label, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return label;
}

// 时长的单位各处不统一：本地选择/拍摄时是秒；发出去的 extra 和 WebSocket 收到的是毫秒；
// 自己发的视频经数据库读回时被 /1000 变成 0。这里只在显示时换算，不改存储（其他端也读这些字段）。
+ (long)qxq_displaySecondsForVideo:(FootChatVideoMessageContent *)content {
    long d = content.duration;
    if (d >= 1000) d = (d + 500) / 1000; // 毫秒（≥1000 视为毫秒；超过 16 分钟且以秒存的视频极少）
    if (d <= 0 && content.localPath.length) {
        NSString *path = content.localPath;
        NSURL *url = [path hasPrefix:@"file://"] ? [NSURL URLWithString:path] : [NSURL fileURLWithPath:path];
        // 读本地文件时长只算一次，按路径缓存，避免滚动时反复读文件。
        static NSCache<NSString *, NSNumber *> *cache;
        static dispatch_once_t once;
        dispatch_once(&once, ^{ cache = [[NSCache alloc] init]; cache.countLimit = 200; });
        NSNumber *hit = [cache objectForKey:url.path];
        if (hit) {
            d = hit.longValue;
        } else if ([[NSFileManager defaultManager] fileExistsAtPath:url.path]) {
            CMTime t = [AVURLAsset URLAssetWithURL:url options:@{AVURLAssetPreferPreciseDurationAndTimingKey: @NO}].duration;
            if (CMTIME_IS_NUMERIC(t)) d = (long)llround(CMTimeGetSeconds(t));
            [cache setObject:@(d) forKey:url.path];
        }
    }
    return d;
}

+ (NSString *)qxq_durationText:(long)seconds {
    if (seconds <= 0) return nil;
    long h = seconds / 3600, m = (seconds % 3600) / 60, sec = seconds % 60;
    return h > 0 ? [NSString stringWithFormat:@"%ld:%02ld:%02ld", h, m, sec] : [NSString stringWithFormat:@"%ld:%02ld", m, sec];
}

- (UIImageView *)tzboeuVideoCoverView {
    if (!_tzboeuVideoCoverView) {
        _tzboeuVideoCoverView = [[UIImageView alloc] init];
        // 播放键原来是纯白图标、透明底，白色或浅色画面的视频上看不见，像一张普通图片。
        // 参照微信：白色圆圈 + 三角（图标自带）下面垫一层半透明黑色圆底 + 淡阴影，任何颜色的画面上都看得清。
        // 图标本身已有白色外圈，这里不再加边框，避免双圈。
        _tzboeuVideoCoverView.backgroundColor = [UIColor colorWithWhite:0.8 alpha:0.15]; // 浅灰 15%（之前黑色 0.4、0.25，灰色 0.5/15%，浅灰 35% 用户仍觉得黑）
        _tzboeuVideoCoverView.contentMode = UIViewContentModeScaleAspectFit;
        _tzboeuVideoCoverView.layer.cornerRadius = 20.0; // 40×40，见 setModel: 里的 frame
        _tzboeuVideoCoverView.layer.shadowColor = UIColor.blackColor.CGColor;
        _tzboeuVideoCoverView.layer.shadowOpacity = 0.15; // 阴影也会让圆看起来发黑，调淡
        _tzboeuVideoCoverView.layer.shadowRadius = 3.0;
        _tzboeuVideoCoverView.layer.shadowOffset = CGSizeZero;
        _tzboeuVideoCoverView.layer.shadowPath = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(0, 0, 40, 40)].CGPath;
        [self.tzboeuBubbleView addSubview:_tzboeuVideoCoverView];
    }
    return _tzboeuVideoCoverView;
}

- (UILabel *)captionLabel {
    if (!_captionLabel) {
        _captionLabel = [[UILabel alloc] init];
        _captionLabel.font = [UIFont systemFontOfSize:15.0];
        _captionLabel.numberOfLines = 0;
        _captionLabel.hidden = YES;
        [self.tzboeuBubbleView addSubview:_captionLabel];
    }
    return _captionLabel;
}

- (void)prepareForReuse {
    [super prepareForReuse];
    [self.tzboeuThumbnailView sd_cancelCurrentImageLoad];
    self.tzboeuThumbnailView.image = nil;
    self.captionLabel.text = nil;
    self.captionLabel.hidden = YES;
}

- (void)setMaskImage:(UIImage *)maskImage{
    [super setMaskImage:maskImage];
    if (_shadowMaskView) {
        [_shadowMaskView removeFromSuperview];
    }
    _shadowMaskView = [[UIImageView alloc] initWithImage:maskImage];
    
    CGRect frame = CGRectMake(self.tzboeuBubbleView.frame.origin.x - 1, self.tzboeuBubbleView.frame.origin.y - 1, self.tzboeuBubbleView.frame.size.width + 2, self.tzboeuBubbleView.frame.size.height + 2);
    _shadowMaskView.frame = frame;
    [self.contentView addSubview:_shadowMaskView];
    [self.contentView bringSubviewToFront:self.tzboeuBubbleView];
    
}

- (UIView *)getProgressParentView {
    return self.tzboeuThumbnailView;
}
@end
