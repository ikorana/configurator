import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

// --- ANA KONFİGÜRASYON (device.json) ---
class SmartConfig {
  List<HardwareDevice> hardwareDevices;
  List<SoftwareAction> actions;
  List<SmartEvent> events; 
  Map<String, dynamic>? controllerInfo;
  Uint8List? configBinBytes;
  String? createdAt;
  String? appVersion;

  SmartConfig({
    required this.hardwareDevices,
    required this.actions,
    required this.events,
    this.controllerInfo,
    this.createdAt,
    this.appVersion,
  });

  factory SmartConfig.fromJson(Map<String, dynamic> json) {
    return SmartConfig(
      hardwareDevices: (json['hardware_devices'] as List? ?? [])
          .map((e) => HardwareDevice.fromJson(e)).toList(),
      actions: (json['actions'] as List? ?? [])
          .map((e) => SoftwareAction.fromJson(e)).toList(),
      events: (json['events'] as List? ?? [])
          .map((e) => SmartEvent.fromJson(e)).toList(),
      controllerInfo: json['controller_info'],
      createdAt: json['created_at'],
      appVersion: json['app_version'],
    );
  }

  Map<String, dynamic> toJson() {
    final now = DateTime.now();
    final String formattedDate = DateFormat('yyyy-MM-dd HH:mm:ss').format(now);
    return {
      'created_at': createdAt ?? formattedDate,
      'app_version': appVersion ?? "1.0.0",
      'hardware_devices': hardwareDevices.map((e) => e.toJson()).toList(),
      'actions': actions.map((e) => e.toJson()).toList(),
      'events': events.map((e) => e.toJson()).toList(),
      if (controllerInfo != null) 'controller_info': controllerInfo,
    };
  }

  String toPrettyString() => const JsonEncoder.withIndent('  ').convert(toJson());
}

class SmartEvent {
  String type; int sourceDeviceId; int? roomId; String category;
  SmartEvent({required this.type, required this.sourceDeviceId, this.roomId, this.category = "Genel"});
  factory SmartEvent.fromJson(Map<String, dynamic> json) => SmartEvent(type: json['type'], sourceDeviceId: json['source_device_id'], roomId: json['roomId'], category: json['category'] ?? "Genel");
  Map<String, dynamic> toJson() => {'type': type, 'source_device_id': sourceDeviceId, 'category': category, if (roomId != null) 'roomId': roomId};
}

class ActionEventLink {
  String type; String eventState; String actionState;
  ActionEventLink({required this.type, this.eventState = "on", this.actionState = "on"});
  factory ActionEventLink.fromJson(Map<String, dynamic> json) => ActionEventLink(type: json['type'], eventState: json['event_state'] ?? "on", actionState: json['action_state'] ?? "on");
  Map<String, dynamic> toJson() => {'type': type, 'event_state': eventState, 'action_state': actionState};
  @override bool operator ==(Object other) => identical(this, other) || other is ActionEventLink && runtimeType == other.runtimeType && type == other.type && eventState == other.eventState && actionState == other.actionState;
  @override int get hashCode => type.hashCode ^ eventState.hashCode ^ actionState.hashCode;
}

