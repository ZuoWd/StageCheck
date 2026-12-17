//
//  FootChatContactsVC.m
//  WUHOIBDK
//
//  Created by Loooooo on 11/1/23.
//  Copyright © 2023 WildFireChat. All rights reserved.
//

#import "FootChatContactsVC.h"
#import "FootChatContactsTVCell.h"
#import <WFChatClient/FootChatSocketService.h>

#import "FootChatMessageAddPopView.h"

#import "FootChatAddFriendVC.h"
#import "FootChatSelectContactVC.h"

#import "FootChatNewFriendVC.h"
#import "FootChatMemberInfoVC.h"
#import "FootChatGroupVC.h"
#import "FootChatContactTagVC.h"


// 2026-12-04 与 PC 一致：通讯录名字 = 好友备注 > displayName，不用 finalName（服务端不及时更新）。
// 分组首字母和组内排序都用它，和格子显示的名字一致。
static NSString *QXQContactSortName(FootChatUserInfo *user) {
    if (user.alias.length) return user.alias;
    if (user.displayName.length) return user.displayName;
    if (user.finalName.length) return user.finalName;
    return LLLLLL(@"User"); // 2026-12-05 不显示 UID；仅用于分组排序，不写模型
}

@interface FootChatContactsVC ()<UITableViewDataSource, UISearchControllerDelegate, UITableViewDelegate, UITableViewDataSource, UISearchResultsUpdating>
{
    BOOL _isChinese;
}
@property (weak, nonatomic) IBOutlet UITableView *tableView;
@property (nonatomic, strong)NSMutableArray<FootChatUserInfo *> *dataArray;
@property (nonatomic, strong)NSMutableArray<NSString *> *selectedContacts;
// excludeBlacklisted 用：未过滤的全部好友、服务端黑名单 ID、是否已请求过黑名单
@property (nonatomic, copy)NSArray<FootChatUserInfo *> *allFriends;
@property (nonatomic, strong)NSSet<NSString *> *serverBlackIds;
@property (nonatomic, assign)BOOL blackListRequested;

@property (nonatomic, strong) NSMutableArray<FootChatUserInfo *> *searchList;
@property (nonatomic, strong)  UISearchController       *searchController;

@property(nonatomic, strong) NSMutableDictionary *resultDic;

@property(nonatomic, strong) NSDictionary *allFriendSectionDic;
@property(nonatomic, strong) NSArray *allKeys;

@property(nonatomic, assign)BOOL sorting;
@property(nonatomic, assign)BOOL needSort;
@property(nonatomic, strong)UIActivityIndicatorView *activityIndicator;

@property (nonatomic, strong) UIView *topBgView;
@property (nonatomic, strong) UILabel *titleLabel;

// 2026-12-08 在线状态只查可见行：在途标记、在途时又有新请求（滚动停止）则结束后补查一次
@property (nonatomic, assign) BOOL onlineStateQueryInFlight;
@property (nonatomic, assign) BOOL onlineStateQueryPending;

@end

static NSMutableDictionary *hanziStringDict = nil;
static NSString *wfcstar = @"☆";

// 进入通讯录页面时，向服务器取好友列表、好友申请角标的最小间隔（秒）。
// 间隔内只读本地库；好友变动的推送通知（kFriendListUpdated）不受此限制。
static const NSTimeInterval kContactsRemoteRefreshInterval = 60;

@implementation FootChatContactsVC {
    NSTimeInterval _lastRemoteFriendLoadTime;
    NSTimeInterval _lastBadgeQueryTime;
    BOOL _didLoadSelectList;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        
    }
    return self;
}
- (instancetype)initWithCoder:(NSCoder *)aDecoder {
    self = [super initWithCoder:aDecoder];
    if (self) {
    }
    return self;
}

- (instancetype)initWithNibName:(NSString *)nibNameOrNil bundle:(NSBundle *)nibBundleOrNil {
    self = [super initWithNibName:nibNameOrNil bundle:nibBundleOrNil];
    if (self) {
    }
    return self;
}

- (void)updateADFLanguage:(NSNotification *)noti {
    _isChinese = [CommonHelper.main isChinese];
    
    _titleLabel.text = LLLLLL(@"Contacts");
    [self.searchController.searchBar setPlaceholder:LLLLLL(@"Search")];
    
    if (noti != nil) {
        [_tableView reloadData];
    }
}
- (void)viewDidLoad {
    [super viewDidLoad];
    [self updateADFLanguage:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(updateADFLanguage:) name:kLanguageNoti object:nil];
    
    self.tableView.delegate = self;
    self.tableView.dataSource = self;
    if (@available(iOS 15, *)) {
        self.tableView.sectionHeaderTopPadding = 0;
    }
    self.tableView.autoresizingMask = UIViewAutoresizingFlexibleHeight | UIViewAutoresizingFlexibleWidth;
    self.tableView.tableHeaderView = nil;
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
//    self.tableView.separatorStyle = UITableViewCellSeparatorStyleSingleLine;
    self.tableView.sectionIndexColor = [UIColor colorWithHexString:@"0x4e4e4e"];
    [self.tableView registerNib:[UINib nibWithNibName:@"FootChatContactsTVCell" bundle:[NSBundle mainBundle]] forCellReuseIdentifier:@"FootChatContactsTVCell"];
    if (self.selectContact) {
        self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:LLLLLL(@"Cancel") style:UIBarButtonItemStyleDone target:self action:@selector(onLeftBarBtn:)];
        
        if(self.multiSelect) {
            self.selectedContacts = [[NSMutableArray alloc] init];
            [self updateRightBarBtn];
        }
    } else {
//      self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithImage:[FootChatImage imageNamed:@"nav_add_friend"] style:UIBarButtonItemStyleDone target:self action:@selector(onRightBarBtn:)];
        self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithCustomView:[self itemImage:@"eubnxowAddM" action:@selector(eubnxowAdd)]];
    }
    
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onUserInfoUpdated:) name:kUserInfoUpdated object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onContactsUpdated:) name:kFriendListUpdated object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(qxq_onPresenceResync:) name:kQXQPresenceResyncNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onRootOrganizationUpdated:) name:kRootOrganizationUpdated object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onMyOrganizationUpdated:) name:kMyOrganizationUpdated object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onOrganizationUpdated:) name:kOrganizationUpdated object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onUserExtraInfoUpdated:) name:kUserExtraInfoUpdated object:nil];
    
    _searchList = [NSMutableArray array];
    
    self.searchController = [[UISearchController alloc] initWithSearchResultsController:nil];
    self.searchController.searchResultsUpdater = self;
    self.searchController.delegate = self;
    self.searchController.dimsBackgroundDuringPresentation = YES;
    
    if (@available(iOS 13, *)) {
        self.searchController.searchBar.searchBarStyle = UISearchBarStyleDefault;
        UIImage* searchBarBg = [UIImage imageWithColor:RGBA(0xF6F6F6) size:CGSizeMake(self.view.frame.size.width - 15 * 2, 36) cornerRadius:10];
        [self.searchController.searchBar setSearchFieldBackgroundImage:searchBarBg forState:UIControlStateNormal];
    } else {
        [self.searchController.searchBar setValue:LLLLLL(@"Cancel") forKey:@"_cancelButtonText"];
    }
    if (@available(iOS 9.1, *)) {
        self.searchController.obscuresBackgroundDuringPresentation = NO;
    }
    [self.searchController.searchBar setPlaceholder:LLLLLL(@"Search")];

    if (self.tabBarController.selectedIndex == 1) {
        _searchController.searchBar.backgroundImage = UIImage.new;
        _searchController.searchBar.backgroundColor = UIColor.whiteColor;

        self.tableView.tableHeaderView = [self tableHeaderView:LLLLLL(@"Contacts") searchBar:_searchController.searchBar];
        self.tableView.tableHeaderView.backgroundColor = UIColor.whiteColor;
    }else {
        if (@available(iOS 11.0, *)) {
            self.navigationItem.searchController = _searchController;
            _searchController.hidesNavigationBarDuringPresentation = YES;
        } else {
            _searchController.searchBar.backgroundImage = UIImage.new;
            _searchController.searchBar.backgroundColor = UIColor.whiteColor;

            self.tableView.tableHeaderView = _searchController.searchBar;
            self.tableView.tableHeaderView.backgroundColor = UIColor.whiteColor;
        }
    }
    // 这句话可以解决 self.tableView.tableHeaderView = _searchController.searchBar 导致的搜索栏下滑灰色的问题
    self.tableView.backgroundView = UIView.new;
