//
//  SelectFootChatGroupVC.m
//  WUHOIBDK
//
//  Created by Ruby on 11/13/23.
//  Copyright © 2023 WildFireChat. All rights reserved.
//

#import "SelectFootChatGroupVC.h"
#import "FootChatMessageVC.h"

#import "FootChatSendBusinessCardsPopView.h"
#import "FootChatForwardContactCell.h"

// 与"选择朋友"页一致：一次最多转发 300 个群，顶部头像栏最多展示 50 个。
static const NSUInteger kForwardGroupMaxSelectCount = 300;
static const NSUInteger kForwardGroupMaxHeadPortraits = 50;

@interface SelectFootChatGroupVC ()<UITableViewDataSource, UITableViewDelegate, UISearchControllerDelegate, UISearchResultsUpdating>

@property (nonatomic, strong)NSMutableArray<FootChatGroupInfo *> *groups;
@property (nonatomic, strong) UIButton *selectAllBtn;
@property (nonatomic, strong) UILabel *remainingCountLabel;

@property (nonatomic, strong) NSMutableArray<FootChatGroupInfo *> *searchList;
@property (nonatomic, strong)  UISearchController       *searchController;
@property UIScrollView *headV;
@property NSMutableArray *selectGroups;
@end

@implementation SelectFootChatGroupVC {
    BOOL _didLoadGroupList;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.navigationController.navigationBar.topItem.backBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"" style:UIBarButtonItemStylePlain target:nil action:nil];
    self.navigationController.navigationBar.shadowImage = UIImage.new;
    self.navigationController.navigationBar.tintColor = [UIColor blackColor];
    [self.navigationController setToolbarHidden:NO animated:animated];
    // 群列表只在本页第一次显示时取一次（原来每次 viewWillAppear 都整表下载并先删光本地群）。
    // 发送成功后本页会关闭，下次进入是新页面，已转发的群仍会被排除。
    if (!_didLoadGroupList) {
        _didLoadGroupList = YES;
        [self refreshList];
    }
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    // 只有本页使用 toolbar，离开时收起，避免带到上一页或其他页面。
    [self.navigationController setToolbarHidden:YES animated:animated];
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (@available(iOS 11, *)) { // https://www.jianshu.com/p/2378ca588efd
        self.navigationItem.hidesSearchBarWhenScrolling = YES;
    }
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.title = LLLLLL(@"SelectGroupChat");
    [self setRightNavi];
    [self setupBottomBar];

    
    _groups = NSMutableArray.new;
    _searchList = NSMutableArray.new;
    _selectGroups = NSMutableArray.new;
    
    self.tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
    self.tableView.backgroundColor = UIColor.whiteColor;
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    [self.tableView registerNib:[UINib nibWithNibName:@"FootChatForwardContactCell" bundle:NSBundle.mainBundle] forCellReuseIdentifier:@"FootChatForwardContactCell"];
    
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onGroupInfoUpdated:) name:kGroupInfoUpdated object:nil];
    
    
    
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
        _searchController.hidesNavigationBarDuringPresentation = YES;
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
}

