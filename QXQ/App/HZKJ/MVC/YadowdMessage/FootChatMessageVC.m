//
//  FootChatMessageVC.m
//  WUHOIBDK
//
//  Created by Ruby on 11/20/23.
//  Copyright © 2023 WildFireChat. All rights reserved.
//

#import <objc/runtime.h>
#import "FootChatMessageVC.h"
#import <WFChatClient/FootChatSocketService.h>
#import "WFCConfig.h"
#import <AVFoundation/AVFoundation.h>
#import <AVKit/AVKit.h>
#import <Photos/Photos.h>
#import <AudioToolbox/AudioToolbox.h>

#import "FootChatAnnouncementCell.h"


#import "FootChatGroupAnnouncementVC.h"

#import "FootChatGroupSetupVC.h"
#import "FootChatSingleSetupVC.h"

#import "FootChatMemberInfoVC.h"
#import "FootChatFriendInfoVC.h"
#import "FootChatConversationSearchVC.h"
#import "FootChatContactVC.h"

#import "FootChatAnnouncementTopView.h"
#import "FootChatTopMessageView.h"
#import "FootChatAllTopMessagePopupView.h"
#import "NFCNUOEYForwardVC.h"
#import "FootChatTopMessageDetailVC.h"
#import "UIImageView+FootChatAvatar.h"
#import <WFChatUIKit/FootChatMessageCell.h>
#import <WFChatUIKit/FootChatVideoCell.h>
#import <WFChatUIKit/WDCARChatInputBar.h>

static const NSUInteger FootChatMediaMessagePageSize = 100;
// 只缓存已经由服务端查询或已读回执确认过的单聊已读时间。
// 不直接信任历史 readDict，避免旧版本曾写入的错误状态把未读消息显示成已读。
static NSString * const FootChatTrustedPeerReadTimesKey = @"FootChatTrustedPeerReadTimes";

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

@class QXQSimultaneousTapDelegate;
@interface FootChatMessageVC ()<UITextFieldDelegate, UICollectionViewDelegateFlowLayout, UICollectionViewDataSource, UICollectionViewDelegate, UINavigationControllerDelegate, FootChatMessageCellDelegate, AVAudioPlayerDelegate, WDCARChatInputBarDelegate, UIGestureRecognizerDelegate, MWPhotoBrowserDelegate>  // FootChatMultiCallOngoingExpendedCellDelegate removed: voip
{
    NSString *_saveOnlineText;
    BOOL _isShowInputState; // 当前账号是否展示输入状态
    
//    BOOL isManager; // 是否是管理员-包含群主 0227新增
    
    BOOL _isChinese;
    
    BOOL _isUpdateGroupAnnouncement; // 是否更新了群公告内容
}
// 点视频消息直接全屏播放（不经过图片浏览器）时，长按菜单要用到的当前播放视频和播放器。
@property (nonatomic, strong) FootChatMessage *playingVideoMessage;
// 2026-11-06 阶段 2：名字类变化时加 1，群通知消息的高度缓存随之失效
@property (nonatomic, assign) NSUInteger qxq_sizeCacheGeneration;
// 播放器上的"保存""转发"按钮组，跟系统控制栏一起显示和隐藏。
@property (nonatomic, weak) UIView *videoActionButtons;
@property (nonatomic, strong) QXQSimultaneousTapDelegate *videoTapDelegate;
@property (nonatomic, strong) id videoRateObserver;
// 2026-12-03 添加 videoRateObserver 的那个 AVPlayer。必须从同一个实例移除，否则抛异常（Rustrak QXQ-IOS-1-20）。
@property (nonatomic, strong) AVPlayer *videoRateObserverPlayer;
@property (nonatomic, weak) AVPlayerViewController *videoPlayerVC;
// 当前播放项（KVO 监听 status，播放失败时下载到本地重播）。
@property (nonatomic, strong) AVPlayerItem *observedVideoItem;
@property (nonatomic, assign) BOOL videoFallbackTried;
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
@property(nonatomic, assign)NSUInteger actualGroupMemberCount;
@property(nonatomic, assign)BOOL hasActualGroupMemberCount;
@property(nonatomic, strong) GroupExtraInfo *groupExtraInfo;
@property(nonatomic, strong)FootChatChannelInfo *targetChannel;
@property(nonatomic, strong)FootChatChatroomInfo *targetChatroom;
@property(nonatomic, strong)FootChatSecretChatInfo *secretChatInfo;

@property(nonatomic, strong)WDCARChatInputBar *chatInputBar;
@property (strong, nonatomic) UICollectionView *collectionView;

@property (strong, nonatomic)NSArray<FootChatMessage *> *imageMsgs;
@property (nonatomic, assign) BOOL mediaPaginationEnabled;
@property (nonatomic, assign) BOOL mediaLoadingOlder;
@property (nonatomic, assign) BOOL mediaLoadingNewer;
@property (nonatomic, assign) BOOL mediaHasMoreOlder;
@property (nonatomic, assign) BOOL mediaHasMoreNewer;
@property (nonatomic, assign) NSUInteger mediaLoadGeneration;

- (void)loadMediaMessagesOlder:(BOOL)older photoBrowser:(MWPhotoBrowser *)photoBrowser;

@property (strong, nonatomic)NSString *orignalDraft;
@property (nonatomic, assign)BOOL qxq_conversationRemoved; // 2026-12-08 群解散后普通成员的会话已删除，退出时不能再写草稿（会重新插入会话）

@property (nonatomic, strong)id<UIGestureRecognizerDelegate> scrollBackDelegate;

@property (nonatomic, strong)UIView *backgroundView;

@property (nonatomic, assign)BOOL showAlias;

@property (nonatomic, strong)FootChatMessageCellBase *cell4Menu;
@property (nonatomic, assign)BOOL firstAppear;

@property (nonatomic, assign)BOOL hasNewMessage;
// 2026-11-11 从搜索结果进入并已定位到目标消息：之后群信息 / 用户信息回调不要再把列表重置成最新 15 条
@property (nonatomic, assign)BOOL qxq_keepSearchPosition;
// 2026-11-11 补拉历史消息期间（会话列表显示进度条时）收到的消息不逐批接到列表底部，只记下"有变化"，
// 定时 / 补拉结束时一次性换成最新的消息并停在底部。
@property (nonatomic, assign)BOOL qxq_syncDirty;
@property (nonatomic, assign)BOOL qxq_syncRefreshScheduled;
@property (nonatomic, assign)BOOL loadingNew;

@property (nonatomic, strong)UICollectionReusableView *headerView;
@property (nonatomic, strong)UICollectionReusableView *footerView;
@property (nonatomic, strong)UIActivityIndicatorView *headerActivityView;
@property (nonatomic, strong)UIActivityIndicatorView *footerActivityView;

@property (nonatomic, strong)NSTimer *showTypingTimer;

@property (nonatomic, assign)BOOL isShowingKeyboard;

@property (nonatomic, strong)NSMutableDictionary<NSString *, NSNumber *> *deliveryDict; // 会话的每个用户的已送达时间
/**
 readDict==={
     2ygqmws2k = 1703055848830;
     rygqmws2k = 1703055594686;
 }
 2ygqmws2k 用户最新的已读信息的时间
 */
@property (nonatomic, strong)NSMutableDictionary<NSString *, NSNumber *> *readDict;
@property (nonatomic, strong)NSMutableSet<NSNumber *> *nMsgSet;

@property (nonatomic, strong)UIView *multiSelectPanel;
@property (nonatomic, weak) UIButton *multiForwardBtn;

@property (nonatomic, assign)long firstUnreadMessageId;
@property (nonatomic, assign)int unreadMessageCount;

@property (nonatomic, strong)UIButton *tzboeuUnreadButton;
@property (nonatomic, strong)UIButton *mentionedButton;
@property (nonatomic, strong)UIButton *newMsgTipButton;

@property (nonatomic, assign)int64_t lastUid;

    // voip properties removed: ongoingCallDict, ongoingCallTableView, focusedOngoingCellIndex, checkOngoingCallTimer

@property (nonatomic, assign)BOOL isAtButtom;

@property (nonatomic, strong)NSMutableDictionary<NSString*, NSDictionary*> *typingDict;


@property (nonatomic, strong) UIView *userView; // 1204新增
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *tzboeuNameLabel;
@property (nonatomic, strong) UILabel *onlineLabel;
@property (nonatomic, strong) UIView *tzboeuOnlineView;

// 非群聊的阅后即焚相关属性
@property (nonatomic, assign) long long autoDelete;
@property (nonatomic, assign) NSInteger waitTime;

@property (nonatomic, strong) FootChatGroupAnnouncement *groupAnnouncement; // 0116
// 群公告新发布时 顶部的弹窗提示
@property (nonatomic, strong) FootChatAnnouncementTopView *announcementTopView;
// 单聊被对方删除/拉黑时固定在顶部的提示条，避免只看到红色感叹号误以为掉线。
@property (nonatomic, strong) UILabel *relationTipLabel;


@property (nonatomic, strong) FootChatTopMessageView *topMessageView; // 顶部的消息置顶或者公告
@property (nonatomic, assign) BOOL topMsgIsHidden;
@property (nonatomic, strong) NSMutableArray<MessageTopList *> *topMessages;

@property (nonatomic, strong) UIImageView *chatBgImgV; // 聊天背景图片 0815新增 用户设置聊天的背景图片

//已读消息
@property (nonatomic, strong) NSTimer *readStatusTimer;
@property (nonatomic, assign) BOOL isQueryingPeerReadStatus;
// 单聊已成功上报过的已读截止消息 uid，相同或更旧的不再重复上报。
@property (nonatomic, assign) long long lastReportedReadMsgId;
// 单聊最近一次查询对方在线状态的时间，限频用。
@property (nonatomic, strong) NSDate *lastOnlineQueryTime;
// 页面可见期间按 Mac 同样的 5 秒周期刷新在线状态。
@property (nonatomic, assign) BOOL onlineStateQueryInFlight;
// 2026-11-11 最近一次收到对方实时消息的时间。对方刚发来消息说明他此刻在线，接口还没返回在线时先按在线显示。
@property (nonatomic, strong) NSDate *lastPeerLiveMessageTime;
// 2026-11-11 群消息过滤时临时缓存的"成员 ID → 身份"，本轮主线程任务结束后清空（见 qxq_filterMemberTypes）
@property (nonatomic, strong) NSDictionary<NSString *, NSNumber *> *qxqFilterMemberTypes;
// 上次因成员变动拉全量群成员的时间，大群节流用
@property (nonatomic, strong) NSDate *lastMemberRefreshTime;
@property (nonatomic, assign) BOOL isInChat;
// 单聊的已读缓存只有在服务端查询成功后才可信，避免历史错误缓存导致消息误显示为已读。
@property (nonatomic, assign) BOOL hasLoadedPeerReadStatus;
// 已读时间只能向前推进，防止轮询请求乱序或临时空数据造成已读/未读反复切换。
@property (nonatomic, assign) long long lastPeerReadTime;
// 2026-11-21 收消息批量更新：待后台读库的消息 ID，以及一轮读库是否正在进行（见 qxq_enqueueBatchMessageUpdate:）
@property (nonatomic, strong) NSMutableOrderedSet<NSNumber *> *qxqPendingBatchUpdateIds;
@property (nonatomic, assign) BOOL qxqBatchUpdateRunning;


@end

// 视频播放器上的点击手势与系统播放器自己的手势同时识别（不吞掉系统控制栏的点击）。
// 单独一个对象做 delegate，不影响 FootChatMessageVC 作为侧滑返回手势 delegate 的逻辑。
@interface QXQSimultaneousTapDelegate : NSObject <UIGestureRecognizerDelegate>
@end
@implementation QXQSimultaneousTapDelegate
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)o { return YES; }
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldReceiveTouch:(UITouch *)touch {
    return ![touch.view isKindOfClass:UIControl.class]; // 点到按钮（含我们的保存/转发）不切换显示
}
@end

@implementation FootChatMessageVC

/**
 // NO  纯净模式   YES 非纯净模式(可以自定义气泡颜色和背景颜色/图片)   默认为0
 #define kAppearanceStatus  @"AppearanceStatus"
 #define kAppearanceBubbleColor  @"AppearanceBubbleColor" // 对话气泡颜色--->7种  从1开始  int类型  默认为0
 
 #define kAppearanceChatBackgroundImg  @"AppearanceChatBackground" // 聊天背景图片 ---> 4种  从1开始  int类型  默认为0
 #define kAppearanceChatBackgroundImgAlpha  @"AppearanceChatBackgroundAlpha" // 聊天背景图片透明度 ---> n种  0.0～1.0   float类型 默认为0
 #define kAppearanceChatBackgroundColor  @"AppearanceChatBackgroundColor" // 背景颜色 4种 从0开始 int类型  默认为0
 ChatBgImgColors
 */

- (UIImageView *)chatBgImgV {
    if (!_chatBgImgV) {
        _chatBgImgV = [[UIImageView alloc] initWithFrame:CGRectMake(0.0, 0.0, WIDTH, HEIGHT-TabBarHeight)];
        _chatBgImgV.contentMode = UIViewContentModeScaleAspectFill;
        NSInteger chatBackgroundImg = [NSUserDefaults.standardUserDefaults integerForKey:kAppearanceChatBackgroundImg];
        float chatBackgroundImgAlpha = [NSUserDefaults.standardUserDefaults floatForKey:kAppearanceChatBackgroundImgAlpha];
        NSInteger chatBackgroundColor = [NSUserDefaults.standardUserDefaults integerForKey:kAppearanceChatBackgroundColor];
        _chatBgImgV.image = IMAGENAME(UNString(@"erovaeChatBgImg%ld", chatBackgroundImg));
        _chatBgImgV.backgroundColor = [ChatBgImgColors[chatBackgroundColor] alpha:chatBackgroundImgAlpha];
    }return _chatBgImgV;
}
- (UIView *)userView {
    if (!_userView) {
        _userView = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, WIDTH-80.0, 44.0)];
        _userView.backgroundColor = UIColor.clearColor;
        _userView.userInteractionEnabled = YES;
        [_userView addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onRightBarBtn:)]];
        
        UIImageView *iconView = [[UIImageView alloc] initWithFrame:CGRectMake(0.0, 3.0, 38.0, 38.0)];
        iconView.contentMode = UIViewContentModeScaleAspectFill;
        iconView.layer.cornerRadius = 18.0;
        iconView.layer.masksToBounds = YES;
        [_userView addSubview:iconView];
        _iconView = iconView;
        // 2026-12-10 测试服在聊天页左侧头像上叠加红底白字 TEST，正式服不加。
        if (QXQUsesTestEnvironment()) {
            UILabel *testLabel = [[UILabel alloc] initWithFrame:CGRectMake(0.0, 15.0, 38.0, 14.0)];
            testLabel.text = @"TEST";
            testLabel.textColor = UIColor.whiteColor;
            testLabel.backgroundColor = UIColor.redColor;
            testLabel.font = [UIFont boldSystemFontOfSize:10];
            testLabel.textAlignment = NSTextAlignmentCenter;
            testLabel.layer.cornerRadius = 3;
            testLabel.layer.masksToBounds = YES;
            testLabel.userInteractionEnabled = NO;
            [_userView addSubview:testLabel];
        }
        
        UILabel *tzboeuNameLabel = [[UILabel alloc] initWithFrame:CGRectMake(CGRectGetMaxX(iconView.frame) + 10.0, 0.0, WIDTH-100.0, 25.3)];
        tzboeuNameLabel.textColor = UIColor.blackColor;
        tzboeuNameLabel.textAlignment = NSTextAlignmentLeft;
        tzboeuNameLabel.font = PINGFANG_M(18.0)
        tzboeuNameLabel.backgroundColor = UIColor.clearColor;
        [_userView addSubview:tzboeuNameLabel];
        _tzboeuNameLabel = tzboeuNameLabel;
        
        _tzboeuOnlineView = [[UIView alloc] initWithFrame:CGRectMake(33, 30, 10, 10)];
        _tzboeuOnlineView.layer.cornerRadius = 5.0;
        _tzboeuOnlineView.layer.masksToBounds = YES;
        _tzboeuOnlineView.layer.borderColor = UIColor.whiteColor.CGColor;
        _tzboeuOnlineView.layer.borderWidth = 2.0;
        _tzboeuOnlineView.backgroundColor = [UIColor colorWithRed:43/255.0 green:221/255.0 blue:48/255.0 alpha:1.f];
        [_userView addSubview:_tzboeuOnlineView];
        _tzboeuOnlineView.hidden = YES;
        
        UILabel *onlineLabel = [[UILabel alloc] initWithFrame:CGRectMake(CGRectGetMinX(tzboeuNameLabel.frame), CGRectGetMaxY(tzboeuNameLabel.frame), WIDTH-100.0, 16.0)];
        onlineLabel.textColor = RGBA(0x9A9A9A);
        onlineLabel.textAlignment = NSTextAlignmentLeft;
        onlineLabel.font = PINGFANG_R(12.0)
        onlineLabel.backgroundColor = UIColor.clearColor;
        [_userView addSubview:onlineLabel];
        _onlineLabel = onlineLabel;
        

    }return _userView;
}

- (NSUInteger)displayedGroupMemberCount {
    return self.hasActualGroupMemberCount ? self.actualGroupMemberCount : self.targetGroup.memberCount;
}

- (void)applyActualGroupMembers:(NSArray<FootChatGroupMember *> *)members {
    NSMutableSet<NSString *> *memberIds = [NSMutableSet set];
    for (FootChatGroupMember *member in members) {
        if (member.memberId.length == 0 ||
            member.type == Member_Type_Deleted ||
            [memberIds containsObject:member.memberId]) {
            continue;
        }
        [memberIds addObject:member.memberId];
    }
    self.actualGroupMemberCount = memberIds.count;
    self.hasActualGroupMemberCount = YES;
    [self topUserInfo];
    [self updateTitle];
}

- (void)topUserInfo {
    if (self.conversation.type == Single_Type) {
        if (self.targetUser.portrait && self.targetUser.portrait.length > 0) {
            [self.iconView sd_setAvatarWithURLString:self.targetUser.portrait
                                         placeholder:[FootChatImage imageNamed:@"PersonalChat"]
                                              userId:_targetGroup.target
                                        cornerRadius:0];
        } else {
            self.iconView.image = [FootChatImage imageNamed:@"PersonalChat"];
        }
        
        // 2026-12-04 与 PC 一致：好友备注 > displayName，不用 finalName（服务端不及时更新，对方改名后显示旧名字）。
        if (self.targetUser.alias.length) {
            _tzboeuNameLabel.text = self.targetUser.alias;
        } else if(self.targetUser.displayName.length > 0) {
            _tzboeuNameLabel.text = self.targetUser.displayName;
        } else if(self.targetUser.finalName.length > 0) {
            _tzboeuNameLabel.text = self.targetUser.finalName; // 2026-12-05 兜底
        } else {
            // 2026-12-05 不显示 UID
            _tzboeuNameLabel.text = LLLLLL(@"User");
        }
        if ([self.conversation.target isEqualToString:@"customer_service"]) {
            _iconView.image = IMAGENAME(@"customerService");
            _tzboeuNameLabel.text = LLLLLL(@"AppCustomerService");
        }else if ([self.conversation.target isEqualToString:@"FireRobot"]) {
            if (self.targetUser.portrait.length <= 0) {
                _iconView.image = IMAGENAME(@"QXQ IM");
            }
            _tzboeuNameLabel.text = @"QXQ IM";
        }else if ([self.conversation.target isEqualToString:@"wfc_file_transfer"]) {
            if (_isChinese) {
                _tzboeuNameLabel.text = @"文件传输助手";
            }else {
                _tzboeuNameLabel.text = @"Transmission Assistant";
            }
        }
        if ([[FootChatIMService sharedWFCIMService] isEnableUserOnlineState]) {
            
            FootChatUserProfileExtra *extraInfo = [FootChatUserProfileExtra mj_objectWithKeyValues:_targetUser.extra];
            if (extraInfo.disableShowLastLoginTime == 0) { // 0 所有人    1 仅通讯录联系人    2 不显示在线时间
                [self onlineState];
            }else if (extraInfo.disableShowLastLoginTime == 1) {
//                if ([CommonHelper.main isAddressBookContact:_targetUser.mobile]) {
                    [self onlineState];
//                }else {
//                    _tzboeuNameLabel.frame = CGRectMake(CGRectGetMaxX(_iconView.frame) + 10.0, 0.0, WIDTH-100.0, 44.0);
//                    _onlineLabel.hidden = YES;
//                }
            }else {
                _tzboeuNameLabel.frame = CGRectMake(CGRectGetMaxX(_iconView.frame) + 10.0, 0.0, WIDTH-100.0, 44.0);
            }
            
        }else {
            // 当前用户是否启用消息回执功能，仅专业版有效
            if (_isShowInputState == 1) {
                _tzboeuNameLabel.frame = CGRectMake(CGRectGetMaxX(_iconView.frame) + 10.0, 0.0, WIDTH-100.0, 25.0);
                _saveOnlineText = (_isChinese?@"近期上过线":@"Recently online");
                if (_saveOnlineText) {
                    _onlineLabel.text = _saveOnlineText;
                }
            }else {
                _tzboeuNameLabel.frame = CGRectMake(CGRectGetMaxX(_iconView.frame) + 10.0, 0.0, WIDTH-100.0, 44.0);
            }
        }
    }else if (self.conversation.type == Group_Type) {
        if (_targetGroup.portrait && _targetGroup.portrait.length > 0) {
            // 构造 URL（注意要对 URL 编码）
            [self.iconView sd_setAvatarWithURLString:_targetGroup.portrait
                                         placeholder:[UIImage imageNamed:@"groupIcon"]
                                              userId:_targetGroup.target
                                        cornerRadius:0];
        } else {
            self.iconView.image = [UIImage imageNamed:@"groupIcon"];
        }
        if (self.targetGroup.name) {
            //            _tzboeuNameLabel.text = self.targetGroup.name;
            _tzboeuNameLabel.text = [NSString stringWithFormat:@"%@ (%ld)", _targetGroup.name, (long)[self displayedGroupMemberCount]];
        }else {
            _tzboeuNameLabel.text = [NSString stringWithFormat:@"group<%@>", self.targetGroup.target];
        }
        
        _tzboeuNameLabel.frame = CGRectMake(CGRectGetMaxX(_iconView.frame) + 10.0, 0.0, WIDTH-100.0, 44.0);
    }
}
- (void)onlineState {
    self.tzboeuOnlineView.hidden = YES;
    FootChatUserOnlineStateModel *state = [[FootChatIMService sharedWFCIMService] getUserOnlineState1:self.conversation.target];
    // 2026-11-11 2 分钟内刚收到对方实时消息，但缓存/接口还是离线（或还没查到）：按在线显示，不带设备名
    BOOL peerJustSent = self.lastPeerLiveMessageTime && -[self.lastPeerLiveMessageTime timeIntervalSinceNow] < 120;
    if (peerJustSent && ![state.online isEqualToString:@"1"]) {
        _tzboeuNameLabel.frame = CGRectMake(CGRectGetMaxX(_iconView.frame) + 10.0, 0.0, WIDTH-100.0, 25.0);
        _onlineLabel.hidden = NO;
        _onlineLabel.text = [CommonHelper.main onlineTextWithPlatform:nil];
        _saveOnlineText = _onlineLabel.text;
        self.tzboeuOnlineView.hidden = NO;
        return;
    }
    if (state) {
        _tzboeuNameLabel.frame = CGRectMake(CGRectGetMaxX(_iconView.frame) + 10.0, 0.0, WIDTH-100.0, 25.0);
        _onlineLabel.hidden = NO;
        if ([[state.online description] isEqualToString:@"1"] ||
            [[state.online description].lowercaseString isEqualToString:@"true"] ||
            [[state.online description].lowercaseString isEqualToString:@"online"]) {
            _onlineLabel.text = [CommonHelper.main onlineTextWithPlatform:state.platform];
            _saveOnlineText = _onlineLabel.text;
            self.tzboeuOnlineView.hidden = NO;
        } else {
            NSString *strSeenTime = [CommonHelper.main contactOnlineStatusDesc:[state.updateTimeStamp longLongValue]];
            if (strSeenTime.length) {
                NSString *device = [CommonHelper.main customerPlatform:state.platform];
                _onlineLabel.text = device.length
                    ? [NSString stringWithFormat:@"%@ %@（%@）", strSeenTime, LLLLLL(@"Offline"), device]
                    : [NSString stringWithFormat:@"%@ %@", strSeenTime, LLLLLL(@"Offline")];
            }else {
                _onlineLabel.text = LLLLLL(@"Offline");
            }
            _saveOnlineText = _onlineLabel.text;
            self.tzboeuOnlineView.hidden = YES;
        }
    } else {
        _tzboeuNameLabel.frame = CGRectMake(CGRectGetMaxX(_iconView.frame) + 10.0, 0.0, WIDTH-100.0, 44.0);
        _onlineLabel.hidden = YES;
    }
}

- (BOOL)isManager {
    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    return ([self isGroupOwner] || [self isGroupManager:userId]);
}

// 头像点击
- (void)onRightBarBtn:(UIBarButtonItem *)sender {
    if (self.selectedMessageIds.count) {
        [self.navigationController popViewControllerAnimated:YES];
        return;
    }
    if ([self.conversation.target isEqualToString:@"FireRobot"] || [self.conversation.target isEqualToString:@"wfc_file_transfer"] ||
        [self.conversation.target isEqualToString:@"customer_service"]) {
        return;
    }
    if (self.conversation.type == Group_Type) {
        // 2026-12-08 群已解散：不再进入群设置（改群名、邀请、管理等都无效），聊天记录仍可查看。
        if ([[FootChatGroupStore sharedManager] isGroupDismissed:self.conversation.target]) {
            [self.view makeToast:(_isChinese ? @"该群已解散" : @"The group has been disbanded") duration:1.5 position:CSToastPositionCenter];
            return;
        }
        FootChatGroupSetupVC *vc = FootChatGroupSetupVC.new;
        vc.conversation = self.conversation;
        vc.groupAnnouncement = _groupAnnouncement;
        [self.navigationController pushViewController:vc animated:YES];
    }else {
        FootChatSingleSetupVC *gvc = FootChatSingleSetupVC.new;
        gvc.conversation = self.conversation;
        gvc.autoDelete = self.autoDelete;
        gvc.waitTime = self.waitTime;
        [self.navigationController pushViewController:gvc animated:YES];
    }
}
- (void)onRightBarItem:(UIBarButtonItem *)item {
    [self onRightBarBtn:item];
}

- (void)setupNavigationItem {
    if (self.multiSelecting) {
        self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithImage:[FootChatImage imageNamed:@"search"] style:UIBarButtonItemStyleDone target:self action:@selector(onSearchBarBtn:)];
        self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:LLLLLL(@"Cancel") style:UIBarButtonItemStyleDone target:self action:@selector(onMultiSelectCancel:)];
    } else {
        if (self.conversation.type == Single_Type) {
            //            self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithImage:[FootChatImage imageNamed:@"nav_chat_single"] style:UIBarButtonItemStyleDone target:self action:@selector(onRightBarBtn:)];
            
            self.navigationItem.titleView = self.userView;
            if ([self.targetUser.userId isEqualToString:@"FireRobot"] || [self.targetUser.userId isEqualToString:@"wfc_file_transfer"]) {
                
            }else {
                //暂时隐藏
                UIBarButtonItem *itemA = [[UIBarButtonItem alloc] initWithImage:IMAGENAME(@"coaeisgoxVoice") style:UIBarButtonItemStyleDone target:self action:@selector(videoVoice:)];
                itemA.tag = 1;
                UIBarButtonItem *itemB = [[UIBarButtonItem alloc] initWithImage:IMAGENAME(@"coaeisgoxVideo") style:UIBarButtonItemStyleDone target:self action:@selector(videoVoice:)];
                itemB.tag = 0;
//                self.navigationItem.rightBarButtonItems = @[itemA, itemB];
            }
        } else if(self.conversation.type == Group_Type) {
            //            self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithImage:[FootChatImage imageNamed:@"nav_chat_group"] style:UIBarButtonItemStyleDone target:self action:@selector(onRightBarItem:)]; // 1211  15:15 打开的注视  用于测试要删掉
            
            self.navigationItem.titleView = self.userView;
        } else if(self.conversation.type == SecretChat_Type) {
            self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithImage:[FootChatImage imageNamed:@"nav_chat_single"] style:UIBarButtonItemStyleDone target:self action:@selector(onRightBarBtn:)];
        }
        if (self.presented) {
            self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:LLLLLL(@"Close") style:UIBarButtonItemStyleDone target:self action:@selector(onCloseBtn:)];
        } else {
            self.navigationItem.leftBarButtonItem = nil;
        }
    }
    self.navigationItem.backBarButtonItem = [[UIBarButtonItem alloc] init];
}
- (void)videoVoice:(UIBarButtonItem *)item {
    [SVProgressHUD setDefaultMaskType:SVProgressHUDMaskTypeNone];
    [SVProgressHUD showInfoWithStatus:@"该功能即将上线！敬请期待！"];
    return;
    NSString *userId = self.targetUser.userId;
    if ([_conversation.target isEqualToString:@"customer_service"]) {
        userId = _conversation.target;
    }
    if (userId.length <= 0) {
        return;
    }
}