//    if (@available(iOS 11.0, *)) {
//        self.navigationItem.searchController = _searchController;
//        _searchController.hidesNavigationBarDuringPresentation = YES;
//    } else {
//        _searchController.searchBar.backgroundImage = UIImage.new;
//        _searchController.searchBar.backgroundColor = UIColor.whiteColor;
//
//        self.tableView.tableHeaderView = _searchController.searchBar;
//        self.tableView.tableHeaderView = [self tableHeaderView:@"通讯录" searchBar:_searchController.searchBar];
//        self.tableView.tableHeaderView.backgroundColor = UIColor.whiteColor;
//    }
    self.definesPresentationContext = YES;
    [self.view bringSubviewToFront:self.activityIndicator];
    
    [self.tableView reloadData];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
    });
    
    
//    self.dataArray = [[NSMutableArray alloc] init];
//    if (self.selectContact) {
//        [self loadContact:NO];
//    } else {
//        [self loadContact:YES];
//        [self updateBadgeNumber];
//    }
}

- (void)onUserExtraInfoUpdated:(NSNotification *)noti {
//    NSArray<FootChatGroupInfo *> *groupInfoList = notification.userInfo[@"groupInfoList"];
    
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
            if (gQrCodeDelegate) { // 走的delegate方法
                [gQrCodeDelegate scanQrCode:self.navigationController];
            }
        }
    }];
    [popView show];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (@available(iOS 13.0, *)) {
        if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
            [self.tableView reloadData];
        }
    }
}
    
- (void)updateRightBarBtn {
    if(self.selectedContacts.count == 0) {
        self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:LLLLLL(@"AlertButton") style:UIBarButtonItemStyleDone target:self action:@selector(onRightBarBtn:)];
        self.navigationItem.rightBarButtonItem.enabled = NO;
    } else {
        if (self.multiSelect && self.maxSelectCount > 1) {
            self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:[NSString stringWithFormat:@"%@(%d/%d)", LLLLLL(@"AlertButton"),  (int)self.selectedContacts.count, self.maxSelectCount] style:UIBarButtonItemStyleDone target:self action:@selector(onRightBarBtn:)];
        } else {
            self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:[NSString stringWithFormat:@"%@(%d)", LLLLLL(@"AlertButton"),  (int)self.selectedContacts.count] style:UIBarButtonItemStyleDone target:self action:@selector(onRightBarBtn:)];
        }
    }
}

- (void)onRightBarBtn:(UIBarButtonItem *)sender {
  if (self.selectContact) {
    if (self.selectedContacts) {
        [self left:^{
            self.selectResult(self.selectedContacts);
        }];
    }
  } else {
    UIViewController *addFriendVC = [[FootChatUIKitAddFriendVC alloc] init];
    addFriendVC.hidesBottomBarWhenPushed = YES;
    [self.navigationController pushViewController:addFriendVC animated:YES];
  }
}

- (void)onLeftBarBtn:(UIBarButtonItem *)sender {
    if (self.cancelSelect) {
        self.cancelSelect();
    }
    [self left:nil];
}

