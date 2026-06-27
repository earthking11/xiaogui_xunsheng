import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'audio_service.dart';

const _ink = Color(0xFF15201C);
const _muted = Color(0xFF4B5E55);
const _mint = Color(0xFF2F9E7E);
const _deepMint = Color(0xFF1C6F5B);
const _amber = Color(0xFFF2A950);
const _paper = Color(0xFFF6FAF7);
const _darkField = Color(0xFF06110D);

void main() {
  runApp(XiaoguiXunshengApp(service: NativeSoundSourceService()));
}

class XiaoguiXunshengApp extends StatelessWidget {
  const XiaoguiXunshengApp({super.key, required this.service});

  final SoundSourceService service;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '小龟寻声',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: _mint,
          brightness: Brightness.light,
          surface: _paper,
        ),
        scaffoldBackgroundColor: _paper,
        fontFamilyFallback: const ['PingFang SC', 'Noto Sans CJK SC'],
      ),
      home: SoundSourceHome(service: service),
    );
  }
}

class SoundSourceHome extends StatefulWidget {
  const SoundSourceHome({super.key, required this.service});

  final SoundSourceService service;

  @override
  State<SoundSourceHome> createState() => _SoundSourceHomeState();
}

class _SoundSourceHomeState extends State<SoundSourceHome> {
  StreamSubscription<AudioFrame>? _subscription;
  AudioFrame _frame = AudioFrame.idle();
  AudioCapabilities _capabilities = AudioCapabilities.unknown;
  bool _hasPermission = false;
  bool _starting = true;
  bool _finding = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_boot());
  }

  Future<void> _boot() async {
    try {
      _subscription = widget.service.frames.listen(
        (frame) {
          if (mounted) {
            setState(() => _frame = frame);
          }
        },
        onError: (Object error) {
          if (mounted) {
            setState(() => _error = '声音分析暂时不可用：$error');
          }
        },
      );
      final capabilities = await widget.service.getCapabilities();
      final granted = await widget.service.requestMicrophonePermission();
      if (!mounted) {
        return;
      }
      setState(() {
        _capabilities = capabilities;
        _hasPermission = granted;
        _starting = false;
        _error = granted ? null : '没有麦克风权限时，小龟不能进入实时检测。';
      });
      if (granted) {
        await widget.service.start();
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _starting = false;
          _error = '启动麦克风失败：$error';
        });
      }
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    widget.service.dispose();
    super.dispose();
  }

  Future<void> _selectFrequency(double frequency) async {
    setState(() => _finding = true);
    await widget.service.setTargetFrequency(frequency);
  }

  Future<void> _returnToSpectrum() async {
    setState(() => _finding = false);
    await widget.service.setTargetFrequency(null);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 360),
          child: !_hasPermission || _starting
              ? PermissionPane(
                  starting: _starting,
                  error: _error,
                  onRetry: () {
                    setState(() {
                      _starting = true;
                      _error = null;
                    });
                    unawaited(_boot());
                  },
                )
              : _finding
              ? FinderPane(
                  frame: _frame,
                  capabilities: _capabilities,
                  onBack: _returnToSpectrum,
                )
              : SpectrumPane(
                  frame: _frame,
                  capabilities: _capabilities,
                  error: _error,
                  onSelectFrequency: _selectFrequency,
                ),
        ),
      ),
    );
  }
}

class PermissionPane extends StatelessWidget {
  const PermissionPane({
    super.key,
    required this.starting,
    required this.error,
    required this.onRetry,
  });

