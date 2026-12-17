//
//  FootChatConversationVC.m
//  WUHOIBDK
//
//  Created by Loooooo on 10/31/23.
//  Copyright © 2023 WildFireChat. All rights reserved.
//

#import "FootChatConversationVC.h"
#import <WFChatClient/FootChatSocketService.h>
#import "FootChatConversationTVCell.h"
#import "KeyChainTool.h"

#import "FootChatMessageAddPopView.h"

#import "FootChatAddFriendVC.h"
#import "FootChatSelectContactVC.h"
#import "FootChatMessageVC.h"
#import "FootChatNumberVC.h"
#import "FootChatGroupNotificationVC.h"

#import "OrgService.h"
#import "FootChatConversationDeleteManager.h"
#import "AppDelegate.h"
#import "AppService.h"
#import "FootChatNetworkService.h"
#import <WFChatClient/WKDB.h>

@interface FootChatConversationVC ()<UISearchControllerDelegate, UISearchResultsUpdating, UITableViewDelegate, UITableViewDataSource>
{
    BOOL _isChinese;
}
@property (nonatomic) BOOL receivedMessageRefreshScheduled;
@property (nonatomic) BOOL receivedMessageRefreshInFlight;
@property (nonatomic) BOOL receivedMessageRefreshPending;
@property (nonatomic) BOOL receivedMessageRefreshImmediate;
@property (nonatomic) NSUInteger receivedMessageRefreshToken;
@property (nonatomic) NSUInteger conversationSnapshotRevision;
// 后台刷新完成回调：waiting = 等下一次读库；inFlight = 正在进行的这次读库开始前登记的
@property (nonatomic, strong) NSMutableArray<void (^)(BOOL applied)> *conversationRefreshWaiting;
@property (nonatomic, strong) NSArray<void (^)(BOOL applied)> *conversationRefreshInFlight;
// 补拉结束后的未读同步正在等后台读库，避免重复登记
@property (nonatomic) BOOL unreadSyncWaitingSnapshot;
@property (nonatomic, strong)NSMutableArray<FootChatConversationInfo *> *conversations;
@property (nonatomic, assign) BOOL onlineStateQueryInFlight;
@property (nonatomic, assign) BOOL onlineStateQueryPending;
@property (nonatomic, assign) BOOL onlineStatePendingQueryScheduled;

@property (nonatomic, strong)  UISearchController       *searchController;
@property (nonatomic, strong) NSArray<FootChatConversationSearchInfo *>  *searchConversationList;
@property (nonatomic, strong) NSArray<FootChatUserInfo *>  *searchFriendList;
@property (nonatomic, strong) NSArray<FootChatGroupSearchInfo *>  *searchGroupList;
@property (nonatomic ,assign) BOOL isSearchConversationListExpansion;
@property (nonatomic ,assign) BOOL isSearchFriendListExpansion;
@property (nonatomic ,assign) BOOL isSearchGroupListExpansion;

@property (weak, nonatomic) IBOutlet UITableView *tableView;

@property (nonatomic, strong) UIView *searchViewContainer;

@property (nonatomic, assign) BOOL firstAppear;

@property (nonatomic, strong) UIView *pcSessionView;
@property (nonatomic, strong) UILabel *pcSessionLabel;

@property (nonatomic, strong) UIView *topBgView;
@property (nonatomic, strong) UILabel *titleLabel;

@property (nonatomic, strong) UILabel *searchKeyLabel;




@property (weak, nonatomic) IBOutlet UIView *bottomView; // 左上角的编辑 ---> 批量删除       0131
@property (weak, nonatomic) IBOutlet NSLayoutConstraint *bottomViewBottom;
@property (weak, nonatomic) IBOutlet NSLayoutConstraint *bottomViewHeight;
@property (weak, nonatomic) IBOutlet UIButton *allSelectButton;
@property (weak, nonatomic) IBOutlet UIButton *deleteButton;
@property (weak, nonatomic) IBOutlet UIButton *readButton;

@property (nonatomic, assign) BOOL isNormalState; // 是否正常状态  也就是非编辑

@property (nonatomic, assign) NSInteger selectNum; // 编辑 -> 选择的数量
@property (nonatomic, assign) NSInteger unreadNum; // 选中的未读消息数量
@property (nonatomic, assign) BOOL isSyncingUnreadStatus;
@property (nonatomic, assign) NSUInteger unreadSyncScheduleToken;
@property (nonatomic, strong) NSArray<FootChatConversationInfo *> *pendingUnreadStatusInfos;
@property (nonatomic, strong) NSMutableArray<NSArray<FootChatConversationInfo *> *> *pendingUnreadStatusBatches;
@property (nonatomic, copy) NSString *unreadStatusSyncUserId;
@property (nonatomic) NSUInteger unreadStatusSyncIndex;
@property (nonatomic) NSUInteger unreadStatusSyncInFlight;
@property (nonatomic) NSUInteger unreadStatusSyncCompleted;
@property (nonatomic) NSUInteger unreadStatusSyncGeneration;
@property (nonatomic, strong) UIView *historyProgressTitleView;
@property (nonatomic, strong) UILabel *historyProgressLabel;
@property (nonatomic, strong) UIProgressView *historyProgressBar;

@end

// 切到后台后保持长连接的时间（秒）。系统一般给后台任务约 30 秒，留出余量。
static const NSTimeInterval kBackgroundDisconnectDelay = 25;

@implementation FootChatConversationVC {
    UIBackgroundTaskIdentifier _backgroundDisconnectTask;
    dispatch_block_t _backgroundDisconnectBlock;
}

- (void)initSearchUIAndTableView {
    _searchConversationList = [NSMutableArray array];
    self.searchController = [[UISearchController alloc] initWithSearchResultsController:nil];
    self.searchController.searchResultsUpdater = self;
    self.searchController.delegate = self;
    self.searchController.dimsBackgroundDuringPresentation = YES;
    if (@available(iOS 13, *)) {
        self.searchController.searchBar.searchBarStyle = UISearchBarStyleDefault;
        UIImage* searchBarBg = [UIImage imageWithColor:RGBA(0xF6F6F6) size:CGSizeMake(self.view.frame.size.width - 8 * 2, 36) cornerRadius:10];
        [self.searchController.searchBar setSearchFieldBackgroundImage:searchBarBg forState:UIControlStateNormal];
    } else {
        [self.searchController.searchBar setValue:LLLLLL(@"Cancel") forKey:@"_cancelButtonText"];
    }
    if (@available(iOS 9.1, *)) {
        self.searchController.obscuresBackgroundDuringPresentation = NO;
    }
    self.searchController.searchBar.placeholder = LLLLLL(@"Search");
    
    
    if (@available(iOS 15, *)) {
        self.tableView.sectionHeaderTopPadding = 0;
    }
    self.tableView.delegate = self;
    self.tableView.dataSource = self;
    self.tableView.tableHeaderView = nil;
    self.tableView.showsVerticalScrollIndicator = NO;
    self.tableView.showsHorizontalScrollIndicator = NO;
    self.tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
    self.tableView.autoresizingMask = UIViewAutoresizingFlexibleHeight | UIViewAutoresizingFlexibleWidth;
    [self.tableView registerClass:[UITableViewCell class] forCellReuseIdentifier:@"expansion"];
    [self.tableView registerNib:[UINib nibWithNibName:@"FootChatConversationTVCell" bundle:[NSBundle mainBundle]] forCellReuseIdentifier:@"FootChatConversationTVCell"];
//    if (@available(iOS 11.0, *)) {
//        self.navigationItem.searchController = _searchController;
//    } else {
//        self.tableView.tableHeaderView = _searchController.searchBar;
        _searchController.searchBar.backgroundImage = UIImage.new;
        _searchController.searchBar.backgroundColor = UIColor.whiteColor;
        self.tableView.tableHeaderView = [self tableHeaderView:LLLLLL(@"Message") searchBar:_searchController.searchBar];
        self.tableView.tableHeaderView.backgroundColor = UIColor.whiteColor;
//    }
    // 这句话可以解决 self.tableView.tableHeaderView = _searchController.searchBar 导致的搜索栏下滑灰色的问题
    self.tableView.backgroundView = UIView.new;
    
    self.definesPresentationContext = YES;
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (self.searchController.isActive) {
        self.tabBarController.tabBar.hidden = YES;
    }
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (self.firstAppear) {
        self.firstAppear = NO;
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onConnectionStatusChanged:) name:kConnectionStatusChanged object:nil];
        
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onReceiveMessages:) name:kReceiveMessages object:nil];
        
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onRecallMessages:) name:kRecallMessages object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onDeleteMessages:) name:kDeleteMessages object:nil];
        
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onSettingUpdated:) name:kSettingUpdated object:nil];
    }
    self.tabBarController.tabBar.hidden = NO;
    [self updateConnectionStatus:[FootChatSocketService sharedInstance].currentConnectionStatus];
    // 第一次显示（内存里还没有列表）仍同步读，避免先闪一下空列表；
    // 之后返回列表（例如从大群聊天页退出）先显示内存里的列表，后台重新读完再刷新。
    // 原来每次返回都在主线程同步读整张会话表，大群未读多时退出聊天页会卡住。
    if (self.conversations.count == 0) {
        [self refreshList];
    } else {
        [self.tableView reloadData];
        [self refreshListInBackgroundThen:nil];
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        [self queryVisibleConversationOnlineStates];
    });
    [self refreshLeftButton];
    [self updatePcSession];
}

- (void)updateADFLanguage:(NSNotification *)noti {
    _isChinese = [CommonHelper.main isChinese];
    
    _titleLabel.text = LLLLLL(@"Call");
    [self.searchController.searchBar setPlaceholder:LLLLLL(@"Search")];
    [_allSelectButton setTitle:LLLLLL(@"Alls") forState:UIControlStateNormal];
    [_readButton setTitle:LLLLLL(@"MarkAsRead") forState:UIControlStateNormal];
    if (!_isNormalState) { // 编辑状态下
        self.selectNum = self.selectNum;
        self.isNormalState = self.isNormalState;
    }
    if (noti != nil) {
        [_tableView reloadData];
    }
}
- (void)viewDidLoad {
    [super viewDidLoad];
//    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithCustomView:[self itemImage:@"eubnxowAddM" action:@selector(eubnxowAdd)]];
    [self updateADFLanguage:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(updateADFLanguage:) name:kLanguageNoti object:nil];
    
    self.isNormalState = YES;
    _selectNum = 0;
    _unreadNum = 0;
    
    self.conversations = [[NSMutableArray alloc] init];
    
    [self initSearchUIAndTableView];
    self.definesPresentationContext = YES;
//    [self loadRemoteMessage];
    
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onClearAllUnread:) name:@"kTabBarClearBadgeNotification" object:nil];
    
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onUserOnlineEvent:) name:kUserOnlineStateUpdated object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(qxq_onPresenceResync:) name:kQXQPresenceResyncNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onUserInfoUpdated:) name:kUserInfoUpdated object:nil];
    
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onGroupInfoUpdated:) name:kGroupInfoUpdated object:nil];
    
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onChannelInfoUpdated:) name:kChannelInfoUpdated object:nil];
    
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onSendingMessageStatusUpdated:) name:kSendingMessageStatusUpdated object:nil];
//    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onMessageUpdated:) name:kMessageUpdated object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onSecretChatStateChanged:) name:kSecretChatStateUpdated object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onSecretMessageBurned:) name:kSecretMessageBurned object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onMessageUpdated:) name:@"kUnreadCountRefresh" object:nil];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(receiveFriendNotif) name:kFriendListUpdated object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(receiveGroupNotif) name:@"WSRefrshGroup" object:nil];
    // 群邀请全部处理完 / 出现新的未处理邀请时刷新群通知红点。
    // 群邀请未处理数变化：补拉离线消息结束时常与上面同时发生，改为后台刷新（原来是主线程同步 refreshList）
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onGroupNotificationPendingChanged) name:kGroupNotificationPendingChanged object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(loadWsStart) name:@"LoadWsStart" object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(loadWsEnd) name:@"LoadWsEnd" object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(historyProgressChanged:) name:FootChatRemoteHistoryProgressNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(remoteReadStatusChanged) name:@"RemoteMessageReadStatusChanged" object:nil];

    
    self.firstAppear = YES;

    
    
    // 程序进去前端、后台、
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(hadEnterBackGround) name:UIApplicationDidEnterBackgroundNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(hadEnterForeGround) name:UIApplicationDidBecomeActiveNotification object:nil];
}

