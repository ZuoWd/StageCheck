#import <Foundation/Foundation.h>

@class FootChatArticleAuthor;
@class FootChatArticleModel;
@class FootChatArticlePage;

NS_ASSUME_NONNULL_BEGIN

@protocol QXQCommunityService <NSObject>

- (void)communityArticlePublishPermission:(void (^)(BOOL canPublish))successBlock
                                    error:(void (^)(int errCode, NSString *message))errorBlock;
- (void)communityArticleAuthors:(void (^)(NSArray<FootChatArticleAuthor *> *members))successBlock
                          error:(void (^)(int errCode, NSString *message))errorBlock;
- (void)communityArticleList:(NSDictionary *)param
                     success:(void (^)(FootChatArticlePage *list))successBlock
                       error:(void (^)(int errCode, NSString *message))errorBlock;
- (void)communityArticleCreate:(NSDictionary *)param
                       success:(void (^)(void))successBlock
                         error:(void (^)(int errCode, NSString *message))errorBlock;
- (void)communityArticleUpdate:(NSDictionary *)param
                       success:(void (^)(void))successBlock
                         error:(void (^)(int errCode, NSString *message))errorBlock;
- (void)communityArticleDelete:(NSDictionary *)param
                       success:(void (^)(void))successBlock
                         error:(void (^)(int errCode, NSString *message))errorBlock;
- (void)communityArticleDetail:(NSDictionary *)param
                       success:(void (^)(FootChatArticleModel *articleDetail))successBlock
                         error:(void (^)(int errCode, NSString *message))errorBlock;
- (void)generateUploadFile:(NSString *)fileName
                   success:(void (^)(NSString *uploadUrl, NSString *requestUrl))successBlock
                     error:(void (^)(int errCode, NSString *message))errorBlock;
- (void)uploadData:(NSData *)data
               url:(NSString *)url
         remoteUrl:(NSString *)remoteUrl
           success:(void (^)(NSString *remoteUrl))successBlock
          progress:(nullable void (^)(long uploaded, long total))progressBlock
              fail:(void (^)(int errorCode))errorBlock;

@end

@interface QXQCommunityEnvironment : NSObject

+ (void)setService:(id<QXQCommunityService>)service;
+ (nullable id<QXQCommunityService>)service;

@end

NS_ASSUME_NONNULL_END
