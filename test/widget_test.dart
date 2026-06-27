import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:xiaogui_xunsheng/audio_service.dart';
import 'package:xiaogui_xunsheng/main.dart';

void main() {
  testWidgets('shows spectrum recommendations and enters finder', (
    tester,
  ) async {
    final service = FakeSoundSourceService();
    await tester.pumpWidget(XiaoguiXunshengApp(service: service));
    await tester.pump();

    service.emit(
      const AudioFrame(
        sampleRate: 44100,
        channelCount: 1,
        spectrum: [0.1, 0.35, 0.72, 0.42, 0.2],
        peaks: [
          AudioPeak(
            frequency: 2149,
            energy: 0.8,
            stability: 0.9,
            label: '高频滴声',
          ),
        ],
        targetFrequency: null,
        targetEnergy: 0,
        noiseEnergy: 0.1,
        snr: 0,
        trend: 'idle',
        confidence: 0,
        directionBias: 0,
        microphoneSummary: '单通道输入',
        message: '选择一个推荐频率后开始查找。',
      ),
    );
    await tester.pump();

    expect(find.text('先锁定要找的声音'), findsOneWidget);
    expect(find.text('高频滴声'), findsOneWidget);

    await tester.tap(find.text('高频滴声'));
    await tester.pump();

    expect(service.selectedFrequency, 2149);
    expect(find.text('正在寻找'), findsOneWidget);
  });
}

class FakeSoundSourceService implements SoundSourceService {
  final _controller = StreamController<AudioFrame>.broadcast();
  double? selectedFrequency;

  @override
  Stream<AudioFrame> get frames => _controller.stream;

  void emit(AudioFrame frame) => _controller.add(frame);

  @override
  Future<AudioCapabilities> getCapabilities() async {
    return const AudioCapabilities(
      inputDeviceCount: 1,
      microphoneCount: 0,
      supportsUnprocessed: false,
      channelCount: 1,
      details: ['测试麦克风'],
    );
  }

  @override
  Future<bool> requestMicrophonePermission() async => true;

  @override
  Future<void> start({double? targetFrequency}) async {
    selectedFrequency = targetFrequency;
  }

  @override
  Future<void> setTargetFrequency(double? frequency) async {
    selectedFrequency = frequency;
  }

  @override
  Future<void> stop() async {}

  @override
  void dispose() {
    _controller.close();
  }
}
