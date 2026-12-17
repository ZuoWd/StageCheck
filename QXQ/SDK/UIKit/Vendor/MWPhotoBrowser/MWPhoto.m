//
//  MWPhoto.m
//  MWPhotoBrowser
//
//  Created by Michael Waterfall on 17/10/2010.
//  Copyright 2010 d3i. All rights reserved.
//

//#import <SDWebImage/SDWebImageDecoder.h>
#import <SDWebImage/SDWebImageManager.h>
#import <SDWebImage/SDWebImageOperation.h>
#import <AssetsLibrary/AssetsLibrary.h>
#import "MWPhoto.h"
#import "MWPhotoBrowser.h"
#import <WFChatClient/WFCChatClient.h>
#import "FootChatConfigManager.h"
#import "FootChatMediaMessageDownloader.h"


@interface MWPhoto () {

    BOOL _loadingInProgress;
    id <SDWebImageOperation> _webImageOperation;
    PHImageRequestID _assetRequestID;
    PHImageRequestID _assetVideoRequestID;
        
}

@property (nonatomic, strong) UIImage *image;
@property (nonatomic, strong) NSURL *photoURL;
@property (nonatomic, strong) PHAsset *asset;
@property (nonatomic) CGSize assetTargetSize;

- (void)imageLoadingComplete;

@end

@implementation MWPhoto

@synthesize underlyingImage = _underlyingImage; // synth property from protocol

#pragma mark - Class Methods

+ (MWPhoto *)photoWithImage:(UIImage *)image {
	return [[MWPhoto alloc] initWithImage:image];
}

+ (MWPhoto *)photoWithURL:(NSURL *)url {
    return [[MWPhoto alloc] initWithURL:url];
}

+ (MWPhoto *)photoWithAsset:(PHAsset *)asset targetSize:(CGSize)targetSize {
    return [[MWPhoto alloc] initWithAsset:asset targetSize:targetSize];
}

+ (MWPhoto *)videoWithURL:(NSURL *)url {
    return [[MWPhoto alloc] initWithVideoURL:url];
}

#pragma mark - Init

- (id)init {
    if ((self = [super init])) {
        self.emptyImage = YES;
        [self setup];
    }
    return self;
}

- (id)initWithImage:(UIImage *)image {
    if ((self = [super init])) {
        self.image = image;
        [self setup];
    }
    return self;
}

- (id)initWithURL:(NSURL *)url {
    if ((self = [super init])) {
        self.photoURL = url;
        [self setup];
    }
    return self;
}

- (id)initWithAsset:(PHAsset *)asset targetSize:(CGSize)targetSize {
    if ((self = [super init])) {
        self.asset = asset;
        self.assetTargetSize = targetSize;
        self.isVideo = asset.mediaType == PHAssetMediaTypeVideo;
        [self setup];
    }
    return self;
}

- (id)initWithVideoURL:(NSURL *)url {
    if ((self = [super init])) {
        self.videoURL = url;
        self.isVideo = YES;
        self.emptyImage = YES;
        [self setup];
    }
    return self;
}

- (void)setup {
    _assetRequestID = PHInvalidImageRequestID;
    _assetVideoRequestID = PHInvalidImageRequestID;
}

- (void)dealloc {
    [self cancelAnyLoading];
}

#pragma mark - Video

- (void)setVideoURL:(NSURL *)videoURL {
    _videoURL = videoURL;
    self.isVideo = YES;
}

- (NSURL *)localVideoURLWithPath:(NSString *)path {
    return [MWPhoto qxqLocalVideoURLWithPath:path];
}

// 2026-11-22 改为类方法：下载回调里原来用 [weakSelf localVideoURLWithPath:]，
// 下载期间左右滑触发分页加载 → 浏览器 reloadData 换掉所有 MWPhoto，旧对象释放、weakSelf 为 nil，
// 返回 nil → 文件明明下载好了却提示"无法播放"。类方法不依赖这个对象是否还在。
+ (NSURL *)qxqLocalVideoURLWithPath:(NSString *)path {
    if (!path.length) {
        return nil;
    }
    
    NSURL *fileURL = nil;
    if ([path hasPrefix:@"file://"]) {
        fileURL = [NSURL URLWithString:path];
    } else {
        fileURL = [NSURL fileURLWithPath:path];
    }
    
    if (fileURL.path.length && [[NSFileManager defaultManager] fileExistsAtPath:fileURL.path]) {
        return fileURL;
    }
    return nil;
}