- (void)viewDidLoad {
    [super viewDidLoad];
    // 2026-11-22 上次没处理完（App 被杀）的多选图片/视频占位消息标为发送失败，必须在加载消息之前
    [[QXQMediaSendQueue sharedQueue] markStalePlaceholdersFailed];
    
    //    [[FootChatIMService sharedWFCIMService] clearUnreadStatus:self.conversation];
    _isChinese = [CommonHelper.main isChinese];
    _isUpdateGroupAnnouncement = NO;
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
    // 消息的已读回调
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onMessageReaded:) name:kMessageReaded object:nil];
    
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onSendingMessage:) name:kSendingMessageStatusUpdated object:nil];
    
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onMessageListChanged:) name:kMessageListChanged object:nil];
    
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onMessageUpdated:) name:kMessageUpdated object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onForwardedMessagesStored:) name:@"kQXQForwardedMessagesStored" object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onHistoryMessagesInserted:) name:@"kQXQHistoryMessagesInserted" object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(qxq_onRemoteHistoryProgress:) name:FootChatRemoteHistoryProgressNotification object:nil];
    // 合并转发的聊天记录内容下载完成：刷新这条卡片（显示预览、重新计算高度）
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onCompositeContentLoaded:) name:kQXQCompositeContentLoaded object:nil];
    
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onMenuHidden:) name:UIMenuControllerDidHideMenuNotification object:nil];
    
    // voip: onCallStateChanged removed
    
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onSettingUpdated:) name:kSettingUpdated object:nil];
    
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(updateUserOnlineState) name:kUserOnlineStateUpdated object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(qxq_onPresenceNotification:) name:kUserOnlineStateUpdated object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(qxq_onPresenceResync:) name:kQXQPresenceResyncNotification object:nil];
    
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onSecretChatStateChanged:) name:kSecretChatStateUpdated object:nil];
    
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onSecretMessageStartBurning:) name:kSecretMessageStartBurning object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onSecretMessageBurned:) name:kSecretMessageBurned object:nil];
    self.chatInputBar = [[WDCARChatInputBar alloc] initWithSuperView:self.backgroundView conversation:self.conversation delegate:self];
    
    __weak typeof(self)ws = self;
    if(self.conversation.type == Single_Type) {
        self.targetUser = [[FootChatUserStore sharedManager] getUserInfo:self.conversation.target];
        [self topUserInfo];
        [self reloadMessageList];
        [self queryChannelStatus];
        [self queryOtherDevice];

        // getUserInfo:refresh:YES 会回调两次（先本地、后网络），上面已用本地数据显示并 reloadMessageList。
        // 原来每次回调都重建整个消息列表（单聊打开时共 3 次，视频等会闪），并各查一次在线状态。
        // 现在只更新标题；网络返回后名字/头像/备注确实变了才重建列表。在线状态在上面打开时查一次（有 30 秒节流）。
        NSString *shownUserSignature = [self userDisplaySignature:self.targetUser];
        [[FootChatUserService shared] getUserInfo:self.conversation.target
                                  refresh:YES
                                  success:^(FootChatUserInfo * _Nonnull userInfo) {
            if (!userInfo) return;
            self.targetUser = userInfo;
            [self topUserInfo];
            if (![[self userDisplaySignature:userInfo] isEqualToString:shownUserSignature]) {
  if (self.qxq_keepSearchPosition) { // 2026-11-11 同上，保留搜索定位的位置
      [self.collectionView reloadData];
      return;
  }
  [self reloadMessageList];
            }
        } error:^(int errorCode, NSString * _Nonnull message) {
            
        }];

    } else if(self.conversation.type == Group_Type) {
        
        self.targetGroup = [[FootChatGroupStore sharedManager] getGroupInfoFromDB:self.conversation.target];
        self.groupExtraInfo = [GroupExtraInfo mj_objectWithKeyValues:_targetGroup.extra];
        [self topUserInfo];
        [self reloadMessageList];
        // 2026-12-08 群已解散（群主）：进入时就禁止发送。本地群信息可能已没有，不依赖 setTargetGroup。
        [self qxq_applyGroupDismissedIfNeeded];

        //先获取群成员，有些成员被禁言
        [[FootChatGroupService shared] getCachedGroupMembers:self.conversation.target
                                       success:^(NSArray<FootChatGroupMember *> * _Nonnull members) {
            [self applyActualGroupMembers:members];
            [self.collectionView reloadData];
            
            //获取群里所有用户信息
//            NSMutableArray *memberIds = [[NSMutableArray alloc] init];
//            for (FootChatGroupMember *member in members) {
//                [memberIds addObject:member.memberId];
//            }
//            [[FootChatUserService shared] getUserInfos:memberIds
//                                       inGroup:self.conversation.target
//                                       refresh:YES
//                                       success:^(NSArray<FootChatUserInfo *> * _Nonnull users) {
//                [self.collectionView reloadData];
//            } error:^(int errorCode, NSString * _Nonnull message) {
//            }];

        } error:^(int code, NSString * _Nonnull msg) {
            
        }];
        
        //再获取群详情
        // refresh:YES 时成功回调会被调用两次（先本地、后网络）。原来两次都会在 0.5 秒后重建整个消息列表，
        // 视频封面等重新加载，进群时连续闪烁。群信息每次都更新，但消息列表只重建一次。
        __block BOOL didScheduleGroupReload = NO;
        [[FootChatGroupService shared] getGroupInfo:self.conversation.target
                                    refresh:YES
                                    success:^(FootChatGroupInfo * _Nonnull groupInfo) {
            self.targetGroup = groupInfo;
            self.groupExtraInfo = [GroupExtraInfo mj_objectWithKeyValues:groupInfo.extra];
            [self topUserInfo];

            if (didScheduleGroupReload) return;
     didScheduleGroupReload = YES;
     dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
         // 2026-11-11 从搜索进入时 highlightMessageId 已清零，再 reloadMessageList 会换成最新 15 条，定位的消息被冲掉
         if (self.qxq_keepSearchPosition) {
      [self.collectionView reloadData];
      return;
  }
  [self reloadMessageList];
            });
        } error:^(int code, NSString * _Nonnull msg) {
            
        }];

    } else if (self.conversation.type == Channel_Type) {
        FootChatChannelInfo *channelInfo = [[FootChatIMService sharedWFCIMService] getChannelInfo:self.conversation.target refresh:YES];
        self.targetChannel = channelInfo;
        [self reloadMessageList];
    } else if(self.conversation.type == Chatroom_Type) {
        
        [[FootChatIMService sharedWFCIMService] getChatroomInfo:self.conversation.target upateDt:ws.targetChatroom.updateDt success:^(FootChatChatroomInfo *chatroomInfo) {
            ws.targetChatroom = chatroomInfo;
            [self reloadMessageList];
        } error:^(int error_code) {
            
        }];
    } else if(self.conversation.type == SecretChat_Type) {
        self.secretChatInfo = [[FootChatIMService sharedWFCIMService] getSecretChatInfo:self.conversation.target];
        [self reloadMessageList];
    }
    
    // 2026-11-06 阶段 2：资料、群成员、好友备注变化可能改变 @ 名字、撤回人、群通知文字的长度，清空高度缓存
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(qxq_onNameRelatedChanged:) name:kUserInfoUpdated object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(qxq_onNameRelatedChanged:) name:kGroupMemberUpdated object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(qxq_onNameRelatedChanged:) name:kFriendListUpdated object:nil];

    if(self.conversation.type == Single_Type || self.conversation.type == SecretChat_Type) {
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onUserInfoUpdated:) name:kUserInfoUpdated object:nil];
    } else if(self.conversation.type == Group_Type) {
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onGroupInfoUpdated:) name:kGroupInfoUpdated object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onGroupInfoUpdated1:) name:kGroupInfoUpdatedByWs object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onGroupMuteMember:) name:kGroupMuteMemberWs object:nil];

        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onGroupMemberUpdated:) name:kGroupMemberUpdated object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(qxq_onGroupDismissed:) name:kQXQGroupDismissedNotification object:nil];
    } else if(self.conversation.type == Channel_Type) {
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onChannelInfoUpdated:) name:kChannelInfoUpdated object:nil];
    }
    FootChatUserInfo *userInfo = [[FootChatAppCache sharedAppCache] getMyInfo];
    _isShowInputState = ([FootChatUserProfileExtra mj_objectWithKeyValues:userInfo.extra].disableShowInputState == 1);

//    FootChatUserInfo *userInfo = [[FootChatIMService sharedWFCIMService] getUserInfo:userId refresh:NO];
//    _isShowInputState = ([FootChatUserProfileExtra mj_objectWithKeyValues:userInfo.extra].disableShowInputState == 1);
    
    [self setupNavigationItem];
    
    self.orignalDraft = [[FootChatIMService sharedWFCIMService] getConversationInfo:self.conversation].draft;
    
    if (self.conversation.type == Chatroom_Type) {
        NSString *joinedChatroomId = [[FootChatIMService sharedWFCIMService] getJoinedChatroomId];
        
        if(![ws.conversation.target isEqualToString:joinedChatroomId]) {
            __block MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:ws.view animated:YES];
            hud.label.text = LLLLLL(@"JoinChatroom");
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
                hud.label.text = LLLLLL(@"JoinChatroomFailure");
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
    
//    if (self.conversation.type == Group_Type) {
//        dispatch_async(dispatch_get_main_queue(), ^{
//            [[FootChatGroupService shared] getGroupMembers:self.conversation.target
//                                       forceUpdate:YES
//                                           success:^(NSArray<FootChatGroupMember *> * _Nonnull members) {
//                NSMutableArray *memberIds = [[NSMutableArray alloc] init];
//                for (FootChatGroupMember *member in members) {
//                    [memberIds addObject:member.memberId];
//                }
//                
//                //获取群里所有用户信息
//                [[FootChatUserService shared] getUserInfos:memberIds
//                                           inGroup:self.conversation.target
//                                           refresh:YES
//                                           success:^(NSArray<FootChatUserInfo *> * _Nonnull users) {
//                    [self.collectionView reloadData];
//                } error:^(int errorCode, NSString * _Nonnull message) {
//                }];
////                [[FootChatUserStore sharedManager] getUserInfos:memberIds inGroup:self.conversation.target];
//
//            } error:^(int code, NSString * _Nonnull msg) {
//                
//            }];
//        });
//    }
    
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
    
    [self single_get_option]; // 获取阅后即焚相关属性
    [self updateReadTime];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(single_get_option) name:kBurnAfterReadingUpdated object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                              selector:@selector(onGroupShouldUpdateReadTime:)
                                                  name:@"kGroupShouldUpdateReadTime"
                                                object:nil];
    if (_conversation.type == Group_Type) {
        [self getAnnouncementInfo];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(topMessageList) name:kCancel_Group_Announcement_Top object:nil];
        
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(onNewGroupAnnouncement:) name:@"New_Group_Announcement_Top" object:nil];
    }
}

- (void)startQueryReadStatusTimer {
    if (self.readStatusTimer) return;
    
    self.readStatusTimer = [NSTimer scheduledTimerWithTimeInterval:5.0
                                                             target:self
                                                           selector:@selector(queryReadChannelStatus)
                                                           userInfo:nil
                                                            repeats:YES];
    [[NSRunLoop mainRunLoop] addTimer:self.readStatusTimer forMode:NSRunLoopCommonModes];
}

//更新已读时间
- (void)updateReadTime{
    NSMutableDictionary *params = [@{@"to": self.conversation.target ?: @""} mutableCopy];

    // 单聊需要将对方最后一条消息的服务端 ID 一并上报，服务器据此确定
    // 本次已读具体截止到哪条消息。群聊继续沿用原来的参数，避免改变现有协议。
    if (self.conversation.type == Single_Type) {
        long long lastReceivedMessageUid = 0;

        // 优先从当前页面已加载的数据中查找，避免不必要的数据库查询。
        for (FootChatMessageModel *model in [self.modelList reverseObjectEnumerator]) {
            FootChatMessage *message = model.message;
            if (message.direction == MessageDirection_Receive && message.messageUid > 0) {
                lastReceivedMessageUid = message.messageUid;
                break;
            }
        }

        // 首次进入页面时消息列表可能尚未加载完成，从本地数据库补查对方最新消息。
        if (lastReceivedMessageUid <= 0 && self.conversation.target.length > 0) {
            NSArray<FootChatMessage *> *messages =
                [[FootChatIMService sharedWFCIMService] getMessages:self.conversation
                                                       contentTypes:nil
                                                               from:0
                                                              count:-1
                                                           withUser:self.conversation.target];
            for (FootChatMessage *message in messages) {
                if (message.messageUid > 0) {
                    lastReceivedMessageUid = message.messageUid;
                    break;
                }
            }
        }

        if (lastReceivedMessageUid > 0) {
            params[@"msgId"] = @(lastReceivedMessageUid);
        }
    }

    // 单聊：已读截止的消息没变就不重复上报。原来收到一条消息会由本页和 SDK 防抖各报一次，
    // 进出页面、打开图片/设置再返回也会报，即使没有新消息。只在成功后记录，失败下次仍会上报。
    NSNumber *readMsgId = params[@"msgId"];
    if (self.conversation.type == Single_Type && readMsgId && readMsgId.longLongValue <= self.lastReportedReadMsgId) {
        return;
    }
    __weak typeof(self) weakSelf = self;
    [[AppService sharedAppService] updateMessageReadTime:params
                                                 success:^{
        if (readMsgId) weakSelf.lastReportedReadMsgId = MAX(weakSelf.lastReportedReadMsgId, readMsgId.longLongValue);
    } error:^(int errCode, NSString * _Nonnull message) {

    }];
}

//来新的消息时定时3s后再更新自己的已读
- (void)onGroupShouldUpdateReadTime:(NSNotification *)note {
    NSString *gid = note.userInfo[@"groupId"];
    if ([gid isEqualToString:self.conversation.target]) {
        [self updateReadTime];
    }
}

//5s定时更新成员已读
- (void)queryReadChannelStatus {
    if (_conversation.type == Single_Type && [self hasSentMessageAwaitingPeerRead]) {
        [self queryChannelStatus];
    }
}

// 有没有"我发出、对方还没读"的消息。全都已读（或我没发过消息）时定时器不用查：
// 对方读了也不会改变任何显示，原来停在单聊页每分钟固定查 12 次。
// 有待读消息时照常每 5 秒查一次，已读回执的及时性不变。
- (BOOL)hasSentMessageAwaitingPeerRead {
    if (!self.hasLoadedPeerReadStatus) return YES;
    for (FootChatMessageModel *model in [self.modelList reverseObjectEnumerator]) {
        FootChatMessage *message = model.message;
        if (message.direction != MessageDirection_Send) continue;
        if (message.status != Message_Status_Sent) continue;
        return message.serverTime > self.lastPeerReadTime;
    }
    return NO;
}

//获取单聊已读时间
- (void)queryChannelStatus{
    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    if (userId.length == 0 || self.isQueryingPeerReadStatus) {
        return;
    }
    self.isQueryingPeerReadStatus = YES;
    __weak typeof(self) weakSelf = self;
    [[AppService sharedAppService] queryChannelStatus:@{@"from": self.conversation.target,
                                                        @"tos":@[userId]}
                                              success:^(NSDictionary * _Nonnull status) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        self.isQueryingPeerReadStatus = NO;

        // 成功但没有对应用户的数据时保持现状。空结果不能把已经显示的“已读”改回“未读”。
        id readTimeValue = status[userId];
        if (![readTimeValue respondsToSelector:@selector(longLongValue)]) {
            return;
        }
        [self applyPeerReadTime:[readTimeValue longLongValue]
                  currentUserId:userId
                         persist:YES];

    } error:^(int errCode, NSString * _Nonnull message) {
        __strong typeof(weakSelf) self = weakSelf;
        self.isQueryingPeerReadStatus = NO;
    }];
}

- (NSString *)trustedPeerReadCacheKeyForCurrentUserId:(NSString *)currentUserId {
    if (currentUserId.length == 0 || self.conversation.target.length == 0) {
        return nil;
    }
    return [NSString stringWithFormat:@"%@|%@", currentUserId, self.conversation.target];
}

- (NSNumber *)trustedPeerReadTimeForCurrentUserId:(NSString *)currentUserId {
    NSString *cacheKey = [self trustedPeerReadCacheKeyForCurrentUserId:currentUserId];
    if (cacheKey.length == 0) {
        return nil;
    }
    NSDictionary *cache = [[NSUserDefaults standardUserDefaults] dictionaryForKey:FootChatTrustedPeerReadTimesKey];
    id value = cache[cacheKey];
    return [value respondsToSelector:@selector(longLongValue)] ? value : nil;
}

- (void)saveTrustedPeerReadTime:(long long)peerReadTime currentUserId:(NSString *)currentUserId {
    NSString *cacheKey = [self trustedPeerReadCacheKeyForCurrentUserId:currentUserId];
    if (cacheKey.length == 0) {
        return;
    }

    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSMutableDictionary *cache = [[defaults dictionaryForKey:FootChatTrustedPeerReadTimesKey] mutableCopy];
    if (!cache) {
        cache = [NSMutableDictionary dictionary];
    }
    cache[cacheKey] = @(MAX(0, peerReadTime));
    [defaults setObject:cache forKey:FootChatTrustedPeerReadTimesKey];
}

- (void)applyPeerReadTime:(long long)peerReadTime
            currentUserId:(NSString *)currentUserId
                   persist:(BOOL)persist {
    if (self.conversation.type != Single_Type || currentUserId.length == 0) {
        return;
    }

    peerReadTime = MAX(0, peerReadTime);
    if (self.hasLoadedPeerReadStatus) {
        // 已读时间是单调递增状态。忽略延迟返回的旧请求，避免回执在两种状态间跳动。
        peerReadTime = MAX(peerReadTime, self.lastPeerReadTime);
    }
    self.lastPeerReadTime = peerReadTime;
    self.hasLoadedPeerReadStatus = YES;

    NSMutableDictionary<NSString *, NSNumber *> *stableReadDict =
        self.readDict ? [self.readDict mutableCopy] : [NSMutableDictionary dictionary];
    stableReadDict[currentUserId] = @(peerReadTime);
    self.readDict = stableReadDict;
    if (persist) {
        [[FootChatConversationStore sharedManager] saveReadDict:stableReadDict
                                                forConversation:self.conversation];
        [self saveTrustedPeerReadTime:peerReadTime currentUserId:currentUserId];
    }

    for (NSUInteger index = 0; index < self.modelList.count; index++) {
        FootChatMessageModel *model = self.modelList[index];
        model.readDict = stableReadDict;
        if (model.message.direction == MessageDirection_Receive) {
            continue;
        }

        float rate = (model.message.serverTime > 0 && model.message.serverTime <= peerReadTime) ? 1.f : 0.f;
        if (rate == model.readRate) {
            continue;
        }
        model.readRate = rate;

        // 仅修改屏幕上已有 Cell 的回执按钮，不 reload 图片/视频/文本消息本身。
        NSIndexPath *indexPath = [NSIndexPath indexPathForRow:index inSection:0];
        UICollectionViewCell *cell = [self.collectionView cellForItemAtIndexPath:indexPath];
        if ([cell isKindOfClass:FootChatMessageCell.class]) {
            [(FootChatMessageCell *)cell updateReceiptView];
        }
    }
}

// 2026-12-08 在线状态不做定时轮询（原 15 秒），靠 WS type=3 推送实时更新；
// WS 重连后服务端不补发断线期间的事件，在聊天页时查一次（3 秒节流）。
- (void)qxq_onPresenceResync:(NSNotification *)notification {
    if (self.conversation.type == Single_Type && self.isInChat) {
        [self queryOtherDeviceForce:YES];
    }
}

//获取在线状态
- (void)queryOtherDevice {
    // 30 秒内最多查一次。原来对方不在线时每收到一条消息都查；进入单聊时取用户信息的回调会调用两次，也会查两次。
    [self queryOtherDeviceForce:NO];
}

// force：收到对方实时消息时用，只限 3 秒内不重复查。
// 2026-11-11 原来统一 30 秒节流：进单聊时查到对方离线，对方 30 秒内上线并发来消息，这次查询被节流跳过；
// 而 kUserOnlineStateUpdated 推送当前 socket 实际并没有发出，于是顶部一直停在"上次在线时间"。
- (void)queryOtherDeviceForce:(BOOL)force {
    NSTimeInterval minInterval = force ? 3 : 30;
    if (self.lastOnlineQueryTime && -[self.lastOnlineQueryTime timeIntervalSinceNow] < minInterval) {
        return;
    }
    if (self.onlineStateQueryInFlight) return;
    self.onlineStateQueryInFlight = YES;
    self.lastOnlineQueryTime = [NSDate date];
    [[AppService sharedAppService] queryOtherDevices:@[self.conversation.target]
                                             success:^(NSArray<FootChatUserOnlineStateModel *> * _Nonnull onlineState) {
        self.onlineStateQueryInFlight = NO;
        if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive ||
            (!self.isInChat && self.viewIfLoaded.window == nil)) return;
        [[FootChatIMService sharedWFCIMService] putUseOnlineStates1:onlineState];
        [self topUserInfo];
    } error:^(int errCode, NSString * _Nonnull message) {
        self.onlineStateQueryInFlight = NO;
    }];
}

- (BOOL)shouldRefreshOnlineStateForReceivedMessages:(NSArray<FootChatMessage *> *)messages {
    if (self.conversation.type != Single_Type || messages.count == 0) {
        return NO;
    }
    
    BOOL hasPeerMessage = NO;
    BOOL hasLivePeerMessage = NO;
    long long nowMs = (long long)([[NSDate date] timeIntervalSince1970] * 1000);
    for (FootChatMessage *msg in messages) {
        if ([msg.conversation isEqual:self.conversation] &&
            msg.direction == MessageDirection_Receive &&
            [msg.fromUser isEqualToString:self.conversation.target]) {
            hasPeerMessage = YES;
            // 2026-11-11 只有 2 分钟内发出的消息才说明对方此刻在线（补拉的历史/离线消息不算）
            if (msg.serverTime > 0 && llabs(nowMs - msg.serverTime) < 120 * 1000) {
                hasLivePeerMessage = YES;
                break;
            }
        }
    }
    if (!hasPeerMessage) {
        return NO;
    }
    if (hasLivePeerMessage) {
        self.lastPeerLiveMessageTime = [NSDate date];
    }
    
    FootChatUserOnlineStateModel *state = [[FootChatIMService sharedWFCIMService] getUserOnlineState1:self.conversation.target];
    if ([state.online isEqualToString:@"1"]) {
        return NO;
    }
    if (hasLivePeerMessage) {
        // 先按在线显示（绿点 + 在线），并立即查询（3 秒节流）补上设备名
        [self topUserInfo];
        [self queryOtherDeviceForce:YES];
        return NO;
    }
    // 只是补拉到的旧消息：按原来的 30 秒节流查询
    return YES;
}

- (void)groupAnnouncementUpdate:(NSNotification *)noti {
    _groupAnnouncement = noti.object;
    _isUpdateGroupAnnouncement = YES;
    
    [self reloadTopMessageView];
}


- (void)onUserInfoUpdated:(NSNotification *)notification {
    NSLog(@"个人信息修改=======通知16==");
    
    NSString *userId = notification.object;
    if (userId.length > 0) {
        if ([self.conversation.target isEqualToString:userId]) {
            [[FootChatUserService shared] getUserInfo:userId
                                      refresh:YES
                                      success:^(FootChatUserInfo * _Nonnull userInfo) {
                self.targetUser = userInfo;
                [self topUserInfo];
            } error:^(int errorCode, NSString * _Nonnull message) {
                
            }];
        }
    }
}

- (void)onGroupInfoUpdated1:(NSNotification *)notification {
    if (self.conversation.type != Group_Type ||
        ([notification.object isKindOfClass:NSString.class] &&
         ![self.conversation.target isEqualToString:notification.object])) return;
    NSLog(@"群详情改变=======通知17==");
    [[FootChatGroupService shared] getGroupInfo:self.conversation.target
                                success:^(FootChatGroupInfo * _Nonnull groupInfo) {
        self.targetGroup = groupInfo;
        self.groupExtraInfo = [GroupExtraInfo mj_objectWithKeyValues:groupInfo.extra];
        [self topUserInfo];
    } error:^(int code, NSString * _Nonnull msg) {
        
    }];

}

//成员禁言刷新
- (void)onGroupMuteMember:(NSNotification *)notification {
    NSArray *targetIds = [notification object];
    if (targetIds.count > 0) {
        [[FootChatGroupService shared] getGroupMember:self.conversation.target
                                     memberId:targetIds[0]
                                      success:^(FootChatGroupMember * _Nonnull member) {
            FootChatGroupInfo *TmpgroupInfo = self.targetGroup;
            self.targetGroup = TmpgroupInfo;

        } error:^(int code, NSString * _Nonnull msg) {
            
        }];
    }
}

- (void)onGroupInfoUpdated:(NSNotification *)notification {
    NSLog(@"群详情改变=======通知17==");
    NSArray<FootChatGroupInfo *> *groupInfoList = notification.userInfo[@"groupInfoList"];
    for (FootChatGroupInfo *groupInfo in groupInfoList) {
        if ([self.conversation.target isEqualToString:groupInfo.target]) {
            self.targetGroup = groupInfo;
            self.groupExtraInfo = [GroupExtraInfo mj_objectWithKeyValues:groupInfo.extra];
            [self topUserInfo];
            break;
        }
    }
}

// 消息列表里显示对方名字、头像要用到的字段，用来判断网络返回的用户信息是否需要重建列表。
- (NSString *)userDisplaySignature:(FootChatUserInfo *)user {
    // 标题优先显示 finalName（服务端算好的最终显示名），也要比较。
    return [NSString stringWithFormat:@"%@|%@|%@|%@|%d", user.finalName ?: @"", user.displayName ?: @"", user.alias ?: @"", user.portrait ?: @"", user.deleted];
}

- (void)onGroupMemberUpdated:(NSNotification *)notification {
    if ([self.conversation.target isEqualToString:notification.object]) {
        NSLog(@"群成员发生改变=======通知105== %@",notification.object);
        // 批量进群/踢人、改昵称等会连续推送多条成员变更，原来每条都强制拉一次成员并请求一次 /group/query。
        // 合并为 0.5 秒内只执行一次。
        // 大群（几千人）全量成员一次 3~4MB，成员持续变动时 0.5 秒合并仍会不停重拉，导致主线程卡顿（Rustrak App Hang）。
        // 改为：距上次拉取不足 10 秒时，推迟到满 10 秒再拉；期间的变更合并为一次。
        NSTimeInterval since = self.lastMemberRefreshTime ? -[self.lastMemberRefreshTime timeIntervalSinceNow] : DBL_MAX;
        NSTimeInterval delay = since >= 10 ? 0.5 : MAX(0.5, 10 - since);
        [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(refreshGroupAfterMemberUpdated) object:nil];
        [self performSelector:@selector(refreshGroupAfterMemberUpdated) withObject:nil afterDelay:delay];
    }
}

- (void)refreshGroupAfterMemberUpdated {
    // 成员通知只刷新当前页面已有的本地数据，不因每条 WS 通知请求整群成员和群信息。
    // 需要准确成员名单的群设置/成员管理页面仍会通过 getCachedGroupMembers 触发一次同步。
    if (!self.navigationController) return;

    NSArray<FootChatGroupMember *> *members =
        [[FootChatGroupStore sharedManager] getGroupMembers:self.conversation.target];
    [self applyActualGroupMembers:members];
    [self.collectionView reloadData];

    FootChatGroupInfo *groupInfo =
        [[FootChatGroupStore sharedManager] getGroupInfoFromDB:self.conversation.target];
    if (groupInfo) {
        self.targetGroup = groupInfo;
        self.groupExtraInfo = [GroupExtraInfo mj_objectWithKeyValues:groupInfo.extra];
        [self topUserInfo];
    }
}

- (void)onChannelInfoUpdated:(NSNotification *)notification {
    NSLog(@"Jian=======通知19==");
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
    //  获取服务器消息
    [[FootChatIMService sharedWFCIMService] getRemoteMessages:weakSelf.conversation before:self.lastUid count:10 contentTypes:nil success:^(NSArray<FootChatMessage *> *messages) {
        NSMutableArray *reversedMsgs = [[NSMutableArray alloc] init];
        for (FootChatMessage *msg in messages) {
            [reversedMsgs insertObject:msg atIndex:0];
            //            NSLog(@"MSG====%@",msg.toJsonObj);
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
        // 2026-12-08 SEQ 阶段（参照 Mac ensureHistoryMessages）：翻页前看本地 seq 是否连续，缺了先向服务器补这一段再从本地读。
        [self qxq_ensureHistoryBeforeOldest:^{
            [weakSelf qxq_loadLocalOlderMessages:completion];
        }];
    } else {
        [self qxq_loadNewerMessages:completion];
    }
}

// 2026-12-08 服务器对某锚点返回过空（入群前、超出保留时间、已删除）：本地缺口是永久的，本次运行内不再补拉。
static NSMutableSet<NSString *> *QXQEmptyHistoryAnchors(void) {
    static NSMutableSet *set;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ set = [NSMutableSet set]; });
    return set;
}

- (void)qxq_ensureHistoryBeforeOldest:(dispatch_block_t)done {
    long long oldestUid = 0;
    for (FootChatMessageModel *model in self.modelList) {
        if (model.message.messageUid > 0 && (oldestUid == 0 || model.message.messageUid < oldestUid)) oldestUid = model.message.messageUid;
    }
    FootChatConversation *conversation = self.conversation;
    if (oldestUid <= 0 || !conversation.target.length || conversation.type == Chatroom_Type) { done(); return; }
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSNumber *anchor = [[FootChatMessageStore sharedManager] historyGapAnchorForConversation:conversation anchorUid:oldestUid count:10];
        NSString *userId = [[NSUserDefaults standardUserDefaults] stringForKey:@"savedUserId"] ?: @"";
        NSString *key = anchor ? [NSString stringWithFormat:@"%@:%d:%@:%@", userId, (int)conversation.type, conversation.target, anchor] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!anchor || [QXQEmptyHistoryAnchors() containsObject:key]) { done(); return; }
            [[FootChatSocketService sharedInstance] loadHistoryMessages:conversation msgId:anchor.longLongValue offset:-10
                                                             completion:^(NSInteger fetched, BOOL hasMore) {
                if (fetched == 0) [QXQEmptyHistoryAnchors() addObject:key];
                done();
            }];
        });
    });
}

