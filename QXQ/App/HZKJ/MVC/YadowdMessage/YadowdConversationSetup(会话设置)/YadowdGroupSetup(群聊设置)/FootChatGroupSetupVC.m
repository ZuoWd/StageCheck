//
//  FootChatGroupSetupVC.m
//  WUHOIBDK
//
//  Created by Ruby on 12/11/23.
//  Copyright © 2023 WildFireChat. All rights reserved.
//

#import "FootChatGroupSetupVC.h"
#import <WFChatClient/FootChatSocketService.h>
#import "FootChatGroupStore.h"
#import "FootChatGroupIconCVCell.h"

#import "FootChatGroupAnnouncementVC.h"
#import "FootChatGroupManagerVC.h"
#import "FootChatTextModifyVC.h"
#import "FootChatContactsVC.h"
#import "FootChatMemberInfoVC.h"
#import "FootChatGroupIconVC.h"
#import "FootChatComplaintVC.h"
#import "FootChatFriendInfoVC.h"
#import "FootChatConversationSearchVC.h"
#import "FootChatGroupMemberVC.h"

@interface FootChatGroupSetupVC ()<UICollectionViewDelegate, UICollectionViewDataSource>
{
    BOOL _isChinese;
}
@property (weak, nonatomic) IBOutlet UIScrollView *scrollView;

@property (weak, nonatomic) IBOutlet NSLayoutConstraint *groupMemberCollectionViewHeight;
@property (weak, nonatomic) IBOutlet UICollectionView *groupMemberCollectionView;
@property (weak, nonatomic) IBOutlet UICollectionViewFlowLayout *groupMemberLayout;
@property (nonatomic, strong) NSMutableArray<FootChatGroupMember *> *memberList;
@property (nonatomic, assign) NSInteger memberCollectionCount;
@property (nonatomic, assign) NSInteger extraBtnNumber;

@property (weak, nonatomic) IBOutlet UILabel *grouptzboeuNameLabel;
@property (weak, nonatomic) IBOutlet UIImageView *groupIconView;
@property (weak, nonatomic) IBOutlet UILabel *groupMemberNumLabel;

@property (weak, nonatomic) IBOutlet UILabel *groupIDLabel;
@property (weak, nonatomic) IBOutlet UILabel *yzdoajGroupAnnouncementLabel;

@property (weak, nonatomic) IBOutlet UILabel *groupNicktzboeuNameLabel;

@property (weak, nonatomic) IBOutlet UISwitch *topChatSW;
@property (weak, nonatomic) IBOutlet UISwitch *noDisturbingSW;
@property (weak, nonatomic) IBOutlet UISwitch *saveBookSW;

@property (weak, nonatomic) IBOutlet UIView *groupManagerView;
@property (weak, nonatomic) IBOutlet NSLayoutConstraint *findChatHistoryTop;

@property (weak, nonatomic) IBOutlet UIView *disbandView;
@property (weak, nonatomic) IBOutlet UILabel *disbandLabel;
@property (weak, nonatomic) IBOutlet NSLayoutConstraint *disbandViewBottom;

@property (nonatomic, strong) FootChatGroupInfo *groupInfo;

@property (weak, nonatomic) IBOutlet NSLayoutConstraint *gonggaoHeight;
@property (weak, nonatomic) IBOutlet UIView *gonggaoView;

@property (weak, nonatomic) IBOutlet NSLayoutConstraint *groupIdHeight;
@property (weak, nonatomic) IBOutlet NSLayoutConstraint *groupCodeHeight;


@property (weak, nonatomic) IBOutlet UILabel *groupMemberL;
@property (weak, nonatomic) IBOutlet UILabel *groupIdL;
@property (weak, nonatomic) IBOutlet UILabel *groupQrL;
@property (weak, nonatomic) IBOutlet UILabel *groupAnnouncementL;
@property (weak, nonatomic) IBOutlet UILabel *groupManagerL;
@property (weak, nonatomic) IBOutlet UILabel *chatContentL;
@property (weak, nonatomic) IBOutlet UILabel *groupNicknameL;
@property (weak, nonatomic) IBOutlet UILabel *topChatL;
@property (weak, nonatomic) IBOutlet UILabel *noDisturbingL;
@property (weak, nonatomic) IBOutlet UILabel *saveBookL;
@property (weak, nonatomic) IBOutlet UILabel *complaintL;

@property (weak, nonatomic) IBOutlet UILabel *clearChatL;
@property (weak, nonatomic) IBOutlet UILabel *deleteExitL;
@property (weak, nonatomic) IBOutlet UILabel *disbandL;

@property (weak, nonatomic) IBOutlet UILabel *chatsaveInfoL;
@property (weak, nonatomic) IBOutlet UILabel *saveDayL;
@property (weak, nonatomic) IBOutlet UILabel *chatsaveL;
@property (nonatomic, strong) id memberUpdatedObserver;
@end

@implementation FootChatGroupSetupVC {
    // 本页已向服务器取过一次群信息。之后从二级页面（群成员、公告、二维码、管理等）返回只读本地库，
    // 群信息变动由 kGroupInfoUpdated / 推送通知刷新本地库后再显示。
    BOOL _didFetchGroupInfoFromServer;
    // 当前宫格里实际显示的头像（最多 3 排）对应的签名，没变就不 reloadData。
    NSString *_shownMemberGridSignature;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    
    [self refreshUI];
    [self refreshGroupDataFromServer];
    
    [NSNotificationCenter.defaultCenter removeObserver:self name:kGroup_Announcement_Update object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(groupAnnouncementUpdate:) name:kGroup_Announcement_Update object:nil];
}

// 成员宫格最多显示 3 排（15 格，含 +/- 按钮）。只有这几格里的成员（顺序、ID、身份、群昵称）或按钮数变了才重刷宫格；
// 大量新人进群时，后面的人本来就看不到，只更新"共 N 人"。原来每次成员变化都整格 reloadData，进群多时连续刷新、卡顿。
- (void)reloadMemberGridIfVisibleChanged {
    [self setupMemberCollectionView];
    NSInteger visibleMembers = MAX(0, self.memberCollectionCount - self.extraBtnNumber);
    NSMutableString *sig = [NSMutableString stringWithFormat:@"%ld|%ld;", (long)self.memberCollectionCount, (long)self.extraBtnNumber];
    for (NSInteger i = 0; i < visibleMembers && i < (NSInteger)self.memberList.count; i++) {
        FootChatGroupMember *m = self.memberList[i];
        [sig appendFormat:@"%@|%d|%@;", m.memberId ?: @"", (int)m.type, m.alias ?: @""];
    }
    if (![sig isEqualToString:_shownMemberGridSignature]) {
#if DEBUG
        // 只记录数量，用来确认宫格为何刷新。
        NSLog(@"[Member grid] reload first=%d members=%lu cells=%ld", _shownMemberGridSignature == nil,
              (unsigned long)self.memberList.count, (long)self.memberCollectionCount);
#endif
        _shownMemberGridSignature = [sig copy];
        [self.groupMemberCollectionView reloadData];
    }
    [self updateMemberCountLabel];
}