- (void)loadRemoteMessage {
    [[AppService sharedAppService] loadRemoteMessage:^(NSArray<FootChatConversationInfo *> * _Nonnull groups) {
        
    } error:^(int errCode, NSString * _Nonnull message) {
        
    }];
}

- (void)hadEnterBackGround {
    // 原来一进后台立即断开 ws。短暂切出（回复别的 App、看一眼通知）再回来也要重连并补拉离线消息。
    // 现在先保持连接 kBackgroundDisconnectDelay 秒：期间来的消息照常通过 ws 收到，并弹本地通知；
    // 超时或系统收回后台时间时再断开，之后仍靠服务端推送（与原来一致）。回到前台时取消断开。
    [self scheduleBackgroundDisconnect];
//    NSLog(@"进入后台");
    LockStatus * lock = FootChatLockStatusManager.main.lockStatus;
    if (lock.status == 1) {
        NSTimeInterval timeInterval = [NSDate.date timeIntervalSince1970];
        [FootChatLockStatusManager.main reWriteLockInfo:@(timeInterval) ForKey:@"backgroundTime"];
        
//        NSLog(@"=====%f程序进去后台%lld",timeInterval, FootChatLockStatusManager.main.lockStatus.backgroundTime);
    }
}
- (void)hadEnterForeGround {
    [self cancelBackgroundDisconnect];
    // 仍连着时直接返回；已断开则重连。
    [[FootChatSocketService sharedInstance] resumeConnectionIfNeeded];
//    NSLog(@"回到app");
    LockStatus * lock = FootChatLockStatusManager.main.lockStatus;
    if (lock.status == 0) {
        return;
    }
    if (lock.backgroundTime < 1700000000) {
        return;
    }
    NSTimeInterval timeInterval = [NSDate.date timeIntervalSince1970];
    long long cha = (long long)timeInterval - lock.backgroundTime;
//    NSLog(@"=====程序回到app%lld",cha);
    if ((cha / 60.0) < lock.waitTime) { // 后台等待时间超过设置的时间==>锁定 需要数字密码方可进入
        return;
    }
    UIViewController *currentVc = [self getCurrentVC];
    if ([currentVc isKindOfClass:FootChatNumberVC.class]) {
        return;
    }
    FootChatNumberVC *vc = FootChatNumberVC.new;
    vc.hidesBottomBarWhenPushed = YES;
    vc.type = 6;
    [vc setPswBlock:^(NSString * _Nonnull psw) {
        if ([psw isEqualToString:@"OK"]) { // pop 已经实现
            [FootChatLockStatusManager.main reWriteLockInfo:@(0) ForKey:@"backgroundTime"];
        }else if ([psw isEqualToString:@"ACCOUNT"]) { // 切换账号
            //退出后就不需要推送了，第一个参数为YES
            //如果希望再次登录时能够保留历史记录，第二个参数为NO。如果需要清除掉本地历史记录第二个参数用YES
            [[FootChatNetworkService sharedInstance] disconnect:YES clearSession:NO];
            [[FootChatSocketService sharedInstance] disconnect:YES clearSession:NO];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [gQrCodeDelegate enterLogin];
            });
        }else if ([psw isEqualToString:@"FORGET"]) { // 成功清除聊天数据后的回调
            //退出后就不需要推送了，第一个参数为YES
            //如果希望再次登录时能够保留历史记录，第二个参数为NO。如果需要清除掉本地历史记录第二个参数用YES
            [[FootChatNetworkService sharedInstance] disconnect:YES clearSession:NO];
            [[FootChatSocketService sharedInstance] disconnect:YES clearSession:NO];

            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [gQrCodeDelegate enterLogin];
            });
        }
    }];
    [currentVc.navigationController pushViewController:vc animated:NO];
}

- (void)scheduleBackgroundDisconnect {
    [self cancelBackgroundDisconnect];
    __weak typeof(self) weakSelf = self;
    _backgroundDisconnectTask = [UIApplication.sharedApplication beginBackgroundTaskWithName:@"QXQKeepSocket" expirationHandler:^{
        // 系统提前收回后台时间：立即断开，避免连接被系统冻结在半开状态。
        [weakSelf disconnectForBackgroundNow];
    }];
    _backgroundDisconnectBlock = dispatch_block_create(0, ^{
        [weakSelf disconnectForBackgroundNow];
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kBackgroundDisconnectDelay * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), _backgroundDisconnectBlock);
#if DEBUG
    NSLog(@"[BG socket] keep connected for %.0fs", kBackgroundDisconnectDelay);
#endif
}

- (void)disconnectForBackgroundNow {
    // 用户已回到前台（定时器与回前台在同一时刻触发时）就不断开。
    if (UIApplication.sharedApplication.applicationState == UIApplicationStateActive) {
        [self cancelBackgroundDisconnect];
        return;
    }
#if DEBUG
    NSLog(@"[BG socket] disconnect now");
#endif
    if (_backgroundDisconnectBlock) {
        dispatch_block_cancel(_backgroundDisconnectBlock);
        _backgroundDisconnectBlock = nil;
    }
    [[FootChatSocketService sharedInstance] disconnect:YES clearSession:YES];
    [self endBackgroundDisconnectTask];
}

- (void)cancelBackgroundDisconnect {
    if (_backgroundDisconnectBlock) {
        dispatch_block_cancel(_backgroundDisconnectBlock);
        _backgroundDisconnectBlock = nil;
#if DEBUG
        NSLog(@"[BG socket] back to foreground, keep connection");
#endif
    }
    [self endBackgroundDisconnectTask];
}

- (void)endBackgroundDisconnectTask {
    if (_backgroundDisconnectTask != UIBackgroundTaskInvalid && _backgroundDisconnectTask != 0) {
        [UIApplication.sharedApplication endBackgroundTask:_backgroundDisconnectTask];
    }
    _backgroundDisconnectTask = UIBackgroundTaskInvalid;
}

- (void)receiveFriendNotif {
    [[FootChatUserService shared] refreshFriendsForRemoteEvent];
}

// WSRefrshGroup：新的群邀请入库后发出。原来只刷好友列表，会话列表里的"群通知"那一行
// 要等下一条别的消息 / 切 tab / 重连才出现（顶部横幅是即时的，两者不同步）。这里一并刷会话列表。
- (void)receiveGroupNotif {
    [self refreshListInBackgroundThen:nil];
}


- (void)eubnxowAdd {
    FootChatMessageAddPopView *popView = [[FootChatMessageAddPopView alloc] init];
    WS(weakself)
    [popView setTypeBlock:^(NSInteger index) {
        if (index == 0) { // 添加好友
            FootChatAddFriendVC *vc = FootChatAddFriendVC.new;
            vc.hidesBottomBarWhenPushed = YES;
            [weakself.navigationController pushViewController:vc animated:YES];
        }else if (index == 1) { // 创建群聊
            FootChatSelectContactVC *vc = FootChatSelectContactVC.new;
            vc.hidesBottomBarWhenPushed = YES;
            [self.navigationController pushViewController:vc animated:YES];
        }else { // 扫一扫
            [self scanQrCodeAction:nil];
        }
    }];
    [popView show];
}

// 2026-12-08 在线状态不做定时轮询（原 15 秒），靠 WS type=3 推送实时更新；
// WS 重连后服务端不补发断线期间的事件，消息页可见时对可见单聊批量查一次。
- (void)qxq_onPresenceResync:(NSNotification *)notification {
    if (!self.viewIfLoaded.window || self.searchController.isActive) return;
    if (self.onlineStateQueryInFlight) {
        self.onlineStateQueryPending = YES;
        return;
    }
    [self queryVisibleConversationOnlineStates];
}

- (void)onUserOnlineEvent:(NSNotification *)notification {
    // WebSocket 在线事件的对象是原始字典/在线事件模型；HTTP 查询完成后发送的是模型数组，不能再次触发查询。
    NSArray *events = [notification.object isKindOfClass:NSArray.class] ? notification.object : nil;
    if (events.count == 0) return;

    NSMutableSet<NSString *> *eventUserIds = [NSMutableSet set];
    for (id event in events) {
        NSString *userId = nil;
        if ([event isKindOfClass:NSDictionary.class]) {
            userId = [event[@"userId"] description];
            if (userId.length == 0) userId = [event[@"uid"] description];
        } else if ([event respondsToSelector:@selector(userId)]) {
            userId = [event userId];
        }
        if (userId.length) [eventUserIds addObject:userId];
    }
    if (eventUserIds.count == 0) return;

    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.viewIfLoaded.window || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
        BOOL affectsVisibleConversation = NO;
        for (NSIndexPath *indexPath in self.tableView.indexPathsForVisibleRows) {
            if (indexPath.section != 0 || indexPath.row >= self.conversations.count) continue;
            FootChatConversationInfo *info = self.conversations[indexPath.row];
            if (info.conversation.type == Single_Type &&
                [eventUserIds containsObject:info.conversation.target]) {
                affectsVisibleConversation = YES;
                break;
            }
        }
        if (!affectsVisibleConversation) return;
        // 2026-12-08 WS type=3 事件已在 FootChatIMService 写入缓存，只刷新相关可见行，不再每个事件发一次 HTTP 查询。
        NSMutableArray<NSIndexPath *> *rows = [NSMutableArray array];
        for (NSIndexPath *indexPath in self.tableView.indexPathsForVisibleRows) {
            if (indexPath.section != 0 || indexPath.row >= self.conversations.count) continue;
            FootChatConversationInfo *info = self.conversations[indexPath.row];
            if (info.conversation.type == Single_Type && [eventUserIds containsObject:info.conversation.target]) {
                [rows addObject:indexPath];
            }
        }
        if (rows.count) [self.tableView reloadRowsAtIndexPaths:rows withRowAnimation:UITableViewRowAnimationNone];
    });
}

- (void)schedulePendingOnlineStateQuery {
    if (self.onlineStatePendingQueryScheduled) return;
    self.onlineStatePendingQueryScheduled = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        self.onlineStatePendingQueryScheduled = NO;
        if (!self.onlineStateQueryPending) return;
        self.onlineStateQueryPending = NO;
        [self queryVisibleConversationOnlineStates];
    });
}

