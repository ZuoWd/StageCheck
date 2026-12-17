//
//  FootChatAnnouncementMessageContent.m
//  WUHOIBDK
//
//  Created by Ruby on 11/30/23.
//  Copyright © 2023 WildFireChat. All rights reserved.
//

#import "FootChatAnnouncementMessageContent.h"
#import "Common.h"
#import "FootChatIMService.h"

@implementation FootChatAnnouncementMessageContent

- (FootChatMessagePayload *)encode {
    FootChatMessagePayload *payload = [super encode];
    payload.searchableContent = self.text;
    payload.mentionedType = self.mentionedType;
    
    return payload;
}

- (void)decode:(FootChatMessagePayload *)payload {
    [super decode:payload];
    
    self.text = payload.searchableContent;
    self.mentionedType = payload.mentionedType;
}

+ (int)getContentType {
    return GROUP_ANNOUNCEMENT_MESSAGE;
}

+ (int)getContentFlags {
    return FootChatPersistFlag_PERSIST_AND_COUNT;
}

+ (instancetype)announcementWith:(NSString *)text {
    FootChatAnnouncementMessageContent *announcement = [[FootChatAnnouncementMessageContent alloc] init];
    announcement.text = text;
    return announcement;
}

+ (void)load {
    [[FootChatIMService sharedWFCIMService] registerMessageContent:self];
}

- (NSString *)digest:(FootChatMessage *)message {
    return ([FootChatIMService.main isChinese]?@"[公告]":@"[Announcement]");
}

@end
