//
//  WFChatClient.h
//  WFChatClient
//
//  Created by heavyrain on 2017/11/5.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import <UIKit/UIKit.h>

//! Project version number for WFChatClient.
FOUNDATION_EXPORT double WFChatClientVersionNumber;

//! Project version string for WFChatClient.
FOUNDATION_EXPORT const unsigned char WFChatClientVersionString[];

// In this header, you should import all the public headers of your framework using statements like #import <WFChatClient/PublicHeader.h>


#import <WFChatClient/FootChatIMService.h>
#import <WFChatClient/FootChatNetworkService.h>
#import <WFChatClient/Common.h>
#import <WFChatClient/FootChatProtocol.h>
#import <WFChatClient/FootChatJsonSerializer.h>
#import <WFChatClient/FootChatMessage.h>
#import <WFChatClient/FootChatMessageContent.h>
#import <WFChatClient/FootChatAddGroupeMemberNotificationContent.h>
#import <WFChatClient/FootChatCreateGroupNotificationContent.h>
#import <WFChatClient/FootChatDismissGroupNotificationContent.h>
#import <WFChatClient/FootChatImageMessageContent.h>
#import <WFChatClient/FootChatKickoffGroupMemberNotificationContent.h>
#import <WFChatClient/FootChatMediaMessageContent.h>
#import <WFChatClient/FootChatNotificationMessageContent.h>
#import <WFChatClient/FootChatTipNotificationMessageContent.h>
#import <WFChatClient/FootChatQuitGroupNotificationContent.h>
#import <WFChatClient/FootChatSoundMessageContent.h>
#import <WFChatClient/FootChatPTTSoundMessageContent.h>
#import <WFChatClient/FootChatFileMessageContent.h>
#import <WFChatClient/FootChatTextMessageContent.h>
#import <WFChatClient/FootChatPTextMessageContent.h>
#import <WFChatClient/FootChatUnknownMessageContent.h>
#import <WFChatClient/FootChatChangeGroupNameNotificationContent.h>
#import <WFChatClient/FootChatChangeGroupPortraitNotificationContent.h>
#import <WFChatClient/FootChatModifyGroupAliasNotificationContent.h>
#import <WFChatClient/FootChatTransferGroupOwnerNotificationContent.h>
#import <WFChatClient/FootChatStickerMessageContent.h>
#import <WFChatClient/FootChatLocationMessageContent.h>
#import <WFChatClient/FootChatCallStartMessageContent.h>
#import <WFChatClient/FootChatCallAddParticipantMessageContent.h>
#import <WFChatClient/FootChatCallByeMessageContent.h>
#import <WFChatClient/FootChatTypingMessageContent.h>
#import <WFChatClient/FootChatRecallMessageContent.h>
#import <WFChatClient/FootChatVideoMessageContent.h>
#import <WFChatClient/FootChatFriendAddedMessageContent.h>
#import <WFChatClient/FootChatFriendGreetingMessageContent.h>
#import <WFChatClient/FootChatGroupPrivateChatNotificationContent.h>
#import <WFChatClient/FootChatGroupJoinTypeNotificationContent.h>
#import <WFChatClient/FootChatGroupSetManagerNotificationContent.h>
#import <WFChatClient/FootChatGroupMemberMuteNotificationContent.h>
#import <WFChatClient/FootChatGroupMemberAllowNotificationContent.h>
#import <WFChatClient/FootChatDeleteMessageContent.h>
#import <WFChatClient/FootChatGroupMuteNotificationContent.h>
#import <WFChatClient/FootChatPCLoginRequestMessageContent.h>
#import <WFChatClient/FootChatCardMessageContent.h>
#import <WFChatClient/FootChatThingsDataContent.h>
#import <WFChatClient/FootChatThingsLostEventContent.h>
#import <WFChatClient/FootChatConferenceInviteMessageContent.h>
#import <WFChatClient/FootChatCompositeMessageContent.h>
#import <WFChatClient/FootChatLinkMessageContent.h>
#import <WFChatClient/FootChatChannelMenu.h>
#import <WFChatClient/FootChatKickoffGroupMemberVisibleNotificationContent.h>
#import <WFChatClient/FootChatQuitGroupVisibleNotificationContent.h>
#import <WFChatClient/FootChatModifyGroupMemberExtraNotificationContent.h>
#import <WFChatClient/FootChatModifyGroupExtraNotificationContent.h>
#import <WFChatClient/FootChatChannelMenuEventMessageContent.h>
#import <WFChatClient/FootChatStartSecretChatMessageContent.h>
#import <WFChatClient/FootChatEnterChannelChatMessageContent.h>
#import <WFChatClient/FootChatLeaveChannelChatMessageContent.h>
#import <WFChatClient/FootChatJoinCallRequestMessageContent.h>
#import <WFChatClient/FootChatGroupSettingsNotificationContent.h>
#import <WFChatClient/FootChatMultiCallOngoingMessageContent.h>
#import <WFChatClient/FootChatRichNotificationMessageContent.h>
#import <WFChatClient/FootChatArticlesMessageContent.h>
#import <WFChatClient/FootChatRawMessageContent.h>
#import <WFChatClient/FootChatConversation.h>
#import <WFChatClient/FootChatConversationInfo.h>
#import <WFChatClient/FootChatConversationSearchInfo.h>
#import <WFChatClient/FootChatGroupSearchInfo.h>
#import <WFChatClient/FootChatFriendRequest.h>
#import <WFChatClient/FootChatFriend.h>
#import <WFChatClient/FootChatGroupInfo.h>
#import <WFChatClient/FootChatGroupMember.h>
#import <WFChatClient/FootChatUserInfo.h>
#import <WFChatClient/FootChatChatroomInfo.h>
#import <WFChatClient/FootChatUnreadCount.h>
#import <WFChatClient/FootChatUtilities.h>
#import <WFChatClient/FootChatPCOnlineInfo.h>
#import <WFChatClient/FootChatDeliveryReport.h>
#import <WFChatClient/FootChatReadReport.h>
#import <WFChatClient/FootChatFileRecord.h>
#import <WFChatClient/FootChatQuoteInfo.h>
#import <WFChatClient/FootChatUserOnlineState.h>
#import <WFChatClient/FootChatSecretChatInfo.h>
#import <WFChatClient/FootChatEnums.h>
#import <WFChatClient/FootChatAnnouncementMessageContent.h>

#import <WFChatClient/MJExtension.h>
#import <WFChatClient/FootChatUserProfileExtra.h>
#import <WFChatClient/FootChatJSONHelper.h>
#import <WFChatClient/FootChatUserStore.h>
#import <WFChatClient/FootChatContactTagModel.h>
#import <WFChatClient/FootChatArticleModel.h>
#import <WFChatClient/FootChatArticleAuthor.h>
#import <WFChatClient/FootChatCheckInResult.h>
#import <WFChatClient/FootChatCheckInRepairResult.h>
#import <WFChatClient/FootChatCheckInTaskList.h>
#import <WFChatClient/FootChatCheckInHistoryPage.h>
#import <WFChatClient/FootChatCheckInPointsPage.h>