- (void)updateMemberCountLabel {
    _groupMemberNumLabel.text = _isChinese ? UNString(@"共%ld人", _memberList.count) : UNString(@"%ld people", _memberList.count);
}

- (void)refreshMembersAfterMemberUpdated {
    __weak typeof(self)ws = self;
    NSString *groupId = self.conversation.target;
    if (groupId.length == 0) return;
    // 2026-11-16 原来每条 kGroupMemberUpdated 通知都调 /group/members 和 /group/query（大群各几 MB），
    // 现在改为只从本地数据库读。本页第一次打开会走 refreshGroupDataFromServer 拉一次群信息。
    NSArray<FootChatGroupMember *> *members = [[FootChatGroupStore sharedManager] getGroupMembers:groupId];
    ws.memberList = [[ws sortedGroupMembers:[NSMutableArray arrayWithArray:members]] mutableCopy];
    [ws reloadMemberGridIfVisibleChanged];
    FootChatGroupInfo *info = [[FootChatGroupStore sharedManager] getGroupInfoFromDB:groupId];
    if (info) {
        ws.groupInfo = info;
        [ws initUiData];
    }
}

- (void)refreshGroupDataFromServer {
    __weak typeof(self)ws = self;
    [[FootChatGroupService shared] getCachedGroupMembers:self.conversation.target
                                           success:^(NSArray<FootChatGroupMember *> * _Nonnull members) {
        ws.memberList = [[ws sortedGroupMembers:members] mutableCopy];
        [ws reloadMemberGridIfVisibleChanged];
        [ws initUiData];
    } error:^(int code, NSString * _Nonnull msg) {
    }];

    // 群信息只在本页第一次显示时请求一次。原来每次 viewWillAppear 都请求 /group/query，
    // 从任何二级页面返回都会多一次；refreshUI 已从本地库读出最新群信息。
    if (_didFetchGroupInfoFromServer) {
        return;
    }
    _didFetchGroupInfoFromServer = YES;
    [[FootChatGroupService shared] getGroupInfo:self.conversation.target
                                        success:^(FootChatGroupInfo * _Nonnull groupInfo) {
        ws.groupInfo = groupInfo;
        [ws reloadMemberGridIfVisibleChanged];
        [ws initUiData];
    } error:^(int code, NSString * _Nonnull msg) {
    }];
}

- (void)refreshMembersAfterInvitingUserIds:(NSArray<NSString *> *)userIds
                                   attempt:(NSUInteger)attempt {
    // 邀请接口成功仅表示请求已受理，群成员列表可能稍后才完成更新。
    // 首次稍作延迟，再进行有限次数确认，避免把旧的成员快照固定在页面上。
    NSTimeInterval delay = attempt == 0 ? 0.6 : 1.0;
    __weak typeof(self)ws = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        __strong typeof(ws) self = ws;
        if (!self) {
            return;
        }
        // 2026-11-16 本端刚邀请完，需要真正重拉一次来确认新成员已入群，先清掉本会话快照标记。
        [[FootChatGroupService shared] markGroupMembersSnapshotStale:self.conversation.target];
        [[FootChatGroupService shared] getGroupMembers:self.conversation.target
                                           forceUpdate:YES
                                               success:^(NSArray<FootChatGroupMember *> * _Nonnull members) {
            NSArray<FootChatGroupMember *> *validMembers = [self sortedGroupMembers:members];
            self.memberList = [validMembers mutableCopy];
            [self reloadMemberGridIfVisibleChanged];
            [self initUiData];

            NSMutableSet<NSString *> *currentMemberIds = [NSMutableSet set];
            for (FootChatGroupMember *member in validMembers) {
                if (member.memberId.length > 0) {
                    [currentMemberIds addObject:member.memberId];
                }
            }
            BOOL allInvitedUsersJoined = YES;
            for (NSString *userId in userIds) {
                if (![currentMemberIds containsObject:userId]) {
                    allInvitedUsersJoined = NO;
                    break;
                }
            }
            if (!allInvitedUsersJoined && attempt < 3) {
                [self refreshMembersAfterInvitingUserIds:userIds attempt:attempt + 1];
            }
        } error:^(int code, NSString * _Nonnull msg) {
            if (attempt < 3) {
                [self refreshMembersAfterInvitingUserIds:userIds attempt:attempt + 1];
            }
        }];
    });
}

- (void)refreshUI {
    _groupInfo = [[FootChatGroupStore sharedManager] getGroupInfoFromDB:_conversation.target];
//    NSLog(@"groupInfo====%@",_groupInfo.mj_JSONObject);
    
    [_memberList removeAllObjects];
    NSArray *datas = [[FootChatGroupStore sharedManager] getGroupMembers:_conversation.target];
    [_memberList addObjectsFromArray:[self sortedGroupMembers:datas]];

    [self reloadMemberGridIfVisibleChanged];
    
    [self initUiData];
}
- (void)groupAnnouncementUpdate:(NSNotification *)noti {
    _groupAnnouncement = noti.object;
    _yzdoajGroupAnnouncementLabel.text = _groupAnnouncement.text;
    [self updateAnnouncementHeight];
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.title = LLLLLL(@"ConversationDetail");
    _isChinese = [CommonHelper.main isChinese];
    
    _groupIconView.layer.cornerRadius = 20.0;
    _yzdoajGroupAnnouncementLabel.text = @"";
    [self updateAnnouncementHeight];
    
    _memberList = NSMutableArray.new;
    _groupMemberLayout.sectionInset = UIEdgeInsetsMake(0.0, 10.0, 0.0, 10.0);
    _groupMemberLayout.itemSize = CGSizeMake((WIDTH - 20.0)/5.0, 85.0);
    _groupMemberLayout.minimumInteritemSpacing = 0.0;
    _groupMemberLayout.minimumLineSpacing = 0.0;
    _groupMemberCollectionView.delegate = self;
    _groupMemberCollectionView.dataSource = self;
    [_groupMemberCollectionView registerNib:[UINib nibWithNibName:@"FootChatGroupIconCVCell" bundle:nil] forCellWithReuseIdentifier:@"FootChatGroupIconCVCell"];
    
//    [[FootChatIMService sharedWFCIMService] getGroupInfo:_conversation.target refresh:YES];
    __weak typeof(self)ws = self;
    self.memberUpdatedObserver = [[NSNotificationCenter defaultCenter] addObserverForName:kGroupMemberUpdated object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification * _Nonnull note) {
        if ([ws.conversation.target isEqualToString:note.object]) {
            // 大量新人进群会连续推送成员变更，0.5 秒内合并为一次（原来每条都拉成员 + 请求群信息 + 刷新）。
            [NSObject cancelPreviousPerformRequestsWithTarget:ws selector:@selector(refreshMembersAfterMemberUpdated) object:nil];
            [ws performSelector:@selector(refreshMembersAfterMemberUpdated) withObject:nil afterDelay:0.5];
        }
    }];

    _yzdoajGroupAnnouncementLabel.text = _groupAnnouncement.text;
    [self updateAnnouncementHeight];
    // 聊天页已经取过公告并传进来（groupAnnouncement），这里只在没传时请求一次。
    // 原来是随机 1/3 概率重复请求；公告变更另有 kGroup_Announcement_Update 通知刷新。
    if (!_groupAnnouncement) {
        [AppService.sharedAppService groupAnnouncementGet:_conversation.target success:^(FootChatGroupAnnouncement * announcement) {
            dispatch_async(dispatch_get_main_queue(), ^{
                ws.groupAnnouncement = announcement;
                ws.yzdoajGroupAnnouncementLabel.text = announcement.text;
            });
        } error:^(int error_code) {
        }];
    }
    
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(refreshUI) name:@"GroupInfoDidChange" object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onReceiveMessages:) name:kReceiveMessages object:nil];
    
    if (_isChinese) {
    }else {
        _groupMemberL.text = @"Members";
        _groupIdL.text = @"Group ID";
        _groupQrL.text = @"Group QR code";
        _groupAnnouncementL.text = @"Announcement";
        _groupManagerL.text = @"Group management";
        _chatContentL.text = @"Find chat content";
        _groupNicknameL.text = @"My nickname in this group";
        _topChatL.text = @"Top chat";
        _noDisturbingL.text = @"Do not disturb";
        _saveBookL.text = @"Save to Address Book";
        
        _deleteExitL.text = @"Delete and exit";
        _disbandL.text = @"Dissolve group chat";
        
        _chatsaveL.text = @"Chat history retention time";
        _chatsaveInfoL.text = @"Automatically clear chat records that have expired";
        self.saveDayL.text = LLLLLL(@"Record_save_time_seven");
    }
    _complaintL.text = LLLLLL(@"Complain");
    _clearChatL.text = LLLLLL(@"ClearChatHistory");
}