- (void)queryVisibleConversationOnlineStates {
    if (self.onlineStateQueryInFlight || self.searchController.isActive || !self.isViewLoaded ||
        !self.viewIfLoaded.window || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;

    NSMutableArray<NSString *> *userIds = [NSMutableArray array];
    NSString *myUserId = [FootChatNetworkService sharedInstance].userId;
    for (NSIndexPath *indexPath in self.tableView.indexPathsForVisibleRows) {
        if (indexPath.section != 0 || indexPath.row >= self.conversations.count) continue;
        FootChatConversationInfo *info = self.conversations[indexPath.row];
        if (info.conversation.type != Single_Type) continue;
        NSString *target = info.conversation.target;
        if (!target.length || [target isEqualToString:myUserId] ||
            [target isEqualToString:@"group_message"] ||
            [target isEqualToString:@"customer_service"] ||
            [target isEqualToString:@"FireRobot"] ||
            [target isEqualToString:@"wfc_file_transfer"]) continue;
        if (![userIds containsObject:target]) [userIds addObject:target];
    }
    if (userIds.count == 0) return;

    self.onlineStateQueryInFlight = YES;
    [[AppService sharedAppService] queryOtherDevices:userIds
                                             success:^(NSArray<FootChatUserOnlineStateModel *> *onlineState) {
        dispatch_async(dispatch_get_main_queue(), ^{
            self.onlineStateQueryInFlight = NO;
            [[FootChatIMService sharedWFCIMService] putUseOnlineStates1:onlineState];
            [[NSNotificationCenter defaultCenter] postNotificationName:kUserOnlineStateUpdated object:onlineState];
            NSArray<NSIndexPath *> *visibleRows = self.tableView.indexPathsForVisibleRows;
            if (visibleRows.count) {
                [self.tableView reloadRowsAtIndexPaths:visibleRows withRowAnimation:UITableViewRowAnimationNone];
            }
            if (self.onlineStateQueryPending) {
                [self schedulePendingOnlineStateQuery];
            }
        });
    } error:^(int errCode, NSString *message) {
        dispatch_async(dispatch_get_main_queue(), ^{
            self.onlineStateQueryInFlight = NO;
            if (self.onlineStateQueryPending) {
                [self schedulePendingOnlineStateQuery];
            }
        });
    }];
}

- (void)refreshList {
    self.conversationSnapshotRevision++;
    [[FootChatConversationDeleteManager shared] cleanupExpiredGroupMessagesIfNeeded];
    NSArray *snapshot = [[FootChatIMService sharedWFCIMService] getConversationInfos:@[@(Single_Type), @(Group_Type), @(Channel_Type), @(SecretChat_Type), @(Chatroom_Type), @(Things_Type)] lines:@[@(0)]];
    [self applyConversationSnapshot:snapshot];
}

- (void)applyConversationSnapshot:(NSArray<FootChatConversationInfo *> *)snapshot {
    self.conversations = [snapshot mutableCopy];
    //删除7天/30天的
    for (NSInteger i = self.conversations.count - 1; i >= 0; i--) {
        FootChatConversationInfo *conv = self.conversations[i];
        BOOL isdelete = [[FootChatConversationDeleteManager shared] shouldDeleteScheduleWithTarget:conv.conversation.target];
        if (isdelete) {
            [[FootChatIMService sharedWFCIMService] clearUnreadStatus:conv.conversation];
            [[FootChatIMService sharedWFCIMService] removeConversation:conv.conversation clearMessage:YES];
            [self.conversations removeObjectAtIndex:i];
        }
    }
    
    [self updateBadgeNumber];
    [self.tableView reloadData];
}

// 在后台重新读会话列表，读完（或确认内存列表已是最新）后在主线程回调。
// 用于补拉结束后的未读同步、返回列表等：原来这些地方直接调 refreshList，在主线程同步读整张会话表，
// 会话 / 未读多时卡几秒（Rustrak QXQ-IOS-1-1：syncUnreadStatusAfterLoadWsEnd → refreshList → getConversationInfos）。
// completion 的参数：YES = 当前 self.conversations 可用；NO = 账号或数据库已切换，应放弃。
// 点开会话时，库里的未读已清掉；同时把内存列表里这一行的未读清零并刷新这一行和角标。
// 原来靠返回列表时 viewWillAppear 同步重读整张表来更新；现在返回时是后台读，这里先改内存，返回时立即是对的。
- (void)qxq_markOpenedConversationRead:(FootChatConversationInfo *)info atIndexPath:(NSIndexPath *)indexPath {
    if (info.unreadCount.unread == 0 && info.unreadCount.unreadMention == 0 && info.unreadCount.unreadMentionAll == 0) return;
    info.unreadCount = [FootChatUnreadCount countOf:0 mention:0 mentionAll:0];
    if (indexPath.row < [self.tableView numberOfRowsInSection:indexPath.section]) {
        [self.tableView reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationNone];
    }
    [self updateBadgeNumber];
}

- (void)onGroupNotificationPendingChanged {
    [self refreshListInBackgroundThen:nil];
}

- (void)refreshListInBackgroundThen:(void (^)(BOOL usable))completion {
    if (completion) {
        if (!self.conversationRefreshWaiting) self.conversationRefreshWaiting = [NSMutableArray array];
        [self.conversationRefreshWaiting addObject:[completion copy]];
    }
    [self requestConversationRefreshImmediately:YES];
}

// 仅消息驱动的刷新异步化；用户主动操作仍保留 refreshList 的同步语义。
// 一次最多一个读库任务，收到下一批只记一次待刷新，避免堆积后台查询。
- (void)scheduleReceivedMessageRefresh {
    [self requestConversationRefreshImmediately:NO];
}

- (void)requestConversationRefreshImmediately:(BOOL)immediate {
    self.receivedMessageRefreshPending = YES;
    self.receivedMessageRefreshImmediate |= immediate;
    if (self.receivedMessageRefreshInFlight) return;
    if (self.receivedMessageRefreshScheduled && !immediate) return;
    self.receivedMessageRefreshScheduled = YES;
    NSUInteger token = ++self.receivedMessageRefreshToken;
    NSTimeInterval delay = self.receivedMessageRefreshImmediate ? 0 :
        ([FootChatSocketService sharedInstance].processingRemoteHistory ? 2.0 : 0.5);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (token != self.receivedMessageRefreshToken) return;
        self.receivedMessageRefreshScheduled = NO;
        self.receivedMessageRefreshPending = NO;
        self.receivedMessageRefreshImmediate = NO;
        self.receivedMessageRefreshInFlight = YES;
        // 只有这次读库开始前登记的回调，才算拿到了"不早于请求时刻"的数据
        self.conversationRefreshInFlight = [self.conversationRefreshWaiting copy] ?: @[];
        [self.conversationRefreshWaiting removeAllObjects];
        NSUInteger revision = self.conversationSnapshotRevision;
        NSString *userId = [NSUserDefaults.standardUserDefaults stringForKey:@"savedUserId"];
        id databaseQueue = [WKDB sharedDB].dbQueue;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            @autoreleasepool {
                NSArray *snapshot = nil;
                if (databaseQueue == [WKDB sharedDB].dbQueue) {
                    snapshot = [[FootChatIMService sharedWFCIMService] getConversationInfos:
                        @[@(Single_Type), @(Group_Type), @(Channel_Type), @(SecretChat_Type), @(Chatroom_Type), @(Things_Type)] lines:@[@(0)]];
                }
                dispatch_async(dispatch_get_main_queue(), ^{
                    self.receivedMessageRefreshInFlight = NO;
                    BOOL sameContext = databaseQueue == [WKDB sharedDB].dbQueue &&
                        [userId isEqualToString:[NSUserDefaults.standardUserDefaults stringForKey:@"savedUserId"]];
                    BOOL applied = NO;
                    if (snapshot && sameContext && revision == self.conversationSnapshotRevision) {
                        [self applyConversationSnapshot:snapshot];
                        applied = YES;
                    }
                    // 回调：applied=YES 表示列表刚用这次读库结果刷新；
                    // applied=NO 且同一账号，说明读库期间列表已被别的操作更新（revision 变了），内存列表不比这次旧，调用方可直接用；
                    // 切换了账号 / 数据库时 sameContext=NO，回调方自行判断后放弃。
                    NSArray *callbacks = self.conversationRefreshInFlight;
                    self.conversationRefreshInFlight = nil;
                    for (void (^cb)(BOOL) in callbacks) cb(applied || sameContext);
                    if (self.receivedMessageRefreshPending) [self scheduleReceivedMessageRefresh];
                });
            }
        });
    });
}

- (void)scrollToLatestUnreadConversation {
    if (!self.isViewLoaded) {
        return;
    }

    if (self.searchController.isActive) {
        [self.searchController.searchBar resignFirstResponder];
        self.searchController.active = NO;
    }

    [self refreshList];

    NSInteger targetRow = NSNotFound;
    for (NSInteger i = 0; i < self.conversations.count; i++) {
        FootChatConversationInfo *info = self.conversations[i];
        // 与会话列表的数字提示保持一致：免打扰会话仅显示红点，不参与数字未读定位。
        if (!info.isSilent && info.unreadCount.unread > 0) {
            targetRow = i;
            break;
        }
    }

    if (targetRow == NSNotFound || targetRow >= [self.tableView numberOfRowsInSection:0]) {
        return;
    }

    NSIndexPath *indexPath = [NSIndexPath indexPathForRow:targetRow inSection:0];
    [self.tableView scrollToRowAtIndexPath:indexPath atScrollPosition:UITableViewScrollPositionTop animated:YES];
}

- (void)onUserInfoUpdated:(NSNotification *)notification {
    if (self.searchController.active) {
        [self.tableView reloadData];
    }
}

- (void)onGroupInfoUpdated:(NSNotification *)notification {
    if (self.searchController.active) {
        [self.tableView reloadData];
    }
}

- (void)onChannelInfoUpdated:(NSNotification *)notification {
    if (self.searchController.active) {
        [self.tableView reloadData];
    }
}

- (void)onSendingMessageStatusUpdated:(NSNotification *)notification {
    if (self.searchController.active) {
        [self.tableView reloadData];
    } else {
        long messageId = [notification.object longValue];
        NSArray *dataSource = self.conversations;

        if (messageId == 0) {
            return;
        }

        BOOL found = NO;
        for (int i = 0; i < dataSource.count; i++) {
            FootChatConversationInfo *conv = dataSource[i];
            if (conv.lastMessage && conv.lastMessage.direction == MessageDirection_Send && conv.lastMessage.messageId == messageId) {
                conv.lastMessage = [[FootChatIMService sharedWFCIMService] getMessage:messageId];
                [self.tableView reloadRowsAtIndexPaths:@[[NSIndexPath indexPathForRow:i inSection:0]] withRowAnimation:UITableViewRowAnimationFade];
                found = YES;
            }
        }
        // 发送时 insertMessage 已建/更新会话行；这条消息不是列表里某行的最新消息时（新对话、或该对话不在顶部），
        // 重新读列表，让对话出现并移到最上面。刷新自带防抖，连续发送不会频繁读库。
        if (!found) {
            [self scheduleReceivedMessageRefresh];
        }
    }
}

- (void)onSecretChatStateChanged:(NSNotification *)notification {
    [self refreshList];
    [self refreshLeftButton];
}

- (void)onSecretMessageBurned:(NSNotification *)notification {
    [self refreshList];
    [self refreshLeftButton];
}

- (void)startChatAction:(id)sender {
    FootChatSeletedUserVC *pvc = [[FootChatSeletedUserVC alloc] init];
    pvc.type = Horizontal;
    UINavigationController *navi = [[UINavigationController alloc] initWithRootViewController:pvc];
    navi.modalPresentationStyle = UIModalPresentationFullScreen;
    __weak typeof(self)ws = self;
    pvc.selectResult = ^(NSArray<NSString *> *contacts) {
        [navi dismissViewControllerAnimated:NO completion:nil];
        if (contacts.count == 1) {
            FootChatMessageVC *mvc = [[FootChatMessageVC alloc] init];
            mvc.conversation = [FootChatConversation conversationWithType:Single_Type target:contacts[0] line:0];
            mvc.hidesBottomBarWhenPushed = YES;
            [ws.navigationController pushViewController:mvc animated:YES];
        } else {
            [self createGroup:contacts];
        }
    };
    
    [self.navigationController presentViewController:navi animated:YES completion:nil];
}

- (void)startSecretChatAction:(id)sender {
    FootChatSeletedUserVC *pvc = [[FootChatSeletedUserVC alloc] init];
    pvc.type = Horizontal;
    pvc.maxSelectCount = 1;
    UINavigationController *navi = [[UINavigationController alloc] initWithRootViewController:pvc];
    navi.modalPresentationStyle = UIModalPresentationFullScreen;
    __weak typeof(self)ws = self;
    pvc.selectResult = ^(NSArray<NSString *> *contacts) {
        [navi dismissViewControllerAnimated:NO completion:nil];
        if (contacts.count == 1) {
            [[FootChatIMService sharedWFCIMService] createSecretChat:contacts[0] success:^(NSString *targetId, int line) {
                FootChatMessageVC *mvc = [[FootChatMessageVC alloc] init];
                mvc.conversation = [FootChatConversation conversationWithType:SecretChat_Type target:targetId line:line];
                mvc.hidesBottomBarWhenPushed = YES;
                [ws.navigationController pushViewController:mvc animated:YES];
            } error:^(int error_code) {
                
            }];
        }
    };
    
    [self.navigationController presentViewController:navi animated:YES completion:nil];
}