  final bool starting;
  final String? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return _SoftPage(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 28),
            const _AppHeader(
              eyebrow: '声音雷达',
              title: '小龟寻声',
              subtitle: '先看见环境频谱，再锁定那个滴滴声、嗡嗡声或蜂鸣声。',
            ),
            const Spacer(),
            Center(
              child: SizedBox.square(
                dimension: 260,
                child: CustomPaint(
                  painter: ListeningTurtlePainter(
                    progress: starting ? 0.68 : 0.92,
                  ),
                ),
              ),
            ),
            const Spacer(),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.78),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: Colors.white.withValues(alpha: 0.9)),
                boxShadow: [
                  BoxShadow(
                    color: _deepMint.withValues(alpha: 0.10),
                    blurRadius: 32,
                    offset: const Offset(0, 18),
                  ),
                ],
              ),
              child: Text(
                error ?? '正在请求麦克风权限，只在本机实时分析，不保存原始录音。',
                style: const TextStyle(
                  fontSize: 15,
                  height: 1.5,
                  color: _muted,
                ),
              ),
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: starting ? null : onRetry,
              icon: const Icon(Icons.mic_rounded),
              label: Text(starting ? '正在准备麦克风' : '重新授权麦克风'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(56),
                backgroundColor: _mint,
                foregroundColor: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class SpectrumPane extends StatelessWidget {
  const SpectrumPane({
    super.key,
    required this.frame,
    required this.capabilities,
    required this.error,
    required this.onSelectFrequency,
  });

  final AudioFrame frame;
  final AudioCapabilities capabilities;
  final String? error;
  final ValueChanged<double> onSelectFrequency;

  @override
  Widget build(BuildContext context) {
    final peaks = frame.peaks.take(4).toList(growable: false);
    return _SoftPage(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _AppHeader(
              eyebrow: '当前环境',
              title: '先锁定要找的声音',
              subtitle: '推荐会优先选择稳定、突出的窄带频率。',
            ),
            const SizedBox(height: 14),
            _CapabilityStrip(capabilities: capabilities, frame: frame),
            const SizedBox(height: 12),
            Expanded(
              child: _SpectrumPanel(
                frame: frame,
                peaks: peaks,
                onSelectFrequency: onSelectFrequency,
              ),
            ),
            const SizedBox(height: 14),
            if (error != null) _QuietNotice(text: error!),
            SizedBox(
              height: 116,
              child: peaks.isEmpty
                  ? const _EmptyRecommendation()
                  : ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemBuilder: (context, index) {
                        final peak = peaks[index];
                        return _PeakButton(
                          peak: peak,
                          index: index,
                          onTap: () => onSelectFrequency(peak.frequency),
                        );
                      },
                      separatorBuilder: (_, _) => const SizedBox(width: 10),
                      itemCount: peaks.length,
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SpectrumPanel extends StatelessWidget {
  const _SpectrumPanel({
    required this.frame,
    required this.peaks,
    required this.onSelectFrequency,
  });

  final AudioFrame frame;
  final List<AudioPeak> peaks;
  final ValueChanged<double> onSelectFrequency;

  @override
  Widget build(BuildContext context) {
    final strongest = peaks.isEmpty ? null : peaks.first;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: _darkField,
        borderRadius: BorderRadius.circular(32),
        boxShadow: [
          BoxShadow(
            color: _deepMint.withValues(alpha: 0.20),
            blurRadius: 36,
            offset: const Offset(0, 20),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(32),
        child: Stack(
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: SpectrumPainter(
                  spectrum: frame.spectrum,
                  peaks: peaks,
                  selectedFrequency: strongest?.frequency,
                ),
              ),
            ),
            Positioned(
              left: 18,
              top: 18,
              right: 18,
              child: Row(
                children: [
                  const _ModePill(
                    icon: Icons.graphic_eq_rounded,
                    label: '实时频谱',
                    dark: true,
                  ),
                  const Spacer(),
                  Text(
                    strongest == null
                        ? '等待峰值'
                        : _formatFrequency(strongest.frequency),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              left: 18,
              right: 18,
              bottom: 16,
              child: Column(
                children: [
                  const _FrequencyAxis(),
                  if (strongest != null) ...[
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: () => onSelectFrequency(strongest.frequency),
                        icon: const Icon(Icons.sensors_rounded),
                        label: Text(
                          '追踪 ${_formatFrequency(strongest.frequency)}',
                        ),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(48),
                          backgroundColor: Colors.white,
                          foregroundColor: _deepMint,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class FinderPane extends StatelessWidget {
  const FinderPane({
    super.key,
    required this.frame,
    required this.capabilities,
    required this.onBack,
  });

  final AudioFrame frame;
  final AudioCapabilities capabilities;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final feedback = _feedbackFor(frame.trend);
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF07130F), Color(0xFF0D221A), Color(0xFF123C2E)],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                IconButton.filled(
                  onPressed: onBack,
                  icon: const Icon(Icons.close_rounded),
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.white.withValues(alpha: 0.14),
                    foregroundColor: Colors.white,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '正在寻找',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF98E4C9),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _formatFrequency(frame.targetFrequency),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 28,
                          height: 1,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
                _ModePill(
                  icon: feedback.icon,
                  label: feedback.title,
                  dark: true,
                ),
              ],
            ),
            Expanded(
              child: Center(
                child: AspectRatio(
                  aspectRatio: 0.92,
                  child: CustomPaint(
                    painter: FinderRadarPainter(
                      confidence: frame.confidence,
                      trend: frame.trend,
                      directionBias: frame.directionBias,
                    ),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            feedback.title,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 46,
                              height: 1,
                              fontWeight: FontWeight.w800,
                              color: feedback.color,
                            ),
                          ),
                          const SizedBox(height: 12),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 260),
                            child: Text(
                              frame.message,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 15,
                                height: 1.4,
                                fontWeight: FontWeight.w600,
                                color: Colors.white.withValues(alpha: 0.72),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            _FindingMetrics(
              frame: frame,
              capabilities: capabilities,
              dark: true,
            ),
          ],
        ),
      ),
    );
  }
}

class _FindingMetrics extends StatelessWidget {
  const _FindingMetrics({
    required this.frame,
    required this.capabilities,
    this.dark = false,
  });

  final AudioFrame frame;
  final AudioCapabilities capabilities;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final secondary = dark ? Colors.white.withValues(alpha: 0.66) : _muted;
    final panelColor = dark
        ? Colors.white.withValues(alpha: 0.12)
        : Colors.white;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: panelColor,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(
          color: dark
              ? Colors.white.withValues(alpha: 0.16)
              : Colors.white.withValues(alpha: 0.95),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              _MetricTile(
                label: '目标能量',
                value:
                    '${(frame.targetEnergy * 100).clamp(0, 99).toStringAsFixed(0)}%',
                dark: dark,
              ),
              _MetricTile(
                label: '信噪比',
                value: '${frame.snr.toStringAsFixed(1)} dB',
                dark: dark,
              ),
              _MetricTile(
                label: '可信度',
                value:
                    '${(frame.confidence * 100).clamp(0, 99).toStringAsFixed(0)}%',
                dark: dark,
              ),
            ],
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              minHeight: 9,
              value: frame.confidence.clamp(0, 1),
              backgroundColor: dark
                  ? Colors.white.withValues(alpha: 0.13)
                  : _deepMint.withValues(alpha: 0.11),
              color: _feedbackFor(frame.trend).color,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Icon(Icons.mic_rounded, size: 17, color: secondary),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  '${capabilities.summary} · ${frame.microphoneSummary}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: secondary,
                    fontSize: 12,
                    height: 1.25,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.label,
    required this.value,
    required this.dark,
  });

  final String label;
  final String value;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final foreground = dark ? Colors.white : _ink;
    final secondary = dark ? Colors.white.withValues(alpha: 0.58) : _muted;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: secondary,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: foreground,
              fontSize: 17,
              height: 1.05,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _AppHeader extends StatelessWidget {
  const _AppHeader({
    required this.eyebrow,
    required this.title,
    required this.subtitle,
  });

  final String eyebrow;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          eyebrow,
          style: const TextStyle(
            fontSize: 12,
            letterSpacing: 0,
            fontWeight: FontWeight.w700,
            color: _mint,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 30,
            height: 1.06,
            fontWeight: FontWeight.w800,
            color: _ink,
          ),
        ),
        const SizedBox(height: 7),
        Text(
          subtitle,
          style: const TextStyle(fontSize: 15, height: 1.35, color: _muted),
        ),
      ],
    );
  }
}

class _SoftPage extends StatelessWidget {
  const _SoftPage({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFF6FAF7), Color(0xFFEAF6F0), Color(0xFFF9F3E7)],
        ),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(painter: _SoftBackgroundPainter()),
          ),
          Positioned.fill(child: child),
        ],
      ),
    );
  }
}

