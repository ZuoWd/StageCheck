//
//  FootChatCommunityArticlePublishVC.h
//  WUHOIBDK
//

#import <UIKit/UIKit.h>
@class FootChatArticleModel;

NS_ASSUME_NONNULL_BEGIN

@interface FootChatCommunityArticlePublishVC : UIViewController

@property (nonatomic, copy, nullable) void(^publishSuccessBlock)(void);
@property (nonatomic, strong, nullable) FootChatArticleModel *articleToEdit;

@end

NS_ASSUME_NONNULL_END
