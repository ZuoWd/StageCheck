//
//  FootChatCompositeMessageContent.m
//  WFChatClient
//
//  Created by Tom Lee on 2020/10/4.
//  Copyright © 2020 WildFireChat. All rights reserved.
//

#import "FootChatCompositeMessageContent.h"
#import "Common.h"
#import "FootChatIMService.h"
#import "FootChatMessage.h"
#import "FootChatUtilities.h"

// 只接受字符串；NSNull、数字等返回 nil（QXQ-IOS-1-17）。
static NSString *FootChatCompositeString(id value) {
    return [value isKindOfClass:NSString.class] ? value : nil;
}

// 2026-12-08 uid 是 19 位雪花 ID，超过 2^53。NSJSONSerialization 写 @(long long) 时会变成科学计数（2.1299430712291574e+18），
// 精度丢失，别的端按 uid 找不到原消息。先按字符串写入，序列化后去掉引号，输出纯数字（与 Mac compositeMessageContent.ts 一致）。
static NSData *FootChatCompositeJSONData(id object) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:object options:kNilOptions error:nil];
    if (!data) return nil;
    NSString *str = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (!str) return data;
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"\"uid\":\"([0-9]+)\"" options:0 error:nil];
    str = [re stringByReplacingMatchesInString:str options:0 range:NSMakeRange(0, str.length) withTemplate:@"\"uid\":$1"];
    return [str dataUsingEncoding:NSUTF8StringEncoding] ?: data;
}