class _ModePill extends StatelessWidget {
  const _ModePill({required this.icon, required this.label, this.dark = false});

  final IconData icon;
  final String label;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final foreground = dark ? Colors.white : _deepMint;
    final background = dark
        ? Colors.white.withValues(alpha: 0.13)
        : Colors.white.withValues(alpha: 0.78);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: dark
              ? Colors.white.withValues(alpha: 0.16)
              : Colors.white.withValues(alpha: 0.9),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: foreground),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: foreground,
            ),
          ),
        ],
      ),
    );
  }
}

class _SoftBackgroundPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final wavePaint = Paint()
      ..color = _deepMint.withValues(alpha: 0.045)
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;
    for (var i = 0; i < 7; i++) {
      final path = Path();
      final yBase = size.height * (0.18 + i * 0.12);
      path.moveTo(-20, yBase);
      for (var x = -20.0; x <= size.width + 20; x += 24) {
        final y = yBase + math.sin((x / 58) + i * 0.8) * (5 + i * 0.5);
        path.lineTo(x, y);
      }
      canvas.drawPath(path, wavePaint);
    }

    final verticalPaint = Paint()
      ..color = _amber.withValues(alpha: 0.045)
      ..strokeWidth = 1;
    for (var x = 28.0; x < size.width; x += 54) {
      canvas.drawLine(
        Offset(x, size.height * 0.58),
        Offset(x, size.height),
        verticalPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SoftBackgroundPainter oldDelegate) => false;
}