- (void)left:(void (^)(void))completion {
    if (self.isPushed) {
        [self.navigationController popViewControllerAnimated:YES];
        if(completion) {
            completion();
        }
    } else {
        [self.navigationController dismissViewControllerAnimated:YES completion:completion];
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    
    // 选择联系人模式（建群、拉人、移除成员等，以弹出页面打开）：列表只在第一次显示时加载。
    // 弹出页面下拉到一半又松手（没有关闭）时系统会再次调用 viewWillAppear，原来每次都清空并重建列表，看起来"刷新了一下"。
    // 已选中的人按 userId 记在 selectedContacts，不受影响；好友变动另有 kFriendListUpdated 刷新。
    if (self.selectContact) {
        if (!_didLoadSelectList) {
            _didLoadSelectList = YES;
            self.dataArray = [[NSMutableArray alloc] init];
            [self loadContact:NO];
        }
        return;
    }

    self.dataArray = [[NSMutableArray alloc] init];
    // 原来每次显示通讯录都请求 /friend/list、/friend/request/list，并为所有好友查一次在线状态。
    // 改为：本地库立即显示；距上次远程请求超过 kContactsRemoteRefreshInterval 才再请求。
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    BOOL remote = now - _lastRemoteFriendLoadTime >= kContactsRemoteRefreshInterval;
    if (remote) {
        _lastRemoteFriendLoadTime = now;
    }
    [self loadContact:remote];

    // Tab 栏启动时、收到好友申请推送时、新的朋友页都会拉 /friend/request/list 并发 kNewFriendRequest。
    // 任何来源 60 秒内拉过就不再重复请求（新申请由 WS 推送触发 Tab 栏立即刷新，不依赖这里）。
    NSTimeInterval lastKnown = MAX(_lastBadgeQueryTime, [FootChatNewFriendTVCell latestNewFriendCountTime]);
    if (now - lastKnown >= kContactsRemoteRefreshInterval) {
        [self updateBadgeNumber];
    }
}

- (void)loadContact:(BOOL)forceLoadFromRemote {
    [self.dataArray removeAllObjects];
    NSArray *userIdList;
    if (self.candidateUsers.count) {
        userIdList = self.candidateUsers;
        [[FootChatUserService shared] getUserInfos:userIdList
                                   inGroup:self.groupId
                                   refresh:NO
                                   success:^(NSArray<FootChatUserInfo *> * _Nonnull users) {
            self.dataArray = [NSMutableArray arrayWithArray:users];
            self.needSort = YES;
        } error:^(int errorCode, NSString * _Nonnull message) {
            
        }];
    } else {
        [[FootChatUserService shared] getMyFriendList:forceLoadFromRemote
                                      success:^(NSArray<FootChatUserInfo *> * _Nonnull users, BOOL isCache) {
            self.allFriends = users ?: @[];
            self.dataArray = [NSMutableArray arrayWithArray:[self qxq_filterBlacklisted:self.allFriends]];
            self.needSort = YES;
            if (self.excludeBlacklisted && !self.blackListRequested) {
                self.blackListRequested = YES;
                [self qxq_reloadServerBlackList];
            }
        } error:^(int errorCode, NSString * _Nonnull message) {
            
        }];
//        userIdList = [[FootChatIMService sharedWFCIMService] getMyFriendList:forceLoadFromRemote];
//        if ([[NSUserDefaults standardUserDefaults] boolForKey:@"wfc_uikit_had_pc_session"]) {
//            if (![userIdList containsObject:[FootChatConfigManager globalManager].fileTransferId]) {
//                NSMutableArray *ma = [userIdList mutableCopy];
//                [ma addObject:[FootChatConfigManager globalManager].fileTransferId];
//                userIdList = [ma copy];
//            }
//        }
    }
    


//    self.dataArray = [[[FootChatIMService sharedWFCIMService] getUserInfos:userIdList inGroup:self.groupId] mutableCopy];
////    for (FootChatUserInfo *userinfo in self.dataArray) {
////        NSLog(@"toJsonObj===%@",userinfo.toJsonObj);
////    }
//    self.needSort = YES;
}

// 选择联系人时去掉已拉黑的好友：先按本地 black 标记，服务端黑名单返回后以服务端为准。
- (NSArray<FootChatUserInfo *> *)qxq_filterBlacklisted:(NSArray<FootChatUserInfo *> *)users {
    if (!self.excludeBlacklisted) return users;
    NSMutableArray *result = [NSMutableArray array];
    for (FootChatUserInfo *u in users) {
        BOOL blocked = self.serverBlackIds ? [self.serverBlackIds containsObject:u.userId ?: @""] : u.black;
        if (!blocked) [result addObject:u];
    }
    return result;
}

- (void)qxq_reloadServerBlackList {
    __weak typeof(self) ws = self;
    [[AppService sharedAppService] friendBlackList:^(NSArray<FootChatUserInfo *> *friends) {
        NSMutableSet<NSString *> *ids = [NSMutableSet set];
        for (FootChatUserInfo *u in friends) if (u.userId.length) [ids addObject:u.userId];
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(ws) self = ws;
            if (!self) return;
            self.serverBlackIds = ids;
            for (FootChatUserInfo *u in self.allFriends) u.black = [ids containsObject:u.userId ?: @""];
            self.dataArray = [NSMutableArray arrayWithArray:[self qxq_filterBlacklisted:self.allFriends]];
            // 已选中但被拉黑的人从已选里移除
            if (self.selectedContacts.count) {
                NSMutableArray<NSString *> *keep = [NSMutableArray array];
                for (NSString *uid in self.selectedContacts) {
                    if (![ids containsObject:uid]) [keep addObject:uid];
                }
                if (keep.count != self.selectedContacts.count) {
                    self.selectedContacts = keep;
                    [self updateRightBarBtn];
                }
            }
            self.needSort = YES;
        });
    } error:^(int errCode, NSString *message) {
        // 失败时沿用本地 black 标记过滤
    }];
}

- (void)setNeedSort:(BOOL)needSort {
    _needSort = needSort;
    if (needSort && !self.sorting) {
        _needSort = NO;
        NSArray *safeDataArray = [self.dataArray copy]; // 创建副本防止修改
        NSArray *safeSearchArray = [self.searchList copy]; // 创建副本防止修改
        if (self.searchController.active) {
            [self sortAndRefreshWithList:safeSearchArray];
        } else {
            [self sortAndRefreshWithList:safeDataArray];
        }
    }
}

- (void)onUserInfoUpdated:(NSNotification *)notification {
    BOOL needRefresh = NO;
    NSArray<FootChatUserInfo *> *userInfoList = notification.userInfo[@"userInfoList"];
    for (FootChatUserInfo *userInfo in userInfoList) {
        for (FootChatUserInfo *ui in self.dataArray) {
            if ([ui.userId isEqualToString:userInfo.userId]) {
                needRefresh = YES;
                [ui cloneFrom:userInfo];
            }
        }
    }
    
    if(needRefresh) {
        self.needSort = needRefresh;
    }
}

// 与 cellForRowAtIndexPath 的分区映射一致：返回该行对应的好友，非好友行（新朋友、群聊、标签、创建频道）返回 nil。
- (FootChatUserInfo *)qxq_friendAtIndexPath:(NSIndexPath *)indexPath {
    NSInteger keyIndex;
    if (self.searchController.active || self.selectContact) {
        if ((self.showCreateChannel || self.showMentionAll) && !self.searchController.active) {
            if (indexPath.section == 0) return nil;
            keyIndex = indexPath.section - 1;
        } else {
            keyIndex = indexPath.section;
        }
    } else {
        if (indexPath.section == 0) return nil;
        keyIndex = indexPath.section - 1;
    }
    if (keyIndex < 0 || keyIndex >= (NSInteger)self.allKeys.count) return nil;
    NSArray *dataSource = self.allFriendSectionDic[self.allKeys[keyIndex]];
    if (indexPath.row >= (NSInteger)dataSource.count) return nil;
    id user = dataSource[indexPath.row];
    return [user isKindOfClass:FootChatUserInfo.class] ? user : nil;
}

// 2026-12-08 原来一次把全部好友 UID 发给 /queryOtherDevices，好友上万时请求和响应都很大，回来后主线程逐条处理会卡。
// 现在只查当前屏幕可见的好友（一般十几个）；滚动停止、WS 重连后再查新露出来的行。其余靠 WS type=3 推送更新。
- (void)queryOtherDevices {
    if (!self.isViewLoaded || !self.view.window) return;
    if (self.onlineStateQueryInFlight) {
        self.onlineStateQueryPending = YES;
        return;
    }
    NSString *myUserId = [FootChatNetworkService sharedInstance].userId;
    NSMutableOrderedSet<NSString *> *ids = [NSMutableOrderedSet orderedSet];
    for (NSIndexPath *indexPath in self.tableView.indexPathsForVisibleRows) {
        FootChatUserInfo *user = [self qxq_friendAtIndexPath:indexPath];
        NSString *uid = user.userId;
        if (uid.length && ![uid isEqualToString:myUserId]) [ids addObject:uid];
    }
    if (ids.count == 0) return;
    self.onlineStateQueryInFlight = YES;
    [[AppService sharedAppService] queryOtherDevices:ids.array
                                             success:^(NSArray<FootChatUserOnlineStateModel *> * _Nonnull onlineState) {
        self.onlineStateQueryInFlight = NO;
        [[FootChatIMService sharedWFCIMService] putUseOnlineStates1:onlineState];
        // 只刷新可见行，不重载整个通讯录。
        NSArray<NSIndexPath *> *visible = self.tableView.indexPathsForVisibleRows;
        if (visible.count) [self.tableView reloadRowsAtIndexPaths:visible withRowAnimation:UITableViewRowAnimationNone];
        [self qxq_runPendingOnlineStateQuery];
    } error:^(int errCode, NSString * _Nonnull message) {
        self.onlineStateQueryInFlight = NO;
        [self qxq_runPendingOnlineStateQuery];
    }];
}