// --- SULAMA KONFİGÜRASYONU ---
class IrrigationConfig {
  String systemId; String name; String status; int smart; IrrigationHardware hardware; List<DailySchedule> schedules; List<ActionEventLink> eventLinks;
  IrrigationConfig({required this.systemId, required this.name, this.status = "enabled", this.smart = 0, required this.hardware, required this.schedules, required this.eventLinks});
  factory IrrigationConfig.fromJson(Map<String, dynamic> json) => IrrigationConfig(
    systemId: json['system_id'] ?? "GARDEN_01", 
    name: json['name'] ?? "Sulama Sistemi", 
    status: json['status'] ?? "enabled", 
    smart: json['smart'] ?? 0,
    hardware: IrrigationHardware.fromJson(json['hardware'] ?? {}), 
    schedules: (json['schedules'] as List? ?? []).map((e) => DailySchedule.fromJson(e)).toList(), 
    eventLinks: (json['event_links'] as List? ?? []).map((e) => ActionEventLink.fromJson(e)).toList()
  );
  Map<String, dynamic> toJson() => {
    'system_id': systemId, 
    'name': name, 
    'status': status, 
    'smart': smart,
    'hardware': hardware.toJson(), 
    'schedules': schedules.map((e) => e.toJson()).toList(), 
    'event_links': eventLinks.map((e) => e.toJson()).toList()
  };
  String toPrettyString() => const JsonEncoder.withIndent('  ').convert(toJson());
}
class IrrigationHardware {
  IrrigationMotor? motor; List<IrrigationSegment> segments;
  IrrigationHardware({this.motor, required this.segments});
  factory IrrigationHardware.fromJson(Map<String, dynamic> json) => IrrigationHardware(motor: json['motor'] != null ? IrrigationMotor.fromJson(json['motor']) : null, segments: (json['segments'] as List? ?? []).map((e) => IrrigationSegment.fromJson(e)).toList());
  Map<String, dynamic> toJson() => {if (motor != null) 'motor': motor!.toJson(), 'segments': segments.map((e) => e.toJson()).toList()};
}
class IrrigationMotor {
  int id; String name; String type; int startDelayMs;
  IrrigationMotor({required this.id, required this.name, this.type = "relay", this.startDelayMs = 2000});
  factory IrrigationMotor.fromJson(Map<String, dynamic> json) => IrrigationMotor(id: json['id'] ?? 0, name: json['name'] ?? "Pompa", type: json['type'] ?? "relay", startDelayMs: json['start_delay_ms'] ?? 2000);
  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'type': type, 'start_delay_ms': startDelayMs};
}
class IrrigationSegment {
  int id; int relayId; String name; double x; double y; bool isPlaced;
  IrrigationSegment({required this.id, required this.relayId, required this.name, this.x = 0, this.y = 0, this.isPlaced = false});
  factory IrrigationSegment.fromJson(Map<String, dynamic> json) => IrrigationSegment(id: json['id'] ?? 0, relayId: json['relay_id'] ?? 0, name: json['name'] ?? "Bölge", x: (json['x'] ?? 0).toDouble(), y: (json['y'] ?? 0).toDouble(), isPlaced: json['isPlaced'] ?? false);
  Map<String, dynamic> toJson() => {'id': id, 'relay_id': relayId, 'name': name, 'x': x, 'y': y, 'isPlaced': isPlaced};
}

