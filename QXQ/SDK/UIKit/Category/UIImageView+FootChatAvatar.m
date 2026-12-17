#import "UIImageView+FootChatAvatar.h"
#import <SDWebImage/SDWebImage.h>
#import <SDWebImage/UIView+WebCacheOperation.h>
#import <objc/runtime.h>

static const void *kAvatarIdentifierKey = &kAvatarIdentifierKey;
static const void *kAvatarRequestKey = &kAvatarRequestKey;
static const void *kAvatarLoadedKey = &kAvatarLoadedKey;
static const void *kAvatarTokenKey = &kAvatarTokenKey;

// 只缓存按显示尺寸解码的头像，不改变聊天图片的 sharedImageCache 配置。
static SDImageCache *QXQAvatarCache(void) {
    static SDImageCache *cache;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        SDImageCacheConfig *config = [SDImageCacheConfig.defaultCacheConfig copy];
        // 大群/通讯录一屏外还要来回滚动，256 张很快被挤掉，回到页面又从磁盘异步读，出现默认头像闪一下。
        // 150x150 缩略图约 90KB，48MB / 600 张足够覆盖常见使用场景。
        config.maxMemoryCost = 48 * 1024 * 1024;
        config.maxMemoryCount = 600;
        config.maxDiskSize = 128 * 1024 * 1024;
        config.maxDiskAge = 7 * 24 * 60 * 60;
        cache = [[SDImageCache alloc] initWithNamespace:@"qxq.avatar.thumbnail.v1" diskCacheDirectory:nil config:config];
    });
    return cache;
}

// 按 URL 记录最近显示过的头像（任意尺寸）。同一个人的头像在不同页面尺寸不同（列表 40pt、资料页 76pt），
// 缩略图缓存 key 不同；进入新尺寸的页面时先用这里的图顶上，不显示默认头像，等目标尺寸生成后再替换。
static NSString *QXQAvatarUserKey(NSString *identifier) {
    return identifier.length ? [@"uid|" stringByAppendingString:identifier] : nil;
}

static NSCache<NSString *, UIImage *> *QXQAvatarAnySizeCache(void) {
    static NSCache *cache;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        cache = [NSCache new];
        cache.countLimit = 600;
    });
    return cache;
}

@implementation UIImageView (FootChatAvatar)

- (void)setAvatarIdentifier:(nullable NSString *)identifier {
    NSString *previous = [self avatarIdentifier];
    if (previous != identifier && ![previous isEqualToString:identifier]) [self qxq_cancelAvatarLoad];
    objc_setAssociatedObject(self, kAvatarIdentifierKey, identifier, OBJC_ASSOCIATION_COPY_NONATOMIC);
}

- (nullable NSString *)avatarIdentifier {
    return objc_getAssociatedObject(self, kAvatarIdentifierKey);
}

