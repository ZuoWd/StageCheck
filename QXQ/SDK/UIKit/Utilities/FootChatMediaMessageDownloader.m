//
//  MediaMessageDownloader.m
//  WUHOIBDK
//
//  Created by heavyrain lee on 2018/8/29.
//  Copyright © 2018 WildFireChat. All rights reserved.
//

#import "FootChatMediaMessageDownloader.h"
#import "AFNetworking.h"
#import <WFChatClient/WFCChatClient.h>
#import "FootChatConfigManager.h"
#import "FootChatUIKitUtilities.h"

static FootChatMediaMessageDownloader *sharedSingleton = nil;

// 本地媒体索引：remoteUrl → {p: 路径(沙盒内存相对路径), t: 最近使用时间}
static const NSUInteger kQXQMediaIndexMaxCount = 1000;
static NSString * const kQXQMediaIndexPathKey = @"p";
static NSString * const kQXQMediaIndexTimeKey = @"t";

@interface FootChatMediaMessageDownloader()
@property(nonatomic, strong)NSMutableDictionary<NSString*, NSNumber*> *downloadingMessages;
// 下载失败的地址 → 失败时间。短时间内不再重试同一地址，避免失败回调里刷新 cell 又立即重下（大文件反复下载）。
@property(nonatomic, strong)NSMutableDictionary<NSString*, NSNumber*> *failedAt;
@property(nonatomic, strong)NSMutableDictionary<NSString*, NSDictionary*> *mediaIndex;
@property(nonatomic, assign)BOOL mediaIndexSaveScheduled;
@end



@implementation FootChatMediaMessageDownloader

#pragma mark - 下载出错留下的坏文件

// 2026-11-21 修复前，服务器返回错误时错误页会被存成媒体文件。识别方法：文件很小（< 64KB）
// 且第一个非空白字符是 '<'（HTML/XML）或 '{'（JSON）。正常的 mp4/mov/jpg/amr 开头都是二进制头，不会误判。
+ (BOOL)qxq_isErrorPageFileAtPath:(NSString *)path {
    if ([path hasPrefix:@"file://"]) path = [NSURL URLWithString:path].path ?: path;
    if (path.length == 0) return NO;
    NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:nil];
    if (!attrs || [attrs fileSize] >= 64 * 1024) return NO;
    NSFileHandle *fh = [NSFileHandle fileHandleForReadingAtPath:path];
    NSData *head = [fh readDataOfLength:64];
    [fh closeFile];
    const unsigned char *bytes = head.bytes;
    for (NSUInteger i = 0; i < head.length; i++) {
        unsigned char c = bytes[i];
        if (c == ' ' || c == '\t' || c == '\r' || c == '\n') continue;
        return c == '<' || c == '{';
    }
    return head.length == 0; // 空文件同样不可用
}

- (BOOL)discardIfErrorPageFileAtPath:(NSString *)path {
    if (![[self class] qxq_isErrorPageFileAtPath:path]) return NO;
    if ([path hasPrefix:@"file://"]) path = [NSURL URLWithString:path].path ?: path;
    [[NSFileManager defaultManager] removeItemAtPath:path error:nil];
    return YES;
}

- (long long)downloadingMessageUidForRemoteUrl:(NSString *)remoteUrl {
    if (remoteUrl.length == 0) return 0;
    return [self.downloadingMessages[remoteUrl] longLongValue];
}

#pragma mark - 本地媒体索引

+ (NSString *)qxq_mediaIndexFilePath {
    NSString *dir = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject;
    return [dir stringByAppendingPathComponent:@"qxq_media_local_index.plist"];
}

// 存相对 NSHomeDirectory 的路径：App 升级/重装后沙盒容器 UUID 会变，绝对路径会失效。
+ (NSString *)qxq_storablePath:(NSString *)path {
    if ([path hasPrefix:@"file://"]) path = [NSURL URLWithString:path].path ?: path;
    NSString *home = NSHomeDirectory();
    if (home.length && [path hasPrefix:home]) {
        return [@"~" stringByAppendingString:[path substringFromIndex:home.length]];
    }
    return path;
}

+ (NSString *)qxq_absolutePath:(NSString *)stored {
    if ([stored hasPrefix:@"~/"]) {
        return [NSHomeDirectory() stringByAppendingString:[stored substringFromIndex:1]];
    }
    return stored;
}