@implementation FootChatCompositeMessageContent
- (FootChatMessagePayload *)encode {
    FootChatMediaMessagePayload *payload = (FootChatMediaMessagePayload *)[super encode];
    payload.content = self.title;

    NSMutableDictionary *dataDict = [NSMutableDictionary dictionary];
    NSMutableArray *arrays = [[NSMutableArray alloc] init];
    int size = 0;
    NSMutableArray *binArrays = nil;
    for (FootChatMessage *msg in self.messages) {
        NSMutableDictionary *msgDict = [NSMutableDictionary dictionary];
        if (msg.messageUid) {
            [msgDict setValue:[NSString stringWithFormat:@"%lld", msg.messageUid] forKey:@"uid"]; // 见 FootChatCompositeJSONData
        }
        [msgDict setValue:@(msg.conversation.type) forKey:@"type"];
        [msgDict setValue:msg.conversation.target forKey:@"target"];
        if (msg.conversation.line) {
            [msgDict setValue:@(msg.conversation.line) forKey:@"line"];
        }
        if (msg.fromUser) {
            [msgDict setValue:msg.fromUser forKey:@"from"];
        }
        if([msg.toUsers isKindOfClass:[NSArray class]]) {
            if (msg.toUsers.count) {
                [msgDict setValue:msg.toUsers forKey:@"tos"];
            }
        }
        if (msg.direction) {
            [msgDict setValue:@(msg.direction) forKey:@"direction"];
        }
        if (msg.status) {
            [msgDict setValue:@(msg.status) forKey:@"status"];
        }
        if (msg.serverTime) {
            [msgDict setValue:@(msg.serverTime) forKey:@"serverTime"];
        }
        if(msg.localExtra) {
            [msgDict setValue:msg.localExtra forKey:@"le"];
        }
        
        FootChatMessagePayload *msgPayload = [msg.content encode];
        if (msgPayload.contentType) {
            [msgDict setValue:@(msgPayload.contentType) forKey:@"ctype"];
        }
        if (msgPayload.searchableContent.length) {
            [msgDict setObject:msgPayload.searchableContent forKey:@"csc"];
            payload.searchableContent = [NSString stringWithFormat:@"%@%@ ", payload.searchableContent, msgPayload.searchableContent];   
        }
        if (msgPayload.pushContent.length) {
            [msgDict setObject:msgPayload.pushContent forKey:@"cpc"];
        }
        if (msgPayload.pushData.length) {
            [msgDict setObject:msgPayload.pushData forKey:@"cpd"];
        }
        if (msgPayload.content.length) {
            [msgDict setObject:msgPayload.content forKey:@"cc"];
        }
        if (msgPayload.binaryContent.length) {
            [msgDict setObject:[msgPayload.binaryContent base64EncodedStringWithOptions:NSDataBase64EncodingEndLineWithLineFeed] forKey:@"cbc"];
        }
        if (msgPayload.mentionedType) {
            [msgDict setObject:@(msgPayload.mentionedType) forKey:@"cmt"];
        }
        if (msgPayload.mentionedTargets.count) {
            [msgDict setObject:msgPayload.mentionedTargets forKey:@"cmts"];
        }
        if (msgPayload.extra.length) {
            [msgDict setObject:msgPayload.extra forKey:@"ce"];
        }
        if ([msgPayload isKindOfClass:FootChatMediaMessagePayload.class]) {
            FootChatMediaMessagePayload *mediaPayload = (FootChatMediaMessagePayload *)msgPayload;
            if (mediaPayload.mediaType) {
                [msgDict setObject:@(mediaPayload.mediaType) forKey:@"mt"];
            }
            if (mediaPayload.remoteMediaUrl) {
                [msgDict setObject:mediaPayload.remoteMediaUrl forKey:@"mru"];
            }
        }

        if (!binArrays) {
            NSData *msgData =  [NSJSONSerialization dataWithJSONObject:msgDict
                                                               options:kNilOptions
                                                                 error:nil];
            size += msgData.length;
            if (size > 20480 && arrays.count) {
                binArrays = [arrays copy];
            }
        }
        [arrays addObject:msgDict];
    }
    if (binArrays && !self.localPath.length) {
        [dataDict setObject:binArrays forKey:@"ms"];
        NSData *data = FootChatCompositeJSONData(@{@"ms":arrays});
        CFUUIDRef uuidObject = CFUUIDCreate(kCFAllocatorDefault);
        NSString *uuid = (NSString *)CFBridgingRelease(CFUUIDCreateString(kCFAllocatorDefault, uuidObject));
        CFRelease(uuidObject);
        
        NSString *path = [[FootChatUtilities getDocumentPathWithComponent:@"/COMPOSITE_MESSAGE"] stringByAppendingPathComponent:uuid];
        [data writeToFile:path atomically:YES];
        payload.localMediaPath = path;
        payload.mediaType = Media_Type_FILE;
    } else {
        if (binArrays) {
            [dataDict setObject:binArrays forKey:@"ms"];
        } else {
            [dataDict setObject:arrays forKey:@"ms"];
        }
    }
    
    if(self.remoteUrl.length) {
        payload.remoteMediaUrl = self.remoteUrl;
    }
    

    payload.binaryContent = FootChatCompositeJSONData(dataDict);

    return payload;
}