- (void)qxq_loadLocalOlderMessages:(void (^ __nullable)(BOOL more))completion {
    __weak typeof(self) weakSelf = self;
    {
        //按照时间过滤serverTime
        long lastIndex = 0;
        if (weakSelf.modelList.count) {
            lastIndex = [weakSelf.modelList firstObject].message.serverTime;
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
    }
}

- (void)qxq_loadNewerMessages:(void (^ __nullable)(BOOL more))completion {
    __weak typeof(self) weakSelf = self;
    {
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
    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    if(!self.silentJoinChatroom) {
        FootChatTipNotificationContent *tip = [[FootChatTipNotificationContent alloc] init];
        FootChatUserInfo *userInfo = [[FootChatUserStore sharedManager] getUserInfo:userId];
        NSString *name = userInfo.alias.length > 0 ? userInfo.alias : userInfo.displayName;
        if (userInfo.finalName.length > 0) {
            name = userInfo.finalName;
        }
        if (_isChinese) {
            tip.tip = UNString(@"欢迎 %@ 加入聊天室", name);
        }else {
            tip.tip = UNString(@"Welcome %@ to the chat room", name);
        }
        [self sendMessage:tip];
    }
}

- (void)sendChatroomLeaveMessage {
    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    __block FootChatConversation *strongConv = self.conversation;
    if(!self.silentJoinChatroom) {
        dispatch_async(dispatch_get_main_queue(), ^{
            FootChatTipNotificationContent *tip = [[FootChatTipNotificationContent alloc] init];
            FootChatUserInfo *userInfo = [[FootChatUserStore sharedManager] getUserInfo:userId];
            NSString *name = userInfo.alias.length > 0 ? userInfo.alias : userInfo.displayName;
            if (userInfo.finalName.length > 0) {
                name = userInfo.finalName;
            }
            if (self->_isChinese) {
                tip.tip = UNString(@"%@ 离开了聊天室", name);
            }else {
                tip.tip = UNString(@"%@ left the chat room", name);
            }
            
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


- (void)onSearchBarBtn:(id)sender {
    if (self.multiSelecting) {
        for (FootChatMessageModel *model in self.modelList) {
            if (model.selected && ![self.selectedMessageIds containsObject:@(model.message.messageId)]) {
                [self.selectedMessageIds addObject:@(model.message.messageId)];
            }
        }
        
        FootChatConversationSearchVC *mvc = [[FootChatConversationSearchVC alloc] init];
        mvc.conversation = self.conversation;
        mvc.hidesBottomBarWhenPushed = YES;
        mvc.messageSelecting = YES;
        mvc.selectedMessageIds = self.selectedMessageIds;
        [self.navigationController pushViewController:mvc animated:YES];
    }
}
// 2026-12-08 WS 推送对方上线不带设备，单独查一次补设备名（3 秒节流）。
- (void)qxq_onPresenceNotification:(NSNotification *)notification {
    if (self.conversation.type != Single_Type || !self.isInChat) return;
    if (![FootChatSocketService isPresenceOnlineNotification:notification forUser:self.conversation.target]) return;
    [self queryOtherDeviceForce:YES];
}

- (void)updateUserOnlineState {
    NSLog(@"Jian=======通知12==");
    [self topUserInfo];
    [self updateTitle];
}
- (void)updateTitle {
    if(self.conversation.type == Single_Type || self.conversation.type == SecretChat_Type) {
        // 2026-12-04 与 PC 一致：好友备注 > displayName，不用 finalName。
        if(self.targetUser.alias.length) {
            self.title = self.targetUser.alias;
        } else if(self.targetUser.displayName.length == 0 && self.targetUser.finalName.length) {
            self.title = self.targetUser.finalName; // 2026-12-05 兜底
        } else if(self.targetUser.displayName.length == 0) {
            // 2026-12-05 聊天标题不显示 UID，查不到名字就只显示「用户」
            self.title = LLLLLL(@"User");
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
                            self.title = [NSString stringWithFormat:@"%@(%@)", self.title, (_isChinese?@"电脑在线":@"Computer online")];
                        } else if(padState == 0) {
                            self.title = [NSString stringWithFormat:@"%@(%@)", self.title, _isChinese?@"平板在线":@"Tablet online"];
                        } else if(webState == 0) {
                            self.title = [NSString stringWithFormat:@"%@(%@)", self.title, _isChinese?@"网页在线":@"Web online"];
                        } else if(wxState == 0) {
                            self.title = [NSString stringWithFormat:@"%@(%@)", self.title, _isChinese?@"小程序在线":@"Mini program online"];
                        } else if(mobileState == 0) {
                            self.title = [NSString stringWithFormat:@"%@(%@)", self.title, _isChinese?@"手机在线":@"Mobile online"];
                        }
                    } else if(onlineState.customState.state == 1) {
                        self.title = [NSString stringWithFormat:@"%@(%@)", self.title, _isChinese?@"忙碌":@"Busy"];
                    } else if(onlineState.customState.state == 2 || onlineState.customState.state == 3) {
                        self.title = [NSString stringWithFormat:@"%@(%@)", self.title, _isChinese?@"离开":@"Leave"];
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
        //        self.navigationItem.backBarButtonItem.title = self.title;
    } else if(self.conversation.type == Group_Type) {
        if(self.targetGroup.displayName.length == 0) {
            self.navigationItem.title = LLLLLL(@"GroupChat");
            //            self.navigationItem.backBarButtonItem.title = @"信息";
        } else {
            self.navigationItem.title = [NSString stringWithFormat:@"%@(%ld)", self.targetGroup.displayName, (long)[self displayedGroupMemberCount]];
            //            self.navigationItem.backBarButtonItem.title = self.targetGroup.displayName;
        }
    } else if(self.conversation.type == Channel_Type) {
        if(self.targetChannel.name.length == 0) {
            self.navigationItem.title = LLLLLL(@"Channel");
            //            self.navigationItem.backBarButtonItem.title = @"信息";
        } else {
            self.navigationItem.title = self.targetChannel.name;
            //            self.navigationItem.backBarButtonItem.title = self.targetChannel.name;
        }
    } else if (self.conversation.type == Chatroom_Type) {
        if(self.targetChatroom.title.length == 0) {
            self.navigationItem.title = LLLLLL(@"Chatroom");
            //            self.navigationItem.backBarButtonItem.title = @"信息";
        } else {
            self.navigationItem.title = self.targetChatroom.title;
            //            self.navigationItem.backBarButtonItem.title = self.targetChatroom.title;
        }
    }
}

- (void)setTargetUser:(FootChatUserInfo *)targetUser {
    _targetUser = targetUser;
    [self updateTitle];
}

// 2026-12-08 群已解散（群主才会进到这里，普通成员的会话已删除）：可以查看聊天记录，不能发消息。返回是否已解散。
- (BOOL)qxq_applyGroupDismissedIfNeeded {
    if (self.conversation.type != Group_Type ||
        ![[FootChatGroupStore sharedManager] isGroupDismissed:self.conversation.target]) return NO;
    self.chatInputBar.muteText = (_isChinese ? @"该群已解散" : @"The group has been disbanded");
    if (self.chatInputBar.inputBarStatus != ChatInputBarMuteStatus) {
        self.chatInputBar.inputBarStatus = ChatInputBarMuteStatus;
        if (self.isInChat) [self clearCurrentDraft];
    }
    return YES;
}

- (void)qxq_onGroupDismissed:(NSNotification *)notification {
    if (![[notification.object description] isEqualToString:self.conversation.target]) return;
    if ([notification.userInfo[@"isOwner"] boolValue]) {
        [self qxq_applyGroupDismissedIfNeeded];
        return;
    }
    // 普通成员：会话和聊天记录已删除，退出聊天页（群设置等子页面一起退出）。
    self.qxq_conversationRemoved = YES;
    [self.view endEditing:YES];
    UIView *toastView = self.navigationController.view ?: self.view;
    [toastView makeToast:(_isChinese ? @"该群已被群主解散" : @"The group has been disbanded by the owner") duration:1.5 position:CSToastPositionCenter];
    [self.navigationController popToRootViewControllerAnimated:YES];
}

- (void)setTargetGroup:(FootChatGroupInfo *)targetGroup {
    _targetGroup = targetGroup;
    self.groupExtraInfo = [GroupExtraInfo mj_objectWithKeyValues:targetGroup.extra];
    _tzboeuNameLabel.text = [NSString stringWithFormat:@"%@ (%ld)", _targetGroup.name, (long)[self displayedGroupMemberCount]];
    [self updateTitle];
    if ([self qxq_applyGroupDismissedIfNeeded]) return; // 已解散：不按禁言状态恢复输入框
    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    ChatInputBarStatus defaultStatus = ChatInputBarDefaultStatus;
    ChatInputBarStatus previousStatus = self.chatInputBar.inputBarStatus;
    FootChatGroupMember *member = [[FootChatGroupStore sharedManager] getGroupMember:targetGroup.target memberId:userId];
    BOOL canSpeakWhenMuted = [self canSpeakWhenGroupMuted:member];
    if (targetGroup.mute || member.type == Member_Type_Muted || [member.mute isEqualToString:@"1"]) {
        if ([targetGroup.owner isEqualToString:userId]) {
            self.chatInputBar.inputBarStatus =  defaultStatus;
        } else if(targetGroup.mute && (member.type == Member_Type_Allowed || canSpeakWhenMuted)) {
            self.chatInputBar.inputBarStatus =  defaultStatus;
        } else {
            FootChatGroupMember *gm = [[FootChatGroupStore sharedManager] getGroupMember:targetGroup.target memberId:userId];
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
    if (self.isInChat &&
        previousStatus != ChatInputBarMuteStatus &&
        self.chatInputBar.inputBarStatus == ChatInputBarMuteStatus) {
        [self clearCurrentDraft];
    }
}

- (BOOL)canSpeakWhenGroupMuted:(FootChatGroupMember *)member {
    if (!member.extra.length) {
        return NO;
    }
    NSDictionary *extraDict = member.extra.mj_JSONObject;
    if (![extraDict isKindOfClass:NSDictionary.class]) {
        return NO;
    }
    return [extraDict[@"speakWhenMuted"] integerValue] == 1;
}

- (void)clearCurrentDraft {
    self.orignalDraft = nil;
    self.chatInputBar.draft = nil;
    [[FootChatIMService sharedWFCIMService] setConversation:self.conversation draft:nil];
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
    [[FootChatUserService shared] getUserInfo:userId
                              refresh:YES
                              success:^(FootChatUserInfo * _Nonnull userInfo) {
        self.targetUser = userInfo;
    } error:^(int errorCode, NSString * _Nonnull message) {
        
    }];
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
    [self updateMultiSelectActionState];
}
- (UIView *)multiSelectPanel {
    if (!_multiSelectPanel) {
        if (!self.backgroundView) {
            return nil;
        }
        _multiSelectPanel = [[UIView alloc] initWithFrame:CGRectMake(0, self.backgroundView.bounds.size.height - CHAT_INPUT_BAR_HEIGHT, self.backgroundView.bounds.size.width, CHAT_INPUT_BAR_HEIGHT)];
        _multiSelectPanel.backgroundColor = [UIColor colorWithHexString:@"0xf7f7f7"];
        UIButton *deleteBtn = [[UIButton alloc] initWithFrame:CGRectMake(0, 0, _multiSelectPanel.bounds.size.width/2, _multiSelectPanel.bounds.size.height)];
        [deleteBtn setTitle:LLLLLL(@"Delete") forState:UIControlStateNormal];
        [deleteBtn addTarget:self action:@selector(onDeleteMultiSelectedMessage:) forControlEvents:UIControlEventTouchDown];
        [deleteBtn setTitleColor:[UIColor redColor] forState:UIControlStateNormal];
        [_multiSelectPanel addSubview:deleteBtn];
        
        UIButton *forwardBtn = [[UIButton alloc] initWithFrame:CGRectMake(_multiSelectPanel.bounds.size.width/2, 0, _multiSelectPanel.bounds.size.width/2, _multiSelectPanel.bounds.size.height)];
        [forwardBtn setTitle:LLLLLL(@"Forwarding") forState:UIControlStateNormal];
        [forwardBtn addTarget:self action:@selector(onForwardMultiSelectedMessage:) forControlEvents:UIControlEventTouchDown];
        [forwardBtn setTitleColor:[UIColor systemGreenColor] forState:UIControlStateNormal];
        // 未选消息时灰色不可点；enabled=NO 时 VoiceOver 也会读"变暗"。
        [forwardBtn setTitleColor:[UIColor colorWithHexString:@"#BBBBBB"] forState:UIControlStateDisabled];
        [_multiSelectPanel addSubview:forwardBtn];
        self.multiForwardBtn = forwardBtn;

        [self.backgroundView addSubview:_multiSelectPanel];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(updateMultiSelectActionState) name:@"FootChatMessageSelectionChanged" object:nil];
    }
    return _multiSelectPanel;
}

- (void)updateMultiSelectActionState {
    BOOL hasSelection = NO;
    if (self.multiSelecting) {
        hasSelection = self.selectedMessageIds.count > 0;
        if (!hasSelection) {
            for (FootChatMessageModel *model in self.modelList) {
                if (model.selected) { hasSelection = YES; break; }
            }
        }
    }
    self.multiForwardBtn.enabled = hasSelection;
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
    if (messages.count == 0) {
        return;
    }
    // 选中的消息里有正在上传的图片/视频/文件：提示后保持多选状态，不弹转发方式
    if (![self qxq_canForwardMessages:messages inView:self.view]) {
        return;
    }

    // 弹出"逐条/合并转发"时保持多选状态；选了转发方式才退出，点取消回到多选、已选消息保留。
    __weak typeof(self) weakSelf = self;
    void (^exitMultiSelect)(void) = ^{
        [weakSelf.selectedMessageIds removeAllObjects];
        weakSelf.multiSelecting = NO;
    };

    UIAlertController *alertController = [UIAlertController alertControllerWithTitle:nil message:nil preferredStyle:UIAlertControllerStyleActionSheet];

    UIAlertAction *cancelAction = [UIAlertAction actionWithTitle:LLLLLL(@"Cancel") style:UIAlertActionStyleCancel handler:nil];

    UIAlertAction *oneByOneAction = [UIAlertAction actionWithTitle:LLLLLL(@"ForwardingOneByOne") style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        exitMultiSelect();
        NFCNUOEYForwardVC *controller = [[NFCNUOEYForwardVC alloc] init];
        controller.messages = messages;
//        UINavigationController *navi = [[UINavigationController alloc] initWithRootViewController:controller];
//        [self.navigationController presentViewController:navi animated:YES completion:nil];
        [self.navigationController pushViewController:controller animated:YES];
        
    }];
    UIAlertAction *AllInOneAction = [UIAlertAction actionWithTitle:LLLLLL(@"MergeForward") style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        exitMultiSelect();
        FootChatCompositeMessageContent *compositeContent = [[FootChatCompositeMessageContent alloc] init];
        
        if (self.conversation.type == Single_Type) {
            NSString *title = nil;
            if (self.targetUser.finalName.length > 0) {
                title = self.targetUser.finalName;
            } else if(self.targetUser.alias.length) {
                title = self.targetUser.alias;
            } else if(self.targetUser.displayName.length == 0) {
                title = LLLLLL(@"User");
            } else {
                title = self.targetUser.displayName;
            }
            NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
            FootChatUserInfo *myself = [[FootChatUserStore sharedManager] getUserInfo:userId];
            NSString *myname = myself.displayName;
            if (myself.finalName.length > 0) {
                myname = myself.finalName;
            }
            if (self->_isChinese) {
                compositeContent.title = [NSString stringWithFormat:@"%@和%@ 的聊天记录", title, myname];
            }else {
                compositeContent.title = [NSString stringWithFormat:@"%@ and %@'s chat history", title, myname];
            }
        } else if (self.conversation.type == Group_Type) {
            compositeContent.title = self->_isChinese?@"群的聊天记录":@"Group chat history";
        } else if (self.conversation.type == Channel_Type) {
            compositeContent.title = self->_isChinese?@"频道的聊天记录":@"Channel chat history";
        } else if(self.conversation.type == SecretChat_Type) {
            compositeContent.title = self->_isChinese?@"密聊记录":@"Secret chat history";
        } else {
            compositeContent.title = self->_isChinese?@"聊天记录":@"Chat history";
        }
        
        compositeContent.messages = messages;
        FootChatMessage *msg = [[FootChatMessage alloc] init];
        msg.content = compositeContent;
        
        NFCNUOEYForwardVC *controller = [[NFCNUOEYForwardVC alloc] init];
        controller.message = msg;
        UINavigationController *navi = [[UINavigationController alloc] initWithRootViewController:controller];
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
    
    self.backgroundView.backgroundColor = UIColor.clearColor;
    self.collectionView.backgroundColor = UIColor.clearColor;
    self.collectionView.showsHorizontalScrollIndicator = NO;
    self.collectionView.showsVerticalScrollIndicator = NO;
    self.collectionView.alwaysBounceVertical = YES;
    
    
    self.view.backgroundColor = UIColor.whiteColor;
    if ([NSUserDefaults.standardUserDefaults boolForKey:kAppearanceStatus] == NO) { // NO  纯净模式
        
    }else { // 0815新增
        [self.view addSubview:self.chatBgImgV];
        [self.view sendSubviewToBack:self.chatBgImgV];
    }
    
    [self registerCell:[FootChatTextCell class] forContent:[FootChatTextMessageContent class]];
    [self registerCell:[FootChatTextCell class] forContent:[FootChatPTextMessageContent class]];
    [self registerCell:[FootChatImageCell class] forContent:[FootChatImageMessageContent class]];
    [self registerCell:[FootChatVoiceCell class] forContent:[FootChatSoundMessageContent class]];
    [self registerCell:[FootChatVoiceCell class] forContent:[FootChatPTTSoundMessageContent class]];
    [self registerCell:[FootChatVideoCell class] forContent:[FootChatVideoMessageContent class]]; // 视频类型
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
    
    // 自定义群公告消息 1130
    [self registerCell:[FootChatAnnouncementCell class] forContent:[FootChatAnnouncementMessageContent class]];
    
    
    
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
        if (userInfo.finalName.length > 0) {
            name = userInfo.finalName;
        } else if(userInfo.alias.length) {
            name = userInfo.alias;
        } else if(userInfo.groupAlias.length) {
            name = userInfo.groupAlias;
        } else if(userInfo.displayName.length) {
            name = userInfo.displayName;
        }
        
        NSString *title;
        if(typingType == Typing_VOICE) {
            title = _isChinese?@"对方正在录音...":@"The other party is recording...";
        } else if(typingType == Typing_CAMERA) {
            title = _isChinese?@"对方正在拍照...":@"The other party is taking a picture";
        } else if(typingType == Typing_LOCATION) {
            title = _isChinese?@"对方正在选取位置...":@"The other party is selecting a location";
        } else if(typingType == Typing_FILE) {
            title = _isChinese?@"对方正在选取文件...":@"The other party is selecting a file";
        } else {
            title = _isChinese?@"对方正在输入...":@"The other party is entering...";
        }
        if (_isShowInputState == 1) {
            _onlineLabel.text = title;
        }
        //        self.navigationItem.title = [NSString stringWithFormat:@"%@ %@", name, title];
    } else if(self.typingDict.count > 1) {
        if (_isShowInputState == 1) {
            _onlineLabel.text = [NSString stringWithFormat:@"%ld%@",self.typingDict.count, (_isChinese?@"人正在输入":@" people are entering")];
        }
        //        self.navigationItem.title = [NSString stringWithFormat:@"%ld人正在输入", self.typingDict.count];
    }
}

- (void)checkUserTyping {
    NSMutableArray<NSString *> *expiredKeys = [[NSMutableArray alloc] init];
    int64_t now = [[[NSDate alloc] init] timeIntervalSince1970];
//    NSLog(@"now====%lld",now);
//    NSLog(@"typingDict====%@",self.typingDict);
    [self.typingDict enumerateKeysAndObjectsUsingBlock:^(NSString * _Nonnull key, NSDictionary * _Nonnull obj, BOOL * _Nonnull stop) {
        int64_t timestamp = [obj[@"timestamp"] longLongValue];
        if(now - timestamp > 5) {
            [expiredKeys addObject:key];
        }
    }];
    [self.typingDict removeObjectsForKeys:expiredKeys];
    
    if (self.typingDict.count) {
        [self showTyping];
    } else {
        [self stopShowTyping];
        if (_saveOnlineText) {
            _onlineLabel.text = _saveOnlineText;
        }
    }
}

- (void)stopShowTyping {
    if (self.showTypingTimer != nil) {
        [self.showTypingTimer invalidate];
        self.showTypingTimer = nil;
        if (self.conversation.type == Single_Type || self.conversation.type == SecretChat_Type) {
            self.targetUser = self.targetUser;
        } else if(self.conversation.type == Group_Type) {
            self.targetGroup = self.targetGroup;
            self.groupExtraInfo = [GroupExtraInfo mj_objectWithKeyValues:self.targetGroup.extra];
        } else if(self.conversation.type == Channel_Type) {
            self.targetChannel = self.targetChannel;
        } else if(self.conversation.type == Group_Type) {
            self.targetGroup = self.targetGroup;
            self.groupExtraInfo = [GroupExtraInfo mj_objectWithKeyValues:self.targetGroup.extra];
        }
    }
}

- (void)onResetKeyboard:(id)sender {
    [self.chatInputBar resetInputBarStatue];
}

- (void)didReceiveMemoryWarning {
    [super didReceiveMemoryWarning];
}

// 只重新绑定可见的图片 cell，不 reloadData，避免整页重排和滚动位置跳动。
- (void)refreshVisibleImageCells {
    for (UICollectionViewCell *cell in self.collectionView.visibleCells) {
        if ([cell isKindOfClass:[FootChatImageCell class]]) {
            FootChatImageCell *imageCell = (FootChatImageCell *)cell;
            if (imageCell.model) {
                imageCell.model = imageCell.model;
            }
        }
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    NSLog(@"count=====%ld",_topMessages.count);
    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
//    _isManager = ([self isGroupOwner] || [self isGroupManager:userId]); // 0227
    if (!self.firstAppear) {
        [self.chatInputBar willAppear];
    }
    
    self.tabBarController.tabBar.hidden = YES;
    BOOL needReloadOnAppear = NO;
    
    if (self.navigationController.viewControllers.count > 1) {          // 记录系统返回手势的代理
        _scrollBackDelegate = self.navigationController.interactivePopGestureRecognizer.delegate;          // 设置系统返回手势的代理为当前控制器
        self.navigationController.interactivePopGestureRecognizer.delegate = self;
    }
    
    if (self.conversation.type == Group_Type) {
        // 群详情页会在展示时刷新服务器成员列表；返回聊天页时直接读取更新后的
        // 本地全量结果，既能立即刷新人数，也不会额外重复请求 /group/members。
        // 原来在主线程读取整个群的成员（大群几千人），后台正在写库时主线程排队等待，卡 3 秒以上
        // （Rustrak QXQ-IOS-1-1，500.0.0(7) 上 1 次）。改为后台读取，读完回主线程更新人数；
        // 期间页面已释放、换了会话、切换了账号，或又触发了一次读取，则丢弃这次结果。
        NSString *groupId = self.conversation.target;
        NSString *userId = [[NSUserDefaults standardUserDefaults] stringForKey:@"savedUserId"] ?: @"";
        static const void *kMemberLoadTokenKey = &kMemberLoadTokenKey;
        NSUInteger token = [objc_getAssociatedObject(self, kMemberLoadTokenKey) unsignedIntegerValue] + 1;
        objc_setAssociatedObject(self, kMemberLoadTokenKey, @(token), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        __weak typeof(self) weakSelfForMembers = self;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSArray<FootChatGroupMember *> *members = groupId.length ? [[FootChatGroupStore sharedManager] getGroupMembers:groupId] : nil;
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelfForMembers) strongSelf = weakSelfForMembers;
                if (!strongSelf || members.count == 0) return;
                if ([objc_getAssociatedObject(strongSelf, kMemberLoadTokenKey) unsignedIntegerValue] != token) return;
                if (![strongSelf.conversation.target isEqualToString:groupId]) return;
                if (![([[NSUserDefaults standardUserDefaults] stringForKey:@"savedUserId"] ?: @"") isEqualToString:userId]) return;
                [strongSelf applyActualGroupMembers:members];
            });
        });
        BOOL showAlias = ![[FootChatIMService sharedWFCIMService] isHiddenGroupMemberName:self.targetGroup.target];
        if (self.showAlias != showAlias) {
            self.showAlias = showAlias;
            needReloadOnAppear = YES;
        }
    }
    
    // 从搜索页多选返回时已选数量可能变化，刷新"转发"按钮状态。
    if (self.multiSelecting) {
        [self updateMultiSelectActionState];
    }
    if (needReloadOnAppear) {
        [self.collectionView reloadData];
    } else if (!self.firstAppear) {
        // 从大图浏览返回时原图已进缓存；可见图片 cell 重新绑定 model，即时由缩略图切换为原图。
        [self refreshVisibleImageCells];
    }

    if (self.firstAppear) {
        self.firstAppear = NO;
        [self scrollToBottom:NO];
    }
    [self updateTitle];
    
    self.isInChat = YES;
    [self startQueryReadStatusTimer];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    // 播放器（含点系统 ✕ 关闭）消失后回到聊天：停止播放状态观察和按钮自动隐藏计时。
    if (self.videoRateObserver && !self.presentedViewController) [self stopObservingVideoPlayer];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (!self.qxq_conversationRemoved && [FootChatIMService.sharedWFCIMService isEnableSyncDraft]) {
        NSString *newDraft = self.chatInputBar.draft;
        if (![self.orignalDraft isEqualToString:newDraft]) {
            self.orignalDraft = newDraft;
            [[FootChatIMService sharedWFCIMService] setConversation:self.conversation draft:newDraft];
        }
    }
    // 设置系统返回手势的代理为我们刚进入控制器的时候记录的系统的返回手势代理
    self.navigationController.interactivePopGestureRecognizer.delegate = _scrollBackDelegate;
    
    [self.chatInputBar resetInputBarStatue];
    
    self.isInChat = NO;
    [self.readStatusTimer invalidate];
    self.readStatusTimer = nil;
    [self updateReadTime];
}


    // voip: onReceiveCallOngoingNotifications removed

- (void)onReceiveMessages:(NSNotification *)notification {
    NSLog(@"收到新的消息=======通知1==");
    if ((_conversation.type == Single_Type) && (_isShowInputState)) {
        if (_saveOnlineText) {
            _onlineLabel.text = _saveOnlineText;
        }
    }
    NSArray<FootChatMessage *> *messages = notification.object;
    if ([self shouldRefreshOnlineStateForReceivedMessages:messages]) {
        [self queryOtherDevice];
    }
    // 2026-11-11 补拉历史期间不逐批追加（原来每批都接到底部并滚动，看起来在中间区域疯狂滑动加载）
    if ([self qxq_deferMessagesDuringHistorySync:messages]) {
        return;
    }
    // 2026-11-11 从搜索定位到中间位置时（下面还有没加载的消息），新消息不直接接到列表底部，
    // 否则中间会断一截；往下滑到底时会按顺序加载进来。
    if (!self.hasNewMessage) {
        [self appendMessages:messages newMessage:YES highlightId:0 forceButtom:NO];
    }
    
    // voip: ongoingCalls removed
    
    BOOL isActivelyViewingConversation = self.isInChat &&
        UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
    BOOL hasIncomingMessageInCurrentConversation = NO;
    NSString *currentUserId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    for (FootChatMessage *message in messages) {
        if ([message.conversation isEqual:self.conversation] &&
            message.direction == MessageDirection_Receive &&
            ![message.fromUser isEqualToString:currentUserId]) {
            hasIncomingMessageInCurrentConversation = YES;
            break;
        }
    }
    if (isActivelyViewingConversation && hasIncomingMessageInCurrentConversation) {
        [[FootChatIMService sharedWFCIMService] clearUnreadStatus:self.conversation];
        if (self.conversation.type == Single_Type) {
            [self updateReadTime];
        }
    }
}

// 撤回的通知消息
- (void)onRecallMessages:(NSNotification *)notification {
    NSLog(@"回撤=======通知2==");
    long long messageUid = [notification.object longLongValue];
    if (self.conversation.type != Chatroom_Type) {
        FootChatMessage *msg = [[FootChatIMService sharedWFCIMService] getMessageByUid:messageUid];
        if (msg != nil) {
            for (int i = 0; i < self.modelList.count; i++) {
                FootChatMessageModel *model = [self.modelList objectAtIndex:i];
                if (model.message.messageUid == messageUid) {
                    model.message = msg;
                    if ([model.message.content isKindOfClass:NSClassFromString(@"FootChatRecallMessageContent")]) { // 0415
                        continue;
                    }
                    [self qxq_reloadItemsAtIndexPaths:@[[NSIndexPath indexPathForRow:i inSection:0]]];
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
                
                [self qxq_reloadItemsAtIndexPaths:@[[NSIndexPath indexPathForRow:i inSection:0]]];
                break;
            }
        }
    }
}

- (void)onDeleteMessages:(NSNotification *)notification {
    NSLog(@"删除=======通知3==");
    long long messageUid = [notification.object longLongValue];
    
    NSInteger indexToDelete = NSNotFound;
    for (int i = 0; i < self.modelList.count; i++) {
        FootChatMessageModel *model = self.modelList[i];
        if (model.message.messageUid == messageUid) {
            indexToDelete = i;
            break;
        }
    }

    if (indexToDelete != NSNotFound) {
        [self.collectionView performBatchUpdates:^{
            [self.modelList removeObjectAtIndex:indexToDelete];
            [self.collectionView deleteItemsAtIndexPaths:@[[NSIndexPath indexPathForRow:indexToDelete inSection:0]]];
        } completion:nil];
    }
}

/**
 发送消息
 
 conversation 会话
 content 消息内容
 toUsers 在会话中只发给该用户，如果为空则发到会话中
 expireDuration 消息的有效期，0不限期，单位秒
 successBlock 成功的回调
 errorBlock 失败的回调
 消息实体
 */
- (void)showRelationTip:(NSString *)text {
    if (text.length == 0) return;
    if (!self.relationTipLabel) {
        UILabel *label = [[UILabel alloc] init];
        label.font = [UIFont systemFontOfSize:13];
        label.textColor = [UIColor colorWithHexString:@"#E5484D"];
        label.backgroundColor = [UIColor colorWithHexString:@"#FFF1F0"];
        label.textAlignment = NSTextAlignmentCenter;
        label.numberOfLines = 0;
        label.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        self.relationTipLabel = label;
    }
    self.relationTipLabel.text = text;
    self.relationTipLabel.accessibilityLabel = text;
    // 覆盖在消息列表顶部，不改 collectionView 的 frame（键盘弹起等逻辑会重设它）。
    CGFloat width = self.backgroundView.bounds.size.width;
    CGFloat textHeight = ceil([text boundingRectWithSize:CGSizeMake(width - 32, CGFLOAT_MAX)
                                                 options:NSStringDrawingUsesLineFragmentOrigin
                                              attributes:@{NSFontAttributeName: self.relationTipLabel.font}
                                                 context:nil].size.height);
    self.relationTipLabel.frame = CGRectMake(0, 0, width, MAX(32, textHeight + 16));
    if (self.relationTipLabel.superview != self.backgroundView) {
        [self.backgroundView addSubview:self.relationTipLabel];
    }
    [self.backgroundView bringSubviewToFront:self.relationTipLabel];
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, text);
}

- (void)hideRelationTip {
    [self.relationTipLabel removeFromSuperview];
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
        NSLog(@"发送消息成功==");
        if ([content isKindOfClass:[FootChatStickerMessageContent class]]) {
            [ws saveStickerRemoteUrl:(FootChatStickerMessageContent *)content];
        }
        if (![content isKindOfClass:[FootChatTypingMessageContent class]]) {
            [ws.chatInputBar resetTyping];
        }
        //        for (FootChatMessageModel *msg in _modelList) {
        //            NSLog(@"0000======%@",msg.message.toJsonObj);
        //        }
        
    } error:^(int error_code) {
        // 失败原因提示统一在 onSendingMessage: 里按服务端返回文字处理（服务端多种失败都返回 500，不能按码值判断）。
        if ([content isKindOfClass:[FootChatStickerMessageContent class]]) {
            [ws removeLocalStickerPreviewForContent:(FootChatStickerMessageContent *)content];
        }
        //        ERROR_CODE_NOT_IN_GROUP
        NSLog(@"发送消息失败==(%d)", error_code);
    }];
}
/** messageUid = 0的原因在这儿、   messageUid一直没有值
 修改方式：在FootChatIMService 3759行添加一个判断 if (![content.class isEqual:NSClassFromString(@"FootChatImageMessageContent")])
 不确定会不会导致其他的问题。
 */
// 从本页转发给当前对话（AppService qxq_storeForwardedCopies 写库后发出）：加到列表底部。
// appendMessages 会过滤掉其他会话、按 messageUid / messageId 去重。
- (void)onForwardedMessagesStored:(NSNotification *)notification {
    NSArray<FootChatMessage *> *messages = [notification.object isKindOfClass:NSArray.class] ? notification.object : nil;
    if (messages.count == 0) return;
    [self qxq_resetToLatestIfDetached]; // 2026-11-11 停在中间位置时先换成最新消息，避免发出的消息接在断层后面
    [self appendMessages:messages newMessage:YES highlightId:0 forceButtom:YES];
}

// 断线重连补拉期间插入到已有消息中间的消息（FootChatSocketService 发出）：插到列表里正确位置。
// appendMessages 按会话过滤、按 uid / messageId 去重，加入后按时间排序；不强制滚到底部，不清未读、不响提示音。
- (void)onHistoryMessagesInserted:(NSNotification *)notification {
    NSArray<FootChatMessage *> *messages = [notification.object isKindOfClass:NSArray.class] ? notification.object : nil;
    if (messages.count == 0) return;
    if ([self qxq_deferMessagesDuringHistorySync:messages]) return; // 2026-11-11 补拉期间同样延后处理
    [self appendMessages:messages newMessage:YES highlightId:0 forceButtom:NO];
}

- (void)onMessageUpdated:(NSNotification *)notification {
    FootChatConversation *updatedConversation = notification.userInfo[@"conversation"];
    if (updatedConversation && ![updatedConversation isEqual:self.conversation]) return;
    NSLog(@"MessageUpdated=======通知8==");
    
    long messageId = [notification.object longValue];
    // 2026-11-21 Rustrak 31.0 卡顿：重连后服务器补推已显示过的消息时，每条都在主线程同步读一次库，
    // 一批几十上百条会卡 5 秒。收消息批量写入带 qxqReceivedBatch 标记的，改为合并后在后台读库、回主线程更新。
    // 其他来源（发送状态等）仍走下面原来的同步逻辑。
    if ([notification.userInfo[@"qxqReceivedBatch"] boolValue]) {
        [self qxq_enqueueBatchMessageUpdate:messageId];
        return;
    }
    NSInteger updatedIndex = NSNotFound;
    // 收消息每写入一条就发一次 kMessageUpdated（一批最多 120 条）。原来从头遍历整个列表、每条立即 reloadItems，
    // 大群补拉时主线程卡死（Rustrak QXQ-IOS-1-5 / 1-7 onMessageUpdated）。
    // 改为从尾部找（新写入的消息在底部），刷新合并到下一次主循环一起做。
    for (NSInteger index = (NSInteger)self.modelList.count - 1; index >= 0; index--) {
        FootChatMessageModel *model = self.modelList[index];
        if (model.message.messageId == messageId) {
            if (model.message.conversation.type != Chatroom_Type) {
                FootChatMessage *message = [[FootChatIMService sharedWFCIMService] getMessage:messageId];
                BOOL keepLocalMediaCell = model.message.direction == MessageDirection_Send &&
                    ([model.message.content isKindOfClass:FootChatImageMessageContent.class] ||
                     [model.message.content isKindOfClass:FootChatVideoMessageContent.class]);
                if (keepLocalMediaCell) {
                    // 发送成功只同步状态和服务端 ID，保留当前 Cell 中的本地缩略图。
                    // 如果替换为数据库重新解码的 content，会短暂露出默认浅色背景。
                    model.message.status = message.status;
                    model.message.messageUid = message.messageUid;
                    if (message.serverTime > 0) {
                        model.message.serverTime = message.serverTime;
                    }
                    break;
                }
                if (message.messageUid != 0) { // 不加判断会导致该条消息的messageUid = 0
                    model.message = message;
                    updatedIndex = index;
                }
            }
            break;
        }
    }
    
    if (updatedIndex != NSNotFound && updatedIndex < self.modelList.count) {
        [self qxq_scheduleReloadOfMessageId:self.modelList[updatedIndex].message.messageId];
    }
}

// 2026-11-21 收消息批量更新（只在主线程调用）。
// 只处理列表里已经存在的非聊天室消息；不在列表里的（新消息）和原来一样什么都不做，由 kReceiveMessages 负责显示。
- (void)qxq_enqueueBatchMessageUpdate:(long)messageId {
    BOOL found = NO;
    for (NSInteger index = (NSInteger)self.modelList.count - 1; index >= 0; index--) {
        FootChatMessageModel *model = self.modelList[index];
        if (model.message.messageId == messageId) {
            found = model.message.conversation.type != Chatroom_Type;
            break;
        }
    }
    if (!found) return;
    if (!self.qxqPendingBatchUpdateIds) {
        self.qxqPendingBatchUpdateIds = [NSMutableOrderedSet orderedSet];
    }
    [self.qxqPendingBatchUpdateIds addObject:@(messageId)];
    if (self.qxqBatchUpdateRunning) return; // 正在读库：本轮结束后接着处理新加入的 ID，保证先后顺序
    self.qxqBatchUpdateRunning = YES;
    // 同一轮主循环里连发的通知（一批最多 50 条）合并成一次
    __weak typeof(self) ws = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        [ws qxq_flushBatchMessageUpdates];
    });
}