- (NSMutableDictionary<NSString*, NSDictionary*> *)qxq_loadedMediaIndex {
    // 调用方已持有 @synchronized(self)
    if (!_mediaIndex) {
        NSDictionary *saved = [NSDictionary dictionaryWithContentsOfFile:[[self class] qxq_mediaIndexFilePath]];
        _mediaIndex = [saved isKindOfClass:NSDictionary.class] ? [saved mutableCopy] : [NSMutableDictionary dictionary];
    }
    return _mediaIndex;
}

- (void)qxq_scheduleMediaIndexSave {
    // 调用方已持有 @synchronized(self)。合并 1 秒内的多次修改，只写一次文件。
    if (self.mediaIndexSaveScheduled) return;
    self.mediaIndexSaveScheduled = YES;
    __weak typeof(self) ws = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                   dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        __strong typeof(ws) ss = ws;
        if (!ss) return;
        NSDictionary *snapshot = nil;
        @synchronized (ss) {
            ss.mediaIndexSaveScheduled = NO;
            snapshot = [ss.mediaIndex copy];
        }
        if (snapshot) [snapshot writeToFile:[[ss class] qxq_mediaIndexFilePath] atomically:YES];
    });
}

- (void)registerLocalPath:(NSString *)localPath
             forRemoteUrl:(NSString *)remoteUrl
             conversation:(FootChatConversation *)conversation {
    if (remoteUrl.length == 0 || localPath.length == 0) return;
    // 阅后即焚（密聊）的媒体不进索引，避免被别的消息复用、销毁后仍可读到（功能目前未启用，预留判断）。
    if (conversation && conversation.type == SecretChat_Type) return;
    NSString *absolute = [[self class] qxq_absolutePath:[[self class] qxq_storablePath:localPath]];
    if (![[NSFileManager defaultManager] fileExistsAtPath:absolute]) return;

    @synchronized (self) {
        NSMutableDictionary *index = [self qxq_loadedMediaIndex];
        index[remoteUrl] = @{kQXQMediaIndexPathKey: [[self class] qxq_storablePath:absolute],
                             kQXQMediaIndexTimeKey: @(NSDate.date.timeIntervalSince1970)};
        if (index.count > kQXQMediaIndexMaxCount) {
            // 超过上限：按最近使用时间删掉最旧的，留到上限的 90%，避免每次登记都排序一遍。
            NSArray *keys = [index keysSortedByValueUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
                return [a[kQXQMediaIndexTimeKey] compare:b[kQXQMediaIndexTimeKey]];
            }];
            NSUInteger removeCount = index.count - kQXQMediaIndexMaxCount * 9 / 10;
            for (NSUInteger i = 0; i < removeCount && i < keys.count; i++) {
                [index removeObjectForKey:keys[i]];
            }
        }
        [self qxq_scheduleMediaIndexSave];
    }
}

- (NSString *)cachedLocalPathForRemoteUrl:(NSString *)remoteUrl {
    if (remoteUrl.length == 0) return nil;
    @synchronized (self) {
        NSMutableDictionary *index = [self qxq_loadedMediaIndex];
        NSDictionary *entry = index[remoteUrl];
        if (![entry isKindOfClass:NSDictionary.class]) return nil;
        NSString *stored = entry[kQXQMediaIndexPathKey];
        NSString *absolute = [stored isKindOfClass:NSString.class] ? [[self class] qxq_absolutePath:stored] : nil;
        if (absolute.length == 0 || ![[NSFileManager defaultManager] fileExistsAtPath:absolute]) {
            // 文件已被清理（清除缓存、系统回收等），删掉这条
            [index removeObjectForKey:remoteUrl];
            [self qxq_scheduleMediaIndexSave];
            return nil;
        }
        index[remoteUrl] = @{kQXQMediaIndexPathKey: stored,
                             kQXQMediaIndexTimeKey: @(NSDate.date.timeIntervalSince1970)};
        [self qxq_scheduleMediaIndexSave];
        return absolute;
    }
}

#pragma mark -
+ (instancetype)sharedDownloader {
    if (sharedSingleton == nil) {
        @synchronized (self) {
            if (sharedSingleton == nil) {
                sharedSingleton = [[FootChatMediaMessageDownloader alloc] init];
                sharedSingleton.downloadingMessages = [[NSMutableDictionary alloc] init];
            }
        }
    }
    
    return sharedSingleton;
}