- (void)refreshList {
    [self.groups removeAllObjects];
    WS(weakself) // 获取当前用户的所有群组，注意这个方法的代价比较大，不建议高频使用
    [[AppService sharedAppService] groupListQuery:^(NSArray<FootChatGroupInfo *> * _Nonnull groups) {
        [[FootChatGroupStore sharedManager] deleteAllGroup];
        [[FootChatGroupStore sharedManager] insertOrUpdateGroupInfos:groups];

        weakself.groups = [NSMutableArray arrayWithArray:groups];
        // 去掉：① 当前对话的群（消息就是从这里转出的）；
        //       ② 分批转发中同一批消息已经转发过的群，再次全选会选到下一批。
        FootChatConversation *source = [weakself sourceConversation];
        NSString *currentGroup = source.type == Group_Type ? source.target : nil;
        NSSet<NSString *> *forwarded = [weakself forwardedGroupIdsForCurrentMessages:NO];
        if (forwarded.count > 0 || currentGroup.length > 0) {
            NSIndexSet *excluded = [weakself.groups indexesOfObjectsPassingTest:^BOOL(FootChatGroupInfo *obj, NSUInteger idx, BOOL *stop) {
                if (obj.target.length == 0) return NO;
                return [obj.target isEqualToString:currentGroup] || [forwarded containsObject:obj.target];
            }];
            [weakself.groups removeObjectsAtIndexes:excluded];
        }
        [weakself updateRemainingCountLabel];
        [weakself.tableView reloadData];
    } error:^(int errCode, NSString * _Nonnull message) {
        
    }];
}
- (void)onGroupInfoUpdated:(NSNotification *)notification {
    NSArray<FootChatGroupInfo *> *groupInfoList = notification.userInfo[@"groupInfoList"];
    for (int i = 0; i < self.groups.count; ++i) {
        for (FootChatGroupInfo *groupInfo in groupInfoList) {
            if([self.groups[i].target isEqualToString:groupInfo.target]) {
                self.groups[i] = groupInfo;
                [self.tableView reloadRowsAtIndexPaths:@[[NSIndexPath indexPathForRow:i inSection:0]] withRowAnimation:UITableViewRowAnimationFade];
            }
        }
    }
}

- (void)freshSelet {
    for (UIView *v in self.headV.subviews) {
        [v removeFromSuperview];
    }
    
    NSUInteger shownCount = MIN(self.selectGroups.count, kForwardGroupMaxHeadPortraits);
    for (int i = 0; i < shownCount; i++) {
        FootChatGroupInfo *groupInfo = self.selectGroups[i];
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
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:[NSString stringWithFormat:@"%@(%lu)",LLLLLL(@"AlertButton"),(unsigned long)_selectGroups.count] style:UIBarButtonItemStyleDone target:self action:@selector(sendAct)];
}

// 待转发消息所在的会话（合并转发取其中原消息的会话）。用于把"当前对话"从转发列表里去掉。
- (FootChatConversation *)sourceConversation {
    FootChatMessage *msg = self.message ?: self.messages.firstObject;
    if (msg.messageUid <= 0 && [msg.content isKindOfClass:[FootChatCompositeMessageContent class]]) {
        msg = ((FootChatCompositeMessageContent *)msg.content).messages.firstObject;
    }
    return msg.conversation;
}

