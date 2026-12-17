//
//  FootChatForwardContactVC.m
//  WildFireChat
//
//  Created by wtb on 2025/4/23.
//  Copyright © 2025 WildFireChat. All rights reserved.
//

#import "FootChatForwardContactVC.h"

#import "FootChatMessageVC.h"

#import "FootChatSendBusinessCardsPopView.h"
#import "FootChatForwardContactCell.h"

// 一次转发最多选择的好友数。全选上千人时会一次创建上千个头像视图并发起下载，导致卡死/闪退。
static const NSUInteger kForwardMaxSelectCount = 300;
// 顶部已选头像栏最多展示的头像数，避免选满时一次创建 300 个视图。
static const NSUInteger kForwardMaxHeadPortraits = 50;

@interface FootChatForwardContactVC ()<UITableViewDataSource, UITableViewDelegate, UISearchControllerDelegate, UISearchResultsUpdating>

@property (nonatomic, strong)  UISearchController       *searchController;
@property UIScrollView *headV;

@property(nonatomic, strong) NSMutableDictionary *resultDic;
@property (nonatomic, strong)NSMutableArray<FootChatUserInfo *> *dataArray;
@property (nonatomic, strong)NSMutableArray<FootChatUserInfo *> *selectedContacts;
@property (nonatomic, strong) UILabel *remainingCountLabel;

@property(nonatomic, strong)UIActivityIndicatorView *activityIndicator;

@property (nonatomic, strong) NSMutableArray<FootChatUserInfo *> *searchList;


@property(nonatomic, strong) NSDictionary *allFriendSectionDic;
@property(nonatomic, strong) NSArray *allKeys;


@property(nonatomic, assign)BOOL sorting;
@property(nonatomic, assign)BOOL needSort;

@property (nonatomic, strong) UIView *topBgView;
@property (nonatomic, strong) UILabel *titleLabel;

@property (nonatomic, strong) UITableView *tableView;
@end

static NSMutableDictionary *hanziStringDict = nil;
static NSString *wfcstar = @"☆";

@implementation FootChatForwardContactVC

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    
    self.dataArray = [[NSMutableArray alloc] init];
    [self loadContact:NO];
}

