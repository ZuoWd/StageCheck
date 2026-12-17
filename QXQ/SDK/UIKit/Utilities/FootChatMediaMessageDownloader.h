//
//  MediaMessageDownloader.h
//  WUHOIBDK
//
//  Created by heavyrain lee on 2018/8/29.
//  Copyright © 2018 WildFireChat. All rights reserved.
//

#import <Foundation/Foundation.h>

#define kMediaMessageStartDownloading @"kMediaMessageStartDownloading"
#define kMediaMessageDownloadingProgress @"kMediaMessageDownloadingProgress"
#define kMediaMessageDownloadFinished @"kMediaMessageDownloadFinished"

typedef NS_ENUM(NSInteger, DownloadMediaType) {
    DownloadMediaType_Image,
    DownloadMediaType_Voice,
    DownloadMediaType_Video,
    DownloadMediaType_File,
};

@class FootChatMessage;
@class FootChatConversation;

@interface FootChatMediaMessageDownloader : NSObject
+ (instancetype)sharedDownloader;

/*
 * @return YES 正在下载； NO 无法下载
 */
- (BOOL)tryDownload:(FootChatMessage *)msg
            success:(void(^)(long long messageUid, NSString *localPath))successBlock
              error:(void(^)(long long messageUid, int error_code))errorBlock;


/*
* @return YES 正在下载； NO 无法下载。朋友圈会使用这个方法
*/
- (BOOL)tryDownload:(NSString *)mediaPath
                uid:(long long)uid
          mediaType:(DownloadMediaType)mediaType
            success:(void(^)(long long messageUid, NSString *localPath))successBlock
              error:(void(^)(long long messageUid, int error_code))errorBlock;

#pragma mark - 本地媒体索引（remoteUrl → 本机文件）
// 同一个远程文件（自己发的、下载过的、转发出去的）在本机只保留一份，转发/多端回推后
// 新消息 localPath 为空时，按 remoteUrl 找到已有文件直接用，不再重新下载。
// 最多 1000 条，按最近使用淘汰；路径存相对沙盒的形式，App 升级后容器路径变化仍能找到。

/// 登记 remoteUrl 对应的本机文件。文件不存在、参数为空、阅后即焚会话时忽略。
- (void)registerLocalPath:(NSString *)localPath
             forRemoteUrl:(NSString *)remoteUrl
             conversation:(FootChatConversation *)conversation;

/// 查 remoteUrl 对应的本机文件；文件已不存在会顺手删掉该条并返回 nil。
- (NSString *)cachedLocalPathForRemoteUrl:(NSString *)remoteUrl;

/// 该地址正在下载时返回发起下载那条消息的 messageUid，否则 0。
/// 正在下载时 tryDownload 返回 NO 且不会回调；调用方可等 kMediaMessageDownloadFinished（object 为这个 uid）。
- (long long)downloadingMessageUidForRemoteUrl:(NSString *)remoteUrl;

/// 文件是以前下载出错时存下的错误页（很小，内容以 '<' 或 '{' 开头）就删掉并返回 YES。
/// 只用于视频/图片/语音这类二进制媒体，不要用于文件消息。
- (BOOL)discardIfErrorPageFileAtPath:(NSString *)path;
@end
