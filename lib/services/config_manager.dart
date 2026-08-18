import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/smart_config_model.dart';

class ConfigManager {
  late SmartConfig config;
  late IrrigationConfig irrigationConfig;
  late LightingConfig lightingConfig;
  
  // Tüm slotları tutan iç liste (Sabit 32 slot)
  List<Room> _allRoomSlots = List.generate(32, (index) => Room(id: 255, name: "", icon: 1));

  // Arayüzde sadece geçerli odaları gösteren getter
  List<Room> get rooms => _allRoomSlots.where((r) => r.id != 255).toList();
  
  // Tekil oda ekleme (Boş bulduğu ilk slota yerleştirir)
  bool addRoom(String name) {
    for (int i = 0; i < _allRoomSlots.length; i++) {
      if (_allRoomSlots[i].id == 255) {
        // Benzersiz bir ID bul (1-254)
        int newId = 1;
        while (_allRoomSlots.any((r) => r.id == newId)) {
          newId++;
          if (newId >= 255) return false; // Yer kalmadı
        }
        
        _allRoomSlots[i] = Room(id: newId, name: name, icon: 1);
        return true;
      }
    }
    return false; // Slot kalmadı
  }

  // Oda silme (Slotu 255 yaparak boşaltır)
  void removeRoom(int roomId) {
    for (int i = 0; i < _allRoomSlots.length; i++) {
      if (_allRoomSlots[i].id == roomId) {
        _allRoomSlots[i].id = 255;
        _allRoomSlots[i].name = "";
        return;
      }
    }
  }

  // Toplu güncelleme (Eski yapı uyumu için, sadece isim güncellemelerinde vs.)
  set rooms(List<Room> newVisibleRooms) {
    // Bu setter'ı artık direkt kullanmak yerine add/remove metodlarını tercih edeceğiz
    // Ancak yine de temel korumayı sağlayalım:
    final Set<int> incomingIds = newVisibleRooms.map((e) => e.id).toSet();
    for (var slot in _allRoomSlots) {
      if (!incomingIds.contains(slot.id)) {
        slot.id = 255;
        slot.name = "";
      }
    }
  }

  ConfigManager() {
    loadDefaultConfig();
  }

  bool isOutput(String fType) {
    return fType.contains("output") || fType == "ROLE";
  }

  bool isInput(String fType) {
    return fType == "ANAHTAR" || fType == "SWITCH" || fType == "SENSOR" || fType == "GİRİŞ";
  }

  void loadDefaultConfig() {
    final now = DateTime.now();
    config = SmartConfig(
      createdAt: DateFormat('yyyy-MM-dd HH:mm:ss').format(now),
      appVersion: "1.0.0",
      hardwareDevices: [
        HardwareDevice(
          deviceId: 1,
          deviceModel: "main_controller",
          deviceName: "Merkezi Kontrolör",
          functions: [
            DeviceFunction(fId: 1, fType: "ROLE", hwPin: 1),
            DeviceFunction(fId: 2, fType: "ROLE", hwPin: 2),
            DeviceFunction(fId: 3, fType: "ROLE", hwPin: 3),
            DeviceFunction(fId: 4, fType: "ROLE", hwPin: 4),
            DeviceFunction(fId: 150, fType: "SENSOR", hwPin: 1),
            DeviceFunction(fId: 151, fType: "SENSOR", hwPin: 2),
            DeviceFunction(fId: 152, fType: "SENSOR", hwPin: 3),
            DeviceFunction(fId: 153, fType: "SENSOR", hwPin: 4),
          ],
        )
      ],
      actions: [],
      events: [],
    );

    // Ana Cihaz Sistem Olayları
    config.events.addAll([
      SmartEvent(type: "SUNSET_EVENT", sourceDeviceId: 1, category: "Genel"),
      SmartEvent(type: "SUNRISE_EVENT", sourceDeviceId: 1, category: "Genel"),
      SmartEvent(type: "ALARM_STATE_EVENT", sourceDeviceId: 1, category: "Genel"),
      SmartEvent(type: "RAIN_DETECTED_EVENT", sourceDeviceId: 1, category: "Genel"),
      SmartEvent(type: "PERIMETER_BREACH_EVENT", sourceDeviceId: 1, category: "Genel"),
      SmartEvent(type: "WIND_STRENGTH_EVENT", sourceDeviceId: 1, category: "Genel"),
      SmartEvent(type: "EMERGENCY_OFF_EVENT", sourceDeviceId: 1, category: "Genel"),
      SmartEvent(type: "DETERENT_EVENT", sourceDeviceId: 1, category: "Genel"),
      SmartEvent(type: "HEAT_BOOST_EVENT", sourceDeviceId: 1, category: "Genel"),
      SmartEvent(type: "CLOCK_UPDATE_EVENT", sourceDeviceId: 1, category: "Genel"),
      SmartEvent(type: "MOVEMENT_EVENT", sourceDeviceId: 1, category: "Genel"),
    ]);

    rooms = []; // Odaları sıfırla

    irrigationConfig = IrrigationConfig(
      systemId: "GARDEN_01",
      name: "Bahçe Sulama Sistemi",
      hardware: IrrigationHardware(segments: []),
      schedules: [],
      eventLinks: [],
    );

    lightingConfig = LightingConfig(
      systemId: "LIGHT_01",
      name: "Çevre Aydınlatma Sistemi",
      hardware: LightingHardware(segments: []),
      eventLinks: [],
      zoneTimings: {},
    );
  }

