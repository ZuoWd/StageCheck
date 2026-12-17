//
//  MessageListViewController.m
//  WFChat UIKit
//
//  Created by WF Chat on 2017/8/31.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatMessageListVC.h"
#import <AVFoundation/AVFoundation.h>
#import "FootChatImagePreviewViewController.h"

#import "FootChatImageCell.h"
#import "FootChatTextCell.h"
#import "FootChatVoiceCell.h"
#import "FootChatLocationCell.h"
#import "FootChatFileCell.h"
#import "FootChatInformationCell.h"
#import "FootChatCallSummaryCell.h"
#import "FootChatStickerCell.h"
#import "FootChatVideoCell.h"
#import "FootChatMessageCell.h"
#import "FootChatRecallCell.h"
#import "FootChatCardCell.h"
#import "FootChatCompositeCell.h"
#import "FootChatLinkCell.h"
#import "FootChatRichNotificationCell.h"
#import "FootChatBrowserVC.h"
#import <WFChatClient/WFCChatClient.h>
#import "WDCARChatInputBar.h"

#import "UIView+Toast.h"

#import "WDCARLocationViewController.h"
#import "WDCARLocationPoint.h"

#import "FootChatBrowserVC.h"

#import "MBProgressHUD.h"
#import "FootChatMediaMessageDownloader.h"

#import "FCNUOEYForwardVC.h"

#import <WFChatClient/WFCChatClient.h>

#import "FootChatConfigManager.h"
#import "FootChatSeletedUserVC.h"

#import "FootChatReceiptVC.h"

#import <WFChatUIKit/UIColor+YH.h>
#import "FootChatConversationSearchTableVC.h"


#import "FootChatGroupInfoVC.h"
// #import "FootChatChannelProfileVC.h"  // removed: channel feature

// #import "FootChatQuoteVC.h"  // removed: unused by main app
#import "FootChatCompositeMessageVC.h"

#import "FootChatFavoriteItem.h"

#import "FootChatUIKitUtilities.h"

// #import "FootChatMultiCallOngoingCell.h"  // removed: voip feature
// #import "FootChatMultiCallOngoingExpendedCell.h"  // removed: voip feature
#import "FootChatArticlesCell.h"
#import "FootChatImage.h"


#import "MWPhotoBrowser.h"

static BOOL FootChatMergeOutgoingMediaEcho(FootChatMessageModel *model, FootChatMessage *incomingMessage) {
    BOOL isOutgoingMedia = model.message.direction == MessageDirection_Send &&
        ([model.message.content isKindOfClass:FootChatImageMessageContent.class] ||
         [model.message.content isKindOfClass:FootChatVideoMessageContent.class]);
    if (!isOutgoingMedia || ![model.message.content isKindOfClass:FootChatMediaMessageContent.class] ||
        ![incomingMessage.content isKindOfClass:FootChatMediaMessageContent.class]) {
        return NO;
    }

    FootChatMediaMessageContent *localContent = (FootChatMediaMessageContent *)model.message.content;
    FootChatMediaMessageContent *remoteContent = (FootChatMediaMessageContent *)incomingMessage.content;
    if (remoteContent.remoteUrl.length > 0) {
        localContent.remoteUrl = remoteContent.remoteUrl;
        // 自己发出的媒体：本机原文件登记到索引，转发/回推后的新消息直接复用，不再下载
        [[FootChatMediaMessageDownloader sharedDownloader] registerLocalPath:localContent.localPath
                                                                forRemoteUrl:localContent.remoteUrl
                                                                conversation:model.message.conversation];
    }
    if (remoteContent.extra.length > 0) {
        localContent.extra = remoteContent.extra;
    }
    if (incomingMessage.localExtra.length > 0) {
        model.message.localExtra = incomingMessage.localExtra;
    }
    if (incomingMessage.messageUid != 0) {
        model.message.messageUid = incomingMessage.messageUid;
    }
    model.message.status = incomingMessage.status;
    return YES;
}

@interface FootChatMessageListVC () <UITextFieldDelegate, UICollectionViewDelegateFlowLayout, UICollectionViewDataSource, UICollectionViewDelegate, UINavigationControllerDelegate, FootChatMessageCellDelegate, AVAudioPlayerDelegate, WDCARChatInputBarDelegate, UIGestureRecognizerDelegate, MWPhotoBrowserDelegate>  // FootChatMultiCallOngoingExpendedCellDelegate removed: voip

@property (nonatomic, strong)NSMutableArray<FootChatMessageModel *> *modelList;

@property (nonatomic, strong)NSMutableArray<FootChatMessage *> *mentionedMsgs;

@property (nonatomic, strong)NSMutableDictionary<NSNumber *, Class> *cellContentDict;

@property(nonatomic) AVAudioPlayer *player;
@property(nonatomic) NSTimer *playTimer;

@property(nonatomic, assign)long playingMessageId;
@property(nonatomic, assign)BOOL loadingMore;
@property(nonatomic, assign)BOOL hasMoreOld;

@property(nonatomic, strong)FootChatUserInfo *targetUser;
@property(nonatomic, strong)FootChatGroupInfo *targetGroup;
@property(nonatomic, strong)FootChatChannelInfo *targetChannel;
@property(nonatomic, strong)FootChatChatroomInfo *targetChatroom;
@property(nonatomic, strong)FootChatSecretChatInfo *secretChatInfo;

@property(nonatomic, strong)WDCARChatInputBar *chatInputBar;
@property (strong, nonatomic) UICollectionView *collectionView;

@property (strong, nonatomic)NSArray<FootChatMessage *> *imageMsgs;

@property (strong, nonatomic)NSString *orignalDraft;

@property (nonatomic, strong)id<UIGestureRecognizerDelegate> scrollBackDelegate;

@property (nonatomic, strong)UIView *backgroundView;

@property (nonatomic, assign)BOOL showAlias;

@property (nonatomic, strong)FootChatMessageCellBase *cell4Menu;
@property (nonatomic, assign)BOOL firstAppear;

@property (nonatomic, assign)BOOL hasNewMessage;
@property (nonatomic, assign)BOOL loadingNew;

@property (nonatomic, strong)UICollectionReusableView *headerView;
@property (nonatomic, strong)UICollectionReusableView *footerView;
@property (nonatomic, strong)UIActivityIndicatorView *headerActivityView;
@property (nonatomic, strong)UIActivityIndicatorView *footerActivityView;

@property (nonatomic, strong)NSTimer *showTypingTimer;

@property (nonatomic, assign)BOOL isShowingKeyboard;

@property (nonatomic, strong)NSMutableDictionary<NSString *, NSNumber *> *deliveryDict;
@property (nonatomic, strong)NSMutableDictionary<NSString *, NSNumber *> *readDict;
@property (nonatomic, strong)NSMutableSet<NSNumber *> *nMsgSet;

@property (nonatomic, strong)UIView *multiSelectPanel;

@property (nonatomic, assign)long firstUnreadMessageId;
@property (nonatomic, assign)int unreadMessageCount;

@property (nonatomic, strong)UIButton *tzboeuUnreadButton;
@property (nonatomic, strong)UIButton *mentionedButton;
@property (nonatomic, strong)UIButton *newMsgTipButton;

@property (nonatomic, assign)int64_t lastUid;

// voip properties removed: ongoingCallDict, ongoingCallTableView, focusedOngoingCellIndex, checkOngoingCallTimer

@property (nonatomic, assign)BOOL isAtButtom;

@property (nonatomic, strong)NSMutableDictionary<NSString*, NSDictionary*> *typingDict;
@end

@implementation FootChatMessageListVC

- (void)viewDidLoad {
    [super viewDidLoad];
    // 2026-11-22 上次没处理完（App 被杀）的多选图片/视频占位消息标为发送失败，必须在加载消息之前
    [[QXQMediaSendQueue sharedQueue] markStalePlaceholdersFailed];
    
    [self removeControllerStackIfNeed];
    self.isAtButtom = YES;
    self.cellContentDict = [[NSMutableDictionary alloc] init];
    self.typingDict = [[NSMutableDictionary alloc] init];
    [self initializedSubViews];
    self.firstAppear = YES;
    self.hasMoreOld = YES;
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onResetKeyboard:)];
    [self.collectionView addGestureRecognizer:tap];
    
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onReceiveMessages:) name:kReceiveMessages object:nil];
    
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onRecallMessages:) name:kRecallMessages object:nil];
    
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onDeleteMessages:) name:kDeleteMessages object:nil];
    
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onMessageDelivered:) name:kMessageDelivered object:nil];
    
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onMessageReaded:) name:kMessageReaded object:nil];
    
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onSendingMessage:) name:kSendingMessageStatusUpdated object:nil];
    
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onMessageListChanged:) name:kMessageListChanged object:nil];
    
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onMessageUpdated:) name:kMessageUpdated object:nil];
    
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onMenuHidden:) name:UIMenuControllerDidHideMenuNotification object:nil];

    // voip: onCallStateChanged removed
    
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onSettingUpdated:) name:kSettingUpdated object:nil];
    
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(updateTitle) name:kUserOnlineStateUpdated object:nil];
    
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onSecretChatStateChanged:) name:kSecretChatStateUpdated object:nil];
    
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onSecretMessageStartBurning:) name:kSecretMessageStartBurning object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onSecretMessageBurned:) name:kSecretMessageBurned object:nil];
    
    
    self.chatInputBar = [[WDCARChatInputBar alloc] initWithSuperView:self.backgroundView conversation:self.conversation delegate:self];
    
    __weak typeof(self)ws = self;
    if(self.conversation.type == Single_Type) {
        FootChatUserInfo *userInfo = [[FootChatIMService sharedWFCIMService] getUserInfo:self.conversation.target refresh:YES];
        self.targetUser = userInfo;
    } else if(self.conversation.type == Group_Type) {
        FootChatGroupInfo *groupInfo = [[FootChatIMService sharedWFCIMService] getGroupInfo:self.conversation.target refresh:YES];
        self.targetGroup = groupInfo;
    } else if (self.conversation.type == Channel_Type) {
        FootChatChannelInfo *channelInfo = [[FootChatIMService sharedWFCIMService] getChannelInfo:self.conversation.target refresh:YES];
        self.targetChannel = channelInfo;
    } else if(self.conversation.type == Chatroom_Type) {
        
        [[FootChatIMService sharedWFCIMService] getChatroomInfo:self.conversation.target upateDt:ws.targetChatroom.updateDt success:^(FootChatChatroomInfo *chatroomInfo) {
            ws.targetChatroom = chatroomInfo;
        } error:^(int error_code) {
            
        }];
    } else if(self.conversation.type == SecretChat_Type) {
        self.secretChatInfo = [[FootChatIMService sharedWFCIMService] getSecretChatInfo:self.conversation.target];
    }
    
    if(self.conversation.type == Single_Type || self.conversation.type == SecretChat_Type) {
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onUserInfoUpdated:) name:kUserInfoUpdated object:nil];
    } else if(self.conversation.type == Group_Type) {
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onGroupInfoUpdated:) name:kGroupInfoUpdated object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onGroupMemberUpdated:) name:kGroupMemberUpdated object:nil];
    } else if(self.conversation.type == Channel_Type) {
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onChannelInfoUpdated:) name:kChannelInfoUpdated object:nil];
    }
    
    [self setupNavigationItem];
    
    self.orignalDraft = [[FootChatIMService sharedWFCIMService] getConversationInfo:self.conversation].draft;
    
    if (self.conversation.type == Chatroom_Type) {
        NSString *joinedChatroomId = [[FootChatIMService sharedWFCIMService] getJoinedChatroomId];

        if(![ws.conversation.target isEqualToString:joinedChatroomId]) {
            __block MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:ws.view animated:YES];
            hud.label.text = @"进入聊天室...";
            [hud showAnimated:YES];
            
            [[FootChatIMService sharedWFCIMService] joinChatroom:ws.conversation.target success:^{
                NSLog(@"join chatroom successs");
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    [ws sendChatroomWelcomeMessage];
                });
                [hud hideAnimated:YES];
            } error:^(int error_code) {
                NSLog(@"join chatroom error");
                hud.mode = MBProgressHUDModeText;
                hud.label.text = @"进入聊天室失败";
                //            hud.offset = CGPointMake(0.f, MBProgressMaxOffset);
                [hud hideAnimated:YES afterDelay:1.f];
                hud.completionBlock = ^{
                    [ws.navigationController popViewControllerAnimated:YES];
                };
            }];
        } else {
            [[FootChatIMService sharedWFCIMService] joinChatroom:ws.conversation.target success:^{
               //需要拉取历史消息
                [ws loadMoreMessage:YES completion:nil];
            } error:^(int error_code) {
                
            }];
        }
    }
    if(self.conversation.type == Channel_Type) {
        FootChatEnterChannelChatMessageContent *enterContent = [[FootChatEnterChannelChatMessageContent alloc] init];
        [[FootChatIMService sharedWFCIMService] send:self.conversation content:enterContent success:nil error:nil];
    }
    
    FootChatConversationInfo *info = [[FootChatIMService sharedWFCIMService] getConversationInfo:self.conversation];
    self.chatInputBar.draft = info.draft;
    
    if (self.conversation.type == Group_Type) {
        dispatch_async(dispatch_get_main_queue(), ^{
            NSArray<FootChatGroupMember *> *groupMembers = [[FootChatGroupStore sharedManager] getGroupMembers:self.conversation.target];
            NSMutableArray *memberIds = [[NSMutableArray alloc] init];
            for (FootChatGroupMember *member in groupMembers) {
                [memberIds addObject:member.memberId];
            }
            [[FootChatUserStore sharedManager] getUserInfos:memberIds inGroup:self.conversation.target];
        });
    }
    
    if (self.multiSelecting) {
        self.multiSelectPanel.hidden = NO;
    }
    
    self.nMsgSet = [[NSMutableSet alloc] init];
    if(self.conversation.type == Single_Type || self.conversation.type == Group_Type || self.conversation.type == SecretChat_Type) {
        if([[FootChatIMService sharedWFCIMService] isEnableUserOnlineState]) {
            BOOL isFriend = false;
            if(self.conversation.type == Single_Type) {
                isFriend = [[FootChatIMService sharedWFCIMService] isMyFriend:self.conversation.target];
            } else if(self.conversation.type == SecretChat_Type) {
                isFriend = [[FootChatIMService sharedWFCIMService] isMyFriend:self.secretChatInfo.userId];
            }
            
            if(!isFriend) { //如果不是好友才需要watch他的在线状态
                [self updateTitle];
            }
        }
    }
    
    
    [self reloadMessageList];
}

- (void)onUserInfoUpdated:(NSNotification *)notification {
    NSArray<FootChatUserInfo *> *userInfoList = notification.userInfo[@"userInfoList"];
    for (FootChatUserInfo *userInfo in userInfoList) {
        if ([self.conversation.target isEqualToString:userInfo.userId]) {
            self.targetUser = userInfo;
            break;
        }
    }
}

- (void)onGroupInfoUpdated:(NSNotification *)notification {
    NSArray<FootChatGroupInfo *> *groupInfoList = notification.userInfo[@"groupInfoList"];
    for (FootChatGroupInfo *groupInfo in groupInfoList) {
        if ([self.conversation.target isEqualToString:groupInfo.target]) {
            self.targetGroup = groupInfo;
            break;
        }
    }
}

- (void)onGroupMemberUpdated:(NSNotification *)notification {
    if ([self.conversation.target isEqualToString:notification.object]) {
        self.targetGroup = self.targetGroup;
    }
}

- (void)onChannelInfoUpdated:(NSNotification *)notification {
    NSArray<FootChatChannelInfo *> *channelInfoList = notification.userInfo[@"channelInfoList"];
    for (FootChatChannelInfo *channelInfo in channelInfoList) {
        if ([self.conversation.target isEqualToString:channelInfo.channelId]) {
            self.targetChannel = channelInfo;
            break;
        }
    }
}



- (void)removeControllerStackIfNeed {
    //highlightMessageId will be positive if the VC pushed from search VC
    if (self.highlightMessageId > 0) {
        if (self.navigationController.viewControllers.count < 3) {
            return;
        }
        NSMutableArray *controllers = [self.navigationController.viewControllers mutableCopy];
        BOOL foundParent = NO;
        NSMutableArray *tobeDeleteVCs = [[NSMutableArray alloc] init];
        for (int i = (int)controllers.count - 2; i >=0; i--) {
            UIViewController *controller = controllers[i];
            [tobeDeleteVCs addObject:controller];
        }
        
        if (foundParent) {
            [controllers removeObjectsInArray:tobeDeleteVCs];
            self.navigationController.viewControllers = [controllers copy];
        }
    }
}

- (void)setupNavigationItem {
    if (self.multiSelecting) {
        self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithImage:[FootChatImage imageNamed:@"search"] style:UIBarButtonItemStyleDone target:self action:@selector(onSearchBarBtn:)];
        self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:WFCString(@"Cancel") style:UIBarButtonItemStyleDone target:self action:@selector(onMultiSelectCancel:)];
    } else {
        if(self.conversation.type == Single_Type) {
            self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithImage:[FootChatImage imageNamed:@"nav_chat_single"] style:UIBarButtonItemStyleDone target:self action:@selector(onRightBarBtn:)];
        } else if(self.conversation.type == Group_Type) {
            self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithImage:[FootChatImage imageNamed:@"nav_chat_group"] style:UIBarButtonItemStyleDone target:self action:@selector(onRightBarBtn:)];
        } else if(self.conversation.type == Channel_Type) {
            self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithImage:[FootChatImage imageNamed:@"nav_chat_channel"] style:UIBarButtonItemStyleDone target:self action:@selector(onRightBarBtn:)];
        } else if(self.conversation.type == SecretChat_Type) {
            self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithImage:[FootChatImage imageNamed:@"nav_chat_single"] style:UIBarButtonItemStyleDone target:self action:@selector(onRightBarBtn:)];
        }
        if(self.presented) {
            self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"关闭" style:UIBarButtonItemStyleDone target:self action:@selector(onCloseBtn:)];
        } else {
            self.navigationItem.leftBarButtonItem = nil;
        }
    }
    self.navigationItem.backBarButtonItem = [[UIBarButtonItem alloc] init];
}

- (void)onMultiSelectCancel:(id)sender {
    self.multiSelecting = !self.multiSelecting;
}

- (void)setLoadingMore:(BOOL)loadingMore {
    _loadingMore = loadingMore;
    if (_loadingMore) {
        [self.headerActivityView startAnimating];
    } else {
        [self.headerActivityView stopAnimating];
    }
}

- (UIActivityIndicatorView *)headerActivityView {
    if (!_headerActivityView) {
        _headerActivityView = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleGray];
    }
    return _headerActivityView;
}

- (UIActivityIndicatorView *)footerActivityView {
    if (!_footerActivityView) {
        _footerActivityView = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleGray];
    }
    return _footerActivityView;
}

- (void)setLoadingNew:(BOOL)loadingNew {
    _loadingNew = loadingNew;
    if (loadingNew) {
        [self.footerActivityView startAnimating];
    } else {
        [self.footerActivityView stopAnimating];
    }
}

- (void)setHasNewMessage:(BOOL)hasNewMessage {
    _hasNewMessage = hasNewMessage;
    UICollectionViewFlowLayout *_customFlowLayout = (UICollectionViewFlowLayout*)self.collectionView.collectionViewLayout;
    if (hasNewMessage) {
        _customFlowLayout.footerReferenceSize = CGSizeMake(320.0f, 20.0f);
    } else {
        _customFlowLayout.footerReferenceSize = CGSizeZero;
    }
}