- (void)createGroup:(NSArray<NSString *> *)contacts {
    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    __weak typeof(self) ws = self;
    NSMutableArray<NSString *> *memberIds = [contacts mutableCopy];
    if (![memberIds containsObject:userId]) {
        [memberIds insertObject:userId atIndex:0];
    }

    NSString *name;
    FootChatUserInfo *userInfo = [[FootChatUserStore sharedManager] getUserInfo:[memberIds objectAtIndex:0]];
    name = (userInfo.alias.length > 0 ? userInfo.alias : userInfo.displayName);
    if (userInfo.finalName.length > 0) {
        name = userInfo.finalName;
    }
    
    for (int i = 1; i < MIN(8, memberIds.count); i++) {
        userInfo = [[FootChatUserStore sharedManager] getUserInfo:[memberIds objectAtIndex:i]];
        NSString *name = (userInfo.alias.length > 0 ? userInfo.alias : userInfo.displayName);
        if (userInfo.finalName.length > 0) {
            name = userInfo.finalName;
        }
        if (name.length > 0) {
            if (name.length + name.length + 1 > 16) {
                name = [name stringByAppendingString:(_isChinese?@"等":@" Etc")];
                break;
            }
            name = [name stringByAppendingFormat:@",%@", name];
        }
    }
    if (name.length == 0) {
        name = _isChinese ? @"群聊" : @"Group chat";
    }
    
    NSString *extraStr = nil;
    [[FootChatIMService sharedWFCIMService] createGroup:nil name:name portrait:nil type:GroupType_Restricted groupExtra:nil members:memberIds memberExtra:extraStr notifyLines:@[@(0)] notifyContent:nil success:^(NSString *groupId) {
        NSLog(@"create group success");
        
        FootChatMessageVC *mvc = [[FootChatMessageVC alloc] init];
        mvc.conversation = [[FootChatConversation alloc] init];
        mvc.conversation.type = Group_Type;
        mvc.conversation.target = groupId;
        mvc.conversation.line = 0;
        
        mvc.hidesBottomBarWhenPushed = YES;
        [ws.navigationController pushViewController:mvc animated:YES];
    } error:^(int error_code) {
        NSLog(@"create group failure");
        [ws.view makeToast:(self->_isChinese?@"创建群组失败":@"Failed to create a group")
                    duration:2.0
                    position:CSToastPositionCenter];

    }];
}

- (void)addFriendsAction:(id)sender {
    UIViewController *addFriendVC = [[FootChatFriendRequestVC alloc] init];
    addFriendVC.hidesBottomBarWhenPushed = YES;
    [self.navigationController pushViewController:addFriendVC animated:YES];
}

- (void)listenChannelAction:(id)sender {
    // channel feature removed
}

- (void)scanQrCodeAction:(id)sender {
    if (gQrCodeDelegate) { // 走的delegate方法  - (void)scanQrCode:(UINavigationController *)navigator
        [gQrCodeDelegate scanQrCode:self.navigationController];
    }
}


- (void)updateConnectionStatus:(ConnectionStatus)status {
    [self updateTitle];
}

- (void)loadWsStart {
    self.unreadSyncScheduleToken += 1; // 取消开始前尚未执行的已读刷新。
    [FootChatSocketService sharedInstance].currentConnectionStatus = kConnectionStatusReceiving;
    [self updateTitle];
}

- (void)loadWsEnd {
    if ([FootChatSocketService sharedInstance].processingRemoteHistory) return;
    [FootChatSocketService sharedInstance].currentConnectionStatus = kConnectionStatusConnected;
    [self updateTitle];
    [self requestConversationRefreshImmediately:YES];
    [self remoteReadStatusChanged];
}

- (void)remoteReadStatusChanged {
    // 已读通知不能改变连接/同步状态；历史中的变化由真正的结束事件统一补查。
    if ([FootChatSocketService sharedInstance].processingRemoteHistory) return;
    self.unreadSyncScheduleToken += 1;
    NSUInteger currentToken = self.unreadSyncScheduleToken;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (currentToken != self.unreadSyncScheduleToken) {
            return;
        }
        if ([FootChatSocketService sharedInstance].processingRemoteHistory) return;
        [self syncUnreadStatusAfterLoadWsEnd];
    });
}

- (void)syncUnreadStatusAfterLoadWsEnd {
    if ([FootChatSocketService sharedInstance].processingRemoteHistory) return;
    if (self.isSyncingUnreadStatus) {
        return;
    }
    
    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    if (userId.length == 0) {
        return;
    }
    if (self.unreadSyncWaitingSnapshot) return; // 已在等后台读库，读完会统一处理

    // 先在后台重新读会话列表，读完再在主线程筛选需要同步的会话。
    // 原来这里直接 [self refreshList]，在主线程同步读整张会话表（含每个会话最后一条消息解析、未读计数），
    // 补拉离线消息刚结束、会话和未读最多时卡 3~6 秒（Rustrak QXQ-IOS-1-1）。
    self.unreadSyncWaitingSnapshot = YES;
    __weak typeof(self) ws = self;
    [self refreshListInBackgroundThen:^(BOOL usable) {
        __strong typeof(ws) self = ws;
        if (!self) return;
        self.unreadSyncWaitingSnapshot = NO;
        if (!usable) return;
        // 等待期间又开始补拉历史，或已在同步、或切换了账号，都放弃这次（结束后会再触发）
        if ([FootChatSocketService sharedInstance].processingRemoteHistory || self.isSyncingUnreadStatus) return;
        if (![userId isEqualToString:[[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"]]) return;
        [self startUnreadStatusSyncWithUserId:userId];
    }];
}

// 用当前会话列表（刚在后台刷新过）筛选需要向服务器同步已读状态的单聊会话，分批请求
- (void)startUnreadStatusSyncWithUserId:(NSString *)userId {
    NSMutableArray<FootChatConversationInfo *> *pendingInfos = [NSMutableArray array];
    for (FootChatConversationInfo *info in self.conversations) {
        if (info.unreadCount.unread <= 0) {
            continue;
        }
        if (info.conversation.type != Single_Type) {
            continue;
        }
        if (info.conversation.type == Single_Type && [info.conversation.target isEqualToString:@"group_message"]) {
            continue;
        }
        if (!info.lastMessage || info.lastMessage.serverTime <= 0) {
            continue;
        }
        [pendingInfos addObject:info];
    }
    
    if (!pendingInfos.count) {
        return;
    }
    
    self.isSyncingUnreadStatus = YES;
    self.pendingUnreadStatusInfos = [pendingInfos copy];
    self.pendingUnreadStatusBatches = [NSMutableArray array];
    for (NSUInteger i = 0; i < pendingInfos.count; i += 50) {
        [self.pendingUnreadStatusBatches addObject:[pendingInfos subarrayWithRange:NSMakeRange(i, MIN(50, pendingInfos.count - i))]];
    }
    self.unreadStatusSyncUserId = userId;
    self.unreadStatusSyncIndex = 0;
    self.unreadStatusSyncInFlight = 0;
    self.unreadStatusSyncCompleted = 0;
    self.unreadStatusSyncGeneration++;
#if DEBUG
    NSLog(@"[Read status sync] begin count=%lu concurrency=4 batchSize=50", (unsigned long)pendingInfos.count);
#endif
    [self drainUnreadStatusRequests];
}

- (void)drainUnreadStatusRequests {
    if (!self.isSyncingUnreadStatus) return;
    NSString *userId = self.unreadStatusSyncUserId;
    if (![userId isEqualToString:[NSUserDefaults.standardUserDefaults stringForKey:@"savedUserId"]]) {
        self.unreadStatusSyncGeneration++;
        self.pendingUnreadStatusInfos = nil;
        self.pendingUnreadStatusBatches = nil;
        self.unreadStatusSyncInFlight = 0;
        self.isSyncingUnreadStatus = NO;
        return;
    }
    NSUInteger generation = self.unreadStatusSyncGeneration;
    __weak typeof(self) weakSelf = self;
    // 协议本身使用 tos 数组；每批最多 50，失败或缺失项只回退一次单条查询。
    while (self.unreadStatusSyncInFlight < 4 && self.unreadStatusSyncIndex < self.pendingUnreadStatusBatches.count) {
        NSArray<FootChatConversationInfo *> *infos = self.pendingUnreadStatusBatches[self.unreadStatusSyncIndex++];
        NSMutableArray *targets = [NSMutableArray arrayWithCapacity:infos.count];
        for (FootChatConversationInfo *info in infos) [targets addObject:info.conversation.target ?: @""];
        self.unreadStatusSyncInFlight++;
        [[AppService sharedAppService] queryChannelStatus:@{@"from": userId,
                                                            @"tos": targets}
                                                  success:^(NSDictionary * _Nonnull status) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [weakSelf completeUnreadStatusBatch:generation status:status infos:infos];
            });
        } error:^(int errCode, NSString * _Nonnull message) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [weakSelf completeUnreadStatusBatch:generation status:nil infos:infos];
            });
        }];
    }
    if (self.unreadStatusSyncInFlight == 0 && self.unreadStatusSyncIndex == self.pendingUnreadStatusBatches.count) {
#if DEBUG
        NSLog(@"[Read status sync] end completed=%lu", (unsigned long)self.unreadStatusSyncCompleted);
#endif
        self.pendingUnreadStatusInfos = nil;
        self.pendingUnreadStatusBatches = nil;
        self.isSyncingUnreadStatus = NO;
        [self scheduleReceivedMessageRefresh];
    }
}

- (void)completeUnreadStatusBatch:(NSUInteger)generation status:(NSDictionary *)status infos:(NSArray<FootChatConversationInfo *> *)infos {
    if (generation != self.unreadStatusSyncGeneration || !self.isSyncingUnreadStatus) return;
    if (![self.unreadStatusSyncUserId isEqualToString:[NSUserDefaults.standardUserDefaults stringForKey:@"savedUserId"]]) {
        [self drainUnreadStatusRequests];
        return;
    }
    for (FootChatConversationInfo *info in infos) {
        id value = status[info.conversation.target];
        if ([value respondsToSelector:@selector(longLongValue)]) {
            // 只保存本会话的状态，避免把整批结果重复写入每个会话。
            [self handleConversationUnreadStatus:@{info.conversation.target:value} forInfo:info currentUserId:self.unreadStatusSyncUserId];
            self.unreadStatusSyncCompleted++;
        } else if (infos.count > 1) {
            [self.pendingUnreadStatusBatches addObject:@[info]];
        } else {
            // 与原单条查询失败语义一致：保留本地状态，不清空未读数。
            self.unreadStatusSyncCompleted++;
        }
    }
    if (self.unreadStatusSyncInFlight > 0) self.unreadStatusSyncInFlight--;
    [self drainUnreadStatusRequests];
}

- (void)handleConversationUnreadStatus:(NSDictionary *)status
                               forInfo:(FootChatConversationInfo *)info
                         currentUserId:(NSString *)userId {
    if (!status.count || !info.conversation || !info.lastMessage || userId.length == 0) {
        return;
    }
    
    [[FootChatConversationStore sharedManager] saveReadDict:status forConversation:info.conversation];
    
    long long readTime = 0;
    if (info.conversation.type == Single_Type) {
        readTime = [[status objectForKey:info.conversation.target] longLongValue];
    } else {
        readTime = [[status objectForKey:userId] longLongValue];
    }
    if (readTime <= 0) {
        return;
    }
    
    [[FootChatConversationStore sharedManager] syncReadTime:readTime forConversation:info.conversation];
}

- (void)historyProgressChanged:(NSNotification *)notification {
    [self updateTitle];
}