  void updateRoomsFromBin(Uint8List bytes) {
    try {
      const int structSize = 18;
      const int maxSlots = 32;
      
      List<Room> newSlots = List.generate(maxSlots, (index) => Room(id: 255, name: "", icon: 1));
      int offset = 0;
      int slotIdx = 0;

      while (offset + structSize <= bytes.length && slotIdx < maxSlots) {
        int id = bytes[offset + 17];
        String name = utf8.decode(bytes.sublist(offset, offset + 16)).replaceAll('\u0000', '').trim();
        int icon = bytes[offset + 16];
        
        // Önceki koordinatları korumak için kontrol et
        double oldX = 0; double oldY = 0; bool oldPlaced = false;
        if (slotIdx < _allRoomSlots.length) {
          oldX = _allRoomSlots[slotIdx].x;
          oldY = _allRoomSlots[slotIdx].y;
          oldPlaced = _allRoomSlots[slotIdx].isPlaced;
        }

        newSlots[slotIdx] = Room(
          id: id,
          name: name,
          icon: icon,
          x: oldX,
          y: oldY,
          isPlaced: oldPlaced,
        );
        
        offset += structSize;
        slotIdx++;
      }
      _allRoomSlots = newSlots;
    } catch (e) {
      debugPrint("Room parse hatası: $e");
    }
  }

  bool loadFromJsonString(String jsonString) {
    try {
      final Map<String, dynamic> decoded = jsonDecode(jsonString);
      config = SmartConfig.fromJson(decoded);
      int masterIndex = config.hardwareDevices.indexWhere((d) => d.deviceModel == 'main_controller');
      if (masterIndex == -1) {
        config.hardwareDevices.insert(0, HardwareDevice(
          deviceId: 1,
          deviceModel: "main_controller",
          deviceName: "Merkezi Kontrolör",
          functions: [
            DeviceFunction(fId: 1, fType: "ROLE", hwPin: 1),
            DeviceFunction(fId: 2, fType: "ROLE", hwPin: 2),
            DeviceFunction(fId: 3, fType: "ROLE", hwPin: 3),
            DeviceFunction(fId: 4, fType: "ROLE", hwPin: 4),
            DeviceFunction(fId: 150, fType: "SENSOR", hwPin: 1),
            DeviceFunction(fId: 151, fType: "SENSOR", hwPin: 2),
            DeviceFunction(fId: 152, fType: "SENSOR", hwPin: 3),
            DeviceFunction(fId: 153, fType: "SENSOR", hwPin: 4),
          ],
        ));
      } else {
        config.hardwareDevices[masterIndex].deviceId = 1;
        final masterFunctions = config.hardwareDevices[masterIndex].functions;
        if (!masterFunctions.any((f) => isInput(f.fType))) {
          for (int i = 0; i < 4; i++) {
            masterFunctions.add(DeviceFunction(fId: getNextInputId(), fType: "SENSOR", hwPin: i + 1));
          }
        }
      }
      // Eksik sistem olaylarını tamamla
      final systemTypes = ["SUNSET_EVENT", "SUNRISE_EVENT", "ALARM_STATE_EVENT", "RAIN_DETECTED_EVENT", "PERIMETER_BREACH_EVENT", "WIND_STRENGTH_EVENT", "EMERGENCY_OFF_EVENT", "DETERENT_EVENT", "HEAT_BOOST_EVENT", "CLOCK_UPDATE_EVENT", "MOVEMENT_EVENT"];
      for (var type in systemTypes) {
        if (!config.events.any((e) => e.type == type)) {
          config.events.add(SmartEvent(type: type, sourceDeviceId: 1, category: "Genel"));
        }
      }
      return true;
    } catch (e) { return false; }
  }