// --- ÇEVRE AYDINLATMA KONFİGÜRASYONU ---
class LightingConfig {
  String systemId; String name; String status; LightingHardware hardware; List<ActionEventLink> eventLinks; Map<String, ZoneTiming> zoneTimings;
  LightingConfig({required this.systemId, required this.name, this.status = "enabled", required this.hardware, required this.eventLinks, required this.zoneTimings});
  factory LightingConfig.fromJson(Map<String, dynamic> json) {
    Map<String, dynamic> timingsJson = json['zone_timings'] ?? {};
    Map<String, ZoneTiming> timings = {};
    timingsJson.forEach((key, value) { timings[key] = ZoneTiming.fromJson(value); });
    return LightingConfig(systemId: json['system_id'] ?? "LIGHT_01", name: json['name'] ?? "Aydınlatma Sistemi", status: json['status'] ?? "enabled", hardware: LightingHardware.fromJson(json['hardware'] ?? {}), eventLinks: (json['event_links'] as List? ?? []).map((e) => ActionEventLink.fromJson(e)).toList(), zoneTimings: timings);
  }
  Map<String, dynamic> toJson() => {'system_id': systemId, 'name': name, 'status': status, 'hardware': hardware.toJson(), 'event_links': eventLinks.map((e) => e.toJson()).toList(), 'zone_timings': zoneTimings.map((key, value) => MapEntry(key, value.toJson()))};
  String toPrettyString() => const JsonEncoder.withIndent('  ').convert(toJson());
}
class ZoneTiming {
  String startTime; String endTime;
  ZoneTiming({required this.startTime, required this.endTime});
  factory ZoneTiming.fromJson(Map<String, dynamic> json) => ZoneTiming(startTime: json['start_time'] ?? "20:00", endTime: json['end_time'] ?? "02:00");
  Map<String, dynamic> toJson() => {'start_time': startTime, 'end_time': endTime};
}
class LightingHardware {
  List<LightingSegment> segments;
  LightingHardware({required this.segments});
  factory LightingHardware.fromJson(Map<String, dynamic> json) => LightingHardware(segments: (json['segments'] as List? ?? []).map((e) => LightingSegment.fromJson(e)).toList());
  Map<String, dynamic> toJson() => {'segments': segments.map((e) => e.toJson()).toList()};
}
class LightingSegment {
  int id; int relayId; String name; List<String> zones;
  LightingSegment({required this.id, required this.relayId, required this.name, required this.zones});
  factory LightingSegment.fromJson(Map<String, dynamic> json) => LightingSegment(id: json['id'] ?? 0, relayId: json['relay_id'] ?? 0, name: json['name'] ?? "Grup", zones: List<String>.from(json['zones'] ?? []));
  Map<String, dynamic> toJson() => {'id': id, 'relay_id': relayId, 'name': name, 'zones': zones};
}

class DailySchedule {
  String id; String startTime; List<String> activeDays; int overlapSeconds; List<IrrigationDuration> durations;
  DailySchedule({required this.id, required this.startTime, required this.activeDays, this.overlapSeconds = 3, required this.durations});
  factory DailySchedule.fromJson(Map<String, dynamic> json) => DailySchedule(id: json['id'] ?? DateTime.now().millisecondsSinceEpoch.toString(), startTime: json['start_time'] ?? "05:30", activeDays: List<String>.from(json['active_days'] ?? []), overlapSeconds: json['overlap_seconds'] ?? 3, durations: (json['durations'] as List? ?? []).map((e) => IrrigationDuration.fromJson(e)).toList());
  Map<String, dynamic> toJson() => {'id': id, 'start_time': startTime, 'active_days': activeDays, 'overlap_seconds': overlapSeconds, 'durations': durations.map((e) => e.toJson()).toList()};
}
class IrrigationDuration {
  int id; int segmentId; int relayId; int time;
  IrrigationDuration({required this.id, required this.segmentId, required this.relayId, required this.time});
  factory IrrigationDuration.fromJson(Map<String, dynamic> json) => IrrigationDuration(id: json['id'] ?? 0, segmentId: json['segment_id'] ?? 0, relayId: json['relay_id'] ?? 0, time: json['time'] ?? 0);
  Map<String, dynamic> toJson() => {'id': id, 'segment_id': segmentId, 'relay_id': relayId, 'time': time};
}