- (void)getVideoURL:(void (^)(NSURL *url))completion {
    if ([self.message.content isKindOfClass:[FootChatVideoMessageContent class]]) {
        FootChatVideoMessageContent *videoContent = (FootChatVideoMessageContent *)self.message.content;
        // 2026-11-21 以前下载出错时存下的错误页（服务器返回 404 等也被当成功存成 .mp4）：删掉，走下面重新下载。
        if (videoContent.localPath.length &&
            [[FootChatMediaMessageDownloader sharedDownloader] discardIfErrorPageFileAtPath:videoContent.localPath]) {
            videoContent.localPath = nil;
        }
        NSURL *localURL = [self localVideoURLWithPath:videoContent.localPath];
        if (localURL) {
            completion(localURL);
            return;
        }
        
        if (self.message.messageUid > 0 && videoContent.remoteUrl.length) {
            // 本机已有文件时，下载器会同步写好 localPath、返回 NO，同时还会异步回调一次 success；
            // 下面又会按 localPath 回调一次。一次点击回调两次 → 播放器连续换两次 item，
            // AVPlayerLayer 中途丢帧，表现为"黑屏但有声音"。保证 completion 只调一次。
            __block BOOL completed = NO;
            void (^finish)(NSURL *) = ^(NSURL *url) {
                if (completed) return;
                completed = YES;
                completion(url);
            };
            BOOL downloading = [[FootChatMediaMessageDownloader sharedDownloader] tryDownload:self.message success:^(long long messageUid, NSString *localPath) {
                finish([MWPhoto qxqLocalVideoURLWithPath:localPath]);
            } error:^(long long messageUid, int error_code) {
                finish(nil);
            }];
            if (downloading) {
                return;
            }

            localURL = [self localVideoURLWithPath:videoContent.localPath];
            if (localURL) {
                finish(localURL);
                return;
            }
            if (completed) return;

            // 2026-11-21 同一视频已在下载（点过播放又滑走、回来再点；或别处正在下）：tryDownload 返回 NO 且不回调，
            // 原来会改走边下边播远程地址，安卓等上传的视频边下边播失败就提示"无法播放"。改为等这次下载结束再播。
            long long downloadingUid = [[FootChatMediaMessageDownloader sharedDownloader] downloadingMessageUidForRemoteUrl:videoContent.remoteUrl];
            if (downloadingUid != 0) {
                __block id token = nil;
                token = [[NSNotificationCenter defaultCenter] addObserverForName:kMediaMessageDownloadFinished object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *note) {
                    if (![note.object respondsToSelector:@selector(longLongValue)] || [note.object longLongValue] != downloadingUid) return;
                    if (token) [[NSNotificationCenter defaultCenter] removeObserver:token];
                    token = nil;
                    BOOL ok = [note.userInfo[@"result"] respondsToSelector:@selector(boolValue)] && [note.userInfo[@"result"] boolValue];
                    NSString *path = note.userInfo[@"localPath"];
                    NSURL *url = (ok && [path isKindOfClass:NSString.class]) ? [MWPhoto qxqLocalVideoURLWithPath:path] : nil;
                    if (url && !videoContent.localPath.length) videoContent.localPath = url.path;
                    finish(url);
                }];
                return;
            }
        }
    }
    
    if (_videoURL) {
        completion(_videoURL);
    } else if (_asset && _asset.mediaType == PHAssetMediaTypeVideo) {
        [self cancelVideoRequest]; // Cancel any existing
        PHVideoRequestOptions *options = [PHVideoRequestOptions new];
        options.networkAccessAllowed = YES;
        typeof(self) __weak weakSelf = self;
        _assetVideoRequestID = [[PHImageManager defaultManager] requestAVAssetForVideo:_asset options:options resultHandler:^(AVAsset *asset, AVAudioMix *audioMix, NSDictionary *info) {
            
            // dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ // Testing
            typeof(self) strongSelf = weakSelf;
            if (!strongSelf) return;
            strongSelf->_assetVideoRequestID = PHInvalidImageRequestID;
            if ([asset isKindOfClass:[AVURLAsset class]]) {
                completion(((AVURLAsset *)asset).URL);
            } else {
                completion(nil);
            }
            
        }];
    }
}

#pragma mark - MWPhoto Protocol Methods

- (UIImage *)underlyingImage {
    return _underlyingImage;
}