- (void)loadRemoteHistoryMessages:(void (^ __nullable)(BOOL more))completion {
    __weak typeof(self) weakSelf = self;
    if(!self.lastUid) {
        self.lastUid = self.modelList.lastObject.message.messageUid;
    }
    for (FootChatMessageModel *model in self.modelList) {
        if (model.message.messageUid > 0 && model.message.messageUid < self.lastUid) {
            self.lastUid = model.message.messageUid;
        }
    }
    [[FootChatIMService sharedWFCIMService] getRemoteMessages:weakSelf.conversation before:self.lastUid count:10 contentTypes:nil success:^(NSArray<FootChatMessage *> *messages) {
        NSMutableArray *reversedMsgs = [[NSMutableArray alloc] init];
        for (FootChatMessage *msg in messages) {
            [reversedMsgs insertObject:msg atIndex:0];
            if (msg.messageUid > 0 && msg.messageUid < self.lastUid) {
                self.lastUid = msg.messageUid;
            }
        }
        
        if (!reversedMsgs.count) {
            weakSelf.hasMoreOld = NO;
        } else {
            [weakSelf appendMessages:reversedMsgs newMessage:NO highlightId:0 forceButtom:NO];
        }
        weakSelf.loadingMore = NO;
        if (completion) {
            completion(messages.count > 0);
        }
    } error:^(int error_code) {
        dispatch_async(dispatch_get_main_queue(), ^{
            weakSelf.hasMoreOld = NO;
            weakSelf.loadingMore = NO;
        });
    }];
}

- (void)loadMoreMessage:(BOOL)isHistory completion:(void (^ __nullable)(BOOL more))completion {
    __weak typeof(self) weakSelf = self;
    if (isHistory) {
        if (self.loadingMore) {
            return;
        }
        self.loadingMore = YES;
        long lastIndex = 0;
        if (weakSelf.modelList.count) {
            lastIndex = [weakSelf.modelList firstObject].message.messageId;
        }
        
        [[FootChatIMService sharedWFCIMService] getMessagesV2:weakSelf.conversation contentTypes:nil from:lastIndex count:10 withUser:self.privateChatUser  success:^(NSArray<FootChatMessage *> *messageList) {
            if(messageList.count) {
                [weakSelf appendMessages:messageList newMessage:NO highlightId:0 forceButtom:NO];
                weakSelf.loadingMore = NO;
                if (completion) {
                    completion(messageList.count > 0);
                }
            } else {
                [weakSelf loadRemoteHistoryMessages:completion];
            }
        } error:^(int error_code) {
            weakSelf.loadingMore = NO;
        }];
    } else {
        if (weakSelf.loadingNew || !weakSelf.hasNewMessage) {
            return;
        }
        weakSelf.loadingNew = YES;
        
        // 2026-11-11 原来同样把 messageId 当 serverTime 传入，永远取不到更新的消息，定位后往下滑接不上。
 // 改为按列表最后一条的"时间 + messageId"往后取 10 条（结果已是旧到新）。
        FootChatMessage *qxqLast = [self.modelList lastObject].message;
        long long qxqCursorTime = qxqLast.serverTime;
        long long qxqCursorId = qxqLast.messageId;
 
        dispatch_async(dispatch_get_global_queue(0, DISPATCH_QUEUE_PRIORITY_DEFAULT), ^{
     NSArray *messageList = qxqLast ? [[FootChatIMService sharedWFCIMService] qxq_getMessages:weakSelf.conversation cursorTime:qxqCursorTime cursorMessageId:qxqCursorId older:NO includeCursor:NO limit:10 withUser:weakSelf.privateChatUser] : @[];
     BOOL qxqNoMore = messageList.count < 10;
     NSMutableArray *mutableMessages = [messageList mutableCopy];
     dispatch_async(dispatch_get_main_queue(), ^{
         if (qxqNoMore) {
      weakSelf.hasNewMessage = NO;
         }
                [weakSelf appendMessages:mutableMessages newMessage:YES highlightId:0 forceButtom:NO];
                weakSelf.loadingNew = NO;
                if (completion) {
                    completion(messageList.count > 0);
                }
            });
        });
    }
}
- (void)sendChatroomWelcomeMessage {
    if(!self.silentJoinChatroom) {
        FootChatTipNotificationContent *tip = [[FootChatTipNotificationContent alloc] init];
        FootChatUserInfo *userInfo = [[FootChatUserStore sharedManager] getUserInfo:[FootChatNetworkService sharedInstance].userId];
        tip.tip = [NSString stringWithFormat:WFCString(@"WelcomeJoinChatroomHint"), userInfo.displayName];
        [self sendMessage:tip];
    }
}

- (void)sendChatroomLeaveMessage {
    __block FootChatConversation *strongConv = self.conversation;
    if(!self.silentJoinChatroom) {
        dispatch_async(dispatch_get_main_queue(), ^{
            FootChatTipNotificationContent *tip = [[FootChatTipNotificationContent alloc] init];
            FootChatUserInfo *userInfo = [[FootChatUserStore sharedManager] getUserInfo:[FootChatNetworkService sharedInstance].userId];
            tip.tip = [NSString stringWithFormat:WFCString(@"LeaveChatroomHint"), userInfo.displayName];
            
            [[FootChatIMService sharedWFCIMService] send:strongConv content:tip success:^(long long messageUid, long long timestamp) {
                [[FootChatIMService sharedWFCIMService] quitChatroom:strongConv.target success:nil error:nil];
            } error:^(int error_code) {
                [[FootChatIMService sharedWFCIMService] quitChatroom:strongConv.target success:nil error:nil];
            }];
        });
    } else {
        dispatch_async(dispatch_get_main_queue(), ^{
            [[FootChatIMService sharedWFCIMService] quitChatroom:strongConv.target success:nil error:nil];
        });
    }
    
}
- (void)onCloseBtn:(id)sender {
    [self.navigationController dismissViewControllerAnimated:YES completion:nil];
}

- (void)onLeftBtnPressed:(id)sender {
    [self.navigationController popViewControllerAnimated:YES];
}

- (void)didMoveToParentViewController:(UIViewController*)parent
{
    [super didMoveToParentViewController:parent];
    if(!parent){
        [self leftMessageVC];
    }
}

- (void)leftMessageVC {
    if (self.conversation.type == Chatroom_Type && !self.keepInChatroom) {
        [self sendChatroomLeaveMessage];
    }
    if(self.conversation.type == Channel_Type) {
        FootChatLeaveChannelChatMessageContent *leaveContent = [[FootChatLeaveChannelChatMessageContent alloc] init];
        [[FootChatIMService sharedWFCIMService] send:self.conversation content:leaveContent success:nil error:nil];
    }
    
    if(self.conversation.type == Single_Type || self.conversation.type == Group_Type || self.conversation.type == SecretChat_Type) {
        if([[FootChatIMService sharedWFCIMService] isEnableUserOnlineState]) {
            BOOL isFriend = false;
            if(self.conversation.type == Single_Type) {
                isFriend = [[FootChatIMService sharedWFCIMService] isMyFriend:self.conversation.target];
            } else if(self.conversation.type == SecretChat_Type) {
                isFriend = [[FootChatIMService sharedWFCIMService] isMyFriend:self.secretChatInfo.userId];
            }
        }
    }
    
    // voip: checkOngoingCallTimer removed
}

- (void)onRightBarBtn:(UIBarButtonItem *)sender {
}

- (void)onSearchBarBtn:(id)sender {
    if (self.multiSelecting) {
        for (FootChatMessageModel *model in self.modelList) {
            if (model.selected && ![self.selectedMessageIds containsObject:@(model.message.messageId)]) {
                [self.selectedMessageIds addObject:@(model.message.messageId)];
            }
        }
        
        FootChatConversationSearchTableVC *mvc = [[FootChatConversationSearchTableVC alloc] init];
        mvc.conversation = self.conversation;
        mvc.hidesBottomBarWhenPushed = YES;
        mvc.messageSelecting = YES;
        mvc.selectedMessageIds = self.selectedMessageIds;
        [self.navigationController pushViewController:mvc animated:YES];
    }
}

- (void)updateTitle {
    if(self.conversation.type == Single_Type || self.conversation.type == SecretChat_Type) {
        if(self.targetUser.alias.length) {
            self.title = self.targetUser.alias;
        } else if(self.targetUser.displayName.length == 0) {
            self.title = @"用户";
        } else {
            self.title = self.targetUser.displayName;
        }
        /*
         int Platform_UNSET = 0;
         int Platform_iOS = 1;
         int Platform_Android = 2;
         int Platform_Windows = 3;
         int Platform_OSX = 4;
         int Platform_WEB = 5;
         int Platform_WX = 6;
         int Platform_LINUX = 7;
         int Platform_iPad = 8;
         int Platform_APad = 9;
         */
        if([[FootChatIMService sharedWFCIMService] isEnableUserOnlineState]) {
            NSString *userId = self.conversation.target;
            if(self.conversation.type == SecretChat_Type) {
                userId = self.secretChatInfo.userId;
            }
            FootChatUserOnlineState *onlineState = [[FootChatIMService sharedWFCIMService] getUserOnlineState:userId];
            if([onlineState.clientStates count]) {
                int pcState = -1;
                int mobileState = -1;
                int webState = -1;
                int wxState = -1;
                int padState = -1;
                BOOL hasOnline = NO;
                BOOL hasMobileSession = NO;
                long long mobileLastSeen = 0;
                for (FootChatClientState *cs in onlineState.clientStates) {
                    if(cs.platform >= 1 && cs.platform <= 9 && cs.state == 0) {
                        hasOnline = YES;
                    }
                    
                    if(cs.platform == 1 || cs.platform == 2) {
                        mobileState = cs.state;
                        if(cs.state == 1) {
                            hasMobileSession = YES;
                            if(mobileLastSeen < cs.lastSeen) {
                                mobileLastSeen = cs.lastSeen;
                            }
                        }
                    } else if(cs.platform == 3 || cs.platform == 4 || cs.platform == 7) {
                        pcState = cs.state;
                    } else if(cs.platform == 5) {
                        webState = cs.state;
                    } else if(cs.platform == 6) {
                        wxState = cs.state;
                    } else if(cs.platform == 8 || cs.platform == 9) {
                        padState = cs.state;
                    }
                }
                
                if(hasOnline) {
                    //0，未设置，1 忙碌，2 离开（主动设置），3 离开（长时间不操作），4 隐身，其它可以自主扩展。
                    if(onlineState.customState.state == 0) {
                        if(pcState == 0) {
                            self.title = [NSString stringWithFormat:@"%@(%@)", self.title, @"电脑在线"];
                        } else if(padState == 0) {
                            self.title = [NSString stringWithFormat:@"%@(%@)", self.title, @"平板在线"];
                        } else if(webState == 0) {
                            self.title = [NSString stringWithFormat:@"%@(%@)", self.title, @"网页在线"];
                        } else if(wxState == 0) {
                            self.title = [NSString stringWithFormat:@"%@(%@)", self.title, @"小程序在线"];
                        } else if(mobileState == 0) {
                            self.title = [NSString stringWithFormat:@"%@(%@)", self.title, @"手机在线"];
                        }
                    } else if(onlineState.customState.state == 1) {
                        self.title = [NSString stringWithFormat:@"%@(%@)", self.title, @"忙碌"];
                    } else if(onlineState.customState.state == 2 || onlineState.customState.state == 3) {
                        self.title = [NSString stringWithFormat:@"%@(%@)", self.title, @"离开"];
                    } else {
                        //其它情况需要客户自己开发。。。
                    }
                    
                } else if(hasMobileSession && mobileLastSeen) {
                    long long duration = [[[NSDate alloc] init] timeIntervalSince1970] - (mobileLastSeen/1000);
                    int days = (int)(duration / 86400);
                    if(days) {
                        self.title = [NSString stringWithFormat:@"%@(%d天前手机在线)", self.title, days];
                    } else {
                        int hours = (int)(duration/3600);
                        if(hours) {
                            self.title = [NSString stringWithFormat:@"%@(%d小时前手机在线)", self.title, hours];
                        } else {
                            int mins = (int)(duration/60);
                            if(mins) {
                                self.title = [NSString stringWithFormat:@"%@(%d分钟前手机在线)", self.title, mins];
                            } else {
                                self.title = [NSString stringWithFormat:@"%@(不久前手机在线)", self.title];
                            }
                            
                        }
                    }
                    
                }
            }
        }
        self.navigationItem.backBarButtonItem.title = self.title;
    } else if(self.conversation.type == Group_Type) {
        if(self.targetGroup.displayName.length == 0) {
            self.title = @"群聊";
            self.navigationItem.backBarButtonItem.title = @"信息";
        } else {
            self.title = [NSString stringWithFormat:@"%@(%d)", self.targetGroup.displayName, (int)self.targetGroup.memberCount];
            self.navigationItem.backBarButtonItem.title = self.targetGroup.displayName;
        }
    } else if(self.conversation.type == Channel_Type) {
        if(self.targetChannel.name.length == 0) {
            self.title = @"频道";
            self.navigationItem.backBarButtonItem.title = @"信息";
        } else {
            self.title = self.targetChannel.name;
            self.navigationItem.backBarButtonItem.title = self.targetChannel.name;
        }
    } else if (self.conversation.type == Chatroom_Type) {
        if(self.targetChatroom.title.length == 0) {
            self.title = @"聊天室";
            self.navigationItem.backBarButtonItem.title = @"信息";
        } else {
            self.title = self.targetChatroom.title;
            self.navigationItem.backBarButtonItem.title = self.targetChatroom.title;
        }
    }
}

- (void)setTargetUser:(FootChatUserInfo *)targetUser {
    _targetUser = targetUser;
    [self updateTitle];
}

- (void)setTargetGroup:(FootChatGroupInfo *)targetGroup {
    _targetGroup = targetGroup;
    [self updateTitle];
    
    ChatInputBarStatus defaultStatus = ChatInputBarDefaultStatus;
    FootChatGroupMember *member = [[FootChatGroupStore sharedManager] getGroupMember:targetGroup.target memberId:[FootChatNetworkService sharedInstance].userId];
    if (targetGroup.mute || member.type == Member_Type_Muted || [member.mute isEqualToString:@"1"]) {
        if ([targetGroup.owner isEqualToString:[FootChatNetworkService sharedInstance].userId]) {
            self.chatInputBar.inputBarStatus =  defaultStatus;
        } else if(targetGroup.mute && member.type == Member_Type_Allowed) {
            self.chatInputBar.inputBarStatus =  defaultStatus;
        } else {
            FootChatGroupMember *gm = [[FootChatGroupStore sharedManager] getGroupMember:targetGroup.target memberId:[FootChatNetworkService sharedInstance].userId];
            if (gm.type == Member_Type_Manager) {
                self.chatInputBar.inputBarStatus =  defaultStatus;
            } else {
                self.chatInputBar.inputBarStatus = ChatInputBarMuteStatus;
            }
        }
    } else {
        if(self.chatInputBar.inputBarStatus == ChatInputBarMuteStatus) {
            self.chatInputBar.inputBarStatus =  defaultStatus;
        }
    }
}

- (void)setTargetChannel:(FootChatChannelInfo *)targetChannel {
    _targetChannel = targetChannel;
    [self updateTitle];
}

- (void)setTargetChatroom:(FootChatChatroomInfo *)targetChatroom {
    _targetChatroom = targetChatroom;
    [self updateTitle];
}

- (void)setSecretChatInfo:(FootChatSecretChatInfo *)secretChatInfo {
    _secretChatInfo = secretChatInfo;
    NSString *userId = self.secretChatInfo.userId;
    FootChatUserInfo *userInfo = [[FootChatIMService sharedWFCIMService] getUserInfo:userId refresh:YES];
    self.targetUser = userInfo;
}

- (void)setShowAlias:(BOOL)showAlias {
    _showAlias = showAlias;
    if (self.modelList) {
        for (FootChatMessageModel *model in self.modelList) {
            if (showAlias && model.message.direction == MessageDirection_Receive) {
                model.showtzboeuNameLabel = YES;
            } else {
                model.showtzboeuNameLabel = NO;
            }
        }
    }
}

- (void)setMultiSelecting:(BOOL)multiSelecting {
    _multiSelecting = multiSelecting;
    if (multiSelecting) {
        for (FootChatMessageModel *model in self.modelList) {
            model.selecting = YES;
            model.selected = NO;
        }
        
        if (!self.selectedMessageIds) {
            self.selectedMessageIds = [[NSMutableArray alloc] init];
        }
        
        self.multiSelectPanel.hidden = NO;
    } else {
        for (FootChatMessageModel *model in self.modelList) {
            model.selecting = NO;
            model.selected = NO;
        }
        self.selectedMessageIds = nil;
        self.multiSelectPanel.hidden = YES;
    }
    
    [self setupNavigationItem];
    [self.collectionView reloadData];
}
- (UIView *)multiSelectPanel {
    if (!_multiSelectPanel) {
        if (!self.backgroundView) {
            return nil;
        }
        _multiSelectPanel = [[UIView alloc] initWithFrame:CGRectMake(0, self.backgroundView.bounds.size.height - CHAT_INPUT_BAR_HEIGHT, self.backgroundView.bounds.size.width, CHAT_INPUT_BAR_HEIGHT)];
        _multiSelectPanel.backgroundColor = [UIColor colorWithHexString:@"0xf7f7f7"];
        UIButton *deleteBtn = [[UIButton alloc] initWithFrame:CGRectMake(0, 0, _multiSelectPanel.bounds.size.width/2, _multiSelectPanel.bounds.size.height)];
        [deleteBtn setTitle:@"删除" forState:UIControlStateNormal];
        [deleteBtn addTarget:self action:@selector(onDeleteMultiSelectedMessage:) forControlEvents:UIControlEventTouchDown];
        [deleteBtn setTitleColor:[UIColor redColor] forState:UIControlStateNormal];
        [_multiSelectPanel addSubview:deleteBtn];
        
        UIButton *forwardBtn = [[UIButton alloc] initWithFrame:CGRectMake(_multiSelectPanel.bounds.size.width/2, 0, _multiSelectPanel.bounds.size.width/2, _multiSelectPanel.bounds.size.height)];
        [forwardBtn setTitle:@"转发" forState:UIControlStateNormal];
        [forwardBtn addTarget:self action:@selector(onForwardMultiSelectedMessage:) forControlEvents:UIControlEventTouchDown];
        [forwardBtn setTitleColor:[UIColor greenColor] forState:UIControlStateNormal];
        [_multiSelectPanel addSubview:forwardBtn];
        
        [self.backgroundView addSubview:_multiSelectPanel];
    }
    return _multiSelectPanel;
}

- (void)onDeleteMultiSelectedMessage:(id)sender {
    NSMutableArray *deletedModels = [[NSMutableArray alloc] init];
    for (FootChatMessageModel *model in self.modelList) {
        if (model.selected) {
            [[FootChatIMService sharedWFCIMService] deleteMessage:model.message.messageId];
            [deletedModels addObject:model];
            [self.selectedMessageIds removeObject:@(model.message.messageId)];
        }
    }
    [self.modelList removeObjectsInArray:deletedModels];
    
    //有可能是经过多次搜索，选中了当前model列表中没有包含的
    for (NSNumber *IDS in self.selectedMessageIds) {
        [[FootChatIMService sharedWFCIMService] deleteMessage:[IDS longValue]];
    }
    
    self.multiSelecting = NO;
}

- (void)onForwardMultiSelectedMessage:(id)sender {
    NSMutableArray *messages = [[NSMutableArray alloc] init];
    for (FootChatMessageModel *model in self.modelList) {
        if (model.selected) {
            [messages addObject:model.message];
        }
    }
    
    [self.selectedMessageIds removeAllObjects];
    self.multiSelecting = NO;
    
    
    UIAlertController *alertController = [UIAlertController alertControllerWithTitle:nil message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    
    UIAlertAction *cancelAction = [UIAlertAction actionWithTitle:WFCString(@"Cancel") style:UIAlertActionStyleCancel handler:nil];
    
    UIAlertAction *oneByOneAction = [UIAlertAction actionWithTitle:@"逐条转发" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        FCNUOEYForwardVC *controller = [[FCNUOEYForwardVC alloc] init];
        controller.messages = messages;
//        UINavigationController *navi = [[UINavigationController alloc] initWithRootViewController:controller];
//        [self.navigationController presentViewController:navi animated:YES completion:nil];
        [self.navigationController pushViewController:controller animated:YES];

        
    }];
    UIAlertAction *AllInOneAction = [UIAlertAction actionWithTitle:@"合并转发" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        FootChatCompositeMessageContent *compositeContent = [[FootChatCompositeMessageContent alloc] init];

        if (self.conversation.type == Single_Type) {
            NSString *title = nil;
            if(self.targetUser.alias.length) {
                title = self.targetUser.alias;
            } else if(self.targetUser.displayName.length == 0) {
                title = @"用户";
            } else {
                title = self.targetUser.displayName;
            }
            FootChatUserInfo *myself = [[FootChatUserStore sharedManager] getUserInfo:[FootChatNetworkService sharedInstance].userId];
            compositeContent.title = [NSString stringWithFormat:@"%@和%@ 的聊天记录", title, myself.displayName];
        } else if (self.conversation.type == Group_Type) {
            compositeContent.title = @"群的聊天记录";
        } else if (self.conversation.type == Channel_Type) {
            compositeContent.title = @"频道的聊天记录";
        } else if(self.conversation.type == SecretChat_Type) {
            compositeContent.title = @"密聊记录";
        } else {
            compositeContent.title = @"聊天记录";
        }
        
        compositeContent.messages = messages;
        FootChatMessage *msg = [[FootChatMessage alloc] init];
        msg.content = compositeContent;
        
        FCNUOEYForwardVC *controller = [[FCNUOEYForwardVC alloc] init];
        controller.message = msg;
//        UINavigationController *navi = [[UINavigationController alloc] initWithRootViewController:controller];
//        [self.navigationController presentViewController:navi animated:YES completion:nil];
        [self.navigationController pushViewController:controller animated:YES];

    }];
    
    [alertController addAction:cancelAction];
    [alertController addAction:oneByOneAction];
    [alertController addAction:AllInOneAction];
    [self presentViewController:alertController animated:YES completion:nil];
}

