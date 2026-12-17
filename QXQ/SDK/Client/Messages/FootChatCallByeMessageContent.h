//
//  FootChatCallByeMessageContent.h
//  Chat86AVEngineKit
//
//  Created by heavyrain on 17/9/27.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import <WFChatClient/WFCChatClient.h>
@interface FootChatCallByeMessageContent : FootChatMessageContent
@property(nonatomic, strong)NSString *callId;
@property(nonatomic, assign)int/*WFAVCallEndReason*/ endReason;
@property(nonatomic, assign)long long inviteMsgUid;
@end