- (void)qxq_flushBatchMessageUpdates {
    NSArray<NSNumber *> *ids = [self.qxqPendingBatchUpdateIds.array copy];
    self.qxqPendingBatchUpdateIds = nil;
    // 记下此刻格子里的消息对象。读库期间如果被其他流程整体替换（撤回、发送状态更新等），以它们为准，不用本轮结果覆盖。
    NSMutableDictionary<NSNumber *, FootChatMessage *> *snapshot = [NSMutableDictionary dictionary];
    if (ids.count > 0) {
        NSSet<NSNumber *> *idSet = [NSSet setWithArray:ids];
        for (FootChatMessageModel *model in self.modelList.reverseObjectEnumerator) { // 与应用时一样从尾部找
            NSNumber *key = @(model.message.messageId);
            if (model.message && !snapshot[key] && [idSet containsObject:key]) {
                snapshot[key] = model.message;
            }
        }
    }
    if (snapshot.count == 0) {
        self.qxqBatchUpdateRunning = NO;
        return;
    }
    NSArray<NSNumber *> *keys = snapshot.allKeys;
    static dispatch_queue_t queue;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        queue = dispatch_queue_create("com.qxq.chat.batchMessageUpdate", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0));
    });
    __weak typeof(self) ws = self;
    dispatch_async(queue, ^{
        NSMutableDictionary<NSNumber *, FootChatMessage *> *loaded = [NSMutableDictionary dictionaryWithCapacity:keys.count];
        for (NSNumber *key in keys) {
            @autoreleasepool {
                FootChatMessage *message = [[FootChatIMService sharedWFCIMService] getMessage:key.longValue];
                if (message) loaded[key] = message;
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(ws) self = ws;
            if (!self) return;
            [self qxq_applyBatchMessageUpdates:loaded snapshot:snapshot];
            // 读库期间新到的 ID 接着处理；没有则结束
            [self qxq_flushBatchMessageUpdates];
        });
    });
}

// 与 onMessageUpdated: 原来的同步逻辑一致，只是消息改为后台读好的。
- (void)qxq_applyBatchMessageUpdates:(NSMutableDictionary<NSNumber *, FootChatMessage *> *)loaded
                            snapshot:(NSDictionary<NSNumber *, FootChatMessage *> *)snapshot {
    for (NSInteger index = (NSInteger)self.modelList.count - 1; index >= 0 && loaded.count > 0; index--) {
        FootChatMessageModel *model = self.modelList[index];
        NSNumber *key = @(model.message.messageId);
        FootChatMessage *message = loaded[key];
        if (!message) continue;
        [loaded removeObjectForKey:key];
        if (model.message != snapshot[key]) continue;
        if (model.message.conversation.type == Chatroom_Type) continue;
        BOOL keepLocalMediaCell = model.message.direction == MessageDirection_Send &&
            ([model.message.content isKindOfClass:FootChatImageMessageContent.class] ||
             [model.message.content isKindOfClass:FootChatVideoMessageContent.class]);
        if (keepLocalMediaCell) {
            // 发送成功只同步状态和服务端 ID，保留当前 Cell 中的本地缩略图。
            model.message.status = message.status;
            model.message.messageUid = message.messageUid;
            if (message.serverTime > 0) {
                model.message.serverTime = message.serverTime;
            }
            continue;
        }
        if (message.messageUid != 0) { // 不加判断会导致该条消息的messageUid = 0
            model.message = message;
            [self qxq_scheduleReloadOfMessageId:message.messageId];
        }
    }
}

// 合并同一轮主循环内的多次单条刷新：按 messageId 记录，下一轮主循环按当前位置一次性 reloadItems。
// 期间列表可能增删（收新消息 / 撤回），所以记 ID 不记位置；找不到的跳过。
- (void)qxq_scheduleReloadOfMessageId:(long)messageId {
    static const void *kPendingKey = &kPendingKey;
    NSMutableSet<NSNumber *> *pending = objc_getAssociatedObject(self, kPendingKey);
    if (!pending) {
        pending = [NSMutableSet set];
        objc_setAssociatedObject(self, kPendingKey, pending, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    BOOL scheduled = pending.count > 0;
    [pending addObject:@(messageId)];
    if (scheduled) return;
    __weak typeof(self) ws = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        __strong typeof(ws) self = ws;
        if (!self) return;
        NSMutableSet<NSNumber *> *ids = objc_getAssociatedObject(self, kPendingKey);
        if (ids.count == 0) return;
        NSSet<NSNumber *> *targets = [ids copy];
        [ids removeAllObjects];
        NSMutableArray<NSIndexPath *> *paths = [NSMutableArray array];
        NSInteger rows = [self.collectionView numberOfItemsInSection:0];
        for (NSInteger i = 0; i < (NSInteger)self.modelList.count && i < rows; i++) {
            if ([targets containsObject:@(self.modelList[i].message.messageId)]) {
                [paths addObject:[NSIndexPath indexPathForRow:i inSection:0]];
            }
        }
        if (paths.count == 0) return;
        [UIView performWithoutAnimation:^{
            [self qxq_reloadItemsAtIndexPaths:paths];
        }];
    });
}

- (void)onMessageDelivered:(NSNotification *)notification {
    NSLog(@"Jian=======通知4==");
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
                        [self qxq_reloadItemsAtIndexPaths:@[[NSIndexPath indexPathForRow:i inSection:0]]];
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
                    groupInfo = [[FootChatGroupStore sharedManager] getGroupInfoFromDB:model.message.conversation.target];
                }
                
                float rate = (float)delieveriedCount/(groupInfo.memberCount - 1);
                if (rate != model.deliveryRate) {
                    model.deliveryRate = rate;
                    [self qxq_reloadItemsAtIndexPaths:@[[NSIndexPath indexPathForRow:i inSection:0]]];
                }
            }
        }
    }
}
// 消息的已读回调
- (void)onMessageReaded:(NSNotification *)notification {
    NSLog(@"Jian=======通知5==");
    if (self.conversation.type != Single_Type && self.conversation.type != Group_Type && self.conversation.type != SecretChat_Type) {
        return;
    }
    
    NSArray<FootChatReadReport *> *readeds = notification.object;
    __block BOOL refresh = NO;
    __block long long latestPeerReadTime = 0;
    [readeds enumerateObjectsUsingBlock:^(FootChatReadReport * _Nonnull obj, NSUInteger idx, BOOL * _Nonnull stop) {
        if ([obj.conversation isEqual:self.conversation]) {
            refresh = YES;
            if (self.conversation.type == Single_Type &&
                [obj.userId isEqualToString:self.conversation.target]) {
                latestPeerReadTime = MAX(latestPeerReadTime, obj.timestamp);
            }
        }
    }];
    
    
    //    2ygqmws2k = 1702972764378;
    //    rygqmws2k = 1702972764378;
    //    yygqmws2k = 1702543605611;
    if (refresh) {
        if (self.conversation.type == Single_Type && latestPeerReadTime > 0) {
            NSString *currentUserId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
            [self applyPeerReadTime:latestPeerReadTime
                      currentUserId:currentUserId
                             persist:YES];
            return;
        }

        // 获取会话内已读状态    会话的每个用户已读时间
        self.readDict = [[FootChatIMService sharedWFCIMService] getConversationRead:self.conversation];
        //        NSLog(@"readDict===%@",self.readDict);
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
                        [self qxq_reloadItemsAtIndexPaths:@[[NSIndexPath indexPathForRow:i inSection:0]]];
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
                    groupInfo = [[FootChatGroupStore sharedManager] getGroupInfoFromDB:model.message.conversation.target];
                }
                
                float rate = (float)delieveriedCount/(groupInfo.memberCount - 1);
                if (rate != model.readRate) {
                    model.readRate = rate;
                    [self qxq_reloadItemsAtIndexPaths:@[[NSIndexPath indexPathForRow:i inSection:0]]];
                }
            }
        }
    }
}

    // voip: onCallStateChanged removed

// 1===选择视频后    发送消息状态更新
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
    self.qxq_keepSearchPosition = NO;
    self.qxq_syncDirty = NO;
    self.isAtButtom = YES;
    latest = [self qxq_mergeUnsentOwnMessagesInto:latest]; // 2026-11-22 没发出去的放进来，排到最下面
    if (latest.count > 0) {
        [self appendMessages:latest newMessage:NO highlightId:0 forceButtom:NO];
    } else {
 [self.collectionView reloadData];
    }
}

- (void)onSendingMessage:(NSNotification *)notification {
    NSLog(@"图片视频=======通知6==");
    FootChatMessage *message = [notification.userInfo objectForKey:@"message"];
    FootChatMessageStatus status = [[notification.userInfo objectForKey:@"status"] integerValue];
    // 单聊发送失败时显示服务端给出的原因（如"对方不是你的好友"），文字、图片、重发都经过这里；发送成功后移除。
    if (self.conversation.type == Single_Type && [message.conversation isEqual:self.conversation]) {
        NSString *errorMessage = notification.userInfo[@"errorMessage"];
        if (status == Message_Status_Send_Failure && errorMessage.length > 0) {
            [self showRelationTip:errorMessage];
            [self.view makeToast:errorMessage duration:1.5 position:CSToastPositionCenter];
        } else if (status == Message_Status_Sent &&
                   ![message.content isKindOfClass:[FootChatTypingMessageContent class]]) {
            [self hideRelationTip];
        }
    }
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
    } else if ((status == Message_Status_Sent || status == Message_Status_Send_Failure) &&
               message.messageId != 0 &&
               [message.content isKindOfClass:[FootChatMediaMessageContent class]] &&
               [message.conversation isEqual:self.conversation]) {
        // 媒体消息发送完成/失败后，宽高、封面地址、状态都可能变了；原来不刷新这一格，要退出重进才看到最终样子。
        [self reloadMediaMessageCellWithMessageId:message.messageId];
        // 2026-11-22 发送成功：时间换成服务器时间（与服务端回推后库里的一致），并重新排序，
        // 让它排到已发出消息的最后、还在上传的消息之前。和重进页面后看到的顺序一致。
        [self qxq_resortAfterMediaStatusChange:message.messageId
                                     timestamp:[notification.userInfo[@"timestamp"] longLongValue]
                                          sent:(status == Message_Status_Sent)];
        if (status == Message_Status_Sent && [message.content isKindOfClass:[FootChatSoundMessageContent class]]) {
            [self playVoiceSentSound];
        }
    } else if (status == Message_Status_Send_Failure && message.messageId != 0 &&
               [message.conversation isEqual:self.conversation]) {
        // 2026-11-22 文字等非媒体消息发送失败：同样排到最下面
        [self qxq_resortAfterMediaStatusChange:message.messageId timestamp:0 sent:NO];
    }
}

// 语音发送成功的提示音（类似微信"嗖"的一声）。
// 用系统"消息已发送"音（1004），AudioServicesPlaySystemSound 会遵守手机静音键：静音时不响、也不震动。
// 用户在个人设置里关闭了声音（与新消息提示同一开关）时不响。
- (void)playVoiceSentSound {
    FootChatUserInfo *me = [[FootChatAppCache sharedAppCache] getMyInfo];
    if (me && [FootChatUserProfileExtra mj_objectWithKeyValues:me.extra].sound == 0) {
        return;
    }
    AudioServicesPlaySystemSound(1004);
}

- (void)onCompositeContentLoaded:(NSNotification *)notification {
    long messageId = [notification.object longValue];
    if (messageId <= 0) return;
    for (FootChatMessageModel *model in self.modelList) {
        if (model.message.messageId == messageId) {
            // 从库里取回已写入聊天记录内容的消息，刷新该行（含重新计算高度）
            [self reloadMediaMessageCellWithMessageId:messageId];
            return;
        }
    }
}

- (void)reloadMediaMessageCellWithMessageId:(long)messageId {
    FootChatMessage *latest = [[FootChatIMService sharedWFCIMService] getMessage:messageId];
    for (NSInteger i = 0; i < self.modelList.count; i++) {
        FootChatMessageModel *model = self.modelList[i];
        if (model.message.messageId != messageId) continue;
        if (latest) {
            // 库里取出的视频若没有尺寸（旧数据、编码未写 w/h），沿用列表里已有对象的尺寸，避免刷新后气泡又缩成 0。
            if ([latest.content isKindOfClass:[FootChatVideoMessageContent class]] &&
                [model.message.content isKindOfClass:[FootChatVideoMessageContent class]]) {
                FootChatVideoMessageContent *fresh = (FootChatVideoMessageContent *)latest.content;
                FootChatVideoMessageContent *old = (FootChatVideoMessageContent *)model.message.content;
                if (CGSizeEqualToSize(fresh.size, CGSizeZero)) fresh.size = old.size;
                if (!fresh.thumbnail) fresh.thumbnail = old.thumbnail;
            }
            model.message = latest;
        }
        NSIndexPath *path = [NSIndexPath indexPathForRow:i inSection:0];
        if (i < [self.collectionView numberOfItemsInSection:0]) {
            [UIView performWithoutAnimation:^{
                [self.collectionView.collectionViewLayout invalidateLayout];
                [self qxq_reloadItemsAtIndexPaths:@[path]];
            }];
        }
        break;
    }
}

- (void)onMessageListChanged:(NSNotification *)notification {
    NSLog(@"Jian=======通知7==");
    if([notification.object isEqual:self.conversation]) {
        [self reloadMessageList];
    }
}

- (void)onSettingUpdated:(NSNotification *)notification {
    NSLog(@"Jian=======通知11==");
    FootChatConversationInfo *info = [[FootChatIMService sharedWFCIMService] getConversationInfo:self.conversation];
    NSString *orignalDraftText = [self.chatInputBar getDraftText:self.orignalDraft];
    NSString *draftText = [self.chatInputBar getDraftText:info.draft];
    if(![orignalDraftText isEqualToString:draftText]) {
        self.orignalDraft = info.draft;
        self.chatInputBar.draft = info.draft;
    }
}

- (void)onSecretChatStateChanged:(NSNotification *)notification {
    NSLog(@"Jian=======通知13==");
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
    NSLog(@"Jian=======通知15==");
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
    NSLog(@"Jian=======通知14==");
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
    if (self.conversation.type == Single_Type && !self.hasLoadedPeerReadStatus) {
        NSString *currentUserId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
        NSNumber *trustedReadTime = [self trustedPeerReadTimeForCurrentUserId:currentUserId];
        if (trustedReadTime) {
            self.lastPeerReadTime = MAX(0, trustedReadTime.longLongValue);
            self.hasLoadedPeerReadStatus = YES;
            self.readDict = [@{currentUserId: @(self.lastPeerReadTime)} mutableCopy];
        } else {
            // 首次升级后仍等待一次服务端确认；确认后的值会用于后续首屏渲染。
            self.readDict = [NSMutableDictionary dictionary];
        }
    } else {
        self.readDict = [[FootChatIMService sharedWFCIMService] getConversationRead:self.conversation];
    }
    //    NSLog(@"readDict===%@",self.readDict);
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
 self.qxq_keepSearchPosition = (qxqTarget != nil);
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
            messages = [ws qxq_mergeUnsentOwnMessagesInto:messages]; // 2026-11-22 没发出去的放进来，排到最下面
            //            for (FootChatMessage *msg in messages) {
            //                NSLog(@"msg==%@==%@",msg, msg.toJsonObj);
            //                msg.content.type
            //            }
            // 首次的值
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
    [self.mentionedButton setTitle:[NSString stringWithFormat:@"%lu %@", self.mentionedMsgs.count, (_isChinese?@"条消息":@"messages")] forState:UIControlStateNormal];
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
    [self.tzboeuUnreadButton setTitle:[NSString stringWithFormat:@"%d %@",self.unreadMessageCount, (_isChinese?@"条新消息":@"new messages")] forState:UIControlStateNormal];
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
    [self qxq_loadMoreToFirstUnreadPage:0];
}

// 跳到第一条未读：原来在 loadMoreMessage 的完成回调里直接递归调用自己。本地读历史是同步完成的，
// 结果是在主线程上一页接一页地连续加载，每页都重新排版整个列表，未读很多时卡死被系统关掉（Rustrak QXQ-IOS-1-5）。
// 改为：每页之间回到主循环（让界面能刷新、响应），最多连续加载 kMaxUnreadPages 页；
// 还没到第一条未读就停在已加载的最早位置，用户继续上滑会按正常分页加载。
static const NSUInteger kMaxUnreadPages = 10;
- (void)qxq_loadMoreToFirstUnreadPage:(NSUInteger)page {
    __weak typeof(self)ws = self;
    if (page == 0 && self.modelList.count > 0) {
        [self.collectionView scrollToItemAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0] atScrollPosition:UICollectionViewScrollPositionBottom animated:YES];
    }
    [self loadMoreMessage:YES completion:^(BOOL more){
        if (!ws) return;
        if (more && ![ws checkFirstUnreadMsgLoaded] && page + 1 < kMaxUnreadPages) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [ws qxq_loadMoreToFirstUnreadPage:page + 1];
            });
        } else if ([ws checkFirstUnreadMsgLoaded]) {
            [ws scrollToFirstUnreadMessage];
        } else if (ws.modelList.count > 0) {
            [ws.collectionView scrollToItemAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0] atScrollPosition:UICollectionViewScrollPositionTop animated:YES];
        }
    }];
}
- (void)scrollToFirstUnreadMessage {
    for (int i = 0; i < self.modelList.count; i++) {
        if (self.modelList[i].message.messageId == self.firstUnreadMessageId) {
            [self.collectionView scrollToItemAtIndexPath:[NSIndexPath indexPathForRow:i inSection:0] atScrollPosition:UICollectionViewScrollPositionTop animated:YES];
            break;
        }
    }
}


#pragma mark - UICollectionViewDelegateFlowLayout
- (CGSize)collectionView:(UICollectionView *)collectionView layout:(UICollectionViewLayout*)collectionViewLayout sizeForItemAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.row >= self.modelList.count) { // 0226新增 处理“筛选通知消息的显示”导致的奔溃
        return CGSizeZero;
    }
    FootChatMessageModel *model = self.modelList[indexPath.row];
    Class cellCls = self.cellContentDict[@([[model.message.content class] getContentType])];
    if (!cellCls) {
        cellCls = self.cellContentDict[@([[FootChatUnknownMessageContent class] getContentType])];
    }
    // 2026-11-06 阶段 2：高度缓存。内容和显示状态不变时直接用上次结果，不再重新排版文字、解析 extra。
    CGFloat viewWidth = self.collectionView.frame.size.width;
    NSString *sizeKey = [self qxq_sizeKeyForModel:model cellClass:cellCls width:viewWidth];
    if (model.qxq_cachedSizeKey && [model.qxq_cachedSizeKey isEqualToString:sizeKey]) {
        return model.qxq_cachedSize;
    }
    CGSize size = [cellCls sizeForCell:model withViewWidth:viewWidth];
    model.qxq_cachedSize = size;
    model.qxq_cachedSizeKey = sizeKey;
    return size;
}

// 影响高度的因素：宽度、字号、格子类型、时间/名字/新消息分隔线、消息和内容对象（整条替换时变化）、状态、
// 以及各类内容里决定尺寸的字段。内容原地修改且这些字段都没变的情况（如合并转发文件解析完成），由刷新行之前的
// qxq_reloadItemsAtIndexPaths: 清掉该行缓存。
- (NSString *)qxq_sizeKeyForModel:(FootChatMessageModel *)model cellClass:(Class)cellCls width:(CGFloat)width {
    FootChatMessage *msg = model.message;
    FootChatMessageContent *content = msg.content;
    NSMutableString *key = [NSMutableString stringWithFormat:@"%.1f|%ld|%@|%d%d%d|%p|%p|%ld|%d|%lu|%lu",
                            width,
                            (long)[NSUserDefaults.standardUserDefaults integerForKey:@"kFontSize"],
                            NSStringFromClass(cellCls),
                            model.showTimeLabel, model.showtzboeuNameLabel, model.lastReadMessage,
                            msg, content,
                            (long)msg.messageId, (int)msg.status,
                            (unsigned long)content.extra.hash, (unsigned long)msg.localExtra.hash];
    if ([content isKindOfClass:[FootChatTextMessageContent class]]) {
        FootChatTextMessageContent *c = (FootChatTextMessageContent *)content;
        [key appendFormat:@"|t%lu|%lld|%lu", (unsigned long)c.text.hash, c.quoteInfo.messageUid, (unsigned long)c.quoteInfo.messageDigest.hash];
    } else if ([content isKindOfClass:[FootChatImageMessageContent class]]) {
        FootChatImageMessageContent *c = (FootChatImageMessageContent *)content;
        [key appendFormat:@"|i%@|%p", NSStringFromCGSize(c.size), c.thumbnail];
    } else if ([content isKindOfClass:[FootChatVideoMessageContent class]]) {
        FootChatVideoMessageContent *c = (FootChatVideoMessageContent *)content;
        [key appendFormat:@"|v%@|%p", NSStringFromCGSize(c.size), c.thumbnail];
    } else if ([content isKindOfClass:[FootChatStickerMessageContent class]]) {
        [key appendFormat:@"|s%@", NSStringFromCGSize(((FootChatStickerMessageContent *)content).size)];
    } else if ([content isKindOfClass:[FootChatSoundMessageContent class]]) {
        [key appendFormat:@"|a%ld", (long)((FootChatSoundMessageContent *)content).duration];
    } else if ([content isKindOfClass:[FootChatCompositeMessageContent class]]) {
        FootChatCompositeMessageContent *c = (FootChatCompositeMessageContent *)content;
        [key appendFormat:@"|c%lu|%lu", (unsigned long)c.title.hash, (unsigned long)c.messages.count];
    } else if ([content isKindOfClass:[FootChatRecallMessageContent class]]) {
        [key appendFormat:@"|r%@", ((FootChatRecallMessageContent *)content).operatorId ?: @""];
    } else if ([content isKindOfClass:[FootChatNotificationMessageContent class]]) {
        // 通知文字里有成员名字，名字变化时由 kUserInfoUpdated / kGroupMemberUpdated 清空所有行缓存
        [key appendFormat:@"|n%lu", (unsigned long)self.qxq_sizeCacheGeneration];
    }
    return key;
}

// 清掉指定行的高度缓存再刷新（这些行的内容通常刚被原地修改）。
- (void)qxq_reloadItemsAtIndexPaths:(NSArray<NSIndexPath *> *)indexPaths {
    for (NSIndexPath *indexPath in indexPaths) {
        if (indexPath && indexPath.row < self.modelList.count) {
            [self.modelList[indexPath.row] qxq_invalidateCachedSize];
        }
    }
    [self.collectionView reloadItemsAtIndexPaths:indexPaths];
}

// 通知可能从后台线程发出；modelList 只在主线程读写
- (void)qxq_onNameRelatedChanged:(NSNotification *)notification {
    __weak typeof(self) ws = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        [ws qxq_invalidateAllCachedSizes];
    });
}

// 名字类变化（@ 名字、撤回人、群通知里的成员名）会影响文字长度：清空所有行的高度缓存。
- (void)qxq_invalidateAllCachedSizes {
    self.qxq_sizeCacheGeneration += 1;
    for (FootChatMessageModel *model in self.modelList) {
        [model qxq_invalidateCachedSize];
    }
}

/**
 //通知消息类型
 //创建群的通知消息
 #define MESSAGE_CONTENT_TYPE_CREATE_GROUP 104
 //加群的通知消息
 #define MESSAGE_CONTENT_TYPE_ADD_GROUP_MEMBER 105
 
 FootChatGroupSetManagerNotificationContent // 设置/取消群管理员通知消息
 FootChatGroupMuteNotificationContent //  群禁言的通知消息 - 全员禁言
 FootChatKickoffGroupMemberVisibleNotificationContent // 群组踢人的通知消息
 FootChatKickoffGroupMemberNotificationContent // 群组踢人的通知消息
 FootChatGroupMemberMuteNotificationContent // 群成员被禁言的通知消息
 
 
 FootChatChangeGroupNameNotificationContent // 修改群名的通知消息
 FootChatChangeGroupPortraitNotificationContent // 修改群头像的通知消息
 FootChatModifyGroupAliasNotificationContent // 群成员修改群昵称的通知消息
 FootChatModifyGroupMemberExtraNotificationContent // 群成员修改群附加信息的通知消息
 FootChatModifyGroupExtraNotificationContent //              群成员修改群附加信息的通知消息
 
 FootChatGroupMemberAllowNotificationContent // 群成员禁言被允许的通知消息
 FootChatGroupPrivateChatNotificationContent // 建私有群的通知消息
 FootChatGroupJoinTypeNotificationContent // 建群的通知消息
 FootChatQuitGroupVisibleNotificationContent // 退群的通知消息
 FootChatGroupSettingsNotificationContent // 群设置的通知消息
 
 */

// 2026-11-11 群消息过滤（filteringData:）专用：判断群主/管理员时复用同一份群成员数据。
// 原来每条撤回/通知消息都调 isManager / isGroupManager:，每次都在主线程把整个群的成员表从数据库读一遍，
// 补拉一批消息时读几十上百次（Rustrak QXQ-IOS-1-7 卡死堆栈之一）。
// 现在第一次用到时读一次，存成"成员 ID → 身份"，在本轮主线程任务结束后自动丢弃（下一轮重新读），
// 所以群成员变动、设置管理员等之后的判断不受影响。判断规则与 isGroupManager: 完全一致。
- (NSDictionary<NSString *, NSNumber *> *)qxq_filterMemberTypes {
    if (![NSThread isMainThread]) return nil;
    if (!self.qxqFilterMemberTypes) {
        NSMutableDictionary<NSString *, NSNumber *> *types = [NSMutableDictionary dictionary];
        NSArray<FootChatGroupMember *> *groupMembers = [[FootChatGroupStore sharedManager] getGroupMembers:self.conversation.target];
        for (FootChatGroupMember *obj in groupMembers) {
            // 同一成员出现多次时取第一条（与 isGroupManager: 遍历到第一条就停一致）
            if (obj.memberId.length && !types[obj.memberId]) {
                types[obj.memberId] = @(obj.type);
            }
        }
        self.qxqFilterMemberTypes = types;
        __weak typeof(self) weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{
            weakSelf.qxqFilterMemberTypes = nil;
        });
    }
    return self.qxqFilterMemberTypes;
}

- (BOOL)qxq_filterIsGroupManager:(NSString *)targetId {
    if (self.conversation.type != Group_Type) {
        return false;
    }
    NSDictionary<NSString *, NSNumber *> *types = [self qxq_filterMemberTypes];
    if (!types) {
        return [self isGroupManager:targetId];
    }
    if (targetId.length == 0) return false;
    NSNumber *type = types[targetId];
    return type != nil && type.intValue == Member_Type_Manager;
}

- (BOOL)qxq_filterIsManager {
    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    return ([self isGroupOwner] || [self qxq_filterIsGroupManager:userId]);
}

