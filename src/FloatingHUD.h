#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface FloatingHUDController : NSObject

- (void)showHidden;
- (void)showDownloadingWithProgress:(double)progress status:(NSString *)status;
- (void)showListeningWithLevel:(float)level preview:(NSString *)preview;
- (void)showTranscribing;
- (void)showError:(NSString *)message;

@end

NS_ASSUME_NONNULL_END
