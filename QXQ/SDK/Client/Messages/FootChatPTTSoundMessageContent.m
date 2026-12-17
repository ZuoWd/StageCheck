//
//  FootChatPTTSoundMessageContent.m
//  WFChatClient
//
//  Created by heavyrain on 2017/9/9.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatPTTSoundMessageContent.h"
#import "FootChatIMService.h"
#import "Common.h"
#import "wav_amr.h"

@implementation FootChatPTTSoundMessageContent
+ (instancetype)soundMessageContentForWav:(NSString *)wavPath
                       destinationAmrPath:(NSString *)amrPath
                                 duration:(long)duration {
    FootChatPTTSoundMessageContent *soundMsg = [[FootChatPTTSoundMessageContent alloc] init];
    soundMsg.duration = duration;
    encode_amr([wavPath UTF8String], [amrPath UTF8String]);
    
    soundMsg.localPath = amrPath;
    
    return soundMsg;
}

+ (instancetype)soundMessageContentForAmr:(NSString *)amrPath
                                 duration:(long)duration {
    FootChatPTTSoundMessageContent *soundMsg = [[FootChatPTTSoundMessageContent alloc] init];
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
    return [super encode];
}

- (void)decode:(FootChatMessagePayload *)payload {
    [super decode:payload];
}


+ (int)getContentType {
    return MESSAGE_CONTENT_TYPE_PTT_VOICE;
}

+ (int)getContentFlags {
    return FootChatPersistFlag_PERSIST_AND_COUNT;
}


+ (void)load {
    [[FootChatIMService sharedWFCIMService] registerMessageContent:self];
}

- (NSString *)digest:(FootChatMessage *)message {
    return [FootChatIMService.main isChinese]?@"[对讲语音]":@"[Intercom speech]";
}
@end