class _PeakButton extends StatelessWidget {
  const _PeakButton({
    required this.peak,
    required this.index,
    required this.onTap,
  });

  final AudioPeak peak;
  final int index;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 168,
      child: Material(
        color: Colors.white.withValues(alpha: 0.86),
        borderRadius: BorderRadius.circular(24),
        shadowColor: _deepMint.withValues(alpha: 0.10),
        elevation: 2,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(24),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: Colors.white.withValues(alpha: 0.95)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: _mint.withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: Center(
                        child: Text(
                          '${index + 1}',
                          style: const TextStyle(
                            color: _deepMint,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                    const Spacer(),
                    const Icon(Icons.arrow_forward_rounded, color: _mint),
                  ],
                ),
                const Spacer(),
                Text(
                  peak.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    color: Color(0xFF6D7E75),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _formatFrequency(peak.frequency),
                  style: const TextStyle(
                    fontSize: 24,
                    height: 1,
                    fontWeight: FontWeight.w800,
                    color: _ink,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyRecommendation extends StatelessWidget {
  const _EmptyRecommendation();

  @override
  Widget build(BuildContext context) {
    return const _QuietNotice(text: '还没有稳定峰值。靠近更明显的滴滴声或嗡嗡声，小龟会自动标出推荐频率。');
  }
}

class _CapabilityStrip extends StatelessWidget {
  const _CapabilityStrip({required this.capabilities, required this.frame});

  final AudioCapabilities capabilities;
  final AudioFrame frame;

  @override
  Widget build(BuildContext context) {
    final text = frame.channelCount > 1
        ? '${frame.channelCount} 通道实时输入，可做实验性能量差判断'
        : '${capabilities.summary}，当前按冷热趋势寻找';
    return _QuietNotice(text: text, compact: true);
  }
}

class _QuietNotice extends StatelessWidget {
  const _QuietNotice({required this.text, this.compact = false});

  final String text;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: EdgeInsets.only(bottom: compact ? 0 : 10),
      padding: EdgeInsets.symmetric(
        horizontal: 14,
        vertical: compact ? 10 : 13,
      ),
      decoration: BoxDecoration(
        color: const Color(0xFFEAF4EF),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 13.5,
          height: 1.35,
          color: Color(0xFF4B5E55),
        ),
      ),
    );
  }
}

class _FrequencyAxis extends StatelessWidget {
  const _FrequencyAxis();

  @override
  Widget build(BuildContext context) {
    return const Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text('低频', style: _axisStyle),
        Text('500Hz', style: _axisStyle),
        Text('2kHz', style: _axisStyle),
        Text('8kHz', style: _axisStyle),
        Text('高频', style: _axisStyle),
      ],
    );
  }
}

const _axisStyle = TextStyle(fontSize: 11, color: Color(0xFFB9C9C1));

class SpectrumPainter extends CustomPainter {
  SpectrumPainter({
    required this.spectrum,
    required this.peaks,
    required this.selectedFrequency,
  });

  final List<double> spectrum;
  final List<AudioPeak> peaks;
  final double? selectedFrequency;