- (void)qxq_runPendingOnlineStateQuery {
    if (!self.onlineStateQueryPending) return;
    self.onlineStateQueryPending = NO;
    [self queryOtherDevices];
}

- (void)qxq_onPresenceResync:(NSNotification *)notification {
    [self queryOtherDevices];
}

- (void)onContactsUpdated:(NSNotification *)notification {
    // 好友变动通知可能连续到达（如批量删除、推送与本地操作同时发出），合并成 0.5 秒后执行一次。
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(reloadContactsAfterFriendListChanged) object:nil];
    [self performSelector:@selector(reloadContactsAfterFriendListChanged) withObject:nil afterDelay:0.5];
}

- (void)reloadContactsAfterFriendListChanged {
    _lastRemoteFriendLoadTime = NSDate.date.timeIntervalSince1970;
    [self loadContact:!self.selectContact];
    if (!self.selectContact) {
        [self updateBadgeNumber];
    }
}

- (void)onRootOrganizationUpdated:(NSNotification *)notification {
    [self.tableView reloadData];
}

- (void)onMyOrganizationUpdated:(NSNotification *)notification {
    [self.tableView reloadData];
}

- (void)onOrganizationUpdated:(NSNotification *)notification {
    [self.tableView reloadData];
}

- (void)sortAndRefreshWithList:(NSArray *)friendList {
    self.sorting = YES;
    dispatch_async(dispatch_get_global_queue(0, 0), ^{
        self.resultDic = [FootChatContactsVC sortedArrayWithPinYinDic:friendList];
        dispatch_async(dispatch_get_main_queue(), ^{
            self.allFriendSectionDic = self.resultDic[@"infoDic"];
            self.allKeys = self.resultDic[@"allKeys"];
//          if (!self.selectContact && !self.searchController.active) {
            if (!self.searchController.active) {
                UILabel *countLabel = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, self.tableView.frame.size.width, 48)];
                countLabel.textAlignment = NSTextAlignmentCenter;
                
                countLabel.text = [NSString stringWithFormat:@"%ld %@",self.dataArray.count, LLLLLL(@"NumberOfContacts")];
                countLabel.font = [UIFont systemFontOfSize:14];
                countLabel.textColor = [UIColor grayColor];
                
                self.tableView.tableFooterView = countLabel;
            }else {
                self.tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
            }
            
            [self.tableView reloadData];
            self.sorting = NO;
            // 2026-12-08 列表排好、显示后再查可见行的在线状态（原来在拉到好友列表时一次查全部好友）。
            dispatch_async(dispatch_get_main_queue(), ^{
                [self queryOtherDevices];
            });
            if (self.needSort) {
                self.needSort = self.needSort;
            }
            [self.activityIndicator stopAnimating];
            self.activityIndicator.hidden = YES;
        });
    });
}

- (void)didReceiveMemoryWarning {
    [super didReceiveMemoryWarning];
    // Dispose of any resources that can be recreated.
}

- (void)onFriendRequestUpdated:(id)sender {
    [self updateBadgeNumber];
}

//- (void)onClearAllUnread:(NSNotification *)notification {
//    if ([notification.object intValue] == 1) {
//        [[FootChatIMService sharedWFCIMService] clearUnreadFriendRequestStatus];
//        [self updateBadgeNumber];
//    }
//}

- (void)updateBadgeNumber {
    _lastBadgeQueryTime = NSDate.date.timeIntervalSince1970;
    __block int count = 0;
                
    [[AppService sharedAppService] friendReqList:^(NSArray<FootChatFriendRequest *> * _Nonnull friends) {
        for(FootChatFriendRequest *friendRequest in friends) {
            BOOL expired = NO;
            if (NSDate.date.timeIntervalSince1970*1000 - friendRequest.dt > 7 * 24 * 60 * 60 * 1000) {
                expired = YES;
            }
            //0 未处理。1 已同意。2 已拒绝
            //@[@"待处理", @"已过期", @"已处理"]
            if (friendRequest.status == 0 && !expired) {
                count++;
            }
        }
        [self.tabBarController.tabBar showBadgeOnItemIndex:1 badgeValue:count];
        [[NSNotificationCenter defaultCenter] postNotificationName:@"kNewFriendRequest" object:@(count)];
    } error:^(int errCode, NSString * _Nonnull message) {
        
    }];
//    int count = [[FootChatIMService sharedWFCIMService] getUnreadFriendRequestStatus];
//    [self.tabBarController.tabBar showBadgeOnItemIndex:1 badgeValue:count];
}


#pragma mark - UITableViewDataSource
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    NSArray *dataSource;

    if (self.searchController.active || self.selectContact) {
        if ((self.showCreateChannel || self.showMentionAll) && !self.searchController.active) {
            if (section == 0) {
                return 1;
            }
            dataSource = self.allFriendSectionDic[self.allKeys[section-1]];
        } else {
            dataSource = self.allFriendSectionDic[self.allKeys[section]];
        }
        return dataSource.count;
    } else {
        if (section == 0) {
            return 3 + [FootChatOrganizationCache sharedCache].rootOrganizationIds.count + [FootChatOrganizationCache sharedCache].bottomOrganizationIds.count;
        } else {
            dataSource = self.allFriendSectionDic[self.allKeys[section - 1]];
            return dataSource.count;
        }
    }
}