- (void)downloadFileWithURL:(NSString*)requestURLString
                 parameters:(NSDictionary *)parameters
                  savedPath:(NSString*)savedPath
            downloadSuccess:(void (^)(NSURLResponse *response, NSURL *filePath))success
            downloadFailure:(void (^)(NSError *error))failure
           downloadProgress:(void (^)(NSProgress *downloadProgress))progress

{
    
    AFHTTPRequestSerializer *serializer = [AFHTTPRequestSerializer serializer];
    requestURLString = [requestURLString stringByRemovingPercentEncoding];
    NSMutableURLRequest *request =[serializer requestWithMethod:@"GET" URLString:requestURLString parameters:parameters error:nil];
    NSURLSessionDownloadTask *task = [[AFHTTPSessionManager manager] downloadTaskWithRequest:request progress:^(NSProgress * _Nonnull downloadProgress) {
        progress(downloadProgress);
    } destination:^NSURL * _Nonnull(NSURL * _Nonnull targetPath, NSURLResponse * _Nonnull response) {
        return [NSURL fileURLWithPath:[savedPath stringByAddingPercentEscapesUsingEncoding:NSUTF8StringEncoding]];
    } completionHandler:^(NSURLResponse * _Nonnull response, NSURL * _Nullable filePath, NSError * _Nullable error) {
        // 2026-11-21 AFNetworking 的下载任务不检查 HTTP 状态码（数据直接写文件，校验时 data 为空不报错），
        // 服务器返回 404/403/5xx 时会把错误页存成 media_<uid>.mp4 并回调成功，之后每次都播这份坏文件。
        // 非 2xx 一律当失败，删掉写下的文件。
        if (!error && [response isKindOfClass:NSHTTPURLResponse.class]) {
            NSInteger status = ((NSHTTPURLResponse *)response).statusCode;
            if (status < 200 || status > 299) {
                if (filePath.isFileURL) [[NSFileManager defaultManager] removeItemAtURL:filePath error:nil];
                error = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorBadServerResponse
                                        userInfo:@{@"statusCode": @(status)}];
            }
        }
        if(error){
            failure(error);
        }else{
            success(response,filePath);
        }
    }];
    [task resume];
    
}

