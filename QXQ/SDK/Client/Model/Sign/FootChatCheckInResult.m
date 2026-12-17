//
//  FootChatCheckInResult.m
//  WFChatClient
//
//  Created by wtb on 2026/5/8.
//  Copyright © 2026 WildFireChat. All rights reserved.
//

#import "FootChatCheckInResult.h"

@implementation FootChatCheckInAward

@end


@implementation FootChatCheckInResult

+ (NSDictionary *)mj_objectClassInArray {
    return @{@"awards" : [FootChatCheckInAward class]};
}

@end