- (void)scrollToBottom:(BOOL)animated {
    NSUInteger rowCount = [self.collectionView numberOfItemsInSection:0];
    if (rowCount == 0) {
        return;
    }
    NSUInteger finalRow = rowCount - 1;
    
    for (int i = 0; i < self.modelList.count; i++) {
        if ([self.modelList objectAtIndex:i].highlighted) {
            finalRow = i;
            break;
        }
    }
    
    NSIndexPath *finalIndexPath = [NSIndexPath indexPathForItem:finalRow inSection:0];
    [self.collectionView scrollToItemAtIndexPath:finalIndexPath
                                atScrollPosition:UICollectionViewScrollPositionBottom
                                        animated:animated];
    
    [self dismissNewMsgTip];
}

- (void)initializedSubViews {
    UICollectionViewFlowLayout *_customFlowLayout = [[UICollectionViewFlowLayout alloc] init];
    _customFlowLayout.minimumLineSpacing = 0.0f;
    _customFlowLayout.sectionInset = UIEdgeInsetsMake(0.0f, 0.0f, 0.0f, 0.0f);
    _customFlowLayout.scrollDirection = UICollectionViewScrollDirectionVertical;
    _customFlowLayout.headerReferenceSize = CGSizeMake(320.0f, 20.0f);
    
    CGRect frame = self.view.bounds;
    frame.origin.y += [FootChatUIKitUtilities wf_navigationFullHeight];
    frame.size.height -= ([FootChatUIKitUtilities wf_safeDistanceBottom] + [FootChatUIKitUtilities wf_navigationFullHeight]);
    self.backgroundView = [[UIView alloc] initWithFrame:frame];
    [self.view addSubview:self.backgroundView];
    
    self.collectionView = [[UICollectionView alloc] initWithFrame:CGRectMake(0, 0, self.backgroundView.bounds.size.width, self.backgroundView.bounds.size.height - CHAT_INPUT_BAR_HEIGHT) collectionViewLayout:_customFlowLayout];
    
    [self.backgroundView addSubview:self.collectionView];
    
    self.backgroundView.backgroundColor = [FootChatConfigManager globalManager].backgroudColor;
    self.collectionView.backgroundColor = [FootChatConfigManager globalManager].backgroudColor;
    self.collectionView.showsHorizontalScrollIndicator = NO;
    self.collectionView.showsVerticalScrollIndicator = NO;
    self.collectionView.alwaysBounceVertical = YES;
    
    
    self.view.backgroundColor = self.collectionView.backgroundColor;
    
    [self registerCell:[FootChatTextCell class] forContent:[FootChatTextMessageContent class]];
    [self registerCell:[FootChatTextCell class] forContent:[FootChatPTextMessageContent class]];
    [self registerCell:[FootChatImageCell class] forContent:[FootChatImageMessageContent class]];
    [self registerCell:[FootChatVoiceCell class] forContent:[FootChatSoundMessageContent class]];
    [self registerCell:[FootChatVoiceCell class] forContent:[FootChatPTTSoundMessageContent class]];
    [self registerCell:[FootChatVideoCell class] forContent:[FootChatVideoMessageContent class]];
    [self registerCell:[FootChatLocationCell class] forContent:[FootChatLocationMessageContent class]];
    [self registerCell:[FootChatFileCell class] forContent:[FootChatFileMessageContent class]];
    [self registerCell:[FootChatStickerCell class] forContent:[FootChatStickerMessageContent class]];
    
    [self registerCell:[FootChatInformationCell class] forContent:[FootChatCreateGroupNotificationContent class]];
    [self registerCell:[FootChatInformationCell class] forContent:[FootChatAddGroupeMemberNotificationContent class]];
    [self registerCell:[FootChatInformationCell class] forContent:[FootChatKickoffGroupMemberNotificationContent class]];
    [self registerCell:[FootChatInformationCell class] forContent:[FootChatQuitGroupNotificationContent class]];
    [self registerCell:[FootChatInformationCell class] forContent:[FootChatKickoffGroupMemberVisibleNotificationContent class]];
    [self registerCell:[FootChatInformationCell class] forContent:[FootChatQuitGroupVisibleNotificationContent class]];
    [self registerCell:[FootChatInformationCell class] forContent:[FootChatDismissGroupNotificationContent class]];
    [self registerCell:[FootChatInformationCell class] forContent:[FootChatTransferGroupOwnerNotificationContent class]];
    [self registerCell:[FootChatInformationCell class] forContent:[FootChatModifyGroupAliasNotificationContent class]];
    [self registerCell:[FootChatInformationCell class] forContent:[FootChatChangeGroupNameNotificationContent class]];
    [self registerCell:[FootChatInformationCell class] forContent:[FootChatChangeGroupPortraitNotificationContent class]];
    [self registerCell:[FootChatInformationCell class] forContent:[FootChatFriendAddedMessageContent class]];
    [self registerCell:[FootChatInformationCell class] forContent:[FootChatFriendGreetingMessageContent class]];
    
    [self registerCell:[FootChatCallSummaryCell class] forContent:[FootChatCallStartMessageContent class]];
    [self registerCell:[FootChatInformationCell class] forContent:[FootChatTipNotificationContent class]];
    [self registerCell:[FootChatInformationCell class] forContent:[FootChatUnknownMessageContent class]];
    [self registerCell:[FootChatRecallCell class] forContent:[FootChatRecallMessageContent class]];
    [self registerCell:[FootChatCardCell class] forContent:[FootChatCardMessageContent class]];
    [self registerCell:[FootChatCompositeCell class] forContent:[FootChatCompositeMessageContent class]];
    [self registerCell:[FootChatLinkCell class] forContent:[FootChatLinkMessageContent class]];
    [self registerCell:[FootChatRichNotificationCell class] forContent:[FootChatRichNotificationMessageContent class]];
    [self registerCell:[FootChatArticlesCell class] forContent:[FootChatArticlesMessageContent class]];
    
    
    [self.collectionView registerClass:[UICollectionReusableView class] forSupplementaryViewOfKind:UICollectionElementKindSectionHeader withReuseIdentifier:@"HeaderView"];
    [self.collectionView registerClass:[UICollectionReusableView class] forSupplementaryViewOfKind:UICollectionElementKindSectionFooter withReuseIdentifier:@"FooterView"];
    
    self.collectionView.dataSource = self;
    self.collectionView.delegate = self;
    
    // voip: ongoingCallTableView removed
}

- (void)registerCell:(Class)cellCls forContent:(Class)msgContentCls {
    [self.collectionView registerClass:cellCls
            forCellWithReuseIdentifier:[NSString stringWithFormat:@"%d", [msgContentCls getContentType]]];
    [self.cellContentDict setObject:cellCls forKey:@([msgContentCls getContentType])];
}

- (void)removeUserTyping:(NSString *)userId {
    [self.typingDict removeObjectForKey:userId];
    [self showTyping];
}

- (void)showUser:(NSString *)userId typing:(FootChatTypingType)typingType {
    int64_t now = [[[NSDate alloc] init] timeIntervalSince1970];
    [self.typingDict setValue:@{@"timestamp":@(now), @"type":@(typingType)} forKey:userId];
    [self showTyping];
}

- (void)showTyping {
    if(self.conversation.type == Channel_Type || self.conversation.type == Chatroom_Type) {
        return;
    }
    
    if (self.showTypingTimer) {
        [self.showTypingTimer invalidate];
    }
    self.showTypingTimer = [NSTimer timerWithTimeInterval:1 target:self selector:@selector(checkUserTyping) userInfo:nil repeats:NO];
    [[NSRunLoop mainRunLoop] addTimer:self.showTypingTimer forMode:NSDefaultRunLoopMode];
    
    if(self.typingDict.count == 1) {
        NSString *userId = self.typingDict.allKeys[0];
        NSDictionary *dict = self.typingDict[userId];
        FootChatTypingType typingType = [dict[@"type"] intValue];
        FootChatUserInfo *userInfo = [[FootChatUserStore sharedManager] getUserInfo:userId inGroup:self.conversation.type == Group_Type?self.conversation.target:nil];
        NSString *name = @"有人";
        if(userInfo.alias.length) {
            name = userInfo.alias;
        } else if(userInfo.groupAlias.length) {
            name = userInfo.groupAlias;
        } else if(userInfo.displayName.length) {
            name = userInfo.displayName;
        }
        
        NSString *title;
        if(typingType == Typing_VOICE) {
            title = @"对方正在录音...";
        } else if(typingType == Typing_CAMERA) {
            title = @"对方正在拍照...";
        } else if(typingType == Typing_LOCATION) {
            title = @"对方正在选取位置...";
        } else if(typingType == Typing_FILE) {
            title = @"对方正在选取文件...";
        } else {
            title = @"对方正在输入...";
        }
        self.title = [NSString stringWithFormat:@"%@ %@", name, title];
    } else if(self.typingDict.count > 1) {
        self.title = [NSString stringWithFormat:@"%ld人正在输入", self.typingDict.count];
    }
}

- (void)checkUserTyping {
    NSMutableArray<NSString *> *expiredKeys = [[NSMutableArray alloc] init];
    int64_t now = [[[NSDate alloc] init] timeIntervalSince1970];
    [self.typingDict enumerateKeysAndObjectsUsingBlock:^(NSString * _Nonnull key, NSDictionary * _Nonnull obj, BOOL * _Nonnull stop) {
        int64_t timestamp = [obj[@"timestamp"] longLongValue];
        if(now - timestamp > 5) {
            [expiredKeys addObject:key];
        }
    }];
    [self.typingDict removeObjectsForKeys:expiredKeys];
    
    if(self.typingDict.count) {
        [self showTyping];
    } else {
        [self stopShowTyping];
    }
}

- (void)stopShowTyping {
    if(self.showTypingTimer != nil) {
        [self.showTypingTimer invalidate];
        self.showTypingTimer = nil;
        if (self.conversation.type == Single_Type || self.conversation.type == SecretChat_Type) {
            self.targetUser = self.targetUser;
        } else if(self.conversation.type == Group_Type) {
            self.targetGroup = self.targetGroup;
        } else if(self.conversation.type == Channel_Type) {
            self.targetChannel = self.targetChannel;
        } else if(self.conversation.type == Group_Type) {
            self.targetGroup = self.targetGroup;
        }
    }
}

- (void)onResetKeyboard:(id)sender {
    [self.chatInputBar resetInputBarStatue];
}

- (void)didReceiveMemoryWarning {
    [super didReceiveMemoryWarning];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (!self.firstAppear) {
        [self.chatInputBar willAppear];
    }
    
    self.tabBarController.tabBar.hidden = YES;
    [self.collectionView reloadData];
    
    if (self.navigationController.viewControllers.count > 1) {          // 记录系统返回手势的代理
        _scrollBackDelegate = self.navigationController.interactivePopGestureRecognizer.delegate;          // 设置系统返回手势的代理为当前控制器
        self.navigationController.interactivePopGestureRecognizer.delegate = self;
    }
    
    if (self.conversation.type == Group_Type) {
        self.showAlias = ![[FootChatIMService sharedWFCIMService] isHiddenGroupMemberName:self.targetGroup.target];
    }
    
    if (self.firstAppear) {
        self.firstAppear = NO;
        [self scrollToBottom:NO];
    }
    [self updateTitle];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    NSString *newDraft = self.chatInputBar.draft;
    if (![self.orignalDraft isEqualToString:newDraft]) {
        self.orignalDraft = newDraft;
        [[FootChatIMService sharedWFCIMService] setConversation:self.conversation draft:newDraft];
    }
    // 设置系统返回手势的代理为我们刚进入控制器的时候记录的系统的返回手势代理
    self.navigationController.interactivePopGestureRecognizer.delegate = _scrollBackDelegate;
    
    [self.chatInputBar resetInputBarStatue];
}


- (void)sendMessage:(FootChatMessageContent *)content {
    //发送消息时，client会发出"kSendingMessageStatusUpdated“的通知，消息界面收到通知后加入到列表中。
    __weak typeof(self) ws = self;
    NSMutableArray *tousers = nil;
    if (self.privateChatUser) {
        tousers = [[NSMutableArray alloc] init];
        [tousers addObject:self.privateChatUser];
    }
    [[FootChatIMService sharedWFCIMService] send:self.conversation content:content toUsers:tousers expireDuration:0 success:^(long long messageUid, long long timestamp) {
        NSLog(@"send message success");
        if ([content isKindOfClass:[FootChatStickerMessageContent class]]) {
            [ws saveStickerRemoteUrl:(FootChatStickerMessageContent *)content];
        }
        if(![content isKindOfClass:[FootChatTypingMessageContent class]]) {
            [ws.chatInputBar resetTyping];
        }
    } error:^(int error_code) {
        if ([content isKindOfClass:[FootChatStickerMessageContent class]]) {
            [ws removeLocalStickerPreviewForContent:(FootChatStickerMessageContent *)content];
        }
        NSLog(@"send message fail(%d)", error_code);
    }];
    
}

    // voip: onReceiveCallOngoingNotifications removed

- (void)onReceiveMessages:(NSNotification *)notification {
    NSArray<FootChatMessage *> *messages = notification.object;
    // 2026-11-11 从搜索定位到中间位置时不直接接到底部，往下滑到底时按顺序加载
    if (!self.hasNewMessage) {
 [self appendMessages:messages newMessage:YES highlightId:0 forceButtom:NO];
    }
    
    // voip: ongoingCalls removed
    
    BOOL isActivelyViewingConversation = self.view.window != nil &&
        UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
    if (isActivelyViewingConversation) {
        [[FootChatIMService sharedWFCIMService] clearUnreadStatus:self.conversation];
    }
}

- (void)onRecallMessages:(NSNotification *)notification {
    long long messageUid = [notification.object longLongValue];
    if (self.conversation.type != Chatroom_Type) {
        FootChatMessage *msg = [[FootChatIMService sharedWFCIMService] getMessageByUid:messageUid];
        if (msg != nil) {
            for (int i = 0; i < self.modelList.count; i++) {
                FootChatMessageModel *model = [self.modelList objectAtIndex:i];
                if (model.message.messageUid == messageUid) {
                    model.message = msg;
                    [self.collectionView reloadItemsAtIndexPaths:@[[NSIndexPath indexPathForRow:i inSection:0]]];
                    break;
                }
            }
        }
    } else {
        for (int i = 0; i < self.modelList.count; i++) {
            FootChatMessageModel *model = [self.modelList objectAtIndex:i];
            if (model.message.messageUid == messageUid) {
                FootChatRecallMessageContent *recallContent = [[FootChatRecallMessageContent alloc] init];
                recallContent.messageUid = messageUid;
                recallContent.operatorId = model.message.fromUser;
                recallContent.originalSender = model.message.fromUser;
                model.message.content = recallContent;
                [self.collectionView reloadItemsAtIndexPaths:@[[NSIndexPath indexPathForRow:i inSection:0]]];
                break;
            }
        }
    }
}

- (void)onDeleteMessages:(NSNotification *)notification {
    long long messageUid = [notification.object longLongValue];
    for (int i = 0; i < self.modelList.count; i++) {
        FootChatMessageModel *model = [self.modelList objectAtIndex:i];
        if (model.message.messageUid == messageUid) {
            [self.modelList removeObject:model];
            [self.collectionView deleteItemsAtIndexPaths:@[[NSIndexPath indexPathForRow:i inSection:0]]];
            break;
        }
    }
}

- (void)onMessageUpdated:(NSNotification *)notification {
    FootChatConversation *updatedConversation = notification.userInfo[@"conversation"];
    if (updatedConversation && ![updatedConversation isEqual:self.conversation]) return;
    long messageId = [notification.object longValue];
    NSInteger updatedIndex = NSNotFound;
    for (NSInteger index = 0; index < self.modelList.count; index++) {
        FootChatMessageModel *model = self.modelList[index];
        if(model.message.messageId == messageId) {
            if(model.message.conversation.type != Chatroom_Type) {
                FootChatMessage *message = [[FootChatIMService sharedWFCIMService] getMessage:messageId];
                BOOL keepLocalMediaCell = model.message.direction == MessageDirection_Send &&
                    ([model.message.content isKindOfClass:FootChatImageMessageContent.class] ||
                     [model.message.content isKindOfClass:FootChatVideoMessageContent.class]);
                if (keepLocalMediaCell) {
                    model.message.status = message.status;
                    model.message.messageUid = message.messageUid;
                    if (message.serverTime > 0) {
                        model.message.serverTime = message.serverTime;
                    }
                    break;
                }
                model.message = message;
            }
            updatedIndex = index;
            break;
        }
    }
    
    if (updatedIndex != NSNotFound && updatedIndex < self.modelList.count) {
        NSIndexPath *indexPath = [NSIndexPath indexPathForRow:updatedIndex inSection:0];
        [UIView performWithoutAnimation:^{
            [self.collectionView reloadItemsAtIndexPaths:@[indexPath]];
        }];
    }
}

- (void)onMessageDelivered:(NSNotification *)notification {
    if (self.conversation.type != Single_Type && self.conversation.type != Group_Type && self.conversation.type != SecretChat_Type) {
        return;
    }
    
    NSArray<FootChatGroupMember *> *members = nil;
    if (self.conversation.type == Group_Type) {
        members = [[FootChatGroupStore sharedManager] getGroupMembers:self.conversation.target];
    }
    
    NSArray<FootChatDeliveryReport *> *delivereds = notification.object;
    __block BOOL refresh = NO;
    [delivereds enumerateObjectsUsingBlock:^(FootChatDeliveryReport * _Nonnull obj, NSUInteger idx, BOOL * _Nonnull stop) {
        if (self.conversation.type == Single_Type) {
            if ([self.conversation.target isEqualToString:obj.userId]) {
                *stop = YES;
                refresh = YES;
            }
        } else if (self.conversation.type == Group_Type) {
            for (FootChatGroupMember *member in members) {
                if ([member.memberId isEqualToString:obj.userId]) {
                    *stop = YES;
                    refresh = YES;
                }
            }
        } else if(self.conversation.type == SecretChat_Type) {
            NSString *userId = self.secretChatInfo.userId;
            if ([userId isEqualToString:obj.userId]) {
                *stop = YES;
                refresh = YES;
            }
        }
    }];
    
    if (refresh) {
        self.deliveryDict = [[FootChatIMService sharedWFCIMService] getMessageDelivery:self.conversation];
        FootChatGroupInfo *groupInfo = nil;

        for (int i = 0; i < self.modelList.count; i++) {
            FootChatMessageModel *model  = self.modelList[i];
            model.deliveryDict = self.deliveryDict;
            if (model.message.direction == MessageDirection_Receive || model.deliveryRate == 1.f) {
                continue;
            }
            
            if (self.conversation.type == Single_Type || self.conversation.type == SecretChat_Type) {
                NSString *userId = model.message.conversation.target;
                if(self.conversation.type == SecretChat_Type) {
                    userId = self.secretChatInfo.userId;
                }
                if (model.message.serverTime <= [[model.deliveryDict objectForKey:userId] longLongValue]) {
                    float rate = 1.f;
                    if (rate != model.deliveryRate) {
                        model.deliveryRate = rate;
                        [self.collectionView reloadItemsAtIndexPaths:@[[NSIndexPath indexPathForRow:i inSection:0]]];
                    }
                }
            } else { //group
                long long messageTS = model.message.serverTime;
                __block int delieveriedCount = 0;
                [model.deliveryDict enumerateKeysAndObjectsUsingBlock:^(NSString * _Nonnull key, NSNumber * _Nonnull obj, BOOL * _Nonnull stop) {
                    if ([obj longLongValue] >= messageTS) {
                        delieveriedCount++;
                    }
                }];
                
                if (!groupInfo) {
                    groupInfo = [[FootChatIMService sharedWFCIMService] getGroupInfo:model.message.conversation.target refresh:NO];
                }
                
                float rate = (float)delieveriedCount/(groupInfo.memberCount - 1);
                if (rate != model.deliveryRate) {
                    model.deliveryRate = rate;
                    [self.collectionView reloadItemsAtIndexPaths:@[[NSIndexPath indexPathForRow:i inSection:0]]];
                }
            }
        }
    }
}