- (BOOL)showHistoryProgressTitleIfNeeded {
    FootChatSocketService *service = [FootChatSocketService sharedInstance];
    NSDictionary *snapshot = service.remoteHistoryProgress;
    if (![snapshot[@"state"] isEqualToString:@"running"] || !service.processingRemoteHistory) return NO;
    if (!self.historyProgressTitleView) {
        CGFloat width = MAX(120, MIN(260, CGRectGetWidth(UIScreen.mainScreen.bounds) - 160));
        self.historyProgressTitleView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, 44)];
        self.historyProgressLabel = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, width, 30)];
        self.historyProgressLabel.font = [UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightRegular];
        self.historyProgressLabel.textAlignment = NSTextAlignmentCenter;
        self.historyProgressLabel.adjustsFontSizeToFitWidth = YES;
        self.historyProgressLabel.minimumScaleFactor = 0.75;
        self.historyProgressLabel.textColor = [FootChatConfigManager globalManager].naviTextColor;
        [self.historyProgressTitleView addSubview:self.historyProgressLabel];
        self.historyProgressBar = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
        self.historyProgressBar.frame = CGRectMake(0, 34, width, 2);
        self.historyProgressBar.progressTintColor = [UIColor colorWithRed:0.27 green:0.78 blue:0.33 alpha:1];
        self.historyProgressBar.trackTintColor = [UIColor colorWithWhite:0.9 alpha:1];
        [self.historyProgressTitleView addSubview:self.historyProgressBar];
    }
    unsigned long long total = [snapshot[@"total"] unsignedLongLongValue];
    unsigned long long processed = [snapshot[@"processed"] unsignedLongLongValue];
    NSString *title = _isChinese ? @"同步消息中" : @"Syncing messages";
    if (total > 0) {
        self.historyProgressLabel.text = [NSString stringWithFormat:@"%@ %llu/%llu", title, MIN(processed, total), total];
        // The total may include live interleaving/replays. Only the existing finish path ends synchronization.
        [self.historyProgressBar setProgress:MIN(0.99, (double)processed / (double)total) animated:YES];
    } else {
        self.historyProgressLabel.text = [NSString stringWithFormat:@"%@ %llu", title, processed];
        [self.historyProgressBar setProgress:0 animated:NO];
    }
    self.historyProgressTitleView.accessibilityLabel = self.historyProgressLabel.text;
    self.navigationItem.titleView = self.historyProgressTitleView;
    return YES;
}

- (void)updateTitle {
    if ([self showHistoryProgressTitleIfNeeded]) return;
    UIView *title;
    ConnectionStatus status = [FootChatSocketService sharedInstance].currentConnectionStatus;
    if (status != kConnectionStatusConnecting && status != kConnectionStatusReceiving) {
        UILabel *navLabel = [[UILabel alloc] initWithFrame:CGRectMake([UIScreen mainScreen].bounds.size.width/2 - 40, 0, 80, 44)];
        
        switch (status) {
            case kConnectionStatusLogout:
                navLabel.text = _isChinese ? @"未登录" : @"Not logged in";
                break;
            case kConnectionStatusConnected: {
                int count = 0;
                for (FootChatConversationInfo *info in self.conversations) {
                    if (!info.isSilent) {
                        count += info.unreadCount.unread;
                    }
                }
                if (count) {
//                    navLabel.text = UNString(@"信息 (%d)", count);
                } else {
//                    navLabel.text = @"消息";
                }
            }
                break;
                
            default:
            case kConnectionStatusUnconnected: {
                navLabel.text = LLLLLL(@"NotConnect");
                // 2026-11-28 原来点"未连接"没有任何处理。现在点击立即重连（不等自动重连的间隔）。
                navLabel.userInteractionEnabled = YES;
                UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onTapNotConnectedTitle:)];
                [navLabel addGestureRecognizer:tap];
            }
                break;
        }
        
        navLabel.textColor = [FootChatConfigManager globalManager].naviTextColor;
        navLabel.font = [UIFont fontWithName:@"Helvetica-Bold" size:18];
        
        navLabel.textAlignment = NSTextAlignmentCenter;
        title = navLabel;
    } else {
        UIView *continer = [[UIView alloc] initWithFrame:CGRectMake([UIScreen mainScreen].bounds.size.width/2 - 60, 0, 120, 44)];
        UILabel *navLabel = [[UILabel alloc] initWithFrame:CGRectMake(40, 2, 80, 40)];
        if (status == kConnectionStatusConnecting) {
            navLabel.text = LLLLLL(@"Connecting");
        } else {
            navLabel.text = LLLLLL(@"Synching");
        }
        
        navLabel.textColor = [FootChatConfigManager globalManager].naviTextColor;
        navLabel.font = [UIFont fontWithName:@"Helvetica-Bold" size:18];
        [continer addSubview:navLabel];
        
        UIActivityIndicatorView *indicatorView = [[UIActivityIndicatorView alloc]initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleWhite];
        indicatorView.center = CGPointMake(20, 21);
        [indicatorView startAnimating];
        indicatorView.color = [FootChatConfigManager globalManager].naviTextColor;
        [continer addSubview:indicatorView];
        title = continer;
    }
    self.navigationItem.titleView = title;
}
- (void)onTapNotConnectedTitle:(UITapGestureRecognizer *)tap {
    [[FootChatSocketService sharedInstance] reconnectNow];
}

- (void)onConnectionStatusChanged:(NSNotification *)notification {
    ConnectionStatus status = [notification.object intValue];
    [self updateConnectionStatus:status];
    [self updatePcSession];
}
/** 拉黑用户收到的消息
{
    content =     {
        mediaType = 0;
        searchableContent = block;
        type = 1050;
    };
    conversation =     {
        line = 0;
        target = FireRobot;
        type = 0;
    };
    direction = 1;
    localExtra = "";
    messageId = 0;
    messageUid = 436796618434412673;
    sender = FireRobot;
    serverTime = 1723016858247;
    status = 5;
    toUsers =     (
    );
}
 */
- (void)onReceiveMessages:(NSNotification *)notification { // 拉黑走这儿了、
    NSArray<FootChatMessage *> *messages = notification.object;
    BOOL isBlock = NO;
    for (FootChatMessage *msg in messages) {
        if ([msg.content.class isEqual:NSClassFromString(@"FootChatUnknownMessageContent")]) {
            FootChatUnknownMessageContent *content = (FootChatUnknownMessageContent *)msg.content;
            if (content.orignalType == 1050) { // 拉黑用户的消息 - 执行退出登录操作
                isBlock = YES;
                break;
            }
        }
    }
    if (isBlock) { // 被拉黑  退出登录
        // 2026-11-27 先调 /logout 再删令牌：请求头在调用时读取 savedToken，原来先删后调，/logout 不带令牌，
        // 后端不知道是谁退出，推送不解绑，退出后仍收到推送。
        [CommonHelper.main loyout];
        [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"savedName"];
        [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"savedToken"];
        [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"savedUserId"];
        [[AppService sharedAppService] clearAppServiceAuthInfos];
        [[OrgService sharedOrgService] clearOrgServiceAuthInfos];
        [[NSUserDefaults standardUserDefaults] synchronize];
        //退出后就不需要推送了，第一个参数为YES
        //如果希望再次登录时能够保留历史记录，第二个参数为NO。如果需要清除掉本地历史记录第二个参数用YES
        [[FootChatNetworkService sharedInstance] disconnect:YES clearSession:NO];
        [[FootChatSocketService sharedInstance] disconnect:YES clearSession:NO];
        return;
    }
    if ([messages count]) {
        [self scheduleReceivedMessageRefresh];
//        [self refreshLeftButton];
    }
}

- (void)onMessageUpdated:(NSNotification *)notification {
    [self scheduleReceivedMessageRefresh];
//    [self refreshLeftButton];
}

- (void)onSettingUpdated:(NSNotification *)notification {
    [self scheduleReceivedMessageRefresh];
    [self refreshLeftButton];
    [self updatePcSession];
}

- (void)onRecallMessages:(NSNotification *)notification {
    [self scheduleReceivedMessageRefresh];
    [self refreshLeftButton];
}

- (void)onDeleteMessages:(NSNotification *)notification {
    [self scheduleReceivedMessageRefresh];
    [self refreshLeftButton];
}


- (void)onClearAllUnread:(NSNotification *)notification {
    if ([notification.object intValue] == 0) {
        [[FootChatIMService sharedWFCIMService] clearAllUnreadStatus];
        
        [self refreshList];
        [self refreshLeftButton];
    }
}

- (void)updateBadgeNumber {
    // 删除会话等操作会直接修改内存列表，也必须让先前的异步快照失效。
    self.conversationSnapshotRevision++;
    AppDelegate *appDelegate = (AppDelegate *)UIApplication.sharedApplication.delegate;
    NSInteger count = [appDelegate updateBadgeNumberWithConversations:self.conversations];
    [self.tabBarController.tabBar showBadgeOnItemIndex:0 badgeValue:count];
    [self updateTitle];
}

- (void)updatePcSession {
    NSArray<FootChatPCOnlineInfo *> *onlines = [[FootChatIMService sharedWFCIMService] getPCOnlineInfos];
    
    if (@available(iOS 11.0, *)) {
        if (onlines.count && [FootChatSocketService sharedInstance].currentConnectionStatus == kConnectionStatusConnected) {
//            self.tableView.tableHeaderView = self.pcSessionView;
            if (![[NSUserDefaults standardUserDefaults] boolForKey:@"wfc_uikit_had_pc_session"]) {
                [[NSUserDefaults standardUserDefaults] setBool:YES forKey:@"wfc_uikit_had_pc_session"];
                [[NSUserDefaults standardUserDefaults] synchronize];
            }
        } else {
//            self.tableView.tableHeaderView = nil;
        }
    } else {
    }
    
}

- (void)didReceiveMemoryWarning {
    [super didReceiveMemoryWarning];
}

-(void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [self refreshLeftButton];
    
    if ([KxMenu isShowing]) {
        [KxMenu dismissMenu];
    }
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (@available(iOS 13.0, *)) {
        if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
            [self.tableView reloadData];
        }
    }
}


- (void)refreshLeftButton {
    dispatch_async(dispatch_get_main_queue(), ^{
//        FootChatUnreadCount *unreadCount = [[FootChatIMService sharedWFCIMService] getUnreadCount:@[@(Single_Type), @(Group_Type), @(Channel_Type), @(SecretChat_Type)] lines:@[@(0)]];
//        NSUInteger count = unreadCount.unread;
//        
//        NSString *title = nil;
//        if (count > 0 && count < 1000) {
//            title = UNString(@"返回(%ld)", count);
//        } else if (count >= 1000) {
//            title = @"返回...";
//        } else {
//            title = WFCString(@"Back");
//        }
//        UIBarButtonItem *item = [[UIBarButtonItem alloc] init];
//        item.title = title;
//        
//        self.navigationItem.backBarButtonItem = item;
    });
}

- (UIView *)pcSessionView {
    if (!_pcSessionView) {
        BOOL darkMode = NO;
        if (@available(iOS 13.0, *)) {
            if(UITraitCollection.currentTraitCollection.userInterfaceStyle == UIUserInterfaceStyleDark) {
                darkMode = YES;
            }
        }
        UIColor *bgColor;
        if (darkMode) {
            bgColor = [FootChatConfigManager globalManager].backgroudColor;
        } else {
            bgColor = [UIColor colorWithRed:0.9 green:0.9 blue:0.9 alpha:1.f];
        }
        
        _pcSessionView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, 40)];
        [_pcSessionView setBackgroundColor:bgColor];
        UIImageView *iv = [[UIImageView alloc] initWithFrame:CGRectMake(20, 4, 32, 32)];
        iv.image = [FootChatImage imageNamed:@"pc_session"];
        [_pcSessionView addSubview:iv];
        self.pcSessionLabel = [[UILabel alloc] initWithFrame:CGRectMake(68, 10, self.view.bounds.size.width - 68 - 16, 20)];
        self.pcSessionLabel.font = [UIFont systemFontOfSize:16];
        [_pcSessionView addSubview:self.pcSessionLabel];
        _pcSessionView.userInteractionEnabled = YES;
        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onTapPCBar:)];
        [_pcSessionView addGestureRecognizer:tap];
    }
    NSArray<FootChatPCOnlineInfo *> *infos = [[FootChatIMService sharedWFCIMService] getPCOnlineInfos];
    self.pcSessionLabel.text = nil;
    if (infos.count) {
        if (infos[0].platform == PlatformType_Windows) {
            self.pcSessionLabel.text = [NSString stringWithFormat:@"Windows %@", _isChinese?@"已登录":@"logged in"];
        } else if(infos[0].platform == PlatformType_OSX) {
            self.pcSessionLabel.text = [NSString stringWithFormat:@"Mac %@", _isChinese?@"已登录":@"logged in"];
        } else if(infos[0].platform == PlatformType_Linux) {
            self.pcSessionLabel.text = [NSString stringWithFormat:@"Linux %@", _isChinese?@"已登录":@"logged in"];
        } else if(infos[0].platform == PlatformType_WEB) {
            self.pcSessionLabel.text = [NSString stringWithFormat:@"Web %@", _isChinese?@"已登录":@"logged in"];
        } else if(infos[0].platform == PlatformType_WX) {
            self.pcSessionLabel.text = [NSString stringWithFormat:_isChinese?@"小程序已登录":@"The applet is logged in"];
        } else if(infos[0].platform == PlatformType_iPad) {
            self.pcSessionLabel.text = [NSString stringWithFormat:@"iPad %@", _isChinese?@"已登录":@"logged in"];
        } else if(infos[0].platform == PlatformType_APad) {
            self.pcSessionLabel.text = [NSString stringWithFormat:_isChinese?@"安卓平板已登录":@"Android tablet logged in"];
        }
        if(self.pcSessionLabel.text.length && [[FootChatIMService sharedWFCIMService] isMuteNotificationWhenPcOnline]) {
            self.pcSessionLabel.text = [self.pcSessionLabel.text stringByAppendingFormat:@"，%@", _isChinese?@"手机通知已关闭":@"Cell phone notifications turned off"];
        }
    }
    
    return _pcSessionView;
}