- (BOOL)filteringData:(FootChatMessageModel *)model { // 返回NO 不添加该条数据
    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    if (self.conversation.type == Single_Type) {
        if (_isChinese) {
            
        }else {
            if ([_conversation.target isEqualToString:@"FireRobot"] || [_conversation.target isEqualToString:@"wfc_file_transfer"]) {
                if ([model.message.content isKindOfClass:NSClassFromString(@"FootChatTextMessageContent")]) {
                    FootChatTextMessageContent *content = (FootChatTextMessageContent *)model.message.content;
                    if ([content.text containsString:@"我是官方客服"]) {
                        content.text = @"Hello, I am the official customer service! You can talk to me.";
                    }
                    if ([content.text containsString:@"我是文件传输助手"]) {
                        content.text = @"Hello, I'm a file transfer assistant";
                    }
                }
            }
        }
    }
    if (self.conversation.type != Group_Type) {
        return YES;
    }
    
    //    NSLog(@"modelList2===%@",model.message.mj_JSONObject);
//        NSLog(@"contentClass===%@",NSStringFromClass(model.message.content.class));
    
    if ([model.message.content isKindOfClass:NSClassFromString(@"FootChatGroupSetManagerNotificationContent")]) { // 设置/取消群管理员的通知消息
        // 仅群主和管理员可见
        if ([self qxq_filterIsManager]) {
            return YES;
        }
        // 通过model.message.messageUid值进行删除   批量删除 batchDeleteMessages
        [self deleteLocalMessage:model.message.messageId];
        return NO;
    }else if ([model.message.content isKindOfClass:NSClassFromString(@"FootChatGroupMuteNotificationContent")] || // 群禁言的通知消息 - 全禁言
              [model.message.content isKindOfClass:NSClassFromString(@"FootChatGroupPrivateChatNotificationContent")] || // 这几个都是建群的通知消息
              [model.message.content isKindOfClass:NSClassFromString(@"FootChatGroupJoinTypeNotificationContent")]) {
        return YES;
    }
    else if ([model.message.content isKindOfClass:NSClassFromString(@"FootChatRecallMessageContent")]) { // 0415
        // 群聊内，管理员撤回消息提示是全员可见，需要改为仅管理员/群主可见
        FootChatRecallMessageContent *content = (FootChatRecallMessageContent *)model.message.content;
        //        NSLog(@"operatorId===%@",content.operatorId);
        
        //当群主在群内撤回消息时，无需提示XX撤回了消息 0811
        if ([self.targetGroup.owner isEqualToString:content.operatorId]) {
            [self deleteLocalMessage:model.message.messageId];
            return NO;
        }
        
        // 该撤回消息的是群主或者管理员  仅管理员和群主可见
        if ([self.targetGroup.owner isEqualToString:content.operatorId] || [self qxq_filterIsGroupManager:content.operatorId]) {
            if ([self qxq_filterIsManager]) { // 仅管理员和群主可见
                return YES;
            }else {
                [self deleteLocalMessage:model.message.messageId];
                return NO;
            }
        }else { // 普通用户撤回的消息，任何人都可见-->不做更改
            return YES;
        }
    }
    else if ([model.message.content isKindOfClass:NSClassFromString(@"FootChatKickoffGroupMemberNotificationContent")] ||
             [model.message.content isKindOfClass:NSClassFromString(@"FootChatKickoffGroupMemberVisibleNotificationContent")]) { // 群组踢人的通知消息
        if ([self qxq_filterIsManager]) { // 群主和管理员可以正常看到
            return YES;
        }
        if ([model.message.content isKindOfClass:NSClassFromString(@"FootChatKickoffGroupMemberNotificationContent")]) {
            FootChatKickoffGroupMemberNotificationContent *content = (FootChatKickoffGroupMemberNotificationContent *)model.message.content;
            for (NSString *userid in content.kickedMembers) {
                if ([userid isEqualToString:userId]) {
                    return YES;
                }
            }
        }else {
            FootChatKickoffGroupMemberVisibleNotificationContent *content = (FootChatKickoffGroupMemberVisibleNotificationContent *)model.message.content;
            for (NSString *userid in content.kickedMembers) {
                if ([userid isEqualToString:userId]) {
                    return YES;
                }
            }
        }
        [self deleteLocalMessage:model.message.messageId];
        return NO;
    }else if ([model.message.content isKindOfClass:NSClassFromString(@"FootChatGroupMemberMuteNotificationContent")]) { // 群成员被禁言
        if ([self qxq_filterIsManager]) { // 群主和管理员可以正常看到
            return YES;
        }
        FootChatGroupMemberMuteNotificationContent *content = (FootChatGroupMemberMuteNotificationContent *)model.message.content;
        for (NSString *userid in content.targetIds) {
            if ([userid isEqualToString:userId]) {
                return YES;
            }
        }
        [self deleteLocalMessage:model.message.messageId];
        return NO;
    }else if ([model.message.content isKindOfClass:NSClassFromString(@"FootChatGroupMemberAllowNotificationContent")]) { // 群成员禁言被允许的通知消息
        if ([self qxq_filterIsManager]) { // 群主和管理员可以正常看到
            return YES;
        }
        FootChatGroupMemberAllowNotificationContent *content = (FootChatGroupMemberAllowNotificationContent *)model.message.content;
        for (NSString *userid in content.targetIds) {
            if ([userid isEqualToString:userId]) {
                return YES;
            }
        }
        [self deleteLocalMessage:model.message.messageId];
        return NO;
    }else if ([model.message.content isKindOfClass:NSClassFromString(@"FootChatQuitGroupVisibleNotificationContent")] ||
              [model.message.content isKindOfClass:NSClassFromString(@"FootChatQuitGroupNotificationContent")]) { // 退群的通知消息
        if ([self qxq_filterIsManager]) { // 群主和管理员可以正常看到
            return YES;
        }
        [self deleteLocalMessage:model.message.messageId];
        return NO;
    }else if ([model.message.content isKindOfClass:NSClassFromString(@"FootChatChangeGroupNameNotificationContent")] ||
              [model.message.content isKindOfClass:NSClassFromString(@"FootChatChangeGroupPortraitNotificationContent")] ||
              [model.message.content isKindOfClass:NSClassFromString(@"FootChatModifyGroupAliasNotificationContent")] ||
              [model.message.content isKindOfClass:NSClassFromString(@"FootChatModifyGroupMemberExtraNotificationContent")] ||
              [model.message.content isKindOfClass:NSClassFromString(@"FootChatModifyGroupExtraNotificationContent")] ||
              [model.message.content isKindOfClass:NSClassFromString(@"FootChatGroupSettingsNotificationContent")]) { //
        if ([self qxq_filterIsManager]) { // 群主和管理员可以正常看到
            return YES;
        }
        [self deleteLocalMessage:model.message.messageId];
        return NO;
    }
    
    return YES;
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
        //        if (duplcated) { // 0415注销
        //            continue;
        //        }
        //        count++;
        
        if (duplcated) {
            if ([message.content isKindOfClass:NSClassFromString(@"FootChatRecallMessageContent")]) { // 0415新增
                BOOL showTime = YES;
                if (self.modelList.count > 0 && (message.serverTime -  (self.modelList[self.modelList.count - 1]).message.serverTime < 60 * 1000)) {
                    showTime = NO;
                }
                FootChatMessageModel *model = [FootChatMessageModel modelOf:message showName:message.direction == MessageDirection_Receive && self.showAlias showTime:showTime];
                if (![self filteringData:model]) {
                    qxqIndexStale = YES; // 过滤时可能从列表删掉了已有的那行
                }
            }
            
            continue;
        }
        
        count++;
        
        if (newMessage) {
            BOOL showTime = YES;
            if (self.modelList.count > 0 && (message.serverTime -  (self.modelList[self.modelList.count - 1]).message.serverTime < 60 * 1000)) {
                showTime = NO;
            }
            FootChatMessageModel *model = [FootChatMessageModel modelOf:message showName:message.direction == MessageDirection_Receive && self.showAlias showTime:showTime];
            if ([self filteringData:model] == NO) { // 0226新增 用于筛选通知消息的显示
                continue;
            }
            model.selecting = self.multiSelecting;
            model.selected = [self.selectedMessageIds containsObject:@(message.messageId)];
            model.deliveryDict = self.deliveryDict;
            model.readDict = self.readDict;
            [self.modelList addObject:model];
            qxqIndexModel(model, ++qxqTailOrder);
            if (self.conversation.type == Group_Type && [message.content isKindOfClass:[FootChatModifyGroupAliasNotificationContent class]]) {
                [modifiedAliasUsers addObject:message.fromUser];
            }

            // 只有对方的消息才算"新消息"。自己在 PC 等其他端发的同步过来，不提示。
            if (message.direction == MessageDirection_Receive) {
                [self.nMsgSet addObject:@(message.messageId)];
            }
        } else {
            if (self.modelList.count > 0 && (self.modelList[0].message.serverTime - message.serverTime < 60 * 1000) && i != 0) {
                self.modelList[0].showTimeLabel = NO;
            }
            FootChatMessageModel *model = [FootChatMessageModel modelOf:message showName:message.direction == MessageDirection_Receive&&self.showAlias showTime:YES];
            if ([self filteringData:model] == NO) { // 0226新增 用于筛选通知消息的显示
                continue;
            }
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
        // 服务器回传自己刚发送的图片/视频时，只合并服务端字段，
        // 不替换本地 content，也不重建 Cell，避免缩略图短暂丢失。
        return;
    }
    [self sortMessageModelsAndRefreshTimeLabels];
//    for (FootChatMessageModel *model in self.modelList) {
//        NSLog(@"modelList1===%@",model.message.mj_JSONObject);
//        NSLog(@"modelList2===%@",model.message.toJsonObj);
//    }
//    NSLog(@"Count=====%ld====",self.modelList.count);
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
                [self qxq_reloadItemsAtIndexPaths:@[[NSIndexPath indexPathForRow:row inSection:0]]];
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
                [self qxq_reloadItemsAtIndexPaths:needUpdateItems];
            }
        });
        
    }
    
    if (newMessage && !self.isAtButtom && self.nMsgSet.count > 0) {
        [self showNewMsgTip];
    } else {
        [self dismissNewMsgTip];
    }
}

+ (BOOL)qxq_isUnsentOwnMessage:(FootChatMessage *)message {
    return message.direction == MessageDirection_Send &&
        (message.status == Message_Status_Sending || message.status == Message_Status_Send_Failure);
}

// 重进页面时最新一页只有 15 条：更早的、自己没发出去的消息（发送中、发送失败）也要排在最下面，
// 所以另外从库里取出来一起放进列表（appendMessages 按 messageId 去重，排序规则会把它们放到最后）。
- (NSArray<FootChatMessage *> *)qxq_mergeUnsentOwnMessagesInto:(NSArray<FootChatMessage *> *)messages {
    __block NSArray<FootChatMessage *> *unsent = nil;
    [[FootChatIMService sharedWFCIMService] getMessagesV2:self.conversation
                                            messageStatus:@[@(Message_Status_Sending), @(Message_Status_Send_Failure)]
                                                     from:0 count:30 withUser:self.privateChatUser
                                                  success:^(NSArray<FootChatMessage *> *list) { unsent = list; }
                                                    error:nil];
    if (unsent.count == 0) return messages;
    NSMutableSet<NSNumber *> *ids = [NSMutableSet setWithCapacity:messages.count];
    for (FootChatMessage *m in messages) [ids addObject:@(m.messageId)];
    NSMutableArray *merged = [messages mutableCopy] ?: [NSMutableArray array];
    for (FootChatMessage *m in unsent) {
        if (![FootChatMessageVC qxq_isUnsentOwnMessage:m] || [ids containsObject:@(m.messageId)]) continue;
        [merged addObject:m];
    }
    return merged;
}

- (void)qxq_resortAfterMediaStatusChange:(long)messageId timestamp:(long long)timestamp sent:(BOOL)sent {
    for (FootChatMessageModel *model in self.modelList) {
        if (model.message.messageId != messageId) continue;
        if (sent) {
            model.message.status = Message_Status_Sent;
            if (timestamp > 0) model.message.serverTime = timestamp;
        } else {
            model.message.status = Message_Status_Send_Failure;
        }
        break;
    }
    NSArray *before = [self.modelList copy];
    [self sortMessageModelsAndRefreshTimeLabels];
    if (![before isEqualToArray:self.modelList]) {
        [self.collectionView reloadData];
    }
}

- (void)sortMessageModelsAndRefreshTimeLabels {
    NSMutableDictionary<NSNumber *, NSNumber *> *orderMap = [[NSMutableDictionary alloc] init];
    [self.modelList enumerateObjectsUsingBlock:^(FootChatMessageModel * _Nonnull obj, NSUInteger idx, BOOL * _Nonnull stop) {
        orderMap[@((uintptr_t)obj)] = @(idx);
    }];
    
    [self.modelList sortUsingComparator:^NSComparisonResult(FootChatMessageModel *obj1, FootChatMessageModel *obj2) {
        // 2026-11-22 自己发的、还没发出去的消息（发送中、发送失败）一律排在最后，已发出的按发送成功先后排。
        // 原来只按时间排，重进页面后还在上传的视频反而跑到这批的最前面。
        BOOL pending1 = [FootChatMessageVC qxq_isUnsentOwnMessage:obj1.message];
        BOOL pending2 = [FootChatMessageVC qxq_isUnsentOwnMessage:obj2.message];
        if (pending1 != pending2) {
            return pending1 ? NSOrderedDescending : NSOrderedAscending;
        }
        if (obj1.message.serverTime > obj2.message.serverTime) {
            return NSOrderedDescending;
        }
        if (obj1.message.serverTime < obj2.message.serverTime) {
            return NSOrderedAscending;
        }
        
        NSNumber *leftIndex = orderMap[@((uintptr_t)obj1)];
        NSNumber *rightIndex = orderMap[@((uintptr_t)obj2)];
        if (leftIndex.integerValue > rightIndex.integerValue) {
            return NSOrderedDescending;
        }
        if (leftIndex.integerValue < rightIndex.integerValue) {
            return NSOrderedAscending;
        }
        
        return NSOrderedSame;
    }];
    
    FootChatMessageModel *previousModel = nil;
    for (FootChatMessageModel *model in self.modelList) {
        model.showTimeLabel = YES;
        if (previousModel && (model.message.serverTime - previousModel.message.serverTime < 60 * 1000)) {
            model.showTimeLabel = NO;
        }
        previousModel = model;
    }
}
/** 该方法备份一份
 - (void)appendMessages:(NSArray<FootChatMessage *> *)messages newMessage:(BOOL)newMessage highlightId:(long)highlightId forceButtom:(BOOL)forceButtom {
 if (messages.count == 0) {
 return;
 }
 
 int count = 0;
 NSMutableArray *modifiedAliasUsers = [[NSMutableArray alloc] init];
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
 BOOL duplcated = NO;
 for (FootChatMessageModel *model in self.modelList) {
 if (model.message.messageUid !=0 && model.message.messageUid == message.messageUid) {
 model.message.content = message.content;
 duplcated = YES;
 break;
 }
 if(message.messageId && message.messageId == model.message.messageId) {
 model.message.content = message.content;
 duplcated = YES;
 break;
 }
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
 }
 }
 
 if (count > 0) {
 [self stopShowTyping];
 }
 //    for (FootChatMessageModel *model in self.modelList) {
 //        NSLog(@"modelList2===%@",model.message.mj_JSONObject);
 //        if ([model.message.content isKindOfClass:NSClassFromString(@"FootChatGroupSetManagerNotificationContent")]) { // 设置/取消群管理员通知消息
 //            [self.modelList removeObject:model];
 //        }
 //    }
 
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
 int row = 0;
 for (int i = 0; i < self.modelList.count; i++) {
 FootChatMessageModel *model = self.modelList[i];
 if (model.message.messageId == highlightId) {
 row = i;
 model.highlighted = YES;
 break;
 }
 }
 if ([self.collectionView.indexPathsForVisibleItems containsObject:[NSIndexPath indexPathForRow:row inSection:0]]) {
 [self qxq_reloadItemsAtIndexPaths:@[[NSIndexPath indexPathForRow:row inSection:0]]];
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
 [self qxq_reloadItemsAtIndexPaths:needUpdateItems];
 }
 });
 
 }
 
 if (newMessage && !self.isAtButtom && self.nMsgSet.count > 0) {
 [self showNewMsgTip];
 } else {
 [self dismissNewMsgTip];
 }
 }
 */

#pragma mark - 2026-11-11 补拉历史期间的列表刷新

// 补拉期间：本会话的消息只标记 dirty，不追加；返回 YES 表示已延后处理。
- (BOOL)qxq_deferMessagesDuringHistorySync:(NSArray<FootChatMessage *> *)messages {
    if (![FootChatSocketService sharedInstance].processingRemoteHistory) return NO;
    BOOL related = NO;
    for (FootChatMessage *message in messages) {
        if ([message.conversation isEqual:self.conversation]) { related = YES; break; }
    }
    if (!related) return YES;
    self.qxq_syncDirty = YES;
    [self qxq_scheduleSyncRefresh];
    return YES;
}

// 补拉期间最多每 2 秒刷新一次：只在用户停在底部、没有拖动时换成最新消息。
- (void)qxq_scheduleSyncRefresh {
    if (self.qxq_syncRefreshScheduled) return;
    self.qxq_syncRefreshScheduled = YES;
    __weak typeof(self) ws = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        ws.qxq_syncRefreshScheduled = NO;
        [ws qxq_refreshAfterSync:NO];
    });
}

- (void)qxq_onRemoteHistoryProgress:(NSNotification *)notification {
    if ([FootChatSocketService sharedInstance].processingRemoteHistory) return;
    // 结束或中断：有积压变化就做最后一次刷新
    [self qxq_refreshAfterSync:YES];
}