  bool loadIrrigationFromJson(String jsonString) {
    try {
      final Map<String, dynamic> decoded = jsonDecode(jsonString);
      if (irrigationConfig.hardware.motor != null) setFunctionAssignment(irrigationConfig.hardware.motor!.id, false);
      for (var seg in irrigationConfig.hardware.segments) if (seg.relayId != 0) setFunctionAssignment(seg.relayId, false);
      irrigationConfig = IrrigationConfig.fromJson(decoded);
      if (irrigationConfig.hardware.motor != null) setFunctionAssignment(irrigationConfig.hardware.motor!.id, true);
      for (var seg in irrigationConfig.hardware.segments) if (seg.relayId != 0) setFunctionAssignment(seg.relayId, true);
      return true;
    } catch (e) { return false; }
  }

  bool loadLightingFromJson(String jsonString) {
    try {
      final Map<String, dynamic> decoded = jsonDecode(jsonString);
      for (var seg in lightingConfig.hardware.segments) if (seg.relayId != 0) setFunctionAssignment(seg.relayId, false);
      lightingConfig = LightingConfig.fromJson(decoded);
      for (var seg in lightingConfig.hardware.segments) if (seg.relayId != 0) setFunctionAssignment(seg.relayId, true);
      return true;
    } catch (e) { return false; }
  }

  void setFunctionAssignment(int fId, bool assigned) {
    for (var dev in config.hardwareDevices) {
      for (var fn in dev.functions) {
        if (fn.fId == fId) {
          fn.isAssigned = assigned;
          return;
        }
      }
    }
  }

  List<Map<String, dynamic>> getAvailableFunctions(String type) {
    // 1. Tüm kullanılan ID'leri anlık olarak topla
    Set<int> usedIds = {};
    
    // Aksiyonlar
    for (var a in config.actions) {
      for (var o in a.mappedOutputs) usedIds.add(o.id);
      for (var i in a.mappedInputs) usedIds.add(i.id);
    }
    // Sulama
    if (irrigationConfig.hardware.motor != null) usedIds.add(irrigationConfig.hardware.motor!.id);
    for (var s in irrigationConfig.hardware.segments) usedIds.add(s.relayId);
    // Aydınlatma
    for (var s in lightingConfig.hardware.segments) usedIds.add(s.relayId);

    List<Map<String, dynamic>> available = [];
    for (var device in config.hardwareDevices) {
      for (var fn in device.functions) {
        bool typeMatch = false;
        if (type == "ROLE" && fn.fType == "ROLE") typeMatch = true;
        if (type == "INPUTS" && isInput(fn.fType)) typeMatch = true;

        // Ana cihazın sabit girişleri (Yangın/Su Baskını/Gaz/Hareket) hiçbir aksiyona atanamaz
        if (device.deviceModel == 'main_controller' && isInput(fn.fType)) typeMatch = false;

        // Sadece tip uyan ve KULLANILMAYANLARI ekle
        if (typeMatch && !usedIds.contains(fn.fId)) {
          available.add({'device_name': device.deviceName, 'function': fn});
        }
      }
    }
    return available;
  }

