//
//  ImageCell.m
//  WFChat UIKit
//
//  Created by WF Chat on 2017/9/2.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatImageCell.h"
#import <WFChatClient/WFCChatClient.h>
#import <SDWebImage/SDWebImage.h>
#import <objc/runtime.h>

@interface FootChatImageCell ()
@property(nonatomic, strong) UIImageView *shadowMaskView;
@property(nonatomic, strong) UILabel *captionLabel;
// 环形上传进度的定位视图（透明，居中于图片）。
@property(nonatomic, strong) UIView *ringAnchorView;
@end

@implementation FootChatImageCell

+ (NSString *)thumbnailURLForContent:(FootChatImageMessageContent *)content {
    if (content.extra.length == 0) {
        return nil;
    }
    id extraObject = [FootChatJSONHelper jsonObjectFromString:content.extra];
    if (![extraObject isKindOfClass:NSDictionary.class]) {
        return nil;
    }
    id value = ((NSDictionary *)extraObject)[@"thumbnail"];
    return [value isKindOfClass:NSString.class] && [value length] > 0 ? value : nil;
}

+ (UIImage *)meaningfulThumbnailForContent:(FootChatImageMessageContent *)content {
    UIImage *thumbnail = content.thumbnail;
    if (thumbnail == [FootChatIMService sharedWFCIMService].defaultThumbnailImage) {
        return nil;
    }
    return thumbnail;
}

+ (UIImage *)cachedImageForURL:(NSURL *)url {
    if (!url) {
        return nil;
    }
    NSString *cacheKey = [[SDWebImageManager sharedManager] cacheKeyForURL:url];
    return cacheKey.length ? [[SDImageCache sharedImageCache] imageFromCacheForKey:cacheKey] : nil;
}

+ (NSString *)originalCacheKeyForContent:(FootChatImageMessageContent *)content {
    if (content.remoteUrl.length == 0) {
        return nil;
    }
    NSString *escaped = [content.remoteUrl stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLQueryAllowedCharacterSet];
    NSURL *url = [NSURL URLWithString:escaped];
    return url ? [[SDWebImageManager sharedManager] cacheKeyForURL:url] : nil;
}

// 只查内存缓存，主线程上开销很小。
+ (BOOL)hasMemoryCachedOriginalImageForContent:(FootChatImageMessageContent *)content {
    NSString *cacheKey = [self originalCacheKeyForContent:content];
    return cacheKey.length > 0 && [[SDImageCache sharedImageCache] imageFromMemoryCacheForKey:cacheKey] != nil;
}

// 原图只在磁盘缓存时：异步检查（回调在主线程），命中且 cell 仍显示同一条消息才切换为原图。
// 不能用 diskImageDataExistsWithKey:，它在 SDWebImage 的串行 IO 队列上 dispatch_sync，图片多时会卡住主线程。
- (void)upgradeToOriginalIfDiskCachedForContent:(FootChatImageMessageContent *)content {
    NSString *cacheKey = [[self class] originalCacheKeyForContent:content];
    if (cacheKey.length == 0) {
        return;
    }
    __weak typeof(self) weakSelf = self;
    [[SDImageCache sharedImageCache] diskImageExistsWithKey:cacheKey completion:^(BOOL isInCache) {
        if (!isInCache || weakSelf.model.message.content != content) {
            return;
        }
        [weakSelf loadOriginalImageForContent:content];
    }];
}

- (void)loadOriginalImageForContent:(FootChatImageMessageContent *)content {
    NSString *escaped = [content.remoteUrl stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLQueryAllowedCharacterSet];
    NSURL *url = [NSURL URLWithString:escaped];
    UIImage *placeholder = [[self class] meaningfulThumbnailForContent:content];
    if (!url) {
        self.tzboeuThumbnailView.image = placeholder;
        return;
    }
    // 原图可能很大：主线程只取内存缓存，磁盘缓存交给 SDWebImage 异步读取并缩放，避免滑动卡顿。
    NSString *cacheKey = [[SDWebImageManager sharedManager] cacheKeyForURL:url];
    UIImage *cachedImage = cacheKey.length ? [[SDImageCache sharedImageCache] imageFromMemoryCacheForKey:cacheKey] : nil;
    if (cachedImage) {
        self.tzboeuThumbnailView.alpha = 1.0;
        self.tzboeuThumbnailView.image = cachedImage;
        [self refreshLayoutForLoadedImage:cachedImage];
        return;
    }
    __weak typeof(self) weakSelf = self;
    [self.tzboeuThumbnailView sd_setImageWithURL:url
                                placeholderImage:placeholder
                                         options:SDWebImageAvoidAutoSetImage | SDWebImageScaleDownLargeImages
                                         context:@{
        SDWebImageContextImageForceDecodePolicy : @(SDImageForceDecodePolicyNever),
        SDWebImageContextStoreCacheType : @(SDImageCacheTypeDisk)
    }
                                        progress:nil
                                       completed:^(UIImage *image, NSError *error, SDImageCacheType cacheType, NSURL *imageURL) {
        if (!image || weakSelf.model.message.content != content) {
            return;
        }
        [weakSelf refreshLayoutForLoadedImage:image];
        weakSelf.tzboeuThumbnailView.alpha = 1.0;
        weakSelf.tzboeuThumbnailView.image = image;
    }];
}

