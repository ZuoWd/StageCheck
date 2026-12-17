//
//  FootChatUnknownMessageContent.m
//  WFChatClient
//
//  Created by heavyrain on 2017/8/16.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatUnknownMessageContent.h"
#import "FootChatIMService.h"
#import "Common.h"


@implementation FootChatUnknownMessageContent
- (FootChatMessagePayload *)encode {
    return self.orignalPayload;
}

- (void)decode:(FootChatMessagePayload *)payload {
    self.orignalType = payload.contentType;
    self.orignalPayload = payload;
}

+ (int)getContentType {
    return MESSAGE_CONTENT_TYPE_UNKNOWN;
}

+ (int)getContentFlags {
    return FootChatPersistFlag_PERSIST;
}



- (NSString *)digest:(FootChatMessage *)message {
    BOOL isChinese = [FootChatIMService.main isChinese];
    return [NSString stringWithFormat:@"%@(%ld)",(isChinese?@"未知类型消息":@"Unknown type message"), self.orignalType];
}
@end