- (void)loadContact:(BOOL)forceLoadFromRemote {
    [self.dataArray removeAllObjects];
    NSArray *userIdList;
    if (self.candidateUsers.count) {
        userIdList = self.candidateUsers;
    } else {
        userIdList = [[FootChatUserStore sharedManager] getMyFriendList];
        if ([[NSUserDefaults standardUserDefaults] boolForKey:@"wfc_uikit_had_pc_session"]) {
            if (![userIdList containsObject:[FootChatConfigManager globalManager].fileTransferId]) {
                NSMutableArray *ma = [userIdList mutableCopy];
                [ma addObject:[FootChatConfigManager globalManager].fileTransferId];
                userIdList = [ma copy];
            }
        }
    }
    self.dataArray = [[[FootChatUserStore sharedManager] getUserInfos:userIdList inGroup:self.groupId] mutableCopy];
    // 去掉：① 当前对话的好友（消息就是从这里转出的，不需要再转回去）；
    //       ② 分批转发中同一批消息已经转发过的好友，再次全选会选到下一批。
    FootChatConversation *source = [self sourceConversation];
    NSString *currentTarget = source.type == Single_Type ? source.target : nil;
    NSSet<NSString *> *forwarded = [self forwardedUserIdsForCurrentMessages:NO];
    if (forwarded.count > 0 || currentTarget.length > 0) {
        NSIndexSet *excluded = [self.dataArray indexesOfObjectsPassingTest:^BOOL(FootChatUserInfo *obj, NSUInteger idx, BOOL *stop) {
            if (obj.userId.length == 0) return NO;
            return [obj.userId isEqualToString:currentTarget] || [forwarded containsObject:obj.userId];
        }];
        [self.dataArray removeObjectsAtIndexes:excluded];
    }
    [self updateRemainingCountLabel];
//    for (FootChatUserInfo *userinfo in self.dataArray) {
//        NSLog(@"toJsonObj===%@",userinfo.toJsonObj);
//    }
    self.needSort = YES;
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

- (void)sortAndRefreshWithList:(NSArray *)friendList {
    self.sorting = YES;
    dispatch_async(dispatch_get_global_queue(0, 0), ^{
        self.resultDic = [FootChatForwardContactVC sortedArrayWithPinYinDic:friendList];
        dispatch_async(dispatch_get_main_queue(), ^{
            self.allFriendSectionDic = self.resultDic[@"infoDic"];
            self.allKeys = self.resultDic[@"allKeys"];
            
            [self.tableView reloadData];
            self.sorting = NO;
            if (self.needSort) {
                self.needSort = self.needSort;
            }
            [self.activityIndicator stopAnimating];
            self.activityIndicator.hidden = YES;
        });
    });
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

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (@available(iOS 11, *)) { // https://www.jianshu.com/p/2378ca588efd
        self.navigationItem.hidesSearchBarWhenScrolling = YES;
    }
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.title = self.candidateTitle.length ? self.candidateTitle : LLLLLL(@"SelectFriend");
    [self setRightNavi];

    
    _searchList = NSMutableArray.new;
    _selectedContacts = NSMutableArray.new;
    
    UIView *bottomV = [[UIView alloc] initWithFrame:CGRectMake(0, self.view.bounds.size.height-60, self.view.bounds.size.width, 60)];
    bottomV.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:bottomV];
    [NSLayoutConstraint activateConstraints:@[
        [bottomV.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [bottomV.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [bottomV.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor],
        [bottomV.heightAnchor constraintEqualToConstant:60],
    ]];
    
    UIButton *selectAllBtn = [UIButton new];
    selectAllBtn.translatesAutoresizingMaskIntoConstraints = NO;
    selectAllBtn.backgroundColor = [UIColor clearColor];
    [selectAllBtn setImage:[UIImage imageNamed:@"eubnxowN"] forState:UIControlStateNormal];
    [selectAllBtn setImage:[UIImage imageNamed:@"eubnxowS"] forState:UIControlStateSelected];
    [selectAllBtn setTitle:[NSString stringWithFormat:@"   %@",LLLLLL(@"Alls")]  forState:UIControlStateNormal];
    [selectAllBtn setTitleColor:[UIColor blackColor] forState:UIControlStateNormal];
    selectAllBtn.titleLabel.font = [UIFont systemFontOfSize:15];
    [selectAllBtn addTarget:self action:@selector(selectAllAct:) forControlEvents:UIControlEventTouchUpInside];
    [bottomV addSubview:selectAllBtn];
    [NSLayoutConstraint activateConstraints:@[
        [selectAllBtn.leadingAnchor constraintEqualToAnchor:bottomV.leadingAnchor constant:20],
        [selectAllBtn.centerYAnchor constraintEqualToAnchor:bottomV.centerYAnchor],
        [selectAllBtn.heightAnchor constraintEqualToConstant:50],
//        [selectAllBtn.widthAnchor constraintEqualToConstant:80],
    ]];

    // 底栏右侧显示待转发好友总数（已排除本批消息已转发过的好友），每次转发成功后随之减少。
    UILabel *remainingLabel = [UILabel new];
    remainingLabel.translatesAutoresizingMaskIntoConstraints = NO;
    remainingLabel.font = [UIFont systemFontOfSize:14];
    remainingLabel.textColor = [UIColor colorWithHexString:@"#888888"];
    remainingLabel.textAlignment = NSTextAlignmentRight;
    [bottomV addSubview:remainingLabel];
    self.remainingCountLabel = remainingLabel;
    [NSLayoutConstraint activateConstraints:@[
        [remainingLabel.trailingAnchor constraintEqualToAnchor:bottomV.trailingAnchor constant:-20],
        [remainingLabel.centerYAnchor constraintEqualToAnchor:bottomV.centerYAnchor],
        [remainingLabel.leadingAnchor constraintGreaterThanOrEqualToAnchor:selectAllBtn.trailingAnchor constant:12],
    ]];
    [self updateRemainingCountLabel];
    
    self.tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStylePlain];
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    self.tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
    self.tableView.backgroundColor = UIColor.whiteColor;
    self.tableView.delegate = self;
    self.tableView.dataSource = self;
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    [self.tableView registerNib:[UINib nibWithNibName:@"FootChatForwardContactCell" bundle:NSBundle.mainBundle] forCellReuseIdentifier:@"FootChatForwardContactCell"];
    [self.view addSubview:self.tableView];
    [NSLayoutConstraint activateConstraints:@[
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.tableView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.tableView.bottomAnchor constraintEqualToAnchor:bottomV.topAnchor],
    ]];

    self.searchController = [[UISearchController alloc] initWithSearchResultsController:nil];
    self.searchController.searchResultsUpdater = self;
    self.searchController.delegate = self;
    self.searchController.dimsBackgroundDuringPresentation = YES;
    
    
    if (@available(iOS 13, *)) {
        self.searchController.searchBar.searchBarStyle = UISearchBarStyleDefault;
        UIImage* searchBarBg = [UIImage imageWithColor:RGBA(0xF6F6F6) size:CGSizeMake(WIDTH - 15 * 2, 36) cornerRadius:10];
        [self.searchController.searchBar setSearchFieldBackgroundImage:searchBarBg forState:UIControlStateNormal];
    } else {
        [self.searchController.searchBar setValue:LLLLLL(@"Cancel") forKey:@"_cancelButtonText"];
    }
    if (@available(iOS 9.1, *)) {
        self.searchController.obscuresBackgroundDuringPresentation = NO;
    }
    [self.searchController.searchBar setPlaceholder:LLLLLL(@"Search")];
    
    if (@available(iOS 11.0, *)) {
        self.navigationItem.searchController = _searchController;
        // 搜索时不隐藏导航栏：右上角"确定"按钮在导航栏上，原来搜索时导航栏被隐藏，只剩搜索框的"取消"，选中好友后无法确定
        _searchController.hidesNavigationBarDuringPresentation = NO;
        self.navigationItem.hidesSearchBarWhenScrolling = NO;
    } else {
        _searchController.searchBar.backgroundImage = UIImage.new;
        _searchController.searchBar.backgroundColor = UIColor.whiteColor;

        self.tableView.tableHeaderView = _searchController.searchBar;
        self.tableView.tableHeaderView.backgroundColor = UIColor.whiteColor;
    }
    
    
    self.headV = [[UIScrollView alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, 70)];
    self.tableView.tableHeaderView = _headV;
    // 这句话可以解决 self.tableView.tableHeaderView = _searchController.searchBar 导致的搜索栏下滑灰色的问题
    self.tableView.backgroundView = UIView.new;
    
    self.definesPresentationContext = YES;
    [self.view bringSubviewToFront:self.activityIndicator];
}