- (void)onMessageReaded:(NSNotification *)notification {
    if (self.conversation.type != Single_Type && self.conversation.type != Group_Type && self.conversation.type != SecretChat_Type) {
        return;
    }
    
    NSArray<FootChatReadReport *> *readeds = notification.object;
    __block BOOL refresh = NO;
    [readeds enumerateObjectsUsingBlock:^(FootChatReadReport * _Nonnull obj, NSUInteger idx, BOOL * _Nonnull stop) {
        if ([obj.conversation isEqual:self.conversation]) {
            *stop = YES;
            refresh = YES;
        }
    }];
    
    if (refresh) {
        self.readDict = [[FootChatIMService sharedWFCIMService] getConversationRead:self.conversation];
        if(self.conversation.type == Group_Type) {
            NSArray<FootChatGroupMember *> *members = [[FootChatGroupStore sharedManager] getGroupMembers:self.conversation.target];
            NSMutableArray<NSString *> *tobeRemoveKeys = [[NSMutableArray alloc] init];
            [self.readDict enumerateKeysAndObjectsUsingBlock:^(NSString * _Nonnull key, NSNumber * _Nonnull obj, BOOL * _Nonnull stop) {
                BOOL exist = NO;
                for (FootChatGroupMember *member in members) {
                    if([member.memberId isEqualToString:key]) {
                        exist = YES;
                    }
                }
                
                if(!exist) {
                    [tobeRemoveKeys addObject:key];
                }
            }];
            [self.readDict removeObjectsForKeys:tobeRemoveKeys];
        }
        
        FootChatGroupInfo *groupInfo = nil;

        for (int i = 0; i < self.modelList.count; i++) {
            FootChatMessageModel *model  = self.modelList[i];
            model.readDict = self.readDict;
            if (model.message.direction == MessageDirection_Receive || model.readRate == 1.f) {
                continue;
            }
            
            if (self.conversation.type == Single_Type || self.conversation.type == SecretChat_Type) {
                NSString *userId = model.message.conversation.target;
                if(self.conversation.type == SecretChat_Type) {
                    userId = self.secretChatInfo.userId;
                }
                if (model.message.serverTime <= [[model.readDict objectForKey:userId] longLongValue]) {
                    float rate = 1.f;
                    if (rate != model.readRate) {
                        model.readRate = rate;
                        [self.collectionView reloadItemsAtIndexPaths:@[[NSIndexPath indexPathForRow:i inSection:0]]];
                    }
                }
            } else { //group
                long long messageTS = model.message.serverTime;
                __block int delieveriedCount = 0;
                [model.readDict enumerateKeysAndObjectsUsingBlock:^(NSString * _Nonnull key, NSNumber * _Nonnull obj, BOOL * _Nonnull stop) {
                    if ([obj longLongValue] >= messageTS) {
                        delieveriedCount++;
                    }
                }];
                
                if (!groupInfo) {
                    groupInfo = [[FootChatIMService sharedWFCIMService] getGroupInfo:model.message.conversation.target refresh:NO];
                }
                
                float rate = (float)delieveriedCount/(groupInfo.memberCount - 1);
                if (rate != model.readRate) {
                    model.readRate = rate;
                    [self.collectionView reloadItemsAtIndexPaths:@[[NSIndexPath indexPathForRow:i inSection:0]]];
                }
            }
        }
    }
}

    // voip: onCallStateChanged removed

// 2026-11-11 列表停在中间位置（从搜索定位进来、下面还有没加载的消息）时自己发消息：
// 原来新消息直接接在当前列表底部，中间缺一段。改为先把列表换成最新 15 条，再接上发出的消息并滚到底。
// getMessagesV2 是同步回调；发送中的消息已入库时会包含在内，随后的 append 按 messageId 去重。
- (void)qxq_resetToLatestIfDetached {
    if (!self.hasNewMessage) return;
    __block NSArray<FootChatMessage *> *latest = nil;
    [[FootChatIMService sharedWFCIMService] getMessagesV2:self.conversation contentTypes:nil from:0 count:15 withUser:self.privateChatUser success:^(NSArray<FootChatMessage *> *messages) {
 latest = messages;
    } error:nil];
    self.modelList = [[NSMutableArray alloc] init];
    self.hasNewMessage = NO;
    self.hasMoreOld = YES;
    self.isAtButtom = YES;
    if (latest.count > 0) {
        [self appendMessages:latest newMessage:NO highlightId:0 forceButtom:NO];
    } else {
 [self.collectionView reloadData];
    }
}

- (void)onSendingMessage:(NSNotification *)notification {
    FootChatMessage *message = [notification.userInfo objectForKey:@"message"];
    FootChatMessageStatus status = [[notification.userInfo objectForKey:@"status"] integerValue];
    if (status == Message_Status_Sending && message.messageId != 0) {
        if ([message.conversation isEqual:self.conversation]) {
            if ([message.content isKindOfClass:[FootChatStickerMessageContent class]]) {
                if ([self updateLocalStickerPreviewWithMessage:message]) {
                    return;
                }
            }
            [self qxq_resetToLatestIfDetached]; // 2026-11-11 停在中间位置时先换成最新消息，避免发出的消息接在断层后面
            [self appendMessages:@[message] newMessage:YES highlightId:0 forceButtom:YES];
        }
    }
}

- (void)onMessageListChanged:(NSNotification *)notification {
    if([notification.object isEqual:self.conversation]) {
        [self reloadMessageList];
    }
}

- (void)onSettingUpdated:(NSNotification *)notification {
    FootChatConversationInfo *info = [[FootChatIMService sharedWFCIMService] getConversationInfo:self.conversation];
    NSString *orignalDraftText = [self.chatInputBar getDraftText:self.orignalDraft];
    NSString *draftText = [self.chatInputBar getDraftText:info.draft];
    if(![orignalDraftText isEqualToString:draftText]) {
        self.orignalDraft = info.draft;
        self.chatInputBar.draft = info.draft;
    }
}

- (void)onSecretChatStateChanged:(NSNotification *)notification {
    if(self.conversation.type == SecretChat_Type && [self.conversation.target isEqualToString:notification.object]) {
        self.secretChatInfo = [[FootChatIMService sharedWFCIMService] getSecretChatInfo:self.conversation.target];
        
        FootChatSecretChatState state = (FootChatSecretChatState)[notification.userInfo[@"state"] intValue];
        if(state == SecretChatState_Canceled) {
            [self.navigationController popToRootViewControllerAnimated:YES];
        } else {
            [self reloadMessageList];
        }
    }
}

- (void)onSecretMessageBurned:(NSNotification *)notification {
    if(self.conversation.type == SecretChat_Type) {
        NSArray *messageIds = notification.userInfo[@"messageIds"];
        NSMutableArray *deletedModels = [[NSMutableArray alloc] init];
        NSMutableArray *deletedItems = [[NSMutableArray alloc] init];
        [self.modelList enumerateObjectsUsingBlock:^(FootChatMessageModel * _Nonnull obj, NSUInteger idx, BOOL * _Nonnull stop) {
            if([messageIds containsObject:@(obj.message.messageId)]) {
                [deletedModels addObject:obj];
                [deletedItems addObject:[NSIndexPath indexPathForRow:idx inSection:0]];
            }
        }];
        
        [self.modelList removeObjectsInArray:deletedModels];
        [self.collectionView deleteItemsAtIndexPaths:deletedItems];
    }
}

- (void)onSecretMessageStartBurning:(NSNotification *)notification {
    if(self.conversation.type == SecretChat_Type) {
        NSString *targetId = (NSString *)notification.object;
        if(targetId.length) {
          //普通消息开始计时阅后即焚
        } else {
            long long playedMsgUid = [notification.userInfo[@"messageId"] longLongValue];
            for (int i = 0; i < self.modelList.count; ++i) {
                FootChatMessageModel *model = self.modelList[i];
                if(model.message.messageUid == playedMsgUid) {
                    //媒体类消息开始阅后即焚
                }
            }
        }
        
            
    }
}

- (void)reloadMessageList {
    self.deliveryDict = [[FootChatIMService sharedWFCIMService] getMessageDelivery:self.conversation];
    self.readDict = [[FootChatIMService sharedWFCIMService] getConversationRead:self.conversation];
    
    NSArray *messageList;
    if (self.highlightMessageId > 0) {
        // 2026-11-11 搜索结果定位：原来把 messageId 当作 serverTime 传给 getMessages:from:count:，
        // 查询条件变成 serverTime < messageId，结果为空，目标消息不在列表里，大群里就定位不到。
        // 改为先取目标消息，再按"时间 + messageId"游标取它之前 20 条（含自己）和之后 20 条。
 FootChatMessage *qxqTarget = [[FootChatIMService sharedWFCIMService] getMessage:self.highlightMessageId];
        NSArray *messageListOld = @[];
 NSArray *messageListNew = @[];
        if (qxqTarget && [qxqTarget.conversation isEqual:self.conversation]) {
            messageListOld = [[FootChatIMService sharedWFCIMService] qxq_getMessages:self.conversation cursorTime:qxqTarget.serverTime cursorMessageId:qxqTarget.messageId older:YES includeCursor:YES limit:20 withUser:self.privateChatUser];
     messageListNew = [[FootChatIMService sharedWFCIMService] qxq_getMessages:self.conversation cursorTime:qxqTarget.serverTime cursorMessageId:qxqTarget.messageId older:NO includeCursor:NO limit:20 withUser:self.privateChatUser];
        }
        NSMutableArray *list = [[NSMutableArray alloc] init];
        [list addObjectsFromArray:messageListOld];
        [list addObjectsFromArray:messageListNew];
        // appendMessages(newMessage:NO) 逐条插到最前面，按新到旧传入
        messageList = [[list reverseObjectEnumerator] allObjects];
 [[FootChatIMService sharedWFCIMService] clearUnreadStatus:self.conversation];
        self.hasNewMessage = (messageListNew.count == 20);
        self.modelList = [[NSMutableArray alloc] init];
        
        [self appendMessages:messageList newMessage:NO highlightId:self.highlightMessageId forceButtom:NO];
        self.highlightMessageId = 0;
        
        if(self.conversation.type == SecretChat_Type) {
            FootChatSecretChatInfo *secretChatInfo = [[FootChatIMService sharedWFCIMService] getSecretChatInfo:self.conversation.target];
            if(secretChatInfo.state == SecretChatState_Established) {
                if(self.chatInputBar.inputBarStatus == ChatInputBarMuteStatus) {
                    self.chatInputBar.inputBarStatus = ChatInputBarDefaultStatus;
                }
            } else {
                if(self.chatInputBar.inputBarStatus != ChatInputBarMuteStatus) {
                    self.chatInputBar.inputBarStatus = ChatInputBarMuteStatus;
                }
            }
        }
    } else {
        BOOL firstIn = NO;
        int count = (int)self.modelList.count;
        if(count == 0) {
            firstIn = YES;
        }
        count = 15;
        __weak typeof(self)ws = self;
        [[FootChatIMService sharedWFCIMService] getMessagesV2:self.conversation contentTypes:nil from:0 count:count withUser:self.privateChatUser success:^(NSArray<FootChatMessage *> *messages) {
            [[FootChatIMService sharedWFCIMService] getMessagesV2:ws.conversation messageStatus:@[@(Message_Status_Mentioned), @(Message_Status_AllMentioned)] from:0 count:100 withUser:ws.privateChatUser success:^(NSArray<FootChatMessage *> *messages) {
                ws.mentionedMsgs = [messages mutableCopy];
                if (ws.mentionedMsgs.count) {
                    [ws showMentionedLabel];
                }
            } error:^(int error_code) {
                
            }];
            
            if (firstIn) {
                FootChatConversationInfo *info = [[FootChatIMService sharedWFCIMService] getConversationInfo:ws.conversation];
                if (info.unreadCount.unread >= 10 && info.unreadCount.unread < 300) { //如果消息太多了就没有必要显示新消息了
                    ws.unreadMessageCount = info.unreadCount.unread;
                    ws.firstUnreadMessageId = [[FootChatIMService sharedWFCIMService] getFirstUnreadMessageId:ws.conversation];
                    [ws showUnreadLabel];
                }
                [[FootChatIMService sharedWFCIMService] clearUnreadStatus:ws.conversation];
            }
            
            ws.modelList = [[NSMutableArray alloc] init];
            
            [ws appendMessages:messages newMessage:NO highlightId:ws.highlightMessageId forceButtom:NO];
            ws.highlightMessageId = 0;
            
            if(ws.conversation.type == SecretChat_Type) {
                FootChatSecretChatInfo *secretChatInfo = [[FootChatIMService sharedWFCIMService] getSecretChatInfo:ws.conversation.target];
                if(secretChatInfo.state == SecretChatState_Established) {
                    if(ws.chatInputBar.inputBarStatus == ChatInputBarMuteStatus) {
                        ws.chatInputBar.inputBarStatus = ChatInputBarDefaultStatus;
                    }
                } else {
                    if(ws.chatInputBar.inputBarStatus != ChatInputBarMuteStatus) {
                        ws.chatInputBar.inputBarStatus = ChatInputBarMuteStatus;
                    }
                }
            }
        } error:^(int error_code) {
            
        }];
        return;
    }
}

- (void)showMentionedLabel {
    if (!self.mentionedButton) {
        CGRect bount = self.view.bounds;
        self.mentionedButton = [[UIButton alloc] initWithFrame:CGRectMake(bount.size.width+15, 240, 0, 30)];
        self.mentionedButton.titleLabel.font = [UIFont systemFontOfSize:12];
        [self.mentionedButton setTitleColor:[UIColor blueColor] forState:UIControlStateNormal];
        self.mentionedButton.backgroundColor = [UIColor whiteColor];
        self.mentionedButton.layer.cornerRadius = 15;
        self.mentionedButton.layer.borderColor = [UIColor blackColor].CGColor;
        [self.mentionedButton addTarget:self action:@selector(onMentionedBtn:) forControlEvents:UIControlEventTouchUpInside];
        [self.view addSubview:self.mentionedButton];
        [UIView animateWithDuration:0.8 animations:^{
            self.mentionedButton.frame = CGRectMake(bount.size.width - 85, 240, 100, 30);
        }];
    }
    [self.mentionedButton setTitle:[NSString stringWithFormat:@"%d 条消息", self.mentionedMsgs.count] forState:UIControlStateNormal];
}

- (void)dismissMentionedLabel {
    CGRect bount = self.view.bounds;
    [UIView animateWithDuration:0.5 animations:^{
        self.mentionedButton.frame = CGRectMake(bount.size.width+15, 240, 0, 30);
        } completion:^(BOOL finished) {
            [self.mentionedButton removeFromSuperview];
            self.mentionedButton = nil;
        }];
}

- (void)onMentionedBtn:(id)sender {
    if (![self checkLastMentionedMsgLoaded]) {
        [self loadMoreToLastMention];
    } else {
        [self scrollToLastMentionedMessage];
    }
}

- (void)loadMoreToLastMention {
    __weak typeof(self)ws = self;
    [self.collectionView scrollToItemAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0] atScrollPosition:UICollectionViewScrollPositionBottom animated:YES];
    [self loadMoreMessage:YES completion:^(BOOL more){
        if (more && ![ws checkLastMentionedMsgLoaded]) {
            [ws loadMoreToLastMention];
        } else {
            [ws scrollToLastMentionedMessage];
        }
    }];
}

- (void)scrollToLastMentionedMessage {
    for (int i = 0; i < self.modelList.count; i++) {
        if (self.modelList[i].message.messageId == self.mentionedMsgs.firstObject.messageId) {
            [self.collectionView scrollToItemAtIndexPath:[NSIndexPath indexPathForRow:i inSection:0] atScrollPosition:UICollectionViewScrollPositionBottom animated:YES];
        }
    }
}

- (BOOL)checkLastMentionedMsgLoaded {
    for (FootChatMessageModel *model in self.modelList) {
        if (model.message.messageId == self.mentionedMsgs.firstObject.messageId) {
            return YES;
        }
    }
    return NO;
}

- (void)showUnreadLabel {
    CGRect bount = self.view.bounds;
    self.tzboeuUnreadButton = [[UIButton alloc] initWithFrame:CGRectMake(bount.size.width+15, 200, 0, 30)];
    [self.tzboeuUnreadButton setTitle:[NSString stringWithFormat:@"%d 条新消息", self.unreadMessageCount] forState:UIControlStateNormal];
    self.tzboeuUnreadButton.titleLabel.font = [UIFont systemFontOfSize:12];
    [self.tzboeuUnreadButton setTitleColor:[UIColor blueColor] forState:UIControlStateNormal];
    self.tzboeuUnreadButton.backgroundColor = [UIColor whiteColor];
    self.tzboeuUnreadButton.layer.cornerRadius = 15;
    self.tzboeuUnreadButton.layer.borderColor = [UIColor blackColor].CGColor;
    [self.tzboeuUnreadButton addTarget:self action:@selector(onUnreadBtn:) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.tzboeuUnreadButton];
    [UIView animateWithDuration:0.6 animations:^{
        self.tzboeuUnreadButton.frame = CGRectMake(bount.size.width - 85, 200, 100, 30);
    }];
}

- (void)dismissUnreadLabel {
    CGRect bount = self.view.bounds;
    [UIView animateWithDuration:0.5 animations:^{
        self.tzboeuUnreadButton.frame = CGRectMake(bount.size.width+15, 200, 0, 30);
        } completion:^(BOOL finished) {
            [self.tzboeuUnreadButton removeFromSuperview];
            self.tzboeuUnreadButton = nil;
        }];
}

- (void)onUnreadBtn:(id)sender {
    [self dismissUnreadLabel];
    if (![self checkFirstUnreadMsgLoaded]) {
        [self loadMoreToFirstUnread];
    } else {
        [self scrollToFirstUnreadMessage];
    }
}
- (BOOL)checkFirstUnreadMsgLoaded {
    for (FootChatMessageModel *model in self.modelList) {
        if (model.message.messageId <= self.firstUnreadMessageId) {
            return YES;
        }
    }
    return NO;
}
- (void)loadMoreToFirstUnread {
    __weak typeof(self)ws = self;
    [self.collectionView scrollToItemAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0] atScrollPosition:UICollectionViewScrollPositionBottom animated:YES];
    [self loadMoreMessage:YES completion:^(BOOL more){
        if (more && ![ws checkFirstUnreadMsgLoaded]) {
            [ws loadMoreToFirstUnread];
        } else {
            [ws scrollToFirstUnreadMessage];
        }
    }];
}
- (void)scrollToFirstUnreadMessage {
    for (int i = 0; i < self.modelList.count; i++) {
        if (self.modelList[i].message.messageId == self.firstUnreadMessageId) {
            [self.collectionView scrollToItemAtIndexPath:[NSIndexPath indexPathForRow:i inSection:0] atScrollPosition:UICollectionViewScrollPositionTop animated:YES];
        }
    }
}

