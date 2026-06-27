import 'dart:async';

import 'package:flutter/services.dart';

class AudioPeak {
  const AudioPeak({
    required this.frequency,
    required this.energy,
    required this.stability,
    required this.label,
  });

  final double frequency;
  final double energy;
  final double stability;
  final String label;

  factory AudioPeak.fromMap(Map<dynamic, dynamic> map) {
    return AudioPeak(
      frequency: _readDouble(map['frequency']),
      energy: _readDouble(map['energy']),
      stability: _readDouble(map['stability']),
      label: map['label'] as String? ?? '推荐',
    );
  }
}

class AudioFrame {
  const AudioFrame({
    required this.sampleRate,
    required this.channelCount,
    required this.spectrum,
    required this.peaks,
    required this.targetFrequency,
    required this.targetEnergy,
    required this.noiseEnergy,
    required this.snr,
    required this.trend,
    required this.confidence,
    required this.directionBias,
    required this.microphoneSummary,
    required this.message,
  });

  final int sampleRate;
  final int channelCount;
  final List<double> spectrum;
  final List<AudioPeak> peaks;
  final double? targetFrequency;
  final double targetEnergy;
  final double noiseEnergy;
  final double snr;
  final String trend;
  final double confidence;
  final double directionBias;
  final String microphoneSummary;
  final String message;

  factory AudioFrame.fromMap(Map<dynamic, dynamic> map) {
    final peakValues = (map['peaks'] as List<dynamic>? ?? const []);
    final target = map['targetFrequency'];
    return AudioFrame(
      sampleRate: (map['sampleRate'] as num?)?.toInt() ?? 44100,
      channelCount: (map['channelCount'] as num?)?.toInt() ?? 1,
      spectrum: (map['spectrum'] as List<dynamic>? ?? const [])
          .map(_readDouble)
          .toList(growable: false),
      peaks: peakValues
          .map((value) => AudioPeak.fromMap(value as Map<dynamic, dynamic>))
          .toList(growable: false),
      targetFrequency: target == null ? null : _readDouble(target),
      targetEnergy: _readDouble(map['targetEnergy']),
      noiseEnergy: _readDouble(map['noiseEnergy']),
      snr: _readDouble(map['snr']),
      trend: map['trend'] as String? ?? 'idle',
      confidence: _readDouble(map['confidence']),
      directionBias: _readDouble(map['directionBias']),
      microphoneSummary: map['microphoneSummary'] as String? ?? '麦克风能力未知',
      message: map['message'] as String? ?? '',
    );
  }

  static AudioFrame idle() {
    return const AudioFrame(
      sampleRate: 44100,
      channelCount: 1,
      spectrum: [],
      peaks: [],
      targetFrequency: null,
      targetEnergy: 0,
      noiseEnergy: 0,
      snr: 0,
      trend: 'idle',
      confidence: 0,
      directionBias: 0,
      microphoneSummary: '等待麦克风权限',
      message: '先授权麦克风，小龟才能听见环境频谱。',
    );
  }
}

class AudioCapabilities {
  const AudioCapabilities({
    required this.inputDeviceCount,
    required this.microphoneCount,
    required this.supportsUnprocessed,
    required this.channelCount,
    required this.details,
  });

  final int inputDeviceCount;
  final int microphoneCount;
  final bool supportsUnprocessed;
  final int channelCount;
  final List<String> details;

  String get summary {
    final channelText = channelCount > 1 ? '$channelCount 通道采样' : '单通道采样';
    final micText = microphoneCount > 0
        ? '$microphoneCount 个物理麦克风信息'
        : '物理麦克风未暴露';
    return '$channelText · $micText';
  }

  factory AudioCapabilities.fromMap(Map<dynamic, dynamic> map) {
    return AudioCapabilities(
      inputDeviceCount: (map['inputDeviceCount'] as num?)?.toInt() ?? 0,
      microphoneCount: (map['microphoneCount'] as num?)?.toInt() ?? 0,
      supportsUnprocessed: map['supportsUnprocessed'] as bool? ?? false,
      channelCount: (map['channelCount'] as num?)?.toInt() ?? 1,
      details: (map['details'] as List<dynamic>? ?? const [])
          .map((value) => value.toString())
          .toList(growable: false),
    );
  }

  static const unknown = AudioCapabilities(
    inputDeviceCount: 0,
    microphoneCount: 0,
    supportsUnprocessed: false,
    channelCount: 1,
    details: [],
  );
}

abstract class SoundSourceService {
  Stream<AudioFrame> get frames;

  Future<AudioCapabilities> getCapabilities();

  Future<bool> requestMicrophonePermission();

  Future<void> start({double? targetFrequency});

  Future<void> setTargetFrequency(double? frequency);

  Future<void> stop();

  void dispose();
}

class NativeSoundSourceService implements SoundSourceService {
  NativeSoundSourceService();

  static const _methodChannel = MethodChannel('xiaogui_xunsheng/audio');
  static const _eventChannel = EventChannel('xiaogui_xunsheng/audio_frames');

  Stream<AudioFrame>? _frames;

  @override
  Stream<AudioFrame> get frames {
    _frames ??= _eventChannel.receiveBroadcastStream().map((event) {
      return AudioFrame.fromMap(event as Map<dynamic, dynamic>);
    });
    return _frames!;
  }

  @override
  Future<AudioCapabilities> getCapabilities() async {
    final result = await _methodChannel.invokeMapMethod<dynamic, dynamic>(
      'getCapabilities',
    );
    return AudioCapabilities.fromMap(result ?? const {});
  }

  @override
  Future<bool> requestMicrophonePermission() async {
    final granted = await _methodChannel.invokeMethod<bool>(
      'requestMicrophonePermission',
    );
    return granted ?? false;
  }

  @override
  Future<void> start({double? targetFrequency}) {
    return _methodChannel.invokeMethod<void>('start', {
      'targetFrequency': targetFrequency,
    });
  }

  @override
  Future<void> setTargetFrequency(double? frequency) {
    return _methodChannel.invokeMethod<void>('setTargetFrequency', {
      'targetFrequency': frequency,
    });
  }

  @override
  Future<void> stop() {
    return _methodChannel.invokeMethod<void>('stop');
  }

  @override
  void dispose() {
    unawaited(stop());
  }
}

double _readDouble(Object? value) {
  return (value as num?)?.toDouble() ?? 0;
}
