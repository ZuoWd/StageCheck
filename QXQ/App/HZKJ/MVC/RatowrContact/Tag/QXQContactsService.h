#import <Foundation/Foundation.h>
#import <WFChatClient/FootChatContactTagModel.h>
#import <WFChatClient/FootChatGroupInfo.h>
#import <WFChatClient/FootChatGroupMember.h>
#import <WFChatClient/FootChatUserInfo.h>

@class UIView;

NS_ASSUME_NONNULL_BEGIN

typedef void (^QXQContactsErrorBlock)(int errCode, NSString *message);

@protocol QXQContactsService <NSObject>
- (void)friendTagList:(void (^)(NSArray<FootChatContactTagModel *> *tags))successBlock error:(QXQContactsErrorBlock)errorBlock;
- (void)friendTagRename:(NSDictionary *)param success:(void (^)(void))successBlock error:(QXQContactsErrorBlock)errorBlock;
- (void)friendTagMembersRemove:(NSDictionary *)param success:(void (^)(void))successBlock error:(QXQContactsErrorBlock)errorBlock;
- (void)friendTagMembersList:(NSDictionary *)param success:(void (^)(NSArray<FootChatUserInfo *> *friends))successBlock error:(QXQContactsErrorBlock)errorBlock;
- (void)friendTagMembersAdd:(NSDictionary *)param success:(void (^)(void))successBlock error:(QXQContactsErrorBlock)errorBlock;
- (void)friendTagMembersAddMulti:(NSDictionary *)param success:(void (^)(void))successBlock error:(QXQContactsErrorBlock)errorBlock;
- (void)friendTagDelete:(NSDictionary *)param success:(void (^)(void))successBlock error:(QXQContactsErrorBlock)errorBlock;
- (void)friendTagCreate:(NSDictionary *)param success:(void (^)(FootChatContactTagModel *tag))successBlock error:(QXQContactsErrorBlock)errorBlock;
- (void)groupListQuery:(void (^)(NSArray<FootChatGroupInfo *> *groups))successBlock error:(QXQContactsErrorBlock)errorBlock;
- (void)contactsFriendList:(void (^)(NSArray<FootChatUserInfo *> *users, BOOL isCache))successBlock error:(QXQContactsErrorBlock)errorBlock;
- (void)contactsGroupMembers:(NSString *)groupId success:(void (^)(NSArray<FootChatGroupMember *> *members))successBlock error:(QXQContactsErrorBlock)errorBlock;
- (NSDictionary<NSString *, NSArray<FootChatUserInfo *> *> *)contactsSortedUsers:(NSArray<FootChatUserInfo *> *)users;
- (id)contactsShowLoadingInView:(UIView *)view text:(nullable NSString *)text;
- (void)contactsHideLoading:(id)token;
- (void)contactsShowMessage:(NSString *)message inView:(UIView *)view;
- (void)contactsShowSuccess:(NSString *)message;
@end

@interface QXQContactsEnvironment : NSObject
+ (void)setService:(id<QXQContactsService>)service;
+ (nullable id<QXQContactsService>)service;
@end

NS_ASSUME_NONNULL_END