- (NSArray<FootChatGroupMember *> *)sortedGroupMembers:(NSArray<FootChatGroupMember *> *)members {
    NSMutableArray<FootChatGroupMember *> *validMembers = [NSMutableArray array];
    NSMutableSet<NSString *> *memberIds = [NSMutableSet set];
    for (FootChatGroupMember *member in members) {
        if (member.memberId.length == 0 ||
            member.type == Member_Type_Deleted ||
            [memberIds containsObject:member.memberId]) {
            continue;
        }
        [memberIds addObject:member.memberId];
        [validMembers addObject:member];
    }
    // 排序必须稳定：群主、管理员在前，其余按入群时间、再按 ID。
    // 原来只按 type 数值倒序，同类成员（普通成员占绝大多数）顺序取决于服务器每次返回的顺序，
    // 每次刷新前 3 排显示的人都可能不同，宫格被判定"有变化"而闪烁。
    // 另外 type 数值倒序会把被禁言(3)、被允许发言(5)的成员排到群主(2)前面。
    NSInteger (^rank)(FootChatGroupMember *) = ^NSInteger(FootChatGroupMember *m) {
        if (m.type == Member_Type_Owner) return 0;
        if (m.type == Member_Type_Manager) return 1;
        return 2;
    };
    return [validMembers sortedArrayUsingComparator:^NSComparisonResult(FootChatGroupMember *obj1, FootChatGroupMember *obj2) {
        NSInteger r1 = rank(obj1), r2 = rank(obj2);
        if (r1 != r2) return r1 < r2 ? NSOrderedAscending : NSOrderedDescending;
        if (obj1.createTime != obj2.createTime) return obj1.createTime < obj2.createTime ? NSOrderedAscending : NSOrderedDescending;
        return [obj1.memberId compare:obj2.memberId];
    }];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self updateAnnouncementHeight];
}

- (void)setupMemberCollectionView {
    if (_groupInfo.type == GroupType_Organization) {
        _extraBtnNumber = 0;
    } else if ([self isGroupManager]) {
        _extraBtnNumber = 2;
    } else if(_groupInfo.type == GroupType_Restricted) {
        if (_groupInfo.joinType == 1 || _groupInfo.joinType == 0) {
            _extraBtnNumber = 1;
        }else {
            _extraBtnNumber = 0;
        }
    }else {
        _extraBtnNumber = 1;
    }
    _memberCollectionCount = _memberList.count + _extraBtnNumber;
    
    _memberCollectionCount = MIN(15, _memberCollectionCount);
    
    _groupMemberCollectionViewHeight.constant = (_memberCollectionCount + 4)/5 * 85.0;
}

- (void)onReceiveMessages:(NSNotification *)notification {
    if (self.conversation.type == Group_Type) {
        NSArray<FootChatMessage *> *messages = notification.object;
        __block BOOL reload = NO;
        [messages enumerateObjectsUsingBlock:^(FootChatMessage * _Nonnull obj, NSUInteger idx, BOOL * _Nonnull stop) {
            if ([obj.content isKindOfClass:FootChatGroupSettingsNotificationContent.class]) {
                FootChatGroupSettingsNotificationContent *notiContent = (FootChatGroupSettingsNotificationContent *)obj.content;
                if([notiContent.groupId isEqualToString:self.conversation.target]) {
                    reload = YES;
                    *stop = YES;
                }
            }else if ([obj.content isKindOfClass:FootChatGroupSetManagerNotificationContent.class]) { // 设置/取消群管理员通知消息 1213新增
                reload = YES;
            }
        }];
        if(reload) {
            __weak typeof(self)ws = self;
            [[FootChatGroupService shared] getGroupInfo:ws.conversation.target
                                        success:^(FootChatGroupInfo * _Nonnull groupInfo) {
                ws.groupInfo = groupInfo;
                [ws initUiData];
            } error:^(int code, NSString * _Nonnull msg) {
                
            }];
        }
    }
}