- (void)loadUnderlyingImageAndNotify {
    NSAssert([[NSThread currentThread] isMainThread], @"This method must be called on the main thread.");
    if (_loadingInProgress) return;
    _loadingInProgress = YES;
    @try {
        if (self.underlyingImage) {
            [self imageLoadingComplete];
        } else {
            [self performLoadUnderlyingImageAndNotify];
        }
    }
    @catch (NSException *exception) {
        self.underlyingImage = nil;
        _loadingInProgress = NO;
        [self imageLoadingComplete];
    }
    @finally {
    }
}

// Set the underlyingImage
- (void)performLoadUnderlyingImageAndNotify {
    
    // Get underlying image
    if (_image) {
        
        // We have UIImage!
        self.underlyingImage = _image;
        [self imageLoadingComplete];
        
    } else if (_photoURL) {
        
        // Check what type of url it is
        if ([[[_photoURL scheme] lowercaseString] isEqualToString:@"assets-library"]) {
            
            // Load from assets library
            [self _performLoadUnderlyingImageAndNotifyWithAssetsLibraryURL: _photoURL];
            
        } else if ([_photoURL isFileReferenceURL] || [_photoURL isFileURL]) {
            // 原来只识别 file reference URL，普通 file:// 会被当成网络地址走 SDWebImage 下载。
            
            // Load from local file async
            [self _performLoadUnderlyingImageAndNotifyWithLocalFileURL: _photoURL];
            
        } else {
            
            // Load async from web (using SDWebImage)
            [self _performLoadUnderlyingImageAndNotifyWithWebURL: _photoURL];
            
        }
        
    } else if (_asset) {
        
        // Load from photos asset
        [self _performLoadUnderlyingImageAndNotifyWithAsset: _asset targetSize:_assetTargetSize];
        
    } else {
        
        // Image is empty
        [self imageLoadingComplete];
        
    }
}

// Load from local file
- (void)_performLoadUnderlyingImageAndNotifyWithWebURL:(NSURL *)url {
    @try {
        SDWebImageManager *manager = [SDWebImageManager sharedManager];
        _webImageOperation = [manager loadImageWithURL:url options:0 progress:^(NSInteger receivedSize, NSInteger expectedSize, NSURL * _Nullable targetURL) {
            if (expectedSize > 0) {
                float progress = receivedSize / (float)expectedSize;
                NSDictionary* dict = [NSDictionary dictionaryWithObjectsAndKeys:
                                      [NSNumber numberWithFloat:progress], @"progress",
                                      self, @"photo", nil];
                [[NSNotificationCenter defaultCenter] postNotificationName:MWPHOTO_PROGRESS_NOTIFICATION object:dict];
            }
        } completed:^(UIImage * _Nullable image, NSData * _Nullable data, NSError * _Nullable error, SDImageCacheType cacheType, BOOL finished, NSURL * _Nullable imageURL) {
            if (error) {
                MWLog(@"SDWebImage failed to download image: %@", error);
            }
            _webImageOperation = nil;
            self.underlyingImage = image;
            dispatch_async(dispatch_get_main_queue(), ^{
                [self imageLoadingComplete];
            });
        }];
    } @catch (NSException *e) {
        MWLog(@"Photo from web: %@", e);
        _webImageOperation = nil;
        [self imageLoadingComplete];
    }
}

// Load from local file
- (void)_performLoadUnderlyingImageAndNotifyWithLocalFileURL:(NSURL *)url {
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            @try {
                self.underlyingImage = [UIImage imageWithContentsOfFile:url.path];
                if (!_underlyingImage) {
                    MWLog(@"Error loading photo from path: %@", url.path);
                }
            } @finally {
                [self performSelectorOnMainThread:@selector(imageLoadingComplete) withObject:nil waitUntilDone:NO];
            }
        }
    });
}

// Load from asset library async
- (void)_performLoadUnderlyingImageAndNotifyWithAssetsLibraryURL:(NSURL *)url {
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            @try {
                ALAssetsLibrary *assetslibrary = [[ALAssetsLibrary alloc] init];
                [assetslibrary assetForURL:url
                               resultBlock:^(ALAsset *asset){
                                   ALAssetRepresentation *rep = [asset defaultRepresentation];
                                   CGImageRef iref = [rep fullScreenImage];
                                   if (iref) {
                                       self.underlyingImage = [UIImage imageWithCGImage:iref];
                                   }
                                   [self performSelectorOnMainThread:@selector(imageLoadingComplete) withObject:nil waitUntilDone:NO];
                               }
                              failureBlock:^(NSError *error) {
                                  self.underlyingImage = nil;
                                  MWLog(@"Photo from asset library error: %@",error);
                                  [self performSelectorOnMainThread:@selector(imageLoadingComplete) withObject:nil waitUntilDone:NO];
                              }];
            } @catch (NSException *e) {
                MWLog(@"Photo from asset library error: %@", e);
                [self performSelectorOnMainThread:@selector(imageLoadingComplete) withObject:nil waitUntilDone:NO];
            }
        }
    });
}

