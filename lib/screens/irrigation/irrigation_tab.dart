import 'dart:math';
import 'dart:io';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import '../../services/config_manager.dart';
import '../../models/smart_config_model.dart';

class IrrigationTab extends StatefulWidget {
  final ConfigManager manager;
  final VoidCallback onUpdate;

  const IrrigationTab({super.key, required this.manager, required this.onUpdate});

  @override
  State<IrrigationTab> createState() => _IrrigationTabState();
}

class _IrrigationTabState extends State<IrrigationTab> {
  int? _selectedScheduleIndex;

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

  @override
  Widget build(BuildContext context) {
    final irr = widget.manager.irrigationConfig;
    final hasSelectedSchedule = _selectedScheduleIndex != null;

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
                  Expanded(flex: 1, child: _buildHardwareColumn(irr)),
                  const SizedBox(width: 20),
                  Expanded(flex: 1, child: _buildScheduleColumn(irr)),
                  const SizedBox(width: 20),
                  Expanded(flex: 1, child: _buildSegmentsColumn(irr, hasSelectedSchedule)),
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
        const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text("SULAMA SİSTEMİ YÖNETİMİ", style: TextStyle(color: Colors.cyanAccent, fontWeight: FontWeight.bold, fontSize: 18)),
            SizedBox(height: 4),
            Text("Pompa, bölgeler ve akıllı zamanlama tabloları.", style: TextStyle(color: Colors.white38, fontSize: 12)),
          ],
        ),
        Row(
          children: [
            IconButton(icon: const Icon(Icons.file_upload, color: Colors.greenAccent), tooltip: "Disk'ten Oku", onPressed: _importFromJson),
            IconButton(icon: const Icon(Icons.file_download, color: Colors.blueAccent), tooltip: "Disk'e Kaydet", onPressed: _exportToJson),
            const SizedBox(width: 8),
            IconButton(icon: const Icon(Icons.account_tree_outlined, color: Colors.blueAccent), tooltip: "Akış Diyagramı", onPressed: _showFlowDiagram),
            IconButton(icon: const Icon(Icons.code, color: Colors.orangeAccent), tooltip: "JSON Önizleme", onPressed: _showJsonPreview),
            const SizedBox(width: 8),
            ElevatedButton.icon(onPressed: widget.onUpdate, icon: const Icon(Icons.save), label: const Text("AYARLARI KAYDET"), style: ElevatedButton.styleFrom(backgroundColor: Colors.green)),
          ],
        ),
      ],
    );
  }

  Widget _buildHardwareColumn(IrrigationConfig irr) {
    return SingleChildScrollView(
      child: Column(
        children: [
          _buildSectionHeader("DONANIM AYARLARI", Icons.settings_input_component),
          _buildCard(child: Column(children: [
            _buildTextField("Sistem Adı", irr.name, (val) => irr.name = val),
            _buildSwitchTile("Sistem Aktif", irr.status == "enabled", (val) => setState(() => irr.status = val ? "enabled" : "disabled")),
            _buildSwitchTile("Akıllı Sulama", irr.smart == 1, (val) => setState(() => irr.smart = val ? 1 : 0)),
            const Divider(color: Colors.white10),
            _buildHardwareSelector("Ana Pompa Rölesi", "ROLE", irr.hardware.motor?.id, (id) {
              setState(() {
                if (irr.hardware.motor != null) widget.manager.setFunctionAssignment(irr.hardware.motor!.id, false);
                irr.hardware.motor = (id == null) ? null : IrrigationMotor(id: id, name: "Ana Pompa");
                if (id != null) widget.manager.setFunctionAssignment(id, true);
              });
            }),
          ])),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _buildSectionHeader("OLAY BAĞLARI", Icons.bolt),
              IconButton(icon: const Icon(Icons.add_circle, color: Colors.orangeAccent, size: 20), onPressed: _addEventLink),
            ],
          ),
          ...irr.eventLinks.asMap().entries.map((entry) => _buildEventLinkItem(entry.key, entry.value)),
        ],
      ),
    );
  }

  Widget _buildScheduleColumn(IrrigationConfig irr) {
    return SingleChildScrollView(
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _buildSectionHeader("ZAMANLAMALAR", Icons.calendar_today),
              IconButton(icon: const Icon(Icons.add_circle, color: Colors.greenAccent, size: 20), onPressed: _addSchedule),
            ],
          ),
          if (irr.schedules.isEmpty)
            const Center(child: Padding(padding: EdgeInsets.all(20), child: Text("Henüz zamanlama yok.", style: TextStyle(color: Colors.white24, fontSize: 11)))),
          ...irr.schedules.asMap().entries.map((entry) => _buildScheduleCard(entry.key, entry.value)),
        ],
      ),
    );
  }

  Widget _buildSegmentsColumn(IrrigationConfig irr, bool hasSchedule) {
    return SingleChildScrollView(
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _buildSectionHeader("BÖLGELER & SÜRELER", Icons.waves),
              IconButton(icon: const Icon(Icons.add_circle, color: Colors.blueAccent, size: 20), onPressed: () => _showSegmentDialog(null)),
            ],
          ),
          if (irr.hardware.segments.isEmpty)
            const Center(child: Padding(padding: EdgeInsets.all(20), child: Text("Bölge tanımlayın...", style: TextStyle(color: Colors.white24, fontSize: 11)))),
          ...irr.hardware.segments.asMap().entries.map((entry) => _buildSegmentSummaryCard(entry.key, entry.value)),
        ],
      ),
    );
  }

  // --- YARDIMCI METODLAR ---

  void _addEventLink() { setState(() { widget.manager.irrigationConfig.eventLinks.add(ActionEventLink(type: "SUNSET_EVENT")); }); }
  void _addSchedule() { setState(() { final newId = DateTime.now().millisecondsSinceEpoch.toString(); widget.manager.irrigationConfig.schedules.add(DailySchedule(id: newId, startTime: "06:00", activeDays: [], durations: [])); _selectedScheduleIndex = widget.manager.irrigationConfig.schedules.length - 1; }); }

  Widget _buildEventLinkItem(int index, ActionEventLink link) {
    final allEvents = widget.manager.config.events;
    return Card(
      color: const Color(0xFF252538),
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(children: [
          Row(children: [
            Expanded(
              child: DropdownButton<String>(
                value: link.type, 
                isDense: true, 
                isExpanded: true, // Taşmayı önlemek için eklendi
                dropdownColor: const Color(0xFF1E1E2E), 
                style: const TextStyle(color: Colors.orangeAccent, fontSize: 12, fontWeight: FontWeight.bold), 
                underline: Container(), 
                items: allEvents.map((e) { 
                  String tr = _eventNamesTR[e.type] ?? ""; 
                  return DropdownMenuItem(
                    value: e.type, 
                    child: Text("${e.type} ($tr)", style: const TextStyle(fontSize: 10), overflow: TextOverflow.ellipsis)
                  ); 
                }).toList(), 
                onChanged: (val) => setState(() => link.type = val!)
              )
            ),
            IconButton(icon: const Icon(Icons.delete, color: Colors.redAccent, size: 16), onPressed: () => setState(() => widget.manager.irrigationConfig.eventLinks.removeAt(index))),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: _buildSmallLabelDropdown("Olay:", ["on", "off"], link.eventState, (v) => setState(() => link.eventState = v!))),
            const SizedBox(width: 8),
            Expanded(child: _buildSmallLabelDropdown("Sistem:", ["on", "off"], link.actionState, (v) => setState(() => link.actionState = v!))),
          ]),
        ]),
      ),
    );
  }

  Widget _buildScheduleCard(int index, DailySchedule s) {
    bool isSelected = _selectedScheduleIndex == index;
    return GestureDetector(
      onTap: () => setState(() => _selectedScheduleIndex = index),
      child: Card(
        color: isSelected ? Colors.cyanAccent.withOpacity(0.1) : const Color(0xFF252538),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: BorderSide(color: isSelected ? Colors.cyanAccent : Colors.transparent)),
        margin: const EdgeInsets.only(bottom: 12),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(children: [
            Row(children: [
              Expanded(child: _buildTextField("Başlangıç", s.startTime, (val) => s.startTime = val)),
              IconButton(icon: const Icon(Icons.delete, color: Colors.redAccent, size: 16), onPressed: () => setState(() { widget.manager.irrigationConfig.schedules.removeAt(index); _selectedScheduleIndex = null; })),
            ]),
            _buildDaySelector(s.activeDays),
          ]),
        ),
      ),
    );
  }

  Widget _buildSegmentSummaryCard(int index, IrrigationSegment s) {
    final irr = widget.manager.irrigationConfig;
    bool isScheduleSelected = _selectedScheduleIndex != null;
    int duration = 0;
    IrrigationDuration? durationObj;
    bool isHwValid = true;
    bool isTimeMismatch = false;
    
    // Donanım geçerlilik kontrolü
    if (s.relayId != 0) {
      isHwValid = false;
      for (var dev in widget.manager.config.hardwareDevices) {
        if (dev.functions.any((f) => f.fId == s.relayId)) { isHwValid = true; break; }
      }
    }
    
    if (isScheduleSelected) {
      final schedule = irr.schedules[_selectedScheduleIndex!];
      try { 
        durationObj = schedule.durations.firstWhere((d) => d.segmentId == s.id && d.relayId == s.relayId);
        duration = durationObj.time;

        // AYNI SIRADAKİ DİĞER BÖLGELERİN SÜRELERİNİ KONTROL ET
        final sameOrderDurations = schedule.durations.where((d) => d.id == durationObj!.id);
        if (sameOrderDurations.isNotEmpty) {
          int commonTime = sameOrderDurations.first.time;
          if (sameOrderDurations.any((d) => d.time != commonTime)) {
            isTimeMismatch = true;
          }
        }
      } catch (_) { duration = 0; }
    }

    return GestureDetector(
      onTap: isScheduleSelected ? () => _showSegmentDialog(s) : null,
      child: Card(
        color: (isHwValid && !isTimeMismatch) ? const Color(0xFF252538) : Colors.redAccent.withOpacity(0.15),
        margin: const EdgeInsets.only(bottom: 12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8), 
          side: BorderSide(color: (isHwValid && !isTimeMismatch) ? Colors.white10 : Colors.redAccent, width: 1.5)
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(s.name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
                        if (isTimeMismatch) 
                          const Text("⚠️ SIRA SÜRESİ UYUŞMUYOR", style: TextStyle(color: Colors.redAccent, fontSize: 8, fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ),
                  if (!isHwValid) const Icon(Icons.warning_amber_rounded, color: Colors.orangeAccent, size: 16),
                  if (isScheduleSelected) 
                    DropdownButton<int>(
                      value: (durationObj?.id != null && durationObj!.id > 0 && durationObj.id <= irr.hardware.segments.length) 
                          ? durationObj.id 
                          : 1,
                      dropdownColor: const Color(0xFF1E1E2E),
                      underline: Container(),
                      style: const TextStyle(color: Colors.cyanAccent, fontSize: 14, fontWeight: FontWeight.bold),
                      items: List.generate(irr.hardware.segments.length, (i) => i + 1)
                          .map((val) => DropdownMenuItem(value: val, child: Text("SIRA: $val", style: const TextStyle(fontSize: 10))))
                          .toList(),
                      onChanged: (val) {
                        setState(() {
                          if (durationObj != null) {
                            durationObj!.id = val!;
                          } else {
                            final sch = irr.schedules[_selectedScheduleIndex!];
                            sch.durations.add(IrrigationDuration(id: val!, segmentId: s.id, relayId: s.relayId, time: 0));
                          }
                        });
                      },
                    ),
                ],
              ),
            const Divider(color: Colors.white10, height: 16),
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              const Text("SÜRE:", style: TextStyle(color: Colors.white38, fontSize: 10)),
              if (isScheduleSelected) 
                SizedBox(
                  width: 80,
                  child: TextField(
                    controller: TextEditingController(text: duration.toString())..selection = TextSelection.collapsed(offset: duration.toString().length),
                    keyboardType: TextInputType.number,
                    textAlign: TextAlign.right,
                    style: const TextStyle(color: Colors.greenAccent, fontSize: 16, fontWeight: FontWeight.bold),
                    decoration: const InputDecoration(suffixText: " dk", suffixStyle: TextStyle(fontSize: 10), isDense: true, border: InputBorder.none),
                    onChanged: (val) {
                      setState(() {
                        final sch = irr.schedules[_selectedScheduleIndex!];
                        int time = int.tryParse(val) ?? 0;
                        if (durationObj != null) {
                          durationObj!.time = time;
                        } else {
                          sch.durations.add(IrrigationDuration(id: 1, segmentId: s.id, relayId: s.relayId, time: time));
                        }
                      });
                    },
                  ),
                )
              else const Text("Zamanlama Seçin", style: TextStyle(color: Colors.orangeAccent, fontSize: 10, fontStyle: FontStyle.italic))
            ]),
          ]),
        ),
      ),
    );
  }

  void _showSegmentDialog(IrrigationSegment? s) {
    final bool isEdit = s != null;
    final nameController = TextEditingController(text: s?.name ?? "");
    int? tempRelayId = (s == null || s.relayId == 0) ? null : s.relayId;

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setPopupState) => AlertDialog(
          backgroundColor: const Color(0xFF1E1E2E),
          title: Text(isEdit ? "Bölgeyi Düzenle" : "Yeni Sulama Bölgesi", style: const TextStyle(color: Colors.cyanAccent)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildTextField("Bölge Adı", nameController.text, (val) => nameController.text = val),
              const SizedBox(height: 16),
              _buildHardwareSelector("Röle Seçin", "ROLE", tempRelayId, (id) => setPopupState(() => tempRelayId = id)),
            ],
          ),
          actions: [
            if (isEdit) 
              TextButton(
                onPressed: () { 
                  setState(() { 
                    if (s.relayId != 0) widget.manager.setFunctionAssignment(s.relayId, false); 
                    for (var sch in widget.manager.irrigationConfig.schedules) { 
                      sch.durations.removeWhere((d) => d.segmentId == s.id); 
                    } 
                    widget.manager.irrigationConfig.hardware.segments.remove(s); 
                  }); 
                  Navigator.pop(context); 
                }, 
                child: const Text("SİL", style: TextStyle(color: Colors.redAccent))
              ),
            TextButton(onPressed: () => Navigator.pop(context), child: const Text("İPTAL")),
            ElevatedButton(
              onPressed: tempRelayId == null ? null : () {
                setState(() {
                  if (isEdit) {
                    if (s.relayId != tempRelayId) {
                      for (var sch in widget.manager.irrigationConfig.schedules) {
                        for (var d in sch.durations) {
                          if (d.segmentId == s.id) d.relayId = tempRelayId!;
                        }
                      }
                      widget.manager.setFunctionAssignment(s.relayId, false);
                      widget.manager.setFunctionAssignment(tempRelayId!, true);
                    }
                    s.name = nameController.text;
                    s.relayId = tempRelayId!;
                  } else {
                    final segs = widget.manager.irrigationConfig.hardware.segments;
                    // Otomatik artan ID (1,2,3...)
                    final nextId = segs.isEmpty ? 1 : segs.map((e) => e.id).reduce(max) + 1;
                    widget.manager.irrigationConfig.hardware.segments.add(IrrigationSegment(
                      id: nextId,
                      name: nameController.text, 
                      relayId: tempRelayId!
                    ));
                    widget.manager.setFunctionAssignment(tempRelayId!, true);
                  }
                });
                widget.onUpdate();
                Navigator.pop(context);
              },
              child: const Text("KAYDET"),
            ),
          ],
        ),
      ),
    );
  }

  void _showFlowDiagram() {
    final irr = widget.manager.irrigationConfig;
    showDialog(context: context, builder: (context) => AlertDialog(backgroundColor: const Color(0xFF1E1E2E), title: const Text("Sistem Akış Diyagramı", style: TextStyle(color: Colors.cyanAccent)), content: SizedBox(width: 900, height: 600, child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: SingleChildScrollView(child: Column(children: [_buildDiagramNode(title: "ANA POMPA", subtitle: irr.hardware.motor != null ? irr.hardware.motor!.name : "Atanmadı", icon: Icons.settings_input_component, color: Colors.blueAccent), _buildArrow(), if (irr.eventLinks.isNotEmpty) ...[Row(mainAxisSize: MainAxisSize.min, children: irr.eventLinks.map((l) => Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: _buildDiagramNode(title: "OLAY", subtitle: "${l.type}\n(${_eventNamesTR[l.type]})", footer: "Eğer ${l.eventState} ise -> ${l.actionState}", icon: Icons.bolt, color: Colors.orangeAccent))).toList()), _buildArrow()], Row(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: irr.schedules.map((sch) => Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: Column(children: [_buildDiagramNode(title: "ZAMANLAMA", subtitle: sch.startTime, footer: sch.activeDays.join(", "), icon: Icons.calendar_today, color: Colors.greenAccent), _buildArrow(), ...sch.durations.map((dur) { String name = "Bölge"; try { name = irr.hardware.segments.firstWhere((seg) => seg.id == dur.segmentId).name; } catch (_) {} return Column(children: [_buildDiagramNode(title: name, subtitle: "${dur.time} dk", footer: "Sıra: ${dur.id}", icon: Icons.waves, color: Colors.cyanAccent, isSmall: true), const SizedBox(height: 8)]); }).toList()]))).toList())])))), actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text("KAPAT"))]));
  }

  void _showJsonPreview() { showDialog(context: context, builder: (context) => AlertDialog(backgroundColor: const Color(0xFF1E1E2E), title: const Text("irrigation.json Önizleme", style: TextStyle(color: Colors.orangeAccent, fontSize: 14)), content: Container(width: 600, height: 500, padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(8)), child: SingleChildScrollView(child: SelectableText(widget.manager.irrigationConfig.toPrettyString(), style: const TextStyle(color: Colors.lightGreenAccent, fontFamily: 'monospace', fontSize: 11)))), actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text("KAPAT"))])); }

  // --- GENEL UI BİLEŞENLERİ ---
  Widget _buildSectionHeader(String title, IconData icon) { return Padding(padding: const EdgeInsets.only(bottom: 8, left: 4), child: Row(children: [Icon(icon, color: Colors.cyanAccent, size: 14), const SizedBox(width: 8), Text(title, style: const TextStyle(color: Colors.white70, fontSize: 10, fontWeight: FontWeight.bold))])); }
  Widget _buildCard({required Widget child}) { return Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: const Color(0xFF252538), borderRadius: BorderRadius.circular(8), border: Border.all(color: Colors.white10)), child: child); }
  Widget _buildTextField(String label, String value, Function(String) onChanged, {bool isNumeric = false}) { return Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: TextField(controller: TextEditingController(text: value)..selection = TextSelection.collapsed(offset: value.length), onChanged: onChanged, keyboardType: isNumeric ? TextInputType.number : TextInputType.text, style: const TextStyle(color: Colors.white, fontSize: 12), decoration: InputDecoration(labelText: label, labelStyle: const TextStyle(color: Colors.white38, fontSize: 10), isDense: true))); }
  Widget _buildSwitchTile(String label, bool value, Function(bool) onChanged) { return SwitchListTile(title: Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12)), value: value, onChanged: (val) { onChanged(val); widget.onUpdate(); }, contentPadding: EdgeInsets.zero, activeColor: Colors.cyanAccent); }
  Widget _buildSmallLabelDropdown(String label, List<String> items, String value, Function(String?) onChanged) { return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(label, style: const TextStyle(color: Colors.white38, fontSize: 8)), DropdownButton<String>(value: value, isDense: true, dropdownColor: const Color(0xFF1E1E2E), underline: Container(), style: const TextStyle(color: Colors.white, fontSize: 10), items: items.map((it) => DropdownMenuItem(value: it, child: Text(it))).toList(), onChanged: onChanged)]); }
  Widget _buildHardwareSelector(String label, String type, int? selectedId, Function(int?) onChanged) {
    final available = widget.manager.getAvailableFunctions(type);
    
    // Eğer mevcut bir seçim varsa ve bu seçim "boşta olanlar" listesinde yoksa (zaten atanmışsa), listeye ekle
    if (selectedId != null && !available.any((e) => e['function'].fId == selectedId)) {
      for (var device in widget.manager.config.hardwareDevices) {
        for (var fn in device.functions) {
          if (fn.fId == selectedId) {
            available.insert(0, {'device_name': device.deviceName, 'function': fn});
            break;
          }
        }
      }
    }

    // GÜVENLİK: Mükerrer ID'leri temizle (Dropdown çökmesini önler)
    final seenIds = <int>{};
    final uniqueAvailable = available.where((e) => seenIds.add(e['function'].fId)).toList();

    // GÜVENLİK: Eğer selectedId hala listede yoksa null yap (Çökmeyi önler)
    final int? safeValue = uniqueAvailable.any((e) => e['function'].fId == selectedId) ? selectedId : null;

    return DropdownButtonFormField<int>(
      value: safeValue,
      isDense: true,
      dropdownColor: const Color(0xFF1E1E2E),
      style: const TextStyle(color: Colors.white, fontSize: 11),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(color: Colors.white38, fontSize: 9),
      ),
      items: uniqueAvailable.map((e) => DropdownMenuItem<int>(
        value: e['function'].fId,
        child: Text("${e['device_name']} - Pin ${e['function'].hwPin}"),
      )).toList(),
      onChanged: (val) {
        onChanged(val);
        widget.onUpdate();
      },
    );
  }
  Widget _buildDiagramNode({required String title, required String subtitle, String? footer, required IconData icon, required Color color, bool isSmall = false}) { return Container(padding: EdgeInsets.all(isSmall ? 8 : 12), constraints: BoxConstraints(minWidth: isSmall ? 100 : 140), decoration: BoxDecoration(color: color.withOpacity(0.1), borderRadius: BorderRadius.circular(8), border: Border.all(color: color.withOpacity(0.5), width: 1.5)), child: Column(children: [Icon(icon, color: color, size: isSmall ? 16 : 20), const SizedBox(height: 4), Text(title, style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: isSmall ? 9 : 11)), Text(subtitle, style: const TextStyle(color: Colors.white70, fontSize: 10), textAlign: TextAlign.center), if (footer != null) ...[const SizedBox(height: 6), Container(padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2), decoration: BoxDecoration(color: Colors.white10, borderRadius: BorderRadius.circular(4)), child: Text(footer, style: const TextStyle(color: Colors.white, fontSize: 8), textAlign: TextAlign.center))]])); }
  Widget _buildArrow() => Column(children: [const SizedBox(height: 4), Container(width: 2, height: 20, color: Colors.white24), const Icon(Icons.arrow_drop_down, color: Colors.white24, size: 16)]);
  Widget _buildDaySelector(List<String> activeDays) { final days = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]; return Wrap(spacing: 6, runSpacing: 6, children: days.map((day) { bool isSelected = activeDays.contains(day); return GestureDetector(onTap: () { setState(() { if (isSelected) activeDays.remove(day); else activeDays.add(day); }); widget.onUpdate(); }, child: AnimatedContainer(duration: const Duration(milliseconds: 200), padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), decoration: BoxDecoration(color: isSelected ? Colors.cyanAccent : Colors.white.withOpacity(0.05), borderRadius: BorderRadius.circular(4), border: Border.all(color: isSelected ? Colors.cyan : Colors.white10)), child: Text(day, style: TextStyle(fontSize: 10, fontWeight: isSelected ? FontWeight.bold : FontWeight.normal, color: isSelected ? Colors.black : Colors.white38)))); }).toList()); }

  Future<void> _exportToJson() async { try { String jsonContent = widget.manager.irrigationConfig.toPrettyString(); String? result = await FilePicker.saveFile(dialogTitle: 'Sulama Konfigürasyonunu Kaydet', fileName: 'irrigation.json'); if (result != null) { final file = File(result); await file.writeAsString(jsonContent); if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Dosya kaydedildi."))); } } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Hata: $e"))); } }
  Future<void> _importFromJson() async { try { FilePickerResult? result = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['json']); if (result != null && result.files.single.path != null) { final file = File(result.files.single.path!); final content = await file.readAsString(); bool success = widget.manager.loadIrrigationFromJson(content); if (success) { setState(() { _selectedScheduleIndex = null; }); widget.onUpdate(); if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Dosya yüklendi."))); } else { throw Exception("Hata."); } } } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Hata: $e"))); } }
}
