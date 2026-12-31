#import <AVFoundation/AVFoundation.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface AudioResampler : NSObject

@property (nonatomic, strong, readonly) AVAudioFormat *targetFormat;

- (instancetype)initWithInputFormat:(AVAudioFormat *)inputFormat;
- (nullable NSData *)convertBufferTo16kMonoFloat32:(AVAudioPCMBuffer *)buffer;
+ (float)normalizedLevelForFloat32Data:(NSData *)pcmData;

@end

NS_ASSUME_NONNULL_END