- (void)qxq_cancelAvatarLoad {
    // 先废弃 token，取消时的同步回调也不能回填。
    objc_setAssociatedObject(self, kAvatarTokenKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(self, kAvatarRequestKey, nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
    objc_setAssociatedObject(self, kAvatarLoadedKey, nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
    [self sd_cancelCurrentImageLoad];
}

- (void)sd_setAvatarWithURLString:(nullable NSString *)urlString
                      placeholder:(nullable UIImage *)placeholder
                           userId:(nullable NSString *)userId
                     cornerRadius:(CGFloat)cornerRadius {
    if (!NSThread.isMainThread) {
        __weak typeof(self) weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf sd_setAvatarWithURLString:urlString placeholder:placeholder userId:userId cornerRadius:cornerRadius];
        });
        return;
    }
    NSString *identifier = userId ?: @"";
    NSString *encoded = [urlString stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLQueryAllowedCharacterSet];
    NSURL *url = encoded.length ? [NSURL URLWithString:encoded] : nil;
    if (!url) {
        [self qxq_cancelAvatarLoad];
        [self setAvatarIdentifier:identifier];
        self.image = placeholder;
        return;
    }

    CGFloat scale = self.window.screen.scale ?: UIScreen.mainScreen.scale;
    CGSize points = self.bounds.size;
    if (points.width <= 0 || points.height <= 0) points = CGSizeMake(48, 48);
    CGSize pixels = CGSizeMake(ceil(points.width * scale), ceil(points.height * scale));
    NSMutableDictionary *context = [@{
        SDWebImageContextImageCache: QXQAvatarCache(),
        SDWebImageContextImageThumbnailPixelSize: [NSValue valueWithCGSize:pixels],
        SDWebImageContextImagePreserveAspectRatio: @YES,
        SDWebImageContextImageForceDecodePolicy: @(SDImageForceDecodePolicyAutomatic),
        SDWebImageContextStoreCacheType: @(SDImageCacheTypeAll),
        // 复用旧磁盘原始文件，原始图不进入头像内存缓存。
        SDWebImageContextOriginalImageCache: SDImageCache.sharedImageCache,
        SDWebImageContextOriginalQueryCacheType: @(SDImageCacheTypeDisk),
        SDWebImageContextOriginalStoreCacheType: @(SDImageCacheTypeDisk)
    } mutableCopy];
    if (cornerRadius > 0) context[SDWebImageContextImageTransformer] = [SDImageRoundCornerTransformer transformerWithRadius:cornerRadius corners:UIRectCornerAllCorners borderWidth:0 borderColor:nil];
    NSString *cacheKey = [SDWebImageManager.sharedManager cacheKeyForURL:url context:context];
    NSString *requestKey = [NSString stringWithFormat:@"%@|%@", identifier, cacheKey];
    NSString *loadedKey = objc_getAssociatedObject(self, kAvatarLoadedKey);
    NSString *pendingKey = objc_getAssociatedObject(self, kAvatarRequestKey);
    BOOL stillLoading = [pendingKey isEqualToString:requestKey] &&
        [self sd_imageLoadOperationForKey:self.sd_latestOperationKey] != nil;
    if (([loadedKey isEqualToString:requestKey] && self.image) || stillLoading) return;

    // 同一个人（identifier 相同）已显示着头像（不是占位图）：加载新地址期间保留当前图，不闪回默认头像。
    // 例如资料页先用本地地址显示，接口返回的地址字符串不同（或对方换了头像）时。
    UIImage *currentShown = ([[self avatarIdentifier] isEqualToString:identifier] && self.image && self.image != placeholder) ? self.image : nil;
    [self qxq_cancelAvatarLoad];
    [self setAvatarIdentifier:identifier];
    // 缩略图缓存命中时同步显示，避免先显示默认头像再替换（用户反馈的闪烁）。
    // 内存未命中时同步读一次磁盘上的缩略图：已按显示尺寸缩放、文件通常 <20KB，解码 1~2ms；
    // 原始大图不在这里读，仍走下面的异步流程。
    UIImage *cached = [QXQAvatarCache() imageFromMemoryCacheForKey:cacheKey];
    if (!cached) {
        cached = [QXQAvatarCache() imageFromDiskCacheForKey:cacheKey];
    }
    if (cached) {
        objc_setAssociatedObject(self, kAvatarLoadedKey, requestKey, OBJC_ASSOCIATION_COPY_NONATOMIC);
        self.image = cached;
        [QXQAvatarAnySizeCache() setObject:cached forKey:url.absoluteString];
        if (QXQAvatarUserKey(identifier)) [QXQAvatarAnySizeCache() setObject:cached forKey:QXQAvatarUserKey(identifier)];
        return;
    }
    // 目标尺寸还没有，依次用：同一地址其他尺寸显示过的图 → 当前已显示的同一人头像 → 这个人最近显示过的头像 → 默认头像。
    UIImage *anySize = [QXQAvatarAnySizeCache() objectForKey:url.absoluteString];
    if (!anySize) anySize = currentShown;
    if (!anySize && QXQAvatarUserKey(identifier)) anySize = [QXQAvatarAnySizeCache() objectForKey:QXQAvatarUserKey(identifier)];
    self.image = anySize ?: placeholder;
    NSUUID *token = NSUUID.UUID;
    objc_setAssociatedObject(self, kAvatarTokenKey, token, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(self, kAvatarRequestKey, requestKey, OBJC_ASSOCIATION_COPY_NONATOMIC);
    __weak typeof(self) weakSelf = self;
    [self sd_setImageWithURL:url placeholderImage:nil
                    options:SDWebImageRetryFailed | SDWebImageLowPriority | SDWebImageAvoidAutoSetImage
                    context:context progress:nil
                  completed:^(UIImage *image, NSError *error, SDImageCacheType cacheType, NSURL *imageURL) {
        __strong typeof(weakSelf) view = weakSelf;
        if (!view || objc_getAssociatedObject(view, kAvatarTokenKey) != token ||
            ![[view avatarIdentifier] isEqualToString:identifier] ||
            ![objc_getAssociatedObject(view, kAvatarRequestKey) isEqualToString:requestKey]) return;
        objc_setAssociatedObject(view, kAvatarRequestKey, nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
        if (!image) return; // 保留占位图，下一次刷新仍可重试。
        objc_setAssociatedObject(view, kAvatarLoadedKey, requestKey, OBJC_ASSOCIATION_COPY_NONATOMIC);
        view.image = image;
        [QXQAvatarAnySizeCache() setObject:image forKey:url.absoluteString];
        if (QXQAvatarUserKey(identifier)) [QXQAvatarAnySizeCache() setObject:image forKey:QXQAvatarUserKey(identifier)];
#if DEBUG
        static NSUInteger decodedCount;
        decodedCount++;
        if (decodedCount <= 10 || decodedCount % 100 == 0) {
            NSLog(@"[Avatar decode] count=%lu pixels=%zux%zu requested=%.0fx%.0f cache=%ld", (unsigned long)decodedCount,
                  image.CGImage ? CGImageGetWidth(image.CGImage) : 0,
                  image.CGImage ? CGImageGetHeight(image.CGImage) : 0,
                  pixels.width, pixels.height, (long)cacheType);
        }
#endif
    }];
}

- (BOOL)shouldLoadAvatarWithURLString:(NSString *)urlString userId:(NSString *)userId {
    // 不能因磁盘存在文件就跳过给新 view 赋图；统一入口负责缓存和重复请求判断。
    return YES;
}

@end