+ (void)resolveImageMetadataIfNeeded:(FootChatImageMessageContent *)imgContent {
    if (!imgContent || !CGSizeEqualToSize(imgContent.size, CGSizeZero)) {
        return;
    }

    UIImage *sourceImage = nil;
    if (imgContent.localPath.length) {
        sourceImage = [UIImage imageWithContentsOfFile:imgContent.localPath];
    }

    if (!sourceImage && imgContent.remoteUrl.length) {
        NSString *cacheKey = nil;
        if (imgContent.thumbParameter.length) {
            cacheKey = [[NSString stringWithFormat:@"%@?%@", imgContent.remoteUrl, imgContent.thumbParameter] stringByAddingPercentEscapesUsingEncoding:NSUTF8StringEncoding];
        } else {
            cacheKey = [imgContent.remoteUrl stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]];
        }
        if (cacheKey.length) {
            NSURL *cacheURL = [NSURL URLWithString:cacheKey];
            sourceImage = [self cachedImageForURL:cacheURL];
        }
    }

    if (!sourceImage) {
        return;
    }

    imgContent.size = sourceImage.size;
    if (!imgContent.thumbnail) {
        imgContent.thumbnail = [FootChatUtilities generateThumbnail:sourceImage withWidth:120 withHeight:120];
    }
}

static const void *kQXQThumbInFlightKey = &kQXQThumbInFlightKey;
static const void *kQXQThumbGeneratedKey = &kQXQThumbGeneratedKey;
static const void *kQXQThumbSourceSizeKey = &kQXQThumbSourceSizeKey;

