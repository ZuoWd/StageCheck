//
//  FootChatTextMessageContent.m
//  WFChatClient
//
//  Created by heavyrain on 2017/8/16.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatCardMessageContent.h"
#import "FootChatIMService.h"
#import "Common.h"


@implementation FootChatCardMessageContent
- (FootChatMessagePayload *)encode {
    FootChatMessagePayload *payload = [super encode];
    payload.content = self.targetId;

    NSMutableDictionary *dataDict = [NSMutableDictionary dictionary];
    if (self.name) {
        [dataDict setObject:self.name forKey:@"n"];
    }
    if (self.displayName) {
        [dataDict setObject:self.displayName forKey:@"d"];
    }
    
    if (self.portrait) {
        [dataDict setObject:self.portrait forKey:@"p"];
    }
    if (self.type) {
        [dataDict setObject:@(self.type) forKey:@"t"];
    }
    if(self.fromUser) {
        [dataDict setObject:self.fromUser forKey:@"f"];
    }
    if(self.targetId) {
        [dataDict setObject:self.targetId forKey:@"t"];
    }
    payload.binaryContent = [NSJSONSerialization dataWithJSONObject:dataDict
                                                            options:kNilOptions
                                                              error:nil];
    
    return payload;
}

- (void)decode:(FootChatMessagePayload *)payload {
    [super decode:payload];
    self.targetId = payload.content;
    if (!payload.binaryContent) {
        return;
    }
    NSError *__error = nil;
    NSDictionary *dictionary = [NSJSONSerialization JSONObjectWithData:payload.binaryContent
                                                               options:kNilOptions
                                                                 error:&__error];
    if (!__error && [dictionary isKindOfClass:[NSDictionary class]]) {
        self.name = dictionary[@"n"];
        self.displayName = dictionary[@"d"];
        self.portrait = dictionary[@"p"];
        self.type = [dictionary[@"t"] intValue];
        self.fromUser = dictionary[@"f"];
        if (dictionary[@"t"]) {
            self.targetId = dictionary[@"t"];
        }
    }
}

+ (int)getContentType {
    return MESSAGE_CONTENT_TYPE_CARD;
}

+ (int)getContentFlags {
    return FootChatPersistFlag_PERSIST_AND_COUNT;
}


+ (instancetype)cardWithTarget:(NSString *)targetId type:(FootChatCardType)type from:(NSString *)fromUser {
    FootChatCardMessageContent *content = [[FootChatCardMessageContent alloc] init];
    content.targetId = targetId;
    content.type = type;
    content.fromUser = fromUser;
    if (type == 0) {
        FootChatUserInfo *userInfo = [[FootChatUserStore sharedManager] getUserInfo:targetId];
        content.name = userInfo.name;
        content.displayName = (userInfo.alias.length > 0 ? userInfo.alias : userInfo.displayName);
        content.portrait = userInfo.portrait;
    } else if(type == 1) {
        FootChatGroupInfo *groupInfo = [[FootChatIMService sharedWFCIMService] getGroupInfo:targetId refresh:NO];
        content.name = groupInfo.name;
        content.displayName = groupInfo.name;
        content.portrait = groupInfo.portrait;
    } else if(type == 3) {
        FootChatChannelInfo *channelInfo = [[FootChatIMService sharedWFCIMService] getChannelInfo:targetId refresh:NO];
        content.name = channelInfo.name;
        content.displayName = channelInfo.name;
        content.portrait = channelInfo.portrait;
    }
    
    return content;
}

+ (void)load {
    [[FootChatIMService sharedWFCIMService] registerMessageContent:self];
}

- (NSString *)digest:(FootChatMessage *)message {
    NSString *card = ([FootChatIMService.main isChinese]?@"[名片]":@"[Business Card]");
    if (self.displayName.length) {
        return [NSString stringWithFormat:@"%@:%@",card, self.displayName];
    }
    return card;
}
@end