- (void)appendMessages:(NSArray<FootChatMessage *> *)messages newMessage:(BOOL)newMessage highlightId:(long)highlightId forceButtom:(BOOL)forceButtom {
    if (messages.count == 0) {
        return;
    }
    
    int count = 0;
    BOOL duplicateNeedsRefresh = NO;
    NSMutableArray *modifiedAliasUsers = [[NSMutableArray alloc] init];
    // 2026-11-11 阶段 3：按 ID 去重。原来每条新消息都从头到尾扫一遍 modelList（N×M 次比较，都在主线程）。
    // 对照表只在本次调用内有效：第一次用到时从 modelList 建一次，本次加进列表的行同步进表，调用结束即丢弃。
    // 不跨调用保存，所以其他修改 modelList 的地方（删除、撤回、重发、整页重新加载等）都不需要同步对照表。
    // 规则与原来一致：服务器 ID（messageUid，非 0）相同或本地 ID（messageId）相同即为同一条；
    // 两个 ID 分别命中不同的行时，取列表中靠前的那行（原来顺序扫描，先碰到哪行就是哪行）。
    // 本次调用中行的 ID 可能变化（表情预览替换、发送回推写入服务器 ID）或行可能被删除（撤回过滤）时，标记过期，下次查找前重建。
    // 一次只来几条时（最常见：实时收一条、自己发一条），建表反而比扫一遍慢，仍按原来的方式逐行比较。
    BOOL qxqUseIndex = messages.count > 4;
    NSMutableDictionary<NSNumber *, FootChatMessageModel *> *qxqUidIndex = [[NSMutableDictionary alloc] init];
    NSMutableDictionary<NSNumber *, FootChatMessageModel *> *qxqIdIndex = [[NSMutableDictionary alloc] init];
    NSMapTable<FootChatMessageModel *, NSNumber *> *qxqOrder = [[NSMapTable alloc] initWithKeyOptions:NSPointerFunctionsStrongMemory | NSPointerFunctionsObjectPointerPersonality valueOptions:NSPointerFunctionsStrongMemory capacity:0];
    NSInteger qxqHeadOrder = 0;
    NSInteger qxqTailOrder = -1;
    BOOL qxqIndexStale = YES;
    // 同一个 ID 只记第一次出现的行（与原来顺序扫描、先碰到先命中一致）
    void (^qxqIndexModel)(FootChatMessageModel *, NSInteger) = ^(FootChatMessageModel *m, NSInteger order) {
        if (!qxqUseIndex) return;
        [qxqOrder setObject:@(order) forKey:m];
        if (m.message.messageUid != 0 && !qxqUidIndex[@(m.message.messageUid)]) {
            qxqUidIndex[@(m.message.messageUid)] = m;
        }
        if (m.message.messageId != 0 && !qxqIdIndex[@(m.message.messageId)]) {
            qxqIdIndex[@(m.message.messageId)] = m;
        }
    };
    for (int i = 0; i < messages.count; i++) {
        FootChatMessage *message = [messages objectAtIndex:i];
        
        if (![message.conversation isEqual:self.conversation]) {
            continue;
        }
        
        if ([message.content isKindOfClass:[FootChatTypingMessageContent class]] && message.direction == MessageDirection_Receive) {
            FootChatTypingMessageContent *content = (FootChatTypingMessageContent *)message.content;
            [self showUser:message.fromUser typing:content.type];
            continue;
        }
        
        if(message.direction == MessageDirection_Receive) {
            [self removeUserTyping:message.fromUser];
        }
        
        if (message.messageId == 0) {
            continue;
        }
        if (message.messageId > 0 &&
            [message.content isKindOfClass:[FootChatStickerMessageContent class]] &&
            [self updateLocalStickerPreviewWithMessage:message]) {
            qxqIndexStale = YES; // 表情预览那行换成了正式消息，ID 变了
            continue;
        }
        FootChatMessageModel *qxqHit = nil;
        if (qxqUseIndex) {
            if (qxqIndexStale) {
                [qxqUidIndex removeAllObjects];
                [qxqIdIndex removeAllObjects];
                [qxqOrder removeAllObjects];
                NSInteger order = 0;
                for (FootChatMessageModel *m in self.modelList) {
                    qxqIndexModel(m, order++);
                }
                qxqHeadOrder = 0;
                qxqTailOrder = order - 1;
                qxqIndexStale = NO;
            }
            FootChatMessageModel *qxqUidHit = message.messageUid != 0 ? qxqUidIndex[@(message.messageUid)] : nil;
            FootChatMessageModel *qxqIdHit = qxqIdIndex[@(message.messageId)];
            qxqHit = qxqUidHit ?: qxqIdHit;
            if (qxqUidHit && qxqIdHit && qxqUidHit != qxqIdHit &&
                [[qxqOrder objectForKey:qxqIdHit] integerValue] < [[qxqOrder objectForKey:qxqUidHit] integerValue]) {
                qxqHit = qxqIdHit;
            }
        } else {
            for (FootChatMessageModel *model in self.modelList) {
                BOOL hasSameUid = model.message.messageUid != 0 && model.message.messageUid == message.messageUid;
                BOOL hasSameLocalId = model.message.messageId == message.messageId;
                if (hasSameUid || hasSameLocalId) {
                    qxqHit = model;
                    break;
                }
            }
        }
        BOOL duplcated = NO;
        if (qxqHit) {
            long long qxqOldUid = qxqHit.message.messageUid;
            long qxqOldId = qxqHit.message.messageId;
            if (!FootChatMergeOutgoingMediaEcho(qxqHit, message)) {
                qxqHit.message.content = message.content;
                duplicateNeedsRefresh = YES;
            }
            if (qxqHit.message.messageUid != qxqOldUid || qxqHit.message.messageId != qxqOldId) {
                qxqIndexStale = YES; // 发送回推写入了服务器 ID
            }
            duplcated = YES;
        }
        if (duplcated) {
            continue;
        }
        
        count++;
        
        if (newMessage) {
            BOOL showTime = YES;
            if (self.modelList.count > 0 && (message.serverTime -  (self.modelList[self.modelList.count - 1]).message.serverTime < 60 * 1000)) {
                showTime = NO;
            }
            FootChatMessageModel *model = [FootChatMessageModel modelOf:message showName:message.direction == MessageDirection_Receive && self.showAlias showTime:showTime];
            model.selecting = self.multiSelecting;
            model.selected = [self.selectedMessageIds containsObject:@(message.messageId)];
            model.deliveryDict = self.deliveryDict;
            model.readDict = self.readDict;
            [self.modelList addObject:model];
            qxqIndexModel(model, ++qxqTailOrder);
            if (self.conversation.type == Group_Type && [message.content isKindOfClass:[FootChatModifyGroupAliasNotificationContent class]]) {
                [modifiedAliasUsers addObject:message.fromUser];
            }
            
            [self.nMsgSet addObject:@(message.messageId)];
        } else {
            if (self.modelList.count > 0 && (self.modelList[0].message.serverTime - message.serverTime < 60 * 1000) && i != 0) {
                self.modelList[0].showTimeLabel = NO;
            }
            FootChatMessageModel *model = [FootChatMessageModel modelOf:message showName:message.direction == MessageDirection_Receive&&self.showAlias showTime:YES];
            if (self.firstUnreadMessageId && message.messageId == self.firstUnreadMessageId) {
                model.lastReadMessage = YES;
            }
            model.selecting = self.multiSelecting;
            model.selected = [self.selectedMessageIds containsObject:@(message.messageId)];
            model.deliveryDict = self.deliveryDict;
            model.readDict = self.readDict;
            [self.modelList insertObject:model atIndex:0];
            qxqIndexModel(model, --qxqHeadOrder);
        }
    }
    
    if (count > 0) {
        [self stopShowTyping];
    }
    if (count == 0 && !duplicateNeedsRefresh) {
        return;
    }
    
    [self.collectionView reloadData];
    
    if (newMessage || self.modelList.count == messages.count) {
        if(self.isAtButtom) {
            forceButtom = true;
        }
    } else {
        CGFloat offset = 0;
        for (int i = 0; i < count; i++) {
            CGSize size = [self collectionView:self.collectionView layout:self.collectionView.collectionViewLayout sizeForItemAtIndexPath:[NSIndexPath indexPathForRow:i inSection:0]];
            offset += size.height;
        }
        self.collectionView.contentOffset = CGPointMake(0, offset);
        
        [UIView animateWithDuration:0.2 animations:^{
            self.collectionView.contentOffset = CGPointMake(0, offset - 20);
        }];
    }
    
    if (highlightId > 0) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            int row = -1;
     for (int i = 0; i < self.modelList.count; i++) {
         FootChatMessageModel *model = self.modelList[i];
  if (model.message.messageId == highlightId) {
      row = i;
      model.highlighted = YES;
      break;
  }
     }
     // 2026-11-11 目标不在列表里时不再滚到第 0 行（原来会跳到顶部，看起来像"没定位"）
     if (row < 0) return;
            if ([self.collectionView.indexPathsForVisibleItems containsObject:[NSIndexPath indexPathForRow:row inSection:0]]) {
                [self.collectionView reloadItemsAtIndexPaths:@[[NSIndexPath indexPathForRow:row inSection:0]]];
            } else {
                [self.collectionView scrollToItemAtIndexPath:[NSIndexPath indexPathForRow:row inSection:0] atScrollPosition:UICollectionViewScrollPositionCenteredVertically animated:NO];
            }
        });
    } else if (forceButtom) {
        [self scrollToBottom:YES];
    }
    
    if (modifiedAliasUsers.count) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            NSArray<NSIndexPath *> *visibleItems = self.collectionView.indexPathsForVisibleItems;
            NSMutableArray *needUpdateItems = [[NSMutableArray alloc] init];
            for (NSIndexPath *item in visibleItems) {
                FootChatMessageModel *model = [self.modelList objectAtIndex:item.row];
                if ([modifiedAliasUsers containsObject:model.message.fromUser]) {
                    [needUpdateItems addObject:item];
                }
            }
            if (needUpdateItems.count) {
                [self.collectionView reloadItemsAtIndexPaths:needUpdateItems];
            }
        });
        
    }
    
    if (newMessage && !self.isAtButtom && self.nMsgSet.count > 0) {
        [self showNewMsgTip];
    } else {
        [self dismissNewMsgTip];
    }
}

- (void)showNewMsgTip {
    [self.newMsgTipButton setTitle:[NSString stringWithFormat:@"%ld", self.nMsgSet.count] forState:UIControlStateNormal];
    self.newMsgTipButton.hidden = NO;
}

- (void)dismissNewMsgTip {
    [self.nMsgSet removeAllObjects];
    _newMsgTipButton.hidden = YES;
}

- (UIButton *)newMsgTipButton {
    if (!_newMsgTipButton) {
        _newMsgTipButton = [[UIButton alloc] initWithFrame:CGRectMake(self.view.bounds.size.width - 36, self.chatInputBar.frame.origin.y - 40, 24, 24)];
        _newMsgTipButton.layer.cornerRadius = 12;
        _newMsgTipButton.titleLabel.font = [UIFont systemFontOfSize:8];
        _newMsgTipButton.layer.borderColor = [UIColor blackColor].CGColor;
        _newMsgTipButton.backgroundColor = [UIColor blueColor];
        [_newMsgTipButton addTarget:self action:@selector(onNewMsgTipBtn:) forControlEvents:UIControlEventTouchUpInside];
        [_newMsgTipButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        [self.backgroundView addSubview:_newMsgTipButton];
    }
    return _newMsgTipButton;;
}
- (void)onNewMsgTipBtn:(id)sender {
    self.isAtButtom = YES;
    [self scrollToBottom:YES];
}
- (FootChatMessageModel *)modelOfMessage:(long)messageId {
    if (messageId == 0) {
        return nil;
    }
    for (FootChatMessageModel *model in self.modelList) {
        if (model.message.messageId == messageId) {
            return model;
        }
    }
    return nil;
}

- (void)stopPlayer {
    if (self.player && [self.player isPlaying]) {
        [self.player stop];
        if ([self.playTimer isValid]) {
            [self.playTimer invalidate];
            self.playTimer = nil;
        }
    }
    [self modelOfMessage:self.playingMessageId].voicePlaying = NO;
    self.playingMessageId = 0;
    [[NSNotificationCenter defaultCenter] postNotificationName:kVoiceMessagePlayStoped object:nil];
}

-(void)prepardToPlay:(FootChatMessageModel *)model {
    
    if (self.playingMessageId == model.message.messageId) {
        [self stopPlayer];
    } else {
        [self stopPlayer];
        
        self.playingMessageId = model.message.messageId;
        
        FootChatSoundMessageContent *soundContent = (FootChatSoundMessageContent *)model.message.content;
        if (soundContent.localPath.length == 0 || ![FootChatUIKitUtilities isFileExist:soundContent.localPath]) {
            __weak typeof(self) weakSelf = self;
            
            BOOL isDownloading = [[FootChatMediaMessageDownloader sharedDownloader] tryDownload:model.message success:^(long long messageUid, NSString *localPath) {
                model.mediaDownloading = NO;
                [weakSelf startPlay:model];
            } error:^(long long messageUid, int error_code) {
                model.mediaDownloading = NO;
            }];
            
            if (isDownloading) {
                model.mediaDownloading = YES;
            }
            
        } else {
            [self startPlay:model];
        }
        
    }
}

-(void)startPlay:(FootChatMessageModel *)model {
    if(model.message.conversation.type == SecretChat_Type) {
        [[FootChatIMService sharedWFCIMService] setMediaMessagePlayed:model.message.messageId];
        model.message.status = Message_Status_Played;
        [self.collectionView reloadData];
    }
    
    if ([model.message.content isKindOfClass:[FootChatSoundMessageContent class]]) {
        // Setup audio session
        AVAudioSession *session = [AVAudioSession sharedInstance];
        [session setCategory:AVAudioSessionCategoryPlayAndRecord withOptions:AVAudioSessionCategoryOptionAllowBluetooth | AVAudioSessionCategoryOptionDefaultToSpeaker error:nil];
        
        [session overrideOutputAudioPort:AVAudioSessionPortOverrideSpeaker
                                   error:nil];
        
    
        
        FootChatSoundMessageContent *snc = (FootChatSoundMessageContent *)model.message.content;
        NSError *error = nil;
        if(model.message.conversation.type == SecretChat_Type) {
            NSData *data = [NSData dataWithContentsOfFile:([snc.localPath hasPrefix:@"file://"] ? [NSURL URLWithString:snc.localPath].path : snc.localPath)]; // 旧数据 localPath 可能是 file:// 形式
            data = [[FootChatIMService sharedWFCIMService] decodeSecretChat:model.message.conversation.target mediaData:data];
            if (![@"mp3" isEqualToString:[snc.localPath pathExtension]]) {
                NSString *cacheDir = [[FootChatConfigManager globalManager] cachePathOf:model.message.conversation mediaType:0];
                NSString *savedPath = [cacheDir stringByAppendingPathComponent:[NSString stringWithFormat:@"media_%lld_tmp", model.message.messageUid]];
                [data writeToFile:savedPath atomically:YES];
                data = [[FootChatIMService sharedWFCIMService] getWavData:savedPath];
                [[NSFileManager defaultManager] removeItemAtPath:savedPath error:nil];
            }
            self.player = [[AVAudioPlayer alloc] initWithData:data error:&error];
        } else {
            self.player = [[AVAudioPlayer alloc] initWithData:[snc getWavData] error:&error];
        }
        [self.player setDelegate:self];
        [self.player prepareToPlay];
        [self.player play];
        model.voicePlaying = YES;
        [[NSNotificationCenter defaultCenter] postNotificationName:kVoiceMessageStartPlaying object:@(self.playingMessageId)];
    } else if([model.message.content isKindOfClass:[FootChatVideoMessageContent class]]) {
        [self.view makeToast:@"视频播放已关闭"];
    }
    
}

#pragma mark - UICollectionViewDataSource
- (NSInteger)collectionView:(UICollectionView *)collectionView numberOfItemsInSection:(NSInteger)section {
    return self.modelList.count;
}

// The cell that is returned must be retrieved from a call to -dequeueReusableCellWithReuseIdentifier:forIndexPath:
- (__kindof UICollectionViewCell *)collectionView:(UICollectionView *)collectionView cellForItemAtIndexPath:(NSIndexPath *)indexPath {
    FootChatMessageModel *model = nil;
    if(indexPath.row < self.modelList.count) {
        model = self.modelList[indexPath.row];
    }
    NSString *objName = [NSString stringWithFormat:@"%d", [model.message.content.class getContentType]];
    
    FootChatMessageCellBase *cell = nil;
    if(![self.cellContentDict objectForKey:@([model.message.content.class getContentType])]) {
        cell = [collectionView dequeueReusableCellWithReuseIdentifier:[NSString stringWithFormat:@"%d", [FootChatUnknownMessageContent getContentType]] forIndexPath:indexPath];
    } else {
        cell = [collectionView dequeueReusableCellWithReuseIdentifier:objName forIndexPath:indexPath];
    }
    
    cell.delegate = self;
    
    [[NSNotificationCenter defaultCenter] removeObserver:cell];
    cell.model = model;
    
    return cell;
}

- (UICollectionReusableView *) collectionView:(UICollectionView *)collectionView viewForSupplementaryElementOfKind:(NSString *)kind atIndexPath:(NSIndexPath *)indexPath
{
//    if ([kind isEqualToString:UICollectionElementKindSectionHeader]) {
//        if(!self.headerView) {
//            self.headerView = [collectionView dequeueReusableSupplementaryViewOfKind:kind withReuseIdentifier:@"HeaderView" forIndexPath:indexPath];
//            self.headerActivityView.center = CGPointMake(self.headerView.bounds.size.width/2, self.headerView.bounds.size.height/2);
//            [self.headerView addSubview:self.headerActivityView];
//        }
//        return self.headerView;
//    } else {
//        if(!self.footerView) {
//            self.footerView = [collectionView dequeueReusableSupplementaryViewOfKind:kind withReuseIdentifier:@"FooterView" forIndexPath:indexPath];
//            self.footerActivityView.center = CGPointMake(self.footerView.bounds.size.width/2, self.footerView.bounds.size.height/2);
//            [self.footerView addSubview:self.footerActivityView];
//        }
//        return self.footerView;
//    }
    if ([kind isEqualToString:UICollectionElementKindSectionHeader]) {
        UICollectionReusableView *headerView = [collectionView dequeueReusableSupplementaryViewOfKind:kind withReuseIdentifier:@"HeaderView" forIndexPath:indexPath];
        self.headerActivityView.center = CGPointMake(headerView.bounds.size.width / 2, headerView.bounds.size.height / 2);
        [headerView addSubview:self.headerActivityView];
        return headerView;
    } else if ([kind isEqualToString:UICollectionElementKindSectionFooter]) {
        UICollectionReusableView *footerView = [collectionView dequeueReusableSupplementaryViewOfKind:kind withReuseIdentifier:@"FooterView" forIndexPath:indexPath];
        self.footerActivityView.center = CGPointMake(footerView.bounds.size.width / 2, footerView.bounds.size.height / 2);
        [footerView addSubview:self.footerActivityView];
        return footerView;
    }
    return nil;
}

#pragma mark -UICollectionViewDelegate
- (void)collectionView:(UICollectionView *)collectionView willDisplayCell:(UICollectionViewCell *)cell forItemAtIndexPath:(NSIndexPath *)indexPath {
    // 2026-11-16 同 FootChatMessageVC：modelList 被清空/截短时 CollectionView 仍会回调这里，直接下标会崩（Rustrak QXQ-IOS-1-8）。
    if (indexPath.row >= self.modelList.count) {
        return;
    }
    FootChatMessageModel *model = self.modelList[indexPath.row];

    if (self.mentionedMsgs.count) {
        for (FootChatMessage *msg in self.mentionedMsgs) {
            if (msg.messageId == model.message.messageId) {
                [self.mentionedMsgs removeObject:msg];
                if (!self.mentionedMsgs.count) {
                    [self dismissMentionedLabel];
                } else {
                    [self showMentionedLabel];
                }
                break;
            }
        }
    }
    
    if (self.unreadMessageCount) {
        if (self.firstUnreadMessageId >= model.message.messageId) {
            self.unreadMessageCount = 0;
            self.firstUnreadMessageId = 0;
            [self dismissUnreadLabel];
        }
    }
    
    if (self.nMsgSet.count) {
        if ([self.nMsgSet containsObject:@(model.message.messageId)]) {
            [self.nMsgSet removeObject:@(model.message.messageId)];
            if (self.nMsgSet.count) {
                [self showNewMsgTip];
            } else {
                [self dismissNewMsgTip];
            }
        }
    }
}

#pragma mark - UICollectionViewDelegateFlowLayout
- (CGSize)collectionView:(UICollectionView *)collectionView layout:(UICollectionViewLayout*)collectionViewLayout sizeForItemAtIndexPath:(NSIndexPath *)indexPath {
    
    FootChatMessageModel *model = self.modelList[indexPath.row];
    Class cellCls = self.cellContentDict[@([[model.message.content class] getContentType])];
    if (!cellCls) {
        cellCls = self.cellContentDict[@([[FootChatUnknownMessageContent class] getContentType])];
    }
    return [cellCls sizeForCell:model withViewWidth:self.collectionView.frame.size.width];
}

#pragma mark - MessageCellDelegate
- (void)didTapMessageCell:(FootChatMessageCellBase *)cell withModel:(FootChatMessageModel *)model {
    if ([model.message.content isKindOfClass:[FootChatImageMessageContent class]] || [model.message.content isKindOfClass:[FootChatVideoMessageContent class]]) {
        if(self.conversation.type == SecretChat_Type) {
            typeof(self) ws = self;
            __block MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:self.view animated:YES];
            hud.label.text = @"加载中";
            dispatch_async(dispatch_get_global_queue(0, 0), ^{
                FootChatMediaMessageContent *mediaContent = (FootChatMediaMessageContent *)model.message.content;
                NSData *data = [NSData dataWithContentsOfURL:[NSURL URLWithString:mediaContent.remoteUrl]];
                data = [[FootChatIMService sharedWFCIMService] decodeSecretChat:model.message.conversation.target mediaData:data];
                if([model.message.content isKindOfClass:[FootChatImageMessageContent class]]) {
                    UIImage *image = [UIImage imageWithData:data];
                    dispatch_async(dispatch_get_main_queue(), ^{
                        if(image) {
                            [[FootChatIMService sharedWFCIMService] setMediaMessagePlayed:model.message.messageId];
                            [hud hideAnimated:YES];
                            FootChatImagePreviewViewController *previewVC = [[FootChatImagePreviewViewController alloc] init];
                            previewVC.image = image;
                            [ws.navigationController presentViewController:previewVC animated:YES completion:nil];
                        } else {
                            hud.mode = MBProgressHUDModeText;
                            hud.label.text = @"加载失败";
                            [hud hideAnimated:YES afterDelay:1.f];
                        }
                    });
                } else {
                    //Todo play video
                }
            });
        } else {
            if (self.conversation.type == Chatroom_Type) {
                NSMutableArray *imageMsgs = [[NSMutableArray alloc] init];
                for (FootChatMessageModel *msgModle in self.modelList) {
                    if ([msgModle.message.content isKindOfClass:[FootChatImageMessageContent class]] || [msgModle.message.content isKindOfClass:[FootChatVideoMessageContent class]]) {
                        [imageMsgs addObject:msgModle.message];
                    }
                }
                self.imageMsgs = imageMsgs;
            } else {
                self.imageMsgs = [[FootChatIMService sharedWFCIMService] getMessages:self.conversation contentTypes:@[@(MESSAGE_CONTENT_TYPE_IMAGE), @(MESSAGE_CONTENT_TYPE_VIDEO)] from:0 count:100 withUser:self.privateChatUser];
            }
            
            int i;
            for (i = 0; i < self.imageMsgs.count; i++) {
                if ([self.imageMsgs objectAtIndex:i].messageId == model.message.messageId) {
                    break;
                }
            }
            if (i == self.imageMsgs.count) {
                i = 0;
            }
            
            MWPhotoBrowser *browser = [[MWPhotoBrowser alloc] initWithDelegate:self];
            browser.displayActionButton = YES;
            browser.displayNavArrows = NO;
            browser.displaySelectionButtons = NO;
            browser.alwaysShowControls = NO;
            browser.zoomPhotosToFill = NO;
            browser.enableGrid = YES;
            browser.startOnGrid = NO;
            browser.enableSwipeToDismiss = NO;
            if([model.message.content isKindOfClass:[FootChatVideoMessageContent class]]) {
                browser.autoPlayOnAppear = YES;
            } else {
                browser.autoPlayOnAppear = NO;
            }
            
            [browser setCurrentPhotoIndex:i];
            [self.navigationController pushViewController:browser animated:YES];
        }
    } else if([model.message.content isKindOfClass:[FootChatSoundMessageContent class]]) {
        if (model.message.direction == MessageDirection_Receive && model.message.status != Message_Status_Played) {
            if(model.message.conversation.type != SecretChat_Type) {
                [[FootChatIMService sharedWFCIMService] setMediaMessagePlayed:model.message.messageId];
                model.message.status = Message_Status_Played;
                [self.collectionView reloadItemsAtIndexPaths:@[[self.collectionView indexPathForCell:cell]]];
            }
        }
        
        [self prepardToPlay:model];
    } else if([model.message.content isKindOfClass:[FootChatLocationMessageContent class]]) {
        FootChatLocationMessageContent *locContent = (FootChatLocationMessageContent *)model.message.content;
        WDCARLocationViewController *vc = [[WDCARLocationViewController alloc] initWithLocationPoint:[[WDCARLocationPoint alloc] initWithCoordinate:locContent.coordinate andTitle:locContent.title]];
        [self.navigationController pushViewController:vc animated:YES];
    } else if ([model.message.content isKindOfClass:[FootChatFileMessageContent class]]) {
        FootChatFileMessageContent *fileContent = (FootChatFileMessageContent *)model.message.content;
        
        __weak typeof(self)ws = self;
        [[FootChatIMService sharedWFCIMService] getAuthorizedMediaUrl:model.message.messageUid mediaType:Media_Type_FILE mediaPath:fileContent.remoteUrl success:^(NSString *authorizedUrl, NSString *backupUrl) {
            FootChatBrowserVC *bvc = [[FootChatBrowserVC alloc] init];
            bvc.url = authorizedUrl;
            [ws.navigationController pushViewController:bvc animated:YES];
        } error:^(int error_code) {
            FootChatBrowserVC *bvc = [[FootChatBrowserVC alloc] init];
            bvc.url = fileContent.remoteUrl;
            [ws.navigationController pushViewController:bvc animated:YES];
        }];
    } else if ([model.message.content isKindOfClass:[FootChatCallStartMessageContent class]]) {
        // voip: didTouchVideoBtn removed
    } else if([model.message.content isKindOfClass:[FootChatConferenceInviteMessageContent class]]) {
        // channel feature removed
        FootChatCardMessageContent *card = (FootChatCardMessageContent *)model.message.content;
        
        if (card.type == CardType_User) {
            FootChatUserInfo *userInfo = [[FootChatUserStore sharedManager] getUserInfo:card.targetId];

        } else if(card.type == CardType_Group) {
            FootChatGroupInfoVC *vc2 = [[FootChatGroupInfoVC alloc] init];
            vc2.groupId = card.targetId;
            vc2.hidesBottomBarWhenPushed = YES;
            [self.navigationController pushViewController:vc2 animated:YES];
        } // CardType_Channel removed
    } else if([model.message.content isKindOfClass:[FootChatCompositeMessageContent class]]) {
        FootChatCompositeMessageVC *vc = [[FootChatCompositeMessageVC alloc] init];
        vc.message = model.message;
        [self.navigationController pushViewController:vc animated:YES];
    } else if([model.message.content isKindOfClass:[FootChatLinkMessageContent class]]) {
        FootChatLinkMessageContent *content = (FootChatLinkMessageContent *)model.message.content;
        FootChatBrowserVC *bvc = [[FootChatBrowserVC alloc] init];
        bvc.url = content.url;
        [self.navigationController pushViewController:bvc animated:YES];
    } else if([model.message.content isKindOfClass:FootChatRichNotificationMessageContent.class]) {
        FootChatRichNotificationMessageContent *richNotification = (FootChatRichNotificationMessageContent *)model.message.content;
        if(richNotification.exUrl.length) {
            FootChatBrowserVC *bvc = [[FootChatBrowserVC alloc] init];
            bvc.url = richNotification.exUrl;
            [self.navigationController pushViewController:bvc animated:YES];
        }
    }
}

