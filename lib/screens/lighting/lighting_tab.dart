import 'dart:math';
import 'dart:io';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import '../../services/config_manager.dart';
import '../../models/smart_config_model.dart';

class LightingTab extends StatefulWidget {
  final ConfigManager manager;
  final VoidCallback onUpdate;

  const LightingTab({super.key, required this.manager, required this.onUpdate});

  @override
  State<LightingTab> createState() => _LightingTabState();
}

class _LightingTabState extends State<LightingTab> {
  final Map<String, String> _eventNamesTR = {
    "SUNSET_EVENT": "Hava Karardı",
    "SUNRISE_EVENT": "Hava Aydınlandı",
    "ALARM_STATE_EVENT": "Alarm Durumu",
    "RAIN_DETECTED_EVENT": "Yağmur Algılandı",
    "PERIMETER_BREACH_EVENT": "Sınır İhlali",
    "WIND_STRENGTH_EVENT": "Hızlı Rüzgar",
    "EMERGENCY_OFF_EVENT": "Acil Kapatma",
    "DETERENT_EVENT": "Caydırıcılık Modu",
    "HEAT_BOOST_EVENT": "Yüksek Sıcaklık Desteği",
    "TEMP_UPDATE_EVENT": "Sıcaklık Güncellemesi",
    "CLOCK_UPDATE_EVENT": "Saat Yayını",
    "MOVEMENT_EVENT": "Hareket Algılandı",
  };

  final Map<String, String> _availableZones = {
    "DETERRENT_ZONE": "Caydırıcılık",
    "WELCOME_ZONE": "Karşılama Yolu",
    "SOCIAL_ZONE": "Sosyal Alan",
    "SECURITY_ZONE": "Güvenlik",
    "NAVIGATION_ZONE": "Harekete Duyarlı",
    "DECORATION_ZONE": "Dekorasyon Alanı",
  };

