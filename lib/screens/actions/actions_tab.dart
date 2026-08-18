import 'package:flutter/material.dart';
import '../../services/config_manager.dart';
import '../../models/smart_config_model.dart';

class ActionsTab extends StatefulWidget {
  final ConfigManager manager;
  final Function({bool actionDeleted}) onUpdate;

  const ActionsTab({super.key, required this.manager, required this.onUpdate});

  @override
  State<ActionsTab> createState() => _ActionsTabState();
}

class _ActionsTabState extends State<ActionsTab> {
  final _nameController = TextEditingController();
  String _selectedActionType = "relaylamp";

  final Map<String, String> _actionTypes = {
    "relaylamp": "Lamba (Röle)",
    "relay": "Sadece Röle",
    "blind": "Perde / Panjur",
    "socket": "Priz",
    "water": "Su Vanası (Normal)",
    "mwater": "Motorlu Vana",
    "garage": "Garaj Kapısı",
    "door": "Kilitli Kapı",
    "gas": "Gaz Vanası",
    "elevator": "Asansör Çağırma",
    "energy": "Kontaktör (Enerji)",
    "rgb": "RGB Aydınlatma",
    "dimmer": "Dimmer (Parlaklık)",
    "movement": "Hareket Sensörü",
  };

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

  void _addAction() {
    if (_nameController.text.isEmpty) return;
    int nextId = widget.manager.config.actions.isEmpty ? 1 : 
      widget.manager.config.actions.map((e) => e.actionId).reduce((a, b) => a > b ? a : b) + 1;
    final newAction = SoftwareAction(actionId: nextId, actionType: _selectedActionType, actionName: _nameController.text, mappedOutputs: [], mappedInputs: [], eventLinks: []);
    setState(() { widget.manager.config.actions.add(newAction); _nameController.clear(); });
    widget.onUpdate();
  }

  void _deleteAction(int id) {
    setState(() {
      final action = widget.manager.config.actions.firstWhere((a) => a.actionId == id);
      for (var out in action.mappedOutputs) { widget.manager.setFunctionAssignment(out.id, false); }
      for (var inp in action.mappedInputs) { widget.manager.setFunctionAssignment(inp.id, false); }
      widget.manager.config.actions.removeWhere((a) => a.actionId == id);
    });
    widget.onUpdate(actionDeleted: true);
  }