- (void)initUiData {
    _grouptzboeuNameLabel.text = (_groupInfo.displayName.length > 0 ? _groupInfo.displayName : _groupInfo.remark);
    [_groupIconView sd_setImageWithURL:URL(_groupInfo.portrait) placeholderImage:IMAGENAME(@"groupIcon") options:SDWebImageScaleDownLargeImages
                               context:@{SDWebImageContextImageForceDecodePolicy : @(SDImageForceDecodePolicyNever), SDWebImageContextStoreCacheType : @(SDImageCacheTypeDisk)}];
    if (_isChinese) {
        _groupMemberNumLabel.text = UNString(@"共%ld人", _memberList.count);
    }else {
        _groupMemberNumLabel.text = UNString(@"%ld people", _memberList.count);
    }
    
    _groupIDLabel.text = _groupInfo.target;
    _yzdoajGroupAnnouncementLabel.text = _groupAnnouncement.text;
    [self updateAnnouncementHeight];
    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];

    FootChatGroupMember *groupMember = [[FootChatGroupStore sharedManager] getGroupMember:_conversation.target memberId:userId];
    _groupNicktzboeuNameLabel.text = (groupMember.alias.length > 0 ? groupMember.alias : LLLLLL(@"NotSet"));
    
    FootChatConversationInfo *conversationInfo = [FootChatIMService.sharedWFCIMService getConversationInfo:_conversation];
    _topChatSW.on = conversationInfo.isTop;
    _noDisturbingSW.on = conversationInfo.isSilent;
    _saveBookSW.on = [FootChatIMService.sharedWFCIMService isFavGroup:_conversation.target];
    
    if ([self isGroupManager] && _groupInfo) { // 带有群管理
        _groupManagerView.hidden = NO;
        _findChatHistoryTop.constant = 60.0;
    }else {
        _groupManagerView.hidden = YES;
        _findChatHistoryTop.constant = 0.0;
//        _gonggaoView.hidden = YES;
//        _gonggaoHeight.constant = 0.0;
    }
    
    if ([self isGroupOwner]) { // 我是群主
        _disbandView.hidden = NO;
        _disbandViewBottom.constant = 52.0;
    }else {
        _disbandView.hidden = YES;
        _disbandViewBottom.constant = 2.0;
    }
    
    //暂时隐藏群id和群二维码
    self.groupIdHeight.constant = 0;
    self.groupCodeHeight.constant = 0;

}

- (void)updateAnnouncementHeight {
    NSString *text = _yzdoajGroupAnnouncementLabel.text;
    if (text.length == 0) {
        if (_gonggaoHeight.constant != 50.0) {
            _gonggaoHeight.constant = 50.0;
        }
        return;
    }

    CGFloat labelWidth = _yzdoajGroupAnnouncementLabel.bounds.size.width;
    if (labelWidth <= 0) {
        [self.view layoutIfNeeded];
        labelWidth = _yzdoajGroupAnnouncementLabel.bounds.size.width;
    }
    if (labelWidth <= 0) {
        labelWidth = UIScreen.mainScreen.bounds.size.width - 60.0;
    }

    CGRect oneLineRect = [@"A" boundingRectWithSize:CGSizeMake(labelWidth, CGFLOAT_MAX)
                                            options:NSStringDrawingUsesLineFragmentOrigin
                                         attributes:@{NSFontAttributeName:_yzdoajGroupAnnouncementLabel.font}
                                            context:nil];
    CGFloat oneLineHeight = ceil(oneLineRect.size.height);

    CGRect textRect = [text boundingRectWithSize:CGSizeMake(labelWidth, CGFLOAT_MAX)
                                         options:NSStringDrawingUsesLineFragmentOrigin
                                      attributes:@{NSFontAttributeName:_yzdoajGroupAnnouncementLabel.font}
                                         context:nil];
    CGFloat textHeight = ceil(textRect.size.height);

    if (textHeight <= oneLineHeight + 0.5) {
        if (_gonggaoHeight.constant != 80.0) {
            _gonggaoHeight.constant = 80.0;
        }
    } else {
        if (_gonggaoHeight.constant != 100.0) {
            _gonggaoHeight.constant = 100.0;
        }
    }
}


#pragma mark - Btn action event

- (IBAction)groupIcon:(UIButton *)sender { // 群聊name 和 icon
    if (self.groupInfo.type == GroupType_Restricted && ![self isGroupManager]) {
        [self.view makeToast:(_isChinese?@"只有管理员才可以修改群头像和昵称":@"Only administrators can modify group avatars and nicknames") duration:1 position:CSToastPositionCenter];
        return;
    }
    
    if (![[self getMyself].modifyGroupInfo isEqualToString:@"1"] && ![self isGroupOwner]) {
        [self.view makeToast:LLLLLL(@"GroupAccessManagerInsufficientPermissions") duration:1 position:CSToastPositionCenter];
        return;
    }
    
    FootChatGroupIconVC *vc = FootChatGroupIconVC.new;
    vc.conversation = _conversation;
    [self.navigationController pushViewController:vc animated:YES];
}

- (IBAction)groupMember:(UIButton *)sender { // 群成员
    FootChatGroupMemberVC *vc = FootChatGroupMemberVC.new;
    vc.groupId = self.groupInfo.target;
    [self.navigationController pushViewController:vc animated:YES];
}

- (IBAction)copyGroupID:(UIButton *)sender {
    if (_groupInfo.target.length <= 0) {
        return;
    }
    UIPasteboard *pasteboard = UIPasteboard.generalPasteboard;
    pasteboard.string = _groupInfo.target;
    
    [SVProgressHUD showSuccessWithStatus:LLLLLL(@"CopySuccessfully")];
    [SVProgressHUD dismissWithDelay:1.0];
}

- (IBAction)groupQr:(UIButton *)sender { // 群二维码
    if (gQrCodeDelegate) {
        [gQrCodeDelegate showQrCodeViewController:self.navigationController type:QRType_Group target:self.groupInfo.target];
    }
}

- (IBAction)groupAnnouncement:(UIButton *)sender { // 群公告
    __block BOOL isManager = false;
    [self.memberList enumerateObjectsUsingBlock:^(FootChatGroupMember * _Nonnull obj, NSUInteger idx, BOOL * _Nonnull stop) {
        if ([obj.memberId isEqualToString:self.groupAnnouncement.author]) {
            if (obj.type == Member_Type_Manager) {
                isManager = YES;
            }
            *stop = YES;
        }
    }];
    
    FootChatGroupAnnouncementVC *vc = [[FootChatGroupAnnouncementVC alloc] init];
    vc.isCanPost = YES;
    vc.announcement = self.groupAnnouncement;
    vc.groupId = _groupInfo.target;
    if ([_groupInfo.owner isEqualToString:self.groupAnnouncement.author]) {
        vc.type = Member_Type_Owner;
    }
    if (isManager) { // isManager 就只属于管理员、不包括群主
        vc.type = Member_Type_Manager;
    }
    WS(weakself)
    [vc setDeleteAnnouncementBlock:^{
        weakself.yzdoajGroupAnnouncementLabel.text = @"";
        weakself.groupAnnouncement.text = @"";
        [weakself updateAnnouncementHeight];
    }];
    [self.navigationController pushViewController:vc animated:YES];
}


- (IBAction)groupManager:(UIButton *)sender { // 群管理
    FootChatGroupManagerVC *vc = FootChatGroupManagerVC.new;
    vc.groupInfo = self.groupInfo;
    [self.navigationController pushViewController:vc animated:YES];
}


- (IBAction)findChatHistory:(UIButton *)sender { // 查找聊天记录
    FootChatConversationSearchVC *mvc = FootChatConversationSearchVC.new;
    mvc.conversation = self.conversation;
    mvc.hidesBottomBarWhenPushed = YES;
    [self.navigationController pushViewController:mvc animated:YES];
}