- (MBProgressHUD *)startProgress:(NSString *)text {
    MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:self.view animated:YES];
    hud.label.text = text;
    [hud showAnimated:YES];
    return hud;
}

- (MBProgressHUD *)stopProgress:(MBProgressHUD *)hud finishText:(NSString *)text {
    [hud hideAnimated:YES];
    if(text) {
        hud = [MBProgressHUD showHUDAddedTo:self.view animated:YES];
        hud.mode = MBProgressHUDModeText;
        hud.label.text = text;
        [hud hideAnimated:YES afterDelay:1.f];
    }
    return hud;
}


- (void)didDoubleTapMessageCell:(FootChatMessageCellBase *)cell withModel:(FootChatMessageModel *)model {
    if ([model.message.content isKindOfClass:[FootChatTextMessageContent class]]) {
        FootChatTextMessageContent *txtMsgContent = (FootChatTextMessageContent *)model.message.content;
        [self.chatInputBar resetInputBarStatue];
        
        UIView *textContainer = [[UIView alloc] initWithFrame:[UIScreen mainScreen].bounds];
        textContainer.backgroundColor = self.view.backgroundColor;
        
        UITextView *textView = [[UITextView alloc] initWithFrame:CGRectMake(0, [FootChatUIKitUtilities wf_navigationFullHeight], [UIScreen mainScreen].bounds.size.width, [UIScreen mainScreen].bounds.size.height - [FootChatUIKitUtilities wf_navigationFullHeight] - [FootChatUIKitUtilities wf_safeDistanceBottom])];
         textView.text = txtMsgContent.text;
        textView.textAlignment = NSTextAlignmentCenter;
        textView.font = [UIFont systemFontOfSize:28];
        textView.editable = NO;
        textView.backgroundColor = self.view.backgroundColor;
        
        [textContainer addSubview:textView];
        [textView addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(didTapTextMessageDetailView:)]];
        [[UIApplication sharedApplication].keyWindow addSubview:textContainer];
    }
}

- (void)didTapArticleCell:(FootChatMessageCellBase *)cell withModel:(FootChatMessageModel *)model withArticle:(FootChatArticle *)article {
    FootChatBrowserVC *bvc = [[FootChatBrowserVC alloc] init];
    bvc.url = article.url;
    [self.navigationController pushViewController:bvc animated:YES];
}

- (void)didTapTextMessageDetailView:(id)sender {
    if ([sender isKindOfClass:[UIGestureRecognizer class]]) {
        UIGestureRecognizer *gesture = (UIGestureRecognizer *)sender;
        [gesture.view.superview removeFromSuperview];
    }
    NSLog(@"close windows");
}

- (void)didTapMessagePortrait:(FootChatMessageCellBase *)cell withModel:(FootChatMessageModel *)model {
    if(self.conversation.type == Group_Type) {
        if (self.targetGroup.privateChat) {
            if (![self.targetGroup.owner isEqualToString:model.message.fromUser] && ![self.targetGroup.owner isEqualToString:[FootChatNetworkService sharedInstance].userId]) {
                FootChatGroupMember *gm = [[FootChatGroupStore sharedManager] getGroupMember:self.conversation.target memberId:[FootChatNetworkService sharedInstance].userId];
                if (gm.type != Member_Type_Manager) {
                    FootChatGroupMember *gm = [[FootChatGroupStore sharedManager] getGroupMember:self.conversation.target memberId:model.message.fromUser];
                    if (gm.type != Member_Type_Manager) {
                        [self.view makeToast:@"管理员关闭了群组私聊权限" duration:1 position:CSToastPositionCenter];
                        return;
                    }
                }
            }
        }
    } else if(self.conversation.type == Channel_Type && model.message.direction == MessageDirection_Receive) {
    }
    

}

- (void)didLongPressMessageCell:(FootChatMessageCellBase *)cell withModel:(FootChatMessageModel *)model {
    if ([cell isKindOfClass:[FootChatMessageCellBase class]]) {
        //        if (!self.isFirstResponder) {
        //            [self becomeFirstResponder];
        //        }
        
        [self displayMenu:(FootChatMessageCellBase *)cell];
    }
}

- (void)didLongPressMessagePortrait:(FootChatMessageCellBase *)cell withModel:(FootChatMessageModel *)model {
    if (self.conversation.type == Group_Type) {
        if (model.message.direction == MessageDirection_Receive) {
            FootChatUserInfo *sender = [[FootChatUserStore sharedManager] getUserInfo:model.message.fromUser inGroup:self.conversation.target];
            NSString *userName = sender.groupAlias.length ? sender.groupAlias : sender.displayName;
            [self.chatInputBar appendMention:model.message.fromUser name:userName];
        }
    } else if(self.conversation.type == Channel_Type) {
        FootChatChannelInfo *channelInfo = [[FootChatIMService sharedWFCIMService] getChannelInfo:self.conversation.target refresh:NO];
        if ([channelInfo.owner isEqualToString:[FootChatNetworkService sharedInstance].userId]) {
            UIAlertController *alertController = [UIAlertController alertControllerWithTitle:nil message:nil preferredStyle:UIAlertControllerStyleActionSheet];
            
            UIAlertAction *cancelAction = [UIAlertAction actionWithTitle:WFCString(@"Cancel") style:UIAlertActionStyleCancel handler:nil];
            UIAlertAction *okAction = [UIAlertAction actionWithTitle:@"与订阅者私聊" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
                if (model.message.direction == MessageDirection_Receive) {
                    FootChatChannelInfo *channelInfo = [[FootChatIMService sharedWFCIMService] getChannelInfo:self.conversation.target refresh:NO];
                    if ([channelInfo.owner isEqualToString:[FootChatNetworkService sharedInstance].userId]) {
                        FootChatMessageListVC *mvc = [[FootChatMessageListVC alloc] init];
                        mvc.conversation = [FootChatConversation conversationWithType:self.conversation.type target:self.conversation.target line:self.conversation.line];
                        mvc.privateChatUser = model.message.fromUser;
                        [self.navigationController pushViewController:mvc animated:YES];
                    }
                }
                
            }];
            [alertController addAction:cancelAction];
            [alertController addAction:okAction];
            [self presentViewController:alertController animated:YES completion:nil];
        }
    }
}
- (void)didTapResendBtn:(FootChatMessageModel *)model {
    NSInteger index = [self.modelList indexOfObject:model];
    // 2026-11-22 多选图片/视频的占位消息（内容里还没有文件）：交给后台队列重新从相册读取，原地变回"发送中"。
    if (index != NSNotFound && [[QXQMediaSendQueue sharedQueue] resendPlaceholderMessage:model.message]) {
        model.message.status = Message_Status_Sending;
        [self.collectionView reloadItemsAtIndexPaths:@[[NSIndexPath indexPathForRow:index inSection:0]]];
        return;
    }
    if (index >= 0) {
        NSIndexPath *path = [NSIndexPath indexPathForRow:index inSection:0];
        [self.modelList removeObjectAtIndex:index];
        [self.collectionView deleteItemsAtIndexPaths:@[path]];
        [[FootChatIMService sharedWFCIMService] deleteMessage:model.message.messageId];
        [self sendMessage:model.message.content];
    }
}

- (void)didSelectUrl:(FootChatMessageCellBase *)cell withModel:(FootChatMessageModel *)model withUrl:(NSString *)urlString {
    FootChatBrowserVC *bvc = [[FootChatBrowserVC alloc] init];
    bvc.url = urlString;
    [self.navigationController pushViewController:bvc animated:YES];
}

- (void)didSelectPhoneNumber:(FootChatMessageCellBase *)cell withModel:(FootChatMessageModel *)model withPhoneNumber:(NSString *)phoneNumber {
    if(self.chatInputBar.inputBarStatus == ChatInputBarKeyboardStatus || self.chatInputBar.inputBarStatus == ChatInputBarEmojiStatus || self.chatInputBar.inputBarStatus == ChatInputBarPluginStatus) {
        self.chatInputBar.inputBarStatus = ChatInputBarDefaultStatus;
    }
    UIAlertController *alertController = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:WFCString(@"PhoneNumberHint"), phoneNumber] message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    
    UIAlertAction *cancelAction = [UIAlertAction actionWithTitle:WFCString(@"Cancel") style:UIAlertActionStyleCancel handler:nil];
    UIAlertAction *callAction = [UIAlertAction actionWithTitle:@"呼叫" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        NSURL *url = [[NSURL alloc] initWithString:[NSString stringWithFormat:@"telprompt:%@", phoneNumber]];
        [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:^(BOOL success) {
        }];

    }];
    
    UIAlertAction *copyAction = [UIAlertAction actionWithTitle:@"复制号码" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        UIPasteboard *pasteboard = [UIPasteboard generalPasteboard];
        pasteboard.string = phoneNumber;
    }];
    
    [alertController addAction:cancelAction];
    [alertController addAction:callAction];
    [alertController addAction:copyAction];
    //    [alertController addAction:addContactAction];
    [self presentViewController:alertController animated:YES completion:nil];
}
- (void)reeditRecalledMessage:(FootChatMessageCellBase *)cell withModel:(FootChatMessageModel *)model {
    FootChatRecallMessageContent *recall = (FootChatRecallMessageContent *)model.message.content;
    [self.chatInputBar appendText:recall.originalSearchableContent];
}

- (void)didTapReceiptView:(FootChatMessageCellBase *)cell withModel:(FootChatMessageModel *)model {
    FootChatReceiptVC *receipt = [[FootChatReceiptVC alloc] init];
    receipt.message = model.message;
    [self.navigationController pushViewController:receipt animated:YES];
}