// 待转发消息所在的会话（合并转发取其中原消息的会话）。用于把"当前对话"从转发列表里去掉。
- (FootChatConversation *)sourceConversation {
    FootChatMessage *msg = self.message ?: self.messages.firstObject;
    if (msg.messageUid <= 0 && [msg.content isKindOfClass:[FootChatCompositeMessageContent class]]) {
        msg = ((FootChatCompositeMessageContent *)msg.content).messages.firstObject;
    }
    return msg.conversation;
}

// 记录本次 App 运行期间，每批待转发消息已成功转发过的好友，仅存内存，重启 App 后清空。
// key = 当前账号 + 待转发消息的 messageUid 列表，换一批消息或换账号不受影响。
- (NSMutableSet<NSString *> *)forwardedUserIdsForCurrentMessages:(BOOL)createIfNeeded {
    return [FootChatForwardContactVC forwardedUserIdsForMessage:self.message messages:self.messages create:createIfNeeded];
}

// 选择朋友、选择标签共用同一份记录：通过任一页面转发成功的人，在另一页面也会被排除
+ (NSMutableSet<NSString *> *)forwardedUserIdsForMessage:(FootChatMessage *)message
                                                messages:(NSArray<FootChatMessage *> *)messages
                                                  create:(BOOL)createIfNeeded {
    static NSMutableDictionary<NSString *, NSMutableSet<NSString *> *> *forwardedMap;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ forwardedMap = [NSMutableDictionary dictionary]; });

    // 合并转发的消息是本地构造的，messageUid 为 0；改用其中原始消息的 uid 组成 key（加 composite 前缀），
    // 同一组消息的多次合并转发共用记录，不同组互不影响。其他 uid 为 0 的本地消息不记录。
    NSMutableArray<NSString *> *uids = [NSMutableArray array];
    NSString *prefix = @"";
    if (message) {
        if (message.messageUid > 0) {
            [uids addObject:[NSString stringWithFormat:@"%lld", message.messageUid]];
        } else if ([message.content isKindOfClass:[FootChatCompositeMessageContent class]]) {
            prefix = @"composite:";
            for (FootChatMessage *msg in ((FootChatCompositeMessageContent *)message.content).messages) {
                if (msg.messageUid <= 0) return nil;
                [uids addObject:[NSString stringWithFormat:@"%lld", msg.messageUid]];
            }
        } else {
            return nil;
        }
    } else {
        for (FootChatMessage *msg in messages) {
            if (msg.messageUid <= 0) return nil;
            [uids addObject:[NSString stringWithFormat:@"%lld", msg.messageUid]];
        }
    }
    if (uids.count == 0) return nil;
    [uids sortUsingSelector:@selector(compare:)];
    NSString *account = [[NSUserDefaults standardUserDefaults] stringForKey:@"savedUserId"] ?: @"";
    NSString *key = [NSString stringWithFormat:@"%@|%@%@", account, prefix, [uids componentsJoinedByString:@","]];

    NSMutableSet<NSString *> *set = forwardedMap[key];
    if (!set && createIfNeeded) {
        set = [NSMutableSet set];
        forwardedMap[key] = set;
    }
    return set;
}