- (void)qxq_refreshAfterSync:(BOOL)finished {
    if (!self.qxq_syncDirty) return;
    BOOL userScrolling = self.collectionView.isDragging || self.collectionView.isDecelerating;
    BOOL atLatest = self.isAtButtom && !self.hasNewMessage && !self.qxq_keepSearchPosition;
    if (!atLatest) {
        // 用户在往上翻看或停在搜索定位处：不打断。补拉结束后标记"下面还有新消息"，滑到底时按顺序加载。
 if (finished) {
     self.qxq_syncDirty = NO;
     if (self.modelList.count > 0) self.hasNewMessage = YES;
 }
        return;
    }
    if (userScrolling) {
        [self qxq_scheduleSyncRefresh];
        return;
    }
    self.qxq_syncDirty = NO;
    __weak typeof(self) ws = self;
    [[FootChatIMService sharedWFCIMService] getMessagesV2:self.conversation contentTypes:nil from:0 count:15 withUser:self.privateChatUser success:^(NSArray<FootChatMessage *> *messages) {
        if (messages.count == 0) return;
        ws.modelList = [[NSMutableArray alloc] init];
        ws.hasNewMessage = NO;
 ws.hasMoreOld = YES;
        [ws appendMessages:messages newMessage:NO highlightId:0 forceButtom:NO];
 [ws.collectionView layoutIfNeeded];
        ws.isAtButtom = YES;
        [ws scrollToBottom:NO];
        [ws dismissNewMsgTip];
    } error:^(int error_code) {
    }];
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
        return;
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
//    NSString *objName = [NSString stringWithFormat:@"%d", [model.message.content.class getContentType]];
    //    NSLog(@"objName======%@\n====%@",objName, _cellContentDict);
    
    NSNumber *contentTypeKey = @([model.message.content.class getContentType]);

    FootChatMessageCellBase *cell = nil;
    if (!self.cellContentDict[contentTypeKey]) {
        cell = [collectionView dequeueReusableCellWithReuseIdentifier:[NSString stringWithFormat:@"%ld", (long)[FootChatUnknownMessageContent getContentType]] forIndexPath:indexPath];
    } else {
        cell = [collectionView dequeueReusableCellWithReuseIdentifier:[contentTypeKey stringValue] forIndexPath:indexPath];
    }
    
//    if(![self.cellContentDict objectForKey:@([model.message.content.class getContentType])]) {
//        cell = [collectionView dequeueReusableCellWithReuseIdentifier:[NSString stringWithFormat:@"%d", [FootChatUnknownMessageContent getContentType]] forIndexPath:indexPath];
//    } else {
//        cell = [collectionView dequeueReusableCellWithReuseIdentifier:objName forIndexPath:indexPath];
//    }
    
    cell.delegate = self;
    
//    [[NSNotificationCenter defaultCenter] removeObserver:cell];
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
    // 2026-11-16 modelList 被清空/截短（切换会话、清空聊天记录、多选删除等）时 CollectionView 还会回调这里，
    // 原来直接下标会崩（Rustrak QXQ-IOS-1-8：index 9 beyond bounds for empty array）。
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

#pragma mark - MessageCellDelegate  --  点击消息内容实现的方法 didSelect
- (void)didTapMessageCell:(FootChatMessageCellBase *)cell withModel:(FootChatMessageModel *)model {
    if ([model.message.content isKindOfClass:[FootChatAnnouncementMessageContent class]]) { // 1130新增。公告点击事件
        
        FootChatGroupAnnouncement *ann = [[FootChatGroupAnnouncement alloc] init];
        ann.groupId = self.conversation.target;
        ann.author = model.message.fromUser;
        ann.text = [(FootChatAnnouncementMessageContent *)model.message.content text];
        ann.timestamp = model.message.serverTime;
        
        FootChatGroupAnnouncementVC *vc = [[FootChatGroupAnnouncementVC alloc] init];
        vc.isCanPost = NO;
        vc.announcement = ann;
        if ([self.targetGroup.owner isEqualToString:ann.author]) {
            vc.type = Member_Type_Owner;
        }
        if ([self isGroupManager:ann.author]) {
            vc.type = Member_Type_Manager;
        }
        [self.navigationController pushViewController:vc animated:YES];
        
    }else if ([model.message.content isKindOfClass:[FootChatImageMessageContent class]] || [model.message.content isKindOfClass:[FootChatVideoMessageContent class]]) {
        self.mediaPaginationEnabled = NO;
        self.mediaLoadGeneration += 1;
        if(self.conversation.type == SecretChat_Type) {
            typeof(self) ws = self;
            __block MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:self.view animated:YES];
            hud.label.text = LLLLLL(@"Loading");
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
                            hud.label.text = LLLLLL(@"LoadFailure");
                            [hud hideAnimated:YES afterDelay:1.f];
                        }
                    });
                } else {
                    //Todo play video
                }
            });
        } else {
            // 视频、图片都走统一的媒体浏览器（视频通过 autoPlayOnAppear 自动页内播放）
            if (self.conversation.type == Chatroom_Type) {
                NSMutableArray *imageMsgs = [[NSMutableArray alloc] init];
                for (FootChatMessageModel *msgModle in self.modelList) {
                    if ([msgModle.message.content isKindOfClass:[FootChatImageMessageContent class]] || [msgModle.message.content isKindOfClass:[FootChatVideoMessageContent class]]) {
                        [imageMsgs addObject:msgModle.message];
                    }
                }
                self.imageMsgs = imageMsgs;
            } else { // 获取图片、视频相关消息
                // 当前媒体立即打开，历史媒体通过数据库游标在前后方向各分页加载。
                self.imageMsgs = @[model.message];
                self.mediaPaginationEnabled = YES;
                self.mediaLoadingOlder = NO;
                self.mediaLoadingNewer = NO;
                self.mediaHasMoreOlder = YES;
                self.mediaHasMoreNewer = YES;
            }
            self.imageMsgs = [self.imageMsgs sortedArrayUsingComparator:^NSComparisonResult(FootChatMessage  * obj1, FootChatMessage  * obj2) {
                if (obj1.serverTime < obj2.serverTime) return NSOrderedAscending;
                if (obj1.serverTime > obj2.serverTime) return NSOrderedDescending;
                if (obj1.messageId < obj2.messageId) return NSOrderedAscending;
                if (obj1.messageId > obj2.messageId) return NSOrderedDescending;
                return NSOrderedSame;
            }];
            
            int i;
            for (i = 0; i < self.imageMsgs.count; i++) {
                if ([self.imageMsgs objectAtIndex:i].messageId == model.message.messageId) {
                    break;
                }
            }
            if (i == self.imageMsgs.count) {
                i = 0;
            }
            // 视频标为已读（原弹出式播放器里是 playVideoMessageDirectly: 入口里标的，走浏览器就在这里标）
            if ([model.message.content isKindOfClass:[FootChatVideoMessageContent class]] &&
                model.message.direction == MessageDirection_Receive &&
                model.message.status != Message_Status_Played &&
                model.message.conversation.type != SecretChat_Type) {
                [[FootChatIMService sharedWFCIMService] setMediaMessagePlayed:model.message.messageId];
                model.message.status = Message_Status_Played;
            }
            // 点击视频触发的地方  视频视频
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
                browser.closeWhenAutoPlayedVideoDismissed = YES;
                // 打开浏览器前准备好本地文件和第一帧封面（见 qxq_prepareVideoFirstFrame:）
                [self qxq_prepareVideoFirstFrame:model.message];
            } else {
                browser.autoPlayOnAppear = NO;
            }
            //            typeof(self) ws = self;
            [browser setScanResult:^(NSString *strScanned) {
                [gQrCodeDelegate handleUrl:strScanned withNav:self.navigationController];
            }];
            [browser setCurrentPhotoIndex:i];
            [self qxq_presentMediaBrowser:browser];
            if (self.mediaPaginationEnabled) {
                [self loadMediaMessagesOlder:YES photoBrowser:browser];
                [self loadMediaMessagesOlder:NO photoBrowser:browser];
            }
        }
    } else if([model.message.content isKindOfClass:[FootChatSoundMessageContent class]]) {
        if (model.message.direction == MessageDirection_Receive && model.message.status != Message_Status_Played) {
            if(model.message.conversation.type != SecretChat_Type) {
                [[FootChatIMService sharedWFCIMService] setMediaMessagePlayed:model.message.messageId];
                model.message.status = Message_Status_Played;
                if ([self.collectionView indexPathForCell:cell]) {
                    [self qxq_reloadItemsAtIndexPaths:@[[self.collectionView indexPathForCell:cell]]];
                }
            }
        }
        
        [self prepardToPlay:model];
    } else if ([model.message.content isKindOfClass:[FootChatLocationMessageContent class]]) {
        FootChatLocationMessageContent *locContent = (FootChatLocationMessageContent *)model.message.content;
        WDCARLocationViewController *vc = [[WDCARLocationViewController alloc] initWithLocationPoint:[[WDCARLocationPoint alloc] initWithCoordinate:locContent.coordinate andTitle:locContent.title]];
        [self.navigationController pushViewController:vc animated:YES];
    } else if ([model.message.content isKindOfClass:[FootChatFileMessageContent class]]) {
        FootChatFileMessageContent *fileContent = (FootChatFileMessageContent *)model.message.content;
        if (model.message.messageUid == 0) {
            //            NSLog(@"messageUid是空的空的空");
            return;
        }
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
    } else if ([model.message.content isKindOfClass:[FootChatCardMessageContent class]]) { // 名片消息
        FootChatCardMessageContent *card = (FootChatCardMessageContent *)model.message.content;
        
        if (card.type == CardType_User) {
            FootChatUserInfo *userInfo = [[FootChatUserStore sharedManager] getUserInfo:card.targetId];
            if (userInfo.deleted) {
                return;
            }
            
            BOOL isMyFriend = [[FootChatIMService sharedWFCIMService] isMyFriend:userInfo.userId]; // 本人与本人不是好友关系
            if (isMyFriend) { // 是好友关系
                FootChatMemberInfoVC *vc = FootChatMemberInfoVC.new;
                if (model.message.conversation.type == Group_Type) {
                    vc.groupId = model.message.conversation.target;
                }
                vc.userId = userInfo.userId;
                vc.isCardEnter = YES;
                [self.navigationController pushViewController:vc animated:YES];
            }else { // 本人或者 非好友关系
                FootChatFriendInfoVC *vc = FootChatFriendInfoVC.new;
//                if (model.message.conversation.type == Group_Type) {
//                    vc.groupId = model.message.conversation.target;
//                }
                vc.userId = card.targetId;
                vc.isCardEnter = YES;
                [self.navigationController pushViewController:vc animated:YES];
            }
        } else if (card.type == CardType_Group) {
            FootChatGroupInfoVC *vc2 = [[FootChatGroupInfoVC alloc] init];
            vc2.groupId = card.targetId;
            vc2.hidesBottomBarWhenPushed = YES;
            [self.navigationController pushViewController:vc2 animated:YES];
        }
    } else if([model.message.content isKindOfClass:[FootChatCompositeMessageContent class]]) {
        FootChatCompositeMessageVC *vc = [[FootChatCompositeMessageVC alloc] init];
        vc.message = model.message;
        // 聊天记录里的视频用与聊天页相同的播放器（全屏播放、保存、转发、长按菜单）
        __weak typeof(self) ws = self;
        vc.playVideoHandler = ^(FootChatMessage *message) {
            [ws playVideoMessageDirectly:message];
        };
        vc.didAppearHandler = ^{
            // 播放器关闭回到聊天记录页：结束播放状态观察和按钮自动隐藏计时（聊天页此时不会触发 viewDidAppear）
            if (ws.videoRateObserver && !ws.videoPlayerVC.presentingViewController) [ws stopObservingVideoPlayer];
        };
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

// 文本消息 双击进行放大处理
- (void)didDoubleTapMessageCell:(FootChatMessageCellBase *)cell withModel:(FootChatMessageModel *)model {
    if ([model.message.content isKindOfClass:[FootChatTextMessageContent class]]) {
        FootChatTextMessageContent *txtMsgContent = (FootChatTextMessageContent *)model.message.content;
        [self.chatInputBar resetInputBarStatue];
        
        UIView *textContainer = [[UIView alloc] initWithFrame:[UIScreen mainScreen].bounds];
        textContainer.backgroundColor = self.view.backgroundColor;
        
        UITextView *textView = [[UITextView alloc] initWithFrame:CGRectMake(0, [FootChatUIKitUtilities wf_navigationFullHeight], [UIScreen mainScreen].bounds.size.width, [UIScreen mainScreen].bounds.size.height - [FootChatUIKitUtilities wf_navigationFullHeight] - [FootChatUIKitUtilities wf_safeDistanceBottom])];
        // 和气泡一致：群聊 @{userId} 占位符换成昵称，否则详情里显示成一串 ID。
        textView.text = [FootChatTextCell displayTextForMessage:model.message];
        textView.textAlignment = NSTextAlignmentCenter;
        textView.font = PINGFANG_M(26);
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

// 点击头像触发的事件
- (void)didTapMessagePortrait:(FootChatMessageCellBase *)cell withModel:(FootChatMessageModel *)model {
    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    if(self.conversation.type == Group_Type) {
        if (self.targetGroup.privateChat) {
            if (![self.targetGroup.owner isEqualToString:model.message.fromUser] && ![self.targetGroup.owner isEqualToString:userId]) {
                FootChatGroupMember *gm = [[FootChatGroupStore sharedManager] getGroupMember:self.conversation.target memberId:userId];
                if (gm.type != Member_Type_Manager) {
                    FootChatGroupMember *gm = [[FootChatGroupStore sharedManager] getGroupMember:self.conversation.target memberId:model.message.fromUser];
                    if (gm.type != Member_Type_Manager && ![self isManager]) {
                        [self.view makeToast:(_isChinese?@"管理员关闭了群组私聊权限":@"The administrator disables the group private chat permission") duration:1 position:CSToastPositionCenter];
                        return;
                    }
                }
            }
        }
    } else if (self.conversation.type == Channel_Type && model.message.direction == MessageDirection_Receive) { // 频道 & 接收方
        // 个人资料
        [self onRightBarBtn:nil];
        return;
    }
    
    FootChatUserInfo *userInfo = [[FootChatUserStore sharedManager] getUserInfo:model.message.fromUser];
    // 2026-11-30 本地没有发送者资料时 userInfo 为 nil，原来用 userInfo.userId（nil）打开资料页会崩（QXQ-IOS-1-6）。
    // 改为本地没有就用消息里的 fromUser，资料页会自己从网络拉资料。
    NSString *uid = userInfo.userId.length ? userInfo.userId : model.message.fromUser;
    if (uid.length == 0) return;
    if (!userInfo.deleted) {
        if ([uid isEqualToString:@"FireRobot"] || [uid isEqualToString:@"wfc_file_transfer"] || [uid isEqualToString:@"customer_service"]) {
            return;
        }

        BOOL isMyFriend = [[FootChatIMService sharedWFCIMService] isMyFriend:uid]; // 本人与本人不是好友关系
        if (isMyFriend) { // 是好友关系
            FootChatMemberInfoVC *vc = FootChatMemberInfoVC.new;
            if (model.message.conversation.type == Group_Type) {
                vc.groupId = model.message.conversation.target;
            }
            vc.userId = uid;
            [self.navigationController pushViewController:vc animated:YES];
        }else { // 本人或者 非好友关系
            FootChatFriendInfoVC *vc = FootChatFriendInfoVC.new;
            if (model.message.conversation.type == Group_Type) {
                vc.groupId = model.message.conversation.target;
            }
            vc.userId = uid;
            [self.navigationController pushViewController:vc animated:YES];
        }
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
    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    if (self.conversation.type == Group_Type) {
        if (model.message.direction == MessageDirection_Receive) {
            FootChatUserInfo *sender = [[FootChatUserStore sharedManager] getUserInfo:model.message.fromUser inGroup:self.conversation.target];
            NSString *userName = sender.alias.length ? sender.alias : sender.displayName;
            if (sender.groupAlias.length > 0) {
                userName = sender.groupAlias;
            }
            [self.chatInputBar appendMention:model.message.fromUser name:userName];
        }
    } else if(self.conversation.type == Channel_Type) {
        FootChatChannelInfo *channelInfo = [[FootChatIMService sharedWFCIMService] getChannelInfo:self.conversation.target refresh:NO];
        if ([channelInfo.owner isEqualToString:userId]) {
            UIAlertController *alertController = [UIAlertController alertControllerWithTitle:nil message:nil preferredStyle:UIAlertControllerStyleActionSheet];
            
            UIAlertAction *cancelAction = [UIAlertAction actionWithTitle:LLLLLL(@"Cancel") style:UIAlertActionStyleCancel handler:nil];
            UIAlertAction *okAction = [UIAlertAction actionWithTitle:(_isChinese?@"与订阅者私聊":@"Chat privately with subscribers") style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
                if (model.message.direction == MessageDirection_Receive) {
                    FootChatChannelInfo *channelInfo = [[FootChatIMService sharedWFCIMService] getChannelInfo:self.conversation.target refresh:NO];
                    if ([channelInfo.owner isEqualToString:userId]) {
                        FootChatMessageVC *mvc = [[FootChatMessageVC alloc] init];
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
    // 原来：indexOfObject 找不到时返回 NSNotFound，`index >= 0` 永远成立；并且用 deleteItemsAtIndexPaths 局部删除。
    // 点"重发"时如果列表数据刚变过（收到新消息 / 发送状态更新已改了 modelList，但 collectionView 还没刷新），
    // collectionView 记录的条数和 modelList 对不上，局部删除直接抛 NSInternalInconsistencyException 闪退（Rustrak QXQ-IOS-1-12）。
    // 改为：找不到就返回；从 modelList 删除后整表 reloadData（不依赖 collectionView 当前缓存的条数）。
    NSUInteger index = [self.modelList indexOfObject:model];
    if (index == NSNotFound) return;
    // 2026-11-22 多选图片/视频的占位消息（还没读取、压缩完就失败了，内容里没有文件）：交给后台队列重新从相册读取。
    if ([[QXQMediaSendQueue sharedQueue] resendPlaceholderMessage:model.message]) {
        model.message.status = Message_Status_Sending;
        [self reloadMediaMessageCellWithMessageId:model.message.messageId];
        return;
    }
    FootChatMessageContent *content = model.message.content;
    long messageId = model.message.messageId;
    [self.modelList removeObjectAtIndex:index];
    [self.collectionView reloadData];
    [[FootChatMessageStore sharedManager] deleteMessage:messageId];
    [self sendMessage:content];
}
// 文本里面的链接、电话点击事件
- (void)didSelectUrl:(FootChatMessageCellBase *)cell withModel:(FootChatMessageModel *)model withUrl:(NSString *)urlString {
    NSString *trimmedUrlString = [urlString stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *normalizedUrlString = trimmedUrlString;
    if (normalizedUrlString.length && [normalizedUrlString rangeOfString:@"://"].location == NSNotFound) {
        normalizedUrlString = [@"https://" stringByAppendingString:normalizedUrlString];
    }

    if ([model.message.content.class isEqual:NSClassFromString(@"FootChatAnnouncementMessageContent")]) { // 群公告点击链接
        UIAlertController *alertController = [UIAlertController alertControllerWithTitle:urlString message:nil preferredStyle:UIAlertControllerStyleActionSheet];
        WS(weakself)
        UIAlertAction *cancelAction = [UIAlertAction actionWithTitle:LLLLLL(@"Cancel") style:UIAlertActionStyleCancel handler:nil];
        UIAlertAction *openAction = [UIAlertAction actionWithTitle:LLLLLL(@"OpenTheLink") style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
            // 群公告消息里的链接用系统浏览器打开（与群公告页一致），不进 App 内 WebView。
            NSURL *external = [NSURL URLWithString:normalizedUrlString];
            if (external) [UIApplication.sharedApplication openURL:external options:@{} completionHandler:nil];
        }];
        UIAlertAction *copyAction = [UIAlertAction actionWithTitle:LLLLLL(@"Copy") style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
            UIPasteboard *pasteboard = [UIPasteboard generalPasteboard];
            pasteboard.string = urlString;
            [SVProgressHUD showSuccessWithStatus:LLLLLL(@"CopySuccessfully")];
            [SVProgressHUD dismissWithDelay:1.0];
        }];
        [alertController addAction:cancelAction];
        [alertController addAction:openAction];
        [alertController addAction:copyAction];
        [self presentViewController:alertController animated:YES completion:nil];
    }else {
        NSURL *url = [NSURL URLWithString:normalizedUrlString];
        if (url && [[UIApplication sharedApplication] canOpenURL:url]) {
            [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
        }
//        FootChatBrowserVC *bvc = [[FootChatBrowserVC alloc] init];
//        bvc.url = normalizedUrlString;
//        [self.navigationController pushViewController:bvc animated:YES];
    }
}

- (void)didSelectPhoneNumber:(FootChatMessageCellBase *)cell withModel:(FootChatMessageModel *)model withPhoneNumber:(NSString *)phoneNumber {
    if(self.chatInputBar.inputBarStatus == ChatInputBarKeyboardStatus || self.chatInputBar.inputBarStatus == ChatInputBarEmojiStatus || self.chatInputBar.inputBarStatus == ChatInputBarPluginStatus) {
        self.chatInputBar.inputBarStatus = ChatInputBarDefaultStatus;
    }
    
    UIAlertController *alertController = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:LLLLLL(@"PhoneNumberHint"), phoneNumber] message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    
    UIAlertAction *cancelAction = [UIAlertAction actionWithTitle:LLLLLL(@"Cancel") style:UIAlertActionStyleCancel handler:nil];
    UIAlertAction *callAction = [UIAlertAction actionWithTitle:LLLLLL(@"Calls") style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        [UIApplication.sharedApplication openURL:URL(UNString(@"telprompt:%@", phoneNumber)) options:@{} completionHandler:nil];
    }];
    
    UIAlertAction *copyAction = [UIAlertAction actionWithTitle:LLLLLL(@"Copy") style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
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

// 点击内容引用  触发的事件   公告已实现
- (void)showQuote:(FootChatQuoteInfo *)quoteInfo ofMessage:(FootChatMessage *)msg {
    if ([msg.content isKindOfClass:[FootChatTextMessageContent class]]) {
        FootChatTextMessageContent *txtContent = (FootChatTextMessageContent *)msg.content;
        
        [self.chatInputBar resetInputBarStatue];
        
        UIView *textContainer = [[UIView alloc] initWithFrame:[UIScreen mainScreen].bounds];
        textContainer.backgroundColor = self.view.backgroundColor;
        
        UITextView *textView = [[UITextView alloc] initWithFrame:CGRectMake(0, [FootChatUIKitUtilities wf_navigationFullHeight], [UIScreen mainScreen].bounds.size.width, [UIScreen mainScreen].bounds.size.height - [FootChatUIKitUtilities wf_navigationFullHeight] - [FootChatUIKitUtilities wf_safeDistanceBottom])];
        // 引用原文同样要把 @{userId} 占位符换成昵称。
        textView.text = [FootChatTextCell displayTextForMessage:msg];
        textView.textAlignment = NSTextAlignmentCenter;
        textView.font = [UIFont systemFontOfSize:28];
        textView.editable = NO;
        textView.backgroundColor = self.view.backgroundColor;
        
        [textContainer addSubview:textView];
        [textView addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(didTapTextMessageDetailView:)]];
        [[UIApplication sharedApplication].keyWindow addSubview:textContainer];
    } else if ([msg.content isKindOfClass:[FootChatImageMessageContent class]] || [msg.content isKindOfClass:[FootChatVideoMessageContent class]]) {
        self.mediaPaginationEnabled = NO;
        self.mediaLoadGeneration += 1;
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
        [self qxq_presentMediaBrowser:browser];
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
            BOOL isMyFriend = [[FootChatIMService sharedWFCIMService] isMyFriend:card.targetId]; // 本人与本人不是好友关系
            if (isMyFriend) { // 是好友关系
                FootChatMemberInfoVC *vc = FootChatMemberInfoVC.new;
                vc.userId = card.targetId;
                vc.isCardEnter = YES;
                [self.navigationController pushViewController:vc animated:YES];
            }else { // 本人或者 非好友关系
                FootChatFriendInfoVC *vc = FootChatFriendInfoVC.new;
                vc.userId = card.targetId;
                vc.isCardEnter = YES;
                [self.navigationController pushViewController:vc animated:YES];
            }
        } else if(card.type == CardType_Group) {
            FootChatGroupInfoVC *vc2 = [[FootChatGroupInfoVC alloc] init];
            vc2.groupId = card.targetId;
            vc2.hidesBottomBarWhenPushed = YES;
            [self.navigationController pushViewController:vc2 animated:YES];
        } // CardType_Channel removed
    } else if ([msg.content isKindOfClass:[FootChatAnnouncementMessageContent class]]) { // 1130新增 引用群公告引用
        //        WS(weakself)
        //        [[FootChatConfigManager globalManager].appServiceProvider getGroupAnnouncement:self.conversation.target success:^(FootChatGroupAnnouncement *announcement) {
        //            dispatch_async(dispatch_get_main_queue(), ^{
        //            });
        //        } error:^(int error_code) {
        //        }];
        
        FootChatGroupAnnouncement *ann = [[FootChatGroupAnnouncement alloc] init];
        ann.groupId = self.conversation.target;
        ann.author = msg.fromUser;
        ann.text = [(FootChatAnnouncementMessageContent *)msg.content text];
        ann.timestamp = msg.serverTime;
        
        FootChatGroupAnnouncementVC *vc = [[FootChatGroupAnnouncementVC alloc] init];
        vc.isCanPost = NO;
        vc.announcement = ann;
        if ([self.targetGroup.owner isEqualToString:ann.author]) {
            vc.type = Member_Type_Owner;
        }
        if ([self isGroupManager:ann.author]) {
            vc.type = Member_Type_Manager;
        }
        [self.navigationController pushViewController:vc animated:YES];
    }else {
        //有些消息内容不能在当前页面显示，跳转到新的页面显示
        //            if ([msg.content isKindOfClass:[FootChatSoundMessageContent class]])
        //            if ([msg.content isKindOfClass:[FootChatStickerMessageContent class]])
        //            if ([msg.content isKindOfClass:[FootChatVideoMessageContent class]])
        // 1120 空白页面
        //        FootChatQuoteVC *vc = [[FootChatQuoteVC alloc] init];
        //        vc.messageUid = msg.messageUid;
        //        [self.navigationController pushViewController:vc animated:YES];
        
    }
}
- (BOOL)isGroupOwner {
    if (self.conversation.type != Group_Type) {
        return false;
    }
    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    return [self.targetGroup.owner isEqualToString:userId];
}

- (BOOL)isGroupManager:(NSString *)targetId {
    if (self.conversation.type != Group_Type) {
        return false;
    }
    __block BOOL manager = false;
    NSArray<FootChatGroupMember *> *groupMembers = [[FootChatGroupStore sharedManager] getGroupMembers:self.conversation.target];
    [groupMembers enumerateObjectsUsingBlock:^(FootChatGroupMember * _Nonnull obj, NSUInteger idx, BOOL * _Nonnull stop) {
        if ([obj.memberId isEqualToString:targetId]) {
            if (obj.type == Member_Type_Manager) {
                manager = YES;
            }
            *stop = YES;
        }
    }];
    return manager;
}

- (void)didTaptzboeuQuoteLabel:(FootChatMessageCellBase *)cell withModel:(FootChatMessageModel *)model {
    FootChatQuoteInfo *quoteInfo = [FootChatMessageCell quoteInfoForModel:model];
    if (quoteInfo) {
            __block FootChatMessage *msg = [[FootChatIMService sharedWFCIMService] getMessageByUid:quoteInfo.messageUid];
            if ([msg.content isKindOfClass:[FootChatRecallMessageContent class]]) {
                [self.view makeToast:LLLLLL(@"MessageDoesntExist")];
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
                            [ws.view makeToast:LLLLLL(@"MessageDoesntExist")];
                            NSLog(@"msg not exist");
                            return;
                        } else {
                            [ws showQuote:quoteInfo ofMessage:message];
                        }
                    } error:^(int error_code) {
                        if(error_code == 253) {
                            [ws.view makeToast:LLLLLL(@"MessageDoesntExist")];
                        } else {
                            [ws.view makeToast:LLLLLL(@"NetworkError")];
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
    [[[UIAlertView alloc] initWithTitle:LLLLLL(@"Warning") message:LLLLLL(@"NetworkError") delegate:nil cancelButtonTitle:LLLLLL(@"AlertButton") otherButtonTitles:nil, nil] show];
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

- (void)didClickCard { // 点击Bar的名片
    FootChatContactVC *vc = FootChatContactVC.new;
    vc.conversationType = _conversation.type;
    vc.target = _conversation.target;
    vc.filterId = _conversation.target;
    vc.type = 2;
    UINavigationController *naviVC = [[UINavigationController alloc] initWithRootViewController:vc];
    naviVC.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:naviVC animated:YES completion:nil];
    //    [self.navigationController pushViewController:vc animated:YES];
}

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
        // 极端情况下原始数据落盘失败，使用完整像素图像兜底，不丢失本次发送。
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
//   上传视频视频视频视频
- (void)videoDidCapture:(NSString *)videoPath thumbnail:(UIImage *)image duration:(long)duration {
    [self videoDidCapture:videoPath thumbnail:image duration:duration extra:nil];
}

// 2026-11-22 多选图片/视频走后台队列时取接收人（与 sendMessage: 里的 toUsers 一致）
- (NSArray<NSString *> *)mediaSendToUsers {
    return self.privateChatUser.length ? @[self.privateChatUser] : nil;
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

- (NSString *)mentionTokenWithTarget:(NSString *)userId {
    NSString *safeUserId = userId ?: @"";
    return [NSString stringWithFormat:@"@{%@} ", safeUserId];
}

- (NSString *)normalizedMentionTextForOthersFrom:(NSString *)text mentionInfos:(NSArray<WFCUMetionInfo *> *)mentionInfos {
    if (self.conversation.type != Group_Type || text.length == 0 || mentionInfos.count == 0) {
        return text ?: @"";
    }

    NSArray<WFCUMetionInfo *> *userMentions = [mentionInfos filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(WFCUMetionInfo *mention, __unused NSDictionary *bindings) {
        return mention.target.length > 0 && mention.mentionType != 2;
    }]];
    if (userMentions.count == 0) {
        return text;
    }

    NSArray<WFCUMetionInfo *> *sortedMentions = [userMentions sortedArrayUsingComparator:^NSComparisonResult(WFCUMetionInfo *obj1, WFCUMetionInfo *obj2) {
        if (obj1.range.location < obj2.range.location) {
            return NSOrderedAscending;
        }
        if (obj1.range.location > obj2.range.location) {
            return NSOrderedDescending;
        }
        return NSOrderedSame;
    }];

    NSMutableString *mutableText = [text mutableCopy];
    NSInteger delta = 0;
    for (WFCUMetionInfo *mention in sortedMentions) {
        NSRange originalRange = mention.range;
        NSInteger location = (NSInteger)originalRange.location + delta;
        if (location < 0 || location > mutableText.length) {
            continue;
        }
        NSInteger maxLength = (NSInteger)mutableText.length - location;
        NSInteger safeLength = MIN((NSInteger)originalRange.length, maxLength);
        if (safeLength < 0) {
            safeLength = 0;
        }

        NSString *replacement = [self mentionTokenWithTarget:mention.target];
        NSRange safeRange = NSMakeRange((NSUInteger)location, (NSUInteger)safeLength);
        [mutableText replaceCharactersInRange:safeRange withString:replacement];
        delta += (NSInteger)replacement.length - safeLength;
    }

    return mutableText;
}

- (void)didTouchSend:(NSString *)stringContent withMentionInfos:(NSMutableArray<WFCUMetionInfo *> *)mentionInfos withQuoteInfo:(FootChatQuoteInfo *)quoteInfo {
    if (stringContent.length == 0) {
        return;
    }
    
    NSArray<WFCUMetionInfo *> *safeMentionInfos = [mentionInfos copy] ?: @[];
    FootChatTextMessageContent *txtContent = [[FootChatTextMessageContent alloc] init];
    txtContent.text = [self normalizedMentionTextForOthersFrom:stringContent mentionInfos:safeMentionInfos];
    NSMutableArray<NSString *> *mentionTargets = [[NSMutableArray alloc] init];
    BOOL mentionAll = NO;
    for (WFCUMetionInfo *mentionInfo in safeMentionInfos) {
        if (mentionInfo.mentionType == 2) {
            mentionAll = YES;
            break;
        }
        if (mentionInfo.target.length > 0) {
            [mentionTargets addObject:mentionInfo.target];
        }
    }
    if (mentionAll) {
        txtContent.mentionedType = 2;
    } else if (mentionTargets.count > 0) {
        txtContent.mentionedType = 1;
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
    if (!self.qxq_conversationRemoved && [FootChatIMService.sharedWFCIMService isEnableSyncDraft]) {
        self.orignalDraft = self.chatInputBar.draft;
        [[FootChatIMService sharedWFCIMService] setConversation:self.conversation draft:self.orignalDraft];
    }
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
                UIAlertController *alertController = [UIAlertController alertControllerWithTitle:LLLLLL(@"Warning") message:(_isChinese?@"文件内容超大，无法发送！":@"The file content is too large to send!") preferredStyle:UIAlertControllerStyleAlert];
                
                UIAlertAction *actionCancel = [UIAlertAction actionWithTitle:LLLLLL(@"iGotIt") style:UIAlertActionStyleCancel handler:^(UIAlertAction *action) {
                    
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
            UIAlertController *alertController = [UIAlertController alertControllerWithTitle:@"" message:[NSString stringWithFormat:@"%@: %@",(_isChinese?@"无法发送文件夹":@"Unable to send folder"), file.lastPathComponent] preferredStyle:UIAlertControllerStyleAlert];
            
            UIAlertAction *actionCancel = [UIAlertAction actionWithTitle:LLLLLL(@"Cancel") style:UIAlertActionStyleCancel handler:^(UIAlertAction *action) {
                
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
            [self qxq_reloadItemsAtIndexPaths:@[[NSIndexPath indexPathForRow:i inSection:0]]];
            return YES;
        }
    }
    if (fallbackIndex != NSNotFound) {
        FootChatMessageModel *model = self.modelList[fallbackIndex];
        model.message = message;
        [self qxq_reloadItemsAtIndexPaths:@[[NSIndexPath indexPathForRow:fallbackIndex inSection:0]]];
        return YES;
    }
    return NO;
}

// 2026-11-29 iOS 包内"足球"表情文件名 → 服务器 emoji/cSoccer/{N}.png 的序号。
// 两边是同一批图，但编号顺序不同（逐张缩小比对画面得出，52 张一一对应）。"GIF" 与 emoji/cGif 序号相同，不需要表。
static NSDictionary<NSString *, NSNumber *> *QXQSoccerStickerServerIndexMap(void) {
    static NSDictionary *map;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        map = @{@"足球_0": @1, @"足球_1": @4, @"足球_2": @2, @"足球_3": @3, @"足球_4": @10, @"足球_5": @5,
                @"足球_6": @9, @"足球_7": @6, @"足球_8": @7, @"足球_9": @8, @"足球_10": @11, @"足球_11": @12,
                @"足球_12": @13, @"足球_13": @21, @"足球_14": @25, @"足球15": @27, @"足球_16": @28, @"足球_17": @35,
                @"足球_18": @34, @"足球_19": @37, @"足球_20": @38, @"足球_21": @40, @"足球_22": @44, @"足球_23": @47,
                @"足球_24": @50, @"足球_25": @51, @"足球_26": @52, @"足球_27": @39, @"足球_28": @14, @"足球_29": @15,
                @"足球_30": @16, @"足球_31": @17, @"足球_32": @18, @"足球_33": @19, @"足球_34": @20, @"足球_35": @22,
                @"足球_36": @23, @"足球_37": @24, @"足球_38": @26, @"足球_39": @29, @"足球_40": @30, @"足球_41": @31,
                @"足球_42": @32, @"足球_43": @33, @"足球_44": @36, @"足球_45": @42, @"足球_46": @41, @"足球_47": @43,
                @"足球_48": @45, @"足球_49": @46, @"足球_50": @48, @"足球_51": @49};
    });
    return map;
}

// 2026-11-29 "足球""GIF"两组表情服务器上有现成文件，与安卓 RemoteStickerCache 一致直接用固定地址，不再上传：
// {APP_SERVER}/download/{Base64(emoji/cGif/N.gif)}/N.gif。原来每个用户、每个表情第一次发都要上传一份（GIF 单张最大 3.7MB），
// 每次都是新地址，接收方也无法共用缓存。密聊仍走上传（媒体按会话加密），其他表情组不变。
- (NSString *)qxq_sharedRemoteUrlForSticker:(NSString *)stickerPath {
    if (self.conversation.type == SecretChat_Type || stickerPath.length == 0 || APP_SERVER_ADDRESS.length == 0) return nil;
    NSString *group = stickerPath.stringByDeletingLastPathComponent.lastPathComponent;
    NSString *baseName = stickerPath.lastPathComponent.stringByDeletingPathExtension;
    NSString *serverPath = nil;
    if ([group isEqualToString:@"GIF"]) {
        NSInteger idx = baseName.integerValue;
        if (idx >= 1 && idx <= 35 && [baseName isEqualToString:@(idx).stringValue]) {
            serverPath = [NSString stringWithFormat:@"emoji/cGif/%ld.gif", (long)idx];
        }
    } else if ([group isEqualToString:@"足球"]) {
        NSNumber *idx = QXQSoccerStickerServerIndexMap()[baseName];
        if (idx) serverPath = [NSString stringWithFormat:@"emoji/cSoccer/%@.png", idx];
    }
    if (!serverPath) return nil;
    NSString *encoded = [[serverPath dataUsingEncoding:NSUTF8StringEncoding] base64EncodedStringWithOptions:0];
    NSString *server = [APP_SERVER_ADDRESS hasSuffix:@"/"] ? [APP_SERVER_ADDRESS substringToIndex:APP_SERVER_ADDRESS.length - 1] : APP_SERVER_ADDRESS;
    return [NSString stringWithFormat:@"%@/download/%@/%@", server, encoded, serverPath.lastPathComponent];
}

- (void)didSelectSticker:(NSString *)stickerPath {
    FootChatStickerMessageContent * content = [FootChatStickerMessageContent contentFrom:stickerPath];
    NSString *remoteUrl = [self qxq_sharedRemoteUrlForSticker:stickerPath];
    if (remoteUrl.length) {
        // 已有固定地址，下面按本地缓存取上传地址的逻辑跳过。
    } else if(self.conversation.type == SecretChat_Type) {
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
    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    UIMenuController *menu = [UIMenuController sharedMenuController];
    
    UIMenuItem *deleteItem = [[UIMenuItem alloc] initWithTitle:LLLLLL(@"Delete") action:@selector(performDelete:)];
    UIMenuItem *cancelItem = [[UIMenuItem alloc] initWithTitle:LLLLLL(@"Cancel") action:@selector(performCancel:)];
    UIMenuItem *copyItem = [[UIMenuItem alloc] initWithTitle:LLLLLL(@"Copy") action:@selector(performCopy:)];
    UIMenuItem *forwardItem = [[UIMenuItem alloc] initWithTitle:LLLLLL(@"Forwarding") action:@selector(performForward:)];
    UIMenuItem *recallItem = [[UIMenuItem alloc] initWithTitle:LLLLLL(@"Recall") action:@selector(performRecall:)];
    UIMenuItem *complainItem = [[UIMenuItem alloc] initWithTitle:LLLLLL(@"Complain") action:@selector(performComplain:)];
    UIMenuItem *multiSelectItem = [[UIMenuItem alloc] initWithTitle:LLLLLL(@"MultiSelect") action:@selector(performMultiSelect:)];
    UIMenuItem *quoteItem = [[UIMenuItem alloc] initWithTitle:LLLLLL(@"Quote") action:@selector(performQuote:)];
    UIMenuItem *favoriteItem = [[UIMenuItem alloc] initWithTitle:LLLLLL(@"Favorite") action:@selector(performFavorite:)];
    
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
    if ([msg.content isKindOfClass:[FootChatTextMessageContent class]]/* || [msg.content isKindOfClass:FootChatAnnouncementMessageContent.class]*/) {
        [items addObject:copyItem];
    }
    
    if (baseCell.model.message.direction == MessageDirection_Send && baseCell.model.message.status == Message_Status_Sending && [baseCell.model.message.content isKindOfClass:[FootChatMediaMessageContent class]]) {
        [items addObject:cancelItem];
    }
    
    if (baseCell.model.message.direction == MessageDirection_Receive) {
        //屏蔽投诉
//        [items addObject:complainItem];
    }
    
    // 2026-12-03 没有服务端 uid 的消息（发送中、发送失败）不能转发、撤回、远程删除（与 PC 一致）；引用原来就要求 uid。
    BOOL hasServerUid = msg.messageUid > 0;
    if(self.conversation.type != SecretChat_Type && hasServerUid) {
        if ([msg.content isKindOfClass:[FootChatImageMessageContent class]] ||
            [msg.content isKindOfClass:[FootChatTextMessageContent class]] ||
            [msg.content isKindOfClass:[FootChatLinkMessageContent class]] ||
            [msg.content isKindOfClass:[FootChatArticlesMessageContent class]] ||
            [msg.content isKindOfClass:[FootChatLocationMessageContent class]] ||
            [msg.content isKindOfClass:[FootChatFileMessageContent class]] ||
            [msg.content isKindOfClass:[FootChatVideoMessageContent class]] ||
            [msg.content isKindOfClass:[FootChatCardMessageContent class]] ||
            // [msg.content isKindOfClass:[FootChatConferenceInviteMessageContent class]] || // removed: channel
            [msg.content isKindOfClass:[FootChatCompositeMessageContent class]] ||
            //        [msg.content isKindOfClass:[FootChatSoundMessageContent class]] || //语音消息禁止转发，出于安全原因考虑，微信就禁止转发。如果您能确保安全，可以把这行注释打开
            [msg.content isKindOfClass:[FootChatStickerMessageContent class]]) {
//            [items addObject:forwardItem];
            [items insertObject:forwardItem atIndex:0];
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
            FootChatGroupInfo *groupInfo = [[FootChatGroupStore sharedManager] getGroupInfoFromDB:self.conversation.target];
            if([groupInfo.owner isEqualToString:userId]) {
                canRecall = YES;
            } else {
                __block BOOL isMyselfManager = false;
                __block BOOL isTargetManager = false;
                NSArray *memberList = [[FootChatGroupStore sharedManager] getGroupMembers:self.conversation.target];
                [memberList enumerateObjectsUsingBlock:^(FootChatGroupMember * _Nonnull obj, NSUInteger idx, BOOL * _Nonnull stop) {
                    if ([obj.memberId isEqualToString:userId]) {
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
    
    if (canRecall && hasServerUid) {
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
    
    // 0426新增 - 消息类型置顶操作(目前只开放 文本消息、文件、公告) --- 开始
    //0331 图片置顶
    //0512 视频置顶
    if (_conversation.type == Group_Type) {
        if ([msg.content isKindOfClass:[FootChatTextMessageContent class]] ||
            [msg.content isKindOfClass:[FootChatFileMessageContent class]] ||
            [msg.content isKindOfClass:[FootChatAnnouncementMessageContent class]] ||
            [msg.content isKindOfClass:[FootChatImageMessageContent class]] ||
            [msg.content isKindOfClass:[FootChatVideoMessageContent class]]) {
            if ([self isManager]) { // 群聊 && 消息类型(文本、文件、公告) && 群主或管理员   才能置顶操作
                NSString *isPinned = LLLLLL(@"Pinned"); // 是否已经置顶了
                for (MessageTopList *topList in self.topMessages) {
                    if (topList.messageUid == msg.messageUid) {
                        isPinned = LLLLLL(@"Unpinned"); // 已经置顶了，那就取消置顶
                        break;
                    }
                }
//                NSLog(@"消息可以%@了",isPinned);
                UIMenuItem *topItem = [[UIMenuItem alloc] initWithTitle:isPinned action:@selector(performPinned:)];
                [items addObject:topItem];
            }
        }
    }
    
    // 0426新增 - 到这儿结束
    
    [menu setMenuItems:items];
    self.cell4Menu = baseCell;
    
    [menu setMenuVisible:YES];
}


-(BOOL)canBecomeFirstResponder {
    return YES;
}

-(BOOL)canPerformAction:(SEL)action withSender:(id)sender {
    if(self.cell4Menu) {
        if (action == @selector(performDelete:) || action == @selector(performCancel:) || action == @selector(performCopy:) || action == @selector(performForward:) || action == @selector(performRecall:) || action == @selector(performComplain:) || action == @selector(performMultiSelect:) || action == @selector(performQuote:) || action == @selector(performFavorite:) || action == @selector(performPinned:)) {
            return YES; //显示自定义的菜单项
        } else {
            return NO;
        }
    }
    
    if (action == @selector(paste:)) {
        // hasStrings 只查是否有文字，不读取内容；读 .string 在通用剪贴板（接力）时会同步等待其他设备，卡主线程（Rustrak QXQ-IOS-1-1）
        return [UIPasteboard generalPasteboard].hasStrings;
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

- (void)deleteLocalMessage:(long)messageId {
    [[FootChatMessageStore sharedManager] deleteMessage:messageId];
    [self deleteMessageUI:messageId];
}

- (void)deleteRemoteMessage:(long)messageId {
    //    NSLog(@"Jianshili===删除=%ld",messageId);
    [[FootChatIMService sharedWFCIMService] deleteMessage:messageId];
    [self deleteMessageUI:messageId];
}

-(void)performDelete:(UIMenuController *)sender {
    FootChatMessage *message = self.cell4Menu.model.message;
    //    for (FootChatMessageModel *msg in _modelList) {
    //        NSLog(@"toJsonObj======%@",msg.message.toJsonObj);
    //    }
    //    NSLog(@"isCommercialServer====%d",[[FootChatIMService sharedWFCIMService] isCommercialServer]);
    // isCommercialServer 是否是商业版IM服务
    if([[FootChatIMService sharedWFCIMService] isCommercialServer] && self.conversation.type != Channel_Type) {
        __weak typeof(self)weakSelf = self;
        
        UIAlertController *actionSheet = [UIAlertController alertControllerWithTitle:LLLLLL(@"ConfirmDelete") message:nil preferredStyle:UIAlertControllerStyleActionSheet];
        
        UIAlertAction *actionCancel = [UIAlertAction actionWithTitle:LLLLLL(@"Cancel") style:UIAlertActionStyleCancel handler:^(UIAlertAction * _Nonnull action) {
            
        }];
        
        UIAlertAction *actionLocalDelete = [UIAlertAction actionWithTitle:LLLLLL(@"DeleteLocalMsg") style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
            [weakSelf deleteLocalMessage:message.messageId];
        }];
        
        [actionSheet addAction:actionLocalDelete];
        
        bool superGroup = false;
        if(self.conversation.type == Group_Type) {
            superGroup = self.targetGroup.superGroup>0;
        }
        
        //超级群组不支持远端删除；2026-12-03 没有服务端 uid 的消息只能本地删除
        if(!superGroup && message.messageUid > 0) {
            if (message.direction == MessageDirection_Send) { // 1126只能多端删除自己发送的消息
                UIAlertAction *actionRemoteDelete = [UIAlertAction actionWithTitle:LLLLLL(@"DeleteRemoteMsg") style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull action) {
                    __block MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:weakSelf.view animated:YES];
                    hud.label.text = LLLLLL(@"Deleting");
                    [hud showAnimated:YES];
                    
                    if (message.messageUid == 0) {
                        //                        [[FootChatIMService sharedWFCIMService] deleteRemoteMessage:message.messageUid success:^{
                        [weakSelf deleteMessageUI:message.messageId];
                        [hud hideAnimated:YES];
                        //                        } error:^(int error_code) {
                        //                            hud.mode = MBProgressHUDModeText;
                        //                            hud.label.text = @"删除失败";
                        //                            [hud hideAnimated:YES afterDelay:1.f];
                        //                        }];
                    }else {
                        [AppService.sharedAppService deleteMessage:@{@"messageUid":@(message.messageUid)} success:^(NSDictionary * _Nonnull dict) {
                            [weakSelf deleteMessageUI:message.messageId];
                            [hud hideAnimated:YES];
                        } error:^(int errCode, NSString * _Nonnull message) {
                            hud.mode = MBProgressHUDModeText;
                            hud.label.text = LLLLLL(@"DeleteFailed");
                            [hud hideAnimated:YES afterDelay:1.f];
                        }];
                    }
                }];
                [actionSheet addAction:actionRemoteDelete];
            }else {
                UIAlertAction *actionRemoteDelete = [UIAlertAction actionWithTitle:(_isChinese?@"删除服务器消息":@"Delete server message") style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull action) {
                    __block MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:weakSelf.view animated:YES];
                    hud.label.text = LLLLLL(@"Deleting");
                    [hud showAnimated:YES];
                    [[FootChatIMService sharedWFCIMService] deleteRemoteMessage:message.messageUid success:^{
                        [weakSelf deleteMessageUI:message.messageId];
                        [hud hideAnimated:YES];
                    } error:^(int error_code) {
                        hud.mode = MBProgressHUDModeText;
                        hud.label.text = LLLLLL(@"DeleteFailed");
                        [hud hideAnimated:YES afterDelay:1.f];
                    }];
                }];
                [actionSheet addAction:actionRemoteDelete];
            }
        }
        [actionSheet addAction:actionCancel];
        
        [self presentViewController:actionSheet animated:YES completion:nil];
    } else {
        
        WS(weakself)
        UIAlertController *actionSheet = [UIAlertController alertControllerWithTitle:LLLLLL(@"ConfirmDelete") message:nil preferredStyle:UIAlertControllerStyleActionSheet];
        UIAlertAction *actionCancel = [UIAlertAction actionWithTitle:LLLLLL(@"Cancel") style:UIAlertActionStyleCancel handler:^(UIAlertAction * _Nonnull action) {

        }];
        UIAlertAction *actionLocalDelete = [UIAlertAction actionWithTitle:LLLLLL(@"DeleteLocalMsg") style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
            
            [self deleteLocalMessage:message.messageId];
        }];
        
        UIAlertAction *actionRemoteDelete = [UIAlertAction actionWithTitle:LLLLLL(@"DeleteRemoteMsg") style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull action) {
            [self deleteRemoteMessage:message.messageId];
        }];
        
        [actionSheet addAction:actionLocalDelete];
        
        //群聊只有群主/管理员有远程删除，单聊只能远程删除自己的；2026-12-03 没有服务端 uid 的消息只能本地删除
        if (message.messageUid <= 0) {
        } else if(self.conversation.type == Single_Type) {
            NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
            if ([message.fromUser isEqualToString:userId]) {
                [actionSheet addAction:actionRemoteDelete];
            }
        } else {
            if ([self isManager]) {
                if(self.conversation.type != SecretChat_Type) {
                    [actionSheet addAction:actionRemoteDelete];
                }
            }
        }
        [actionSheet addAction:actionCancel];
        
        dispatch_async(dispatch_get_main_queue(), ^{
            [self presentViewController:actionSheet animated:YES completion:nil];
        });
    }
}

-(void)performCancel:(UIMenuController *)sender {
    if (self.cell4Menu) {
        if(![[FootChatIMService sharedWFCIMService] cancelSendingMessage:self.cell4Menu.model.message.messageId]) {
            [self.view makeToast:(_isChinese?@"取消失败":@"Cancel failure") duration:1 position:CSToastPositionCenter];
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
        if (![self qxq_canForwardMessages:@[self.cell4Menu.model.message] inView:self.view]) return;
        NFCNUOEYForwardVC *controller = [[NFCNUOEYForwardVC alloc] init];
        controller.message = self.cell4Menu.model.message;
//        UINavigationController *navi = [[UINavigationController alloc] initWithRootViewController:controller];
//        [self.navigationController presentViewController:navi animated:YES completion:nil];
        [self.navigationController pushViewController:controller animated:YES];

    }
}

//撤回
-(void)performRecall:(UIMenuItem *)sender {
    if (self.cell4Menu.model.message) {
        __block MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:self.view animated:YES];
        hud.label.text = LLLLLL(@"Recalling");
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
                    NSIndexPath *indexPath = [ws.collectionView indexPathForCell:cell];
                    if (indexPath) {
                        [ws qxq_reloadItemsAtIndexPaths:@[indexPath]];
                    }
                }
            });
        } error:^(int error_code) {
            dispatch_async(dispatch_get_main_queue(), ^{
                NSLog(@"错误码===%d",error_code);
                hud.mode = MBProgressHUDModeText;
                hud.label.text = LLLLLL(@"RecallFailure");
                [hud hideAnimated:YES afterDelay:1.f];
            });
        }];
    }
}

- (void)performComplain:(UIMenuItem *)sender {
    NSString *message = @"";
    if (_isChinese) {
        message = @"如果您发现有违反法律和道德的内容，或者您的合法权益受到侵犯，请截图之后发送给我们。我们会在24小时之内处理。处理办法包括不限于删除内容，对作者进行警告，冻结账号，甚至报警处理。举报请到\"设置->设置->举报\"联系我们！";
    }else {
        message = @"If you find that there is a violation of law and ethics, or your legitimate rights and interests have been violated, please take a screenshot and send it to us. We'll deal with it within 24 hours. Handling methods include but are not limited to deleting the content, warning the author, freezing the account, and even alarming the police. Report to \"Settings -> Settings -> Report\" contact us!";
    }
    UIAlertController *alertController = [UIAlertController alertControllerWithTitle:LLLLLL(@"Complain") message:message preferredStyle:UIAlertControllerStyleAlert];
    
    UIAlertAction *action = [UIAlertAction actionWithTitle:LLLLLL(@"AlertButton") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        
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
            [self.view makeToast:(_isChinese?@"暂不支持":@"Not supported yet") duration:1 position:CSToastPositionCenter];
            return;
        }
        
        item.sender = self.cell4Menu.model.message.fromUser;
        item.conversation = self.cell4Menu.model.message.conversation;
        if (self.cell4Menu.model.message.conversation.type == Single_Type || self.cell4Menu.model.message.conversation.type == SecretChat_Type) {
            FootChatUserInfo *userInfo = [[FootChatUserStore sharedManager] getUserInfo:self.cell4Menu.model.message.fromUser];
            item.origin = userInfo.finalName;
        } else if (self.cell4Menu.model.message.conversation.type == Group_Type) {
            FootChatGroupInfo *groupInfo = [[FootChatGroupStore sharedManager] getGroupInfoFromDB:self.cell4Menu.model.message.conversation.target];
            item.origin = groupInfo.displayName;
        } else if (self.cell4Menu.model.message.conversation.type == Channel_Type) {
            FootChatChannelInfo *groupInfo = [[FootChatIMService sharedWFCIMService] getChannelInfo:self.cell4Menu.model.message.conversation.target refresh:NO];
            item.origin = groupInfo.name;
        } else {
            FootChatUserInfo *userInfo = [[FootChatUserStore sharedManager] getUserInfo:self.cell4Menu.model.message.fromUser];
            item.origin = userInfo.finalName;
        }
        
        
        __weak typeof(self)ws = self;
        [[FootChatConfigManager globalManager].appServiceProvider addFavoriteItem:item success:^{
            NSLog(@"added");
            [ws.view makeToast:(self->_isChinese?@"已收藏":@"Collected") duration:1 position:CSToastPositionCenter];
        } error:^(int error_code) {
            NSLog(@"add failure");
            [ws.view makeToast:LLLLLL(@"NetworkError") duration:1 position:CSToastPositionCenter];
        }];
    }
}

- (void)onMenuHidden:(id)sender {
//    NSLog(@"MenuHidden=======通知9==");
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

- (void)loadMediaMessagesOlder:(BOOL)older photoBrowser:(MWPhotoBrowser *)photoBrowser {
    if (!self.mediaPaginationEnabled || self.imageMsgs.count == 0) {
        return;
    }
    if (older) {
        if (self.mediaLoadingOlder || !self.mediaHasMoreOlder) return;
        self.mediaLoadingOlder = YES;
    } else {
        if (self.mediaLoadingNewer || !self.mediaHasMoreNewer) return;
        self.mediaLoadingNewer = YES;
    }

    FootChatMessage *cursor = older ? self.imageMsgs.firstObject : self.imageMsgs.lastObject;
    FootChatConversation *conversation = self.conversation;
    NSString *withUser = [self.privateChatUser copy];
    NSUInteger generation = self.mediaLoadGeneration;
    __weak typeof(self) weakSelf = self;
    __weak MWPhotoBrowser *weakBrowser = photoBrowser;

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSArray<FootChatMessage *> *messages = [[FootChatIMService sharedWFCIMService]
            getMediaMessages:conversation
                 contentTypes:@[@(MESSAGE_CONTENT_TYPE_IMAGE), @(MESSAGE_CONTENT_TYPE_VIDEO)]
                   cursorTime:cursor.serverTime
              cursorMessageId:cursor.messageId
                        older:older
                        limit:FootChatMediaMessagePageSize
                     withUser:withUser];

        dispatch_async(dispatch_get_main_queue(), ^{
            typeof(self) strongSelf = weakSelf;
            if (!strongSelf || generation != strongSelf.mediaLoadGeneration) {
                return;
            }

            if (older) {
                strongSelf.mediaLoadingOlder = NO;
                strongSelf.mediaHasMoreOlder = messages.count == FootChatMediaMessagePageSize;
            } else {
                strongSelf.mediaLoadingNewer = NO;
                strongSelf.mediaHasMoreNewer = messages.count == FootChatMediaMessagePageSize;
            }

            MWPhotoBrowser *browser = weakBrowser;
            if (!browser || messages.count == 0) {
                return;
            }

            long long displayedMessageId = 0;
            if (browser.currentIndex < strongSelf.imageMsgs.count) {
                displayedMessageId = strongSelf.imageMsgs[browser.currentIndex].messageId;
            }

            NSArray<FootChatMessage *> *candidates = older
                ? [messages arrayByAddingObjectsFromArray:strongSelf.imageMsgs]
                : [strongSelf.imageMsgs arrayByAddingObjectsFromArray:messages];
            NSMutableArray<FootChatMessage *> *merged = [NSMutableArray arrayWithCapacity:candidates.count];
            NSMutableSet<NSNumber *> *messageIds = [NSMutableSet setWithCapacity:candidates.count];
            for (FootChatMessage *message in candidates) {
                NSNumber *messageId = @(message.messageId);
                if ([messageIds containsObject:messageId]) {
                    continue;
                }
                [messageIds addObject:messageId];
                [merged addObject:message];
            }
            [merged sortUsingComparator:^NSComparisonResult(FootChatMessage *obj1, FootChatMessage *obj2) {
                if (obj1.serverTime < obj2.serverTime) return NSOrderedAscending;
                if (obj1.serverTime > obj2.serverTime) return NSOrderedDescending;
                if (obj1.messageId < obj2.messageId) return NSOrderedAscending;
                if (obj1.messageId > obj2.messageId) return NSOrderedDescending;
                return NSOrderedSame;
            }];
            strongSelf.imageMsgs = merged;

            NSUInteger displayedIndex = 0;
            for (NSUInteger index = 0; index < strongSelf.imageMsgs.count; index++) {
                if (strongSelf.imageMsgs[index].messageId == displayedMessageId) {
                    displayedIndex = index;
                    break;
                }
            }
            // 一次完成"刷新数据 + 停在原来那张"，避免先按旧下标显示别的图片再跳回。
            [browser reloadDataKeepingPhotoAtIndex:displayedIndex];
        });
    });
}

#pragma mark - MWPhotoBrowserDelegate
// 查看大图的地址：优先本地原图（自己刚发的图片在上传完成前 remoteUrl 为空），其次远程原图。
// 远程地址已是编码过的 URL 时直接使用，避免 URL() 再次百分号编码导致服务器 404。
- (NSURL *)originalImageURLForContent:(FootChatImageMessageContent *)content {
    if (content.localPath.length && [[NSFileManager defaultManager] isReadableFileAtPath:content.localPath]) {
        return [NSURL fileURLWithPath:content.localPath];
    }
    if (content.remoteUrl.length == 0) {
        return nil;
    }
    NSURL *direct = [NSURL URLWithString:content.remoteUrl];
    return direct ?: URL(content.remoteUrl);
}

- (NSUInteger)numberOfPhotosInPhotoBrowser:(MWPhotoBrowser *)photoBrowser {
    return self.imageMsgs.count;
}
//  点击图片视频的触发   视频视频
- (id <MWPhoto>)photoBrowser:(MWPhotoBrowser *)photoBrowser photoAtIndex:(NSUInteger)index {
    if (index >= self.imageMsgs.count) return nil;
    FootChatMessage *msg = self.imageMsgs[index];
    if([msg.content isKindOfClass:[FootChatImageMessageContent class]]) {
        FootChatImageMessageContent *imgCnt = (FootChatImageMessageContent *)msg.content;
        NSURL *originalURL = [self originalImageURLForContent:imgCnt];
        MWPhoto *photo = nil;
        if (originalURL) {
            photo = [MWPhoto photoWithURL:originalURL];
        } else {
            // 本地原图和远程地址都不可用（如刚发送、原图还在上传）：先显示缩略图，不显示加载失败的白色 X。
            // 注意 photoWithURL:nil 也会返回对象并显示失败图标，所以必须先判断地址。
            UIImage *thumb = imgCnt.thumbnail ?: [FootChatIMService sharedWFCIMService].defaultThumbnailImage;
            photo = [MWPhoto photoWithImage:thumb];
        }
        photo.message = msg;
        return photo;
    } else if([msg.content isKindOfClass:[FootChatVideoMessageContent class]]) {
        FootChatVideoMessageContent *videoCnt = (FootChatVideoMessageContent *)msg.content;
        MWPhoto *photo = [MWPhoto videoWithURL:URL(videoCnt.remoteUrl)];
        photo.message = msg;
        return photo;
    }
    return nil;
}

// QXQ：点开视频前的准备 ——
// 1) 找到本机视频文件：消息自带的本地路径；路径丢了（转发后服务器推回的内容把路径覆盖为空）就按地址
//    在本地媒体索引里找回，并写回消息，播放时直接用本地文件，不再走一遍异步查找。
// 2) 从本机视频取第一帧当封面：消息自带的缩略图可能没有（转发来的常见）或很小，
//    浏览器在视频出画面前显示的就是封面，没有封面就是一段黑屏。
// 只在本机已有文件时做；没下载过的视频仍用原缩略图。取帧只解码最近的关键帧，按屏幕大小，几十毫秒。
- (NSCache *)qxq_videoFirstFrameCache {
    static NSCache *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSCache new]; cache.countLimit = 20; });
    return cache;
}

- (NSURL *)qxq_localVideoURLForMessage:(FootChatMessage *)msg {
    if (![msg.content isKindOfClass:FootChatVideoMessageContent.class]) return nil;
    FootChatVideoMessageContent *video = (FootChatVideoMessageContent *)msg.content;
    NSURL *url = [self localVideoFileURL:video.localPath];
    if (url) return url;
    if (msg.conversation.type == SecretChat_Type || video.remoteUrl.length == 0) return nil;
    NSString *cached = [[FootChatMediaMessageDownloader sharedDownloader] cachedLocalPathForRemoteUrl:video.remoteUrl];
    url = [self localVideoFileURL:cached];
    if (url) {
        video.localPath = cached;
        if (msg.messageId > 0) [[FootChatIMService sharedWFCIMService] updateMessage:msg.messageId content:video];
    }
    return url;
}

// 2026-11-22 点开视频前准备封面：改为生成和聊天页完全相同的那张（本地视频第 0.5 秒、最长边 720，
// FootChatVideoCell 的同一个方法、同一个缓存），浏览器封面和聊天气泡一致。
// 原来取的是第 0 秒的关键帧、按屏幕大小，和聊天页不是同一张图。
- (void)qxq_prepareVideoFirstFrame:(FootChatMessage *)msg {
    if (msg.messageId <= 0) return;
    if (![self qxq_localVideoURLForMessage:msg]) return; // 顺带把丢失的本地路径找回来
    FootChatVideoMessageContent *video = (FootChatVideoMessageContent *)msg.content;
    if ([FootChatVideoCell qxq_needsLocalCoverForContent:video]) {
        [FootChatVideoCell qxq_generateLocalCoverForContent:video];
    }
}

- (id <MWPhoto>)photoBrowser:(MWPhotoBrowser *)photoBrowser thumbPhotoAtIndex:(NSUInteger)index {
    if (index >= self.imageMsgs.count) return nil;
    FootChatMessage *msg = self.imageMsgs[index];
    UIImage *image = nil;
    NSString *remoteUrl = @"";
    BOOL video = NO;
    if([msg.content isKindOfClass:[FootChatImageMessageContent class]]) {
        FootChatImageMessageContent *imgCnt = (FootChatImageMessageContent *)msg.content;
        image = imgCnt.thumbnail;
        remoteUrl = imgCnt.remoteUrl;
    } else if([msg.content isKindOfClass:[FootChatVideoMessageContent class]]) {
        FootChatVideoMessageContent *videoCnt = (FootChatVideoMessageContent *)msg.content;
        // 点开时已从本机视频取好的第一帧优先（和视频开播的画面一致）；
        // 2026-11-22 其次用聊天列表已加载的封面（本地截帧 / 网络封面 thumbnailUrl），和聊天页看到的一样；
        // 再没有用消息自带的缩略图（转发、多端回推的视频常常没有，左右滑过去就是黑屏）。
        // 2026-11-22 与聊天气泡用同一套来源、同一顺序：本地截帧 → 网络封面 thumbnailUrl → 内嵌缩略图。
        // 聊天页会显示的那张还不在内存里时，先用手头的顶上，后台准备好后换成同一张。
        image = [FootChatVideoCell qxq_cachedCoverForContent:videoCnt] ?: videoCnt.thumbnail;
        [self qxq_loadBrowserVideoCoverForMessage:msg photoBrowser:photoBrowser];
        remoteUrl = videoCnt.remoteUrl;
        video = YES;
    }
    MWPhoto *photo = [MWPhoto photoWithImage:image];
    //    NSLog(@"image====%@",image);
    //    MWPhoto *photo = [MWPhoto photoWithURL:URL(remoteUrl)];
    photo.isVideo = video;
    return photo;
}

// 2026-11-22 浏览器里视频页没有可用封面时，按 thumbnailUrl 异步加载（通常命中聊天列表留下的磁盘缓存），
// 加载好后按消息重新找下标（期间可能分页刷新过）通知浏览器换上封面。同一条消息只加载一次。
- (void)qxq_loadBrowserVideoCoverForMessage:(FootChatMessage *)msg photoBrowser:(MWPhotoBrowser *)photoBrowser {
    if (![msg.content isKindOfClass:FootChatVideoMessageContent.class]) return;
    FootChatVideoMessageContent *videoCnt = (FootChatVideoMessageContent *)msg.content;
    BOOL needsLocal = [FootChatVideoCell qxq_needsLocalCoverForContent:videoCnt];
    // 已有聊天页会用的那张就不用再加载：有本地文件时要本地截帧，否则要网络封面
    if (!needsLocal && ([FootChatVideoCell qxq_cachedCoverForContent:videoCnt] || videoCnt.thumbnailUrl.length == 0)) return;
    static NSMutableSet<NSNumber *> *loading;
    if (!loading) loading = [NSMutableSet set];
    NSNumber *key = @(msg.messageId);
    if ([loading containsObject:key]) return;
    [loading addObject:key];
    long messageId = msg.messageId;
    __weak typeof(self) ws = self;
    __weak MWPhotoBrowser *weakBrowser = photoBrowser;
    void (^done)(UIImage *) = ^(UIImage *image) {
        [loading removeObject:key];
        typeof(self) ss = ws;
        MWPhotoBrowser *browser = weakBrowser;
        if (!image || !ss || !browser) return;
        for (NSUInteger i = 0; i < ss.imageMsgs.count; i++) {
            if (ss.imageMsgs[i].messageId == messageId) {
                [browser qxqReloadThumbPhotoAtIndex:i];
                break;
            }
        }
    };
    if (needsLocal) {
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            UIImage *image = [FootChatVideoCell qxq_generateLocalCoverForContent:videoCnt];
            dispatch_async(dispatch_get_main_queue(), ^{ done(image); });
        });
    } else {
        [FootChatVideoCell qxq_loadCoverForContent:videoCnt completion:done];
    }
}

- (void)photoBrowser:(MWPhotoBrowser *)photoBrowser didDisplayPhotoAtIndex:(NSUInteger)index {
    NSLog(@"Did start viewing photo at index %lu", (unsigned long)index);
    if (!self.mediaPaginationEnabled || self.imageMsgs.count == 0) {
        return;
    }
    if (index <= 5) {
        [self loadMediaMessagesOlder:YES photoBrowser:photoBrowser];
    }
    if (index + 6 >= self.imageMsgs.count) {
        [self loadMediaMessagesOlder:NO photoBrowser:photoBrowser];
    }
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

//选择图片转发
- (void)photoBrowser:(MWPhotoBrowser *)photoBrowser actionButtonPressedForPhotoAtIndex:(NSUInteger)index {
    if (index >= self.imageMsgs.count) return;
    FootChatMessage *msg = self.imageMsgs[index];
    // 提示显示在浏览器上（它盖在聊天页上面）
    if (![self qxq_canForwardMessages:@[msg] inView:photoBrowser.view]) return;
    NFCNUOEYForwardVC *controller = [[NFCNUOEYForwardVC alloc] init];
    controller.message = msg;
    // 浏览器是透明 modal 弹出，直接 push 会把目标页压在浏览器下面；先 dismiss 再 push。
    UIViewController *presenter = self;
    __weak typeof(self) ws = self;
    if (photoBrowser.presentingViewController) {
        [photoBrowser dismissViewControllerAnimated:NO completion:^{
            [ws.navigationController pushViewController:controller animated:YES];
        }];
    } else {
        [presenter.navigationController pushViewController:controller animated:YES];
    }
}

// QXQ：自己发的图片/视频/文件还在上传（发送中，还没有服务器编号）时不允许转发。
// 原来会把本地文件按"聊天记录"的方式重新上传一遍再转发（文件名 .json、类型 octet-stream），
// 要等上传结束才在目标会话出现。现在直接提示，等上传完成后再转发。
// 返回 NO 表示已拦下并提示；view 为提示显示的位置。
- (BOOL)qxq_canForwardMessages:(NSArray<FootChatMessage *> *)messages inView:(UIView *)view {
    // 2026-12-03 多选里有没发出去的消息（发送失败，或非媒体的发送中）：没有服务端 uid，对方收不到原文，提示原因（与 PC 一致）。
    for (FootChatMessage *m in messages) {
        if (m.messageUid > 0 || m.direction != MessageDirection_Send) continue;
        if (m.status == Message_Status_Sending && [m.content isKindOfClass:FootChatMediaMessageContent.class]) continue; // 下面按"上传中"提示
        if (m.status != Message_Status_Sending && m.status != Message_Status_Send_Failure) continue;
        NSString *tip = _isChinese
            ? (messages.count > 1 ? @"所选消息中有未发送成功的消息，请发送成功后再转发" : @"消息未发送成功，无法转发")
            : @"Messages that failed to send can't be forwarded.";
        [(view ?: self.view) makeToast:tip duration:1.5 position:CSToastPositionCenter];
        return NO;
    }
    for (FootChatMessage *m in messages) {
        if (![m.content isKindOfClass:FootChatMediaMessageContent.class]) continue;
        if (m.direction != MessageDirection_Send) continue;
        if (m.messageUid > 0) continue;
        if (m.status != Message_Status_Sending) continue;
        NSString *zhKind = [m.content isKindOfClass:FootChatVideoMessageContent.class] ? @"视频"
                         : [m.content isKindOfClass:FootChatImageMessageContent.class] ? @"图片" : @"文件";
        NSString *enKind = [m.content isKindOfClass:FootChatVideoMessageContent.class] ? @"Video"
                         : [m.content isKindOfClass:FootChatImageMessageContent.class] ? @"Image" : @"File";
        NSString *tip = _isChinese
            ? (messages.count > 1 ? [NSString stringWithFormat:@"所选消息中有%@正在上传，请上传完成后再转发", zhKind]
                                  : [NSString stringWithFormat:@"%@上传中，请上传完成后再转发", zhKind])
            : [NSString stringWithFormat:@"%@ is uploading. Please forward after upload completes.", enKind];
        [(view ?: self.view) makeToast:tip duration:1.5 position:CSToastPositionCenter];
        return NO;
    }
    return YES;
}

// QXQ：透明 modal 弹出媒体浏览器（拖动时能看到后面的聊天页）
- (void)qxq_presentMediaBrowser:(MWPhotoBrowser *)browser {
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:browser];
    nav.modalPresentationStyle = UIModalPresentationOverFullScreen;
    nav.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    nav.view.backgroundColor = [UIColor clearColor];
    nav.navigationBar.hidden = YES;
    [self presentViewController:nav animated:YES completion:nil];
}

#pragma mark - 视频直接播放

- (NSURL *)localVideoFileURL:(NSString *)path {
    if (path.length == 0) return nil;
    NSURL *url = [path hasPrefix:@"file://"] ? [NSURL URLWithString:path] : [NSURL fileURLWithPath:path];
    return (url.path.length && [[NSFileManager defaultManager] fileExistsAtPath:url.path]) ? url : nil;
}

// 有本地文件就播本地，否则直接边下边播远程地址。长按画面弹出"保存视频 / 转发"。
- (void)playVideoMessageDirectly:(FootChatMessage *)message {
    FootChatVideoMessageContent *video = (FootChatVideoMessageContent *)message.content;
    NSURL *url = [self localVideoFileURL:video.localPath];
    // 安卓端上传的地址可能带空格、中文等未编码字符，URLWithString 会返回 nil，再按编码后的地址试一次。
    if (!url && video.remoteUrl.length) url = [NSURL URLWithString:video.remoteUrl] ?: URL(video.remoteUrl);
    if (!url) {
        [self.view makeToast:(_isChinese ? @"无法播放" : @"Unable to play") duration:1.5 position:CSToastPositionCenter];
        return;
    }
    [[FootChatIMService sharedWFCIMService] setMediaMessagePlayed:message.messageId];

    AVPlayerViewController *pvc = [[AVPlayerViewController alloc] init];
    AVPlayerItem *item = [AVPlayerItem playerItemWithURL:url];
    pvc.player = [AVPlayer playerWithPlayerItem:item];
    pvc.modalPresentationStyle = UIModalPresentationFullScreen;
    self.videoFallbackTried = url.isFileURL; // 本地文件播放失败不再下载重试
    [self observeVideoPlayerItem:item];
    UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(onVideoPlayerLongPress:)];
    lp.cancelsTouchesInView = NO; // 不影响系统播放控件的点击
    [pvc.view addGestureRecognizer:lp];
    self.playingVideoMessage = message;
    self.videoPlayerVC = pvc;
    // 从当前最上层页面弹出：聊天页本身，或在其上打开的聊天记录（合并转发）详情页
    UIViewController *presenter = self.navigationController.topViewController ?: self;
    while (presenter.presentedViewController) presenter = presenter.presentedViewController;
    [presenter presentViewController:pvc animated:YES completion:^{
        [pvc.player play];
    }];
    [self addVideoPlayerActionButtons:pvc];
}

