//
//  FootChatForwardTagVC.m
//  WildFireChat
//
//  Created by OpenAI on 2026/04/02.
//
// 转发-选择标签：与通讯录标签页一样先列出标签，点标签进入该标签的成员列表，
// 在成员里勾选后转发。成员选择页复用"选择朋友"（FootChatForwardContactVC，只显示该标签成员），
// 所以 300 人上限、全选只选前 300、排除当前对话和这批消息已转发过的人、待转发人数、搜索等与选择朋友完全一致。

#import "FootChatForwardTagVC.h"

#import "FootChatTagCell.h"
#import "AppService.h"
#import "SVProgressHUD.h"
#import "FootChatForwardContactVC.h"

@interface FootChatForwardTagVC () <UITableViewDelegate, UITableViewDataSource, UISearchResultsUpdating, UISearchControllerDelegate>

@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UISearchController *searchController;
@property (nonatomic, strong) NSMutableArray<FootChatContactTagModel *> *tags;
@property (nonatomic, strong) NSMutableArray<FootChatContactTagModel *> *filteredTags;
// 正在拉取成员的标签，防止连点重复进入
@property (nonatomic, copy) NSString *loadingTagId;
// 标签 id → 成员 userId。列表人数显示"成员数 - 这批消息已转发过的人"，需要成员名单
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSArray<NSString *> *> *tagMemberMap;

@end

@implementation FootChatForwardTagVC

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.whiteColor;
    self.navigationItem.title = LLLLLL(@"Biaoqian_import_tag_picker_title");

    self.tags = [NSMutableArray array];
    self.filteredTags = [NSMutableArray array];
    self.tagMemberMap = [NSMutableDictionary dictionary];

    [self setupTableView];
    [self setupSearchController];
    [self refreshList];
}

- (void)setupTableView {
    self.tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStylePlain];
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    self.tableView.backgroundColor = UIColor.whiteColor;
    self.tableView.delegate = self;
    self.tableView.dataSource = self;
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
    [self.tableView registerClass:[FootChatTagCell class] forCellReuseIdentifier:@"FootChatTagCell"];
    [self.view addSubview:self.tableView];
    [NSLayoutConstraint activateConstraints:@[
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.tableView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];
}

- (void)setupSearchController {
    self.searchController = [[UISearchController alloc] initWithSearchResultsController:nil];
    self.searchController.searchResultsUpdater = self;
    self.searchController.delegate = self;
    self.searchController.obscuresBackgroundDuringPresentation = NO;
    [self.searchController.searchBar setPlaceholder:LLLLLL(@"Search")];

    if (@available(iOS 13, *)) {
        UIImage *searchBarBg = [UIImage imageWithColor:RGBA(0xF6F6F6) size:CGSizeMake(WIDTH - 15 * 2, 36) cornerRadius:10];
        [self.searchController.searchBar setSearchFieldBackgroundImage:searchBarBg forState:UIControlStateNormal];
    }

    if (@available(iOS 11.0, *)) {
        self.navigationItem.searchController = self.searchController;
        self.navigationItem.hidesSearchBarWhenScrolling = NO;
        self.searchController.hidesNavigationBarDuringPresentation = NO;
    } else {
        self.tableView.tableHeaderView = self.searchController.searchBar;
    }
    self.definesPresentationContext = YES;
}

// 从成员页转发完返回时，按最新的已转发记录刷新人数
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.tableView reloadData];
}

- (NSSet<NSString *> *)forwardedUserIds {
    return [FootChatForwardContactVC forwardedUserIdsForMessage:self.message messages:self.messages create:NO] ?: [NSSet set];
}

// 列表显示的人数：有成员名单时为成员数减去已转发的人；没有名单时用服务器给的 memberCount
- (NSString *)countTextOfTag:(FootChatContactTagModel *)tag {
    NSArray<NSString *> *members = tag.id.length ? self.tagMemberMap[tag.id] : nil;
    if (members) {
        NSSet *forwarded = [self forwardedUserIds];
        NSUInteger left = 0;
        for (NSString *uid in members) if (![forwarded containsObject:uid]) left++;
        return [NSString stringWithFormat:@"(%lu)", (unsigned long)left];
    }
    return tag.memberCount.length > 0 ? [NSString stringWithFormat:@"(%@)", tag.memberCount] : @"";
}

