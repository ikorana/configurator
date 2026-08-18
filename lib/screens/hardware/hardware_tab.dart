import 'dart:math';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:tftp/tftp.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import '../../services/config_manager.dart';
import '../../models/smart_config_model.dart';

class HardwareTab extends StatefulWidget {
  final ConfigManager manager;
  final VoidCallback onUpdate;

  const HardwareTab({super.key, required this.manager, required this.onUpdate});

  @override
  State<HardwareTab> createState() => _HardwareTabState();
}

class _HardwareTabState extends State<HardwareTab> {
  final _nameController = TextEditingController();
  String _selectedModel = "5li_role";
  int _rrCounter = 1;

  final Map<int, bool?> _pingResults = {};

  // Ana cihazın (main_controller) sabit giriş açıklamaları: Giriş 1 = Yangın, 2 = Su Baskını, 3 = Gaz, 4 = Hareket.
  static const List<String> _mainInputLabels = ["YANGIN", "SU BASKINI", "GAZ", "HAREKET"];

  String? _getMainInputLabel(HardwareDevice dev, DeviceFunction fn) {
    if (dev.deviceModel != 'main_controller') return null;
    final inputs = dev.functions.where((f) => widget.manager.isInput(f.fType)).toList();
    final idx = inputs.indexWhere((f) => f.fId == fn.fId);
    if (idx < 0 || idx >= _mainInputLabels.length) return null;
    return _mainInputLabels[idx];
  }

  final Map<String, List<String>> _modelTemplates = {
    "5li_role": [
      "ROLE", "ROLE", "ROLE", "ROLE", "ROLE",
      "ANAHTAR", "ANAHTAR", "ANAHTAR", "ANAHTAR", "ANAHTAR"
    ],
    "3lu_role": [
      "ROLE", "ROLE", "ROLE",
      "ANAHTAR", "ANAHTAR", "ANAHTAR"
    ],
    "dimmer": [
      "pwm_output", "pwm_output", "pwm_output",
      "ANAHTAR", "ANAHTAR", "ANAHTAR"
    ],
    "rgb_kontrol": [
      "rgb_output",
      "ANAHTAR", "ANAHTAR", "ANAHTAR"
    ],
    "2li_anahtar": ["ANAHTAR", "ANAHTAR"],
    "10lu_röle": [
      "ROLE", "ROLE", "ROLE", "ROLE", "ROLE", "ROLE", "ROLE", "ROLE", "ROLE", "ROLE",
      "ANAHTAR", "ANAHTAR", "ANAHTAR", "ANAHTAR", "ANAHTAR"
    ]
  };

  void _addHardware() {
    if (_nameController.text.isEmpty) return;

    int nextDeviceId = widget.manager.config.hardwareDevices.isEmpty ? 1 :
    widget.manager.config.hardwareDevices.map((e) => e.deviceId).reduce(max) + 1;

    List<DeviceFunction> generatedFunctions = [];
    List<String>? templates = _modelTemplates[_selectedModel];

    if (templates != null) {
      int nextOutId = widget.manager.getNextOutputId();
      int nextInId = widget.manager.getNextInputId();

      for (int i = 0; i < templates.length; i++) {
        String type = templates[i];
        int fId;
        
        if (widget.manager.isOutput(type)) {
          fId = nextOutId;
          nextOutId++;
        } else {
          fId = nextInId;
          nextInId++;
        }

        generatedFunctions.add(DeviceFunction(
          fId: fId,
          fType: type,
          hwPin: i + 1,
        ));
      }
    }

    setState(() {
      widget.manager.config.hardwareDevices.add(HardwareDevice(
        deviceId: nextDeviceId,
        deviceModel: _selectedModel,
        deviceName: _nameController.text,
        functions: generatedFunctions,
      ));

      // Eğer 2li Anahtar ise otomatik TEMP_UPDATE_EVENT ekle (Kategori: Genel)
      if (_selectedModel == "2li_anahtar") {
        widget.manager.config.events.add(SmartEvent(
          type: "TEMP_UPDATE_EVENT",
          sourceDeviceId: nextDeviceId,
          category: "Genel",
        ));
      }

      _nameController.clear();
    });

    widget.onUpdate();
  }

