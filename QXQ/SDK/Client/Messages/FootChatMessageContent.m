//
//  FootChatMessageContent.m
//  WFChatClient
//
//  Created by heavyrain on 2017/8/15.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatMessageContent.h"
#import "FootChatMediaMessageContent.h"
#import "Common.h"

@implementation FootChatMessagePayload
- (id)toJsonObj {
    NSMutableDictionary *dict = [[NSMutableDictionary alloc] init];
    dict[@"type"] = @(self.contentType);
    if(self.searchableContent.length) {
        dict[@"searchableContent"] = self.searchableContent;
    }
    if(self.pushContent.length) {
        dict[@"pushContent"] = self.pushContent;
    }
    
    if(self.pushData.length) {
        dict[@"pushData"] = self.pushData;
    }
    
    if(self.content.length) {
        dict[@"content"] = self.content;
    }
    
    if(self.binaryContent.length) {
        dict[@"binaryContent"] = [self.binaryContent base64EncodedStringWithOptions:NSDataBase64EncodingEndLineWithLineFeed];
    }
    
    if(self.localContent.length) {
        dict[@"localContent"] = self.localContent;
    }
    
    if(self.mentionedType) {
        dict[@"mentionedType"] = @(self.mentionedType);
    }
    
    if(self.mentionedTargets.count) {
        dict[@"mentionedTargets"] = self.mentionedTargets;
    }

    if(self.extra.length) {
        dict[@"extra"] = self.extra;
    }

    return dict;
}
@end

@implementation FootChatMediaMessagePayload
-(id)toJsonObj {
    NSMutableDictionary *dict = [super toJsonObj];
    dict[@"mediaType"] = @(self.mediaType);
    if(self.remoteMediaUrl.length) {
        dict[@"remoteMediaUrl"] = self.remoteMediaUrl;
    }
    if(self.localMediaPath.length) {
        dict[@"localMediaPath"] = self.localMediaPath;
    }
    return dict;
}
@end

@implementation FootChatMessageContent
+ (void)load {
    
}
- (FootChatMessagePayload *)encode {
    if([self isKindOfClass:[FootChatMediaMessageContent class]]) {
        FootChatMediaMessagePayload *payload = [[FootChatMediaMessagePayload alloc] init];
        FootChatMediaMessageContent *mediaContent = (FootChatMediaMessageContent *)self;
        payload.extra = self.extra;
        payload.contentType = [self.class getContentType];
        payload.localMediaPath = mediaContent.localPath;
        payload.remoteMediaUrl = mediaContent.remoteUrl;
        return payload;
    } else {
        FootChatMessagePayload *payload = [[FootChatMessagePayload alloc] init];
        payload.extra = self.extra;
        payload.contentType = [self.class getContentType];
        return payload;
    }
}
- (void)decode:(FootChatMessagePayload *)payload {
    self.extra = payload.extra;
}
+ (int)getContentType {
    return 0;
}
+ (int)getContentFlags {
    return 0;
}
- (NSString *)digest:(FootChatMessage *)message {
  return @"Unimplement digest function";
}

- (NSString *)getString:(NSDictionary *)dict ofKey:(NSString *)key {
    NSObject *obj = dict[key];
    if([obj isKindOfClass:NSString.class]) {
        return (NSString *)obj;
    }
    
    return nil;
}

- (NSArray *)getArray:(NSDictionary *)dict ofKey:(NSString *)key {
    NSObject *obj = dict[key];
    if([obj isKindOfClass:NSArray.class]) {
        return (NSArray *)obj;
    }

    return nil;
}

- (NSDictionary *)getDictionary:(NSDictionary *)dict ofKey:(NSString *)key {
    NSObject *obj = dict[key];
    if([obj isKindOfClass:NSDictionary.class]) {
        return (NSDictionary *)obj;
    }

    return nil;
}
@end
