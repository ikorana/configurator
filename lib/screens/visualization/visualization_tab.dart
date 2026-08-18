import 'package:flutter/material.dart';
import 'dart:math' as math;
import 'dart:convert';
import 'dart:io';
import '../../services/config_manager.dart';
import '../../models/smart_config_model.dart';

class VisualizationTab extends StatefulWidget {
  final ConfigManager manager;

  const VisualizationTab({super.key, required this.manager});

  @override
  State<VisualizationTab> createState() => _VisualizationTabState();
}

class _VisualizationTabState extends State<VisualizationTab> {
  SoftwareAction? _selectedAction;

  // Ana cihazın (main_controller) sabit giriş açıklamaları: Giriş 1 = Yangın, 2 = Su Baskını, 3 = Gaz, 4 = Hareket.
  static const List<String> _mainInputLabels = ["YANGIN", "SU BASKINI", "GAZ", "HAREKET"];

  String? _getMainInputLabel(HardwareDevice dev, DeviceFunction fn) {
    if (dev.deviceModel != 'main_controller') return null;
    final inputs = dev.functions.where((f) => widget.manager.isInput(f.fType)).toList();
    final idx = inputs.indexWhere((f) => f.fId == fn.fId);
    if (idx < 0 || idx >= _mainInputLabels.length) return null;
    return _mainInputLabels[idx];
  }

