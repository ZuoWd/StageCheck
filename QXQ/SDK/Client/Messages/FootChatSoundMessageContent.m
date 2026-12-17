//
//  FootChatSoundMessageContent.m
//  WFChatClient
//
//  Created by heavyrain on 2017/9/9.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatSoundMessageContent.h"
#import "FootChatUtilities.h"
#import "wav_amr.h"
#import "FootChatIMService.h"
#import "Common.h"

@implementation FootChatSoundMessageContent
+ (instancetype)soundMessageContentForWav:(NSString *)wavPath
                       destinationAmrPath:(NSString *)amrPath
                                 duration:(long)duration {
    FootChatSoundMessageContent *soundMsg = [[FootChatSoundMessageContent alloc] init];
    soundMsg.duration = duration;
    encode_amr([wavPath UTF8String], [amrPath UTF8String]);
    
    soundMsg.localPath = amrPath;
    
    return soundMsg;
}

+ (instancetype)soundMessageContentForAmr:(NSString *)amrPath
                                 duration:(long)duration {
    FootChatSoundMessageContent *soundMsg = [[FootChatSoundMessageContent alloc] init];
    soundMsg.duration = duration;
    soundMsg.localPath = amrPath;
    
    return soundMsg;
}

- (NSData *)getWavData {
    if (!self.localPath) {
        return nil;
    } else {
        return [[FootChatIMService sharedWFCIMService] getWavData:self.localPath];
    }
}

- (FootChatMessagePayload *)encode {
    FootChatMediaMessagePayload *payload = (FootChatMediaMessagePayload *)[super encode];
    payload.searchableContent = ([FootChatIMService.main isChinese]?@"[声音]":@"[Audio]");
    payload.mediaType = Media_Type_VOICE;
    NSMutableDictionary *dict = [[NSMutableDictionary alloc] init];
    [dict setObject:@(_duration) forKey:@"duration"];
    payload.content = [[NSString alloc] initWithData:[NSJSONSerialization dataWithJSONObject:dict options:kNilOptions error:nil] encoding:NSUTF8StringEncoding];
    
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
        
        if (payload.content) {
            NSError *__error = nil;
            NSDictionary *dictionary = [NSJSONSerialization JSONObjectWithData:[payload.content dataUsingEncoding:NSUTF8StringEncoding]
                                                                       options:kNilOptions
                                                                         error:&__error];
            if (!__error && [dictionary isKindOfClass:[NSDictionary class]]) {
                self.duration = [dictionary[@"duration"] longValue];
            }
        }

    }
}


+ (int)getContentType {
    return MESSAGE_CONTENT_TYPE_SOUND;
}

+ (int)getContentFlags {
    return FootChatPersistFlag_PERSIST_AND_COUNT;
}


+ (void)load {
    [[FootChatIMService sharedWFCIMService] registerMessageContent:self];
}

- (NSString *)digest:(FootChatMessage *)message {
    return ([FootChatIMService.main isChinese]?@"[声音]":@"[Audio]");
}
@end