- (void)updateRemainingCountLabel {
    NSString *text = [NSString stringWithFormat:LLLLLL(@"ForwardRemainingCount"), (int)self.dataArray.count];
    self.remainingCountLabel.text = text;
    self.remainingCountLabel.accessibilityLabel = text;
}

- (void)showSelectLimitToast {
    [self.view makeToast:[NSString stringWithFormat:LLLLLL(@"ForwardSelectLimit"), (int)kForwardMaxSelectCount]
                duration:1.5 position:CSToastPositionCenter];
}

// 按列表显示顺序（拼音分组）取联系人，全选超过上限时选中的是用户看到的前 N 个。
- (NSArray<FootChatUserInfo *> *)contactsInDisplayOrder {
    NSMutableArray<FootChatUserInfo *> *ordered = [NSMutableArray array];
    for (NSString *key in self.allKeys) {
        NSArray *section = self.allFriendSectionDic[key];
        if ([section isKindOfClass:NSArray.class]) [ordered addObjectsFromArray:section];
    }
    return ordered.count > 0 ? ordered : [self.dataArray copy];
}

- (void)selectAllAct:(UIButton *)sender {
    sender.selected = !sender.selected;
    if (sender.selected) {
        NSArray<FootChatUserInfo *> *all = [self contactsInDisplayOrder];
        if (all.count > kForwardMaxSelectCount) {
            _selectedContacts = [[all subarrayWithRange:NSMakeRange(0, kForwardMaxSelectCount)] mutableCopy];
            // 全选超过上限：提示"单次转发最多300人，本次选择了xx人"，转发成功后这些人被排除，下次全选接着选剩下的
            [self.view makeToast:[NSString stringWithFormat:LLLLLL(@"ForwardTagLimitPicked"), (int)kForwardMaxSelectCount, (int)_selectedContacts.count]
                        duration:2 position:CSToastPositionCenter];
        } else {
            _selectedContacts = [NSMutableArray arrayWithArray:all];
        }
    } else  {
        [_selectedContacts removeAllObjects];
    }

    [self freshSelet];
    [self.tableView reloadData];
}

