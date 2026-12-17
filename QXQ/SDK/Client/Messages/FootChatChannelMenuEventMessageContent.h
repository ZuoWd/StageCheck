//
//  FootChatChannelMenuEventMessageContent.h
//  WFChatClient
//
//  Created by heavyrain on 2017/8/16.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatMessageContent.h"

@class FootChatChannelMenu;
@interface FootChatChannelMenuEventMessageContent : FootChatMessageContent
@property (nonatomic, strong)FootChatChannelMenu *menu;
@end
