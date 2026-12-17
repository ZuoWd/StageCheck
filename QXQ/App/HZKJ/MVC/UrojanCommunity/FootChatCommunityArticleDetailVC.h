//
//  FootChatCommunityArticleDetailVC.h
//  WUHOIBDK
//

#import <UIKit/UIKit.h>

@class FootChatArticleModel;

NS_ASSUME_NONNULL_BEGIN

@interface FootChatCommunityArticleDetailVC : UIViewController

@property (nonatomic, strong) FootChatArticleModel *article;
@property (nonatomic, copy) NSString *currentUserId;
@property (nonatomic, copy) NSString *authorPortrait;
@property (nonatomic, copy, nullable) void(^articleDidUpdateBlock)(void);

@end

NS_ASSUME_NONNULL_END