// 这批消息之前转发过（如从选择朋友页转过）：进入页面就拉取各标签成员，人数直接显示扣减后的
- (void)preloadMembersIfNeeded {
    if ([self forwardedUserIds].count == 0) return;
    for (FootChatContactTagModel *tag in self.tags) {
        NSString *tagId = tag.id;
        if (tagId.length == 0 || self.tagMemberMap[tagId]) continue;
        __weak typeof(self) weakSelf = self;
        [[AppService sharedAppService] friendTagMembersList:@{@"tagId" : tagId} success:^(NSArray<FootChatUserInfo *> * _Nonnull friends) {
            NSMutableOrderedSet<NSString *> *ids = [NSMutableOrderedSet orderedSet];
            for (FootChatUserInfo *userInfo in friends) {
                if (userInfo.userId.length > 0) [ids addObject:userInfo.userId];
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                weakSelf.tagMemberMap[tagId] = ids.array;
                [weakSelf.tableView reloadData];
            });
        } error:^(int errCode, NSString * _Nonnull message) {
        }];
    }
}

- (void)refreshList {
    __weak typeof(self) weakSelf = self;
    [[AppService sharedAppService] friendTagList:^(NSArray<FootChatContactTagModel *> * _Nonnull tags) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        [strongSelf.tags removeAllObjects];
        [strongSelf.tags addObjectsFromArray:tags ?: @[]];
        [strongSelf reloadFilteredTagsWithKeyword:strongSelf.searchController.searchBar.text ?: @""];
        [strongSelf preloadMembersIfNeeded];
    } error:^(int errCode, NSString * _Nonnull message) {
    }];
}

- (void)reloadFilteredTagsWithKeyword:(NSString *)keyword {
    [self.filteredTags removeAllObjects];
    NSString *lowerKeyword = keyword.lowercaseString;
    if (lowerKeyword.length == 0) {
        [self.filteredTags addObjectsFromArray:self.tags];
    } else {
        for (FootChatContactTagModel *tag in self.tags) {
            if ([tag.name.lowercaseString containsString:lowerKeyword]) {
                [self.filteredTags addObject:tag];
            }
        }
    }
    [self.tableView reloadData];
}

// 点标签：拉取成员后进入成员选择页
- (void)openTag:(FootChatContactTagModel *)tag {
    NSString *tagId = tag.id ?: @"";
    if (tagId.length == 0 || self.loadingTagId) return;
    self.loadingTagId = tagId;
    [SVProgressHUD show];
    __weak typeof(self) weakSelf = self;
    [[AppService sharedAppService] friendTagMembersList:@{@"tagId" : tagId} success:^(NSArray<FootChatUserInfo *> * _Nonnull friends) {
        NSMutableOrderedSet<NSString *> *ids = [NSMutableOrderedSet orderedSet];
        for (FootChatUserInfo *userInfo in friends) {
            if (userInfo.userId.length > 0) [ids addObject:userInfo.userId];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) return;
            self.loadingTagId = nil;
            [SVProgressHUD dismiss];
            self.tagMemberMap[tagId] = ids.array;
            [self.tableView reloadData];
            if (ids.count == 0) {
                [self.view makeToast:LLLLLL(@"Biaoqian_detail_empty") duration:1 position:CSToastPositionCenter];
                return;
            }
            // 这批消息已转发给该标签所有人
            NSSet *forwarded = [FootChatForwardContactVC forwardedUserIdsForMessage:self.message messages:self.messages create:NO];
            if (forwarded.count && [[NSSet setWithArray:ids.array] isSubsetOfSet:forwarded]) {
                [self.view makeToast:LLLLLL(@"ForwardTagAllForwarded") duration:1.5 position:CSToastPositionCenter];
                return;
            }
            FootChatForwardContactVC *vc = [[FootChatForwardContactVC alloc] init];
            vc.message = self.message;
            vc.messages = self.messages;
            vc.candidateUsers = ids.array;
            vc.candidateTitle = tag.name;
            vc.hidesBottomBarWhenPushed = YES;
            [self.navigationController pushViewController:vc animated:YES];
        });
    } error:^(int errCode, NSString * _Nonnull message) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) return;
            self.loadingTagId = nil;
            [SVProgressHUD dismiss];
            [self.view makeToast:([message isKindOfClass:NSString.class] && message.length ? message : LLLLLL(@"ForwardFailure"))
                        duration:1 position:CSToastPositionCenter];
        });
    }];
}

#pragma mark - UITableViewDataSource

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.filteredTags.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    FootChatTagCell *cell = [tableView dequeueReusableCellWithIdentifier:@"FootChatTagCell" forIndexPath:indexPath];
    FootChatContactTagModel *tag = self.filteredTags[indexPath.row];
    [cell configWithTitle:tag.name ?: @"" countText:[self countTextOfTag:tag] membersText:@""];
//    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return cell;
}

#pragma mark - UITableViewDelegate

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    return 64.0;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    [self openTag:self.filteredTags[indexPath.row]];
}

#pragma mark - UISearchResultsUpdating

- (void)updateSearchResultsForSearchController:(UISearchController *)searchController {
    [self reloadFilteredTagsWithKeyword:searchController.searchBar.text ?: @""];
}

@end