  bool _validateAction(SoftwareAction action) {
    if (action.actionType == "blind" || action.actionType == "mwater" || action.actionType == "garage" || action.actionType == "door") {
      bool hasUp = action.mappedOutputs.any((m) => m.desc == "up");
      bool hasDown = action.mappedOutputs.any((m) => m.desc == "down");
      return action.mappedOutputs.length >= 2 && hasUp && hasDown;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final actions = widget.manager.config.actions;
    return Padding(
      padding: const EdgeInsets.all(16.0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Yeni Mantıksal Aksiyon Oluştur', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Card(color: const Color(0xFF252538), child: Padding(padding: const EdgeInsets.all(12.0), child: Row(children: [
          DropdownButton<String>(value: _selectedActionType, dropdownColor: const Color(0xFF252538), items: _actionTypes.entries.map((e) => DropdownMenuItem(value: e.key, child: Text(e.value))).toList(), onChanged: (val) => setState(() => _selectedActionType = val!)),
          const SizedBox(width: 16),
          Expanded(child: TextField(controller: _nameController, decoration: const InputDecoration(labelText: 'Aksiyon İsmi'))),
          const SizedBox(width: 16),
          ElevatedButton(onPressed: _addAction, child: const Text('Aksiyonu Ekle')),
        ]))),
        const SizedBox(height: 20),
        Expanded(child: ListView.builder(itemCount: actions.length, itemBuilder: (context, index) {
          final action = actions[index];
          String roomName = "Atanmadı";
          if (action.actionRoom != null) { try { roomName = widget.manager.rooms.firstWhere((r) => r.id == action.actionRoom).name; } catch (_) {} }
          bool isValid = _validateAction(action);
          bool isHwValid = widget.manager.isActionHardwareValid(action);

          return Card(
            color: isHwValid ? const Color(0xFF2A2A40) : Colors.redAccent.withOpacity(0.15),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: BorderSide(color: isHwValid ? Colors.transparent : Colors.redAccent, width: 1),
            ),
            child: ListTile(
              leading: Icon(_getActionIcon(action.actionType), color: (isValid && isHwValid) ? Colors.blueAccent : Colors.redAccent),
              title: Text(action.actionName, style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: RichText(text: TextSpan(style: const TextStyle(fontSize: 12, color: Colors.white38), children: [
                TextSpan(text: "Tip: ${_actionTypes[action.actionType]} | "),
                TextSpan(text: "Oda: ($roomName)", style: const TextStyle(color: Colors.cyanAccent, fontWeight: FontWeight.bold)),
                if (!isValid) const TextSpan(text: " | ⚠️ EKSİK BACAK", style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold)),
                if (!isHwValid) const TextSpan(text: " | ⚠️ DONANIM KAYIP", style: TextStyle(color: Colors.orangeAccent, fontWeight: FontWeight.bold)),
              ])),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(icon: const Icon(Icons.settings, color: Colors.tealAccent), onPressed: () => _showActionDetails(action)),
              IconButton(icon: const Icon(Icons.delete, color: Colors.redAccent), onPressed: () => _deleteAction(action.actionId)),
            ]),
          ));
        })),
      ]),
    );
  }

  void _showActionDetails(SoftwareAction action) {
    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setPopupState) {
          bool isValid = _validateAction(action);
          return AlertDialog(
            backgroundColor: const Color(0xFF1E1E2E),
            title: Column(children: [
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Expanded(child: Text("${action.actionName}", style: const TextStyle(color: Colors.blueAccent, fontSize: 16))),
                SizedBox(width: 80, child: TextField(keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: "Süre(sn)", labelStyle: TextStyle(fontSize: 9)), style: const TextStyle(fontSize: 12, color: Colors.orangeAccent), controller: TextEditingController(text: action.time?.toString() ?? ""), onChanged: (v) { action.time = int.tryParse(v); widget.onUpdate(); })),
                const SizedBox(width: 12),
                DropdownButton<int>(
                  value: widget.manager.rooms.any((r) => r.id == action.actionRoom) ? action.actionRoom : null, 
                  dropdownColor: const Color(0xFF1E1E2E), 
                  underline: Container(), 
                  style: const TextStyle(color: Colors.cyanAccent, fontSize: 13), 
                  items: widget.manager.rooms.map((r) => DropdownMenuItem(value: r.id, child: Text(r.name))).toList(), 
                  onChanged: (val) { setPopupState(() => action.actionRoom = val); widget.onUpdate(); }
                ),
              ]),
              if (!isValid) Container(margin: const EdgeInsets.only(top: 8), padding: const EdgeInsets.all(4), decoration: BoxDecoration(color: Colors.redAccent.withOpacity(0.1), borderRadius: BorderRadius.circular(4)), child: const Text("⚠️ En az 2 çıkış (UP ve DOWN) tanımlanmalıdır!", style: TextStyle(color: Colors.redAccent, fontSize: 10))),
            ]),
            content: SizedBox(width: 1100, height: 600, child: Row(children: [
              if (action.actionType != "movement") Expanded(child: _buildConfigColumn("ÇIKIŞLAR", Icons.outbound, Colors.orangeAccent, _buildOutputList(action, setPopupState))),
              if (action.actionType != "movement") const VerticalDivider(color: Colors.white10),
              Expanded(child: _buildConfigColumn("GİRİŞLER", Icons.input, Colors.greenAccent, _buildInputList(action, setPopupState))),
              const VerticalDivider(color: Colors.white10),
              Expanded(child: _buildConfigColumn("OLAYLAR", Icons.bolt, Colors.purpleAccent, _buildEventList(action, setPopupState))),
            ])),
            actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text("KAPAT"))],
          );
        },
      ),
    );
  }

  Widget _buildConfigColumn(String title, IconData icon, Color color, Widget child) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [Icon(icon, color: color, size: 14), const SizedBox(width: 8), Text(title, style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 11))]),
      const SizedBox(height: 12),
      Expanded(child: Container(padding: const EdgeInsets.all(4), decoration: BoxDecoration(color: Colors.black12, borderRadius: BorderRadius.circular(8)), child: child)),
    ]);
  }

  Widget _buildOutputList(SoftwareAction action, StateSetter setPopupState) {
    final available = widget.manager.getAvailableFunctions("ROLE");
    final bool isDouble = action.actionType == "blind" || action.actionType == "mwater" || action.actionType == "garage" || action.actionType == "door";
    return Column(children: [
      DropdownButtonFormField<int>(key: UniqueKey(), dropdownColor: const Color(0xFF252538), decoration: const InputDecoration(labelText: "Röle Ekle", labelStyle: TextStyle(fontSize: 10)), items: available.map((e) => DropdownMenuItem<int>(value: e['function'].fId, child: Text("${e['device_name']} - P${e['function'].hwPin}"))).toList(), onChanged: (id) { if (id == null) return; setPopupState(() { String desc = "out_${action.mappedOutputs.length+1}"; if (isDouble) desc = action.mappedOutputs.isEmpty ? "up" : "down"; action.mappedOutputs.add(ActionMapping(type: "ROLE", id: id, desc: desc)); widget.manager.setFunctionAssignment(id, true); }); widget.onUpdate(); }),
      Expanded(child: ListView.builder(itemCount: action.mappedOutputs.length, itemBuilder: (context, i) {
        final m = action.mappedOutputs[i];
        return ListTile(dense: true, title: isDouble ? DropdownButton<String>(value: m.desc, isDense: true, underline: Container(), style: const TextStyle(color: Colors.orangeAccent, fontSize: 11), items: const [DropdownMenuItem(value: "up", child: Text("UP")), DropdownMenuItem(value: "down", child: Text("DOWN"))], onChanged: (v) { setPopupState(() => m.desc = v!); widget.onUpdate(); }) : Text("Pin ${widget.manager.getHwPinByFunctionId(m.id)}", style: const TextStyle(color: Colors.white, fontSize: 11)), trailing: IconButton(icon: const Icon(Icons.link_off, color: Colors.redAccent, size: 16), onPressed: () { setPopupState(() { widget.manager.setFunctionAssignment(m.id, false); action.mappedOutputs.removeAt(i); }); widget.onUpdate(); }));
      }))
    ]);
  }

  Widget _buildInputList(SoftwareAction action, StateSetter setPopupState) {
    final available = widget.manager.getAvailableFunctions("INPUTS");
    final bool isDouble = action.actionType == "blind" || action.actionType == "mwater" || action.actionType == "garage" || action.actionType == "door";
    return Column(children: [
      DropdownButtonFormField<int>(key: UniqueKey(), dropdownColor: const Color(0xFF252538), decoration: const InputDecoration(labelText: "Giriş Ekle", labelStyle: TextStyle(fontSize: 10)), items: available.map((e) => DropdownMenuItem<int>(value: e['function'].fId, child: Text("${e['device_name']} - P${e['function'].hwPin}"))).toList(), onChanged: (id) { if (id == null) return; setPopupState(() { String desc = "in_${action.mappedInputs.length+1}"; if (isDouble) desc = action.mappedInputs.isEmpty ? "up" : "down"; action.mappedInputs.add(ActionMapping(type: "ANAHTAR", id: id, desc: desc, active: 1)); widget.manager.setFunctionAssignment(id, true); }); widget.onUpdate(); }),
      Expanded(child: ListView.builder(itemCount: action.mappedInputs.length, itemBuilder: (context, i) {
        final m = action.mappedInputs[i];
        return ListTile(dense: true, title: isDouble ? DropdownButton<String>(value: m.desc, isDense: true, underline: Container(), style: const TextStyle(color: Colors.greenAccent, fontSize: 11), items: const [DropdownMenuItem(value: "up", child: Text("UP")), DropdownMenuItem(value: "down", child: Text("DOWN"))], onChanged: (v) { setPopupState(() => m.desc = v!); widget.onUpdate(); }) : Text("ID: ${m.id}", style: const TextStyle(color: Colors.white, fontSize: 11)), trailing: IconButton(icon: const Icon(Icons.link_off, color: Colors.redAccent, size: 16), onPressed: () { setPopupState(() { widget.manager.setFunctionAssignment(m.id, false); action.mappedInputs.removeAt(i); }); widget.onUpdate(); }));
      }))
    ]);
  }

  Widget _buildEventList(SoftwareAction action, StateSetter setPopupState) {
    final allEvents = widget.manager.config.events;
    List<String> possibleActions = ["on", "off"];
    if (action.actionType == "relaylamp" || action.actionType == "relay") possibleActions.add("flash");
    if (action.actionType == "blind") possibleActions = ["up", "down", "stop"];

    return Column(children: [
      DropdownButtonFormField<String>(key: UniqueKey(), dropdownColor: const Color(0xFF252538), decoration: const InputDecoration(labelText: "Olay Bağla", labelStyle: TextStyle(fontSize: 10)), items: allEvents.map((e) => DropdownMenuItem(value: e.type, child: Text("${e.type} (${_eventNamesTR[e.type] ?? ''})", style: const TextStyle(fontSize: 10)))).toList(), onChanged: (val) { if (val == null) return; setPopupState(() { String def = "on"; if (action.actionType == "blind" || action.actionType == "garage" || action.actionType == "door") def = "up"; action.eventLinks.add(ActionEventLink(type: val, actionState: def)); }); widget.onUpdate(); }),
      Expanded(child: ListView.builder(itemCount: action.eventLinks.length, itemBuilder: (context, i) {
        final link = action.eventLinks[i];
        bool isDup = action.eventLinks.where((l) => l.type == link.type && l.eventState == link.eventState && l.actionState == link.actionState).length > 1;
        return Card(color: isDup ? Colors.red.withOpacity(0.2) : Colors.white10, margin: const EdgeInsets.symmetric(vertical: 4), child: Padding(padding: const EdgeInsets.all(8), child: Column(children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Expanded(child: Text("${link.type}\n(${_eventNamesTR[link.type]})", style: TextStyle(color: isDup ? Colors.redAccent : Colors.purpleAccent, fontWeight: FontWeight.bold, fontSize: 9))), IconButton(icon: const Icon(Icons.remove_circle, color: Colors.redAccent, size: 14), onPressed: () { setPopupState(() => action.eventLinks.removeAt(i)); widget.onUpdate(); })]),
          const SizedBox(height: 8),
          Row(children: [Expanded(child: _buildSmallLabelDropdown("Olay:", ["on", "off"], link.eventState, (v) => setPopupState(() => link.eventState = v!))), const SizedBox(width: 8), Expanded(child: _buildSmallLabelDropdown("Tepki:", possibleActions, link.actionState, (v) => setPopupState(() => link.actionState = v!)))]),
        ])));
      }))
    ]);
  }

  Widget _buildSmallLabelDropdown(String label, List<String> items, String value, Function(String?) onChanged) {
    final String safeValue = items.contains(value) ? value : items.first;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(label, style: const TextStyle(color: Colors.white38, fontSize: 8)), DropdownButton<String>(value: safeValue, isDense: true, dropdownColor: const Color(0xFF1E1E2E), underline: Container(), style: const TextStyle(color: Colors.white, fontSize: 10), items: items.map((it) => DropdownMenuItem(value: it, child: Text(it))).toList(), onChanged: onChanged)]);
  }

  IconData _getActionIcon(String type) {
    switch (type) {
      case 'relaylamp': return Icons.lightbulb;
      case 'blind': return Icons.window;
      case 'socket': return Icons.power;
      case 'water':
      case 'mwater': return Icons.water_drop;
      case 'gas': return Icons.gas_meter;
      case 'elevator': return Icons.elevator;
      case 'energy': return Icons.power;
      case 'rgb': return Icons.color_lens;
      case 'dimmer': return Icons.wb_sunny;
      case 'movement': return Icons.motion_photos_on;
      default: return Icons.settings_input_component;
    }
  }
}