  int getHwPinByFunctionId(int fId) {
    for (var dev in config.hardwareDevices) {
      for (var fn in dev.functions) if (fn.fId == fId) return fn.hwPin;
    }
    return 0;
  }

  String getDeviceNameByFunctionId(int fId) {
    for (var dev in config.hardwareDevices) {
      for (var fn in dev.functions) if (fn.fId == fId) return dev.deviceName;
    }
    return "Bilinmeyen";
  }

  // --- ID Üreticiler ---
  int getNextOutputId() {
    int maxId = 0;
    for (var dev in config.hardwareDevices) {
      for (var fn in dev.functions) {
        if (isOutput(fn.fType)) {
          if (fn.fId > maxId && fn.fId < 100) maxId = fn.fId;
        }
      }
    }
    return maxId + 1;
  }

  int getNextInputId() {
    int maxId = 149; // Girişler artık 150'den başlar
    for (var dev in config.hardwareDevices) {
      for (var fn in dev.functions) {
        if (isInput(fn.fType)) {
          if (fn.fId > maxId) maxId = fn.fId;
        }
      }
    }
    return maxId + 1;
  }

  void updateAppVersion(String version) { config.appVersion = version; }

  Uint8List generateRoomBin() {
    final List<int> bytes = [];
    const int nameSize = 16;
    
    for (var room in _allRoomSlots) {
      // 1. Name (16 bytes)
      List<int> nameBytes = utf8.encode(room.name);
      if (nameBytes.length > nameSize) nameBytes = nameBytes.sublist(0, nameSize);
      bytes.addAll(nameBytes);
      for (int i = 0; i < nameSize - nameBytes.length; i++) { bytes.add(0); }
      
      // 2. Ico (1 byte)
      bytes.add(room.icon);
      
      // 3. ID (1 byte)
      bytes.add(room.id);
    }
    return Uint8List.fromList(bytes);
  }
  void updateControllerInfo(Map<String, dynamic> info) { config.controllerInfo = info; }

  // --- AKSİYON DOĞRULAMA ---
  bool isActionHardwareValid(SoftwareAction action) {
    // 1. Çıkışları kontrol et
    for (var mapping in action.mappedOutputs) {
      bool exists = false;
      for (var device in config.hardwareDevices) {
        if (device.functions.any((f) => f.fId == mapping.id)) {
          exists = true;
          break;
        }
      }
      if (!exists) return false;
    }
    // 2. Girişleri kontrol et
    for (var mapping in action.mappedInputs) {
      bool exists = false;
      for (var device in config.hardwareDevices) {
        if (device.functions.any((f) => f.fId == mapping.id)) {
          exists = true;
          break;
        }
      }
      if (!exists) return false;
    }
    return true;
  }

  bool isIrrigationHardwareValid() {
    final irr = irrigationConfig;
    // Pompa kontrolü
    if (irr.hardware.motor != null) {
      bool pumpExists = false;
      for (var device in config.hardwareDevices) {
        if (device.functions.any((f) => f.fId == irr.hardware.motor!.id)) { pumpExists = true; break; }
      }
      if (!pumpExists) return false;
    }
    // Bölgeler kontrolü
    for (var seg in irr.hardware.segments) {
      if (seg.relayId == 0) continue;
      bool segExists = false;
      for (var device in config.hardwareDevices) {
        if (device.functions.any((f) => f.fId == seg.relayId)) { segExists = true; break; }
      }
      if (!segExists) return false;
    }
    return true;
  }

  bool isLightingHardwareValid() {
    for (var seg in lightingConfig.hardware.segments) {
      if (seg.relayId == 0) continue;
      bool segExists = false;
      for (var device in config.hardwareDevices) {
        if (device.functions.any((f) => f.fId == seg.relayId)) { segExists = true; break; }
      }
      if (!segExists) return false;
    }
    return true;
  }
}