  @override
  void paint(Canvas canvas, Size size) {
    final background = Paint()
      ..shader = const RadialGradient(
        center: Alignment(0.15, -0.32),
        radius: 1.25,
        colors: [Color(0xFF184B39), Color(0xFF0B2119), Color(0xFF05100C)],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, background);

    final grid = Paint()
      ..color = Colors.white.withValues(alpha: 0.055)
      ..strokeWidth = 1;
    for (var i = 1; i < 5; i++) {
      final y = size.height * i / 5;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    for (var i = 1; i < 6; i++) {
      final x = size.width * i / 6;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }

    if (spectrum.isEmpty) {
      _drawWaiting(canvas, size);
      return;
    }

    final barWidth = size.width / spectrum.length;
    final barPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.bottomCenter,
        end: Alignment.topCenter,
        colors: [
          _mint.withValues(alpha: 0.18),
          _mint.withValues(alpha: 0.82),
          const Color(0xFFF4D98C),
        ],
      ).createShader(Offset.zero & size);
    for (var i = 0; i < spectrum.length; i++) {
      final value = spectrum[i].clamp(0.01, 1.0);
      final x = i * barWidth;
      final h = math.max(2.0, value * size.height * 0.72);
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, size.height - 86 - h, math.max(1.2, barWidth - 1), h),
        const Radius.circular(999),
      );
      canvas.drawRRect(rect, barPaint);
    }

    final areaPath = Path();
    final linePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.86)
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke;
    final path = Path();
    for (var i = 0; i < spectrum.length; i++) {
      final x = i * barWidth + barWidth / 2;
      final y =
          size.height - 86 - spectrum[i].clamp(0.01, 1.0) * size.height * 0.72;
      if (i == 0) {
        path.moveTo(x, y);
        areaPath.moveTo(x, size.height - 86);
        areaPath.lineTo(x, y);
      } else {
        path.lineTo(x, y);
        areaPath.lineTo(x, y);
      }
    }
    areaPath.lineTo(size.width, size.height - 86);
    areaPath.close();
    canvas.drawPath(
      areaPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            _mint.withValues(alpha: 0.28),
            _mint.withValues(alpha: 0.02),
          ],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(path, linePaint);

    for (var i = 0; i < peaks.length; i++) {
      final peak = peaks[i];
      final x = _frequencyToX(peak.frequency, size.width);
      final y = size.height * (0.22 + i * 0.13);
      final marker = Paint()..color = _amber;
      final glow = Paint()..color = _amber.withValues(alpha: 0.18);
      canvas.drawCircle(Offset(x, y), 18, glow);
      canvas.drawCircle(Offset(x, y), 6.5, marker);
      _drawLabel(canvas, Offset(x + 8, y - 12), '推荐 ${i + 1}');
    }
  }

  void _drawWaiting(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.18)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final center = size.center(Offset.zero);
    for (var i = 0; i < 4; i++) {
      canvas.drawCircle(center, 32 + i * 28, paint);
    }
    _drawLabel(canvas, center.translate(-58, -10), '等待环境频谱');
  }

  void _drawLabel(Canvas canvas, Offset offset, String text) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final rect = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        offset.dx - 6,
        offset.dy - 4,
        painter.width + 12,
        painter.height + 8,
      ),
      const Radius.circular(999),
    );
    canvas.drawRRect(
      rect,
      Paint()..color = Colors.black.withValues(alpha: 0.32),
    );
    painter.paint(canvas, offset);
  }

  double _frequencyToX(double frequency, double width) {
    final minLog = math.log(40);
    final maxLog = math.log(10000);
    final value =
        ((math.log(frequency.clamp(40, 10000)) - minLog) / (maxLog - minLog))
            .clamp(0.0, 1.0);
    return value * width;
  }

  @override
  bool shouldRepaint(covariant SpectrumPainter oldDelegate) {
    return oldDelegate.spectrum != spectrum || oldDelegate.peaks != peaks;
  }
}

class FinderRadarPainter extends CustomPainter {
  FinderRadarPainter({
    required this.confidence,
    required this.trend,
    required this.directionBias,
  });

  final double confidence;
  final String trend;
  final double directionBias;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide * 0.34;
    final feedback = _feedbackFor(trend);
    final color = feedback.color;

    final background = Paint()
      ..shader = RadialGradient(
        colors: [
          color.withValues(alpha: 0.20),
          Colors.white.withValues(alpha: 0.035),
          Colors.transparent,
        ],
      ).createShader(Rect.fromCircle(center: center, radius: radius * 1.9));
    canvas.drawCircle(center, radius * 1.9, background);

    final fill = Paint()
      ..shader = RadialGradient(
        colors: [
          color.withValues(alpha: 0.48 + confidence * 0.22),
          color.withValues(alpha: 0.18),
          Colors.transparent,
        ],
      ).createShader(Rect.fromCircle(center: center, radius: radius * 1.45));
    canvas.drawCircle(center, radius * 1.45, fill);