- (IBAction)groupNickname:(UIButton *)sender { // 我在本群的昵称
    FootChatTextModifyVC *vc = FootChatTextModifyVC.new;
    vc.modifyType = 101;
    vc.groupId = _conversation.target;
    if ([_groupNicktzboeuNameLabel.text isEqualToString:LLLLLL(@"NotSet")]) {
        vc.defaultValue = @"";
    }else {
        vc.defaultValue = _groupNicktzboeuNameLabel.text;
    }
    WS(weakself)
    [vc setOnModified:^(NSString * _Nonnull value) {
        weakself.groupNicktzboeuNameLabel.text = value;
    }];
    [self.navigationController pushViewController:vc animated:YES];
}



- (IBAction)topChatSw:(UISwitch *)sender { // 置顶聊天
    [[AppService sharedAppService] updateConversationSetting:_conversation top:@(sender.on) disableSound:nil success:nil error:^(int errCode, NSString *message) {
        sender.on = !sender.on;
        [self.view makeToast:message duration:1.5 position:CSToastPositionCenter];
    }];
}

- (IBAction)noDisturbingSw:(UISwitch *)sender { // 消息免打扰
    [[AppService sharedAppService] updateConversationSetting:_conversation top:nil disableSound:@(sender.on) success:nil error:^(int errCode, NSString *message) {
        sender.on = !sender.on;
        [self.view makeToast:message duration:1.5 position:CSToastPositionCenter];
    }];
}

- (IBAction)saveBookSw:(UISwitch *)sender { // 保存到通讯录
    [[FootChatIMService sharedWFCIMService] setFavGroup:_conversation.target fav:sender.on success:^{
//        sender.on = !sender.on;
    } error:^(int error_code) {

    }];
}

//投诉功能废弃
//- (IBAction)complaint:(UIButton *)sender { // 投诉
//    FootChatComplaintVC *vc = FootChatComplaintVC.new;
//    [self.navigationController pushViewController:vc animated:YES];
//}


- (IBAction)clearAllChatRecord:(UIButton *)sender { // 清空聊天记录
    WS(weakself)
    UIAlertController *actionSheet = [UIAlertController alertControllerWithTitle:LLLLLL(@"ConfirmDelete") message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    UIAlertAction *actionCancel = [UIAlertAction actionWithTitle:LLLLLL(@"Cancel") style:UIAlertActionStyleCancel handler:^(UIAlertAction * _Nonnull action) {

    }];
    UIAlertAction *actionLocalDelete = [UIAlertAction actionWithTitle:LLLLLL(@"DeleteLocalMsg") style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        [[FootChatIMService sharedWFCIMService] clearMessages:weakself.conversation];
        MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:weakself.view animated:NO];
        hud.label.text = LLLLLL(@"Deleted");
        hud.mode = MBProgressHUDModeText;
        hud.removeFromSuperViewOnHide = YES;
        [hud hideAnimated:NO afterDelay:1.5];
        
        //记录删除时间
        int64_t timestamp = (int64_t)([[NSDate date] timeIntervalSince1970] * 1000);
        NSString *myuserId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
        NSString *newkey = [NSString stringWithFormat:@"%@_%@",@"lastLoadRemoteMessageTs",myuserId];
        [[NSUserDefaults standardUserDefaults] setObject:[NSNumber numberWithLongLong:timestamp] forKey:newkey];

        [[NSNotificationCenter defaultCenter] postNotificationName:kMessageListChanged object:weakself.conversation];
    }];
    
    UIAlertAction *actionRemoteDelete = [UIAlertAction actionWithTitle:LLLLLL(@"DeleteRemoteMsg") style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull action) {
//        __block MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:weakself.view animated:YES];
//        hud.label.text = LLLLLL(@"Deleting");
//        [hud showAnimated:YES];
        
        [[FootChatIMService sharedWFCIMService] clearMessages:weakself.conversation];
        //记录删除时间
        int64_t timestamp = (int64_t)([[NSDate date] timeIntervalSince1970] * 1000);
        NSString *myuserId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
        NSString *newkey = [NSString stringWithFormat:@"%@_%@",@"lastLoadRemoteMessageTs",myuserId];
        [[NSUserDefaults standardUserDefaults] setObject:[NSNumber numberWithLongLong:timestamp] forKey:newkey];

        [[NSNotificationCenter defaultCenter] postNotificationName:kMessageListChanged object:weakself.conversation];
        
        
        
//        [[FootChatIMService sharedWFCIMService] clearRemoteConversationMessage:weakself.conversation success:^{
//            [hud hideAnimated:YES];
//            hud = [MBProgressHUD showHUDAddedTo:weakself.view animated:NO];
//            hud.label.text = LLLLLL(@"Deleted");
//            hud.mode = MBProgressHUDModeText;
//            hud.removeFromSuperViewOnHide = YES;
//            [hud hideAnimated:NO afterDelay:1.5];
//            [[NSNotificationCenter defaultCenter] postNotificationName:kMessageListChanged object:weakself.conversation];
//        } error:^(int error_code) {
//            [hud hideAnimated:YES];
//            hud = [MBProgressHUD showHUDAddedTo:weakself.view animated:NO];
//            hud.label.text = LLLLLL(@"DeleteFailed");
//            hud.mode = MBProgressHUDModeText;
//            hud.removeFromSuperViewOnHide = YES;
//            [hud hideAnimated:NO afterDelay:1.5];
//        }];
    }];
    
    [actionSheet addAction:actionLocalDelete];
    if ([self isGroupManager]) {
        if(self.conversation.type != SecretChat_Type) {
            [actionSheet addAction:actionRemoteDelete];
        }
    }
    [actionSheet addAction:actionCancel];
    
    dispatch_async(dispatch_get_main_queue(), ^{
        [self presentViewController:actionSheet animated:YES completion:nil];
    });
}

