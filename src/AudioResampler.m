#import "AudioResampler.h"
#import <math.h>

static const double kTargetSampleRate = 16000.0;

@implementation AudioResampler {
    AVAudioFormat *_inputFormat;
    AVAudioConverter *_converter;
}

- (instancetype)initWithInputFormat:(AVAudioFormat *)inputFormat {
    self = [super init];
    if (self) {
        _inputFormat = inputFormat;
        _targetFormat = [[AVAudioFormat alloc] initWithCommonFormat:AVAudioPCMFormatFloat32
                                                         sampleRate:kTargetSampleRate
                                                           channels:1
                                                        interleaved:NO];
        _converter = [[AVAudioConverter alloc] initFromFormat:_inputFormat toFormat:_targetFormat];
    }
    return self;
}

- (nullable NSData *)convertBufferTo16kMonoFloat32:(AVAudioPCMBuffer *)buffer {
    if (![buffer.format isEqual:_inputFormat]) {
        _inputFormat = buffer.format;
        _converter = [[AVAudioConverter alloc] initFromFormat:_inputFormat toFormat:_targetFormat];
    }

    if (buffer.format.sampleRate == kTargetSampleRate &&
        buffer.format.channelCount == 1 &&
        buffer.format.commonFormat == AVAudioPCMFormatFloat32 &&
        buffer.floatChannelData != NULL) {
        return [NSData dataWithBytes:buffer.floatChannelData[0]
                              length:(NSUInteger)buffer.frameLength * sizeof(float)];
    }

    if (!_converter) return nil;

    double ratio = kTargetSampleRate / fmax(1.0, buffer.format.sampleRate);
    AVAudioFrameCount capacity = (AVAudioFrameCount)ceil((double)buffer.frameLength * ratio) + 16;
    AVAudioPCMBuffer *outBuffer = [[AVAudioPCMBuffer alloc] initWithPCMFormat:_targetFormat frameCapacity:capacity];
    if (!outBuffer) return nil;

    __block BOOL consumed = NO;
    NSError *err = nil;
    [_converter convertToBuffer:outBuffer error:&err withInputFromBlock:^AVAudioBuffer * _Nullable(AVAudioPacketCount inNumberOfPackets, AVAudioConverterInputStatus *outStatus) {
        if (consumed) {
            *outStatus = AVAudioConverterInputStatus_NoDataNow;
            return nil;
        }
        consumed = YES;
        *outStatus = AVAudioConverterInputStatus_HaveData;
        return buffer;
    }];

    if (err || outBuffer.frameLength == 0 || outBuffer.floatChannelData == NULL) {
        return nil;
    }

    return [NSData dataWithBytes:outBuffer.floatChannelData[0]
                          length:(NSUInteger)outBuffer.frameLength * sizeof(float)];
}

+ (float)normalizedLevelForFloat32Data:(NSData *)pcmData {
    size_t count = pcmData.length / sizeof(float);
    if (count == 0) return 0.0f;

    const float *samples = (const float *)pcmData.bytes;
    float sumSq = 0.0f;
    for (size_t i = 0; i < count; i++) {
        sumSq += samples[i] * samples[i];
    }
    float rms = sqrtf(sumSq / (float)count);
    float normalized = (rms - 0.003f) / 0.12f;
    return fminf(1.0f, fmaxf(0.0f, normalized));
}

@end