#define REUSEIDENTIFY @"resueCell"
- (FootChatUIKitContactTVCell *)dequeueOrAllocContactCell:(UITableView *)tableView {
    FootChatUIKitContactTVCell *contactCell = [tableView dequeueReusableCellWithIdentifier:REUSEIDENTIFY];
    if (contactCell == nil) {
        contactCell = [[FootChatUIKitContactTVCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:REUSEIDENTIFY];
        contactCell.separatorInset = UIEdgeInsetsMake(0, 80.0, 0, 0);
    }
    return contactCell;
}
#define FAVGROUP_REUSEIDENTIFY @"favGroupCell"
- (FootChatUIKitContactTVCell *)dequeueOrAllocFavGroupCell:(UITableView *)tableView {
    FootChatUIKitContactTVCell *contactCell = [tableView dequeueReusableCellWithIdentifier:FAVGROUP_REUSEIDENTIFY];
    if (contactCell == nil) {
        contactCell = [[FootChatUIKitContactTVCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:FAVGROUP_REUSEIDENTIFY];
        contactCell.separatorInset = UIEdgeInsetsMake(0, 80.0, 0, 0);
    }
    return contactCell;
}
#define CHANNEL_REUSEIDENTIFY @"channelCell"
- (FootChatUIKitContactTVCell *)dequeueOrAllocChannelCell:(UITableView *)tableView {
    FootChatUIKitContactTVCell *contactCell = [tableView dequeueReusableCellWithIdentifier:CHANNEL_REUSEIDENTIFY];
    if (contactCell == nil) {
        contactCell = [[FootChatUIKitContactTVCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:CHANNEL_REUSEIDENTIFY];
        contactCell.separatorInset = UIEdgeInsetsMake(0, 80.0, 0, 0);
    }
    return contactCell;
}
#define NEWFRIEND_REUSEIDENTIFY @"newFriendCell"
- (FootChatNewFriendTVCell *)dequeueOrAllocNewFriendCell:(UITableView *)tableView {
    FootChatNewFriendTVCell *contactCell = [tableView dequeueReusableCellWithIdentifier:NEWFRIEND_REUSEIDENTIFY];
    if (contactCell == nil) {
        contactCell = [[FootChatNewFriendTVCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:NEWFRIEND_REUSEIDENTIFY];
        contactCell.separatorInset = UIEdgeInsetsMake(0, 80.0, 0, 0);
    }
    return contactCell;
}
#define SELECT_REUSEIDENTIFY @"resueSelectCell"
- (FootChatContactSelectTVCell *)dequeueOrAllocSelectContactCell:(UITableView *)tableView {
    FootChatContactSelectTVCell *selectCell = [tableView dequeueReusableCellWithIdentifier:SELECT_REUSEIDENTIFY];
    if (selectCell == nil) {
        selectCell = [[FootChatContactSelectTVCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:SELECT_REUSEIDENTIFY];
        selectCell.selectionStyle = UITableViewCellSelectionStyleNone;
        selectCell.separatorInset = UIEdgeInsetsMake(0, 102, 0, 0);
    }
    return selectCell;
}
#define ORGANIZATION_REUSEIDENTIFY @"organizationCell"
- (FootChatUIKitContactTVCell *)dequeueOrAllocOrganizationCell:(UITableView *)tableView {
    FootChatUIKitContactTVCell *contactCell = [tableView dequeueReusableCellWithIdentifier:ORGANIZATION_REUSEIDENTIFY];
    if (contactCell == nil) {
        contactCell = [[FootChatUIKitContactTVCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:ORGANIZATION_REUSEIDENTIFY];
        contactCell.separatorInset = UIEdgeInsetsMake(0, 80.0, 0, 0);
    }
    return contactCell;
}
// Row display. Implementers should *always* try to reuse cells by setting each cell's reuseIdentifier and querying for available reusable cells with dequeueReusableCellWithIdentifier:
// Cell gets various attributes set automatically based on table (separators) and data source (accessory views, editing controls)

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = nil;
    
    NSArray *dataSource;
    if (self.searchController.active || self.selectContact) {
        if ((self.showCreateChannel || self.showMentionAll) && !self.searchController.active) {
            if (indexPath.section == 0) {
                cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"new_channel"];
                if (self.showCreateChannel) {
                    cell.textLabel.text = LLLLLL(@"CreateChannel");
                } else {
                    cell.textLabel.text = LLLLLL(@"@All");
                }
                cell.separatorInset = UIEdgeInsetsMake(0, 80.0, 0, 0);
                cell.selectionStyle = UITableViewCellSelectionStyleNone;
                return cell;
            }
            dataSource = self.allFriendSectionDic[self.allKeys[indexPath.section-1]];
        } else {
            dataSource = self.allFriendSectionDic[self.allKeys[indexPath.section]];
        }
    } else {
        if (indexPath.section == 0) {
            if (indexPath.row == 0) {
                FootChatNewFriendTVCell *contactCell = [self dequeueOrAllocNewFriendCell:tableView];
                
                contactCell.tzboeuNameLabel.text = LLLLLL(@"NewFriend");
                contactCell.trewqPortraitView.image = IMAGENAME(@"添加用户");
                [contactCell refresh];
                contactCell.separatorInset = UIEdgeInsetsMake(0, 80.0, 0, 0);
                
                contactCell.tzboeuNameLabel.textColor = [FootChatConfigManager globalManager].textColor;
                contactCell.selectionStyle = UITableViewCellSelectionStyleNone;
                return contactCell;
            } else if (indexPath.row == 1) {
                FootChatUIKitContactTVCell *contactCell = [self dequeueOrAllocFavGroupCell:tableView];
                contactCell.separatorInset = UIEdgeInsetsMake(0, 80.0, 0, 0);
                contactCell.tzboeuNameLabel.text = LLLLLL(@"GroupChat");
                contactCell.trewqPortraitView.image = IMAGENAME(@"IM聊天");
                contactCell.tzboeuNameLabel.textColor = [FootChatConfigManager globalManager].textColor;
                contactCell.tzboeuOnlineView.hidden = YES;
                contactCell.selectionStyle = UITableViewCellSelectionStyleNone;
                return contactCell;
            } else if (indexPath.row == 2) {
                FootChatUIKitContactTVCell *contactCell = [self dequeueOrAllocFavGroupCell:tableView];
                contactCell.separatorInset = UIEdgeInsetsMake(0, 80.0, 0, 0);
                contactCell.tzboeuNameLabel.text = LLLLLL(@"Biaoqian");
                contactCell.trewqPortraitView.image = IMAGENAME(@"标签");
                contactCell.tzboeuNameLabel.textColor = [FootChatConfigManager globalManager].textColor;
                contactCell.tzboeuOnlineView.hidden = YES;
                contactCell.selectionStyle = UITableViewCellSelectionStyleNone;
                return contactCell;
            }
        } else {
            dataSource = self.allFriendSectionDic[self.allKeys[indexPath.section - 1]];
        }
    }

    
    if (self.selectContact) {
        if (self.multiSelect && !self.withoutCheckBox) {
            FootChatContactSelectTVCell *selectCell = [self dequeueOrAllocSelectContactCell:tableView];
            FootChatUserInfo *userInfo = dataSource[indexPath.row];
            [selectCell showtzboeuFriendUid:userInfo.userId];
            selectCell.multiSelect = self.multiSelect;
            
            if ([self.selectedContacts containsObject:userInfo.userId]) {
                selectCell.checked = 1;
            } else {
                selectCell.checked = 0;
            }
            
            if ([self.disableUsers containsObject:userInfo.userId]) {
                selectCell.disabled = YES;
                if (self.disableUsersSelected) {
                    selectCell.checked = 1;
                }else {
//                    selectCell.checked = NO;
                    selectCell.checked = 2;
                }
            }else {
                selectCell.disabled = NO;
            }
            
            selectCell.tzboeuNameLabel.textColor = [FootChatConfigManager globalManager].textColor;
            cell = selectCell;
        } else {
            FootChatUIKitContactTVCell *selectCell = [self dequeueOrAllocContactCell:tableView];
            
            FootChatUserInfo *userInfo = dataSource[indexPath.row];
            [selectCell setUserId:userInfo.userId groupId:self.groupId];
            
            selectCell.tzboeuNameLabel.textColor = [FootChatConfigManager globalManager].textColor;
            cell = selectCell;
        }
    } else {
        if (indexPath.section == 0 && !self.searchController.active) {
            if (indexPath.row == 0) {
              FootChatNewFriendTVCell *contactCell = [self dequeueOrAllocNewFriendCell:tableView];
              [contactCell refresh];
                contactCell.isHiddenLine = NO;
                contactCell.tzboeuNameLabel.text = LLLLLL(@"NewFriend");
                contactCell.trewqPortraitView.image = IMAGENAME(@"添加用户");
              contactCell.tzboeuNameLabel.textColor = [FootChatConfigManager globalManager].textColor;
              cell = contactCell;
            } else if (indexPath.row == 1){
              FootChatUIKitContactTVCell *contactCell = [self dequeueOrAllocFavGroupCell:tableView];
                contactCell.isHiddenLine = NO;
                contactCell.tzboeuNameLabel.text = LLLLLL(@"GroupChat");
                contactCell.trewqPortraitView.image = IMAGENAME(@"IM聊天");
              contactCell.tzboeuNameLabel.textColor = [FootChatConfigManager globalManager].textColor;
              cell = contactCell;
            } else if (indexPath.row == 2) {
                FootChatUIKitContactTVCell *contactCell = [self dequeueOrAllocFavGroupCell:tableView];
                contactCell.separatorInset = UIEdgeInsetsMake(0, 80.0, 0, 0);
                contactCell.tzboeuNameLabel.text = LLLLLL(@"Biaoqian");
                contactCell.trewqPortraitView.image = IMAGENAME(@"标签");
                contactCell.tzboeuNameLabel.textColor = [FootChatConfigManager globalManager].textColor;
                contactCell.tzboeuOnlineView.hidden = YES;
                contactCell.selectionStyle = UITableViewCellSelectionStyleNone;
                return contactCell;
            }
        } else { // 通讯录详情
//            FootChatUIKitContactTVCell *contactCell = [self dequeueOrAllocContactCell:tableView];
//            FootChatUserInfo *userInfo = dataSource[indexPath.row];
//            [contactCell setUserId:userInfo.userId groupId:self.groupId];
//            contactCell.tzboeuNameLabel.textColor = [FootChatConfigManager globalManager].textColor;
//            cell = contactCell;
            
            FootChatContactsTVCell *cell = [tableView dequeueReusableCellWithIdentifier:@"FootChatContactsTVCell" forIndexPath:indexPath];
            if (indexPath.row < dataSource.count) {
                FootChatUserInfo *userInfo = dataSource[indexPath.row];
                [cell updateUserInfo:userInfo];
            }
            return cell;
        }
    }
    if (cell == nil) {
        NSLog(@"error");
    }
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    return cell;
}
- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == 0) {
        if (indexPath.row == 0) {
            return 70.0;
        }
        if (indexPath.row == 3) {
            return 0.0;
        }
    }
    return 70.0;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSArray *dataSource;
    if (self.searchController.active || self.selectContact) {
        if ((self.showCreateChannel || self.showMentionAll) && !self.searchController.active) {
            if (indexPath.section == 0) {
                if (self.showCreateChannel) {
                    [self left:^{
                        if (self.createChannel) {
                            self.createChannel();
                        }
                    }];
                } else {
                    [self left:^{
                        if (self.mentionAll) {
                            self.mentionAll();
                        }
                    }];
                }
                
                return;
            }
            dataSource = self.allFriendSectionDic[self.allKeys[indexPath.section-1]];
        } else {
            dataSource = self.allFriendSectionDic[self.allKeys[indexPath.section]];
        }
    } else {
        if (indexPath.section == 0) {
            if (indexPath.row == 0) {
                FootChatNewFriendVC *vc = FootChatNewFriendVC.new;
                vc.hidesBottomBarWhenPushed = YES;
                [self.navigationController pushViewController:vc animated:YES];
            } else if(indexPath.row == 1) { // 我的群组
                FootChatGroupVC *groupVC = [[FootChatGroupVC alloc] init];;
                groupVC.hidesBottomBarWhenPushed = YES;
                [self.navigationController pushViewController:groupVC animated:YES];
            } else if (indexPath.row == 2) {
                FootChatContactTagVC *tagVC = [[FootChatContactTagVC alloc] init];;
                tagVC.hidesBottomBarWhenPushed = YES;
                [self.navigationController pushViewController:tagVC animated:YES];
            } else if(indexPath.row == 3) {
                // channel feature removed
            } else {
                NSInteger index = indexPath.row - 4;
                if(index < [FootChatOrganizationCache sharedCache].rootOrganizationIds.count) {
                    int orgId = [[FootChatOrganizationCache sharedCache].rootOrganizationIds[index] intValue];
                    FootChatOrganizationViewController *orgVC = [[FootChatOrganizationViewController alloc] init];
                    orgVC.organizationIds = @[@(orgId)];
                    orgVC.hidesBottomBarWhenPushed = YES;
                    orgVC.isPushed = YES;
                    [self.navigationController pushViewController:orgVC animated:YES];
                } else {
                    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
                    index -= [FootChatOrganizationCache sharedCache].rootOrganizationIds.count;
                    int orgId = [[FootChatOrganizationCache sharedCache].bottomOrganizationIds[index] intValue];
                    NSArray<FootChatOrgRelationship *> *rs = [[FootChatOrganizationCache sharedCache] getRelationship:userId refresh:NO];
                    __block NSInteger index = orgId;
                    NSMutableArray *ids = [[NSMutableArray alloc] init];
                    while (index) {
                        [ids insertObject:@(index) atIndex:0];
                        __block BOOL has = NO;
                        [rs enumerateObjectsUsingBlock:^(FootChatOrgRelationship * _Nonnull obj, NSUInteger idx, BOOL * _Nonnull stop) {
                            if(obj.organizationId == index) {
                                index = obj.parentOrganizationId;
                                *stop = YES;
                                has = YES;
                            }
                        }];
                        if(!has) {
                            break;
                        }
                    }
                    FootChatOrganizationViewController *orgVC = [[FootChatOrganizationViewController alloc] init];
                    orgVC.organizationIds = ids;
                    orgVC.hidesBottomBarWhenPushed = YES;
                    orgVC.isPushed = YES;
                    [self.navigationController pushViewController:orgVC animated:YES];
                }
            }
            return;
        } else {
            dataSource = self.allFriendSectionDic[self.allKeys[indexPath.section - 1]];
        }
    }
    
    if (self.selectContact) {
        FootChatUserInfo *userInfo = dataSource[indexPath.row];
        if (self.multiSelect) {
            if ([self.disableUsers containsObject:userInfo.userId]) {
                return;
            }
            
            if ([self.selectedContacts containsObject:userInfo.userId]) {
                [self.selectedContacts removeObject:userInfo.userId];
                [tableView reloadData];
            } else {
                if (self.maxSelectCount > 0 && self.selectedContacts.count >= self.maxSelectCount) {
                    [self.view makeToast:(_isChinese?@"不能超过最大限制":@"Cannot exceed the maximum limit")];
                    return;
                }
                
                [self.selectedContacts addObject:userInfo.userId];
                [tableView reloadData];
            }
            [self updateRightBarBtn];
        } else {
            self.selectResult([NSArray arrayWithObjects:userInfo.userId, nil]);
            [self left:nil];
        }
    } else {
        FootChatUserInfo *friend = dataSource[indexPath.row];
        
        FootChatMemberInfoVC *vc = FootChatMemberInfoVC.new;
        vc.hidesBottomBarWhenPushed = YES;
        vc.userId = friend.userId;
        [self.navigationController pushViewController:vc animated:YES];
    }
}

- (NSArray<NSString *> *)sectionIndexTitlesForTableView:(UITableView *)tableView {
    if (@available(iOS 11.0, *)) {
        if (self.selectContact) {
            if ((self.showCreateChannel || self.showMentionAll) && !self.searchController.active) {
                NSMutableArray *indexs = [self.allKeys mutableCopy];
                [indexs insertObject:@"" atIndex:0];
                return indexs;
            }
            return self.allKeys;
        }
        if (self.searchController.active) {
            return self.allKeys;
        }
        NSMutableArray *indexs = [self.allKeys mutableCopy];
        [indexs insertObject:@"" atIndex:0];
        return indexs;
    } else {
        return nil;
    }
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    if (self.selectContact) {
        if ((self.showCreateChannel || self.showMentionAll) && !self.searchController.active) {
            return self.allKeys.count + 1;
        }
        return self.allKeys.count;
    }
    if (self.searchController.active) {
        return self.allKeys.count;
    }
    return 1 + self.allKeys.count;
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    if (self.selectContact || self.searchController.active) {
        if ((self.showCreateChannel || self.showMentionAll) && !self.searchController.active) {
            if (section == 0) {
                return 0;
            }
        }
    } else {
        if(section == 0)
            return 0;
    }
    return 32.0;
}

- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    NSString *title;
    if (self.selectContact || self.searchController.active) {
        if ((self.showCreateChannel || self.showMentionAll) && !self.searchController.active) {
            if (section == 0) {
                return nil;
            }
            title = self.allKeys[section-1];
        } else {
            title = self.allKeys[(section-1) < 0 ? 0: (section-1)];
        }
    } else {
        if (section == 0) {
            return nil;
        } else {
            title = self.allKeys[section - 1];
        }
    }
    if (title == nil || title.length == 0) {
        return nil;
    }
// view上设置背景色无效。 请使用方法 willDisplayHeaderView
    UIView *view = [[UIView alloc] initWithFrame:CGRectMake(0, 0, self.view.frame.size.width, 30)];
    UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(20.0, 0, self.view.frame.size.width, 30)];
    label.font = [UIFont pingFangSCWithWeight:FontWeightStyleRegular size:13];
    label.textColor = RGBA(0x333333);
    label.textAlignment = NSTextAlignmentLeft;
    if ([title isEqualToString:wfcstar]) {
        title = LLLLLL(@"StarFriends");
    }
    label.text = [NSString stringWithFormat:@"%@", title];
    [view addSubview:label];
    return view;
}