    for (var i = 0; i < 5; i++) {
      final ringRadius = radius * (0.44 + i * 0.25 + confidence * 0.05);
      final ringPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 14 - i * 1.5
        ..color = Colors.white.withValues(alpha: 0.19 - i * 0.018);
      canvas.drawCircle(center, ringRadius, ringPaint);
    }

    final arcPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 14
      ..color = color.withValues(alpha: 0.92);
    final arcRect = Rect.fromCircle(center: center, radius: radius * 1.12);
    final bias = directionBias.clamp(-1, 1);
    canvas.drawArc(
      arcRect,
      -math.pi / 2 + bias * 0.5,
      math.pi * (0.42 + confidence * 0.55),
      false,
      arcPaint,
    );

    final dotAngle =
        -math.pi / 2 + bias * 0.5 + math.pi * (0.42 + confidence * 0.55);
    final dotCenter = Offset(
      center.dx + math.cos(dotAngle) * radius * 1.12,
      center.dy + math.sin(dotAngle) * radius * 1.12,
    );
    canvas.drawCircle(
      dotCenter,
      17,
      Paint()..color = color.withValues(alpha: 0.22),
    );
    canvas.drawCircle(dotCenter, 8, Paint()..color = color);

    canvas.drawCircle(
      center,
      radius * (0.28 + confidence * 0.18),
      Paint()..color = Colors.white.withValues(alpha: 0.90),
    );
    canvas.drawCircle(
      center,
      radius * (0.15 + confidence * 0.10),
      Paint()..color = color.withValues(alpha: 0.20),
    );
  }

  @override
  bool shouldRepaint(covariant FinderRadarPainter oldDelegate) {
    return oldDelegate.confidence != confidence ||
        oldDelegate.trend != trend ||
        oldDelegate.directionBias != directionBias;
  }
}

class ListeningTurtlePainter extends CustomPainter {
  ListeningTurtlePainter({required this.progress});

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final shell = Paint()..color = const Color(0xFF2F9E7E);
    final belly = Paint()..color = const Color(0xFFE5F3ED);
    final accent = Paint()
      ..color = const Color(0xFFF2A950)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(center, size.shortestSide * 0.34, shell);
    canvas.drawCircle(center.translate(0, 5), size.shortestSide * 0.22, belly);
    for (var i = 0; i < 3; i++) {
      canvas.drawArc(
        Rect.fromCircle(
          center: center,
          radius: size.shortestSide * (0.34 + i * 0.11),
        ),
        -math.pi / 4,
        progress * math.pi * 1.1,
        false,
        accent
          ..color = const Color(0xFFF2A950).withValues(alpha: 0.55 - i * 0.1),
      );
    }
    canvas.drawCircle(center.translate(-58, -20), 22, shell);
    canvas.drawCircle(center.translate(58, -20), 22, shell);
    canvas.drawCircle(
      center.translate(-18, -6),
      4,
      Paint()..color = const Color(0xFF15201C),
    );
    canvas.drawCircle(
      center.translate(18, -6),
      4,
      Paint()..color = const Color(0xFF15201C),
    );
  }

  @override
  bool shouldRepaint(covariant ListeningTurtlePainter oldDelegate) {
    return oldDelegate.progress != progress;
  }
}

class _Feedback {
  const _Feedback(this.title, this.color, this.icon);

  final String title;
  final Color color;
  final IconData icon;
}

_Feedback _feedbackFor(String trend) {
  return switch (trend) {
    'closer' => const _Feedback(
      '更近了',
      Color(0xFF2F9E7E),
      Icons.sensors_rounded,
    ),
    'farther' => const _Feedback(
      '远了点',
      Color(0xFFF2A950),
      Icons.near_me_disabled_rounded,
    ),
    'lost' => const _Feedback(
      '暂时丢失',
      Color(0xFF8D9690),
      Icons.signal_cellular_connected_no_internet_0_bar_rounded,
    ),
    'steady' => const _Feedback(
      '基本不变',
      Color(0xFF3E7B91),
      Icons.trip_origin_rounded,
    ),
    _ => const _Feedback('正在听', Color(0xFF2F9E7E), Icons.graphic_eq_rounded),
  };
}

String _formatFrequency(double? frequency) {
  if (frequency == null || frequency <= 0) {
    return '未选择频率';
  }
  if (frequency >= 1000) {
    return '${(frequency / 1000).toStringAsFixed(1)} kHz';
  }
  return '${frequency.toStringAsFixed(0)} Hz';
}