- (BOOL)tryDownload:(FootChatMessage *)msg
            success:(void(^)(long long messageUid, NSString *localPath))successBlock
              error:(void(^)(long long messageUid, int error_code))errorBlock {
    long long messageUid = msg.messageUid;
    
    if (!messageUid) {
        NSLog(@"Error, try download message have invalid uid");
        errorBlock(0, -2);
        return NO;
    }
    
    if (![msg.content isKindOfClass:[FootChatMediaMessageContent class]]) {
        NSLog(@"Error, try download message with id %lld, but it's not media message", messageUid);
        errorBlock(msg.messageUid, -1);
        return NO;
    }
    
    FootChatMediaMessageContent *mediaContent = (FootChatMediaMessageContent *)msg.content;
    // 2026-11-21 以前下载出错时存下的错误页（见 downloadFileWithURL: 的状态码检查）：删掉后重新下载。
    // 文件消息本身可能就是 html/json，不做此判断。
    BOOL checkErrorPage = ![mediaContent isKindOfClass:[FootChatFileMessageContent class]];
    if (checkErrorPage && mediaContent.localPath.length && [self discardIfErrorPageFileAtPath:mediaContent.localPath]) {
        mediaContent.localPath = nil;
    }
    if (mediaContent.localPath.length && [FootChatUIKitUtilities isFileExist:mediaContent.localPath]) {
        // 顺手登记：以前下载过的老消息也进索引，之后转发/回推的新消息可以复用
        [self registerLocalPath:mediaContent.localPath forRemoteUrl:mediaContent.remoteUrl conversation:msg.conversation];
        successBlock(msg.messageUid, mediaContent.localPath);
        return NO;
    }

    // 本机已有同一远程文件（自己发的、下载过的、转发来源的那份）：直接复用，不再下载。
    // 典型场景：转发后服务端回推同 UID 消息，内容里没有本地路径，把本机写入的路径覆盖掉了。
    if (msg.conversation.type != SecretChat_Type) {
        NSString *reusePath = [self cachedLocalPathForRemoteUrl:mediaContent.remoteUrl];
        if (checkErrorPage && reusePath.length && [self discardIfErrorPageFileAtPath:reusePath]) {
            reusePath = nil; // 索引里那条下次查询时发现文件不存在会自动删掉
        }
        if (reusePath.length) {
            mediaContent.localPath = reusePath;
            if (msg.messageId > 0) {
                [[FootChatIMService sharedWFCIMService] updateMessage:msg.messageId content:mediaContent];
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                successBlock(msg.messageUid, reusePath);
                [[NSNotificationCenter defaultCenter] postNotificationName:kMediaMessageDownloadFinished object:@(messageUid) userInfo:@{@"result":@(YES), @"localPath":reusePath}];
            });
            // 返回 YES：结果会异步回调。部分调用方（视频回退播放、保存视频）把 NO 当失败并弹提示，
            // 返回 NO 会先弹"无法播放/无法下载"再成功。
            return YES;
        }
    }

    FootChatMediaMessagePayload *payload = (FootChatMediaMessagePayload *)[msg.content encode];
    NSString *cacheDir = [[FootChatConfigManager globalManager] cachePathOf:msg.conversation mediaType:payload.mediaType];
    
    if (self.downloadingMessages[mediaContent.remoteUrl] != nil) {
        return NO;
    }
    // 同一地址 30 秒内下载失败过，不再立即重试
    if (!self.failedAt) self.failedAt = [NSMutableDictionary dictionary];
    NSNumber *failTime = mediaContent.remoteUrl ? self.failedAt[mediaContent.remoteUrl] : nil;
    if (failTime && NSDate.date.timeIntervalSince1970 - failTime.doubleValue < 30) {
        return NO;
    }
    
    NSString *savedPath = [cacheDir stringByAppendingPathComponent:[NSString stringWithFormat:@"media_%lld", messageUid]];

    if ([mediaContent isKindOfClass:[FootChatSoundMessageContent class]]) {
        if ([mediaContent.remoteUrl pathExtension].length) {
            savedPath = [savedPath stringByAppendingFormat:@".%@", [mediaContent.remoteUrl pathExtension]];
        }
    } else if([mediaContent isKindOfClass:[FootChatVideoMessageContent class]]) {
        savedPath = [NSString stringWithFormat:@"%@.mp4", savedPath];
    } else if([mediaContent isKindOfClass:[FootChatImageMessageContent class]]) {
        savedPath = [NSString stringWithFormat:@"%@.jpg", savedPath];
    } else if([mediaContent isKindOfClass:[FootChatFileMessageContent class]]) {
        FootChatFileMessageContent *content = (FootChatFileMessageContent *)mediaContent;
        savedPath = [cacheDir stringByAppendingPathComponent:content.name];
    }
    
    // 已经下载过（文件名固定为 media_<uid>.ext）就直接用，不再下载。
    // 原来先 getUnduplicatedPath 再判断：文件存在时它会改成 media_<uid>(1).jpg 这类新名字，
    // 下面的"存在"判断永远不成立，每次都重新下载一份新文件（流量、磁盘都在涨）。
    NSFileManager *fileManager = [NSFileManager defaultManager];
    if (checkErrorPage) [self discardIfErrorPageFileAtPath:savedPath];
    if (![mediaContent isKindOfClass:[FootChatFileMessageContent class]] && [fileManager fileExistsAtPath:savedPath]) {
        mediaContent.localPath = savedPath;
        [[FootChatIMService sharedWFCIMService] updateMessage:msg.messageId content:mediaContent];
        [self registerLocalPath:savedPath forRemoteUrl:mediaContent.remoteUrl conversation:msg.conversation];
        dispatch_async(dispatch_get_main_queue(), ^{
            successBlock(msg.messageUid, savedPath);
        });
        return NO;
    }
    savedPath = [FootChatUIKitUtilities getUnduplicatedPath:savedPath];
    if ([fileManager fileExistsAtPath:savedPath]) {
        mediaContent.localPath = savedPath;
        [[FootChatIMService sharedWFCIMService] updateMessage:msg.messageId content:mediaContent];
        
        dispatch_async(dispatch_get_main_queue(), ^{
            successBlock(msg.messageUid, savedPath);
        });
        return NO;
    }
    
    if (mediaContent.remoteUrl) {
        [self.downloadingMessages setObject:@(messageUid) forKey:mediaContent.remoteUrl];
    }
    
    //通知UI开始显示下载动画
    [[NSNotificationCenter defaultCenter] postNotificationName:kMediaMessageStartDownloading object:@(messageUid)];
    
    if (mediaContent.remoteUrl) {
        [self downloadFileWithURL:mediaContent.remoteUrl parameters:nil savedPath:savedPath downloadSuccess:^(NSURLResponse *response, NSURL *filePath) {
            NSLog(@"download message content of %lld success", messageUid);
            dispatch_async(dispatch_get_main_queue(), ^{
                [[FootChatMediaMessageDownloader sharedDownloader].downloadingMessages removeObjectForKey:mediaContent.remoteUrl];
                [[FootChatMediaMessageDownloader sharedDownloader].failedAt removeObjectForKey:mediaContent.remoteUrl];
                FootChatMessage *newMsg = msg;
                if (msg.conversation.type != Chatroom_Type) {
                    newMsg = [[FootChatIMService sharedWFCIMService] getMessageByUid:messageUid];
                }
                
                if (!newMsg) {
                    NSLog(@"Error, message %lld not exist", messageUid);
                    errorBlock(msg.messageUid, -1);
                    [[NSNotificationCenter defaultCenter] postNotificationName:kMediaMessageDownloadFinished object:@(messageUid) userInfo:@{@"result":@(NO)}];
                    return;
                }
                
                if (![newMsg.content isKindOfClass:[FootChatMediaMessageContent class]]) {
                    NSLog(@"Error, message %lld not media message", messageUid);
                    errorBlock(msg.messageUid, -1);
                    [[NSNotificationCenter defaultCenter] postNotificationName:kMediaMessageDownloadFinished object:@(messageUid) userInfo:@{@"result":@(NO)}];
                    return;
                }
                
                FootChatMediaMessageContent *newContent = (FootChatMediaMessageContent *)newMsg.content;
                newContent.localPath = (filePath.path ?: filePath.absoluteString);
                [[FootChatIMService sharedWFCIMService] updateMessage:newMsg.messageId content:newContent];

                mediaContent.localPath = (filePath.path ?: filePath.absoluteString);
                [[FootChatMediaMessageDownloader sharedDownloader] registerLocalPath:mediaContent.localPath
                                                                        forRemoteUrl:mediaContent.remoteUrl
                                                                        conversation:msg.conversation];
                successBlock(newMsg.messageUid, (filePath.path ?: filePath.absoluteString));
                
                [[NSNotificationCenter defaultCenter] postNotificationName:kMediaMessageDownloadFinished object:@(messageUid) userInfo:@{@"result":@(YES), @"localPath":(filePath.path ?: filePath.absoluteString)}];
            });
        } downloadFailure:^(NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [[FootChatMediaMessageDownloader sharedDownloader].downloadingMessages removeObjectForKey:mediaContent.remoteUrl];
                // 记录失败时间：30 秒内同一地址不再自动重试
                FootChatMediaMessageDownloader *d = [FootChatMediaMessageDownloader sharedDownloader];
                if (!d.failedAt) d.failedAt = [NSMutableDictionary dictionary];
                d.failedAt[mediaContent.remoteUrl] = @(NSDate.date.timeIntervalSince1970);
                
                errorBlock(msg.messageUid, -1);
                
                [[NSNotificationCenter defaultCenter] postNotificationName:kMediaMessageDownloadFinished object:@(messageUid) userInfo:@{@"result":@(NO)}];
            });
            NSLog(@"download message content of %lld failure with error %@", messageUid, error);
        } downloadProgress:^(NSProgress *downloadProgress) {
            NSLog(@"总大小：%lld,当前大小:%lld",downloadProgress.totalUnitCount,downloadProgress.completedUnitCount);
        }];
    } else {
        return NO;
    }
    
    return YES;
}