- (IBAction)deleteAndQuit:(UIButton *)sender { // 删除并退出
    WS(weakself)
    if ([self isGroupOwner]) {
        UIAlertController* actionSheet = [UIAlertController alertControllerWithTitle:LLLLLL(@"Tips") message:(_isChinese?@"您是群主，退出群聊且删除此群的聊天记录前需要先转让群聊":@"You are the owner of the group, you need to transfer the group chat before exiting the group chat and deleting the chat records of this group") preferredStyle:UIAlertControllerStyleAlert];
        UIAlertAction *cancelAct = [UIAlertAction actionWithTitle:LLLLLL(@"Cancel") style:UIAlertActionStyleCancel handler:^(UIAlertAction * _Nonnull action) {
        }];
        UIAlertAction *okAct = [UIAlertAction actionWithTitle:LLLLLL(@"AlertButton") style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
            [weakself transferOfGroupChat];
        }];
        [actionSheet addAction:cancelAct];
        [actionSheet addAction:okAct];
        [self presentViewController:actionSheet animated:YES completion:nil];
    }else {
        UIAlertController* actionSheet = [UIAlertController alertControllerWithTitle:(_isChinese?@"是否退出群聊?":@"Whether to quit the group chat?") message:(_isChinese?@"确认要退出群聊，且删除此群的聊天记录？":@"Are you sure you want to exit the group chat and delete the chat history of this group?") preferredStyle:UIAlertControllerStyleAlert];
        UIAlertAction *cancelAct = [UIAlertAction actionWithTitle:LLLLLL(@"Cancel") style:UIAlertActionStyleCancel handler:^(UIAlertAction * _Nonnull action) {
        }];
        UIAlertAction *okAct = [UIAlertAction actionWithTitle:LLLLLL(@"AlertButton") style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
            [[AppService sharedAppService] groupMemberExit:@{@"gid": weakself.conversation.target}
                                                   success:^{
                [[FootChatConversationStore sharedManager] removeConversation:weakself.conversation clearMessage:YES];
                [weakself.navigationController popToRootViewControllerAnimated:YES];
            }
                                                     error:^(int errCode, NSString * _Nonnull message) {
                
            }];
//            [[FootChatIMService sharedWFCIMService] quitGroup:weakself.conversation.target notifyLines:@[@(0)] notifyContent:nil success:^{
//                [weakself.navigationController popToRootViewControllerAnimated:YES];
//            } error:^(int error_code) {
//                
//            }];
        }];
        [actionSheet addAction:cancelAct];
        [actionSheet addAction:okAct];
        [self presentViewController:actionSheet animated:YES completion:nil];
    }
}
// 转让群聊
- (IBAction)transferOfGroupChat {
    FootChatContactsVC *pvc = [[FootChatContactsVC alloc] init];
    pvc.selectContact = YES;
    pvc.multiSelect = NO;
    WS(weakself)
    pvc.selectResult = ^(NSArray<NSString *> *contacts) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (contacts.count) {
                [weakself transferGroup:contacts.firstObject];
            }
        });
    };
    NSMutableArray *candidateUsers = [[NSMutableArray alloc] init];
    NSArray *memberList = [[FootChatGroupStore sharedManager] getGroupMembers:self.groupInfo.target];
    for (FootChatGroupMember *member in memberList) {
        if (![member.memberId isEqualToString:self.groupInfo.owner]) {
            [candidateUsers addObject:member.memberId];
        }
    }
    pvc.candidateUsers = candidateUsers;
    UINavigationController *navi = [[UINavigationController alloc] initWithRootViewController:pvc];
    [self.navigationController presentViewController:navi animated:YES completion:nil];
}

- (void)transferGroup:(NSString *)newOwner {
    FootChatUserInfo *userinfo = [[FootChatUserStore sharedManager] getUserInfo:newOwner];
    NSString *name = (userinfo.groupAlias.length > 0 ? userinfo.groupAlias : (userinfo.alias.length > 0 ? userinfo.alias : userinfo.displayName));
    if (userinfo.finalName.length > 0) {
        name = userinfo.finalName;
    }
    
    NSString *message = @"";
    if (_isChinese) {
        message = UNString(@"\n转让群聊后将自动成为普通成员，失去所有群主权利，%@成为新群主", name);
    }else {
        message = UNString(@"\nAfter transferring the group chat, it will automatically become an ordinary member, lose all the rights of the group master, and %@ will become the new group master", name);
    }
    UIAlertController* actionSheet = [UIAlertController alertControllerWithTitle:LLLLLL(@"Tips") message:message preferredStyle:UIAlertControllerStyleAlert];
    UIAlertAction *cancelAct = [UIAlertAction actionWithTitle:LLLLLL(@"Cancel") style:UIAlertActionStyleCancel handler:^(UIAlertAction * _Nonnull action) {
    }];
    UIAlertAction *okAct = [UIAlertAction actionWithTitle:LLLLLL(@"AlertButton") style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        [[AppService sharedAppService] groupTransfer:@{@"gid":self.groupInfo.target, @"ownerId": newOwner}
                                             success:^{
            [self.view makeToast:LLLLLL(@"SuccessfulOperation") duration:1.0 position:CSToastPositionCenter];

        } error:^(int errCode, NSString * _Nonnull message) {
            
        }];
//        [FootChatIMService.sharedWFCIMService transferGroup:self.groupInfo.target to:newOwner notifyLines:@[@(0)] notifyContent:nil success:^{
//            [self.view makeToast:LLLLLL(@"SuccessfulOperation") duration:1.0 position:CSToastPositionCenter];
//        } error:^(int error_code) {
//        }];
    }];
    [actionSheet addAction:cancelAct];
    [actionSheet addAction:okAct];
    [self presentViewController:actionSheet animated:YES completion:nil];
}

- (IBAction)disbandGroupChat:(UIButton *)sender { // 解散群聊
    __weak typeof(self) ws = self;
    if ([self isGroupOwner]) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"" message:(_isChinese?@"请确认是否解散群组?":@"Confirm whether to disband the group?") preferredStyle:UIAlertControllerStyleAlert];
        UIAlertAction *actionCancel = [UIAlertAction actionWithTitle:LLLLLL(@"Cancel") style:UIAlertActionStyleCancel handler:^(UIAlertAction * _Nonnull action) {

        }];
        UIAlertAction *actionDismiss = [UIAlertAction actionWithTitle:(_isChinese?@"解散":@"Disband") style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull action) {
            // 2026-12-08 群主解散后保留会话和聊天记录可以查看，但不能再发消息（原来先删本机会话再请求，失败也删了）。
            NSString *groupId = ws.conversation.target;
            [[AppService sharedAppService] groupDel:@{@"gid": groupId} success:^{
                [[FootChatGroupStore sharedManager] markGroupDismissed:groupId];
                [[NSNotificationCenter defaultCenter] postNotificationName:kQXQGroupDismissedNotification object:groupId
                                                                  userInfo:@{@"isOwner": @YES}];
                // 回到聊天页（不是会话列表），聊天记录还在，输入框显示「该群已解散」。
                UIViewController *chatVC = nil;
                for (UIViewController *vc in ws.navigationController.viewControllers) {
                    if ([vc isKindOfClass:NSClassFromString(@"FootChatMessageVC")]) chatVC = vc;
                }
                if (chatVC) {
                    [ws.navigationController popToViewController:chatVC animated:YES];
                } else {
                    [ws.navigationController popToRootViewControllerAnimated:YES];
                }
            } error:^(int errCode, NSString * _Nonnull message) {
                __strong typeof(ws) ss = ws;
                if (!ss) return;
                [ss.view makeToast:(message.length ? message : (ss->_isChinese ? @"解散失败，请稍后重试" : @"Failed to disband, please try again"))
                          duration:1.5 position:CSToastPositionCenter];
            }];
//            [[FootChatIMService sharedWFCIMService] dismissGroup:self.conversation.target notifyLines:@[@(0)] notifyContent:nil success:^{
//                [ws.navigationController popToRootViewControllerAnimated:YES];
//            } error:^(int error_code) {
//            }];
        }];
        [alert addAction:actionCancel];
        [alert addAction:actionDismiss];
        [self presentViewController:alert animated:YES completion:nil];
    }
}




#pragma mark - 公共方法

- (BOOL)isGroupOwner {
    if (self.conversation.type != Group_Type) {
        return NO;
    }
    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    return [self.groupInfo.owner isEqualToString:userId];
}

