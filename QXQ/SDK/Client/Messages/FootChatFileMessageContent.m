//
//  FootChatSoundMessageContent.m
//  WFChatClient
//
//  Created by heavyrain on 2017/9/9.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatFileMessageContent.h"
#import "FootChatUtilities.h"
#import "FootChatIMService.h"
#import "Common.h"
#import "FootChatJSONHelper.h"

//需要兼容android发送的文件，android发送文件Name以"[文件] "开头
//const static NSString *FILE_NAME_PREFIX = @"[文件] ";
@implementation FootChatFileMessageContent
+ (instancetype)fileMessageContentFromPath:(NSString *)filePath {
    FootChatFileMessageContent *fileMsg = [[FootChatFileMessageContent alloc] init];
    fileMsg.localPath = filePath;
    fileMsg.name = [filePath lastPathComponent];
    NSDictionary *fileAttributes = [[NSFileManager defaultManager] attributesOfItemAtPath:filePath error:nil];
    fileMsg.size = [fileAttributes fileSize];

    return fileMsg;
}

- (FootChatMessagePayload *)encode {
    FootChatMediaMessagePayload *payload = (FootChatMediaMessagePayload *)[super encode];
    payload.searchableContent = self.name;
    payload.content = [NSString stringWithFormat:@"%ld", (long)self.size];
    payload.mediaType = Media_Type_FILE;
    
    payload.remoteMediaUrl = self.remoteUrl;
    payload.localMediaPath = self.localPath;
    return payload;
}

- (void)decode:(FootChatMessagePayload *)payload {
    [super decode:payload];
    if ([payload isKindOfClass:[FootChatMediaMessagePayload class]]) {
        FootChatMediaMessagePayload *mediaPayload = (FootChatMediaMessagePayload *)payload;
        self.remoteUrl = mediaPayload.remoteMediaUrl;
        self.localPath = mediaPayload.localMediaPath;
        
        // 2026-11-11 extra 不是 JSON 时 jsonObjectFromString 返回字符串，不能当字典用。
        id extraObject = [FootChatJSONHelper jsonObjectFromString:mediaPayload.extra];
        NSDictionary *extraDic = [extraObject isKindOfClass:[NSDictionary class]] ? extraObject : nil;
        if (mediaPayload.searchableContent && mediaPayload.searchableContent.length > 0) {
            self.name = mediaPayload.searchableContent;
        } else {
            if (extraDic[@"name"]) {
                self.name = extraDic[@"name"];
            }
        }
        if([self.name rangeOfString:([FootChatIMService.main isChinese]?@"[文件] ":@"[File] ")].location == 0) {
            self.name = [self.name substringFromIndex:([FootChatIMService.main isChinese]?@"[文件] ":@"[File] ").length];
        }
        if (mediaPayload.content && mediaPayload.content.length > 0) {
            self.size = [mediaPayload.content integerValue];
        } else {
            if (extraDic[@"size"]) {
                self.size = [extraDic[@"size"] integerValue];
            }
        }
    }
}


+ (int)getContentType {
    return MESSAGE_CONTENT_TYPE_FILE;
}

+ (int)getContentFlags {
    return FootChatPersistFlag_PERSIST_AND_COUNT;
}


+ (void)load {
    [[FootChatIMService sharedWFCIMService] registerMessageContent:self];
}

- (NSString *)digest:(FootChatMessage *)message {
    return [NSString stringWithFormat:@"%@%@",([FootChatIMService.main isChinese]?@"[文件]":@"[File]"), self.name];
}
@end
