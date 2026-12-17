//
//  FootChatRawMessageContent.m
//  WFChatClient
//
//  Created by heavyrain on 2017/8/16.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatRawMessageContent.h"
#import "FootChatIMService.h"
#import "Common.h"
#import <UIKit/UIKit.h>
#import "FootChatUtilities.h"


@implementation FootChatRawMessageContent
- (FootChatMessagePayload *)encode {
    if(self.payload.contentType == MESSAGE_CONTENT_TYPE_IMAGE && !self.payload.binaryContent.length) {
        if([self.payload isKindOfClass:[FootChatMediaMessagePayload class]]) {
            FootChatMediaMessagePayload *mediaPayload = (FootChatMediaMessagePayload *)self.payload;
            if(mediaPayload.localMediaPath.length) {
                UIImage *image = [UIImage imageWithContentsOfFile:mediaPayload.localMediaPath];
                if(image) {
                    UIImage *thumbnail = [FootChatUtilities generateThumbnail:image withWidth:120 withHeight:120];
                    self.payload.binaryContent = UIImageJPEGRepresentation(thumbnail, 0.45);
                }
            }
        }
    }
    return self.payload;
}

- (void)decode:(FootChatMessagePayload *)payload {
    self.payload = payload;
}

+ (int)getContentType {
    return MESSAGE_CONTENT_TYPE_UNKNOWN;
}

+ (int)getContentFlags {
    return FootChatPersistFlag_NOT_PERSIST;
}

+ (instancetype)contentOfPayload:(FootChatMessagePayload *)payload {
    if(!payload)
        return nil;
    
    FootChatRawMessageContent *raw = [[FootChatRawMessageContent alloc] init];
    raw.payload = payload;
    raw.extra = payload.extra;
    return raw;
}

- (NSString *)digest:(FootChatMessage *)message {
  return nil;
}

-(NSString *)localPath {
    return ((FootChatMediaMessagePayload *)self.payload).localMediaPath;
}

-(void)setLocalPath:(NSString *)localPath {
    ((FootChatMediaMessagePayload *)self.payload).localMediaPath = localPath;
}

-(NSString *)remoteUrl {
    return ((FootChatMediaMessagePayload *)self.payload).remoteMediaUrl;
}
- (void)setRemoteUrl:(NSString *)remoteUrl {
    ((FootChatMediaMessagePayload *)self.payload).remoteMediaUrl = remoteUrl;
}
@end
