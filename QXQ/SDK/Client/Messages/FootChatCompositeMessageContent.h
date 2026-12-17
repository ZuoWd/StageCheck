//
//  FootChatCompositeMessageContent.h
//  WFChatClient
//
//  Created by Tom Lee on 2020/10/4.
//  Copyright © 2020 WildFireChat. All rights reserved.
//

#import "FootChatMediaMessageContent.h"
@class FootChatMessage;

NS_ASSUME_NONNULL_BEGIN

@interface FootChatCompositeMessageContent : FootChatMediaMessageContent
@property (nonatomic, strong)NSString *title;
@property (nonatomic, strong)NSArray<FootChatMessage *> *messages;
@property(nonatomic, assign)BOOL loaded;
@end

NS_ASSUME_NONNULL_END