  Future<void> _testPin(int fId, int state) async {
    final ip = widget.manager.config.controllerInfo?['ip'];
    if (ip == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Hata: Cihaza bağlı değilsiniz!")));
      return;
    }

    try {
      final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      final Map<String, dynamic> cmd = {
        "pck": {"type": "UN", "id": "99"},
        "payload": {"com": "pin", "id": fId, "state": state}
      };
      socket.send(utf8.encode(jsonEncode(cmd)), InternetAddress(ip), 53250);
      socket.close();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Pin $fId ${state == 1 ? 'AÇILDI' : 'KAPATILDI'}"), duration: const Duration(milliseconds: 500)),
        );
      }
    } catch (e) {
      debugPrint("UDP Test Hatası: $e");
    }
  }

  String? _getFunctionDuty(int fId) {
    for (var action in widget.manager.config.actions) {
      for (var out in action.mappedOutputs) { if (out.id == fId) return "${action.actionName} (${out.desc.toUpperCase()})"; }
      for (var inp in action.mappedInputs) { if (inp.id == fId) return "${action.actionName} (GİRİŞ)"; }
    }
    final irr = widget.manager.irrigationConfig;
    if (irr.hardware.motor?.id == fId) return "SULAMA: POMPA";
    for (var seg in irr.hardware.segments) { if (seg.relayId == fId) return "SULAMA: ${seg.name.toUpperCase()}"; }
    final light = widget.manager.lightingConfig;
    for (var seg in light.hardware.segments) { if (seg.relayId == fId) return "AYDINLATMA: ${seg.name.toUpperCase()}"; }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final actions = widget.manager.config.actions;
    final devices = widget.manager.config.hardwareDevices;

    if (devices.isEmpty) return const Center(child: Text("Donanım bulunamadı.", style: TextStyle(color: Colors.white70)));

    return Column(
      children: [
        Container(
          width: double.infinity,
          constraints: const BoxConstraints(maxHeight: 200),
          decoration: const BoxDecoration(color: Color(0xFF181825), border: Border(bottom: BorderSide(color: Colors.white10))),
          child: actions.isEmpty 
            ? const Padding(padding: EdgeInsets.all(16.0), child: Center(child: Text("Tanımlı aksiyon yok.", style: TextStyle(color: Colors.white30, fontSize: 12))))
            : SingleChildScrollView(
                padding: const EdgeInsets.all(12),
                child: Wrap(
                  spacing: 6, runSpacing: 6,
                  children: actions.map((action) {
                    bool isSelected = _selectedAction?.actionId == action.actionId;
                    return GestureDetector(
                      onTap: () => setState(() => _selectedAction = isSelected ? null : action),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200), width: 130,
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                        decoration: BoxDecoration(color: isSelected ? Colors.blueAccent : const Color(0xFF2A2A40), borderRadius: BorderRadius.circular(4)),
                        child: Row(children: [Icon(Icons.bolt, color: isSelected ? Colors.white : Colors.white38, size: 12), const SizedBox(width: 6), Expanded(child: Text(action.actionName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 10)))]),
                      ),
                    );
                  }).toList(),
                ),
              ),
        ),
        Expanded(
          child: Container(
            color: const Color(0xFF1E1E2E), width: double.infinity,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(30),
              child: Wrap(
                spacing: 20, runSpacing: 60,
                children: devices.map((dev) => _buildSlimModule(dev)).toList(),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSlimModule(HardwareDevice dev) {
    bool isMaster = dev.deviceModel == 'main_controller';
    List<int> linkedIds = [];
    Map<int, String> linkDescs = {};
    if (_selectedAction != null) {
      for (var m in _selectedAction!.mappedOutputs) { linkedIds.add(m.id); linkDescs[m.id] = _selectedAction!.actionName; }
      for (var m in _selectedAction!.mappedInputs) { linkedIds.add(m.id); linkDescs[m.id] = _selectedAction!.actionName; }
    }

    final inputs = dev.functions.where((f) => widget.manager.isInput(f.fType)).toList();
    final outputs = dev.functions.where((f) => widget.manager.isOutput(f.fType)).toList();
    int assignedCount = dev.functions.where((f) => f.isAssigned).length;
    double occupancy = dev.functions.isEmpty ? 0 : assignedCount / dev.functions.length;

    // Dinamik Genişlik Hesaplama: Pin sayısına göre (Min 120)
    int maxPins = math.max(inputs.length, outputs.length);
    double dynamicWidth = math.max(120.0, maxPins * 25.0);

    return GestureDetector(
      onTap: () => _showDeviceDetailsPopup(dev),
      child: Column(
        children: [
          Container(
            width: dynamicWidth,
            decoration: BoxDecoration(
              color: const Color(0xFF252538), borderRadius: BorderRadius.circular(4),
              border: Border.all(color: isMaster ? Colors.amber.withOpacity(0.5) : Colors.white24),
            ),
            child: Column(
              children: [
                _buildTerminalRail(dev, inputs, linkedIds, linkDescs, isTop: true),
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
                  child: Column(
                    children: [
                      Icon(isMaster ? Icons.star : Icons.memory, color: isMaster ? Colors.amber : Colors.white24, size: 18),
                      const SizedBox(height: 4),
                      Text(dev.deviceName.toUpperCase(), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          _buildLegendItem("GİRİŞ", Colors.greenAccent),
                          const SizedBox(width: 8),
                          _buildLegendItem("ÇIKIŞ", Colors.orangeAccent),
                        ],
                      ),
                      const SizedBox(height: 6),
                      LinearProgressIndicator(value: occupancy, minHeight: 2, backgroundColor: Colors.white10, valueColor: AlwaysStoppedAnimation<Color>(occupancy > 0.8 ? Colors.redAccent : Colors.greenAccent)),
                    ],
                  ),
                ),
                _buildTerminalRail(dev, outputs, linkedIds, linkDescs, isTop: false),
              ],
            ),
          ),
          _buildModuleFooterLabels(dev, linkedIds, linkDescs),
        ],
      ),
    );
  }

  void _showDeviceDetailsPopup(HardwareDevice dev) {
    final inputs = dev.functions.where((f) => widget.manager.isInput(f.fType)).toList();
    final outputs = dev.functions.where((f) => widget.manager.isOutput(f.fType)).toList();

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E2E),
        title: Row(
          children: [
            const Icon(Icons.hub_outlined, color: Colors.blueAccent),
            const SizedBox(width: 12),
            Text("${dev.deviceName} - Pin Haritası", style: const TextStyle(color: Colors.white, fontSize: 16)),
          ],
        ),
        content: SizedBox(
          width: 500,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (inputs.isNotEmpty) ...[
                  _buildPopupSectionTitle("ÜST TERMİNAL (GİRİŞLER)", Colors.greenAccent),
                  ...inputs.map((fn) => _buildPopupPinTile(dev, fn)),
                  const SizedBox(height: 20),
                ],
                if (outputs.isNotEmpty) ...[
                  _buildPopupSectionTitle("ALT TERMİNAL (ÇIKIŞLAR)", Colors.orangeAccent),
                  ...outputs.map((fn) => _buildPopupPinTile(dev, fn)),
                ],
              ],
            ),
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text("KAPAT"))],
      ),
    );
  }

  Widget _buildPopupSectionTitle(String title, Color color) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: Text(title, style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.bold, letterSpacing: 1.2)),
    );
  }

  Widget _buildPopupPinTile(HardwareDevice dev, DeviceFunction fn) {
    String? duty = _getFunctionDuty(fn.fId);
    String? presetLabel = _getMainInputLabel(dev, fn);
    bool isAssigned = duty != null;
    bool isOutput = widget.manager.isOutput(fn.fType);

    Color accentColor = isOutput ? Colors.orangeAccent : Colors.greenAccent;
    if (duty != null) {
      if (duty.startsWith("SULAMA:")) accentColor = Colors.lightBlueAccent;
      else if (duty.startsWith("AYDINLATMA:")) accentColor = Colors.yellowAccent;
    }

    String titleText;
    if (duty != null) {
      titleText = duty.toUpperCase();
    } else if (presetLabel != null) {
      titleText = "$presetLabel (SABİT ETİKET)";
    } else {
      titleText = "BOŞ TERMİNAL";
    }
    bool hasLabel = isAssigned || presetLabel != null;

    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(color: Colors.white.withOpacity(0.03), borderRadius: BorderRadius.circular(4)),
      child: Row(
        children: [
          Container(
            width: 24, height: 24,
            decoration: BoxDecoration(color: hasLabel ? accentColor : Colors.white10, shape: BoxShape.circle),
            child: Center(child: Text("${fn.hwPin}", style: TextStyle(color: hasLabel ? Colors.black : Colors.white24, fontSize: 10, fontWeight: FontWeight.bold))),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(titleText, style: TextStyle(color: hasLabel ? Colors.white : Colors.white24, fontSize: 11, fontWeight: hasLabel ? FontWeight.bold : FontWeight.normal)),
                Text("Fonksiyon ID: ${fn.fId} | Tip: ${fn.fType}", style: const TextStyle(color: Colors.white24, fontSize: 9)),
              ],
            ),
          ),
          if (isOutput) ...[
            IconButton(
              icon: const Icon(Icons.play_circle_outline, color: Colors.greenAccent, size: 18),
              onPressed: () => _testPin(fn.fId, 1),
              tooltip: "Aç (ON)",
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
            ),
            const SizedBox(width: 8),
            IconButton(
              icon: const Icon(Icons.pause_circle_outline, color: Colors.redAccent, size: 18),
              onPressed: () => _testPin(fn.fId, 0),
              tooltip: "Kapat (OFF)",
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
            ),
          ] else if (isAssigned)



            Icon(Icons.check_circle_outline, color: accentColor.withOpacity(0.5), size: 16),
        ],
      ),
    );
  }

  Widget _buildLegendItem(String label, Color color) {
    return Row(children: [
      Container(width: 4, height: 4, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
      const SizedBox(width: 2),
      Text(label, style: const TextStyle(color: Colors.white24, fontSize: 5, fontWeight: FontWeight.bold)),
    ]);
  }

  Widget _buildTerminalRail(HardwareDevice dev, List<DeviceFunction> functions, List<int> linkedIds, Map<int, String> linkDescs, {required bool isTop}) {
    if (functions.isEmpty) return const SizedBox(height: 8);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(color: Colors.black12, border: Border(bottom: isTop ? const BorderSide(color: Colors.white10) : BorderSide.none, top: !isTop ? const BorderSide(color: Colors.white10) : BorderSide.none)),
      child: Wrap(
        alignment: WrapAlignment.center, spacing: 4,
        children: functions.map((fn) {
          bool isSelectedLink = linkedIds.contains(fn.fId);
          String? duty = _getFunctionDuty(fn.fId);
          String? presetLabel = _getMainInputLabel(dev, fn);

          // Eğer bir aksiyon seçiliyse, sadece o aksiyona ait olanları renklendir, diğerlerini sönük gri yap
          bool shouldHighlight = _selectedAction != null ? isSelectedLink : (duty != null || presetLabel != null);

          Color baseColor = widget.manager.isOutput(fn.fType) ? Colors.orangeAccent : Colors.greenAccent;
          if (duty != null) {
            if (duty.startsWith("SULAMA:")) baseColor = Colors.lightBlueAccent;
            else if (duty.startsWith("AYDINLATMA:")) baseColor = Colors.yellowAccent;
          }

          return Tooltip(
            message: duty ?? presetLabel ?? "Boş Pin",
            child: Container(
              width: 14, height: 14,
              decoration: BoxDecoration(
                color: isSelectedLink 
                  ? Colors.red 
                  : (shouldHighlight ? baseColor : baseColor.withOpacity(0.05)),
                shape: BoxShape.circle, 
                border: Border.all(color: isSelectedLink ? Colors.white : baseColor.withOpacity(0.2), width: isSelectedLink ? 1.5 : 1),
              ),
              child: Center(
                child: Text(
                  "${fn.hwPin}", 
                  style: TextStyle(
                    color: isSelectedLink ? Colors.white : (shouldHighlight ? Colors.black : baseColor.withOpacity(0.2)),
                    fontSize: 7, 
                    fontWeight: FontWeight.bold
                  )
                )
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildModuleFooterLabels(HardwareDevice dev, List<int> linkedIds, Map<int, String> linkDescs) {
    // Sadece bir aksiyon seçiliyse ve bu cihazda o aksiyona ait pin varsa isim göster
    if (_selectedAction == null) return const SizedBox.shrink();

    bool hasLinkOnThisDevice = dev.functions.any((fn) => linkedIds.contains(fn.fId));
    if (!hasLinkOnThisDevice) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: RotatedBox(
        quarterTurns: 1,
        child: Text(
          _selectedAction!.actionName.toUpperCase(),
          style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
        ),
      ),
    );
  }
}