- (void)freshSelet {
    for (UIView *v in self.headV.subviews) {
        [v removeFromSuperview];
    }
    
    NSUInteger shownCount = MIN(self.selectedContacts.count, kForwardMaxHeadPortraits);
    for (int i = 0; i < shownCount; i++) {
        FootChatUserInfo *groupInfo = self.selectedContacts[i];
        UIImageView *portraitImgView = [[UIImageView alloc] initWithFrame:CGRectMake(18+58*i, 15, 40, 40)];
        portraitImgView.clipsToBounds = YES;
        portraitImgView.layer.cornerRadius = 20;
        [portraitImgView sd_setImageWithURL:URL(groupInfo.portrait) placeholderImage:[FootChatImage imageNamed:@"groupIcon"] options:SDWebImageScaleDownLargeImages
                                         context:@{SDWebImageContextImageForceDecodePolicy : @(SDImageForceDecodePolicyNever), SDWebImageContextStoreCacheType : @(SDImageCacheTypeDisk)}];
        [self.headV addSubview:portraitImgView];
    }
    [self.headV setContentSize:CGSizeMake(18+58*shownCount, 0)];
    
    [self setRightNavi];
}

- (void)setRightNavi {
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:[NSString stringWithFormat:@"%@(%lu)",LLLLLL(@"AlertButton"),(unsigned long)_selectedContacts.count] style:UIBarButtonItemStyleDone target:self action:@selector(sendAct)];
}

- (void)sendAct {
    if (self.selectedContacts.count == 0) {
        [self.view makeToast:LLLLLL(@"SelectFriend")];
        return;
    }
    [SVProgressHUD show];
    NSMutableArray *toUsers = [NSMutableArray new];
    NSMutableArray *messageIds = [NSMutableArray new];

    // 个别用户信息可能缺 userId，addObject:nil 会直接闪退；同时去重。
    NSMutableSet<NSString *> *addedUserIds = [NSMutableSet set];
    for (FootChatUserInfo *userInfo in self.selectedContacts) {
        NSString *userId = userInfo.userId;
        if (userId.length == 0 || [addedUserIds containsObject:userId]) continue;
        [addedUserIds addObject:userId];
        [toUsers addObject:userId];
    }
    if (toUsers.count == 0) {
        [SVProgressHUD dismiss];
        [self.view makeToast:LLLLLL(@"SelectFriend")];
        return;
    }
    
    if (self.message) {
        [messageIds addObject:[NSString stringWithFormat:@"%lld", self.message.messageUid]];
    } else {
        for (int i = 0; i<self.messages.count;i++) {
            FootChatMessage *msg = self.messages[i];
            [messageIds addObject:[NSString stringWithFormat:@"%lld", msg.messageUid]];
        }
    }
    
    void (^onSuccess)(void) = ^{
        // 只在成功后记录，失败的这批下次仍会出现在列表里。
        [[self forwardedUserIdsForCurrentMessages:YES] addObjectsFromArray:toUsers];
        [SVProgressHUD dismiss];
        [SVProgressHUD showSuccessWithStatus:LLLLLL(@"ForwardSuccess")];
        [self.navigationController popViewControllerAnimated:YES];
    };
    void (^onError)(int, NSString *) = ^(int errCode, NSString *message) {
        [SVProgressHUD dismiss];
        [SVProgressHUD showErrorWithStatus:([message isKindOfClass:NSString.class] && message.length ? message : LLLLLL(@"ForwardFailure"))];
    };

    // 合并转发的"聊天记录"是本地构造的，messageUid 为 0，不能用 messageIds；
    // 走新协议：上传聊天记录后，一次 /forwardMessage（messageList + 全部 toUsers），由服务器排队转发。
    if (self.message && self.message.messageUid <= 0) {
        [[AppService sharedAppService] forwardLocalMessageContent:self.message.content toUsers:toUsers toGroups:nil
                                                          success:onSuccess error:onError];
        return;
    }

    [[AppService sharedAppService] forwardMessage:@{@"messageIds": messageIds, @"toUsers": toUsers}
                                          success:onSuccess error:onError];

}

#pragma mark - Table view data source

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return self.allKeys.count;
}


- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (self.allKeys.count == 0) {
        return 0;
    }
    NSArray *dataSource;
    dataSource = self.allFriendSectionDic[self.allKeys[section]];
    return dataSource.count;
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    return 18.0;
}

- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    if (self.allKeys.count == 0) {
        return nil;
    }
    NSString *title;
    title = self.allKeys[section];
    UIView *view = [[UIView alloc] initWithFrame:CGRectMake(0, 0, self.view.frame.size.width, 18)];
    view.backgroundColor = [UIColor colorWithHexString:@"#F6F6F6"];
    UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(18, 0, self.view.frame.size.width, 18)];
    label.font = [UIFont pingFangSCWithWeight:FontWeightStyleRegular size:12];
    label.textColor = [UIColor colorWithHexString:@"#2C2C2C"];
    label.textAlignment = NSTextAlignmentLeft;
    if ([title isEqualToString:wfcstar]) {
        title = LLLLLL(@"StarFriends");
    }
    label.text = [NSString stringWithFormat:@"%@", title];
    [view addSubview:label];
    return view;
}


- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {    
    NSArray *dataSource;
    dataSource = self.allFriendSectionDic[self.allKeys[indexPath.section]];

    FootChatForwardContactCell *cell = [tableView dequeueReusableCellWithIdentifier:@"FootChatForwardContactCell" forIndexPath:indexPath];
    FootChatUserInfo *userInfo = dataSource[indexPath.row];
    [cell setUseInfo:userInfo];
    [cell isselectImg:NO];
    for (FootChatUserInfo *user in self.selectedContacts) {
        if ([user.userId isEqualToString:userInfo.userId]) {
            [cell isselectImg:YES];
            break;
        }
    }
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSArray *dataSource;
    dataSource = self.allFriendSectionDic[self.allKeys[indexPath.section]];
    FootChatUserInfo *userInfo = dataSource[indexPath.row];
    
    BOOL isselect = NO;
    int i = 0;
    for (FootChatUserInfo *user in self.selectedContacts) {
        if ([user.userId isEqualToString:userInfo.userId]) {
            [self.selectedContacts removeObjectAtIndex:i];
            isselect = YES;
            break;
        }
        i++;
    }
    if (!isselect) {
        if (self.selectedContacts.count >= kForwardMaxSelectCount) {
            [self showSelectLimitToast];
            return;
        }
        [self.selectedContacts addObject:userInfo];
    }
    [self freshSelet];
    [tableView reloadData];
}


- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    return 70.0;
}

- (NSArray<NSString *> *)sectionIndexTitlesForTableView:(UITableView *)tableView {
    if (@available(iOS 11.0, *)) {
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


- (void)scrollViewWillBeginDragging:(UIScrollView *)scrollView {
    if (self.searchController.active) {
        [self.searchController.searchBar resignFirstResponder];
    }
}

#pragma mark - UISearchControllerDelegate

- (void)willPresentSearchController:(UISearchController *)searchController {
}
- (void)didPresentSearchController:(UISearchController *)searchController {
}
- (void)willDismissSearchController:(UISearchController *)searchController {
}

- (void)updateSearchResultsForSearchController:(UISearchController *)searchController {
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
                    if ([friend.displayName.lowercaseString containsString:searchString.lowercaseString] || [friend.alias.lowercaseString containsString:searchString.lowercaseString] ||
                        [friend.finalName.lowercaseString containsString:searchString.lowercaseString]) {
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

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

+ (NSMutableDictionary *)sortedArrayWithPinYinDic:(NSArray *)userList {
    if (!userList)
        return nil;
    NSArray *_keys = @[wfcstar,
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
                       @"#"];
    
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
            NSString *userName = userInfo.displayName;
            if (userInfo.groupAlias.length) {
                userName = userInfo.groupAlias;
            }
            if (userInfo.alias.length) {
                userName = userInfo.alias;
            }
            if (userInfo.finalName.length) {
                userName = userInfo.finalName;
            }
            if (userName.length == 0) {
                // 2026-12-05 只用于分组排序的兜底，不写回 userInfo.displayName（模型数据要保持原样）
                userName = LLLLLL(@"User");
            }
            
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
            NSString *user1Pinyin = [FootChatForwardContactVC hanZiToPinYinWithString:user1.finalName];
            NSString *user2Pinyin = [FootChatForwardContactVC hanZiToPinYinWithString:user2.finalName];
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