- (void)onTapPCBar:(id)sender {
    NSArray<FootChatPCOnlineInfo *> *onlines = [[FootChatIMService sharedWFCIMService] getPCOnlineInfos];
    if ([[FootChatConfigManager globalManager].appServiceProvider respondsToSelector:@selector(showPCSessionViewController:pcClient:)]) {
        [[FootChatConfigManager globalManager].appServiceProvider showPCSessionViewController:self pcClient:[onlines objectAtIndex:0]];
    }
    
}

#pragma mark - Table view data source
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    int sec = 0;
    if (self.searchFriendList.count) {
        sec++;
    }
    
    if (self.searchGroupList.count) {
        sec++;
    }
    
    if (self.searchConversationList.count) {
        sec++;
    }
    
    if (sec == 0) {
        sec = 1;
    }
    return sec;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (self.searchController.active) {
        int sec = 0;
        if (self.searchFriendList.count) {
            sec++;
            if (section == sec-1) {
                if (self.isSearchFriendListExpansion) {
                    return self.searchFriendList.count;
                } else {
                    if (self.searchFriendList.count > 2) {
                        return 3;
                    } else {
                        return self.searchFriendList.count;
                    }
                }
            }
        }
        
        if (self.searchGroupList.count) {
            sec++;
            if (section == sec-1) {
                if (self.isSearchGroupListExpansion) {
                    return self.searchGroupList.count;
                } else {
                    if (self.searchGroupList.count > 2) {
                        return 3;
                    } else {
                        return self.searchGroupList.count;
                    }
                }
            }
        }
        
        if (self.searchConversationList.count) {
            sec++;
            if (sec-1 == section) {
                
                if (self.isSearchConversationListExpansion) {
                    return self.searchConversationList.count;
                } else {
                    if (self.searchConversationList.count > 2) {
                        return 3;
                    } else {
                        return self.searchConversationList.count;
                    }
                }
            }
        }
        
        return 0;
    } else {
        return self.conversations.count;
    }
}


- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (self.searchController.active) {
        int sec = 0;
        if (self.searchFriendList.count) {
            sec++;
            if (indexPath.section == sec-1) {
                if (self.isSearchFriendListExpansion) {
                    FootChatUIKitContactTVCell *cell = [tableView dequeueReusableCellWithIdentifier:@"friendCell"];
                    if (cell == nil) {
                        cell = [[FootChatUIKitContactTVCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"friendCell"];
                    }
                    cell.isHiddenLine = YES;
                    cell.big = NO;
                    cell.separatorInset = UIEdgeInsetsMake(0, 68, 0, 0);
                    [cell setUserId:self.searchFriendList[indexPath.row].userId groupId:nil];
                    return cell;
                } else {
                    if (indexPath.row == 2) {
                        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"expansion" forIndexPath:indexPath];
                        cell.textLabel.textColor = [UIColor colorWithHexString:@"5b6e8e"];
                        if (_isChinese) {
                            cell.textLabel.text = [NSString stringWithFormat:@"点击展开剩余%lu项", self.searchFriendList.count - 2];
                        }else {
                            cell.textLabel.text = [NSString stringWithFormat:@"Click to expand the remaining %lu item", self.searchFriendList.count - 2];
                        }
                        cell.textLabel.font = [UIFont pingFangSCWithWeight:FontWeightStyleRegular size:12];
                        return cell;
                    } else {
                        FootChatUIKitContactTVCell *cell = [tableView dequeueReusableCellWithIdentifier:@"friendCell"];
                        if (cell == nil) {
                            cell = [[FootChatUIKitContactTVCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"friendCell"];
                        }
                        cell.isHiddenLine = YES;
                        cell.big = NO;
                        if (indexPath.row == 1) {
                            cell.separatorInset = UIEdgeInsetsMake(0, 0, 0, 0);
                        } else {
                            cell.separatorInset = UIEdgeInsetsMake(0, 68, 0, 0);
                            
                        }
                        [cell setUserId:self.searchFriendList[indexPath.row].userId groupId:nil];
                        return cell;
                    }
                }
                
            }
        }
        if (self.searchGroupList.count) {
            sec++;
            if (indexPath.section == sec-1) {
                
                if (self.isSearchGroupListExpansion) {
                    FootChatSearchGroupTVCell *cell = [tableView dequeueReusableCellWithIdentifier:@"groupCell"];
                    if (cell == nil) {
                        cell = [[FootChatSearchGroupTVCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"groupCell"];
                    }
                    cell.separatorInset = UIEdgeInsetsMake(0, 68, 0, 0);
                    
                    cell.groupSearchInfo = self.searchGroupList[indexPath.row];
                    return cell;
                } else {
                    if (indexPath.row == 2) {
                        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"expansion" forIndexPath:indexPath];
                        cell.textLabel.textColor = [UIColor colorWithHexString:@"5b6e8e"];
                        if (_isChinese) {
                            cell.textLabel.text = [NSString stringWithFormat:@"点击展开剩余%lu项", self.searchGroupList.count - 2];
                        }else {
                            cell.textLabel.text = [NSString stringWithFormat:@"Click to expand the remaining %lu item", self.searchGroupList.count - 2];
                        }
                        cell.textLabel.font = [UIFont pingFangSCWithWeight:FontWeightStyleRegular size:12];
                        return cell;
                    } else {
                        FootChatSearchGroupTVCell *cell = [tableView dequeueReusableCellWithIdentifier:@"groupCell"];
                        if (cell == nil) {
                            cell = [[FootChatSearchGroupTVCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"groupCell"];
                        }
                        if (indexPath.row == 1) {
                            cell.separatorInset = UIEdgeInsetsMake(0, 0, 0, 0);
                            
                        } else {
                            cell.separatorInset = UIEdgeInsetsMake(0, 68, 0, 0);
                            
                        }
                        cell.groupSearchInfo = self.searchGroupList[indexPath.row];
                        return cell;
                    }
                }
                
            }
        }
        if (self.searchConversationList.count) {
            sec++;
            if (sec-1 == indexPath.section) {
                if (self.isSearchConversationListExpansion) {
                    FootChatUIKitConversationTVCell *cell = [tableView dequeueReusableCellWithIdentifier:@"searchConversationCell"];
                    if (cell == nil) {
                        cell = [[FootChatUIKitConversationTVCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"searchConversationCell"];
                    }
                    cell.separatorInset = UIEdgeInsetsMake(0, 68, 0, 0);
                    cell.big = NO;
                    
                    cell.searchInfo = self.searchConversationList[indexPath.row];
                    return cell;
                } else {
                    if (indexPath.row == 2) {
                        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"expansion" forIndexPath:indexPath];
                        cell.textLabel.textColor = [UIColor colorWithHexString:@"5b6e8e"];
                        if (_isChinese) {
                            cell.textLabel.text = [NSString stringWithFormat:@"点击展开剩余%lu项", self.searchConversationList.count - 2];
                        }else {
                            cell.textLabel.text = [NSString stringWithFormat:@"Click to expand the remaining %lu item", self.searchConversationList.count - 2];
                        }
                        cell.textLabel.font = [UIFont pingFangSCWithWeight:FontWeightStyleRegular size:12];
                        return cell;
                    } else {
                        FootChatUIKitConversationTVCell *cell = [tableView dequeueReusableCellWithIdentifier:@"searchConversationCell"];
                        if (cell == nil) {
                            cell = [[FootChatUIKitConversationTVCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"searchConversationCell"];
                        }
                        if (indexPath.row == 1) {
                            cell.separatorInset = UIEdgeInsetsMake(0, 0, 0, 0);
                            
                        } else {
                            cell.separatorInset = UIEdgeInsetsMake(0, 68, 0, 0);
                            
                        }                           cell.big = NO;
                        
                        cell.searchInfo = self.searchConversationList[indexPath.row];
                        return cell;
                    }
                }
                
            }
        }
        
        return nil;
    } else {
//        FootChatUIKitConversationTVCell *cell = [tableView dequeueReusableCellWithIdentifier:@"conversationCell"];
//        if (cell == nil) {
//            cell = [[FootChatUIKitConversationTVCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"conversationCell"];
//        }
//        cell.big = YES;
//        cell.separatorInset = UIEdgeInsetsMake(0, 76, 0, 0);
//        cell.info = self.conversations[indexPath.row];
        FootChatConversationTVCell *cell = [tableView dequeueReusableCellWithIdentifier:@"FootChatConversationTVCell" forIndexPath:indexPath];
        cell.big = YES;
        
        FootChatConversationInfo *info = self.conversations[indexPath.row];
        cell.info = info;
        
        if (self.isNormalState) {
            cell.separatorInset = UIEdgeInsetsMake(0, 76, 0, 0);
            cell.stateButton.hidden = YES;
            cell.iconLeft.constant = 0.0;
            info.isSelect = NO;
        }else {
            cell.stateButton.hidden = NO;
            cell.iconLeft.constant = 29.0;
            info.isSelect = info.isSelect;
            cell.separatorInset = UIEdgeInsetsMake(0, (76+29), 0, 0);
        }
        cell.stateButton.selected = info.isSelect;
        return cell;
    }
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (self.searchController.active) {
        int sec = 0;
        if (self.searchFriendList.count) {
            sec++;
            if (indexPath.section == sec-1) {
                if (self.isSearchFriendListExpansion) {
                    return 60;
                } else {
                    if (indexPath.row == 2) {
                        return 40;
                    } else {
                        return 60;
                    }
                }
            }
        }
        
        if (self.searchGroupList.count) {
            sec++;
            if (indexPath.section  == sec-1) {
                if (self.isSearchGroupListExpansion) {
                    return 60;
                } else {
                    if (indexPath.row == 2) {
                        return 40;
                    } else {
                        return 60;
                    }
                }
            }
        }
        
        if (self.searchConversationList.count) {
            sec++;
            if (sec-1 == indexPath.section ) {
                
                if (self.isSearchConversationListExpansion) {
                    return 60;
                } else {
                    if (indexPath.row == 2) {
                        return 40;
                    } else {
                        return 60;
                    }
                }
            }
        }
        return 60;
    } else {
        return 72;
    }
}


- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    if (self.searchController.isActive) {
        
        if (self.searchConversationList.count + self.searchGroupList.count + self.searchFriendList.count > 0) {
            UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, self.tableView.frame.size.width, 32)];
            header.backgroundColor = [FootChatConfigManager globalManager].backgroudColor;
            
            UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(16, 0, self.tableView.frame.size.width, 32)];
            
            label.font = [UIFont pingFangSCWithWeight:FontWeightStyleRegular size:13];
            label.textColor = [UIColor colorWithHexString:@"0x828282"];
            label.textAlignment = NSTextAlignmentLeft;
            
            int sec = 0;
            if (self.searchFriendList.count) {
                sec++;
                if (section == sec-1) {
                    label.text = _isChinese ? @"联系人" : @"Contact person";
                }
            }
            
            if (self.searchGroupList.count) {
                sec++;
                if (section == sec-1) {
                    label.text = LLLLLL(@"Group");
                }
            }
            
            if (self.searchConversationList.count) {
                sec++;
                if (sec-1 == section) {
                    label.text = LLLLLL(@"Information");
                }
            }
            
            [header addSubview:label];
            return header;
        } else {
            UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, self.tableView.frame.size.width, 50)];
            return header;
        }
    } else {
        return nil;
    }
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    if (self.searchController.isActive) {
        return 32;
    }
    return 0;
}

