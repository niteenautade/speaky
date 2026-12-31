#import "AudioGainProcessor.h"
#import <math.h>

@implementation AudioGainProcessor {
    float _prevIn;
    float _prevOut;
    float _currentGain;
    float _noiseFloorRMS;
}

- (instancetype)init {
    return [self initWithMode:MicGainModeAuto];
}

- (instancetype)initWithMode:(MicGainMode)mode {
    self = [super init];
    if (self) {
        _mode = mode;
        [self reset];
    }
    return self;
}

- (void)reset {
    _prevIn = 0.0f;
    _prevOut = 0.0f;
    _currentGain = (_mode == MicGainModeHighBoost) ? 4.0f : ((_mode == MicGainModeAuto) ? 2.5f : 1.0f);
    _noiseFloorRMS = 0.0015f;
}

- (NSData *)processFloat32Data:(NSData *)pcmData {
    size_t count = pcmData.length / sizeof(float);
    if (count == 0 || _mode == MicGainModeOff) {
        return pcmData;
    }

    const float *inSamples = (const float *)pcmData.bytes;
    NSMutableData *outData = [NSMutableData dataWithLength:pcmData.length];
    float *outSamples = (float *)outData.mutableBytes;

    // 1. DC-blocking / sub-bass rumble filter (~13 Hz @ 16 kHz)
    double sumSq = 0.0;
    float peak = 0.0f;
    const float hpAlpha = 0.995f;

    for (size_t i = 0; i < count; i++) {
        float x = inSamples[i];
        float y = x - _prevIn + hpAlpha * _prevOut;
        _prevIn = x;
        _prevOut = y;
        outSamples[i] = y;

        float a = fabsf(y);
        if (a > peak) peak = a;
        sumSq += (double)y * (double)y;
    }

    float rms = sqrtf((float)(sumSq / (double)count));
    if (rms < 1e-6f) {
        return outData;
    }

    // Track quiet background floor gently so room noise isn't over-amplified.
    if (rms < _noiseFloorRMS) {
        _noiseFloorRMS = _noiseFloorRMS * 0.85f + rms * 0.15f;
    } else if (rms < _noiseFloorRMS * 1.4f) {
        _noiseFloorRMS = _noiseFloorRMS * 0.98f + rms * 0.02f;
    }

    float targetRMS = (_mode == MicGainModeHighBoost) ? 0.14f : 0.095f;
    float maxGain   = (_mode == MicGainModeHighBoost) ? 20.0f : 12.0f;
    float gateFloor = (_mode == MicGainModeHighBoost) ? 0.0008f : 0.0012f;
    float speechThreshold = fmaxf(gateFloor, _noiseFloorRMS * 1.45f);

    float desiredGain;
    if (rms >= speechThreshold) {
        desiredGain = fminf(maxGain, targetRMS / rms);
    } else {
        // Hold moderate baseline gain during short gaps between words without boosting pure silence.
        desiredGain = fminf(_currentGain, (_mode == MicGainModeHighBoost) ? 3.5f : 2.0f);
    }

    // Never exceed headroom ceiling on this buffer's peak.
    float peakSafeGain = 0.85f / fmaxf(peak, 1e-5f);
    desiredGain = fminf(desiredGain, peakSafeGain);
    desiredGain = fmaxf(0.5f, desiredGain);

    // Fast attack when attenuating loud spikes, smooth release when boosting soft voice.
    float coeff = (desiredGain < _currentGain) ? 0.45f : 0.18f;
    _currentGain = _currentGain + coeff * (desiredGain - _currentGain);

    float appliedGain = fminf(_currentGain, peakSafeGain);
    for (size_t i = 0; i < count; i++) {
        float s = outSamples[i] * appliedGain;
        if (s > 0.88f || s < -0.88f) {
            s = 0.92f * tanhf(s / 0.92f);
        }
        outSamples[i] = s;
    }

    return outData;
}

@end