// 记录本次 App 运行期间，每批待转发消息已成功转发过的群，仅存内存，重启 App 后清空。
// key = 当前账号 + 待转发消息的 messageUid 列表；与"选择朋友"页的逻辑一致。
- (NSMutableSet<NSString *> *)forwardedGroupIdsForCurrentMessages:(BOOL)createIfNeeded {
    static NSMutableDictionary<NSString *, NSMutableSet<NSString *> *> *forwardedMap;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ forwardedMap = [NSMutableDictionary dictionary]; });

    // 合并转发的消息是本地构造的，messageUid 为 0；改用其中原始消息的 uid 组成 key（加 composite 前缀），
    // 同一组消息的多次合并转发共用记录，不同组互不影响。其他 uid 为 0 的本地消息不记录。
    NSMutableArray<NSString *> *uids = [NSMutableArray array];
    NSString *prefix = @"";
    if (self.message) {
        if (self.message.messageUid > 0) {
            [uids addObject:[NSString stringWithFormat:@"%lld", self.message.messageUid]];
        } else if ([self.message.content isKindOfClass:[FootChatCompositeMessageContent class]]) {
            prefix = @"composite:";
            for (FootChatMessage *msg in ((FootChatCompositeMessageContent *)self.message.content).messages) {
                if (msg.messageUid <= 0) return nil;
                [uids addObject:[NSString stringWithFormat:@"%lld", msg.messageUid]];
            }
        } else {
            return nil;
        }
    } else {
        for (FootChatMessage *msg in self.messages) {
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

- (void)setupBottomBar {
    // UITableViewController 的 view 就是 tableView，底栏用导航控制器的 toolbar，样式对齐"选择朋友"页。
    UIButton *selectAllBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    [selectAllBtn setImage:[UIImage imageNamed:@"eubnxowN"] forState:UIControlStateNormal];
    [selectAllBtn setImage:[UIImage imageNamed:@"eubnxowS"] forState:UIControlStateSelected];
    [selectAllBtn setTitle:[NSString stringWithFormat:@"   %@", LLLLLL(@"Alls")] forState:UIControlStateNormal];
    [selectAllBtn setTitleColor:[UIColor blackColor] forState:UIControlStateNormal];
    selectAllBtn.titleLabel.font = [UIFont systemFontOfSize:15];
    [selectAllBtn addTarget:self action:@selector(selectAllAct:) forControlEvents:UIControlEventTouchUpInside];
    [selectAllBtn sizeToFit];
    self.selectAllBtn = selectAllBtn;

    UILabel *remainingLabel = [UILabel new];
    remainingLabel.font = [UIFont systemFontOfSize:14];
    remainingLabel.textColor = [UIColor colorWithHexString:@"#888888"];
    remainingLabel.textAlignment = NSTextAlignmentRight;
    self.remainingCountLabel = remainingLabel;
    [self updateRemainingCountLabel];

    UIBarButtonItem *flex = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace target:nil action:nil];
    self.toolbarItems = @[[[UIBarButtonItem alloc] initWithCustomView:selectAllBtn], flex,
                          [[UIBarButtonItem alloc] initWithCustomView:remainingLabel]];
}

- (void)updateRemainingCountLabel {
    NSString *text = [NSString stringWithFormat:LLLLLL(@"ForwardGroupRemainingCount"), (int)self.groups.count];
    self.remainingCountLabel.text = text;
    self.remainingCountLabel.accessibilityLabel = text;
    [self.remainingCountLabel sizeToFit];
}

- (void)showSelectLimitToast {
    [self.view makeToast:[NSString stringWithFormat:LLLLLL(@"ForwardGroupSelectLimit"), (int)kForwardGroupMaxSelectCount]
                duration:1.5 position:CSToastPositionCenter];
}

// 与聊天页输入栏的禁言判断一致（FootChatMessageVC setTargetGroup:）：
// 群开启禁言或本人被单独禁言时不能发言；群主、管理员、白名单成员、extra.speakWhenMuted=1 在群禁言时仍可发言。
- (BOOL)isMutedInGroup:(FootChatGroupInfo *)group {
    if (group.target.length == 0) return NO;
    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    FootChatGroupMember *member = [[FootChatGroupStore sharedManager] getGroupMember:group.target memberId:userId];
    BOOL personallyMuted = member.type == Member_Type_Muted || [member.mute isEqualToString:@"1"];
    if (!group.mute && !personallyMuted) return NO;
    if (userId.length && [group.owner isEqualToString:userId]) return NO;
    if (member.type == Member_Type_Manager) return NO;
    if (group.mute && !personallyMuted) {
        if (member.type == Member_Type_Allowed) return NO;
        NSDictionary *extra = member.extra.length ? member.extra.mj_JSONObject : nil;
        if ([extra isKindOfClass:NSDictionary.class] && [extra[@"speakWhenMuted"] integerValue] == 1) return NO;
    }
    return YES;
}

- (void)selectAllAct:(UIButton *)sender {
    sender.selected = !sender.selected;
    if (sender.selected) {
        // 全选自动跳过被禁言的群。
        NSIndexSet *speakable = [self.groups indexesOfObjectsPassingTest:^BOOL(FootChatGroupInfo *obj, NSUInteger idx, BOOL *stop) {
            return ![self isMutedInGroup:obj];
        }];
        NSArray<FootChatGroupInfo *> *all = [self.groups objectsAtIndexes:speakable];
        if (all.count > kForwardGroupMaxSelectCount) {
            self.selectGroups = [[all subarrayWithRange:NSMakeRange(0, kForwardGroupMaxSelectCount)] mutableCopy];
            [self showSelectLimitToast];
        } else {
            self.selectGroups = [all mutableCopy];
        }
    } else {
        [self.selectGroups removeAllObjects];
    }
    [self freshSelet];
    [self.tableView reloadData];
}

- (void)sendAct {
    if (self.selectGroups.count == 0) {
        [self.view makeToast:LLLLLL(@"SelectGroupChat")];
        return;
    }
    [SVProgressHUD show];
    NSMutableArray *toGroups = [NSMutableArray new];
    NSMutableArray *messageIds = [NSMutableArray new];

    // target 为空时 addObject:nil 会闪退；同时去重。
    NSMutableSet<NSString *> *addedGroupIds = [NSMutableSet set];
    for (FootChatGroupInfo *group in self.selectGroups) {
        NSString *gid = group.target;
        if (gid.length == 0 || [addedGroupIds containsObject:gid]) continue;
        [addedGroupIds addObject:gid];
        [toGroups addObject:gid];
    }
    if (toGroups.count == 0) {
        [SVProgressHUD dismiss];
        [self.view makeToast:LLLLLL(@"SelectGroupChat")];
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
        [[self forwardedGroupIdsForCurrentMessages:YES] addObjectsFromArray:toGroups];
        [SVProgressHUD dismiss];
        [SVProgressHUD showSuccessWithStatus:LLLLLL(@"ForwardSuccess")];
        [self.navigationController popViewControllerAnimated:YES];
    };
    void (^onError)(int, NSString *) = ^(int errCode, NSString *message) {
        [SVProgressHUD dismiss];
        [SVProgressHUD showErrorWithStatus:([message isKindOfClass:NSString.class] && message.length ? message : LLLLLL(@"ForwardFailure"))];
    };

    // 合并转发：新协议，一次 /forwardMessage（messageList + 全部 toGroups），由服务器排队转发。
    if (self.message && self.message.messageUid <= 0) {
        [[AppService sharedAppService] forwardLocalMessageContent:self.message.content toUsers:nil toGroups:toGroups
                                                          success:onSuccess error:onError];
        return;
    }

    [[AppService sharedAppService] forwardMessage:@{@"messageIds": messageIds, @"toGroups": toGroups}
                                          success:onSuccess error:onError];

}

#pragma mark - Table view data source

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (_searchController.active) {
        return _searchList.count;
    }
    return self.groups.count;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    FootChatForwardContactCell *cell = [tableView dequeueReusableCellWithIdentifier:@"FootChatForwardContactCell" forIndexPath:indexPath];
    if (_searchController.active) {
        cell.groupInfo = _searchList[indexPath.row];
    }else {
        cell.groupInfo = self.groups[indexPath.row];
    }
    [cell isselectImg:NO];
    for (FootChatGroupInfo *group in self.selectGroups) {
        if ([group.target isEqualToString:cell.groupInfo.target]) {
            [cell isselectImg:YES];
            break;
        }
    }
    cell.mutedDisabled = [self isMutedInGroup:cell.groupInfo];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    FootChatGroupInfo *groupInfo = (_searchController.active ? _searchList[indexPath.row] : _groups[indexPath.row]);
    // 被禁言的群不能选：转发到这里一定会失败。
    if ([self isMutedInGroup:groupInfo]) {
        [self.view makeToast:LLLLLL(@"ForwardGroupMuted") duration:1.5 position:CSToastPositionCenter];
        return;
    }

    BOOL isselect = NO;
    int i = 0;
    for (FootChatGroupInfo *group in self.selectGroups) {
        if ([group.target isEqualToString:groupInfo.target]) {
            [self.selectGroups removeObjectAtIndex:i];
            isselect = YES;
            break;
        }
        i++;
    }
    if (!isselect) {
        if (self.selectGroups.count >= kForwardGroupMaxSelectCount) {
            [self showSelectLimitToast];
            return;
        }
        [self.selectGroups addObject:groupInfo];
    }
    [self freshSelet];
    [tableView reloadData];
}


- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    return 66.0;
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
        [self.searchList removeAllObjects];
        if (searchString.length > 0) {
            QOEUAPinyinUtility *pu = [[QOEUAPinyinUtility alloc] init];
            BOOL isChinese = [pu isChinese:searchString];
            
            for (FootChatGroupInfo *model in self.groups) {
                if ([model.displayName.lowercaseString containsString:searchString.lowercaseString]) {
                    [self.searchList addObject:model];
                } else if(!isChinese) {
                    if ([pu isMatch:model.displayName ofPinYin:searchString]) {
                        [self.searchList addObject:model];
                    }
                }
            }
        }
    }
    [self.tableView reloadData];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

@end