- (UIActivityIndicatorView *)activityIndicator {
    if (!_activityIndicator) {
        _activityIndicator = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleGray];
        _activityIndicator.center = CGPointMake(self.view.bounds.size.width/2, self.view.bounds.size.height/2);
        [self.view addSubview:_activityIndicator];
        [_activityIndicator startAnimating];
        [self.view bringSubviewToFront:_activityIndicator];
    }
    return _activityIndicator;
}

- (NSInteger)tableView:(UITableView *)tableView sectionForSectionIndexTitle:(NSString *)title atIndex:(NSInteger)index {
  // 2026-12-08 点右侧字母索引跳转不会触发滚动停止回调，跳转后再查可见好友的在线状态（连续点击合并）。
  [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(queryOtherDevices) object:nil];
  [self performSelector:@selector(queryOtherDevices) withObject:nil afterDelay:0.3];
  if (self.selectContact) {
    return index;
  }
  if (self.searchController.active) {
    return index;
  }
  return index;
}

- (void)tableView:(UITableView *)tableView willDisplayHeaderView:(UIView *)view forSection:(NSInteger)section {
    view.backgroundColor = UIColor.whiteColor;
//    view.backgroundColor = FootChatConfigManager.globalManager.backgroudColor;
}



- (void)scrollViewWillBeginDragging:(UIScrollView *)scrollView {
    if (self.searchController.active) {
        [self.searchController.searchBar resignFirstResponder];
    }
}

