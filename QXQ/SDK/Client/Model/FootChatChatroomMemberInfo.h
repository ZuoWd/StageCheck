//
//  FootChatChatroomInfo.h
//  WFChatClient
//
//  Created by heavyrain lee on 2018/8/24.
//  Copyright © 2018 WildFireChat. All rights reserved.
//

#import <Foundation/Foundation.h>
#import "FootChatJsonSerializer.h"

@interface FootChatChatroomMemberInfo : FootChatJsonSerializer
@property(nonatomic, assign)int memberCount;
@property(nonatomic, strong)NSArray<NSString *> *members;
@end