// --- DONANIM VE DİĞER MODELLER ---
class HardwareDevice {
  int deviceId; String deviceModel; String deviceName; List<DeviceFunction> functions; bool isAddressed;
  HardwareDevice({required this.deviceId, required this.deviceModel, required this.deviceName, required this.functions, this.isAddressed = false});
  factory HardwareDevice.fromJson(Map<String, dynamic> json) => HardwareDevice(deviceId: json['device_id'], deviceModel: json['device_model'], deviceName: json['device_name'], functions: (json['functions'] as List).map((e) => DeviceFunction.fromJson(e)).toList(), isAddressed: json['is_addressed'] ?? false);
  Map<String, dynamic> toJson() => {'device_id': deviceId, 'device_model': deviceModel, 'device_name': deviceName, 'functions': functions.map((e) => e.toJson()).toList(), 'is_addressed': isAddressed};
}
class DeviceFunction {
  int fId; String fType; int hwPin; bool isAssigned;
  DeviceFunction({required this.fId, required this.fType, required this.hwPin, this.isAssigned = false});
  factory DeviceFunction.fromJson(Map<String, dynamic> json) => DeviceFunction(fId: json['f_id'], fType: json['f_type'], hwPin: json['hw_pin'], isAssigned: json['is_assigned'] ?? false);
  Map<String, dynamic> toJson() => {'f_id': fId, 'f_type': fType, 'hw_pin': hwPin, 'is_assigned': isAssigned};
}
class SoftwareAction {
  int actionId; int channel; String actionType; String actionName; int? actionRoom; int? time; List<ActionMapping> mappedOutputs; List<ActionMapping> mappedInputs; List<ActionEventLink> eventLinks; double x; double y; bool isPlaced;
  SoftwareAction({required this.actionId, this.channel = 10, required this.actionType, required this.actionName, this.actionRoom, this.time, required this.mappedOutputs, required this.mappedInputs, required this.eventLinks, this.x = 0, this.y = 0, this.isPlaced = false});
  factory SoftwareAction.fromJson(Map<String, dynamic> json) => SoftwareAction(actionId: json['action_id'], channel: json['channel'] ?? 10, actionType: json['action_type'], actionName: json['action_name'], actionRoom: json['action_room'] ?? json['roomId'], time: json['time'], mappedOutputs: (json['mapped_outputs'] as List? ?? []).map((e) => ActionMapping.fromJson(e)).toList(), mappedInputs: (json['mapped_inputs'] as List? ?? []).map((e) => ActionMapping.fromJson(e)).toList(), eventLinks: (json['event_links'] as List? ?? []).map((e) => ActionEventLink.fromJson(e)).toList(), x: (json['x'] ?? 0).toDouble(), y: (json['y'] ?? 0).toDouble(), isPlaced: json['isPlaced'] ?? false);
  Map<String, dynamic> toJson() {
    final Set<String> seen = {};
    final uniqueLinks = eventLinks.where((link) { final key = "${link.type}-${link.eventState}-${link.actionState}"; if (seen.contains(key)) return false; seen.add(key); return true; }).toList();
    return {'action_id': actionId, 'channel': channel, 'action_type': actionType, 'action_name': actionName, 'action_room': actionRoom, if (time != null) 'time': time, 'mapped_outputs': mappedOutputs.map((e) => e.toJson()).toList(), 'mapped_inputs': mappedInputs.map((e) => e.toJson()).toList(), 'event_links': uniqueLinks.map((e) => e.toJson()).toList(), 'x': x, 'y': y, 'isPlaced': isPlaced};
  }
}
class ActionMapping {
  String type; int id; String desc; int? active;
  ActionMapping({required this.type, required this.id, required this.desc, this.active});
  factory ActionMapping.fromJson(Map<String, dynamic> json) => ActionMapping(type: json['type'], id: json['id'], desc: json['desc'], active: json['active']);
  Map<String, dynamic> toJson() => {'type': type, 'id': id, 'desc': desc, if (active != null) 'active': active};
}
class Room {
  String name; int icon; int id; double x; double y; bool isPlaced;
  Room({required this.name, required this.icon, required this.id, this.x = 0, this.y = 0, this.isPlaced = false});
  factory Room.fromJson(Map<String, dynamic> json) => Room(name: json['name'], icon: json['icon'], id: json['id'], x: (json['x'] ?? 0).toDouble(), y: (json['y'] ?? 0).toDouble(), isPlaced: json['isPlaced'] ?? false);
  Map<String, dynamic> toJson() => {'name': name, 'icon': icon, 'id': id, 'x': x, 'y': y, 'isPlaced': isPlaced};
}