// 2026-11-21 后台生成 120px 缩略图（只在主线程调用）。
// - 串行队列：多张大图同时到达时逐张解码，避免同时解码多张原图导致内存峰值。
// - 同一条消息正在生成时不重复排队；上次由同尺寸原图生成的缩略图仍在用时直接跳过（结果相同，原来也不会替换）。
+ (void)qxq_generateThumbnailInBackgroundForContent:(FootChatImageMessageContent *)imgContent fromImage:(UIImage *)image {
    if (!imgContent || !image) {
        return;
    }
    if ([objc_getAssociatedObject(imgContent, kQXQThumbInFlightKey) boolValue]) {
        return;
    }
    UIImage *generated = objc_getAssociatedObject(imgContent, kQXQThumbGeneratedKey);
    NSValue *sourceSize = objc_getAssociatedObject(imgContent, kQXQThumbSourceSizeKey);
    if (generated && imgContent.thumbnail == generated && sourceSize &&
        CGSizeEqualToSize(sourceSize.CGSizeValue, image.size)) {
        return;
    }
    objc_setAssociatedObject(imgContent, kQXQThumbInFlightKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    static dispatch_queue_t queue;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        queue = dispatch_queue_create("com.qxq.image.thumbnail", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0));
    });
    dispatch_async(queue, ^{
        UIImage *thumbnailImage = nil;
        @autoreleasepool {
            thumbnailImage = [FootChatUtilities generateThumbnail:image withWidth:120 withHeight:120];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            objc_setAssociatedObject(imgContent, kQXQThumbInFlightKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if (!thumbnailImage) {
                return;
            }
            if (!imgContent.thumbnail || !CGSizeEqualToSize(imgContent.thumbnail.size, thumbnailImage.size)) {
                imgContent.thumbnail = thumbnailImage;
            }
            // 记录当前缩略图对应的原图尺寸；之后缩略图被其他流程换掉时，下次仍会重新生成（与原来一致）。
            objc_setAssociatedObject(imgContent, kQXQThumbGeneratedKey, imgContent.thumbnail, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(imgContent, kQXQThumbSourceSizeKey, [NSValue valueWithCGSize:image.size], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        });
    });
}

- (void)refreshLayoutForLoadedImage:(UIImage *)image {
    if (!image) {
        return;
    }

    FootChatImageMessageContent *imgContent = (FootChatImageMessageContent *)self.model.message.content;
    BOOL sizeChanged = NO;
    CGSize oldSize = CGSizeZero;
    if (!CGSizeEqualToSize(imgContent.size, CGSizeZero)) {
        oldSize = imgContent.size;
    }

    // 2026-11-21 Rustrak 31.0 卡顿：原图没有提前解码，原来在主线程缩成 120px 缩略图时会把整张原图解码一遍，
    // 大图 / 多张同时回调时卡 2~3 秒。改为后台缩图、主线程赋值；替换条件与原来相同（没有缩略图或尺寸不同）。
    // 下面的重新布局只取决于原图尺寸（image.size 不需要解码），与缩略图无关，保持同步执行。
    [[self class] qxq_generateThumbnailInBackgroundForContent:imgContent fromImage:image];

    if (CGSizeEqualToSize(imgContent.size, CGSizeZero) || !CGSizeEqualToSize(imgContent.size, image.size)) {
        imgContent.size = image.size;
        sizeChanged = YES;
    }

    if (!sizeChanged || CGSizeEqualToSize(oldSize, image.size)) {
        return;
    }

    UICollectionView *collectionView = nil;
    UIView *view = self;
    while (view) {
        if ([view isKindOfClass:[UICollectionView class]]) {
            collectionView = (UICollectionView *)view;
            break;
        }
        view = view.superview;
    }

    if (!collectionView) {
        return;
    }

    // 2026-12-03 Rustrak QXQ-IOS-1-21：去掉 performBatchUpdates:nil。它会让 collectionView 核对条数，
    // 这一刻如果聊天页刚改了消息数组、还没调 insert/reload，就抛 "Invalid batch updates detected" 闪退。
    // 只需重新算尺寸，invalidateLayout + layoutIfNeeded 就够，不做条数核对。
    dispatch_async(dispatch_get_main_queue(), ^{
        [UIView performWithoutAnimation:^{
            [collectionView.collectionViewLayout invalidateLayout];
            [collectionView layoutIfNeeded];
        }];
    });
}

+ (CGSize)baseImageSizeForModel:(FootChatMessageModel *)msgModel withViewWidth:(CGFloat)width {
    FootChatImageMessageContent *imgContent = (FootChatImageMessageContent *)msgModel.message.content;
    [self resolveImageMetadataIfNeeded:imgContent];
    CGSize size = CGSizeMake(120, 120);
    if (!CGSizeEqualToSize(imgContent.size, CGSizeZero)) {
        size = [FootChatUtilities imageScaleSize:imgContent.size targetSize:CGSizeMake(120, 120) thumbnailPoint:nil];
    } else if(imgContent.thumbnail) {
        size = imgContent.thumbnail.size;
    } else {
        size = CGSizeMake(120, 120);
    }
    
    
    // 该逻辑0126新增 主要是为视频缩略图压缩成120规格所定义
    if (size.height == 301 || size.width == 301) {
        if (size.height == 301) {
            size = CGSizeMake(size.width/301.0*120.0, 120.0);
        }else {
            size = CGSizeMake(120.0, size.height/301.0*120.0);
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
    CGSize mediaSize = [self baseImageSizeForModel:msgModel withViewWidth:width];
    FootChatImageMessageContent *imgContent = (FootChatImageMessageContent *)msgModel.message.content;
    CGSize sourceSize = CGSizeEqualToSize(imgContent.size, CGSizeZero) ? mediaSize : imgContent.size;
    CGSize displaySize = [FootChatMediaMessageCell mediaDisplaySizeForSourceSize:sourceSize
                                                               constrainedWidth:width];
    NSString *caption = [FootChatMediaMessageCell mediaCaptionForModel:msgModel];
    if (caption.length == 0) {
        return displaySize;
    }

    CGFloat displayWidth = MIN(width, MAX(180.0, displaySize.width));
    CGSize captionSize = [FootChatMediaMessageCell mediaCaptionSizeForModel:msgModel
                                                          constrainedWidth:MAX(1, displayWidth - 16)];
    return CGSizeMake(displayWidth, ceil(displaySize.height + 8 + captionSize.height + 8));
}

- (void)setModel:(FootChatMessageModel *)model {
    [super setModel:model];
    // 父类在 [super setModel:] 里画进度环时图片还没定位；标记重新布局，layoutSubviews 里会把环移到图片中心。
    [self setNeedsLayout];


    FootChatImageMessageContent *imgContent = (FootChatImageMessageContent *)model.message.content;
    [[self class] resolveImageMetadataIfNeeded:imgContent];
    NSString *caption = [FootChatMediaMessageCell mediaCaptionForModel:model];
    if (caption.length > 0) {
        CGSize clientSize = self.tzboeuContentArea.bounds.size;
        CGSize captionSize = [FootChatMediaMessageCell mediaCaptionSizeForModel:model
                                                              constrainedWidth:MAX(1, clientSize.width - 16)];
        CGSize sourceSize = CGSizeEqualToSize(imgContent.size, CGSizeZero) ? imgContent.thumbnail.size : imgContent.size;
        CGSize displaySize = [FootChatMediaMessageCell mediaDisplaySizeForSourceSize:sourceSize
                                                                   constrainedWidth:clientSize.width];
        CGFloat contentX = model.message.direction == MessageDirection_Send ? 8 : 16;
        CGFloat mediaX = contentX + MAX(0, (clientSize.width - displaySize.width) / 2.0);
        self.tzboeuThumbnailView.contentMode = UIViewContentModeScaleAspectFit;
        self.tzboeuThumbnailView.frame = CGRectMake(mediaX, 6, displaySize.width, displaySize.height);
        self.captionLabel.hidden = NO;
        self.captionLabel.text = caption;
        UIColor *captionColor = [UIColor colorWithWhite:0.12 alpha:1];
        if (model.message.direction == MessageDirection_Receive) {
            if (@available(iOS 13.0, *)) {
                captionColor = UIColor.labelColor;
            }
        }
        self.captionLabel.textColor = captionColor;
        self.captionLabel.frame = CGRectMake(contentX + 8,
                                             CGRectGetMaxY(self.tzboeuThumbnailView.frame) + 6,
                                             MAX(1, clientSize.width - 16),
                                             captionSize.height);
    } else {
        self.captionLabel.hidden = YES;
        self.captionLabel.text = nil;
        CGSize clientSize = self.tzboeuContentArea.bounds.size;
        CGFloat contentX = model.message.direction == MessageDirection_Send ? 8.0 : 16.0;
        self.tzboeuThumbnailView.contentMode = UIViewContentModeScaleAspectFit;
        self.tzboeuThumbnailView.frame = CGRectMake(contentX, 6.0, clientSize.width, clientSize.height);
    }
    // 已查看过高清图且原图在内存缓存中时直接显示原图，不再退回低清缩略图。
    // 只同步查内存；磁盘缓存改为异步检查（见下方缩略图加载完成后），避免主线程排队等 SDWebImage 的磁盘队列造成卡顿。
    if ([[self class] hasMemoryCachedOriginalImageForContent:imgContent]) {
        [self loadOriginalImageForContent:imgContent];
        return;
    }
    [self upgradeToOriginalIfDiskCachedForContent:imgContent];
    NSString *uploadedThumbnailURL = [[self class] thumbnailURLForContent:imgContent];
    if (uploadedThumbnailURL.length > 0) {
        NSString *escaped = [uploadedThumbnailURL stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLQueryAllowedCharacterSet];
        NSURL *url = [NSURL URLWithString:escaped];
        if (!url) {
            [self loadOriginalImageForContent:imgContent];
            return;
        }
        UIImage *placeholder = [[self class] meaningfulThumbnailForContent:imgContent];
        UIImage *cachedImage = [[self class] cachedImageForURL:url];
        if (cachedImage) {
            imgContent.thumbnail = cachedImage;
            self.tzboeuThumbnailView.alpha = 1.0;
            self.tzboeuThumbnailView.image = cachedImage;
            return;
        }
        __weak typeof(self) weakSelf = self;
        [self.tzboeuThumbnailView sd_setImageWithURL:url
                                    placeholderImage:placeholder
                                             options:SDWebImageAvoidAutoSetImage | SDWebImageScaleDownLargeImages
                                             context:@{
            SDWebImageContextImageForceDecodePolicy : @(SDImageForceDecodePolicyNever),
            SDWebImageContextStoreCacheType : @(SDImageCacheTypeDisk)
        }
                                            progress:nil
                                           completed:^(UIImage *image, NSError *error, SDImageCacheType cacheType, NSURL *imageURL) {
            if (weakSelf.model.message.content != imgContent) {
                return;
            }
            if (image) {
                imgContent.thumbnail = image;
                weakSelf.tzboeuThumbnailView.alpha = 1.0;
                weakSelf.tzboeuThumbnailView.image = image;
            } else {
                // 历史服务、URL 失效等情况下继续兼容原图显示。
                [weakSelf loadOriginalImageForContent:imgContent];
            }
        }];
    } else if (imgContent.thumbParameter.length > 0) {
        
        NSURL *url = [NSURL URLWithString:[[NSString stringWithFormat:@"%@?%@", imgContent.remoteUrl, imgContent.thumbParameter] stringByAddingPercentEscapesUsingEncoding:NSUTF8StringEncoding]];
        if (!url) {
            self.tzboeuThumbnailView.image = nil;
        } else {
            UIImage *placeholder = [[self class] meaningfulThumbnailForContent:imgContent];
            UIImage *cachedImage = [[self class] cachedImageForURL:url];
            if (cachedImage) {
                self.tzboeuThumbnailView.alpha = 1.0;
                self.tzboeuThumbnailView.image = cachedImage;
                [self refreshLayoutForLoadedImage:cachedImage];
                return;
            }
            // 使用 AvoidAutoSetImage 避免闪烁
            [self.tzboeuThumbnailView sd_setImageWithURL:url
                                     placeholderImage:placeholder
                                              options:SDWebImageAvoidAutoSetImage | SDWebImageScaleDownLargeImages
                                              context:@{
                SDWebImageContextImageForceDecodePolicy : @(SDImageForceDecodePolicyNever),
                SDWebImageContextStoreCacheType : @(SDImageCacheTypeDisk)
            }
                                             progress:^(NSInteger receivedSize, NSInteger expectedSize, NSURL * _Nullable targetURL) {
                
            } completed:^(UIImage * _Nullable image, NSError * _Nullable error, SDImageCacheType cacheType, NSURL * _Nullable imageURL) {
                if (image) {
                    [self refreshLayoutForLoadedImage:image];
                    self.tzboeuThumbnailView.alpha = 1.0;
                    self.tzboeuThumbnailView.image = image;
                } else {
                    self.tzboeuThumbnailView.image = nil;
                }
            }];
        }
        
    } else {
        [self loadOriginalImageForContent:imgContent];
    }
}

- (UIImageView *)tzboeuThumbnailView {
    if (!_tzboeuThumbnailView) {
        _tzboeuThumbnailView = [[UIImageView alloc] init];
        _tzboeuThumbnailView.contentMode = UIViewContentModeScaleAspectFill;
        _tzboeuThumbnailView.clipsToBounds = YES;
        [self.tzboeuBubbleView addSubview:_tzboeuThumbnailView];
    }
    return _tzboeuThumbnailView;
}

- (UILabel *)captionLabel {
    if (!_captionLabel) {
        _captionLabel = [[UILabel alloc] init];
        _captionLabel.font = [UIFont systemFontOfSize:15];
        _captionLabel.numberOfLines = 0;
        _captionLabel.lineBreakMode = NSLineBreakByWordWrapping;
        _captionLabel.textAlignment = NSTextAlignmentLeft;
        _captionLabel.accessibilityIdentifier = @"mediaMessageCaption";
        [self.tzboeuBubbleView addSubview:_captionLabel];
    }
    return _captionLabel;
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

// 图片上传进度与视频一致：图片中央的环形进度（微信样式）。没有播放图标，用一个透明的 40×40 定位视图放在图片中心。
- (UIView *)progressRingAnchorView {
    if (!_ringAnchorView) {
        _ringAnchorView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 40, 40)];
        _ringAnchorView.userInteractionEnabled = NO;
        _ringAnchorView.backgroundColor = UIColor.clearColor;
        [self.tzboeuBubbleView addSubview:_ringAnchorView];
    }
    _ringAnchorView.center = CGPointMake(CGRectGetMidX(self.tzboeuThumbnailView.frame),
                                         CGRectGetMidY(self.tzboeuThumbnailView.frame));
    [self.tzboeuBubbleView bringSubviewToFront:_ringAnchorView];
    return _ringAnchorView;
}

- (void)prepareForReuse {
    [super prepareForReuse];
    [self.tzboeuThumbnailView sd_cancelCurrentImageLoad];
    self.tzboeuThumbnailView.image = nil;
    self.captionLabel.text = nil;
    self.captionLabel.hidden = YES;
}
@end