- (BOOL)isGroupManager {
    if (self.conversation.type != Group_Type) {
        return NO;
    }
    if ([self isGroupOwner]) {
        return YES;
    }
    __block BOOL isManager = false;
    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    [self.memberList enumerateObjectsUsingBlock:^(FootChatGroupMember * _Nonnull obj, NSUInteger idx, BOOL * _Nonnull stop) {
        if ([obj.memberId isEqualToString:userId]) {
            if (obj.type == Member_Type_Manager || obj.type == Member_Type_Owner) {
                isManager = YES;
            }
            *stop = YES;
        }
    }];
    return isManager;
}

//获取自己的权限
- (FootChatGroupMember *)getMyself {
    for (FootChatGroupMember *obj in self.memberList) {
        if ([obj.memberId isEqualToString:[FootChatNetworkService sharedInstance].userId]) {
            FootChatGroupMember *mem = [FootChatGroupMember mj_objectWithKeyValues:obj.extra];
            obj.controlOther = mem.controlOther;
            obj.modifyGroupInfo = mem.modifyGroupInfo;
            obj.pushNotice = mem.pushNotice;
            obj.renewRequest = mem.renewRequest;
            return obj;
        }
    }
    return nil;
}


#pragma mark - UICollectionViewDelegate, UICollectionViewDataSource


- (NSInteger)numberOfSectionsInCollectionView:(UICollectionView *)collectionView {
    return 1;
}
- (NSInteger)collectionView:(UICollectionView *)collectionView numberOfItemsInSection:(NSInteger)section {
    return _memberCollectionCount;
}
- (__kindof UICollectionViewCell *)collectionView:(UICollectionView *)collectionView cellForItemAtIndexPath:(NSIndexPath *)indexPath {
    FootChatGroupIconCVCell *cell = [collectionView dequeueReusableCellWithReuseIdentifier:@"FootChatGroupIconCVCell" forIndexPath:indexPath];
    if (indexPath.row < (self.memberCollectionCount - self.extraBtnNumber)) {
        cell.isAccessibilityElement = NO;
        cell.accessibilityLabel = nil;
        FootChatGroupMember *member = self.memberList[indexPath.row];
        cell.member = member;
        cell.showsOwnerBadge = (member.type == Member_Type_Owner);
        cell.showsManagerBadge = (member.type == Member_Type_Manager);
        cell.tzboeuNameLabel.hidden = NO;
    }else {
        cell.tzboeuNameLabel.hidden = YES;
        cell.showsOwnerBadge = NO;
        cell.showsManagerBadge = NO;
        if (indexPath.row == (self.memberCollectionCount - self.extraBtnNumber)) {
            cell.iconView.image = IMAGENAME(@"coaeisgoxAdd");
            cell.isAccessibilityElement = YES;
            cell.accessibilityLabel = @"AddGroupMember";
        }else {
            cell.iconView.image = IMAGENAME(@"coaeisgoxSub");
            cell.isAccessibilityElement = YES;
            cell.accessibilityLabel = @"RemoveGroupMember";
        }
    }
    return cell;
}

