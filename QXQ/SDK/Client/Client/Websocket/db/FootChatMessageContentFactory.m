//
//  FootChatMessageContentFactory.m
//  WFChatClient
//
//  Created by wtb on 2025/9/2.
//  Copyright © 2025 WildFireChat. All rights reserved.
//

#import "FootChatMessageContentFactory.h"
#import "FootChatMessageContent.h"
#import "FootChatTextMessageContent.h"
#import "FootChatImageMessageContent.h"
#import "FootChatUnknownMessageContent.h"

#import "FootChatTextMessageContent.h"
#import "FootChatImageMessageContent.h"
#import "FootChatVideoMessageContent.h"
#import "FootChatFileMessageContent.h"
#import "FootChatLocationMessageContent.h"
#import "FootChatUnknownMessageContent.h"
#import "Common.h"

@implementation FootChatMessageContentFactory

//适配野火的返回
+ (FootChatMessageContent *)messageContentFromJSONString:(NSString *)jsonString {
    if (!jsonString || jsonString.length == 0) {
        return nil;
    }
    
    NSData *data = [jsonString dataUsingEncoding:NSUTF8StringEncoding];
    NSError *error = nil;
    NSDictionary *dict = [NSJSONSerialization JSONObjectWithData:data options:0 error:&error];
    if (error || !dict) {
        NSLog(@"Failed to parse JSON payload: %@", error);
        return nil;
    }
    
    NSInteger type = [dict[@"type"] integerValue];
    FootChatMessageContent *content = nil;
    
    // 构建 FootChatMessagePayload
    FootChatMessagePayload *payload;

    // 根据 type 创建对应子类
    switch (type) {
        //文本消息
        case MESSAGE_CONTENT_TYPE_TEXT:
            payload = [[FootChatMessagePayload alloc] init];
            content = [[FootChatTextMessageContent alloc] init];
            break;
            
        //语音消息
        case MESSAGE_CONTENT_TYPE_SOUND:
            break;
            
        //图片消息
        case MESSAGE_CONTENT_TYPE_IMAGE:
            content = [[FootChatImageMessageContent alloc] init];
            payload = [[FootChatMediaMessagePayload alloc] init];
            ((FootChatMediaMessagePayload *)payload).remoteMediaUrl = dict[@"remoteMediaUrl"];
            ((FootChatMediaMessagePayload *)payload).localMediaPath = dict[@"localMediaPath"];
            ((FootChatMediaMessagePayload *)payload).mediaType = [dict[@"mediaType"] intValue];
            break;
        
        //位置消息
        case MESSAGE_CONTENT_TYPE_LOCATION:
            content = [[FootChatLocationMessageContent alloc] init];
            break;
           
        //文件消息
        case MESSAGE_CONTENT_TYPE_FILE:
            content = [[FootChatFileMessageContent alloc] init];
            break;
        
        //视频消息
        case MESSAGE_CONTENT_TYPE_VIDEO:
            content = [[FootChatVideoMessageContent alloc] init];
            payload = [[FootChatMediaMessagePayload alloc] init];
            ((FootChatMediaMessagePayload *)payload).remoteMediaUrl = dict[@"remoteMediaUrl"];
            ((FootChatMediaMessagePayload *)payload).localMediaPath = dict[@"localMediaPath"];
            ((FootChatMediaMessagePayload *)payload).mediaType = [dict[@"mediaType"] intValue];
            break;

            //动态表情消息
        case MESSAGE_CONTENT_TYPE_STICKER:
//            content = [[FootChatStickerMessageContent alloc] init];
            break;
            
            //链接消息
        case MESSAGE_CONTENT_TYPE_LINK:
            break;
            
            //存储不计数文本消息
        case MESSAGE_CONTENT_TYPE_P_TEXT:
            break;

            //名片消息
        case MESSAGE_CONTENT_TYPE_CARD:
//            content = [[FootChatCardMessageContent alloc] init];
            break;
           
            //组合消息
        case MESSAGE_CONTENT_TYPE_COMPOSITE_MESSAGE:
//            content = [[FootChatCompositeMessageContent alloc] init];
            break;
            
            //富通知消息
        case MESSAGE_CONTENT_TYPE_RICH_NOTIFICATION:
//            content = [[FootChatRichNotificationMessageContent alloc] init];
            break;
            
            //文章消息
        case MESSAGE_CONTENT_TYPE_ARTICLES:
//            content = [[FootChatArticlesMessageContent alloc] init];
            break;
        default:
            content = [[FootChatUnknownMessageContent alloc] init];
            break;
    }
    
    payload.contentType = (int)type;
    payload.searchableContent = dict[@"searchableContent"];
    payload.content = dict[@"content"];

    payload.extra = dict[@"extra"];
    payload.pushContent = dict[@"pushContent"];
    
    // 调用 decode 方法让子类解析自己的字段
    if ([content respondsToSelector:@selector(decode:)]) {
        [content decode:payload];
    }
    
    return content;
}

@end