// 2026-12-08 滚动停止后查新露出来的可见好友的在线状态（滚动过程中不查）。
- (void)scrollViewDidEndDragging:(UIScrollView *)scrollView willDecelerate:(BOOL)decelerate {
    if (scrollView == self.tableView && !decelerate) [self queryOtherDevices];
}

- (void)scrollViewDidEndDecelerating:(UIScrollView *)scrollView {
    if (scrollView == self.tableView) [self queryOtherDevices];
}
#pragma mark - UISearchControllerDelegate
- (void)didPresentSearchController:(UISearchController *)searchController {
    _titleLabel.hidden = YES;
    self.tabBarController.tabBar.hidden = YES;
    self.extendedLayoutIncludesOpaqueBars = YES;
    
    CGRect topBgViewFrame = _topBgView.frame;
    topBgViewFrame.size.height = _searchController.searchBar.frame.size.height;
    _topBgView.frame = topBgViewFrame;
}

- (void)willDismissSearchController:(UISearchController *)searchController {
    _titleLabel.hidden = NO;
    self.tabBarController.tabBar.hidden = NO;
    self.extendedLayoutIncludesOpaqueBars = NO;
}

- (void)didDismissSearchController:(UISearchController *)searchController {
    self.needSort = YES;
    
    CGRect topBgViewFrame = _topBgView.frame;
    topBgViewFrame.size.height = 106.0;
    _topBgView.frame = topBgViewFrame;
    [self.tableView reloadData];
}

-(void)updateSearchResultsForSearchController:(UISearchController *)searchController {
    if (searchController.active) {
        NSString *searchString = [self.searchController.searchBar text];
        
        // 1. 获取当前的输入模式
        if (@available(iOS 13.0, *)) {
            UITextInputMode *currentInputMode = searchController.searchBar.searchTextField.textInputMode;
            NSString *keyboardLanguage = currentInputMode.primaryLanguage;
            // 2. 判断是否是中文键盘（可能是 zh-Hans、zh-Hant 等）
            BOOL isChineseKeyboard = [keyboardLanguage hasPrefix:@"zh"];

            // 3. 获取 markedTextRange
            UITextRange *markedRange = searchController.searchBar.searchTextField.markedTextRange;
            // 4. 只有当【使用中文键盘】且【没有拼音未上屏】时才触发搜索
            if (isChineseKeyboard && markedRange != nil) {
                return;
            }
        } else {
            // Fallback on earlier versions
        }

        if (self.searchList!= nil) {
            [self.searchList removeAllObjects];
            if(searchString.length) {
                QOEUAPinyinUtility *pu = [[QOEUAPinyinUtility alloc] init];
                BOOL isChinese = [pu isChinese:searchString];
                for (FootChatUserInfo *friend in self.dataArray) {
                    if ([friend.displayName.lowercaseString containsString:searchString.lowercaseString] || [friend.alias.lowercaseString containsString:searchString.lowercaseString] || [friend.finalName.lowercaseString containsString:searchString.lowercaseString]) {
                        [self.searchList addObject:friend];
                    } else if(!isChinese) {
                        if([pu isMatch:friend.displayName ofPinYin:searchString] ||
                           [pu isMatch:friend.alias ofPinYin:searchString] ||
                           [pu isMatch:friend.finalName ofPinYin:searchString]) {
                            [self.searchList addObject:friend];
                        }
                    }
                }
            }
        }
        self.needSort = YES;
    }
}