- (void)showQuote:(FootChatQuoteInfo *)quoteInfo ofMessage:(FootChatMessage *)msg {
    if ([msg.content isKindOfClass:[FootChatTextMessageContent class]]) {
        FootChatTextMessageContent *txtContent = (FootChatTextMessageContent *)msg.content;
        
        [self.chatInputBar resetInputBarStatue];
        
        UIView *textContainer = [[UIView alloc] initWithFrame:[UIScreen mainScreen].bounds];
        textContainer.backgroundColor = self.view.backgroundColor;
        
        UITextView *textView = [[UITextView alloc] initWithFrame:CGRectMake(0, [FootChatUIKitUtilities wf_navigationFullHeight], [UIScreen mainScreen].bounds.size.width, [UIScreen mainScreen].bounds.size.height - [FootChatUIKitUtilities wf_navigationFullHeight] - [FootChatUIKitUtilities wf_safeDistanceBottom])];
         textView.text = txtContent.text;
        textView.textAlignment = NSTextAlignmentCenter;
        textView.font = [UIFont systemFontOfSize:28];
        textView.editable = NO;
        textView.backgroundColor = self.view.backgroundColor;
        
        [textContainer addSubview:textView];
        [textView addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(didTapTextMessageDetailView:)]];
        [[UIApplication sharedApplication].keyWindow addSubview:textContainer];
    } else if ([msg.content isKindOfClass:[FootChatImageMessageContent class]]) {
        self.imageMsgs = @[msg];
        MWPhotoBrowser *browser = [[MWPhotoBrowser alloc] initWithDelegate:self];
        browser.displayActionButton = YES;
        browser.displayNavArrows = NO;
        browser.displaySelectionButtons = NO;
        browser.alwaysShowControls = NO;
        browser.zoomPhotosToFill = YES;
        browser.enableGrid = NO;
        browser.startOnGrid = NO;
        browser.enableSwipeToDismiss = NO;
        browser.autoPlayOnAppear = NO;
        [browser setCurrentPhotoIndex:0];
        [self.navigationController pushViewController:browser animated:YES];
    } else if ([msg.content isKindOfClass:[FootChatLocationMessageContent class]]) {
        FootChatLocationMessageContent *locContent = (FootChatLocationMessageContent *)msg.content;
        WDCARLocationViewController *vc = [[WDCARLocationViewController alloc] initWithLocationPoint:[[WDCARLocationPoint alloc] initWithCoordinate:locContent.coordinate andTitle:locContent.title]];
        [self.navigationController pushViewController:vc animated:YES];
    } else if ([msg.content isKindOfClass:[FootChatFileMessageContent class]]) {
        FootChatFileMessageContent *fileContent = (FootChatFileMessageContent *)msg.content;
        
        __weak typeof(self)ws = self;
        [[FootChatIMService sharedWFCIMService] getAuthorizedMediaUrl:msg.messageUid mediaType:Media_Type_FILE mediaPath:fileContent.remoteUrl success:^(NSString *authorizedUrl, NSString *backupUrl) {
            FootChatBrowserVC *bvc = [[FootChatBrowserVC alloc] init];
            bvc.url = authorizedUrl;
            [ws.navigationController pushViewController:bvc animated:YES];
        } error:^(int error_code) {
            FootChatBrowserVC *bvc = [[FootChatBrowserVC alloc] init];
            bvc.url = fileContent.remoteUrl;
            [ws.navigationController pushViewController:bvc animated:YES];
        }];
    } else if ([msg.content isKindOfClass:[FootChatCardMessageContent class]]) {
        FootChatCardMessageContent *card = (FootChatCardMessageContent *)msg.content;
        
        if (card.type == CardType_User) {
 
        } else if(card.type == CardType_Group) {
            FootChatGroupInfoVC *vc2 = [[FootChatGroupInfoVC alloc] init];
            vc2.groupId = card.targetId;
            vc2.hidesBottomBarWhenPushed = YES;
            [self.navigationController pushViewController:vc2 animated:YES];
        } // CardType_Channel removed
    } else {
        //有些消息内容不能在当前页面显示，跳转到新的页面显示
//            if ([msg.content isKindOfClass:[FootChatSoundMessageContent class]])
//            if ([msg.content isKindOfClass:[FootChatStickerMessageContent class]])
//            if ([msg.content isKindOfClass:[FootChatVideoMessageContent class]])
        // FootChatQuoteVC *vc = [[FootChatQuoteVC alloc] init];
        // vc.messageUid = msg.messageUid;
        // [self.navigationController pushViewController:vc animated:YES];
        
    }
}
- (void)didTaptzboeuQuoteLabel:(FootChatMessageCellBase *)cell withModel:(FootChatMessageModel *)model {
    FootChatQuoteInfo *quoteInfo = [FootChatMessageCell quoteInfoForModel:model];
    if (quoteInfo) {
            __block FootChatMessage *msg = [[FootChatIMService sharedWFCIMService] getMessageByUid:quoteInfo.messageUid];
            if ([msg.content isKindOfClass:[FootChatRecallMessageContent class]]) {
                [self.view makeToast:@"消息不存在了！"];
                NSLog(@"msg not exist");
                return;
            }
            
            if(msg) {
                [self showQuote:quoteInfo ofMessage:msg];
            } else {
                [self.modelList enumerateObjectsUsingBlock:^(FootChatMessageModel * _Nonnull obj, NSUInteger idx, BOOL * _Nonnull stop) {
                    if(obj.message.messageUid == quoteInfo.messageUid) {
                        msg = obj.message;
                        *stop = YES;
                    }
                }];
                if(msg) {
                    [self showQuote:quoteInfo ofMessage:msg];
                } else {
                    __weak typeof(self)ws = self;
                    [[FootChatIMService sharedWFCIMService] getRemoteMessage:quoteInfo.messageUid success:^(FootChatMessage *message) {
                        if (!message.content || [message.content isKindOfClass:[FootChatRecallMessageContent class]]) {
                            [ws.view makeToast:@"消息不存在了！"];
                            NSLog(@"msg not exist");
                            return;
                        } else {
                            [ws showQuote:quoteInfo ofMessage:message];
                        }
                    } error:^(int error_code) {
                        if(error_code == 253) {
                            [ws.view makeToast:@"消息不存在了！"];
                        } else {
                            [ws.view makeToast:@"网络错误"];
                        }
                    }];
                }
            }
    }
    
}

#pragma mark - AVAudioPlayerDelegate
- (void)audioPlayerDidFinishPlaying:(AVAudioPlayer *)player successfully:(BOOL)flag {
    NSLog(@"player finished");
    [self stopPlayer];
}

- (void)audioPlayerDecodeErrorDidOccur:(AVAudioPlayer *)player error:(NSError *)error {
    NSLog(@"player decode error");
    [[[UIAlertView alloc] initWithTitle:@"警告" message:@"网络错误" delegate:nil cancelButtonTitle:@"确定" otherButtonTitles:nil, nil] show];
    [self stopPlayer];
}

#pragma mark - UIScrollViewDelegate
- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    
}

- (void)scrollViewWillBeginDragging:(UIScrollView *)scrollView {
    [self.chatInputBar resetInputBarStatue];
}

- (void)scrollViewWillEndDragging:(UIScrollView *)scrollView withVelocity:(CGPoint)velocity targetContentOffset:(inout CGPoint *)targetContentOffset {
    if (self.hasNewMessage && ceil(targetContentOffset->y)+1 >= ceil(scrollView.contentSize.height - scrollView.bounds.size.height)) {
        [self loadMoreMessage:NO completion:nil];
    }
    if (targetContentOffset->y <= 0 && self.hasMoreOld) {
        [self loadMoreMessage:YES completion:nil];
    }
    
    CGSize size = self.collectionView.contentSize;
    self.isAtButtom = (scrollView.bounds.size.height + targetContentOffset->y - size.height) > -5;
//    NSLog(@"is at buttom %d", self.isAtButtom);
}

- (void)scrollViewDidEndDragging:(UIScrollView *)scrollView willDecelerate:(BOOL)decelerate {
    
    
}
#pragma mark - ChatInputBarDelegate
- (void)imageDidCapture:(UIImage *)capturedImage fullImage:(BOOL)fullImage {
    [self imageDidCapture:capturedImage fullImage:fullImage extra:nil];
}

- (void)imageDidCapture:(UIImage *)capturedImage fullImage:(BOOL)fullImage extra:(NSString *)extra {
    if (!capturedImage) {
        return;
    }
    
    UInt64 recordTime = [[NSDate date] timeIntervalSince1970]*1000;
    NSString *cacheDir = [[FootChatConfigManager globalManager] cachePathOf:self.conversation mediaType:Media_Type_IMAGE];

    NSString *path = [cacheDir stringByAppendingPathComponent:[NSString stringWithFormat:@"img%lld.jpg", recordTime++]];
        
        
    FootChatImageMessageContent *imgContent = [FootChatImageMessageContent contentFrom:capturedImage cachePath:path fullImage:fullImage];
    imgContent.extra = extra;
    [self sendMessage:imgContent];
}

- (void)originalImageDataDidCapture:(NSData *)imageData
                              image:(UIImage *)image
                      fileExtension:(NSString *)fileExtension
                              extra:(NSString *)extra {
    NSString *cacheDirectory = [[FootChatConfigManager globalManager] cachePathOf:self.conversation
                                                                         mediaType:Media_Type_IMAGE];
    FootChatImageMessageContent *imgContent =
        [FootChatImageMessageContent contentFromOriginalData:imageData
                                                       image:image
                                               fileExtension:fileExtension
                                              cacheDirectory:cacheDirectory];
    if (!imgContent) {
        [self imageDidCapture:image fullImage:YES extra:extra];
        return;
    }
    imgContent.extra = extra;
    [self sendMessage:imgContent];
}

-(void)gifDidCapture:(NSData *)gifData {
    //save gif
    UInt64 recordTime = [[NSDate date] timeIntervalSince1970]*1000;
    NSString *cacheDir = [[FootChatConfigManager globalManager] cachePathOf:self.conversation mediaType:Media_Type_STICKER];
    NSString *filePath = [cacheDir stringByAppendingPathComponent:[NSString stringWithFormat:@"gif%lld.jpg", recordTime]];
    
    [gifData writeToFile:filePath atomically:YES];
    
    FootChatStickerMessageContent *stickerContent = [FootChatStickerMessageContent contentFrom:filePath];
    [self sendMessage:stickerContent];
}

// 2026-11-22 多选图片/视频走后台队列时取接收人（与 sendMessage: 里的 toUsers 一致）
- (NSArray<NSString *> *)mediaSendToUsers {
    return self.privateChatUser.length ? @[self.privateChatUser] : nil;
}

- (void)videoDidCapture:(NSString *)videoPath thumbnail:(UIImage *)image duration:(long)duration {
    [self videoDidCapture:videoPath thumbnail:image duration:duration extra:nil];
}

- (void)videoDidCapture:(NSString *)videoPath
              thumbnail:(UIImage *)image
               duration:(long)duration
                  extra:(NSString *)extra {
    FootChatVideoMessageContent *videoContent = [FootChatVideoMessageContent contentPath:videoPath thumbnail:image];
    videoContent.duration = duration;
    videoContent.extra = extra;
    [self sendMessage:videoContent];
}

- (void)imageDataDidSelect:(NSArray<UIImage *> *)selectedImages isFullImage:(BOOL)fullImage {
    dispatch_async(dispatch_get_global_queue(0, 0), ^{
        UInt64 recordTime = [[NSDate date] timeIntervalSince1970]*1000;
        NSString *cacheDir = [[FootChatConfigManager globalManager] cachePathOf:self.conversation mediaType:Media_Type_IMAGE];

        for (UIImage *image in selectedImages) {
            NSString *path = [cacheDir stringByAppendingPathComponent:[NSString stringWithFormat:@"img%lld.jpg", recordTime++]];
            
            FootChatImageMessageContent *imgContent = [FootChatImageMessageContent contentFrom:image cachePath:path];
            dispatch_sync(dispatch_get_main_queue(), ^{
                [self sendMessage:imgContent];
            });
            [NSThread sleepForTimeInterval:0.2];
        }
    });
}

- (void)didTapChannelMenu:(FootChatChannelMenu *)channelMenu {
    if ([channelMenu.type isEqualToString:@"view"] && channelMenu.url.length) {
        FootChatBrowserVC *bvc = [[FootChatBrowserVC alloc] init];
        bvc.url = channelMenu.url;
        [self.navigationController pushViewController:bvc animated:YES];
    } else if([channelMenu.type isEqualToString:@"miniprogram"] && channelMenu.appId.length) {
        //打开小程序。。。
    }
}

- (void)didTouchSend:(NSString *)stringContent withMentionInfos:(NSMutableArray<WFCUMetionInfo *> *)mentionInfos withQuoteInfo:(FootChatQuoteInfo *)quoteInfo {
    if (stringContent.length == 0) {
        return;
    }
    
    FootChatTextMessageContent *txtContent = [[FootChatTextMessageContent alloc] init];
    txtContent.text = stringContent;
    NSMutableArray *mentionTargets = [[NSMutableArray alloc] init];
    for (WFCUMetionInfo *mentionInfo in mentionInfos) {
        if (mentionInfo.mentionType == 2) {
            txtContent.mentionedType = 2;
            mentionTargets = nil;
            break;
        } else if(mentionInfo.mentionType == 1) {
            txtContent.mentionedType = 1;
            [mentionTargets addObject:mentionInfo.target];
        }
    }
    if (txtContent.mentionedType == 1) {
        txtContent.mentionedTargets = [mentionTargets copy];
    }
    txtContent.quoteInfo = quoteInfo;
    
    if(self.orignalDraft) {
        self.orignalDraft = nil;
        [[FootChatIMService sharedWFCIMService] setConversation:self.conversation draft:nil];
    }
    
    [self sendMessage:txtContent];
    
}

- (void)needSaveDraft {
    self.orignalDraft = self.chatInputBar.draft;
    [[FootChatIMService sharedWFCIMService] setConversation:self.conversation draft:self.orignalDraft];
}

- (void)recordDidEnd:(NSString *)dataUri duration:(long)duration error:(NSError *)error {
    NSString *cacheDir = [[FootChatConfigManager globalManager] cachePathOf:self.conversation mediaType:Media_Type_VOICE];

    UInt64 recordTime = [[NSDate date] timeIntervalSince1970]*1000;
    NSString *amrPath = [cacheDir stringByAppendingPathComponent:[NSString stringWithFormat:@"img%lld.amr", recordTime]];
    
    [self sendMessage:[FootChatSoundMessageContent soundMessageContentForWav:dataUri destinationAmrPath:amrPath duration:duration]];
}

- (BOOL)isEqualRect:(CGRect)first second:(CGRect)second {
    return first.origin.x == second.origin.x
       && first.origin.y == second.origin.y
       && first.size.width == second.size.width
       && first.size.height == second.size.height;
}

- (void)willChangeFrame:(CGRect)newFrame withDuration:(CGFloat)duration keyboardShowing:(BOOL)keyboardShowing {
    if (!self.isShowingKeyboard) {
        CGRect frame = self.collectionView.frame;
        CGFloat diff = MIN(frame.size.height, self.collectionView.contentSize.height) - newFrame.origin.y;
        if(diff > 0) {
            frame.origin.y = -diff;
        } else {
            frame = CGRectMake(0, 0, self.backgroundView.bounds.size.width, newFrame.origin.y);
        }
        if([self isEqualRect:frame second:self.collectionView.frame]) {
            return;
        }
        
        self.isShowingKeyboard = YES;
        [UIView animateWithDuration:duration animations:^{
            self.collectionView.frame = frame;
        } completion:^(BOOL finished) {
            self.collectionView.frame = CGRectMake(0, 0, self.backgroundView.bounds.size.width, newFrame.origin.y);
            
            if (keyboardShowing) {
                [self scrollToBottom:NO];
            }
            self.isShowingKeyboard = NO;
        }];
    } else {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(duration * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (self.collectionView.frame.size.height != newFrame.origin.y) {
                self.collectionView.frame = CGRectMake(0, 0, self.backgroundView.bounds.size.width, newFrame.origin.y);
                [self scrollToBottom:YES];
            }
        });
    }
    
}

- (UINavigationController *)requireNavi {
    return self.navigationController;
}

- (void)locationDidSelect:(CLLocationCoordinate2D)location locationName:(NSString *)locationName mapScreenShot:(UIImage *)mapScreenShot {
    FootChatLocationMessageContent *content = [FootChatLocationMessageContent contentWith:location title:locationName thumbnail:mapScreenShot];
    [self sendMessage:content];
}

- (void)didSelectFiles:(NSArray *)files {
    if(![[FootChatIMService sharedWFCIMService] isSupportBigFilesUpload]) {
        for (NSString *file in files) {
            FootChatFileMessageContent *content = [FootChatFileMessageContent fileMessageContentFromPath:file];
            if(content.size >= 100 * 1024 * 1024) {
                UIAlertController *alertController = [UIAlertController alertControllerWithTitle:@"警告" message:@"文件内容超大，无法发送！" preferredStyle:UIAlertControllerStyleAlert];
                
                UIAlertAction *actionCancel = [UIAlertAction actionWithTitle:WFCString(@"知道了") style:UIAlertActionStyleCancel handler:^(UIAlertAction *action) {
                    
                }];
                
                [alertController addAction:actionCancel];
                
                [self presentViewController:alertController animated:YES completion:nil];
                return;
            }
        }
    }
    
    for (NSString *file in files) {
        BOOL isDir = NO;
        [[NSFileManager defaultManager] fileExistsAtPath:file isDirectory:&isDir];
        if(isDir) {
            NSLog(@"file is directiory");
            UIAlertController *alertController = [UIAlertController alertControllerWithTitle:@"" message:[NSString stringWithFormat:@"无法发送文件夹: %@", file.lastPathComponent] preferredStyle:UIAlertControllerStyleAlert];
            
            UIAlertAction *actionCancel = [UIAlertAction actionWithTitle:WFCString(@"Cancel") style:UIAlertActionStyleCancel handler:^(UIAlertAction *action) {
                
            }];
            
            [alertController addAction:actionCancel];
            
            [self presentViewController:alertController animated:YES completion:nil];
            continue;;
        }
        
        FootChatFileMessageContent *content = [FootChatFileMessageContent fileMessageContentFromPath:file];
        [self sendMessage:content];
        [NSThread sleepForTimeInterval:0.05];
    }
}

- (void)saveStickerRemoteUrl:(FootChatStickerMessageContent *)stickerContent {
    if (stickerContent.localPath.length && [FootChatUIKitUtilities isFileExist:stickerContent.localPath] && stickerContent.remoteUrl.length) {
        if(self.conversation.type == SecretChat_Type) {
            [[NSUserDefaults standardUserDefaults] setObject:stickerContent.remoteUrl forKey:[NSString stringWithFormat:@"sticker_remote_for_sh_%@_%ld", self.conversation.target, stickerContent.localPath.hash]];
        } else {
            [[NSUserDefaults standardUserDefaults] setObject:stickerContent.remoteUrl forKey:[NSString stringWithFormat:@"sticker_remote_for_%ld", stickerContent.localPath.hash]];
        }
        
        [[NSUserDefaults standardUserDefaults] synchronize];
    }
}

- (void)appendLocalStickerPreviewForContent:(FootChatStickerMessageContent *)stickerContent {
    static long localStickerPreviewId = -100000000;
    FootChatMessage *message = [[FootChatMessage alloc] init];
    message.messageId = localStickerPreviewId--;
    message.messageUid = 0;
    message.conversation = self.conversation;
    message.fromUser = [FootChatNetworkService sharedInstance].userId;
    message.content = stickerContent;
    message.direction = MessageDirection_Send;
    message.status = Message_Status_Sending;
    message.serverTime = [[NSDate date] timeIntervalSince1970] * 1000;
    [self qxq_resetToLatestIfDetached]; // 2026-11-11 停在中间位置时先换成最新消息，避免发出的消息接在断层后面
    [self appendMessages:@[message] newMessage:YES highlightId:0 forceButtom:YES];
}

- (void)removeLocalStickerPreviewForContent:(FootChatStickerMessageContent *)stickerContent {
    if (!stickerContent.localPath.length) {
        return;
    }
    for (NSInteger i = self.modelList.count - 1; i >= 0; i--) {
        FootChatMessageModel *model = self.modelList[i];
        if (model.message.messageId >= 0 || ![model.message.content isKindOfClass:[FootChatStickerMessageContent class]]) {
            continue;
        }
        FootChatStickerMessageContent *localContent = (FootChatStickerMessageContent *)model.message.content;
        if ([localContent.localPath isEqualToString:stickerContent.localPath]) {
            [self.modelList removeObjectAtIndex:i];
            [self.collectionView reloadData];
            break;
        }
    }
}

- (BOOL)updateLocalStickerPreviewWithMessage:(FootChatMessage *)message {
    if (![message.content isKindOfClass:[FootChatStickerMessageContent class]]) {
        return NO;
    }
    FootChatStickerMessageContent *stickerContent = (FootChatStickerMessageContent *)message.content;
    NSInteger fallbackIndex = NSNotFound;
    for (NSInteger i = 0; i < self.modelList.count; i++) {
        FootChatMessageModel *model = self.modelList[i];
        if (model.message.messageId >= 0 || ![model.message.content isKindOfClass:[FootChatStickerMessageContent class]]) {
            continue;
        }
        if (fallbackIndex == NSNotFound) {
            fallbackIndex = i;
        }
        FootChatStickerMessageContent *localContent = (FootChatStickerMessageContent *)model.message.content;
        if (stickerContent.localPath.length && [localContent.localPath isEqualToString:stickerContent.localPath]) {
            model.message = message;
            [self.collectionView reloadItemsAtIndexPaths:@[[NSIndexPath indexPathForRow:i inSection:0]]];
            return YES;
        }
    }
    if (fallbackIndex != NSNotFound) {
        FootChatMessageModel *model = self.modelList[fallbackIndex];
        model.message = message;
        [self.collectionView reloadItemsAtIndexPaths:@[[NSIndexPath indexPathForRow:fallbackIndex inSection:0]]];
        return YES;
    }
    return NO;
}

- (void)didSelectSticker:(NSString *)stickerPath {
    FootChatStickerMessageContent * content = [FootChatStickerMessageContent contentFrom:stickerPath];
    NSString *remoteUrl;
    if(self.conversation.type == SecretChat_Type) {
        remoteUrl = [[NSUserDefaults standardUserDefaults] objectForKey:[NSString stringWithFormat:@"sticker_remote_for_sh_%@_%ld", self.conversation.target, stickerPath.hash]];
    } else {
        remoteUrl = [[NSUserDefaults standardUserDefaults] objectForKey:[NSString stringWithFormat:@"sticker_remote_for_%ld", stickerPath.hash]];
    }
    content.remoteUrl = remoteUrl;
    
    [self appendLocalStickerPreviewForContent:content];
    [self sendMessage:content];
}