// Override to support conditional editing of the table view.
- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath {
    // Return NO if you do not want the specified item to be editable.
    if (self.searchController.active) {
        return NO;
    }
    if (!self.isNormalState) {
        return NO;
    }
    return YES;
}

- (NSArray<UITableViewRowAction *> *)tableView:(UITableView *)tableView editActionsForRowAtIndexPath:(NSIndexPath *)indexPath {
    __weak typeof(self) ws = self;
    UITableViewRowAction *markAsUnread = [UITableViewRowAction rowActionWithStyle:UITableViewRowActionStyleNormal title:LLLLLL(@"MarkAsUnread") handler:^(UITableViewRowAction * _Nonnull action, NSIndexPath * _Nonnull indexPath) {
        [[FootChatIMService sharedWFCIMService] markAsUnRead:ws.conversations[indexPath.row].conversation syncToOtherClient:YES];
        [ws refreshList];
    }];
    UITableViewRowAction *clearUnread = [UITableViewRowAction rowActionWithStyle:UITableViewRowActionStyleNormal title:LLLLLL(@"MarkAsRead") handler:^(UITableViewRowAction * _Nonnull action, NSIndexPath * _Nonnull indexPath) {
        [[FootChatIMService sharedWFCIMService] clearUnreadStatus:ws.conversations[indexPath.row].conversation];
        [ws refreshList];
    }];
    
    UITableViewRowAction *delete = [UITableViewRowAction rowActionWithStyle:UITableViewRowActionStyleNormal title:LLLLLL(@"Delete") handler:^(UITableViewRowAction * _Nonnull action, NSIndexPath * _Nonnull indexPath) {
        [[FootChatConversationDeleteManager shared] deleteScheduleWithTarget:ws.conversations[indexPath.row].conversation.target];
        [[FootChatIMService sharedWFCIMService] clearUnreadStatus:ws.conversations[indexPath.row].conversation];
        [[FootChatIMService sharedWFCIMService] removeConversation:ws.conversations[indexPath.row].conversation clearMessage:YES];
        [ws.conversations removeObjectAtIndex:indexPath.row];
        //记录删除时间
        NSDate *now = [NSDate date];
        int64_t timestamp = (int64_t)([now timeIntervalSince1970] * 1000);
        NSString *myuserId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
        NSString *newkey = [NSString stringWithFormat:@"%@_%@",@"lastLoadRemoteMessageTs",myuserId];
        [[NSUserDefaults standardUserDefaults] setObject:[NSNumber numberWithLongLong:timestamp] forKey:newkey];
        [ws updateBadgeNumber];
        [tableView deleteRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationFade];
    }];
    
    UITableViewRowAction *setTop = [UITableViewRowAction rowActionWithStyle:UITableViewRowActionStyleNormal title:LLLLLL(@"Pinned") handler:^(UITableViewRowAction * _Nonnull action, NSIndexPath * _Nonnull indexPath) {
        FootChatConversation *conversation = ws.conversations[indexPath.row].conversation;
        [[AppService sharedAppService] updateConversationSetting:conversation top:@YES disableSound:nil success:^{
            [ws refreshList];
        } error:^(int errCode, NSString *message) {
            [ws.view makeToast:message duration:1.5 position:CSToastPositionCenter];
        }];

//        [[FootChatIMService sharedWFCIMService] setConversation:ws.conversations[indexPath.row].conversation top:1 success:^{
//            [ws refreshList];
//        } error:^(int error_code) {
//            MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:ws.view animated:NO];
//            hud.label.text = LLLLLL(@"UpdateFailure");
//            hud.mode = MBProgressHUDModeText;
//            hud.removeFromSuperViewOnHide = YES;
//            [hud hideAnimated:NO afterDelay:1.5];
//        }];
    }];
    
    UITableViewRowAction *setUntop = [UITableViewRowAction rowActionWithStyle:UITableViewRowActionStyleNormal title:LLLLLL(@"Unpinned") handler:^(UITableViewRowAction * _Nonnull action, NSIndexPath * _Nonnull indexPath) {
        FootChatConversation *conversation = ws.conversations[indexPath.row].conversation;
        [[AppService sharedAppService] updateConversationSetting:conversation top:@NO disableSound:nil success:^{
            [ws refreshList];
        } error:^(int errCode, NSString *message) {
            [ws.view makeToast:message duration:1.5 position:CSToastPositionCenter];
        }];

//        [[FootChatIMService sharedWFCIMService] setConversation:ws.conversations[indexPath.row].conversation top:0 success:^{
//            [ws refreshList];
//        } error:^(int error_code) {
//            MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:ws.view animated:NO];
//            hud.label.text = LLLLLL(@"UpdateFailure");
//            hud.mode = MBProgressHUDModeText;
//            hud.removeFromSuperViewOnHide = YES;
//            [hud hideAnimated:NO afterDelay:1.5];
//        }];
        
    }];
    
    setTop.backgroundColor = [UIColor purpleColor];
    setUntop.backgroundColor = [UIColor orangeColor];
    clearUnread.backgroundColor = [UIColor blueColor];
    markAsUnread.backgroundColor = [UIColor blueColor];
    
    if(self.conversations[indexPath.row].unreadCount.unread) {
        if (self.conversations[indexPath.row].isTop) {
            return @[delete, setUntop, clearUnread];
        } else {
            return @[delete, setTop, clearUnread];
        }
    } else {
        NSArray<FootChatMessage *> *readedMsgs = [[FootChatIMService sharedWFCIMService] getMessages:self.conversations[indexPath.row].conversation messageStatus:@[@(Message_Status_Readed), @(Message_Status_Played)] from:0 count:1 withUser:nil];
        if(readedMsgs.count) {
            if (self.conversations[indexPath.row].isTop) {
                return @[delete, setUntop, markAsUnread];
            } else {
                return @[delete, setTop, markAsUnread];
            }
        } else {
            if (self.conversations[indexPath.row].isTop) {
                return @[delete, setUntop];
            } else {
                return @[delete, setTop];
            }
        }
    }
};

- (void)scrollViewWillBeginDragging:(UIScrollView *)scrollView {
    if (self.searchController.active) {
        [self.searchController.searchBar resignFirstResponder];
    }
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    if (self.searchController.active) {
        int sec = 0;
        if (self.searchFriendList.count) {
            sec++;
            if (indexPath.section == sec-1) {
                if (!self.isSearchFriendListExpansion && indexPath.row == 2) {
                    self.isSearchFriendListExpansion = YES;
                    NSIndexSet *set = [NSIndexSet indexSetWithIndex:indexPath.section];
                    [self.tableView reloadSections:set withRowAnimation:UITableViewRowAnimationNone];
                } else {
                    FootChatMessageVC *mvc = [[FootChatMessageVC alloc] init];
                    FootChatUserInfo *info = self.searchFriendList[indexPath.row];
                    mvc.conversation = [[FootChatConversation alloc] init];
                    mvc.conversation.type = Single_Type;
                    mvc.conversation.target = info.userId;
                    mvc.conversation.line = 0;
                    
                    mvc.hidesBottomBarWhenPushed = YES;
                    [self.navigationController pushViewController:mvc animated:YES];
                }

            }
        }
        
        if (self.searchGroupList.count) {
            sec++;

            if (indexPath.section == sec-1) {
                if (!self.isSearchGroupListExpansion && indexPath.row == 2) {
                    self.isSearchGroupListExpansion = YES;
                      NSIndexSet *set = [NSIndexSet indexSetWithIndex:indexPath.section];
                      [self.tableView reloadSections:set withRowAnimation:UITableViewRowAnimationNone];
                } else {
                    FootChatMessageVC *mvc = [[FootChatMessageVC alloc] init];
                    FootChatGroupSearchInfo *info = self.searchGroupList[indexPath.row];
                    mvc.conversation = [[FootChatConversation alloc] init];
                    mvc.conversation.type = Group_Type;
                    mvc.conversation.target = info.groupInfo.target;
                    mvc.conversation.line = 0;
                    
                    mvc.hidesBottomBarWhenPushed = YES;
                    [self.navigationController pushViewController:mvc animated:YES];
                }

            }
        }
        
        if (self.searchConversationList.count) {
            sec++;


            if (sec-1 == indexPath.section) {
                if (!self.isSearchConversationListExpansion && indexPath.row == 2) {
                    self.isSearchConversationListExpansion = YES;
                    NSIndexSet *set = [NSIndexSet indexSetWithIndex:indexPath.section];
                    [self.tableView reloadSections:set withRowAnimation:UITableViewRowAnimationNone];
                } else {
                    FootChatConversationSearchInfo *info = self.searchConversationList[indexPath.row];
                         if (info.marchedCount == 1) {
                             FootChatMessageVC *mvc = [[FootChatMessageVC alloc] init];
                             [[FootChatIMService sharedWFCIMService] clearUnreadStatus:info.conversation];
                             mvc.conversation = info.conversation;
                             mvc.highlightMessageId = info.marchedMessage.messageId;
                             mvc.highlightText = info.keyword;
                             mvc.hidesBottomBarWhenPushed = YES;
                             [self.navigationController pushViewController:mvc animated:YES];
                         } else {
                             FootChatConversationSearchTableVC *mvc = [[FootChatConversationSearchTableVC alloc] init];
                             mvc.conversation = info.conversation;
                             mvc.keyword = info.keyword;
                             mvc.hidesBottomBarWhenPushed = YES;
                             [self.navigationController pushViewController:mvc animated:YES];
                         }
                }
     
            }
        }
    } else { // FootChatMessageVC
        if (self.isNormalState) {
            FootChatConversationInfo *info = self.conversations[indexPath.row];
            
            if ([info.conversation.target isEqualToString:@"group_message"]) { // 群通知
                [[FootChatIMService sharedWFCIMService] clearUnreadStatus:info.conversation];
                [self qxq_markOpenedConversationRead:info atIndexPath:indexPath];
                
                FootChatGroupNotificationVC *vc = FootChatGroupNotificationVC.new;
                vc.hidesBottomBarWhenPushed = YES;
                [self.navigationController pushViewController:vc animated:YES];
            }else {
                [[FootChatIMService sharedWFCIMService] clearUnreadStatus:info.conversation];
                [self qxq_markOpenedConversationRead:info atIndexPath:indexPath];
                FootChatMessageVC *mvc = [[FootChatMessageVC alloc] init];
                mvc.conversation = info.conversation;
                mvc.hidesBottomBarWhenPushed = YES;
                [self.navigationController pushViewController:mvc animated:YES];
            }
            return;
        }
        
        
        // 编辑时 才会走这儿
        FootChatConversationInfo *info = self.conversations[indexPath.row];
        info.isSelect = !info.isSelect;
        [tableView reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationNone];
        if (info.isSelect) {
            self.selectNum += 1;
            if (info.unreadCount.unread > 0) {
                self.unreadNum += 1;
            }
        }else {
            self.selectNum -= 1;
            if (info.unreadCount.unread > 0) {
                self.unreadNum -= 1;
            }
        }
    }
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    _searchController = nil;
    _searchConversationList       = nil;
}

#pragma mark - UISearchControllerDelegate
- (void)didPresentSearchController:(UISearchController *)searchController {
    _titleLabel.hidden = YES;
    self.searchKeyLabel.hidden = NO;
    self.searchController.view.frame = self.view.bounds;
    self.isSearchFriendListExpansion = NO;
    self.isSearchConversationListExpansion = NO;
    self.isSearchGroupListExpansion = NO;
    self.tabBarController.tabBar.hidden = YES;
    self.extendedLayoutIncludesOpaqueBars = YES;
    
    CGRect topBgViewFrame = _topBgView.frame;
    topBgViewFrame.size.height = _searchController.searchBar.frame.size.height;
    _topBgView.frame = topBgViewFrame;
}