  Future<void> _writeControllerConfig(Uint8List bytes) async {
    final ip = widget.manager.config.controllerInfo?['ip'];
    if (ip == null) return;

    try {
      final supportDir = await getApplicationSupportDirectory();
      final filePath = p.join(supportDir.path, 'config.bin');
      final file = File(filePath);

      await file.writeAsBytes(bytes);

      var client = await TFtpClient.bind("0.0.0.0", 0);
      await client.put(file.path, "config.bin", ip, 69);
      
      widget.manager.config.configBinBytes = bytes;

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Başarı: Yeni config.bin cihaza gönderildi!")),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("TFTP Yazma Hatası: $e")),
        );
      }
    }
  }

  Future<void> _resetController() async {
    final ip = widget.manager.config.controllerInfo?['ip'];
    if (ip == null) return;

    try {
      final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      final Map<String, dynamic> cmd = {
        "pck": {"type": "UN", "id": "$_rrCounter"},
        "payload": {"com": "dev_reset"}
      };
      
      socket.send(utf8.encode(jsonEncode(cmd)), InternetAddress(ip), 53250);
      _rrCounter++;

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Reset komutu gönderildi!")),
        );
      }
      socket.close();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Reset Hatası: $e")),
        );
      }
    }
  }

  Future<void> _sendIntroCommand() async {
    final ip = widget.manager.config.controllerInfo?['ip'];
    if (ip == null) return;

    try {
      final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      final String rrId = "$_rrCounter";
      final Map<String, dynamic> cmd = {
        "pck": {"type": "UN", "id": rrId},
        "payload": {"com": "intro", "type": 1}
      };
      
      socket.send(utf8.encode(jsonEncode(cmd)), InternetAddress(ip), 53250);
      _rrCounter++;

      Datagram? dg;
      int retries = 0;
      while (dg == null && retries < 50) {
        await Future.delayed(const Duration(milliseconds: 100));
        dg = socket.receive();
        retries++;
      }

      if (dg != null) {
        String responseStr = utf8.decode(dg.data);
        int lastBrace = responseStr.lastIndexOf('}');
        if (lastBrace != -1) {
          responseStr = responseStr.substring(0, lastBrace + 1);
        }
        final Map<String, dynamic> response = jsonDecode(responseStr);

        if (response.containsKey('payload')) {
          final payload = response['payload'];
          if (payload['com'] == "intro" && payload.containsKey('gear')) {
            if (mounted) {
              _showGearPopup(payload['gear'], payload['kanal'] ?? 0);
            }
          }
        }
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text("Intro Hatası: Cihazdan yanıt alınamadı!")),
          );
        }
      }
      socket.close();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Intro Hatası: $e")),
        );
      }
    }
  }

  void _showGearPopup(List gearList, int kanal) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E2E),
        title: Text("Kanal $kanal Cihaz Listesi (Gear)", style: const TextStyle(color: Colors.tealAccent)),
        content: SizedBox(
          width: 500,
          child: gearList.isEmpty 
            ? const Text("Bu kanalda cihaz bulunamadı.", style: TextStyle(color: Colors.white70))
            : ListView.builder(
                shrinkWrap: true,
                itemCount: gearList.length,
                itemBuilder: (context, index) {
                  final gear = gearList[index];
                  return Card(
                    color: const Color(0xFF2A2A40),
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: Colors.teal,
                        child: Text(gear['gr']?.toString() ?? "?", style: const TextStyle(color: Colors.white, fontSize: 12)),
                      ),
                      title: Text(gear['nm'] ?? "İsimsiz Cihaz", style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                      subtitle: Text("type: ${gear['tp']} | extended type: ${gear['ex']}", 
                        style: const TextStyle(color: Colors.white70, fontSize: 11)),
                      trailing: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text("icon: ${gear['ico']}", style: const TextStyle(color: Colors.orangeAccent, fontSize: 10)),
                          Text("room: ${gear['vr']}", style: const TextStyle(color: Colors.orangeAccent, fontSize: 10)),
                        ],
                      ),
                    ),
                  );
                },
              ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text("Kapat")),
        ],
      ),
    );
  }

  final List<String> _backupFiles = [
    "config.bin", "device.json", "gear01.bin", "gear02.bin", "gear03.bin",
    "gear04.bin", "gear10.bin", "gurup.bin", "instance.bin", "network.bin",
    "room.bin", "scene.bin", "switch.bin", "fcm.bin"
  ];

  Future<void> _fullDownload() async {
    final ip = widget.manager.config.controllerInfo?['ip'];
    if (ip == null) return;

    final statusNotifier = ValueNotifier<String>("Hazırlanıyor...");

    try {
      String? selectedPath = await FilePicker.getDirectoryPath(
        dialogTitle: "Yedeğin Kaydedileceği Konumu Seçin",
      );

      if (selectedPath == null) return;

      final folderName = "SmartQ_Backup_${ip.replaceAll('.', '_')}";
      final backupDirPath = p.join(selectedPath, folderName);
      final backupDir = Directory(backupDirPath);

      if (!await backupDir.exists()) {
        await backupDir.create(recursive: true);
      }

      if (!mounted) return;

      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          backgroundColor: const Color(0xFF1E1E2E),
          content: ValueListenableBuilder<String>(
            valueListenable: statusNotifier,
            builder: (context, status, child) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(color: Colors.tealAccent),
                  const SizedBox(height: 24),
                  const Text(
                    "Dosyalar İndiriliyor",
                    style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    status,
                    style: const TextStyle(color: Colors.white70, fontSize: 13),
                    textAlign: TextAlign.center,
                  ),
                ],
              );
            },
          ),
        ),
      );

      var client = await TFtpClient.bind("0.0.0.0", 0);
      int successCount = 0;
      List<String> failedFiles = [];

      for (String fileName in _backupFiles) {
        statusNotifier.value = "İşlenen: $fileName (${successCount + failedFiles.length}/${_backupFiles.length})";
        try {
          final localFilePath = p.join(backupDirPath, fileName);
          await client.get(localFilePath, fileName, ip, 69).timeout(
            const Duration(seconds: 3),
            onTimeout: () => throw Exception("Timeout"),
          );
          successCount++;
        } catch (e) {
          debugPrint("TFTP İndirme Hatası ($fileName): $e");
          failedFiles.add(fileName);
        }
      }

      if (mounted) Navigator.pop(context);

      if (mounted) {
        String resultMsg = "İndirme Tamamlandı. Başarılı: $successCount";
        if (failedFiles.isNotEmpty) {
          resultMsg += "\nHatalı Dosyalar: ${failedFiles.join(', ')}";
        }

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(resultMsg),
            duration: Duration(seconds: failedFiles.isNotEmpty ? 10 : 5),
            action: SnackBarAction(
              label: "KLASÖRÜ AÇ",
              onPressed: () {
                if (Platform.isMacOS) {
                  Process.run('open', [backupDirPath]);
                } else if (Platform.isWindows) {
                  Process.run('explorer.exe', [backupDirPath]);
                }
              },
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted && Navigator.canPop(context)) Navigator.pop(context);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Dizin veya Bağlantı Hatası: $e")));
      }
    } finally {
      statusNotifier.dispose();
    }
  }

  Future<void> _fullUpload() async {
    final ip = widget.manager.config.controllerInfo?['ip'];
    if (ip == null) return;

    final statusNotifier = ValueNotifier<String>("Hazırlanıyor...");

    try {
      String? selectedDirectory = await FilePicker.getDirectoryPath(
        dialogTitle: "Yedek Klasörünü Seçin",
      );

      if (selectedDirectory == null) return;

      if (!mounted) return;

      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          backgroundColor: const Color(0xFF1E1E2E),
          content: ValueListenableBuilder<String>(
            valueListenable: statusNotifier,
            builder: (context, status, child) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(color: Colors.purpleAccent),
                  const SizedBox(height: 24),
                  const Text(
                    "Dosyalar Yükleniyor",
                    style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    status,
                    style: const TextStyle(color: Colors.white70, fontSize: 13),
                    textAlign: TextAlign.center,
                  ),
                ],
              );
            },
          ),
        ),
      );

      var client = await TFtpClient.bind("0.0.0.0", 0);
      int successCount = 0;
      List<String> failedFiles = [];
      int skippedCount = 0;

      for (String fileName in _backupFiles) {
        final localFile = File(p.join(selectedDirectory, fileName));
        if (localFile.existsSync()) {
          statusNotifier.value = "Yüklenen: $fileName";
          try {
            await client.put(localFile.path, fileName, ip, 69).timeout(
              const Duration(seconds: 3),
              onTimeout: () => throw Exception("Timeout"),
            );
            successCount++;
          } catch (e) {
            debugPrint("TFTP Yükleme Hatası ($fileName): $e");
            failedFiles.add(fileName);
          }
        } else {
          debugPrint("Dosya lokalde bulunamadı, atlanıyor: $fileName");
          skippedCount++;
        }
      }

      if (mounted) Navigator.pop(context);

      if (mounted) {
        String resultMsg = "Yükleme Tamamlandı. Başarılı: $successCount";
        if (failedFiles.isNotEmpty) {
          resultMsg += "\nHatalı Dosyalar: ${failedFiles.join(', ')}";
        }
        if (skippedCount > 0) {
          resultMsg += "\nAtlanan (Bulunamayan): $skippedCount";
        }

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(resultMsg),
            duration: Duration(seconds: failedFiles.isNotEmpty ? 10 : 5),
          ),
        );
      }
    } catch (e) {
      if (mounted && Navigator.canPop(context)) Navigator.pop(context);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Klasör veya Bağlantı Hatası: $e")));
      }
    } finally {
      statusNotifier.dispose();
    }
  }

  Future<void> _identifyDevice(HardwareDevice dev) async {
    final ip = widget.manager.config.controllerInfo?['ip'];
    if (ip == null) return;

    try {
      final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      final Map<String, dynamic> cmd = {
        "pck": {"type": "UN", "id": "$_rrCounter"},
        "payload": {"com": "modbus_identfy", "id": dev.deviceId}
      };
      
      socket.send(utf8.encode(jsonEncode(cmd)), InternetAddress(ip), 53250);
      _rrCounter++;

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("${dev.deviceName} için Identfy komutu gönderildi!")),
        );
      }
      socket.close();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Identfy Hatası: $e")),
        );
      }
    }
  }

  Future<void> _pingDevice(HardwareDevice dev) async {
    final ip = widget.manager.config.controllerInfo?['ip'];
    if (ip == null) return;

    setState(() {
      _pingResults[dev.deviceId] = null;
    });

    try {
      final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      final String rrId = "$_rrCounter";
      final Map<String, dynamic> cmd = {
        "pck": {"type": "UN", "id": rrId},
        "payload": {"com": "modbus_ping", "id": dev.deviceId}
      };
      
      socket.send(utf8.encode(jsonEncode(cmd)), InternetAddress(ip), 53250);
      _rrCounter++;

      Datagram? dg;
      int retries = 0;
      while (dg == null && retries < 50) {
        await Future.delayed(const Duration(milliseconds: 100));
        dg = socket.receive();
        retries++;
      }

      if (dg != null) {
        String responseStr = utf8.decode(dg.data);
        int lastBrace = responseStr.lastIndexOf('}');
        if (lastBrace != -1) {
          responseStr = responseStr.substring(0, lastBrace + 1);
        }
        final Map<String, dynamic> response = jsonDecode(responseStr);

        if (response.containsKey('payload')) {
          final payload = response['payload'];
          if (payload['com'] == "pong" && payload['id'] == dev.deviceId) {
            setState(() {
              _pingResults[dev.deviceId] = true;
            });
            Future.delayed(const Duration(seconds: 3), () {
              if (mounted) setState(() => _pingResults.remove(dev.deviceId));
            });
          } else {
            setState(() { _pingResults[dev.deviceId] = false; });
          }
        } else {
          setState(() { _pingResults[dev.deviceId] = false; });
        }
      } else {
        setState(() {
          _pingResults[dev.deviceId] = false;
        });
      }
      socket.close();
    } catch (e) {
      setState(() {
        _pingResults[dev.deviceId] = false;
      });
    }
  }

  Future<void> _fetchConfigBin() async {
    final controller = widget.manager.config.controllerInfo;
    if (controller == null) return;

    final String ip = controller['ip'];
    try {
      final supportDir = await getApplicationSupportDirectory();
      var client = await TFtpClient.bind("0.0.0.0", 0);
      final configFile = File(p.join(supportDir.path, 'config.bin'));
      
      if (await configFile.exists()) await configFile.delete();
      await client.get(configFile.path, "config.bin", ip, 69);
      
      if (await configFile.exists()) {
        final bytes = await configFile.readAsBytes();
        setState(() {
          widget.manager.config.configBinBytes = bytes;
        });
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text("Config.bin başarıyla cihazdan okundu.")),
          );
          _showConfigDetails(); // Dosya okunduktan sonra detayları aç
        }
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Config.bin okuma hatası: $e")));
    }
  }

  void _showConfigDetails() {
    Uint8List? initialBytes = widget.manager.config.configBinBytes;
    if (initialBytes == null || initialBytes.length < 226) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Geçerli bir config.bin bulunamadı. Lütfen cihazdan tekrar okuyun.")),
      );
      return;
    }

    Uint8List workingBytes = Uint8List.fromList(initialBytes);

    String getString(Uint8List data, int start, int len) {
      if (start + len > data.length) return "";
      final sub = data.sublist(start, start + len);
      int end = sub.indexOf(0);
      return utf8.decode(end == -1 ? sub : sub.sublist(0, end)).trim();
    }

    final adminController = TextEditingController(text: getString(workingBytes, 35, 30));
    final licenseController = TextEditingController(text: getString(workingBytes, 144, 29));
    final mqttController = TextEditingController(text: getString(workingBytes, 69, 64));
    final deviceIdController = TextEditingController(text: workingBytes[1].toString());
    
    final projectNumberController = TextEditingController(text: workingBytes[140].toString());
    final binaNoController = TextEditingController(text: workingBytes[141].toString());
    final katNoController = TextEditingController(text: workingBytes[142].toString());
    final daireNoController = TextEditingController(text: workingBytes[143].toString());
    final logLevelController = TextEditingController(text: workingBytes[65].toString());

    // Bolge Tanımları (Ofset 173)
    final Map<int, String> bolgeNames = {
      1: "Batı Anadolu",
      2: "Orta Anadolu",
      3: "Güney Anadolu",
      4: "Doğu Anadolu",
    };

    void writeStringToBytes(String text, int start, int maxLen) {
      final encoded = utf8.encode(text);
      for (int i = 0; i < maxLen; i++) {
        workingBytes[start + i] = i < encoded.length ? encoded[i] : 0;
      }
    }

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setPopupState) {
          final dataMap = {
            'Open Default': workingBytes[0],
            'Mode': workingBytes[66],
            'Version': getString(workingBytes, 4, 30),
          };

          Widget buildSwitchRow(String label, int index) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(label, style: const TextStyle(color: Colors.white, fontSize: 12)),
                  Switch(
                    value: workingBytes[index] == 1,
                    activeColor: Colors.greenAccent,
                    onChanged: (val) {
                      setPopupState(() {
                        workingBytes[index] = val ? 1 : 0;
                      });
                    },
                  ),
                ],
              ),
            );
          }

          Widget buildTextRow(String label, TextEditingController controller, {bool isNumeric = false}) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: TextField(
                controller: controller,
                keyboardType: isNumeric ? TextInputType.number : TextInputType.text,
                decoration: InputDecoration(
                  labelText: label,
                  labelStyle: const TextStyle(color: Colors.orangeAccent, fontSize: 11),
                  isDense: true,
                ),
                style: const TextStyle(color: Colors.white, fontSize: 13),
              ),
            );
          }

          return AlertDialog(
            backgroundColor: const Color(0xFF1E1E2E),
            title: const Text("Merkezi Kontrolör Yapılandırması", style: TextStyle(color: Colors.blueAccent)),
            content: SizedBox(
              width: 700,
              child: SingleChildScrollView(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 5,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text("SİSTEM BİLGİLERİ", style: TextStyle(color: Colors.blueAccent, fontWeight: FontWeight.bold, fontSize: 13)),
                          const SizedBox(height: 8),
                          Table(
                            columnWidths: const {0: IntrinsicColumnWidth(), 1: FlexColumnWidth()},
                            children: dataMap.entries.map((e) => TableRow(
                              children: [
                                Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
                                  child: Text(e.key, style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.bold, fontSize: 12)),
                                ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
                                  child: Text(e.value.toString(), style: const TextStyle(color: Colors.lightGreenAccent, fontSize: 12)),
                                ),
                              ],
                            )).toList(),
                          ),
                          const Divider(height: 24, color: Colors.white24),
                          const Text("ANA PROJE BİLGİLERİ", style: TextStyle(color: Colors.orangeAccent, fontWeight: FontWeight.bold, fontSize: 13)),
                          Row(
                            children: [
                              Expanded(child: buildTextRow("Device ID", deviceIdController, isNumeric: true)),
                              const SizedBox(width: 8),
                              Expanded(child: buildTextRow("Proje No", projectNumberController, isNumeric: true)),
                            ],
                          ),
                          Row(
                            children: [
                              Expanded(child: buildTextRow("Log Level", logLevelController, isNumeric: true)),
                              const SizedBox(width: 8),
                              Expanded(child: Container()),
                            ],
                          ),
                          Row(
                            children: [
                              Expanded(child: buildTextRow("Bina", binaNoController, isNumeric: true)),
                              const SizedBox(width: 8),
                              Expanded(child: buildTextRow("Kat", katNoController, isNumeric: true)),
                              const SizedBox(width: 8),
                              Expanded(child: buildTextRow("Daire", daireNoController, isNumeric: true)),
                            ],
                          ),
                          buildTextRow("Admin", adminController),
                          buildTextRow("License", licenseController),
                          // BÖLGE SEÇİMİ (Ofset 173)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8.0),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text("Sistem Bölgesi", style: TextStyle(color: Colors.white, fontSize: 12)),
                                DropdownButton<int>(
                                  value: workingBytes[173] == 0 ? 1 : (workingBytes[173] > 4 ? 1 : workingBytes[173]),
                                  dropdownColor: const Color(0xFF1E1E2E),
                                  style: const TextStyle(color: Colors.cyanAccent, fontSize: 13),
                                  underline: Container(),
                                  items: bolgeNames.entries.map((e) => DropdownMenuItem(value: e.key, child: Text(e.value))).toList(),
                                  onChanged: (val) {
                                    setPopupState(() {
                                      workingBytes[173] = val!;
                                    });
                                  },
                                ),
                              ],
                            ),
                          ),
                          buildTextRow("MQTT Broker", mqttController),
                        ],
                      ),
                    ),
                    const SizedBox(width: 24),
                    Container(width: 1, height: 450, color: Colors.white10),
                    const SizedBox(width: 24),
                    Expanded(
                      flex: 4,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text("AYARLAR", style: TextStyle(color: Colors.orangeAccent, fontWeight: FontWeight.bold, fontSize: 13)),
                          const SizedBox(height: 8),
                          buildSwitchRow("HTTP Start", 2),
                          buildSwitchRow("Time Sync", 3),
                          buildSwitchRow("Disk Format", 34),
                          buildSwitchRow("Alarm", 67),
                          buildSwitchRow("Alarm Aktif", 68),
                          const Divider(color: Colors.white10),
                          buildSwitchRow("Kanal 1", 133),
                          buildSwitchRow("Kanal 2", 134),
                          buildSwitchRow("Kanal 3", 135),
                          buildSwitchRow("Kanal 4", 136),
                          buildSwitchRow("Mod Format", 137),
                          buildSwitchRow("Gemini AI", 138),
                          buildSwitchRow("CPU Ping System", 139),
                          const Divider(color: Colors.white10),
                          const Text("EK SİSTEMLER", style: TextStyle(color: Colors.orangeAccent, fontSize: 10, fontWeight: FontWeight.bold)),
                          buildSwitchRow("Sulama Sistemi", 174),
                          buildSwitchRow("Aydınlatma Sistemi", 175),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.all(8.0),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  alignment: WrapAlignment.end,
                  children: [
                    _buildActionButton(
                      label: "CİHAZA YAZ (PUT)",
                      color: Colors.green,
                      onPressed: () {
                        workingBytes[1] = int.tryParse(deviceIdController.text) ?? workingBytes[1];
                        workingBytes[65] = int.tryParse(logLevelController.text) ?? workingBytes[65];
                        workingBytes[140] = int.tryParse(projectNumberController.text) ?? workingBytes[140];
                        workingBytes[141] = int.tryParse(binaNoController.text) ?? workingBytes[141];
                        workingBytes[142] = int.tryParse(katNoController.text) ?? workingBytes[142];
                        workingBytes[143] = int.tryParse(daireNoController.text) ?? workingBytes[143];
                        writeStringToBytes(adminController.text, 35, 30);
                        writeStringToBytes(licenseController.text, 144, 29);
                        writeStringToBytes(mqttController.text, 69, 64);
                        Navigator.pop(context);
                        _writeControllerConfig(workingBytes);
                      },
                    ),
                    TextButton(onPressed: () => Navigator.pop(context), child: const Text("İptal", style: TextStyle(color: Colors.white70))),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showAddressDialog(HardwareDevice dev) {
    int xx = dev.deviceId;
    int yy = 0;
    int zz = 0;
    final outFunctions = dev.functions.where((f) => widget.manager.isOutput(f.fType));
    if (outFunctions.isNotEmpty) { yy = outFunctions.map((f) => f.fId).reduce(min); }
    final inFunctions = dev.functions.where((f) => widget.manager.isInput(f.fType));
    if (inFunctions.isNotEmpty) { zz = inFunctions.map((f) => f.fId).reduce(min); }
    bool isProcessing = false;
    String statusMessage = "";
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => StatefulBuilder(
        builder: (context, setPopupState) => AlertDialog(
          backgroundColor: Colors.white,
          title: const Text("DİKKAT", style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text("Ana cihaz MODBUS kanalına cihazı baglayınız. Hatta başka cihaz olmasın. Hazır olunca \"ADRESLE\" butonuna basınız", style: TextStyle(color: Colors.black, fontSize: 14)),
              const SizedBox(height: 20),
              if (isProcessing) const Center(child: CircularProgressIndicator())
              else if (statusMessage.isNotEmpty) Center(child: Text(statusMessage, style: const TextStyle(color: Colors.blue, fontWeight: FontWeight.bold))),
            ],
          ),
          actions: [
            TextButton(onPressed: isProcessing ? null : () => Navigator.pop(context), child: const Text("VAZGEÇ", style: TextStyle(color: Colors.grey))),
            // ADRES OKU BUTONU
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.blueAccent),
              onPressed: isProcessing ? null : () async {
                final controllerIp = widget.manager.config.controllerInfo?['ip'];
                if (controllerIp == null) { setPopupState(() => statusMessage = "Hata: Cihaza bağlı değilsiniz!"); return; }
                try {
                  final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
                  final Map<String, dynamic> cmd = { "pck": {"type": "UN", "id": "$_rrCounter"}, "payload": { "com": "modbus_getadr", "id": xx } };
                  socket.send(utf8.encode(jsonEncode(cmd)), InternetAddress(controllerIp), 53250);
                  _rrCounter++; socket.close();
                  if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Adres Oku komutu gönderildi.")));
                } catch (e) { setPopupState(() => statusMessage = "Hata: $e"); }
              },
              child: const Text("ADRES OKU"),
            ),
            ElevatedButton(
              onPressed: isProcessing ? null : () async {
                final controllerIp = widget.manager.config.controllerInfo?['ip'];
                if (controllerIp == null) { setPopupState(() => statusMessage = "Hata: Ana cihaza bağlı değilsiniz!"); return; }
                setPopupState(() { isProcessing = true; statusMessage = "Adresleniyor..."; });
                try {
                  final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
                  final Map<String, dynamic> cmd = { "pck": {"type": "UN", "id": "$_rrCounter"}, "payload": { "com": "modbus_adr", "id": xx, "first_out": yy, "first_input": zz } };
                  socket.send(utf8.encode(jsonEncode(cmd)), InternetAddress(controllerIp), 53250);
                  _rrCounter++;
                  Datagram? dg;
                  int retries = 0;
                  while (dg == null && retries < 100) { await Future.delayed(const Duration(milliseconds: 100)); dg = socket.receive(); retries++; }
                  if (dg != null) {
                    String responseStr = utf8.decode(dg.data);
                    int lastBrace = responseStr.lastIndexOf('}');
                    if (lastBrace != -1) { responseStr = responseStr.substring(0, lastBrace + 1); }
                    final Map<String, dynamic> response = jsonDecode(responseStr);
                    if (response.containsKey('payload')) {
                      final payload = response['payload'];
                      if (payload['com'] == "modbus_adr" && payload['id'] == xx && payload['first_out'] == yy && payload['first_input'] == zz) {
                        dev.isAddressed = true;
                        setPopupState(() { statusMessage = "Adresleme Başarılı!"; isProcessing = false; });
                        widget.onUpdate();
                        await Future.delayed(const Duration(seconds: 1));
                        if (context.mounted) Navigator.pop(context);
                      } else { setPopupState(() { statusMessage = "Hata: Yanıt uyuşmuyor!"; isProcessing = false; }); }
                    } else { setPopupState(() { statusMessage = "Hata: Geçersiz yanıt formatı!"; isProcessing = false; }); }
                  } else { setPopupState(() { statusMessage = "Hata: Cihazdan yanıt alınamadı!"; isProcessing = false; }); }
                  socket.close();
                } catch (e) { setPopupState(() { statusMessage = "Sistem Hatası: $e"; isProcessing = false; }); }
              },
              child: const Text("ADRESLE"),
            ),
          ],
        ),
      ),
    );
  }

  void _showDeviceDetails(HardwareDevice dev) {
    bool isMaster = dev.deviceModel == 'main_controller';
    // Bu cihaza bağlı eventleri bul
    List<SmartEvent> deviceEvents = widget.manager.config.events.where((e) => e.sourceDeviceId == dev.deviceId).toList();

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
      "CLOCK_UPDATE_EVENT": "Saat Yayını", "MOVEMENT_EVENT": "Hareket Algılandı",
    };

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setPopupState) => AlertDialog(
          backgroundColor: const Color(0xFF1E1E2E),
          title: Text("${dev.deviceName} Detayları", style: const TextStyle(color: Colors.blueAccent)),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (deviceEvents.isNotEmpty) ...[
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8.0),
                      child: Text("CİHAZ OLAYLARI (EVENTS)", style: TextStyle(color: Colors.orangeAccent, fontWeight: FontWeight.bold, fontSize: 12)),
                    ),
                    ...deviceEvents.map((event) {
                      bool needsRoom = !["SUNSET_EVENT", "SUNRISE_EVENT", "ALARM_STATE_EVENT", "RAIN_DETECTED_EVENT", "PERIMETER_BREACH_EVENT", "WIND_STRENGTH_EVENT", "EMERGENCY_OFF_EVENT", "DETERENT_EVENT", "HEAT_BOOST_EVENT"].contains(event.type);
                      String tr = _eventNamesTR[event.type] ?? "";
                      return Card(
                        color: Colors.white10,
                        child: ListTile(
                          leading: const Icon(Icons.bolt, color: Colors.orangeAccent, size: 20),
                          title: Text("${event.type} ($tr)", style: const TextStyle(color: Colors.white, fontSize: 11)),
                          subtitle: Text(needsRoom ? "Oda İlişkilendirme" : "Sistem Genelinde", style: const TextStyle(color: Colors.white38, fontSize: 11)),
                          trailing: needsRoom 
                            ? DropdownButton<int>(
                                value: event.roomId,
                                dropdownColor: const Color(0xFF1E1E2E),
                                style: const TextStyle(color: Colors.cyanAccent, fontSize: 13),
                                underline: Container(),
                                hint: const Text("Seç...", style: TextStyle(color: Colors.white24, fontSize: 11)),
                                items: widget.manager.rooms.map((r) => DropdownMenuItem(value: r.id, child: Text(r.name))).toList(),
                                onChanged: (val) {
                                  setState(() => event.roomId = val);
                                  setPopupState(() {});
                                  widget.onUpdate();
                                },
                              )
                            : const Icon(Icons.public, color: Colors.white24, size: 16),
                        ),
                      );
                    }),
                    const Divider(color: Colors.white10, height: 32),
                  ],
                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: dev.functions.length,
                    separatorBuilder: (context, index) => const Divider(color: Colors.white10),
                    itemBuilder: (context, index) {
                      final fn = dev.functions[index];
                      bool isOutput = widget.manager.isOutput(fn.fType);
                      bool isInput = widget.manager.isInput(fn.fType);
                      String? fixedLabel = _getMainInputLabel(dev, fn);
                      return ListTile(
                        leading: Icon(isOutput ? Icons.outbound : Icons.input, color: isOutput ? Colors.orangeAccent : Colors.greenAccent, size: 20),
                        title: fixedLabel != null
                          ? Text("GİRİŞ: $fixedLabel", style: const TextStyle(fontSize: 14, color: Colors.greenAccent, fontWeight: FontWeight.bold))
                          : (isInput
                            ? DropdownButton<String>(
                                value: ["ANAHTAR", "SWITCH", "SENSOR"].contains(fn.fType) ? fn.fType : "ANAHTAR",
                                isDense: true,
                                underline: Container(),
                                dropdownColor: const Color(0xFF252538),
                                style: const TextStyle(fontSize: 14, color: Colors.greenAccent, fontWeight: FontWeight.bold),
                                items: ["ANAHTAR", "SWITCH", "SENSOR"].map((e) => DropdownMenuItem(value: e, child: Text("GİRİŞ: $e"))).toList(),
                                onChanged: (val) { setState(() { fn.fType = val!; }); setPopupState(() {}); widget.onUpdate(); },
                              )
                            : Text(fn.fType.toUpperCase(), style: const TextStyle(fontSize: 14, color: Colors.white))),
                        subtitle: Text(fixedLabel != null ? "Sabit Giriş | ID: ${fn.fId} | Pin: ${fn.hwPin}" : "ID: ${fn.fId} | Pin: ${fn.hwPin}", style: const TextStyle(fontSize: 12, color: Colors.white70)),
                        trailing: fixedLabel != null
                          ? const Icon(Icons.lock_outline, color: Colors.white24, size: 16)
                          : (fn.isAssigned ? const Icon(Icons.lock, color: Colors.amber, size: 16) : const Icon(Icons.lock_open, color: Colors.white24, size: 16)),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.all(8.0),
              child: Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.end,
                children: [
                  if (isMaster) ...[
                    _buildActionButton(label: "intro", color: Colors.teal, onPressed: widget.manager.config.controllerInfo != null ? () { Navigator.pop(context); _sendIntroCommand(); } : null),
                    _buildActionButton(label: "Cihaz RESET", color: Colors.redAccent, onPressed: widget.manager.config.controllerInfo != null ? () { Navigator.pop(context); _resetController(); } : null),
                    _buildActionButton(label: "Sistem Ayarları", color: Colors.blue, onPressed: widget.manager.config.controllerInfo != null ? () { Navigator.pop(context); _fetchConfigBin(); } : null),
                    _buildActionButton(label: "full download", color: Colors.deepPurple, onPressed: widget.manager.config.controllerInfo != null ? _fullDownload : null),
                    _buildActionButton(label: "full upload", color: Colors.deepPurple, onPressed: widget.manager.config.controllerInfo != null ? _fullUpload : null),
                  ],
                  if (!isMaster) ...[
                    _buildActionButton(
                      label: "ADRES OKU", 
                      color: Colors.blueAccent, 
                      onPressed: widget.manager.config.controllerInfo != null ? () {
                        final ip = widget.manager.config.controllerInfo!['ip'];
                        RawDatagramSocket.bind(InternetAddress.anyIPv4, 0).then((s) {
                          s.send(utf8.encode(jsonEncode({"pck": {"type": "UN", "id": "99"}, "payload": {"com": "modbus_getadr", "id": dev.deviceId}})), InternetAddress(ip), 53250);
                          s.close();
                        });
                        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Adres Oku komutu gönderildi.")));
                      } : null
                    ),
                    _buildActionButton(label: "ADRESLLE", color: Colors.orange, onPressed: () { Navigator.pop(context); _showAddressDialog(dev); }),
                  ],
                  TextButton(onPressed: () => Navigator.pop(context), child: const Text("Kapat", style: TextStyle(color: Colors.white70))),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActionButton({required String label, required Color color, VoidCallback? onPressed}) {
    bool isEnabled = onPressed != null;
    return ElevatedButton(
      style: ElevatedButton.styleFrom(backgroundColor: isEnabled ? color : Colors.white10, foregroundColor: isEnabled ? Colors.white : Colors.white24, elevation: isEnabled ? 4 : 0, padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
      onPressed: onPressed,
      child: Text(label, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final devices = widget.manager.config.hardwareDevices;
    return Padding(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Yeni Fiziki Cihaz Modülü Ekle', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Card(
            color: const Color(0xFF252538),
            child: Padding(
              padding: const EdgeInsets.all(12.0),
              child: Row(
                children: [
                  DropdownButton<String>(
                    value: _selectedModel,
                    dropdownColor: const Color(0xFF252538),
                    items: _modelTemplates.keys.map((k) => DropdownMenuItem(value: k, child: Text(k.toUpperCase()))).toList(),
                    onChanged: (val) => setState(() => _selectedModel = val!),
                  ),
                  const SizedBox(width: 16),
                  Expanded(child: TextField(controller: _nameController, decoration: const InputDecoration(labelText: 'Modül Tanım İsmi (Örn: Salon Pano Rölesi)'))),
                  const SizedBox(width: 16),
                  ElevatedButton(onPressed: _addHardware, child: const Text('Modülü Ekle'))
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          Expanded(
            child: ListView.builder(
              itemCount: devices.length,
              itemBuilder: (context, index) {
                final dev = devices[index];
                bool isMaster = dev.deviceModel == 'main_controller';
                bool isControllerConnected = widget.manager.config.controllerInfo != null;
                bool? pingResult = _pingResults[dev.deviceId];
                return Card(
                  color: pingResult == false ? Colors.red.withOpacity(0.3) : const Color(0xFF2A2A40),
                  child: Column(
                    children: [
                      ListTile(
                        onTap: () => _showDeviceDetails(dev),
                leading: Container(
                  width: 50,
                  alignment: Alignment.center,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(isMaster ? Icons.star : Icons.dns, color: isMaster ? Colors.amber : (dev.isAddressed ? Colors.greenAccent : Colors.blueAccent), size: 20),
                      Text("ID: ${dev.deviceId}", style: const TextStyle(color: Colors.orangeAccent, fontSize: 10, fontWeight: FontWeight.bold)),
                    ],
                  ),
                ),
                title: Row(
                  children: [
                    Text(dev.deviceName, style: const TextStyle(fontWeight: FontWeight.bold)),
                            if (isMaster && widget.manager.config.controllerInfo != null) ...[
                              const SizedBox(width: 16),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(color: Colors.white12, borderRadius: BorderRadius.circular(4)),
                                child: Text("IP: ${widget.manager.config.controllerInfo!['ip']} | Lisans: ${widget.manager.config.controllerInfo!['lic']}", style: const TextStyle(fontSize: 15, color: Colors.white, fontWeight: FontWeight.bold, shadows: [Shadow(color: Colors.white, blurRadius: 2)])),
                              ),
                            ],
                            if (!isMaster && dev.isAddressed) ...[
                              const SizedBox(width: 12),
                              const Chip(label: Text("ADRESLENDİ", style: TextStyle(fontSize: 10, color: Colors.black, fontWeight: FontWeight.bold)), backgroundColor: Colors.greenAccent, padding: EdgeInsets.zero, materialTapTargetSize: MaterialTapTargetSize.shrinkWrap),
                            ],
                          ],
                        ),
                        subtitle: Text('Model: ${dev.deviceModel.toUpperCase()} | Toplam Fonksiyon/Bacak: ${dev.functions.length}'),
                        trailing: isMaster ? const Chip(label: Text('Zorunlu Ana Cihaz'), backgroundColor: Colors.black45) : IconButton(icon: const Icon(Icons.delete, color: Colors.redAccent), onPressed: () { setState(() { widget.manager.config.hardwareDevices.removeAt(index); }); widget.onUpdate(); }),
                      ),
                      if (!isMaster) 
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8.0, right: 16.0),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              ElevatedButton.icon(style: ElevatedButton.styleFrom(backgroundColor: pingResult == null ? Colors.blueGrey.withOpacity(0.7) : (pingResult ? Colors.green : Colors.red), padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 0), minimumSize: const Size(0, 30)), onPressed: isControllerConnected ? () => _pingDevice(dev) : null, icon: pingResult == null ? const Icon(Icons.sensors, size: 16) : Icon(pingResult ? Icons.check_circle : Icons.error, size: 16), label: Text(pingResult == null ? "is alive" : (pingResult ? "ALIVE" : "DEAD"), style: const TextStyle(fontSize: 12))),
                              const SizedBox(width: 8),
                              ElevatedButton.icon(style: ElevatedButton.styleFrom(backgroundColor: Colors.purple.withOpacity(0.7), padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 0), minimumSize: const Size(0, 30)), onPressed: isControllerConnected ? () => _identifyDevice(dev) : null, icon: const Icon(Icons.lightbulb_outline, size: 16), label: const Text("Identfy", style: TextStyle(fontSize: 12))),
                            ],
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          )
        ],
      ),
    );
  }
}