+ (NSMutableDictionary *)sortedArrayWithPinYinDic:(NSArray *)userList {
    if (!userList)
        return nil;
    NSArray *_keys = @[
                       wfcstar,
                       @"A",
                       @"B",
                       @"C",
                       @"D",
                       @"E",
                       @"F",
                       @"G",
                       @"H",
                       @"I",
                       @"J",
                       @"K",
                       @"L",
                       @"M",
                       @"N",
                       @"O",
                       @"P",
                       @"Q",
                       @"R",
                       @"S",
                       @"T",
                       @"U",
                       @"V",
                       @"W",
                       @"X",
                       @"Y",
                       @"Z",
                       @"#"
                       ];
    
    NSMutableDictionary *infoDic = [NSMutableDictionary new];
    NSMutableArray *_tempOtherArr = [NSMutableArray new];
    BOOL isReturn = NO;
    NSMutableDictionary *firstLetterDict = [[NSMutableDictionary alloc] init];
    
    NSArray<NSString *> *favUsers = [[FootChatIMService sharedWFCIMService] getFavUsers];
    
    NSMutableArray *favArrays = [[NSMutableArray alloc] init];
    for (NSString *favUser in favUsers) {
        for (FootChatUserInfo *userInfo in userList) {
            if ([userInfo.userId isEqualToString:favUser]) {
                [favArrays addObject:userInfo];
                break;
            }
        }
        
    }
    if (favArrays.count) {
        [infoDic setObject:favArrays forKey:wfcstar];
    }
    
    
    for (NSString *key in _keys) {
        if ([key isEqualToString:wfcstar]) {
            continue;
        }
        if ([_tempOtherArr count]) {
            isReturn = YES;
        }
        NSMutableArray *tempArr = [NSMutableArray new];
        for (id user in userList) {
            NSString *firstLetter;

            FootChatUserInfo *userInfo = (FootChatUserInfo*)user;
            NSString *userName = QXQContactSortName(userInfo);
            
            firstLetter = [firstLetterDict objectForKey:userName];
            if (!firstLetter) {
                firstLetter = [self getFirstUpperLetter:userName];
                [firstLetterDict setObject:firstLetter forKey:userName];
            }
            
            
            if ([firstLetter isEqualToString:key]) {
                [tempArr addObject:user];
            }
            
            if (isReturn)
                continue;
            char c = [firstLetter characterAtIndex:0];
            if (isalpha(c) == 0) {
                [_tempOtherArr addObject:user];
            }
        }
        if (![tempArr count])
            continue;
        [infoDic setObject:tempArr forKey:key];
    }
    if ([_tempOtherArr count])
        [infoDic setObject:_tempOtherArr forKey:@"#"];
    
    NSArray *keys = [[infoDic allKeys]
                     sortedArrayUsingComparator:^NSComparisonResult(id obj1, id obj2) {
                         
                         return [obj1 compare:obj2 options:NSNumericSearch];
                     }];
    NSMutableArray *allKeys = [[NSMutableArray alloc] initWithArray:keys];
    if ([allKeys containsObject:@"#"]) {
        [allKeys removeObject:@"#"];
        [allKeys insertObject:@"#" atIndex:allKeys.count];
    }
    if ([allKeys containsObject:wfcstar]) {
        [allKeys removeObject:wfcstar];
        [allKeys insertObject:wfcstar atIndex:0];
    }
    NSMutableDictionary *resultDic = [NSMutableDictionary new];
    [resultDic setObject:infoDic forKey:@"infoDic"];
    [resultDic setObject:allKeys forKey:@"allKeys"];
    [infoDic enumerateKeysAndObjectsUsingBlock:^(id  _Nonnull key, id  _Nonnull obj, BOOL * _Nonnull stop) {
        NSMutableArray *_tempOtherArr = (NSMutableArray *)obj;
        [_tempOtherArr sortUsingComparator:^NSComparisonResult(id  _Nonnull obj1, id  _Nonnull obj2) {
            FootChatUserInfo *user1 = (FootChatUserInfo *)obj1;
            FootChatUserInfo *user2 = (FootChatUserInfo *)obj2;
            NSString *user1Pinyin = [FootChatContactsVC hanZiToPinYinWithString:QXQContactSortName(user1)];
            NSString *user2Pinyin = [FootChatContactsVC hanZiToPinYinWithString:QXQContactSortName(user2)];
            return [user1Pinyin compare:user2Pinyin];
        }];
    }];
    return resultDic;
}

+ (NSString *)getFirstUpperLetter:(NSString *)hanzi {
    NSString *pinyin = [self hanZiToPinYinWithString:hanzi];
    NSString *firstUpperLetter = [[pinyin substringToIndex:1] uppercaseString];
    if ([firstUpperLetter compare:@"A"] != NSOrderedAscending &&
        [firstUpperLetter compare:@"Z"] != NSOrderedDescending) {
        return firstUpperLetter;
    } else {
        return @"#";
    }
}

+ (NSString *)hanZiToPinYinWithString:(NSString *)hanZi {
    if (!hanZi) {
        return nil;
    }
    if (!hanziStringDict) {
        hanziStringDict = [[NSMutableDictionary alloc] init];
    }
    
    NSString *pinYinResult = [hanziStringDict objectForKey:hanZi];
    if (pinYinResult) {
        return pinYinResult;
    }
    pinYinResult = [NSString string];
    for (int j = 0; j < hanZi.length; j++) {
        NSString *singlePinyinLetter = nil;
        if ([self isChinese:[hanZi substringWithRange:NSMakeRange(j, 1)]]) {
            singlePinyinLetter = [[NSString
                                   stringWithFormat:@"%c", pinyinFirstLetter([hanZi characterAtIndex:j])]
                                  uppercaseString];
        }else{
            singlePinyinLetter = [hanZi substringWithRange:NSMakeRange(j, 1)];
        }
        
        pinYinResult = [pinYinResult stringByAppendingString:singlePinyinLetter];
    }
    [hanziStringDict setObject:pinYinResult forKey:hanZi];
    return pinYinResult;
}

+ (BOOL)isChinese:(NSString *)text
{
    NSString *match = @"(^[\u4e00-\u9fa5]+$)";
    NSPredicate *predicate = [NSPredicate predicateWithFormat:@"SELF matches %@", match];
    return [predicate evaluateWithObject:text];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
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

@end