- (void)decode:(FootChatMessagePayload *)payload {
    [super decode:payload];
    self.title = payload.content;
    self.loaded = YES;
    if ([payload isKindOfClass:FootChatMediaMessagePayload.class]) {
        FootChatMediaMessagePayload *mediaPayload = (FootChatMediaMessagePayload *)payload;
        if (mediaPayload.localMediaPath.length) {
            NSData *data = [NSData dataWithContentsOfFile:[FootChatUtilities getSendBoxFilePath:mediaPayload.localMediaPath]];
            if(data) {
                payload.binaryContent = data;
            }
        } else if(mediaPayload.remoteMediaUrl.length) {
            self.loaded = NO;
        }
        self.localPath = mediaPayload.localMediaPath;
        self.remoteUrl = mediaPayload.remoteMediaUrl;
    }

    if (!payload.binaryContent) {
        return;
    }
    NSError *__error = nil;
    NSDictionary *dictionary = [NSJSONSerialization JSONObjectWithData:payload.binaryContent
                                                               options:kNilOptions
                                                                 error:&__error];
    
    NSMutableArray<FootChatMessage *> *messages = [[NSMutableArray alloc] init];
    if (!__error && [dictionary isKindOfClass:[NSDictionary class]] && [dictionary[@"ms"] isKindOfClass:[NSArray class]]) { // 2026-11-11 解析结果不是字典时不取 ms
        NSArray *arrays = (NSArray *)dictionary[@"ms"];
        for (NSDictionary *msgDict in arrays) {
            // 2026-11-11 子消息不是字典时跳过这一条，不影响其他子消息。
            if (![msgDict isKindOfClass:[NSDictionary class]]) continue;
            FootChatMessage *msg = [[FootChatMessage alloc] init];
            msg.messageUid = [msgDict[@"uid"] longLongValue];
            
            msg.conversation = [[FootChatConversation alloc] init];
            msg.conversation.type = [msgDict[@"type"] intValue];
            msg.conversation.target = msgDict[@"target"];
            msg.conversation.line = [msgDict[@"line"] intValue];
            
            msg.fromUser = msgDict[@"from"];
            msg.toUsers = msgDict[@"tos"];
            msg.direction = [msgDict[@"direction"] intValue];
            msg.status = [msgDict[@"status"] intValue];
            if([msgDict[@"serverTime"] isKindOfClass:NSDictionary.class]) {
                NSDictionary *timeDict = msgDict[@"serverTime"];
                long long high = [timeDict[@"high"] longLongValue];
                long long low = [timeDict[@"low"] longLongValue];
                msg.serverTime = (high << 32) + low;
            } else {
                msg.serverTime = [msgDict[@"serverTime"] longLongValue];
            }
            
            // 2026-12-03 Rustrak QXQ-IOS-1-17：别的端发来的字段可能是 JSON null（解析成 NSNull），
            // 原样赋给 NSString 属性，下次 encode 调 .length 时闪退。字符串字段只接受 NSString，数组只接受 NSArray。
            msg.localExtra = FootChatCompositeString(msgDict[@"le"]);

            FootChatMediaMessagePayload *payload = [[FootChatMediaMessagePayload alloc] init];
            payload.contentType = [msgDict[@"ctype"] intValue];
            payload.searchableContent = FootChatCompositeString(msgDict[@"csc"]);
            payload.pushContent = FootChatCompositeString(msgDict[@"cpc"]);
            payload.pushData = FootChatCompositeString(msgDict[@"cpd"]);
            payload.content = FootChatCompositeString(msgDict[@"cc"]);
            NSString *cbc = FootChatCompositeString(msgDict[@"cbc"]);
            if (cbc) {
                payload.binaryContent = [[NSData alloc] initWithBase64EncodedString:cbc options:NSDataBase64DecodingIgnoreUnknownCharacters];
            }

            payload.mentionedType = [msgDict[@"cmt"] intValue];
            payload.mentionedTargets = [msgDict[@"cmts"] isKindOfClass:NSArray.class] ? msgDict[@"cmts"] : nil;
            payload.extra = FootChatCompositeString(msgDict[@"ce"]);
            payload.mediaType = [msgDict[@"mt"] intValue];
            payload.remoteMediaUrl = FootChatCompositeString(msgDict[@"mru"]);
            
            msg.content = [[FootChatIMService sharedWFCIMService] messageContentFromPayload:payload];
            [messages addObject:msg];
        }
        self.messages = [messages copy];
    }
    
}

- (void)setLocalPath:(NSString *)localPath {
    [super setLocalPath:localPath];
    if (localPath.length) {
        if (!self.loaded) {
            [self decode:[self encode]];
        }
    }
    
}

+ (int)getContentType {
    return MESSAGE_CONTENT_TYPE_COMPOSITE_MESSAGE;
}

+ (int)getContentFlags {
    return FootChatPersistFlag_PERSIST_AND_COUNT;
}



+ (void)load {
    [[FootChatIMService sharedWFCIMService] registerMessageContent:self];
}

- (NSString *)digest:(FootChatMessage *)message {
    return [NSString stringWithFormat:@"[%@]:%@",([FootChatIMService.main isChinese]?@"聊天记录":@"Chat history"), self.title];
}
@end