static void *kVideoItemStatusContext = &kVideoItemStatusContext;

- (void)observeVideoPlayerItem:(AVPlayerItem *)item {
    if (self.observedVideoItem == item) return;
    if (self.observedVideoItem) {
        [self.observedVideoItem removeObserver:self forKeyPath:@"status" context:kVideoItemStatusContext];
    }
    self.observedVideoItem = item;
    [item addObserver:self forKeyPath:@"status" options:NSKeyValueObservingOptionNew context:kVideoItemStatusContext];
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context != kVideoItemStatusContext) {
        [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
        return;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        AVPlayerItem *item = object;
        if (item != self.observedVideoItem || item.status != AVPlayerItemStatusFailed) return;
#if DEBUG
        // 只打印错误码，不打印地址和内容。
        NSError *underlying = item.error.userInfo[NSUnderlyingErrorKey];
        NSLog(@"[Video play] failed domain=%@ code=%ld underlying=%@/%ld", item.error.domain, (long)item.error.code, underlying.domain, (long)underlying.code);
#endif
        [self playVideoFallbackAfterStreamFailed];
    });
}

// 边下边播失败（常见于安卓上传的 MP4：moov 在文件尾、服务端不支持 Range 或 Content-Type 不对），
// 先完整下载到本地再播放；本地文件 AVPlayer 能直接读取，不依赖服务端流式支持。
- (void)playVideoFallbackAfterStreamFailed {
    AVPlayerViewController *pvc = self.videoPlayerVC;
    FootChatMessage *message = self.playingVideoMessage;
    BOOL zh = _isChinese;
    if (!pvc || !message) return;
    if (self.videoFallbackTried) {
        [pvc.view makeToast:(zh ? @"该视频格式不支持播放" : @"This video format is not supported") duration:2.0 position:CSToastPositionCenter];
        return;
    }
    self.videoFallbackTried = YES;
    [SVProgressHUD showWithStatus:(zh ? @"正在加载…" : @"Loading…")];
    __weak typeof(self) ws = self;
    BOOL started = [[FootChatMediaMessageDownloader sharedDownloader] tryDownload:message success:^(long long messageUid, NSString *localPath) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [SVProgressHUD dismiss];
            NSURL *fileURL = [ws localVideoFileURL:localPath];
            // 用户已关闭播放器或换了另一个视频，不再替换。
            if (!fileURL || ws.playingVideoMessage != message || !ws.videoPlayerVC.presentingViewController) return;
            AVPlayerItem *localItem = [AVPlayerItem playerItemWithURL:fileURL];
            [ws observeVideoPlayerItem:localItem];
            [ws.videoPlayerVC.player replaceCurrentItemWithPlayerItem:localItem];
            [ws.videoPlayerVC.player play];
        });
    } error:^(long long messageUid, int error_code) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [SVProgressHUD dismiss];
            [ws.videoPlayerVC.view makeToast:(zh ? @"视频加载失败" : @"Failed to load video") duration:2.0 position:CSToastPositionCenter];
        });
    }];
    if (!started) {
        [SVProgressHUD dismiss];
        [pvc.view makeToast:(zh ? @"无法播放" : @"Unable to play") duration:2.0 position:CSToastPositionCenter];
    }
}

