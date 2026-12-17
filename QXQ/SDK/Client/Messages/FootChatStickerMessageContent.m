//
//  FootChatImageMessageContent.m
//  WFChatClient
//
//  Created by heavyrain on 2017/9/2.
//  Copyright © 2024 wildfire chat. All rights reserved.
//

#import "FootChatStickerMessageContent.h"
#import "FootChatNetworkService.h"
#import "FootChatIMService.h"
#import "FootChatUtilities.h"
#import "Common.h"


@implementation FootChatStickerMessageContent
+ (instancetype)contentFrom:(NSString *)stickerPath {
    FootChatStickerMessageContent *content = [[FootChatStickerMessageContent alloc] init];
    content.localPath = stickerPath;
    content.size = [UIImage imageWithContentsOfFile:stickerPath].size;
    return content;
}

- (FootChatMessagePayload *)encode {
    FootChatMediaMessagePayload *payload = (FootChatMediaMessagePayload *)[super encode];
    payload.searchableContent = ([FootChatIMService.main isChinese]?@"[动态表情]":@"[Dynamic expression]");
    payload.mediaType = Media_Type_STICKER;
    payload.remoteMediaUrl = self.remoteUrl;
    payload.localMediaPath = self.localPath;
    
    NSMutableDictionary *dataDict = [NSMutableDictionary dictionary];
    [dataDict setObject:@(self.size.width) forKey:@"x"];
    [dataDict setObject:@(self.size.height) forKey:@"y"];
    
    payload.binaryContent = [NSJSONSerialization dataWithJSONObject:dataDict
                                                            options:kNilOptions
                                                              error:nil];
    
    return payload;
}

- (void)decode:(FootChatMessagePayload *)payload {
    [super decode:payload];
    if ([payload isKindOfClass:[FootChatMediaMessagePayload class]]) {
        FootChatMediaMessagePayload *mediaPayload = (FootChatMediaMessagePayload *)payload;
        self.remoteUrl = mediaPayload.remoteMediaUrl;
        self.localPath = mediaPayload.localMediaPath;
    }
    
    NSError *__error = nil;
    if (payload.binaryContent) {
        NSDictionary *dictionary = [NSJSONSerialization JSONObjectWithData:payload.binaryContent
                                                                   options:kNilOptions
                                                                     error:&__error];
        if (!__error && [dictionary isKindOfClass:[NSDictionary class]]) {
            self.size = CGSizeMake([dictionary[@"x"] floatValue], [dictionary[@"y"] floatValue]);
        }
    }
}

+ (int)getContentType {
    return MESSAGE_CONTENT_TYPE_STICKER;
}

+ (int)getContentFlags {
    return FootChatPersistFlag_PERSIST_AND_COUNT;
}




+ (void)load {
    [[FootChatIMService sharedWFCIMService] registerMessageContent:self];
}

- (NSString *)digest:(FootChatMessage *)message {
    return ([FootChatIMService.main isChinese]?@"[动态表情]":@"[Dynamic expression]");
}
@end
