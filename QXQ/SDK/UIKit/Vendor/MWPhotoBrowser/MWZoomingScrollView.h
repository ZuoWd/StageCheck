//
//  ZoomingScrollView.h
//  MWPhotoBrowser
//
//  Created by Michael Waterfall on 14/10/2010.
//  Copyright 2010 d3i. All rights reserved.
//

#import <Foundation/Foundation.h>
#import "MWPhotoProtocol.h"
#import "MWTapDetectingImageView.h"
#import "MWTapDetectingView.h"

@class MWPhotoBrowser, MWPhoto, MWCaptionView;

/// 2026-11-22 视频加载转圈（参照微信：细白环 + 头亮尾淡的圆弧旋转，带淡黑投影）。实现在 MWPhotoBrowser.m。
@interface QXQLoadingRingView : UIView
@property (nonatomic, assign) BOOL hidesWhenStopped; // 默认 YES
@property (nonatomic, readonly, getter=isAnimating) BOOL animating;
- (void)startAnimating;
- (void)stopAnimating;
@end

@interface MWZoomingScrollView : UIScrollView <UIScrollViewDelegate, MWTapDetectingImageViewDelegate, MWTapDetectingViewDelegate> {

}

@property () NSUInteger index;
@property (nonatomic) id <MWPhoto> photo;
@property (nonatomic, weak) MWCaptionView *captionView;
@property (nonatomic, weak) UIButton *selectedButton;
@property (nonatomic, weak) UIButton *playButton;
@property (nonatomic, weak) UILabel *videoLoadingLabel;   // 只用于"无法播放"等状态文字
@property (nonatomic, weak) QXQLoadingRingView *videoLoadingSpinner;
// 2026-11-22 视频页封面：由浏览器加在翻页容器上，frame 与内嵌播放器相同、按比例完整显示，
// 不走本页的缩放逻辑（本页自己的图片视图在视频页隐藏）。
@property (nonatomic, weak) UIImageView *videoCoverView; // 2026-11-22 视频加载中：转菊花（原来是"视频加载中..."文字）

-(void)setPhoto:(id<MWPhoto>)photo thumbPhoto:(id<MWPhoto>)thumbPhoto;

- (id)initWithPhotoBrowser:(MWPhotoBrowser *)browser;
- (void)displayImage;
- (void)displayImageFailure;
- (void)setMaxMinZoomScalesForCurrentBounds;
- (void)prepareForReuse;
- (BOOL)displayingVideo;
- (void)setImageHidden:(BOOL)hidden;

@end