// 播放器右侧常驻"保存""转发"两个图标按钮（长按画面的菜单也保留）。
// 放在右侧垂直居中，避开系统播放器顶部的关闭/音量按钮和底部的进度条。
- (void)addVideoPlayerActionButtons:(AVPlayerViewController *)pvc {
    UIStackView *stack = [[UIStackView alloc] init];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 16;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    NSArray *items = @[@[@"square.and.arrow.down", (_isChinese ? @"保存视频" : @"Save video"), NSStringFromSelector(@selector(onVideoSaveButton))],
                       @[@"arrowshape.turn.up.right", LLLLLL(@"Forwarding"), NSStringFromSelector(@selector(onVideoForwardButton))]];
    for (NSArray *item in items) {
        UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:20 weight:UIImageSymbolWeightMedium];
        [btn setImage:[UIImage systemImageNamed:item[0] withConfiguration:cfg] forState:UIControlStateNormal];
        btn.tintColor = UIColor.whiteColor;
        btn.backgroundColor = [UIColor colorWithWhite:0 alpha:0.45];
        btn.layer.cornerRadius = 22;
        btn.accessibilityLabel = item[1];
        [btn addTarget:self action:NSSelectorFromString(item[2]) forControlEvents:UIControlEventTouchUpInside];
        [btn.widthAnchor constraintEqualToConstant:44].active = YES;
        [btn.heightAnchor constraintEqualToConstant:44].active = YES;
        [stack addArrangedSubview:btn];
    }
    [pvc.view addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.trailingAnchor constraintEqualToAnchor:pvc.view.safeAreaLayoutGuide.trailingAnchor constant:-16],
        [stack.centerYAnchor constraintEqualToAnchor:pvc.view.centerYAnchor],
    ]];
    self.videoActionButtons = stack;

    // 系统播放器没有公开"控制栏显示/隐藏"的回调，这里按相同规则自己同步：
    // 点画面切换显示；播放中 3 秒无操作自动隐藏；暂停时一直显示。
    self.videoTapDelegate = [[QXQSimultaneousTapDelegate alloc] init];
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onVideoPlayerTap)];
    tap.cancelsTouchesInView = NO;
    tap.delegate = self.videoTapDelegate;
    [pvc.view addGestureRecognizer:tap];

    __weak typeof(self) ws = self;
    [self removeVideoRateObserver];
    // 用周期回调观察播放/暂停：暂停时显示按钮，开始播放后按计时自动隐藏。
    __block float lastRate = -1;
    self.videoRateObserverPlayer = pvc.player;
    self.videoRateObserver = [pvc.player addPeriodicTimeObserverForInterval:CMTimeMake(1, 4) queue:dispatch_get_main_queue() usingBlock:^(CMTime time) {
        float rate = ws.videoPlayerVC.player.rate;
        if (rate == lastRate) return;
        lastRate = rate;
        if (rate == 0) [ws setVideoActionButtonsVisible:YES autoHide:NO];
        else [ws setVideoActionButtonsVisible:YES autoHide:YES];
    }];
    [self setVideoActionButtonsVisible:YES autoHide:YES];
}

- (void)stopObservingVideoPlayer {
    [self observeVideoPlayerItem:nil];
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(hideVideoActionButtonsIfPlaying) object:nil];
    [self removeVideoRateObserver];
}

// 从添加时的那个 player 移除。上一个播放器页还没走完关闭流程就打开下一个视频时，
// videoPlayerVC 已经指向新播放器，用它移除会抛 "added by a different instance of AVPlayer"。
- (void)removeVideoRateObserver {
    if (self.videoRateObserver && self.videoRateObserverPlayer) {
        [self.videoRateObserverPlayer removeTimeObserver:self.videoRateObserver];
    }
    self.videoRateObserver = nil;
    self.videoRateObserverPlayer = nil;
}

- (void)onVideoPlayerTap {
    BOOL showing = self.videoActionButtons.alpha > 0.5;
    BOOL playing = self.videoPlayerVC.player.rate != 0;
    [self setVideoActionButtonsVisible:!showing autoHide:playing];
}

- (void)hideVideoActionButtonsIfPlaying {
    if (self.videoPlayerVC.player.rate != 0) [self setVideoActionButtonsVisible:NO autoHide:NO];
}

- (void)setVideoActionButtonsVisible:(BOOL)visible autoHide:(BOOL)autoHide {
    UIView *buttons = self.videoActionButtons;
    if (!buttons) return;
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(hideVideoActionButtonsIfPlaying) object:nil];
    [UIView animateWithDuration:0.25 animations:^{ buttons.alpha = visible ? 1 : 0; }];
    buttons.userInteractionEnabled = visible;
    if (visible && autoHide) [self performSelector:@selector(hideVideoActionButtonsIfPlaying) withObject:nil afterDelay:3.0];
}

- (void)onVideoSaveButton {
    [self setVideoActionButtonsVisible:YES autoHide:YES];
    if (self.playingVideoMessage) [self saveVideoMessageToAlbum:self.playingVideoMessage];
}

- (void)onVideoForwardButton {
    [self forwardPlayingVideo];
}

// 关闭播放器后在聊天页打开转发（与原来浏览器里"转发"的页面相同）。
- (void)forwardPlayingVideo {
    AVPlayerViewController *pvc = self.videoPlayerVC;
    FootChatMessage *message = self.playingVideoMessage;
    if (!pvc || !message) return;
    if (![self qxq_canForwardMessages:@[message] inView:pvc.view]) return;
    __weak typeof(self) ws = self;
    [pvc.player pause];
    [self stopObservingVideoPlayer];
    [pvc dismissViewControllerAnimated:YES completion:^{
        NFCNUOEYForwardVC *controller = [[NFCNUOEYForwardVC alloc] init];
        controller.message = message;
        [ws.navigationController pushViewController:controller animated:YES];
    }];
}

- (void)onVideoPlayerLongPress:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan) return;
    AVPlayerViewController *pvc = self.videoPlayerVC;
    FootChatMessage *message = self.playingVideoMessage;
    if (!pvc || !message || pvc.presentedViewController) return;

    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:nil message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) ws = self;
    [sheet addAction:[UIAlertAction actionWithTitle:(_isChinese ? @"保存视频" : @"Save video") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [ws saveVideoMessageToAlbum:message];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:LLLLLL(@"Forwarding") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [ws forwardPlayingVideo];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:LLLLLL(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = pvc.view;
    sheet.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(pvc.view.bounds), CGRectGetMidY(pvc.view.bounds), 1, 1);
    [pvc presentViewController:sheet animated:YES completion:nil];
}

// 保存到相册：本地有文件直接存；没有则先下载到本地再存（相册只能导入本地文件）。
- (void)saveVideoMessageToAlbum:(FootChatMessage *)message {
    BOOL zh = _isChinese;
    void (^saveFile)(NSURL *) = ^(NSURL *fileURL) {
        [PHPhotoLibrary requestAuthorizationForAccessLevel:PHAccessLevelAddOnly handler:^(PHAuthorizationStatus status) {
            if (status != PHAuthorizationStatusAuthorized && status != PHAuthorizationStatusLimited) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    [SVProgressHUD showErrorWithStatus:(zh ? @"没有相册权限，请在系统设置中允许" : @"No photo library access")];
                    [SVProgressHUD dismissWithDelay:1.5];
                });
                return;
            }
            [[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{
                [PHAssetChangeRequest creationRequestForAssetFromVideoAtFileURL:fileURL];
            } completionHandler:^(BOOL success, NSError *error) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (success) [SVProgressHUD showSuccessWithStatus:(zh ? @"视频已保存" : @"Video saved")];
                    else [SVProgressHUD showErrorWithStatus:(zh ? @"保存失败" : @"Save failed")];
                    [SVProgressHUD dismissWithDelay:1.0];
                });
            }];
        }];
    };
    FootChatVideoMessageContent *video = (FootChatVideoMessageContent *)message.content;
    NSURL *local = [self localVideoFileURL:video.localPath];
    if (local) { saveFile(local); return; }

    [SVProgressHUD showWithStatus:(zh ? @"正在下载…" : @"Downloading…")];
    __weak typeof(self) ws = self;
    BOOL started = [[FootChatMediaMessageDownloader sharedDownloader] tryDownload:message success:^(long long messageUid, NSString *localPath) {
        dispatch_async(dispatch_get_main_queue(), ^{
            NSURL *downloaded = [ws localVideoFileURL:localPath];
            if (downloaded) {
                [SVProgressHUD dismiss];
                saveFile(downloaded);
            } else {
                [SVProgressHUD showErrorWithStatus:(zh ? @"保存失败" : @"Save failed")];
                [SVProgressHUD dismissWithDelay:1.0];
            }
        });
    } error:^(long long messageUid, int error_code) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [SVProgressHUD showErrorWithStatus:(zh ? @"下载失败" : @"Download failed")];
            [SVProgressHUD dismissWithDelay:1.0];
        });
    }];
    if (!started) {
        [SVProgressHUD showErrorWithStatus:(zh ? @"无法下载" : @"Cannot download")];
        [SVProgressHUD dismissWithDelay:1.0];
    }
}

#pragma mark - 阅后即焚相关内容

- (void)setGroupExtraInfo:(GroupExtraInfo *)groupExtraInfo { // 群聊的属性
    _groupExtraInfo = groupExtraInfo;
    
    self.autoDelete = _groupExtraInfo.autoDelete;
    self.waitTime = _groupExtraInfo.waitTime;
}

- (void)single_get_option {
    // 登录前的客服会话没有正式账号，不适用普通单聊的阅后即焚设置。
    if (_conversation.type != Single_Type ||
        [_conversation.target isEqualToString:@"customer_service"]) {
        return;
    }
    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    if (userId.length == 0 || _conversation.target.length == 0) {
        return;
    }
    WS(weakself)
    [AppService.sharedAppService requestUrl:@"/single/get_option" params:@{@"current":userId, @"target":_conversation.target} success:^(NSDictionary * _Nonnull dict) {
        weakself.autoDelete = [dict[@"result"][@"autoDelete"] longLongValue];
        weakself.waitTime = [dict[@"result"][@"waitTime"] integerValue];
    } error:^(int errCode, NSString * _Nonnull message) {
        weakself.autoDelete = 0;
        weakself.waitTime = 0;
    }];
}

- (void)dealloc {
    NSLog(@"%@ - dealloc",NSStringFromClass(self.class));
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [self observeVideoPlayerItem:nil];
    //    if ([self.conversation.target isEqualToString:@"customer_service"]) {
    //    }
    if (self.autoDelete == 0 || self.waitTime == 0) {
        return;
    }
    
    //    if (self.conversation.type == Group_Type) {
    /**
     如果是我发的消息、那么就要确保有人已读、才能进行删除操作
     如果不是我发的消息，那么在进入该界面后，返回时就进行删除在规定时间范围内的消息
     */
    BOOL isRead = NO; // 是否已读
    for (NSString *key in self.readDict.allKeys) {
        long long time = [self.readDict[key] longLongValue];
        // 已读时间 >= 开启“阅后即焚”的时间 + 等待时间   意味着可以进行删除了
        if (time >= self.autoDelete + self.waitTime * 1000) {
            isRead = YES;
            break;
        }
    }
    
    BOOL isNoti = NO;
    for (NSInteger i = 0; i<self.modelList.count; i++) {
        FootChatMessageCellBase *cell = [self.collectionView cellForItemAtIndexPath:[NSIndexPath indexPathForRow:i inSection:0]];
        if (![cell isKindOfClass:FootChatMessageCell.class]) {
            continue;
        }
        FootChatMessageModel *model = self.modelList[i];
        if (model.message.direction == MessageDirection_Send) { // 如果是发送方 则需要判断该条消息是否已读
            if (((FootChatMessageCell *)cell).tzboeuUnreadButton.selected == NO || isRead == NO) { // 该条消息没有人已读
                continue;
            }
        }else {
            
        }
        long long currentTime = [NSDate.date timeIntervalSince1970] * 1000;
        if (model.message.serverTime > self.autoDelete &&
            (model.message.serverTime + self.waitTime * 1000 < currentTime)) {
            // 该消息必须是已读状态 且 消息的发送时间要在开启“阅后即焚”状态之后 并且 (发送时间➕等待时间 < 当前时间)
//            [[FootChatIMService sharedWFCIMService] deleteMessage:model.message.messageId];
            isNoti = YES;
        }
    }
    if (isNoti) {
        [[NSNotificationCenter defaultCenter] postNotificationName:kSecretMessageBurned object:nil userInfo:nil];
    }
    
    //    }
}



#pragma mark - 群公告新发布时 顶部的弹窗提示

//- (FootChatAnnouncementTopView *)announcementTopView {
//    if (!_announcementTopView) {
//        _announcementTopView = [[FootChatAnnouncementTopView alloc] init];
//    }
//    return _announcementTopView;
//}
// 新群公告推送：只处理当前群。通知对象为群 ID；为 nil（旧数据没带群 ID）时按原逻辑刷新。
- (void)onNewGroupAnnouncement:(NSNotification *)notification {
    if ([notification.object isKindOfClass:NSString.class] &&
        ![self.conversation.target isEqualToString:notification.object]) {
        return;
    }
    [self getAnnouncementInfo];
}

- (void)getAnnouncementInfo {
    WS(weakself)
    _isUpdateGroupAnnouncement = NO;
    [AppService.sharedAppService groupAnnouncementGet:_conversation.target success:^(FootChatGroupAnnouncement * announcement) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakself topMessageList];
            if (announcement == nil || announcement.text.length <= 0) {
                return;
            }
            if (weakself.groupAnnouncement != nil && [weakself.groupAnnouncement.text isEqualToString:announcement.text]) {
                return;
            }
            weakself.groupAnnouncement = announcement;
            
            NSString *timestamp = [NSUserDefaults.standardUserDefaults valueForKey:kAnnouncementTimestamp];
            NSString *currentTime = UNString(@"%ld", announcement.timestamp);
            if ([currentTime isEqualToString:timestamp]) { // 说明没有更新群公告内容
                self->_isUpdateGroupAnnouncement = NO;
            }else { // 更新了群公告、显示顶部view
//                [weakself showTopAnnouncementView];
                self->_isUpdateGroupAnnouncement = YES;
            }
        });
    } error:^(int error_code) {
        self->_isUpdateGroupAnnouncement = NO;
        [weakself topMessageList];
    }];
}

- (void)topMessageList {
    [self.topMessages removeAllObjects];
    WS(weakself)
    [AppService.sharedAppService requestUrl:@"/group/message/top/list" params:@{@"gid":_conversation.target} success:^(NSDictionary * _Nonnull dict) {
        NSArray *result = dict[@"result"];
        if (![result isKindOfClass:[NSArray class]]) result = @[]; // 2026-11-11 result 为 null 时 for-in 会崩
        NSMutableArray *mList = [NSMutableArray new];
        for (NSDictionary *dict in result) {
            if (![dict isKindOfClass:[NSDictionary class]]) continue; // 2026-11-11 元素不是字典时跳过
            // content 正常是 JSON 字符串；服务端直接给字典时直接用，给数字等其他类型时 jsonObjectFromString 内部会崩，按没有处理。
            id rawContent = dict[@"content"];
            NSString *content = [rawContent isKindOfClass:[NSString class]] ? rawContent : nil;
            // 2026-11-11 content 不是 JSON 时 jsonObjectFromString 返回字符串，不能当字典用。
            id contentObject = [rawContent isKindOfClass:[NSDictionary class]] ? rawContent : (content ? [FootChatJSONHelper jsonObjectFromString:content] : nil);
            NSDictionary *contentDic = [contentObject isKindOfClass:[NSDictionary class]] ? contentObject : nil;
            MessageTopList *ms = [[MessageTopList alloc] init];
            if (dict[@"id"]) {
                ms.id = [dict[@"id"] intValue];
            }
            if (contentDic[@"uid"]) {
                ms.messageUid = [contentDic[@"uid"] longLongValue];
            }
            ms.groupId = contentDic[@"to"];
            ms.userId = dict[@"userId"];
            ms.fromUser = contentDic[@"from"];
            MessageContent *contentM = [[MessageContent alloc] init];
            if (contentDic[@"type"]) {
                contentM.type = [contentDic[@"type"] intValue];
            }
            contentM.searchableContent = contentDic[@"message"];
            contentM.remoteMediaUrl = contentDic[@"remoteUrl"];
            ms.content = contentM;
            [mList addObject:ms];
        }
        weakself.topMessages = mList;
        [weakself reloadTopMessageView];
    }error:^(int errCode, NSString * _Nonnull message) {
        [weakself.view makeToast:message duration:1.0 position:CSToastPositionCenter];
    }];
}
- (void)reloadTopMessageView {
    NSString *timestamp = [NSUserDefaults.standardUserDefaults valueForKey:kAnnouncementTimestamp];
    NSString *currentTime = UNString(@"%ld", self.groupAnnouncement.timestamp);
    if ([currentTime isEqualToString:timestamp]) { // 说明没有更新群公告内容 - 这个判断用于通知 kCancel_Group_Announcement_Top
    }else {
        if (self->_isUpdateGroupAnnouncement) { // 将更新的群公告插入第一条消息
            MessageTopList *announcementTopList = MessageTopList.new;

            MessageContent *content = MessageContent.new;
            content.type = 2000;
            content.searchableContent = self.groupAnnouncement.text;
            announcementTopList.content = content;
            
            if (self.topMessages.count <= 0) {
                [self.topMessages addObject:announcementTopList];
            }else {
                if (self.topMessages.firstObject.content.type == 2000) {
                    [self.topMessages replaceObjectAtIndex:0 withObject:announcementTopList];
                }else {
                    [self.topMessages insertObject:announcementTopList atIndex:0];
                }
            }
        }else {
        }
    }
    
    if (self.topMessages.count <= 0) {
        self.topMsgIsHidden = YES;
    }else {
        self.topMsgIsHidden = NO;
        [self.topMessageView reloadView:self.topMessages];
    }
}
#pragma mark - 对文本、文件、群公告长按置顶/取消置顶 ------------ 点击事件

- (void)performPinned:(UIMenuItem *)sender {
    FootChatMessage *message = self.cell4Menu.model.message;
    
    NSInteger topId = -1; // id > 0 说明已经置顶了，取消置顶操作
    for (MessageTopList *topList in self.topMessages) {
        if (topList.messageUid == message.messageUid) {
            topId = topList.id;
            break;
        }
    }
    
    __block MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:self.view animated:YES];
    [hud showAnimated:YES];

    WS(weakself)
    if (topId == -1) { // 消息置顶
        [AppService.sharedAppService requestUrl:@"/group/message/top" params:@{@"groupId":_conversation.target, @"messageUid":@(message.messageUid)} success:^(NSDictionary * _Nonnull dict) {
            [hud hideAnimated:YES];
            [weakself topMessageList];
        }error:^(int errCode, NSString * _Nonnull message) {
            [hud hideAnimated:YES];
            [weakself.view makeToast:message duration:1.0 position:CSToastPositionCenter];
        }];
    }else { // 已经置顶了，那就做“取消置顶操作”、
        [AppService.sharedAppService requestUrl:@"/group/message/top/delete" params:@{@"id":@(topId)} success:^(NSDictionary * _Nonnull dict) {
            [hud hideAnimated:YES];
            [weakself topMessageList];
        }error:^(int errCode, NSString * _Nonnull message) {
            [hud hideAnimated:YES];
            [weakself.view makeToast:message duration:1.0 position:CSToastPositionCenter];
        }];
    }
}

#pragma mark - 对文本、文件、群公告长按置顶/取消置顶 ------------ View

- (FootChatTopMessageView *)topMessageView {
    if (!_topMessageView) {
        _topMessageView = [[FootChatTopMessageView alloc] init];
        [_backgroundView addSubview:_topMessageView];
        [_topMessageView addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(clickTopMessage)]];
        [_topMessageView.yzdoajRemoveBtn addTarget:self action:@selector(yzdoajRemove:) forControlEvents:UIControlEventTouchUpInside];
    }return _topMessageView;
}

- (void)clickTopMessage {
    if (self.topMessages.count <= 0) {
        return;
    }
    if (self.topMessages.count == 1) { // 有且只有1个置顶消息、并且是更新群公告消息
        if (self.topMessageView.yzdoajRemoveBtn.selected) {
            self.topMessageView.yzdoajRemoveBtn.selected = NO;
            self.topMessageView.yzdoajRemoveBtn.backgroundColor = UIColor.clearColor;
            return;
        }
        if (self.topMessages.firstObject.content.type == 2000) { // 群公告消息更新的一个弹窗
            [self enterGroupAnnouncement:NO];
            //点击群公告时不消失
            //            [self.topMessages removeAllObjects];
            //            self.topMsgIsHidden = YES;
            //            [NSUserDefaults.standardUserDefaults setValue:UNString(@"%ld", _groupAnnouncement.timestamp) forKey:kAnnouncementTimestamp];
        }else {
            [self dealData:self.topMessages.firstObject];
        }
        return;
    }
    FootChatAllTopMessagePopupView *popupView = [[FootChatAllTopMessagePopupView alloc] init];
    WS(weakself)
    [popupView setClickBlock:^(NSInteger type) {
        if (type == 2000) {
            [weakself enterGroupAnnouncement:NO];
        }else {
            [weakself dealData:self.topMessages[type]];
        }
    }];
    [popupView setGonggaoDelBlock:^(NSInteger tag) {
        [NSUserDefaults.standardUserDefaults setValue:UNString(@"%ld", _groupAnnouncement.timestamp) forKey:kAnnouncementTimestamp];
        [self topMessageList];
    }];
    [popupView showWithResult:self.topMessages];
}
- (void)dealData:(MessageTopList *)topList {
    /** content.type
     * 1  文本消息
     * 5  文件消息
     * 1001  公告消息
     */
    if (topList.content.type == 1001) { // 1001  公告消息
        [self enterGroupAnnouncement:NO];
    }else if (topList.content.type == 1) { // 1  文本消息
        UIView *textContainer = [[UIView alloc] initWithFrame:[UIScreen mainScreen].bounds];
        textContainer.backgroundColor = self.view.backgroundColor;
        
        UITextView *textView = [[UITextView alloc] initWithFrame:CGRectMake(0, [FootChatUIKitUtilities wf_navigationFullHeight], [UIScreen mainScreen].bounds.size.width, [UIScreen mainScreen].bounds.size.height - [FootChatUIKitUtilities wf_navigationFullHeight] - [FootChatUIKitUtilities wf_safeDistanceBottom])];
        textView.text = topList.content.searchableContent;
        textView.textAlignment = NSTextAlignmentCenter;
        textView.font = PINGFANG_M(26);
        textView.editable = NO;
        textView.backgroundColor = self.view.backgroundColor;
        
        [textContainer addSubview:textView];
        [textView addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(didTapTextMessageDetailView:)]];
        [[UIApplication sharedApplication].keyWindow addSubview:textContainer];
    }else if (topList.content.type == 5) { // 5  文件消息
        if (topList.messageUid == 0) {
            return;
        }
        __weak typeof(self)ws = self;
        [[FootChatIMService sharedWFCIMService] getAuthorizedMediaUrl:topList.messageUid mediaType:Media_Type_FILE mediaPath:topList.content.remoteMediaUrl success:^(NSString *authorizedUrl, NSString *backupUrl) {
            FootChatBrowserVC *bvc = [[FootChatBrowserVC alloc] init];
            bvc.url = authorizedUrl;
            [ws.navigationController pushViewController:bvc animated:YES];
        } error:^(int error_code) {
            FootChatBrowserVC *bvc = [[FootChatBrowserVC alloc] init];
            bvc.url = topList.content.remoteMediaUrl;
            [ws.navigationController pushViewController:bvc animated:YES];
        }];
    } else if (topList.content.type == 3) {
        //图片
        FootChatTopMessageDetailVC *vc = [[FootChatTopMessageDetailVC alloc] init];
        vc.topList = topList;
        [self.navigationController pushViewController:vc animated:YES];
    } else if (topList.content.type == 6) {
        //视频
        // 点击视频触发的地方  视频视频
        self.mediaPaginationEnabled = NO;
        self.mediaLoadGeneration += 1;
        self.imageMsgs = [[FootChatIMService sharedWFCIMService] getMessages:self.conversation contentTypes:@[@(MESSAGE_CONTENT_TYPE_IMAGE), @(MESSAGE_CONTENT_TYPE_VIDEO)] from:0 count:100 withUser:self.privateChatUser];
        self.imageMsgs = [self.imageMsgs sortedArrayUsingComparator:^NSComparisonResult(FootChatMessage  * obj1, FootChatMessage  * obj2) {
            if (obj1.serverTime < obj2.serverTime) return NSOrderedAscending;
            if (obj1.serverTime > obj2.serverTime) return NSOrderedDescending;
            if (obj1.messageId < obj2.messageId) return NSOrderedAscending;
            if (obj1.messageId > obj2.messageId) return NSOrderedDescending;
            return NSOrderedSame;
        }];
        
        int i;
        for (i = 0; i < self.imageMsgs.count; i++) {
            if ([self.imageMsgs objectAtIndex:i].messageUid == topList.messageUid) {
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
        browser.autoPlayOnAppear = YES;
        //            typeof(self) ws = self;
        [browser setScanResult:^(NSString *strScanned) {
            [gQrCodeDelegate handleUrl:strScanned withNav:self.navigationController];
        }];
        [browser setCurrentPhotoIndex:i];
        [self qxq_presentMediaBrowser:browser];
    }
}

- (void)enterGroupAnnouncement:(BOOL)isCanHidden { // 多个置顶数据，且点击的是新发布的群公告 isCanHidden 为 YES
    FootChatGroupAnnouncementVC *vc = [[FootChatGroupAnnouncementVC alloc] init];
    vc.isCanPost = NO;
    vc.announcement = _groupAnnouncement;
    if ([_targetGroup.owner isEqualToString:_groupAnnouncement.author]) {
        vc.type = Member_Type_Owner;
    }
    if ([self isGroupManager:_groupAnnouncement.author]) {
        vc.type = Member_Type_Manager;
    }
    [self.navigationController pushViewController:vc animated:YES];
    
    if (isCanHidden) {
        [NSUserDefaults.standardUserDefaults setValue:UNString(@"%ld", _groupAnnouncement.timestamp) forKey:kAnnouncementTimestamp];
        [self topMessageList];
    }
}

// 该删除方法，仅仅当topMessages.count = 1 时才会执行
- (void)yzdoajRemove:(UIButton *)sender {
    MessageTopList *topList = self.topMessages.firstObject;
    //公告
    if (topList.content.type == 2000) {
        [NSUserDefaults.standardUserDefaults setValue:UNString(@"%ld", _groupAnnouncement.timestamp) forKey:kAnnouncementTimestamp];
        [self topMessageList];
        return;
    }
    if (sender.selected) {
        if (self.topMessages.count <= 0) {
            return;
        }
        WS(weakself)
        [AppService.sharedAppService requestUrl:@"/group/message/top/delete" params:@{@"id":@(self.topMessages.firstObject.id)} success:^(NSDictionary * _Nonnull dict) {
            [weakself topMessageList];
        }error:^(int errCode, NSString * _Nonnull message) {
        }];
        return;
    }
    sender.selected = YES;
    sender.backgroundColor = UIColor.whiteColor;
    sender.layer.cornerRadius = 6.0;
}


- (void)setTopMsgIsHidden:(BOOL)topMsgIsHidden {
    if (self.topMessageView.isHidden == topMsgIsHidden) {
        return;
    }
    _topMsgIsHidden = topMsgIsHidden;
    
    self.topMessageView.hidden = topMsgIsHidden;
    if (topMsgIsHidden) { // 隐藏
        CGRect collectionViewFrame = self.collectionView.frame;
        collectionViewFrame.origin.y = 0.0;
        collectionViewFrame.size.height = self.backgroundView.bounds.size.height - CHAT_INPUT_BAR_HEIGHT;
        self.collectionView.frame = collectionViewFrame;
    }else {
        CGRect collectionViewFrame = self.collectionView.frame;
        collectionViewFrame.origin.y = 60.0;
        collectionViewFrame.size.height = self.backgroundView.bounds.size.height - CHAT_INPUT_BAR_HEIGHT - 60.0;
        self.collectionView.frame = collectionViewFrame;
    }
//    [self scrollToBottom:YES];
}


- (NSMutableArray<MessageTopList *> *)topMessages {
    if (!_topMessages) {
        _topMessages = NSMutableArray.new;
    }return _topMessages;
}

@end