- (void)collectionView:(UICollectionView *)collectionView didSelectItemAtIndexPath:(NSIndexPath *)indexPath {
    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    if (indexPath.row == (self.memberCollectionCount - self.extraBtnNumber)) { // 添加群成员。
        __weak typeof(self)ws = self;
        FootChatContactsVC *pvc = [[FootChatContactsVC alloc] init];
        pvc.selectContact = YES;
        pvc.multiSelect = YES;
        pvc.disableUsersSelected = YES;
        pvc.excludeBlacklisted = YES; // 已拉黑的好友不能拉进群，不出现在邀请名单；解除拉黑后恢复
        NSMutableArray *disabledUser = [[NSMutableArray alloc] init];
        for (FootChatGroupMember *member in [[FootChatGroupStore sharedManager] getGroupMembers:self.groupInfo.target]) {
            [disabledUser addObject:member.memberId];
        }
        [pvc setSelectResult:^(NSArray<NSString *> * _Nonnull contacts) {
            /**  添加新成员  分为2类
             *   1、用户进群不需要验证 -> 直接拉入进群
             *   2、个别用户进群需要验证 -> 发送入群验证消息
             */
            NSMutableArray<NSString *> *directUserIds = [NSMutableArray array];
            NSMutableArray<NSString *> *reviewUserIds = [NSMutableArray array];
            NSMutableArray<NSString *> *reviewNames = [NSMutableArray array];
            NSArray<FootChatUserInfo *> *users = [[FootChatUserStore sharedManager] getUserInfos:contacts
                                                                                         inGroup:ws.groupInfo.target];
            NSMutableDictionary<NSString *, FootChatUserInfo *> *userInfoById = [NSMutableDictionary dictionary];
            for (FootChatUserInfo *userInfo in users) {
                if (userInfo.userId.length > 0) {
                    userInfoById[userInfo.userId] = userInfo;
                }
            }

            GroupExtraInfo *groupExtra = [GroupExtraInfo mj_objectWithKeyValues:ws.groupInfo.extra];
            BOOL inviterCanAddDirectly = [ws isGroupOwner] || groupExtra.needReview == 0;
            for (NSString *contactId in contacts) {
                FootChatUserInfo *userInfo = userInfoById[contactId];
                FootChatUserProfileExtra *profileExtra = [FootChatUserProfileExtra mj_objectWithKeyValues:userInfo.extra];
                BOOL userRequiresConfirmation = !userInfo || profileExtra.disableJoinToGroup == 1;
                if (inviterCanAddDirectly && !userRequiresConfirmation) {
                    [directUserIds addObject:contactId];
                    continue;
                }

                [reviewUserIds addObject:contactId];
                NSString *name = userInfo.finalName.length > 0 ? userInfo.finalName :
                                 (userInfo.alias.length > 0 ? userInfo.alias : userInfo.displayName);
                if (name.length > 0 && reviewNames.count < 3) {
                    [reviewNames addObject:name];
                }
            }

            WS(weakself)
            [AppService.sharedAppService requestUrl:@"/group/invite"
                                             params:@{@"groupId":ws.conversation.target,
                                                      @"inviteUsers":contacts,
                                                      @"source":@(2)}
                                            success:^(NSDictionary * _Nonnull dict) {
                // 只有能直接入群的用户才会立即出现在成员列表中。
                // 需确认/审核的用户保持当前人数，等真正入群的 WebSocket 通知再刷新。
                if (directUserIds.count > 0) {
                    [ws refreshMembersAfterInvitingUserIds:directUserIds attempt:0];
                }
                if (reviewUserIds.count > 0) {
                    NSString *names = [reviewNames componentsJoinedByString:@"、"];
                    NSString *message = nil;
                    if (self->_isChinese) {
                        message = names.length > 0 ?
                            UNString(@"%@需要确认或审核，同意后才会加入群聊，当前群人数不会立即增加。", names) :
                            @"已发送入群请求，对方同意或审核通过后才会加入群聊。";
                    } else {
                        message = @"The invitation is pending confirmation or approval. The member count will update after the user actually joins.";
                    }
                    UIAlertController *alertController = [UIAlertController alertControllerWithTitle:(self->_isChinese ? @"请求已发送" : @"Request Sent")
                                                                                              message:message
                                                                                       preferredStyle:UIAlertControllerStyleAlert];
                    [alertController addAction:[UIAlertAction actionWithTitle:LLLLLL(@"AlertButton")
                                                                          style:UIAlertActionStyleCancel
                                                                        handler:nil]];
                    [ws presentViewController:alertController animated:YES completion:nil];
                }
            } error:^(int errCode, NSString * _Nonnull message) {
                [weakself.view makeToast:(self->_isChinese ? @"邀请加入群组请求失败" : @"Failed to invite users to the group")
                                  duration:2
                                  position:CSToastPositionCenter];
            }];
        }];
        pvc.disableUsers = disabledUser;
        UINavigationController *navi = [[UINavigationController alloc] initWithRootViewController:pvc];
        navi.modalPresentationStyle = UIModalPresentationFullScreen;
        [self.navigationController presentViewController:navi animated:YES completion:nil];
        
    }else if (indexPath.row == self.memberCollectionCount-self.extraBtnNumber + 1) { // 删除群成员
        
        FootChatContactsVC *pvc = [[FootChatContactsVC alloc] init];
        pvc.selectContact = YES;
        pvc.multiSelect = YES;
        __weak typeof(self) ws = self;
        pvc.selectResult = ^(NSArray<NSString *> *contacts) { // 踢出群成员
            
            [[AppService sharedAppService] groupMemberDel:@{@"gid":self.conversation.target,@"uids":contacts} success:^{
                // 2026-11-16 本端刚踢完，必须真正重拉一次确认成员名单已更新；先清掉本会话快照
                [[FootChatGroupService shared] markGroupMembersSnapshotStale:ws.conversation.target];
                [[FootChatGroupService shared] getGroupMembers:ws.conversation.target
                                                   forceUpdate:YES
                                               success:^(NSArray<FootChatGroupMember *> * _Nonnull members) {

                    dispatch_async(dispatch_get_main_queue(), ^{
                        ws.memberList = [[ws sortedGroupMembers:members] mutableCopy];
                        [ws reloadMemberGridIfVisibleChanged];
                    });
                } error:^(int code, NSString * _Nonnull msg) {

                }];
            } error:^(int errCode, NSString * _Nonnull message) {
                
            }];
            
//            [[FootChatIMService sharedWFCIMService] kickoffMembers:contacts fromGroup:self.conversation.target notifyLines:@[@(0)] notifyContent:nil success:^{
//                [[FootChatGroupService shared] getGroupMembers:ws.conversation.target
//                                           forceUpdate:YES
//                                               success:^(NSArray<FootChatGroupMember *> * _Nonnull members) {
//                    
//                } error:^(int code, NSString * _Nonnull msg) {
//                    
//                }];
//                dispatch_async(dispatch_get_main_queue(), ^{
//                    NSMutableArray *tmpArray = [ws.memberList mutableCopy];
//                    NSMutableArray *removeArray = [[NSMutableArray alloc] init];
//                    [tmpArray enumerateObjectsUsingBlock:^(id  _Nonnull obj, NSUInteger idx, BOOL * _Nonnull stop) {
//                        FootChatGroupMember *member = obj;
//                        if([contacts containsObject:member.memberId]) {
//                            [removeArray addObject:member];
//                        }
//                    }];
//                    [tmpArray removeObjectsInArray:removeArray];
//                    ws.memberList = [tmpArray mutableCopy];
//                    [ws setupMemberCollectionView];
//                    [ws.groupMemberCollectionView reloadData];
//                });
//            } error:^(int error_code) {
//            }];
        };
        NSMutableArray *candidateUsers = [[NSMutableArray alloc] init];
        NSMutableArray *disableUsers = [[NSMutableArray alloc] init];
        BOOL isOwner = [self isGroupOwner];
        
        for (FootChatGroupMember *member in [[FootChatGroupStore sharedManager] getGroupMembers:self.groupInfo.target]) {
            [candidateUsers addObject:member.memberId];
            if (!isOwner && (member.type == Member_Type_Manager || [self.groupInfo.owner isEqualToString:member.memberId])) {
                [disableUsers addObject:member.memberId];
            }
        }
        [disableUsers addObject:userId];
        pvc.candidateUsers = candidateUsers;
        pvc.disableUsers = [disableUsers copy];
        UINavigationController *navi = [[UINavigationController alloc] initWithRootViewController:pvc];
        [self.navigationController presentViewController:navi animated:YES completion:nil];
    }else {
        FootChatGroupMember *member = [self.memberList objectAtIndex:indexPath.row];
        NSString *userId = member.memberId;
          
        if (self.groupInfo.privateChat) {
            // 原来两个条件写成了同一个（都判断对方是不是群主），漏了"我是群主"的情况。
            NSString *myUserId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
            if (![self.groupInfo.owner isEqualToString:userId] && ![self.groupInfo.owner isEqualToString:myUserId]) {
                FootChatGroupMember *gm = [[FootChatGroupStore sharedManager] getGroupMember:self.conversation.target memberId:userId];
                if (gm.type != Member_Type_Manager) {
                    FootChatGroupMember *gm = [[FootChatGroupStore sharedManager] getGroupMember:self.conversation.target memberId:userId];
                    if (gm.type != Member_Type_Manager && ![self isGroupManager]) {
                        [self.view makeToast:(self->_isChinese?@"管理员关闭了群组私聊权限":@"The administrator disables the group private chat permission") duration:1 position:CSToastPositionCenter];
                        return;
                    }
                }
            }
        }
        
        
//        BOOL isIam = [userId isEqualToString:FootChatNetworkService.sharedInstance.userId];
        BOOL isMyFriend = [[FootChatIMService sharedWFCIMService] isMyFriend:userId]; // 本人与本人不是好友关系
        BOOL isBlackList = [FootChatIMService.sharedWFCIMService isBlackListed:userId];
        if (isMyFriend && !isBlackList) { // 是好友关系
            FootChatMemberInfoVC *vc = FootChatMemberInfoVC.new;
            vc.userId = userId;
            vc.groupId = _conversation.target;
//            vc.isManager = [self isGroupManager];
            [self.navigationController pushViewController:vc animated:YES];
        }else { // 本人或者 非好友关系
            FootChatFriendInfoVC *vc = FootChatFriendInfoVC.new;
            vc.userId = userId;
            vc.groupId = _conversation.target;
//            vc.isManager = [self isGroupManager];
            [self.navigationController pushViewController:vc animated:YES];
        }
    }
}


- (void)didReceiveMemoryWarning {
    [super didReceiveMemoryWarning];
}

- (void)dealloc {
    if (self.memberUpdatedObserver) [[NSNotificationCenter defaultCenter] removeObserver:self.memberUpdatedObserver];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

@end