- (void)willDismissSearchController:(UISearchController *)searchController {
    self.tabBarController.tabBar.hidden = NO;
    self.extendedLayoutIncludesOpaqueBars = NO;
}
- (void)didDismissSearchController:(UISearchController *)searchController {
    _titleLabel.hidden = NO;
    CGRect topBgViewFrame = _topBgView.frame;
    topBgViewFrame.size.height = 106.0;
    _topBgView.frame = topBgViewFrame;
    [self.tableView reloadData];
}

- (NSArray<FootChatUserInfo *> *)searchFriends:(NSString *)searchString {
    NSMutableArray<FootChatUserInfo *> *result = [[NSMutableArray alloc] init];
    if(searchString.length) {
        QOEUAPinyinUtility *pu = [[QOEUAPinyinUtility alloc] init];
        NSArray<FootChatUserInfo *> *dataArray = [[FootChatUserStore sharedManager] getUserInfos:[[FootChatUserStore sharedManager] getMyFriendList] inGroup:nil];
        BOOL isChinese = [pu isChinese:searchString];
        for (FootChatUserInfo *friend in dataArray) {
            if ([friend.displayName.lowercaseString containsString:searchString.lowercaseString] ||
                [friend.alias.lowercaseString containsString:searchString.lowercaseString] ||
                [friend.finalName.lowercaseString containsString:searchString.lowercaseString]) {
                [result addObject:friend];
            } else if(!isChinese) {
                if([pu isMatch:friend.displayName ofPinYin:searchString] ||
                   [pu isMatch:friend.alias ofPinYin:searchString] ||
                   [pu isMatch:friend.finalName ofPinYin:searchString]) {
                    [result addObject:friend];
                }
            }
        }
    }
    return result;
}

-(void)updateSearchResultsForSearchController:(UISearchController *)searchController {
    NSString *searchString = [self.searchController.searchBar text];
    if (searchString.length) {
        self.searchKeyLabel.hidden = YES;
        self.searchConversationList = [[FootChatIMService sharedWFCIMService] searchConversation:searchString inConversation:@[@(Single_Type), @(Group_Type), @(Channel_Type), @(SecretChat_Type)] lines:@[@(0)]];
        self.searchFriendList = [self searchFriends:searchString];
        self.searchGroupList = [[FootChatIMService sharedWFCIMService] searchGroups:searchString];
    } else {
        self.searchKeyLabel.hidden = YES;
        self.searchConversationList = nil;
        self.searchFriendList = nil;
        self.searchGroupList = nil;
    }
    
    [self.tableView reloadData];
}



- (UIView *)tableHeaderView:(NSString *)title searchBar:(UISearchBar *)searchBar {
    UIView *bgView = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, WIDTH, 106.0)];
    bgView.backgroundColor = UIColor.whiteColor;
    _topBgView = bgView;
    
    UILabel *titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(20.0, 12.0, WIDTH - 40.0, 35.0)];
    titleLabel.backgroundColor = UIColor.clearColor;
    titleLabel.textAlignment = NSTextAlignmentLeft;
    titleLabel.textColor = RGBA(0x222222);
    titleLabel.font = PINGFANG_M(23.0);
    titleLabel.text = title;
    [bgView addSubview:titleLabel];
    _titleLabel = titleLabel;
    
    UIView *bg2View = [[UIView alloc] initWithFrame:CGRectMake(0.0, CGRectGetMaxY(titleLabel.frame)+3.0, WIDTH, searchBar.frame.size.height)];
    bg2View.backgroundColor = UIColor.clearColor;
    [bgView addSubview:bg2View];
    
    [bg2View addSubview:searchBar];
    
    return bgView;
}

- (UILabel *)searchKeyLabel {
    if (!_searchKeyLabel) {
        _searchKeyLabel = [[UILabel alloc] initWithFrame:CGRectMake(0.0, NavigationHeight + 88.0, WIDTH, 30.0)];
        _searchKeyLabel.textAlignment = NSTextAlignmentCenter;
        _searchKeyLabel.textColor = RGBA(0x666666);
        _searchKeyLabel.text = _isChinese?@"支持搜索联系人、群聊、聊天记录":@"Search contacts, group chats, and chat records";
        _searchKeyLabel.font = PINGFANG_R(13.0);
        [self.view addSubview:_searchKeyLabel];
    }return _searchKeyLabel;
}





#pragma mark - 左上角的编辑 ---> 批量删除

- (void)setIsNormalState:(BOOL)isNormalState {
    _isNormalState = isNormalState;
    
    if (_isNormalState) { // 非编辑
        self.tabBarController.tabBar.hidden = NO;
        self.extendedLayoutIncludesOpaqueBars = NO;
        
        self.navigationItem.titleView.hidden = NO;
        
        self.navigationItem.leftBarButtonItem = nil;
//        UIButton *leftItem = [self itemTitle:@"编辑" action:@selector(editStart)];
        UIButton *leftItem = [self itemImage:@"eubnxowEdit" action:@selector(editStart)];
        self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithCustomView:leftItem];
        
        self.navigationItem.rightBarButtonItems = nil;
        UIBarButtonItem *addItem = [[UIBarButtonItem alloc] initWithCustomView:[self itemImage:@"eubnxowAddM" action:@selector(eubnxowAdd)]];
        UIBarButtonItem *serviceItem = [[UIBarButtonItem alloc] initWithCustomView:[self itemImage:@"con_service" action:@selector(con_service)]];
        //暂时隐藏客服
//        self.navigationItem.rightBarButtonItems = @[addItem, serviceItem];
        self.navigationItem.rightBarButtonItems = @[addItem];

        _searchController.searchBar.userInteractionEnabled = YES;
        
        _bottomView.hidden = YES;
        _bottomViewHeight.constant = 0.0;
        _bottomViewBottom.constant = 0.0;
    }else {
        self.tabBarController.tabBar.hidden = YES;
        self.extendedLayoutIncludesOpaqueBars = YES;
        
        self.navigationItem.titleView.hidden = YES;
        
        self.navigationItem.leftBarButtonItem = nil;
        
        self.navigationItem.rightBarButtonItem = nil;
        UIButton *righttem = [self itemTitle:LLLLLL(@"OK") action:@selector(editFinish)];
        righttem.titleLabel.font = PINGFANG_M(17);
        self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithCustomView:righttem];
        
        _searchController.searchBar.userInteractionEnabled = NO;
        
        _bottomView.hidden = NO;
        _bottomViewHeight.constant = 50.0;
        _bottomViewBottom.constant = -49.0;
    }
    self.selectNum = 0;
    _allSelectButton.selected = NO;
    _deleteButton.selected = NO;
}
// 点击编辑按钮、开始
- (void)editStart {
    self.isNormalState = NO;
    [self.tableView reloadData];
}
- (void)editFinish { // 点击完成按钮、恢复普通状态
    self.isNormalState = YES;
    [self.tableView reloadData];
}

- (void)setSelectNum:(NSInteger)selectNum {
    _selectNum = selectNum;
    
    if (_selectNum <= 0) {
        _titleLabel.text = LLLLLL(@"Message");
        _allSelectButton.selected = NO;
        _readButton.selected = NO;
        _readButton.userInteractionEnabled = NO;
        _deleteButton.selected = NO;
        _deleteButton.userInteractionEnabled = NO;
    }else {
        if (_isChinese) {
            _titleLabel.text = UNString(@"已选择%ld条",_selectNum);
        }else {
            _titleLabel.text = UNString(@"%ld has been selected",_selectNum);
        }
        _deleteButton.selected = YES;
        _deleteButton.userInteractionEnabled = YES;
        if (_selectNum == _conversations.count) {
            _allSelectButton.selected = YES;
        }else {
            _allSelectButton.selected = NO;
        }
    }
}
//conversations FootChatConversationInfo
- (IBAction)allSelect:(UIButton *)sender { // 全选按钮
    if (_conversations.count <= 0) {
        return;
    }
    sender.selected = !sender.selected;
    
    BOOL selected = NO;
    if (self.selectNum == _conversations.count) { // 已经被全选了、实现全部置空
        selected = NO;
        self.selectNum = 0;
    }else if (self.selectNum >= 0) { // 未被选择或者有部分被选择，那么点全选按钮后，实现全选
        selected = YES;
        self.selectNum = _conversations.count;
    }
    NSInteger unread = 0;
    for (FootChatConversationInfo *info in _conversations) {
        info.isSelect = selected;
        if (selected) {
            if (info.unreadCount.unread > 0) {
                unread += 1;
            }
        }
    }
    self.unreadNum = unread;
    [self.tableView reloadData];
}

- (IBAction)delete:(UIButton *)sender { // 删除按钮
    if (self.selectNum <= 0) {
        return;
    }
    UIAlertController * alertController = [UIAlertController alertControllerWithTitle:_isChinese?@"清空并删除":@"Clear and delete" message:(_isChinese?UNString(@"删除%ld条对话，同时清除聊天记录？", self.selectNum):UNString(@"Delete %ld conversations and clear the chat history?", self.selectNum)) preferredStyle:UIAlertControllerStyleAlert];
    UIAlertAction *cancelAction = [UIAlertAction actionWithTitle:LLLLLL(@"Cancel") style:UIAlertActionStyleCancel handler:^(UIAlertAction * _Nonnull action) {
    }];
    WS(weakself)
    UIAlertAction *okAction = [UIAlertAction actionWithTitle:LLLLLL(@"AlertButton") style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull action) {

        NSMutableArray<NSIndexPath *> *indexPaths = NSMutableArray.new;
        NSMutableArray<FootChatConversationInfo *> *infos = NSMutableArray.new;
        for (NSInteger i = 0; i < weakself.conversations.count; i ++) {
            FootChatConversationInfo *info = weakself.conversations[i];
            if (info.isSelect) {
                [[FootChatConversationDeleteManager shared] deleteScheduleWithTarget:info.conversation.target];
                [FootChatIMService.sharedWFCIMService removeConversation:info.conversation clearMessage:YES];
                if (info.unreadCount.unread > 0) {
                    [FootChatIMService.sharedWFCIMService clearUnreadStatus:info.conversation];
                }
                [infos addObject:info];
                [indexPaths addObject:[NSIndexPath indexPathForRow:i inSection:0]];
            }
        }
        if (infos.count > 0) {
            [weakself.conversations removeObjectsInArray:infos];
            [weakself.tableView deleteRowsAtIndexPaths:indexPaths withRowAnimation:UITableViewRowAnimationFade];
        }
        weakself.selectNum = 0;
        weakself.unreadNum = 0;
        [weakself updateBadgeNumber];
        
    }];
    [alertController addAction:cancelAction];
    [alertController addAction:okAction];
    [self presentViewController:alertController animated:YES completion:nil];
}


// 选中的未读消息数量
- (void)setUnreadNum:(NSInteger)unreadNum {
    _unreadNum = unreadNum;
    
    if (_unreadNum <= 0) { // 没有未读消息选中
        _readButton.selected = NO;
        _readButton.userInteractionEnabled = NO;
    }else {
        _readButton.selected = YES;
        _readButton.userInteractionEnabled = YES;
    }
}

- (IBAction)read:(UIButton *)sender { // 标记已读
//    NSInteger unread = 0;
    for (FootChatConversationInfo *info in _conversations) {
        if (info.isSelect) {
            if (info.unreadCount.unread > 0) {
//                unread += 1;
                [FootChatIMService.sharedWFCIMService clearUnreadStatus:info.conversation];
            }
        }
    }
    self.unreadNum = 0;
    [self refreshList]; // 这个方法会让列表所有已选中的变为未选中
}

// 进入人工客服界面
- (void)con_service {
    FootChatMessageVC *mvc = FootChatMessageVC.new;
    mvc.conversation = [FootChatConversation conversationWithType:Single_Type target:@"customer_service" line:0];
    mvc.hidesBottomBarWhenPushed = YES;
    [self.navigationController pushViewController:mvc animated:YES];
}

@end