// Load from photos library
- (void)_performLoadUnderlyingImageAndNotifyWithAsset:(PHAsset *)asset targetSize:(CGSize)targetSize {
    
    PHImageManager *imageManager = [PHImageManager defaultManager];
    
    PHImageRequestOptions *options = [PHImageRequestOptions new];
    options.networkAccessAllowed = YES;
    options.resizeMode = PHImageRequestOptionsResizeModeFast;
    options.deliveryMode = PHImageRequestOptionsDeliveryModeHighQualityFormat;
    options.synchronous = false;
    options.progressHandler = ^(double progress, NSError *error, BOOL *stop, NSDictionary *info) {
        NSDictionary* dict = [NSDictionary dictionaryWithObjectsAndKeys:
                              [NSNumber numberWithDouble: progress], @"progress",
                              self, @"photo", nil];
        [[NSNotificationCenter defaultCenter] postNotificationName:MWPHOTO_PROGRESS_NOTIFICATION object:dict];
    };
    
    _assetRequestID = [imageManager requestImageForAsset:asset targetSize:targetSize contentMode:PHImageContentModeAspectFit options:options resultHandler:^(UIImage *result, NSDictionary *info) {
        dispatch_async(dispatch_get_main_queue(), ^{
            self.underlyingImage = result;
            [self imageLoadingComplete];
        });
    }];

}

// Release if we can get it again from path or url
- (void)unloadUnderlyingImage {
    _loadingInProgress = NO;
	self.underlyingImage = nil;
}

- (void)imageLoadingComplete {
    NSAssert([[NSThread currentThread] isMainThread], @"This method must be called on the main thread.");
    // Complete so notify
    _loadingInProgress = NO;
    // Notify on next run loop
    [self performSelector:@selector(postCompleteNotification) withObject:nil afterDelay:0];
    
    if(self.underlyingImage && [self.message.content isKindOfClass:[FootChatImageMessageContent class]]) {
        FootChatImageMessageContent *imgCnt = (FootChatImageMessageContent *)self.message.content;
        if(!imgCnt.localPath.length) {
            UInt64 recordTime = [[NSDate date] timeIntervalSince1970]*1000;
            NSString *cacheDir = [[FootChatConfigManager globalManager] cachePathOf:self.message.conversation mediaType:Media_Type_IMAGE];
            NSString *path = [cacheDir stringByAppendingPathComponent:[NSString stringWithFormat:@"img%lld.jpg", recordTime]];
            NSData *imgData = UIImageJPEGRepresentation(self.underlyingImage, 0.85);
            if([imgData writeToFile:path atomically:YES]) {
                imgCnt.localPath = path;
                imgCnt.size = self.underlyingImage.size;
                imgCnt.thumbnail = [FootChatUtilities generateThumbnail:self.underlyingImage withWidth:120 withHeight:120];
                [[FootChatIMService sharedWFCIMService] updateMessage:self.message.messageId content:imgCnt];
            }
        }
    }
}

- (void)postCompleteNotification {
    [[NSNotificationCenter defaultCenter] postNotificationName:MWPHOTO_LOADING_DID_END_NOTIFICATION
                                                        object:self];
}

- (void)cancelAnyLoading {
    if (_webImageOperation != nil) {
        [_webImageOperation cancel];
        _loadingInProgress = NO;
    }
    [self cancelImageRequest];
    [self cancelVideoRequest];
}

- (void)cancelImageRequest {
    if (_assetRequestID != PHInvalidImageRequestID) {
        [[PHImageManager defaultManager] cancelImageRequest:_assetRequestID];
        _assetRequestID = PHInvalidImageRequestID;
    }
}

- (void)cancelVideoRequest {
    if (_assetVideoRequestID != PHInvalidImageRequestID) {
        [[PHImageManager defaultManager] cancelImageRequest:_assetVideoRequestID];
        _assetVideoRequestID = PHInvalidImageRequestID;
    }
}

@end