  @override
  Widget build(BuildContext context) {
    final light = widget.manager.lightingConfig;

    return Scaffold(
      backgroundColor: const Color(0xFF1E1E2E),
      body: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildTopBar(),
            const SizedBox(height: 24),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 1, child: _buildSettingsColumn(light)),
                  const SizedBox(width: 20),
                  Expanded(flex: 1, child: _buildSegmentsColumn(light)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text("ÇEVRE AYDINLATMA YÖNETİMİ", style: TextStyle(color: Colors.yellowAccent, fontWeight: FontWeight.bold, fontSize: 18)),
          SizedBox(height: 4),
          Text("Zone (Bölge) tabanlı akıllı aydınlatma kurgusu.", style: TextStyle(color: Colors.white38, fontSize: 12)),
        ]),
        Row(children: [
          IconButton(icon: const Icon(Icons.file_upload, color: Colors.greenAccent), tooltip: "Disk'ten Oku", onPressed: _importFromJson),
          IconButton(icon: const Icon(Icons.file_download, color: Colors.blueAccent), tooltip: "Disk'e Kaydet", onPressed: _exportToJson),
          const SizedBox(width: 8),
          IconButton(icon: const Icon(Icons.timer_outlined, color: Colors.yellowAccent), tooltip: "Zone Zamanlamaları", onPressed: _showZoneTimingDialog),
          IconButton(icon: const Icon(Icons.account_tree_outlined, color: Colors.blueAccent), tooltip: "Akış Diyagramı", onPressed: _showFlowDiagram),
          IconButton(icon: const Icon(Icons.code, color: Colors.orangeAccent), tooltip: "JSON Önizleme", onPressed: _showJsonPreview),
          const SizedBox(width: 8),
          ElevatedButton.icon(onPressed: widget.onUpdate, icon: const Icon(Icons.save), label: const Text("AYARLARI KAYDET"), style: ElevatedButton.styleFrom(backgroundColor: Colors.green)),
        ]),
      ],
    );
  }

  Widget _buildTimeInput(BuildContext context, String label, String value, Function(String) onSelected, StateSetter setPopupState) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: Colors.white24, fontSize: 8)),
        InkWell(
          onTap: () async {
            // Mevcut string saati TimeOfDay nesnesine çevir
            final parts = value.split(':');
            final initialTime = TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1]));
            
            final TimeOfDay? picked = await showTimePicker(
              context: context,
              initialTime: initialTime,
              builder: (context, child) => Theme(
                data: ThemeData.dark().copyWith(
                  colorScheme: const ColorScheme.dark(primary: Colors.yellowAccent, onPrimary: Colors.black, surface: Color(0xFF1E1E2E)),
                ),
                child: child!,
              ),
            );

            if (picked != null) {
              final formattedTime = "${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}";
              setPopupState(() => onSelected(formattedTime));
            }
          },
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
            decoration: BoxDecoration(color: Colors.white10, borderRadius: BorderRadius.circular(4)),
            child: Text(
              value,
              style: const TextStyle(color: Colors.yellowAccent, fontSize: 13, fontWeight: FontWeight.bold),
            ),
          ),
        ),
      ],
    );
  }

  void _showZoneTimingDialog() {
    final light = widget.manager.lightingConfig;
    for (var zone in _availableZones.keys) {
      light.zoneTimings.putIfAbsent(zone, () => ZoneTiming(startTime: "20:00", endTime: "02:00"));
    }

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setPopupState) => AlertDialog(
          backgroundColor: const Color(0xFF1E1E2E),
          title: const Text("Zone Zaman Tanımlamaları", style: TextStyle(color: Colors.yellowAccent, fontSize: 16)),
          content: SizedBox(
            width: 500,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: _availableZones.entries.map((e) {
                  final timing = light.zoneTimings[e.key]!;
                  return Card(
                    color: Colors.white.withOpacity(0.05),
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      title: Text(e.value, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold)),
                      subtitle: const Text("Aktivasyon Saatleri", style: TextStyle(color: Colors.white38, fontSize: 10)),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _buildTimeInput(context, "AÇILIŞ", timing.startTime, (val) => timing.startTime = val, setPopupState),
                          const SizedBox(width: 12),
                          _buildTimeInput(context, "KAPANIŞ", timing.endTime, (val) => timing.endTime = val, setPopupState),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
          actions: [TextButton(onPressed: () { widget.onUpdate(); Navigator.pop(context); }, child: const Text("KAYDET"))],
        ),
      ),
    );
  }

  // --- AYARLAR VE GRUP LİSTELERİ ---

  Widget _buildSettingsColumn(LightingConfig light) {
    return SingleChildScrollView(
      child: Column(children: [
        _buildSectionHeader("SİSTEM AYARLARI", Icons.settings),
        _buildCard(child: Column(children: [
          _buildTextField("Sistem Adı", light.name, (val) => light.name = val),
          _buildSwitchTile("Sistem Aktif", light.status == "enabled", (val) => setState(() => light.status = val ? "enabled" : "disabled")),
        ])),
        const SizedBox(height: 24),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          _buildSectionHeader("TETİKLEYİCİ OLAYLAR", Icons.bolt),
          IconButton(icon: const Icon(Icons.add_circle, color: Colors.orangeAccent, size: 20), onPressed: _addEventLink),
        ]),
        ...light.eventLinks.asMap().entries.map((entry) => _buildEventLinkItem(entry.key, entry.value)),
      ]),
    );
  }

  Widget _buildSegmentsColumn(LightingConfig light) {
    return SingleChildScrollView(
      child: Column(children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          _buildSectionHeader("AYDINLATMA GRUPLARI", Icons.lightbulb_outline),
          IconButton(icon: const Icon(Icons.add_circle, color: Colors.yellowAccent, size: 20), onPressed: () => _showSegmentDialog(null)),
        ]),
        if (light.hardware.segments.isEmpty) const Center(child: Padding(padding: EdgeInsets.all(20), child: Text("Grup tanımlayın...", style: TextStyle(color: Colors.white24, fontSize: 11)))),
        ...light.hardware.segments.asMap().entries.map((entry) => _buildSegmentSummaryCard(entry.key, entry.value)),
      ]),
    );
  }

  void _addEventLink() { setState(() { widget.manager.lightingConfig.eventLinks.add(ActionEventLink(type: "SUNSET_EVENT")); }); }

  Widget _buildEventLinkItem(int index, ActionEventLink link) {
    final allEvents = widget.manager.config.events;
    return Card(
      color: const Color(0xFF252538), margin: const EdgeInsets.only(bottom: 8),
      child: Padding(padding: const EdgeInsets.all(12), child: Column(children: [
        Row(children: [
          Expanded(child: DropdownButton<String>(value: link.type, isDense: true, dropdownColor: const Color(0xFF1E1E2E), style: const TextStyle(color: Colors.orangeAccent, fontSize: 12, fontWeight: FontWeight.bold), underline: Container(), items: allEvents.map((e) { String tr = _eventNamesTR[e.type] ?? ""; return DropdownMenuItem(value: e.type, child: Text("${e.type} ($tr)", style: const TextStyle(fontSize: 10))); }).toList(), onChanged: (val) => setState(() => link.type = val!))),
          IconButton(icon: const Icon(Icons.delete, color: Colors.redAccent, size: 16), onPressed: () => setState(() => widget.manager.lightingConfig.eventLinks.removeAt(index))),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: _buildSmallLabelDropdown("Olay Durumu:", ["on", "off"], link.eventState, (v) => setState(() => link.eventState = v!))),
          const SizedBox(width: 8),
          Expanded(child: _buildSmallLabelDropdown("Sistem Tepkisi:", ["on", "off", "flash"], link.actionState, (v) => setState(() => link.actionState = v!))),
        ]),
      ])),
    );
  }

  Widget _buildSegmentSummaryCard(int index, LightingSegment s) {
    bool isHwValid = false;
    for (var dev in widget.manager.config.hardwareDevices) {
      if (dev.functions.any((f) => f.fId == s.relayId)) { isHwValid = true; break; }
    }

    return GestureDetector(
      onTap: () => _showSegmentDialog(s),
      child: Card(
        color: isHwValid ? const Color(0xFF252538) : Colors.redAccent.withOpacity(0.1),
        margin: const EdgeInsets.only(bottom: 12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8), 
          side: BorderSide(color: isHwValid ? Colors.white10 : Colors.redAccent)
        ),
        child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Expanded(child: Text("#${s.id} ${s.name}", style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13))),
            if (!isHwValid) const Icon(Icons.warning, color: Colors.orangeAccent, size: 14),
            Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), decoration: BoxDecoration(color: Colors.yellowAccent.withOpacity(0.1), borderRadius: BorderRadius.circular(4)), child: Text("PIN ${widget.manager.getHwPinByFunctionId(s.relayId)}", style: const TextStyle(color: Colors.yellowAccent, fontSize: 10, fontWeight: FontWeight.bold))),
          ]),
          const SizedBox(height: 8),
          if (s.zones.isEmpty) const Text("Zone atanmadı", style: TextStyle(color: Colors.white24, fontSize: 9, fontStyle: FontStyle.italic))
          else Wrap(spacing: 4, children: s.zones.map((z) => Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2), decoration: BoxDecoration(color: Colors.white10, borderRadius: BorderRadius.circular(4)), child: Text("#${_availableZones[z] ?? z}", style: const TextStyle(color: Colors.white70, fontSize: 8)))).toList()),
        ])),
      ),
    );
  }

  void _showSegmentDialog(LightingSegment? s) {
    final bool isEdit = s != null;
    final nameController = TextEditingController(text: s?.name ?? "");
    int? tempRelayId = (s == null || s.relayId == 0) ? null : s.relayId;
    List<String> tempZones = s != null ? List<String>.from(s.zones) : [];

    showDialog(context: context, builder: (context) => StatefulBuilder(builder: (context, setPopupState) => AlertDialog(
      backgroundColor: const Color(0xFF1E1E2E),
      title: Text(isEdit ? "Grubu Düzenle" : "Yeni Aydınlatma Grubu", style: const TextStyle(color: Colors.yellowAccent)),
      content: SizedBox(width: 400, child: Column(mainAxisSize: MainAxisSize.min, children: [
        _buildTextField("Grup Adı", nameController.text, (val) => nameController.text = val),
        const SizedBox(height: 16),
        _buildHardwareSelector("Röle Seçin", "ROLE", tempRelayId, (id) => setPopupState(() => tempRelayId = id)),
        const SizedBox(height: 24),
        const Align(alignment: Alignment.centerLeft, child: Text("ZONE SEÇİMİ (ÇOKLU)", style: TextStyle(color: Colors.white38, fontSize: 10, fontWeight: FontWeight.bold))),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: _availableZones.entries.map((e) {
          bool selected = tempZones.contains(e.key);
          return FilterChip(label: Text(e.value, style: TextStyle(fontSize: 10, color: selected ? Colors.black : Colors.white70)), selected: selected, onSelected: (val) { setPopupState(() { if (val) tempZones.add(e.key); else tempZones.remove(e.key); }); }, selectedColor: Colors.yellowAccent, backgroundColor: Colors.white10);
        }).toList()),
      ])),
      actions: [
        if (isEdit) TextButton(onPressed: () { setState(() { if (s.relayId != 0) widget.manager.setFunctionAssignment(s.relayId, false); widget.manager.lightingConfig.hardware.segments.remove(s); }); Navigator.pop(context); }, child: const Text("SİL", style: TextStyle(color: Colors.redAccent))),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text("İPTAL")),
        ElevatedButton(onPressed: tempRelayId == null ? null : () { setState(() {
          if (isEdit) {
            if (s.relayId != tempRelayId) { widget.manager.setFunctionAssignment(s.relayId, false); widget.manager.setFunctionAssignment(tempRelayId!, true); }
            s.name = nameController.text; s.relayId = tempRelayId!; s.zones = tempZones;
          } else {
            final segs = widget.manager.lightingConfig.hardware.segments;
            final nextId = segs.isEmpty ? 1 : segs.map((e) => e.id).reduce(max) + 1;
            widget.manager.lightingConfig.hardware.segments.add(LightingSegment(id: nextId, name: nameController.text, relayId: tempRelayId!, zones: tempZones));
            widget.manager.setFunctionAssignment(tempRelayId!, true);
          }
        }); widget.onUpdate(); Navigator.pop(context); }, child: const Text("KAYDET"))
      ],
    )));
  }

  void _showFlowDiagram() {
    final light = widget.manager.lightingConfig;
    showDialog(context: context, builder: (context) => AlertDialog(backgroundColor: const Color(0xFF1E1E2E), title: const Text("Aydınlatma Akış Diyagramı", style: TextStyle(color: Colors.yellowAccent)), content: SizedBox(width: 800, height: 600, child: SingleChildScrollView(child: Column(children: [
      _buildDiagramNode(title: "AYDINLATMA SİSTEMİ", subtitle: light.name, icon: Icons.wb_sunny_outlined, color: Colors.yellowAccent),
      _buildArrow(),
      if (light.eventLinks.isNotEmpty) ...[Row(mainAxisSize: MainAxisSize.min, children: light.eventLinks.map((l) => Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: _buildDiagramNode(title: "OLAY", subtitle: "${l.type}\n(${_eventNamesTR[l.type] ?? ''})", footer: "Eğer ${l.eventState} ise -> ${l.actionState}", icon: Icons.bolt, color: Colors.orangeAccent))).toList()), _buildArrow()],
      Wrap(spacing: 20, runSpacing: 20, children: light.hardware.segments.map((s) => _buildDiagramNode(title: s.name, subtitle: "Pin ${widget.manager.getHwPinByFunctionId(s.relayId)}", footer: s.zones.map((z) => _availableZones[z]).join(", "), icon: Icons.lightbulb, color: Colors.yellowAccent, isSmall: true)).toList())
    ]))), actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text("KAPAT"))]));
  }

  void _showJsonPreview() { showDialog(context: context, builder: (context) => AlertDialog(backgroundColor: const Color(0xFF1E1E2E), title: const Text("lighting.json Önizleme", style: TextStyle(color: Colors.orangeAccent, fontSize: 14)), content: Container(width: 600, height: 500, padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(8)), child: SingleChildScrollView(child: SelectableText(widget.manager.lightingConfig.toPrettyString(), style: const TextStyle(color: Colors.lightGreenAccent, fontFamily: 'monospace', fontSize: 11)))), actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text("KAPAT"))])); }

  // --- GENEL UI METODLARI ---
  Widget _buildSectionHeader(String title, IconData icon) { return Padding(padding: const EdgeInsets.only(bottom: 8, left: 4), child: Row(children: [Icon(icon, color: Colors.yellowAccent, size: 14), const SizedBox(width: 8), Text(title, style: const TextStyle(color: Colors.white70, fontSize: 10, fontWeight: FontWeight.bold))])); }
  Widget _buildCard({required Widget child}) { return Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: const Color(0xFF252538), borderRadius: BorderRadius.circular(8), border: Border.all(color: Colors.white10)), child: child); }
  Widget _buildTextField(String label, String value, Function(String) onChanged, {bool isNumeric = false}) { return Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: TextField(controller: TextEditingController(text: value)..selection = TextSelection.collapsed(offset: value.length), onChanged: onChanged, keyboardType: isNumeric ? TextInputType.number : TextInputType.text, style: const TextStyle(color: Colors.white, fontSize: 12), decoration: InputDecoration(labelText: label, labelStyle: const TextStyle(color: Colors.white38, fontSize: 10), isDense: true))); }
  Widget _buildSwitchTile(String label, bool value, Function(bool) onChanged) { return SwitchListTile(title: Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12)), value: value, onChanged: (val) { onChanged(val); widget.onUpdate(); }, contentPadding: EdgeInsets.zero, activeColor: Colors.yellowAccent); }
  Widget _buildSmallLabelDropdown(String label, List<String> items, String value, Function(String?) onChanged) { return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(label, style: const TextStyle(color: Colors.white38, fontSize: 8)), DropdownButton<String>(value: value, isDense: true, dropdownColor: const Color(0xFF1E1E2E), underline: Container(), style: const TextStyle(color: Colors.white, fontSize: 10), items: items.map((it) => DropdownMenuItem(value: it, child: Text(it))).toList(), onChanged: onChanged)]); }
  Widget _buildHardwareSelector(String label, String type, int? selectedId, Function(int?) onChanged) { final available = widget.manager.getAvailableFunctions(type); if (selectedId != null && !available.any((e) => e['function'].fId == selectedId)) { for (var device in widget.manager.config.hardwareDevices) { for (var fn in device.functions) { if (fn.fId == selectedId) { available.insert(0, {'device_name': device.deviceName, 'function': fn}); break; } } } } return DropdownButtonFormField<int>(value: selectedId, isDense: true, dropdownColor: const Color(0xFF1E1E2E), style: const TextStyle(color: Colors.white, fontSize: 11), decoration: InputDecoration(labelText: label, labelStyle: const TextStyle(color: Colors.white38, fontSize: 9)), items: available.map((e) => DropdownMenuItem<int>(value: e['function'].fId, child: Text("${e['device_name']} - Pin ${e['function'].hwPin}"))).toList(), onChanged: (val) { onChanged(val); widget.onUpdate(); }); }
  Widget _buildDiagramNode({required String title, required String subtitle, String? footer, required IconData icon, required Color color, bool isSmall = false}) { return Container(padding: EdgeInsets.all(isSmall ? 8 : 12), constraints: BoxConstraints(minWidth: isSmall ? 100 : 140), decoration: BoxDecoration(color: color.withOpacity(0.1), borderRadius: BorderRadius.circular(8), border: Border.all(color: color.withOpacity(0.5), width: 1.5)), child: Column(children: [Icon(icon, color: color, size: isSmall ? 16 : 20), const SizedBox(height: 4), Text(title, style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: isSmall ? 9 : 11)), Text(subtitle, style: const TextStyle(color: Colors.white70, fontSize: 10), textAlign: TextAlign.center), if (footer != null) ...[const SizedBox(height: 6), Container(padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2), decoration: BoxDecoration(color: Colors.white10, borderRadius: BorderRadius.circular(4)), child: Text(footer, style: const TextStyle(color: Colors.white, fontSize: 8), textAlign: TextAlign.center))]])); }
  Widget _buildArrow() => Column(children: [const SizedBox(height: 4), Container(width: 2, height: 20, color: Colors.white24), const Icon(Icons.arrow_drop_down, color: Colors.white24, size: 16)]);

  Future<void> _exportToJson() async { try { String jsonContent = widget.manager.lightingConfig.toPrettyString(); String? result = await FilePicker.saveFile(dialogTitle: 'Aydınlatma Konfigürasyonunu Kaydet', fileName: 'lighting.json', type: FileType.custom, allowedExtensions: ['json']); if (result != null) { final file = File(result); await file.writeAsString(jsonContent); if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Dosya kaydedildi."))); } } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Hata: $e"))); } }
  Future<void> _importFromJson() async { try { FilePickerResult? result = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['json']); if (result != null && result.files.single.path != null) { final file = File(result.files.single.path!); final content = await file.readAsString(); bool success = widget.manager.loadLightingFromJson(content); if (success) { widget.onUpdate(); if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Dosya yüklendi."))); } else { throw Exception("Hata."); } } } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Hata: $e"))); } }
}
