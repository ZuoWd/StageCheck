//
//  FootChatClientService.h
//  WFChatClient
//
//  Created by wtb on 2025/8/14.
//  Copyright © 2025 WildFireChat. All rights reserved.
//

#import <Foundation/Foundation.h>
@class FootChatSocketService;

NS_ASSUME_NONNULL_BEGIN

@interface FootChatClientService : NSObject
+ (instancetype)sharedFootChatService;
// 由宿主在启动、切换环境时设置；消息发送与上传地址申请共用，不内置正式域名兜底。
@property (atomic, copy, nullable) NSString *appServerAddress;

//@property(nonatomic, weak) id<FootChatSocketMessageDelegate> receiveMessageDelegate; // 透传给 NetworkService

// 发送
- (void)sendPrivateText:(NSString *)text to:(NSString *)userId;
- (void)sendGroupText:(NSString *)text toGroup:(NSString *)groupId;


//通知发送
- (void)sendNotifyMessage:(NSDictionary *)params
                  success:(void(^)(NSDictionary *responseDict))successBlock
                  failure:(void(^)(NSError *error))errorBlock;


//消息发送
- (void)postRequestWithPath:(NSString *)path
                       data:(NSDictionary *)data
                    success:(void(^)(NSDictionary *responseDict))successBlock
                    failure:(void(^)(NSError *error))errorBlock;

- (void)uploadFile:(NSString *)fileName
              data:(NSData *)data
          mimeType:(NSString *)mimeType
           success:(void(^)(NSString *remoteUrl))successBlock
          progress:(void(^)(long uploaded, long total))progressBlock
              fail:(void(^)(int error_code, NSString *message))errorBlock;

/// 2026-11-11 从本地文件直接上传（不整份读进内存），用于大视频/大文件。
- (void)uploadFile:(NSString *)fileName
   filePath:(NSString *)filePath
   mimeType:(NSString *)mimeType
    success:(void(^)(NSString *remoteUrl))successBlock
   progress:(void(^)(long uploaded, long total))progressBlock
       fail:(void(^)(int error_code, NSString *message))errorBlock;
@end

NS_ASSUME_NONNULL_END
