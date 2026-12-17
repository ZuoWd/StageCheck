//
//  FootChatCheckInTaskList.m
//  WFChatClient
//
//  Created by wtb on 2026/5/8.
//  Copyright © 2026 WildFireChat. All rights reserved.
//

#import "FootChatCheckInTaskList.h"

@implementation FootChatCheckInTaskRecord

@end


@implementation FootChatCheckInWeekSummary

@end


@implementation FootChatCheckInTask

+ (NSDictionary *)mj_objectClassInArray {
    return @{@"signRecords" : [FootChatCheckInTaskRecord class]};
}

@end


@implementation FootChatCheckInTaskList

+ (NSDictionary *)mj_objectClassInArray {
    return @{@"tasks" : [FootChatCheckInTask class]};
}

@end
