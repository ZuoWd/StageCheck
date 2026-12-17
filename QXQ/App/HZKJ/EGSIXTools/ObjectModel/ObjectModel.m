//
//  ObjectModel.m
//  QXQ
//
//  Created by Loooooo on 10/10/23.
//

#import "ObjectModel.h"

@implementation ObjectModel

@end
@implementation AddAudioModel
@end
@implementation AddAudioJSON
@end

@implementation GroupExtraInfo
@end

@implementation WaitAcceptList

- (BOOL)isExpiredGroupInvitation {
    if (self.type != 1 || self.updateTime <= 0) {
        return NO;
    }

    // 服务端当前返回毫秒时间戳，同时兼容可能的秒级旧数据。
    NSTimeInterval timestamp = self.updateTime > 100000000000LL
        ? self.updateTime / 1000.0
        : self.updateTime;
    NSDate *invitedDate = [NSDate dateWithTimeIntervalSince1970:timestamp];
    NSDate *expirationDate = [[NSCalendar currentCalendar] dateByAddingUnit:NSCalendarUnitMonth
                                                                      value:1
                                                                     toDate:invitedDate
                                                                    options:0];
    return expirationDate && [[NSDate date] compare:expirationDate] != NSOrderedAscending;
}

@end

@implementation DeviceHistory
@end

@implementation MessageTopList
@end
@implementation MessageContent
@end

@implementation AvatarHistoryList
@end