- (void)onTyping:(FootChatTypingType)type {
    if (self.conversation.type == Single_Type || self.conversation.type == SecretChat_Type || self.conversation.type == Group_Type) {
        [self sendMessage:[FootChatTypingMessageContent contentType:type]];
    }
}

#pragma mark - UIGestureRecognizerDelegate
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gestureRecognizer {
    return self.navigationController.childViewControllers.count > 1;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)otherGestureRecognizer {
    return self.navigationController.viewControllers.count > 1;
}


#pragma mark - menu
- (void)displayMenu:(FootChatMessageCellBase *)baseCell {
    UIMenuController *menu = [UIMenuController sharedMenuController];
    
    UIMenuItem *deleteItem = [[UIMenuItem alloc]initWithTitle:@"删除" action:@selector(performDelete:)];
    UIMenuItem *cancelItem = [[UIMenuItem alloc]initWithTitle:WFCString(@"Cancel") action:@selector(performCancel:)];
    UIMenuItem *copyItem = [[UIMenuItem alloc]initWithTitle:@"复制" action:@selector(performCopy:)];
    UIMenuItem *forwardItem = [[UIMenuItem alloc]initWithTitle:@"转发" action:@selector(performForward:)];
    UIMenuItem *recallItem = [[UIMenuItem alloc]initWithTitle:@"撤回" action:@selector(performRecall:)];
    UIMenuItem *complainItem = [[UIMenuItem alloc]initWithTitle:@"投诉" action:@selector(performComplain:)];
    UIMenuItem *multiSelectItem = [[UIMenuItem alloc]initWithTitle:@"多选" action:@selector(performMultiSelect:)];
    UIMenuItem *quoteItem = [[UIMenuItem alloc]initWithTitle:@"引用" action:@selector(performQuote:)];
    UIMenuItem *favoriteItem = [[UIMenuItem alloc]initWithTitle:@"收藏" action:@selector(performFavorite:)];
    
    CGRect menuPos;
    if ([baseCell isKindOfClass:[FootChatMessageCell class]]) {
        FootChatMessageCell *msgCell = (FootChatMessageCell *)baseCell;
        menuPos = msgCell.tzboeuBubbleView.frame;
    } else {
        menuPos = baseCell.frame;
    }
    
    [menu setTargetRect:menuPos inView:baseCell];
    FootChatMessage *msg = baseCell.model.message;
    
    NSMutableArray *items = [[NSMutableArray alloc] init];
    [items addObject:deleteItem];
    if ([msg.content isKindOfClass:[FootChatTextMessageContent class]]) {
        [items addObject:copyItem];
    }
    
    if (baseCell.model.message.direction == MessageDirection_Send && baseCell.model.message.status == Message_Status_Sending && [baseCell.model.message.content isKindOfClass:[FootChatMediaMessageContent class]]) {
        [items addObject:cancelItem];
    }
    
    if (baseCell.model.message.direction == MessageDirection_Receive) {
        [items addObject:complainItem];
    }
    
    if(self.conversation.type != SecretChat_Type) {
        if ([msg.content isKindOfClass:[FootChatImageMessageContent class]] ||
            [msg.content isKindOfClass:[FootChatTextMessageContent class]] ||
            [msg.content isKindOfClass:[FootChatLinkMessageContent class]] ||
            [msg.content isKindOfClass:[FootChatArticlesMessageContent class]] ||
            [msg.content isKindOfClass:[FootChatLocationMessageContent class]] ||
            [msg.content isKindOfClass:[FootChatFileMessageContent class]] ||
            [msg.content isKindOfClass:[FootChatVideoMessageContent class]] ||
            [msg.content isKindOfClass:[FootChatCardMessageContent class]] ||
            // [msg.content isKindOfClass:[FootChatConferenceInviteMessageContent class]] ||  // removed: channel feature
            [msg.content isKindOfClass:[FootChatCompositeMessageContent class]] ||
            //        [msg.content isKindOfClass:[FootChatSoundMessageContent class]] || //语音消息禁止转发，出于安全原因考虑，微信就禁止转发。如果您能确保安全，可以把这行注释打开
            [msg.content isKindOfClass:[FootChatStickerMessageContent class]]) {
            [items addObject:forwardItem];
        }
    }
    
    BOOL canRecall = NO;
    if ([baseCell isKindOfClass:[FootChatMessageCell class]]) {
        if(msg.direction == MessageDirection_Send) {
            NSDate *cur = [NSDate date];
            if ([cur timeIntervalSince1970]*1000 - msg.serverTime < 60 * 1000) {
                canRecall = YES;
            }
        } else if (self.conversation.type == Group_Type) {
            FootChatGroupInfo *groupInfo = [[FootChatIMService sharedWFCIMService] getGroupInfo:self.conversation.target refresh:NO];
            if([groupInfo.owner isEqualToString:[FootChatNetworkService sharedInstance].userId]) {
                canRecall = YES;
            } else {
                __block BOOL isMyselfManager = false;
                __block BOOL isTargetManager = false;
                NSArray *memberList = [[FootChatGroupStore sharedManager] getGroupMembers:self.conversation.target];
                [memberList enumerateObjectsUsingBlock:^(FootChatGroupMember * _Nonnull obj, NSUInteger idx, BOOL * _Nonnull stop) {
                    if ([obj.memberId isEqualToString:[FootChatNetworkService sharedInstance].userId]) {
                        if (obj.type == Member_Type_Manager || obj.type == Member_Type_Owner) {
                            isMyselfManager = YES;
                        }
                    }
                    if([obj.memberId isEqualToString:msg.fromUser]) {
                        if ((obj.type == Member_Type_Manager || obj.type == Member_Type_Owner)) {
                            isTargetManager = YES;
                        }
                    }
                }];
                if(isMyselfManager && !isTargetManager) {
                    canRecall = YES;
                }
            }
        }
    }
    
    if(self.conversation.type == SecretChat_Type && msg.direction == MessageDirection_Send) {
        canRecall = YES;
    }
    
    if (canRecall) {
        [items addObject:recallItem];
    }
    
    if(self.conversation.type != SecretChat_Type) {
        if ([baseCell isKindOfClass:[FootChatMessageCell class]] || [baseCell isKindOfClass:[FootChatArticlesCell class]]) {
            [items addObject:multiSelectItem];
        }
    }
    
    if (msg.messageUid > 0) {
        if ([msg.content.class getContentFlags] & 0x2) {
            [items addObject:quoteItem];
        }
    }
    
    if(self.conversation.type != SecretChat_Type) {
        if ([msg.content isKindOfClass:[FootChatImageMessageContent class]] ||
            [msg.content isKindOfClass:[FootChatTextMessageContent class]] ||
            [msg.content isKindOfClass:[FootChatLocationMessageContent class]] ||
            [msg.content isKindOfClass:[FootChatFileMessageContent class]] ||
            [msg.content isKindOfClass:[FootChatVideoMessageContent class]] ||
            [msg.content isKindOfClass:[FootChatSoundMessageContent class]] ||
            [msg.content isKindOfClass:[FootChatFileMessageContent class]] ||
            [msg.content isKindOfClass:[FootChatLinkMessageContent class]] ||
            [msg.content isKindOfClass:[FootChatArticlesMessageContent class]] ||
            [msg.content isKindOfClass:[FootChatCompositeMessageContent class]]) {
            //暂时隐藏
//            [items addObject:favoriteItem];
        }
    }
    
    [menu setMenuItems:items];
    self.cell4Menu = baseCell;
    
    [menu setMenuVisible:YES];
}


-(BOOL)canBecomeFirstResponder {
    return YES;
}

-(BOOL)canPerformAction:(SEL)action withSender:(id)sender {
    if(self.cell4Menu) {
        if (action == @selector(performDelete:) || action == @selector(performCancel:) || action == @selector(performCopy:) || action == @selector(performForward:) || action == @selector(performRecall:) || action == @selector(performComplain:) || action == @selector(performMultiSelect:) || action == @selector(performQuote:) || action == @selector(performFavorite:)) {
            return YES; //显示自定义的菜单项
        } else {
            return NO;
        }
    }
    
    if (action == @selector(paste:)) {
        UIPasteboard *pasteboard = [UIPasteboard generalPasteboard];
        return pasteboard.string != nil;
    }
    return NO;//[super canPerformAction:action withSender:sender];
}

- (void)paste:(id)sender {
    [self.chatInputBar paste:sender];
}

- (void)deleteMessageUI:(long long)messageId {
    for (int i = 0; i < self.modelList.count; i++) {
        FootChatMessageModel *model = [self.modelList objectAtIndex:i];
        if (model.message.messageId == messageId) {
            [self.modelList removeObject:model];
            [self.collectionView deleteItemsAtIndexPaths:@[[NSIndexPath indexPathForRow:i inSection:0]]];
            break;
        }
    }
}

- (void)deleteMessage:(long)messageId {
    [[FootChatIMService sharedWFCIMService] deleteMessage:messageId];
    [self deleteMessageUI:messageId];
}

-(void)performDelete:(UIMenuController *)sender {
    FootChatMessage *message = self.cell4Menu.model.message;
    if([[FootChatIMService sharedWFCIMService] isCommercialServer] && self.conversation.type != Channel_Type) {
        __weak typeof(self)weakSelf = self;

        UIAlertController *actionSheet = [UIAlertController alertControllerWithTitle:@"确认删除" message:nil preferredStyle:UIAlertControllerStyleActionSheet];

        UIAlertAction *actionCancel = [UIAlertAction actionWithTitle:WFCString(@"Cancel") style:UIAlertActionStyleCancel handler:^(UIAlertAction * _Nonnull action) {

        }];
        
        UIAlertAction *actionLocalDelete = [UIAlertAction actionWithTitle:@"仅删除本地消息" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
            [weakSelf deleteMessage:message.messageId];
        }];
        
        [actionSheet addAction:actionLocalDelete];
        
        bool superGroup = false;
        if(self.conversation.type == Group_Type) {
            superGroup = self.targetGroup.superGroup>0;
        }
        
        //超级群组不支持远端删除
        if(!superGroup) {
            UIAlertAction *actionRemoteDelete = [UIAlertAction actionWithTitle:@"删除服务器及其他端消息" style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull action) {
                __block MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:weakSelf.view animated:YES];
                hud.label.text = @"删除中";
                [hud showAnimated:YES];
                [[FootChatIMService sharedWFCIMService] deleteRemoteMessage:message.messageUid success:^{
                    [weakSelf deleteMessageUI:message.messageId];
                    [hud hideAnimated:YES];
                } error:^(int error_code) {
                    hud.mode = MBProgressHUDModeText;
                    hud.label.text = @"删除失败";
                    [hud hideAnimated:YES afterDelay:1.f];
                }];
            }];
            [actionSheet addAction:actionRemoteDelete];
        }
        [actionSheet addAction:actionCancel];
        
        [self presentViewController:actionSheet animated:YES completion:nil];
    } else {
        [self deleteMessage:message.messageId];
    }
}

-(void)performCancel:(UIMenuController *)sender {
    if (self.cell4Menu) {
        if(![[FootChatIMService sharedWFCIMService] cancelSendingMessage:self.cell4Menu.model.message.messageId]) {
            [self.view makeToast:@"取消失败" duration:1 position:CSToastPositionCenter];
        }
    }
}

-(void)performCopy:(UIMenuItem *)sender {
    if (self.cell4Menu) {
        if ([self.cell4Menu.model.message.content isKindOfClass:[FootChatTextMessageContent class]]) {
            UIPasteboard *pasteboard = [UIPasteboard generalPasteboard];
            pasteboard.string = ((FootChatTextMessageContent *)self.cell4Menu.model.message.content).text;
        }
    }
}

-(void)performForward:(UIMenuItem *)sender {
    if (self.cell4Menu) {
        FCNUOEYForwardVC *controller = [[FCNUOEYForwardVC alloc] init];
        controller.message = self.cell4Menu.model.message;
//        UINavigationController *navi = [[UINavigationController alloc] initWithRootViewController:controller];
//        [self.navigationController presentViewController:navi animated:YES completion:nil];
        [self.navigationController pushViewController:controller animated:YES];

    }
}

-(void)performRecall:(UIMenuItem *)sender {
    if (self.cell4Menu.model.message) {
        __block MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:self.view animated:YES];
        hud.label.text = @"撤回中...";
        [hud showAnimated:YES];
        __weak typeof(self) ws = self;
        long messageId = self.cell4Menu.model.message.messageId;
        FootChatMessageCellBase *cell = self.cell4Menu;
        [[FootChatIMService sharedWFCIMService] recall:self.cell4Menu.model.message success:^{
            dispatch_async(dispatch_get_main_queue(), ^{
                [hud hideAnimated:YES];
                if (cell.model.message.messageId == messageId) {
                    if(messageId > 0) {
                        cell.model.message = [[FootChatIMService sharedWFCIMService] getMessage:messageId];
                    } else {
                        //client will replace the message content
                    }
                    [ws.collectionView reloadItemsAtIndexPaths:@[[ws.collectionView indexPathForCell:cell]]];
                }
            });
        } error:^(int error_code) {
            dispatch_async(dispatch_get_main_queue(), ^{
                NSLog(@"错误码===%d",error_code);
                hud.mode = MBProgressHUDModeText;
                hud.label.text = @"撤回失败";
                [hud hideAnimated:YES afterDelay:1.f];
            });
        }];
    }
}

- (void)performComplain:(UIMenuItem *)sender {
    UIAlertController *alertController = [UIAlertController alertControllerWithTitle:@"投诉" message:@"如果您发现有违反法律和道德的内容，或者您的合法权益受到侵犯，请截图之后发送给我们。我们会在24小时之内处理。处理办法包括不限于删除内容，对作者进行警告，冻结账号，甚至报警处理。举报请到\"设置->设置->举报\"联系我们！" preferredStyle:UIAlertControllerStyleAlert];
    
    UIAlertAction *action = [UIAlertAction actionWithTitle:WFCString(@"确定") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        
    }];
    [alertController addAction:action];
    
    [self presentViewController:alertController animated:YES completion:nil];
}

- (void)performMultiSelect:(UIMenuItem *)sender {
    self.multiSelecting = !self.multiSelecting;
}

- (void)performQuote:(UIMenuItem *)sender {
    if (self.cell4Menu.model.message) {
        [self.chatInputBar appendQuote:self.cell4Menu.model.message];
    }
}

- (void)performFavorite:(UIMenuItem *)sender {
    if (self.cell4Menu.model.message) {
        FootChatFavoriteItem *item = [FootChatFavoriteItem itemFromMessage:self.cell4Menu.model.message];
        if (!item) {
            [self.view makeToast:@"暂不支持" duration:1 position:CSToastPositionCenter];
            return;
        }
        
        item.sender = self.cell4Menu.model.message.fromUser;
        item.conversation = self.cell4Menu.model.message.conversation;
        if (self.cell4Menu.model.message.conversation.type == Single_Type || self.cell4Menu.model.message.conversation.type == SecretChat_Type) {
            FootChatUserInfo *userInfo = [[FootChatUserStore sharedManager] getUserInfo:self.cell4Menu.model.message.fromUser];
            item.origin = userInfo.displayName;
        } else if (self.cell4Menu.model.message.conversation.type == Group_Type) {
            FootChatGroupInfo *groupInfo = [[FootChatIMService sharedWFCIMService] getGroupInfo:self.cell4Menu.model.message.conversation.target refresh:NO];
            item.origin = groupInfo.displayName;
        } else if (self.cell4Menu.model.message.conversation.type == Channel_Type) {
            FootChatChannelInfo *groupInfo = [[FootChatIMService sharedWFCIMService] getChannelInfo:self.cell4Menu.model.message.conversation.target refresh:NO];
            item.origin = groupInfo.name;
        } else {
            FootChatUserInfo *userInfo = [[FootChatUserStore sharedManager] getUserInfo:self.cell4Menu.model.message.fromUser];
            item.origin = userInfo.displayName;
        }
        
        
        __weak typeof(self)ws = self;
        [[FootChatConfigManager globalManager].appServiceProvider addFavoriteItem:item success:^{
            NSLog(@"added");
            [ws.view makeToast:@"已收藏" duration:1 position:CSToastPositionCenter];
        } error:^(int error_code) {
            NSLog(@"add failure");
            [ws.view makeToast:@"网络错误" duration:1 position:CSToastPositionCenter];
        }];
    }
}

- (void)onMenuHidden:(id)sender {
    UIMenuController *menu = [UIMenuController sharedMenuController];
    [menu setMenuItems:nil];
    __weak typeof(self)ws = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        ws.cell4Menu = nil;
    });
}

//- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
//    [super traitCollectionDidChange:previousTraitCollection];
//    if (@available(iOS 13.0, *)) {
//        if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
//            [self.navigationController popViewControllerAnimated:NO];
//        }
//    }
//}
    // voip: UITableView delegate/datasource methods removed (numberOfRowsInSection, cellForRowAtIndexPath, heightForRowAtIndexPath, didSelectRowAtIndexPath, didJoinButtonPressed, didCancelButtonPressed)

//self.imageMsgs = imageMsgs;

#pragma mark - MWPhotoBrowserDelegate
- (NSUInteger)numberOfPhotosInPhotoBrowser:(MWPhotoBrowser *)photoBrowser {
    return self.imageMsgs.count;
}

- (id <MWPhoto>)photoBrowser:(MWPhotoBrowser *)photoBrowser photoAtIndex:(NSUInteger)index {
    FootChatMessage *msg = self.imageMsgs[index];
    if([msg.content isKindOfClass:[FootChatImageMessageContent class]]) {
        FootChatImageMessageContent *imgCnt = (FootChatImageMessageContent *)msg.content;
        MWPhoto *photo = [MWPhoto photoWithURL:[NSURL URLWithString:imgCnt.remoteUrl]];
        photo.message = msg;
        return photo;
    } else if([msg.content isKindOfClass:[FootChatVideoMessageContent class]]) {
        FootChatVideoMessageContent *videoCnt = (FootChatVideoMessageContent *)msg.content;
        MWPhoto *photo = [MWPhoto videoWithURL:[NSURL URLWithString:videoCnt.remoteUrl]];
        photo.message = msg;
        return photo;
    }
    return nil;
}

- (id <MWPhoto>)photoBrowser:(MWPhotoBrowser *)photoBrowser thumbPhotoAtIndex:(NSUInteger)index {
    FootChatMessage *msg = self.imageMsgs[index];
    UIImage *image = nil;
    BOOL video = NO;
    if([msg.content isKindOfClass:[FootChatImageMessageContent class]]) {
        FootChatImageMessageContent *imgCnt = (FootChatImageMessageContent *)msg.content;
        image = imgCnt.thumbnail;
    } else if([msg.content isKindOfClass:[FootChatVideoMessageContent class]]) {
        FootChatVideoMessageContent *videoCnt = (FootChatVideoMessageContent *)msg.content;
        image = videoCnt.thumbnail;
        video = YES;
    }
    MWPhoto *photo = [MWPhoto photoWithImage:image];
    photo.isVideo = video;
    return photo;
}

- (void)photoBrowser:(MWPhotoBrowser *)photoBrowser didDisplayPhotoAtIndex:(NSUInteger)index {
    NSLog(@"Did start viewing photo at index %lu", (unsigned long)index);
}

- (BOOL)photoBrowser:(MWPhotoBrowser *)photoBrowser isPhotoSelectedAtIndex:(NSUInteger)index {
    return NO;
}

- (void)photoBrowser:(MWPhotoBrowser *)photoBrowser photoAtIndex:(NSUInteger)index selectedChanged:(BOOL)selected {
    NSLog(@"Photo at index %lu selected %@", (unsigned long)index, selected ? @"YES" : @"NO");
}

- (void)photoBrowserDidFinishModalPresentation:(MWPhotoBrowser *)photoBrowser {
    // If we subscribe to this method we must dismiss the view controller ourselves
    NSLog(@"Did finish modal presentation");
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}
@end