- (BOOL)tryDownload:(NSString *)mediaPath
                uid:(long long)uid
          mediaType:(DownloadMediaType)mediaType
            success:(void(^)(long long uid, NSString *localPath))successBlock
              error:(void(^)(long long uid, int error_code))errorBlock {
    
    if (!uid) {
        NSLog(@"Error, try download message have invalid uid");
        errorBlock(0, -2);
        return NO;
    }
    
    if (!mediaPath.length) {
        NSLog(@"Error, try download message with id %lld, but it's not media message", uid);
        errorBlock(uid, -1);
        return NO;
    }
    
    FootChatMessage *msg = [[FootChatIMService sharedWFCIMService] getMessageByUid:uid];
    
    NSString *cacheDir;
    if(msg) {
        FootChatMediaMessagePayload *payload = (FootChatMediaMessagePayload *)[msg.content encode];
        cacheDir = [[FootChatConfigManager globalManager] cachePathOf:msg.conversation mediaType:payload.mediaType];
        
    } else {
        NSFileManager *fileManager = [NSFileManager defaultManager];
        BOOL isDir;
        NSError *error = nil;
        NSString *downloadDir = [NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject stringByAppendingString:@"/download"];
        if (![fileManager fileExistsAtPath:downloadDir isDirectory:&isDir]) {
            if(![fileManager createDirectoryAtPath:downloadDir withIntermediateDirectories:YES attributes:nil error:&error]) {
                errorBlock(uid, -1);
                NSLog(@"Error, create download folder error");
                return NO;
            }
            if (error) {
                errorBlock(uid, -1);
                NSLog(@"Error, create download folder error:%@", error);
                return NO;
            }
        }
        if (!isDir) {
            errorBlock(uid, -1);
            NSLog(@"Error, create download folder error");
            return NO;
        }
        cacheDir = downloadDir;
    }
    
    
    //通知UI开始显示下载动画
    [[NSNotificationCenter defaultCenter] postNotificationName:kMediaMessageStartDownloading object:@(uid)];
    
    
    if (self.downloadingMessages[mediaPath] != nil) {
        return NO;
    }
    
    NSString *savedPath = [cacheDir stringByAppendingPathComponent:[NSString stringWithFormat:@"media_%lld", uid]];
    switch (mediaType) {
        case DownloadMediaType_Image:
            savedPath = [NSString stringWithFormat:@"%@.jpg", savedPath];
            break;
        
        case DownloadMediaType_Voice:
            savedPath = [NSString stringWithFormat:@"%@.wav", savedPath];
            break;
            
        case DownloadMediaType_Video:
            savedPath = [NSString stringWithFormat:@"%@.mp4", savedPath];
            break;
            
        case DownloadMediaType_File:
            if(msg && [msg.content isKindOfClass:[FootChatFileMessageContent class]]) {
                FootChatFileMessageContent *fileContent = (FootChatFileMessageContent *)msg.content;
                savedPath = [cacheDir stringByAppendingPathComponent:fileContent.name];
            } else {
                savedPath = [cacheDir stringByAppendingPathComponent:[NSString stringWithFormat:@"file_%lld", uid]];
            }
            break;
        default:
            break;
    }
    savedPath = [FootChatUIKitUtilities getUnduplicatedPath:savedPath];
    
    NSFileManager *fileManager = [NSFileManager defaultManager];
    if ([fileManager fileExistsAtPath:savedPath]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            successBlock(uid, savedPath);
            [[NSNotificationCenter defaultCenter] postNotificationName:kMediaMessageDownloadFinished object:@(uid) userInfo:@{@"result":@(YES), @"localPath":savedPath}];
        });
        return NO;
    }
    
    [self.downloadingMessages setObject:@(uid) forKey:mediaPath];
    
    [self downloadFileWithURL:mediaPath parameters:nil savedPath:savedPath downloadSuccess:^(NSURLResponse *response, NSURL *filePath) {
        NSLog(@"download message content of %lld success", uid);
        dispatch_async(dispatch_get_main_queue(), ^{
            [[FootChatMediaMessageDownloader sharedDownloader].downloadingMessages removeObjectForKey:mediaPath];
            successBlock(uid, (filePath.path ?: filePath.absoluteString));
            [[NSNotificationCenter defaultCenter] postNotificationName:kMediaMessageDownloadFinished object:@(uid) userInfo:@{@"result":@(YES), @"localPath":(filePath.path ?: filePath.absoluteString)}];
        });
    } downloadFailure:^(NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [[FootChatMediaMessageDownloader sharedDownloader].downloadingMessages removeObjectForKey:mediaPath];
            errorBlock(uid, -1);
            [[NSNotificationCenter defaultCenter] postNotificationName:kMediaMessageDownloadFinished object:@(uid) userInfo:@{@"result":@(NO)}];
        });
        NSLog(@"download message content of %lld failure with error %@", uid, error);
    } downloadProgress:^(NSProgress *downloadProgress) {
        NSLog(@"总大小：%lld,当前大小:%lld",downloadProgress.totalUnitCount,downloadProgress.completedUnitCount);
    }];
    return YES;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}
@end
