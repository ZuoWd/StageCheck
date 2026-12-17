//
//  FootChatAvatarVC.h
//  WUHOIBDK
//
//  Created by Loooooo on 7/22/24.
//

#import "QABWJEFDOCYMainVC.h"

NS_ASSUME_NONNULL_BEGIN

typedef void(^AvatarSetBlock)(NSString *);
@interface FootChatAvatarVC : QABWJEFDOCYMainVC
@property BOOL isRegister;
@property AvatarSetBlock setBlock;
/// 进入时显示的当前头像（注册流程用）：注册时本地"我的资料"缓存里还没有头像，由上一页传入。
/// 有 initialPortraitUrl 时优先显示它，否则显示 initialImage，都没有时按原逻辑读本地缓存。
@property (nonatomic, copy, nullable) NSString *initialPortraitUrl;
@property (nonatomic, strong, nullable) UIImage *initialImage;
@end


@interface FootChatAvatarCVCell : UICollectionViewCell

@property (weak, nonatomic) IBOutlet UIImageView *waxiouvIconV;
@end

NS_ASSUME_NONNULL_END
