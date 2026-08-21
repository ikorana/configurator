import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:tftp/tftp.dart';
import 'package:path_provider/path_provider.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import '../services/config_manager.dart';
import '../models/smart_config_model.dart';
import 'hardware/hardware_tab.dart';
import 'actions/actions_tab.dart';
import 'visualization/visualization_tab.dart';
import 'irrigation/irrigation_tab.dart';
import 'lighting/lighting_tab.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final ConfigManager _manager = ConfigManager();
  String _tftpIp = "192.168.1.80";
  int _rlCounter = 1;
  bool _showDeleteWarning = false;
  List<Map<String, String>> _helpSections = [];

  // Ana kutunun terminal kaydı "aynı IP = tek port" varsayımıyla çalışıyor
  // (TerminalManager::add, yeni port geldiğinde eskisinin üzerine yazıyor).
  // Her rl1_ komutu için ayrı/geçici bir socket açıp kapatmak bu kaydı sürekli
  // değiştirip birbirini eziyordu (örn. Cihaz Testi popup'ı açıkken ADRESLEME
  // panelinden bir istek gitmesi popup'ın kayıtlı portunu siliyordu). Bu yüzden
  // TÜM rl1_ trafiği artık ekran ömrü boyunca açık kalan TEK bir paylaşılan
  // socket üzerinden yapılıyor — telefon05'in zaten yaptığı gibi.
  RawDatagramSocket? _rlSocket;
  late final Future<void> _rlSocketReady;
  final Map<String, Completer<Map<String, dynamic>>> _pendingRl1Requests = {};
  final StreamController<Map<String, dynamic>> _rl1Broadcast = StreamController<Map<String, dynamic>>.broadcast();

  Future<void> _initRl1Socket() async {
    _rlSocket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    debugPrint("[RL1 SHARED SOCKET] local port ${_rlSocket!.port} üzerinde açıldı.");
    _rlSocket!.listen((event) {
      if (event != RawSocketEvent.read) return;
      final dg = _rlSocket!.receive();
      if (dg == null) return;
      final String rawTxt = utf8.decode(dg.data);
      // İki farklı ayraç katmanı var: '#' STM32'nin RS485 satır sonlandırıcısı,
      // '&' ise udp_server_gem'in HER UDP paketinin sonuna eklediği paket
      // sonlandırıcısı. Ana kutu RS485'ten hızlı ard arda gelen birden fazla
      // mesajı tek bir UDP paketinde birleştirip gönderebiliyor — her iki
      // ayracı da ayırıcı kabul edip HEPSİNİ işliyoruz.
      final parts = rawTxt.split(RegExp(r'[#&]')).map((s) => s.trim()).where((s) => s.isNotEmpty);
      for (final txt in parts) {
        Map<String, dynamic> decoded;
        try {
          final d = jsonDecode(txt);
          if (d is! Map<String, dynamic>) continue;
          decoded = d;
        } catch (e) {
          debugPrint("[RL1 SHARED SOCKET] parça parse hatası: $e | $txt");
          continue;
        }
        debugPrint("[RL1 SHARED SOCKET RX] <- ${dg.address.address}:${dg.port} | $txt");
        final String? com = decoded['com'] as String?;
        if (com == null) continue;
        // Bekleyen bir _sendRl1Command isteği varsa (com'a göre eşleşen) onu
        // tamamla; ayrıca test popup'ı gibi sürekli dinleyenler için de yayınla
        // (rl1_tus gibi kimsenin "cevap" olarak beklemediği mesajlar dahil).
        _pendingRl1Requests.remove(com)?.complete(decoded);
        _rl1Broadcast.add(decoded);
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _rlSocketReady = _initRl1Socket();
    _initPackageInfo();
    _loadHelpFile();
  }

  @override
  void dispose() {
    _rlSocket?.close();
    _rl1Broadcast.close();
    super.dispose();
  }

  Future<void> _loadHelpFile() async {
    try {
      final content = await rootBundle.loadString('lib/help.txt');
      final List<Map<String, String>> sections = [];
      final regExp = RegExp(r'\[(.*?)\]\n(.*?)(?=\n\[|$)', dotAll: true);
      final matches = regExp.allMatches(content);
      
      for (var match in matches) {
        sections.add({
          'title': match.group(1)?.trim() ?? "",
          'desc': match.group(2)?.trim() ?? "",
        });
      }
      
      setState(() {
        _helpSections = sections;
      });
    } catch (e) {
      debugPrint("Yardım dosyası okuma hatası: $e");
    }
  }

  void _showHelpPopup() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E2E),
        title: const Row(
          children: [
            Icon(Icons.help_outline, color: Colors.blueAccent),
            SizedBox(width: 12),
            Text("SmartQ Kullanım Kılavuzu", style: TextStyle(color: Colors.white)),
          ],
        ),
        content: SizedBox(
          width: 700,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_helpSections.isEmpty)
                  const Text("Yardım içeriği yüklenemedi.", style: TextStyle(color: Colors.white24))
                else
                  ..._helpSections.map((s) => _buildHelpSection(s['title']!, s['desc']!)),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text("ANLADIM")),
        ],
      ),
    );
  }

  Widget _buildHelpSection(String title, String description) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(color: Colors.cyanAccent, fontWeight: FontWeight.bold, fontSize: 14)),
          const SizedBox(height: 6),
          Text(description, style: const TextStyle(color: Colors.white70, fontSize: 13, height: 1.5)),
        ],
      ),
    );
  }

  Future<void> _initPackageInfo() async {
    final info = await PackageInfo.fromPlatform();
    _manager.updateAppVersion(info.version);
  }

  // Herhangi bir değişiklikte UI yenilemek için tetiklenir
  void _refreshUI({bool actionDeleted = false}) {
    setState(() {
      if (actionDeleted) _showDeleteWarning = true;
    });
  }

  void _showRoomManagementDialog() {
    List<Room> tempRooms = List<Room>.from(_manager.rooms);
    final nameController = TextEditingController();

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setPopupState) => AlertDialog(
          backgroundColor: const Color(0xFF1E1E2E),
          title: const Row(
            children: [
              Icon(Icons.room_preferences, color: Colors.cyanAccent),
              SizedBox(width: 12),
              Text("Oda Yönetimi", style: TextStyle(color: Colors.white)),
            ],
          ),
          content: SizedBox(
            width: 450,
            height: 500,
            child: Column(
              children: [
                // Yeni Oda Ekleme Alanı
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: nameController,
                        style: const TextStyle(color: Colors.white),
                        decoration: const InputDecoration(
                          labelText: "Yeni Oda Adı",
                          labelStyle: TextStyle(color: Colors.white38),
                          isDense: true,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.add_circle, color: Colors.greenAccent),
                      onPressed: () {
                        if (nameController.text.isNotEmpty) {
                          setPopupState(() {
                            // Manager üzerinden slot bazlı ekle
                            _manager.addRoom(nameController.text);
                            tempRooms = List<Room>.from(_manager.rooms);
                            nameController.clear();
                          });
                        }
                      },
                    ),
                  ],
                ),
                const Divider(color: Colors.white10, height: 32),
                // Oda Listesi
                Expanded(
                  child: ListView.builder(
                    itemCount: tempRooms.length,
                    itemBuilder: (context, index) {
                      final room = tempRooms[index];
                      return Card(
                        color: Colors.white.withOpacity(0.05),
                        child: ListTile(
                          leading: const Icon(Icons.meeting_room, color: Colors.cyanAccent, size: 20),
                          title: Text(room.name, style: const TextStyle(color: Colors.white, fontSize: 13)),
                          subtitle: Text("ID: ${room.id}", style: const TextStyle(color: Colors.white24, fontSize: 10)),
                          trailing: IconButton(
                            icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 20),
                            onPressed: () {
                              setPopupState(() {
                                _manager.removeRoom(room.id);
                                tempRooms = List<Room>.from(_manager.rooms);
                              });
                            },
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                // Vazgeçilirse tftp/diskten gelen orjinal hale dönmek için bir refresh gerekebilir
                // Ama şimdilik sadece kapatıyoruz
                Navigator.pop(context);
              },
              child: const Text("KAPAT", style: TextStyle(color: Colors.white38)),
            ),
            ElevatedButton(
              onPressed: () async {
                try {
                  // _manager içindeki slotlar zaten güncellendi (addRoom/removeRoom ile)
                  final bytes = _manager.generateRoomBin();
                  final supportDir = await getApplicationSupportDirectory();
                  final roomFile = File(p.join(supportDir.path, 'room.bin'));
                  await roomFile.writeAsBytes(bytes);
                  
                  // EĞER BAĞLIYSAK CİHAZA DA GÖNDER (TFTP)
                  final controller = _manager.config.controllerInfo;
                  String msg = "Oda bilgileri yerel olarak kaydedildi.";
                  
                  if (controller != null && controller['ip'] != null) {
                    final String ip = controller['ip'];
                    try {
                      var client = await TFtpClient.bind("0.0.0.0", 0);
                      await client.put(roomFile.path, "room.bin", ip, 69);
                      msg = "Oda bilgileri cihaza başarıyla gönderildi.";
                    } catch (tftpErr) {
                      msg = "Hata: Yerel kaydedildi ancak cihaza gönderilemedi ($tftpErr)";
                    }
                  }
                  
                  if (mounted) {
                    Navigator.pop(context);
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
                    _refreshUI();
                  }
                } catch (e) {
                  debugPrint("Oda kaydetme hatası: $e");
                }
              },
              child: const Text("KAYDET"),
            ),
          ],
        ),
      ),
    );
  }

  // RS485 "rl1_" komutları (ROLE1 ve aynı protokolü konuşacak diğer uç kartlar
  // için ortak). Bir komut gönderir, tek cevabı bekler ve payload'ını döner.
  Future<Map<String, dynamic>?> _sendRl1Command(Map<String, dynamic> payload) async {
    final ip = _manager.config.controllerInfo?['ip'];
    if (ip == null) return null;
    await _rlSocketReady;
    final socket = _rlSocket;
    if (socket == null) return null;

    final String com = payload['com'] as String;
    final completer = Completer<Map<String, dynamic>>();
    _pendingRl1Requests[com] = completer;

    final cmd = {
      "pck": {"type": "UN", "id": "$_rlCounter"},
      "payload": payload,
    };
    socket.send(utf8.encode(jsonEncode(cmd)), InternetAddress(ip), 53250);
    debugPrint("[RL1 UDP TX] local:${socket.port} -> $ip:53250 | ${jsonEncode(cmd)}");
    _rlCounter++;

    try {
      return await completer.future.timeout(const Duration(seconds: 3));
    } on TimeoutException {
      debugPrint("[RL1 UDP RX] local:${socket.port} | '$com' cevabı gelmedi (3000ms timeout)");
      _pendingRl1Requests.remove(com);
      return null;
    }
  }

  // rl1_adres / rl1_status gibi cevapsız (fire-and-forget) rl1_ komutları için.
  Future<void> _sendRl1Fire(Map<String, dynamic> payload) async {
    final ip = _manager.config.controllerInfo?['ip'];
    if (ip == null) return;
    await _rlSocketReady;
    final socket = _rlSocket;
    if (socket == null) return;

    final cmd = {
      "pck": {"type": "UN", "id": "$_rlCounter"},
      "payload": payload,
    };
    socket.send(utf8.encode(jsonEncode(cmd)), InternetAddress(ip), 53250);
    debugPrint("[RL1 UDP TX] local:${socket.port} -> $ip:53250 | ${jsonEncode(cmd)}");
    _rlCounter++;
  }

  void _showDaliPopup() {
    final idController = TextEditingController();
    final addrControllers = List.generate(5, (_) => TextEditingController());
    final tusTypeValues = List<int>.filled(5, 0); // 0 = toggle, 1 = momentary
    bool isProcessing = false;
    String statusMessage = "";
    int? currentId;
    int? frmType;
    String? fwVersion;

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setPopupState) {
          // Sağ panel (DALI adresleme) ancak soldan geçerli bir cihaz ID'si
          // okunduğunda/yazıldığında etkinleşir (254/255 ayrılmış, geçerli sayılmaz).
          final bool hasValidId = currentId != null && currentId! < 254;
          return AlertDialog(
          backgroundColor: const Color(0xFF1E1E2E),
          title: const Text("DALI", style: TextStyle(color: Colors.blueAccent)),
          content: SizedBox(
            width: 720,
            height: 480,
            child: SingleChildScrollView(
              child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // SOL PANEL: Adresleme ile ilgili işler (RS485 board ID'si)
                    Expanded(
                      flex: 4,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text("ADRESLEME", style: TextStyle(color: Colors.orangeAccent, fontWeight: FontWeight.bold, fontSize: 13)),
                          const SizedBox(height: 8),
                          const Text(
                            "RS485 hattına sadece TEK cihaz bağlı olsun.",
                            style: TextStyle(color: Colors.orangeAccent, fontSize: 11),
                          ),
                          const SizedBox(height: 12),
                          if (currentId != null) ...[
                            Text("Okunan ID: $currentId", style: const TextStyle(color: Colors.white, fontSize: 13)),
                            Text(
                              frmType == 1
                                  ? "Cihaz Tipi: 5li Röle"
                                  : frmType == 2
                                      ? "Cihaz Tipi: 5li Ek Röle"
                                      : frmType == 3
                                          ? "Cihaz Tipi: Dual Blind (2 Perde+1 Lamba)"
                                          : frmType == 4
                                              ? "Cihaz Tipi: Single Blind (1 Perde+3 Röle)"
                                              : "Cihaz Tipi: Bilinmeyen (frmtype=$frmType)",
                              style: const TextStyle(color: Colors.lightGreenAccent, fontSize: 13),
                            ),
                            if (fwVersion != null)
                              Text(
                                "Firmware: v$fwVersion",
                                style: const TextStyle(color: Colors.lightGreenAccent, fontSize: 13),
                              ),
                            const SizedBox(height: 12),
                          ],
                          TextField(
                            controller: idController,
                            keyboardType: TextInputType.number,
                            style: const TextStyle(color: Colors.white),
                            decoration: const InputDecoration(labelText: "Yeni ID (0-253)"),
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              ElevatedButton(
                                onPressed: isProcessing
                                    ? null
                                    : () async {
                                        setPopupState(() {
                                          isProcessing = true;
                                          statusMessage = "Okunuyor...";
                                        });
                                        final resp = await _sendRl1Command({"com": "rl1_get_id"});
                                        setPopupState(() {
                                          isProcessing = false;
                                          if (resp != null && resp['com'] == 'rl1_get_id') {
                                            currentId = resp['id'] as int?;
                                            frmType = resp['frmtype'] as int?;
                                            fwVersion = resp['fwver'] as String?;
                                            idController.text = currentId?.toString() ?? "";
                                            statusMessage = "ID okundu.";
                                          } else {
                                            statusMessage = "Hata: Cihazdan yanıt alınamadı!";
                                          }
                                        });
                                      },
                                child: const Text("ID OKU"),
                              ),
                              ElevatedButton(
                                onPressed: isProcessing
                                    ? null
                                    : () async {
                                        final id = int.tryParse(idController.text);
                                        if (id == null || id < 0 || id > 253) {
                                          setPopupState(() {
                                            statusMessage = "Hata: ID 0-253 aralığında olmalı!";
                                          });
                                          return;
                                        }
                                        setPopupState(() {
                                          isProcessing = true;
                                          statusMessage = "Yazılıyor...";
                                        });
                                        final resp = await _sendRl1Command({"com": "rl1_set_id", "id": id});
                                        setPopupState(() {
                                          isProcessing = false;
                                          if (resp != null && resp['com'] == 'rl1_set_id') {
                                            currentId = resp['id'] as int?;
                                            statusMessage = "ID yazıldı: $currentId";
                                          } else {
                                            statusMessage = "Hata: Cihazdan yanıt alınamadı!";
                                          }
                                        });
                                      },
                                child: const Text("ID YAZ"),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 20),
                    Container(width: 1, height: 300, color: Colors.white10),
                    const SizedBox(width: 20),
                    // SAĞ PANEL: DALI adresleme (rl1_adres) + kanal durumu (rl1_status).
                    // Geçerli bir cihaz ID'si okunmadan/yazılmadan read-only.
                    Expanded(
                      flex: 6,
                      child: AbsorbPointer(
                        absorbing: !hasValidId,
                        child: Opacity(
                          opacity: hasValidId ? 1.0 : 0.4,
                          child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text("DALI ADRESLEME", style: TextStyle(color: Colors.orangeAccent, fontWeight: FontWeight.bold, fontSize: 13)),
                          if (!hasValidId) ...[
                            const SizedBox(height: 4),
                            const Text(
                              "Önce solda geçerli bir cihaz ID'si okuyun/yazın.",
                              style: TextStyle(color: Colors.white38, fontSize: 11),
                            ),
                          ],
                          const SizedBox(height: 8),
                          if (frmType == 2) ...[
                            const Text(
                              "Bu kart bir 5li Ek Röle (frmtype=2) — DALI protokolü konuşmuyor.\n"
                              "Röle/tuş numaralandırması (fout/fin) kurulum sırasında atanıyor, "
                              "bu ekrandan değiştirilemez.",
                              style: TextStyle(color: Colors.white38, fontSize: 11),
                            ),
                          ] else if (frmType == 3) ...[
                            const Text(
                              "Bu kart bir Dual Blind (frmtype=3, 2 Perde + 1 Lamba). Adres yazma eski "
                              "protokolle (adres/status, rl1_ önekli değil), okuma rl1_get_adres iledir.",
                              style: TextStyle(color: Colors.white38, fontSize: 11),
                            ),
                            const SizedBox(height: 10),
                            ...List.generate(3, (i) {
                              final dev = i + 1;
                              final isLamp = dev == 3;
                              final label = dev == 1 ? "Perde 1" : dev == 2 ? "Perde 2" : "Lamba";
                              return Padding(
                                padding: const EdgeInsets.symmetric(vertical: 4),
                                child: Row(
                                  children: [
                                    SizedBox(width: 56, child: Text(label, style: const TextStyle(color: Colors.white, fontSize: 12))),
                                    SizedBox(
                                      width: 52,
                                      child: TextField(
                                        controller: addrControllers[i],
                                        keyboardType: TextInputType.number,
                                        style: const TextStyle(color: Colors.white, fontSize: 12),
                                        decoration: const InputDecoration(labelText: "Adr", isDense: true),
                                      ),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.save, size: 16, color: Colors.greenAccent),
                                      tooltip: "Adresle",
                                      onPressed: () async {
                                        final adr = int.tryParse(addrControllers[i].text);
                                        if (adr == null || adr < 0 || adr > 63) {
                                          setPopupState(() => statusMessage = "Hata: Adres 0-63 aralığında olmalı!");
                                          return;
                                        }
                                        await _sendRl1Fire({"com": "rl1_adres", "dev": dev, "adr": adr});
                                        setPopupState(() => statusMessage = "$label adresi $adr olarak gönderildi.");
                                      },
                                    ),
                                    PopupMenuButton<String>(
                                      icon: const Icon(Icons.more_vert, size: 16, color: Colors.white70),
                                      tooltip: "İşlemler",
                                      color: const Color(0xFF252538),
                                      onSelected: (value) async {
                                        switch (value) {
                                          case 'sil':
                                            await _sendRl1Fire({"com": "rl1_adres", "dev": dev, "adr": 255});
                                            setPopupState(() => statusMessage = "$label adresi silindi.");
                                            break;
                                          case 'ac':
                                            await _sendRl1Fire({"com": "rl1_status", "dev": dev, "durum": 0});
                                            setPopupState(() => statusMessage = "$label açıldı.");
                                            break;
                                          case 'kapat':
                                            await _sendRl1Fire({"com": "rl1_status", "dev": dev, "durum": 1});
                                            setPopupState(() => statusMessage = "$label kapatıldı.");
                                            break;
                                          case 'toggle':
                                            await _sendRl1Fire({"com": "rl1_status", "dev": dev, "durum": 2});
                                            setPopupState(() => statusMessage = "$label toggle edildi.");
                                            break;
                                          case 'reset_params':
                                            setPopupState(() => statusMessage = "$label parametreleri sıfırlanıyor...");
                                            final resp = await _sendRl1Command({"com": "rl1_reset_params", "dev": dev});
                                            setPopupState(() {
                                              statusMessage = (resp != null && resp['ok'] == 1)
                                                  ? "$label parametreleri fabrika ayarına döndürüldü."
                                                  : "Hata: $label parametreleri sıfırlanamadı!";
                                            });
                                            break;
                                        }
                                      },
                                      itemBuilder: (context) => [
                                        const PopupMenuItem(
                                          value: 'sil',
                                          child: Row(children: [
                                            Icon(Icons.delete_outline, size: 16, color: Colors.redAccent),
                                            SizedBox(width: 8),
                                            Text("Adresi Sil", style: TextStyle(fontSize: 12)),
                                          ]),
                                        ),
                                        PopupMenuItem(
                                          value: 'ac',
                                          child: Row(children: [
                                            const Icon(Icons.play_arrow, size: 16, color: Colors.amber),
                                            const SizedBox(width: 8),
                                            Text(isLamp ? "Aç" : "Aç (Perde)", style: const TextStyle(fontSize: 12)),
                                          ]),
                                        ),
                                        PopupMenuItem(
                                          value: 'kapat',
                                          child: Row(children: [
                                            const Icon(Icons.stop, size: 16, color: Colors.white54),
                                            const SizedBox(width: 8),
                                            Text(isLamp ? "Kapat" : "Kapat (Perde)", style: const TextStyle(fontSize: 12)),
                                          ]),
                                        ),
                                        if (isLamp)
                                          const PopupMenuItem(
                                            value: 'toggle',
                                            child: Row(children: [
                                              Icon(Icons.swap_horiz, size: 16, color: Colors.cyanAccent),
                                              SizedBox(width: 8),
                                              Text("Toggle", style: TextStyle(fontSize: 12)),
                                            ]),
                                          ),
                                        const PopupMenuDivider(),
                                        const PopupMenuItem(
                                          value: 'reset_params',
                                          child: Row(children: [
                                            Icon(Icons.restore, size: 16, color: Colors.orangeAccent),
                                            SizedBox(width: 8),
                                            Text("Parametreleri Sıfırla", style: TextStyle(fontSize: 12)),
                                          ]),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              );
                            }),
                            const SizedBox(height: 8),
                            SizedBox(
                              height: 26,
                              child: ElevatedButton(
                                style: ElevatedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10)),
                                onPressed: isProcessing
                                    ? null
                                    : () async {
                                        setPopupState(() {
                                          isProcessing = true;
                                          statusMessage = "Adresler okunuyor...";
                                        });
                                        final adrResp = await _sendRl1Command({"com": "rl1_get_adres"});
                                        setPopupState(() {
                                          isProcessing = false;
                                          if (adrResp != null && adrResp['com'] == 'rl1_get_adres' && adrResp['adr'] is List) {
                                            final adrList = adrResp['adr'] as List;
                                            for (int i = 0; i < 3 && i < adrList.length; i++) {
                                              final v = adrList[i] as int?;
                                              addrControllers[i].text = (v == null || v == 255) ? "" : v.toString();
                                            }
                                            statusMessage = "Adresler okundu.";
                                          } else {
                                            statusMessage = "Hata: Cihazdan yanıt alınamadı!";
                                          }
                                        });
                                      },
                                child: const Text("OKU", style: TextStyle(fontSize: 11)),
                              ),
                            ),
                          ] else if (frmType == 4) ...[
                            const Text(
                              "Bu kart bir Single Blind (frmtype=4, 1 Perde + 3 Röle). Adres yazma eski "
                              "protokolle (adres/status, rl1_ önekli değil), okuma rl1_get_adres iledir.",
                              style: TextStyle(color: Colors.white38, fontSize: 11),
                            ),
                            const SizedBox(height: 10),
                            ...List.generate(4, (i) {
                              final dev = i + 1;
                              final isRelay = dev != 1;
                              final label = dev == 1 ? "Perde" : "Röle ${dev - 1}";
                              return Padding(
                                padding: const EdgeInsets.symmetric(vertical: 4),
                                child: Row(
                                  children: [
                                    SizedBox(width: 56, child: Text(label, style: const TextStyle(color: Colors.white, fontSize: 12))),
                                    SizedBox(
                                      width: 52,
                                      child: TextField(
                                        controller: addrControllers[i],
                                        keyboardType: TextInputType.number,
                                        style: const TextStyle(color: Colors.white, fontSize: 12),
                                        decoration: const InputDecoration(labelText: "Adr", isDense: true),
                                      ),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.save, size: 16, color: Colors.greenAccent),
                                      tooltip: "Adresle",
                                      onPressed: () async {
                                        final adr = int.tryParse(addrControllers[i].text);
                                        if (adr == null || adr < 0 || adr > 63) {
                                          setPopupState(() => statusMessage = "Hata: Adres 0-63 aralığında olmalı!");
                                          return;
                                        }
                                        await _sendRl1Fire({"com": "rl1_adres", "dev": dev, "adr": adr});
                                        setPopupState(() => statusMessage = "$label adresi $adr olarak gönderildi.");
                                      },
                                    ),
                                    PopupMenuButton<String>(
                                      icon: const Icon(Icons.more_vert, size: 16, color: Colors.white70),
                                      tooltip: "İşlemler",
                                      color: const Color(0xFF252538),
                                      onSelected: (value) async {
                                        switch (value) {
                                          case 'sil':
                                            await _sendRl1Fire({"com": "rl1_adres", "dev": dev, "adr": 255});
                                            setPopupState(() => statusMessage = "$label adresi silindi.");
                                            break;
                                          case 'ac':
                                            await _sendRl1Fire({"com": "rl1_status", "dev": dev, "durum": 0});
                                            setPopupState(() => statusMessage = "$label açıldı.");
                                            break;
                                          case 'kapat':
                                            await _sendRl1Fire({"com": "rl1_status", "dev": dev, "durum": 1});
                                            setPopupState(() => statusMessage = "$label kapatıldı.");
                                            break;
                                          case 'toggle':
                                            await _sendRl1Fire({"com": "rl1_status", "dev": dev, "durum": 2});
                                            setPopupState(() => statusMessage = "$label toggle edildi.");
                                            break;
                                          case 'reset_params':
                                            setPopupState(() => statusMessage = "$label parametreleri sıfırlanıyor...");
                                            final resp = await _sendRl1Command({"com": "rl1_reset_params", "dev": dev});
                                            setPopupState(() {
                                              statusMessage = (resp != null && resp['ok'] == 1)
                                                  ? "$label parametreleri fabrika ayarına döndürüldü."
                                                  : "Hata: $label parametreleri sıfırlanamadı!";
                                            });
                                            break;
                                        }
                                      },
                                      itemBuilder: (context) => [
                                        const PopupMenuItem(
                                          value: 'sil',
                                          child: Row(children: [
                                            Icon(Icons.delete_outline, size: 16, color: Colors.redAccent),
                                            SizedBox(width: 8),
                                            Text("Adresi Sil", style: TextStyle(fontSize: 12)),
                                          ]),
                                        ),
                                        PopupMenuItem(
                                          value: 'ac',
                                          child: Row(children: [
                                            const Icon(Icons.play_arrow, size: 16, color: Colors.amber),
                                            const SizedBox(width: 8),
                                            Text(isRelay ? "Aç" : "Aç (Perde)", style: const TextStyle(fontSize: 12)),
                                          ]),
                                        ),
                                        PopupMenuItem(
                                          value: 'kapat',
                                          child: Row(children: [
                                            const Icon(Icons.stop, size: 16, color: Colors.white54),
                                            const SizedBox(width: 8),
                                            Text(isRelay ? "Kapat" : "Kapat (Perde)", style: const TextStyle(fontSize: 12)),
                                          ]),
                                        ),
                                        if (isRelay)
                                          const PopupMenuItem(
                                            value: 'toggle',
                                            child: Row(children: [
                                              Icon(Icons.swap_horiz, size: 16, color: Colors.cyanAccent),
                                              SizedBox(width: 8),
                                              Text("Toggle", style: TextStyle(fontSize: 12)),
                                            ]),
                                          ),
                                        const PopupMenuDivider(),
                                        const PopupMenuItem(
                                          value: 'reset_params',
                                          child: Row(children: [
                                            Icon(Icons.restore, size: 16, color: Colors.orangeAccent),
                                            SizedBox(width: 8),
                                            Text("Parametreleri Sıfırla", style: TextStyle(fontSize: 12)),
                                          ]),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              );
                            }),
                            const SizedBox(height: 8),
                            SizedBox(
                              height: 26,
                              child: ElevatedButton(
                                style: ElevatedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10)),
                                onPressed: isProcessing
                                    ? null
                                    : () async {
                                        setPopupState(() {
                                          isProcessing = true;
                                          statusMessage = "Adresler okunuyor...";
                                        });
                                        final adrResp = await _sendRl1Command({"com": "rl1_get_adres"});
                                        setPopupState(() {
                                          isProcessing = false;
                                          if (adrResp != null && adrResp['com'] == 'rl1_get_adres' && adrResp['adr'] is List) {
                                            final adrList = adrResp['adr'] as List;
                                            for (int i = 0; i < 4 && i < adrList.length; i++) {
                                              final v = adrList[i] as int?;
                                              addrControllers[i].text = (v == null || v == 255) ? "" : v.toString();
                                            }
                                            statusMessage = "Adresler okundu.";
                                          } else {
                                            statusMessage = "Hata: Cihazdan yanıt alınamadı!";
                                          }
                                        });
                                      },
                                child: const Text("OKU", style: TextStyle(fontSize: 11)),
                              ),
                            ),
                          ] else ...[
                          // Aşağıdaki 5 kanal listesi frmtype==1 (ROLE1/5li röle) içindir.
                          ...List.generate(5, (i) {
                            final dev = i + 1;
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Row(
                                children: [
                                  SizedBox(width: 56, child: Text("Lamba $dev", style: const TextStyle(color: Colors.white, fontSize: 12))),
                                  SizedBox(
                                    width: 52,
                                    child: TextField(
                                      controller: addrControllers[i],
                                      keyboardType: TextInputType.number,
                                      style: const TextStyle(color: Colors.white, fontSize: 12),
                                      decoration: const InputDecoration(labelText: "Adr", isDense: true),
                                    ),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.save, size: 16, color: Colors.greenAccent),
                                    tooltip: "Adresle",
                                    onPressed: () async {
                                      final adr = int.tryParse(addrControllers[i].text);
                                      if (adr == null || adr < 0 || adr > 63) {
                                        setPopupState(() => statusMessage = "Hata: Adres 0-63 aralığında olmalı!");
                                        return;
                                      }
                                      await _sendRl1Fire({"com": "rl1_adres", "dev": dev, "adr": adr});
                                      setPopupState(() => statusMessage = "Lamba $dev adresi $adr olarak gönderildi.");
                                    },
                                  ),
                                  PopupMenuButton<String>(
                                    icon: const Icon(Icons.more_vert, size: 16, color: Colors.white70),
                                    tooltip: "İşlemler",
                                    color: const Color(0xFF252538),
                                    onSelected: (value) async {
                                      switch (value) {
                                        case 'sil':
                                          await _sendRl1Fire({"com": "rl1_adres", "dev": dev, "adr": 255});
                                          setPopupState(() => statusMessage = "Lamba $dev adresi silindi.");
                                          break;
                                        case 'kapat':
                                          await _sendRl1Fire({"com": "rl1_status", "dev": dev, "durum": 0});
                                          setPopupState(() => statusMessage = "Lamba $dev kapatıldı.");
                                          break;
                                        case 'ac':
                                          await _sendRl1Fire({"com": "rl1_status", "dev": dev, "durum": 1});
                                          setPopupState(() => statusMessage = "Lamba $dev açıldı.");
                                          break;
                                        case 'toggle':
                                          await _sendRl1Fire({"com": "rl1_status", "dev": dev, "durum": 2});
                                          setPopupState(() => statusMessage = "Lamba $dev toggle edildi.");
                                          break;
                                        case 'reset_params':
                                          final confirm = await showDialog<bool>(
                                            context: context,
                                            builder: (ctx) => AlertDialog(
                                              backgroundColor: const Color(0xFF252538),
                                              title: const Text("Parametreleri Sıfırla", style: TextStyle(color: Colors.white)),
                                              content: Text(
                                                "Lamba $dev için grup üyeliği, min/max seviye, fade/efade ve PHM değerleri "
                                                "fabrika ayarına döndürülecek. Adres ve tuş tipi etkilenmeyecek.\n\n"
                                                "Eski firmware ile flaşlanmış kartlarda EEPROM'da kalan çöp veriyi "
                                                "(get_detail/get_gurup'un yanıtsız kalmasına neden olan) temizlemek içindir.",
                                                style: const TextStyle(color: Colors.white70, fontSize: 12),
                                              ),
                                              actions: [
                                                TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text("Vazgeç")),
                                                TextButton(
                                                  onPressed: () => Navigator.pop(ctx, true),
                                                  child: const Text("Sıfırla", style: TextStyle(color: Colors.redAccent)),
                                                ),
                                              ],
                                            ),
                                          );
                                          if (confirm == true) {
                                            setPopupState(() => statusMessage = "Lamba $dev parametreleri sıfırlanıyor...");
                                            final resp = await _sendRl1Command({"com": "rl1_reset_params", "dev": dev});
                                            setPopupState(() {
                                              statusMessage = (resp != null && resp['ok'] == 1)
                                                  ? "Lamba $dev parametreleri fabrika ayarına döndürüldü."
                                                  : "Hata: Lamba $dev parametreleri sıfırlanamadı!";
                                            });
                                          }
                                          break;
                                      }
                                    },
                                    itemBuilder: (context) => const [
                                      PopupMenuItem(
                                        value: 'sil',
                                        child: Row(children: [
                                          Icon(Icons.delete_outline, size: 16, color: Colors.redAccent),
                                          SizedBox(width: 8),
                                          Text("Adresi Sil", style: TextStyle(fontSize: 12)),
                                        ]),
                                      ),
                                      PopupMenuItem(
                                        value: 'kapat',
                                        child: Row(children: [
                                          Icon(Icons.power_settings_new, size: 16, color: Colors.white54),
                                          SizedBox(width: 8),
                                          Text("Kapat", style: TextStyle(fontSize: 12)),
                                        ]),
                                      ),
                                      PopupMenuItem(
                                        value: 'ac',
                                        child: Row(children: [
                                          Icon(Icons.lightbulb, size: 16, color: Colors.amber),
                                          SizedBox(width: 8),
                                          Text("Aç", style: TextStyle(fontSize: 12)),
                                        ]),
                                      ),
                                      PopupMenuItem(
                                        value: 'toggle',
                                        child: Row(children: [
                                          Icon(Icons.swap_horiz, size: 16, color: Colors.cyanAccent),
                                          SizedBox(width: 8),
                                          Text("Toggle", style: TextStyle(fontSize: 12)),
                                        ]),
                                      ),
                                      PopupMenuDivider(),
                                      PopupMenuItem(
                                        value: 'reset_params',
                                        child: Row(children: [
                                          Icon(Icons.restore, size: 16, color: Colors.orangeAccent),
                                          SizedBox(width: 8),
                                          Text("Parametreleri Sıfırla", style: TextStyle(fontSize: 12)),
                                        ]),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(width: 10),
                                  const Text("Tuş:", style: TextStyle(color: Colors.white54, fontSize: 11)),
                                  const SizedBox(width: 4),
                                  DropdownButton<int>(
                                    value: tusTypeValues[i],
                                    isDense: true,
                                    underline: Container(),
                                    dropdownColor: const Color(0xFF252538),
                                    style: const TextStyle(color: Colors.lightGreenAccent, fontSize: 11),
                                    items: const [
                                      DropdownMenuItem(value: 0, child: Text("Toggle")),
                                      DropdownMenuItem(value: 1, child: Text("Momentary")),
                                    ],
                                    onChanged: (val) {
                                      if (val != null) setPopupState(() => tusTypeValues[i] = val);
                                    },
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.send, size: 14, color: Colors.greenAccent),
                                    tooltip: "Tuş Tipini Gönder",
                                    onPressed: () async {
                                      await _sendRl1Fire({"com": "rl1_set_tustype", "dev": dev, "type": tusTypeValues[i]});
                                      setPopupState(() => statusMessage = "Lamba $dev tuş tipi gönderildi.");
                                    },
                                  ),
                                ],
                              ),
                            );
                          }),
                          const SizedBox(height: 8),
                          SizedBox(
                            height: 26,
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10)),
                              onPressed: isProcessing
                                  ? null
                                  : () async {
                                      setPopupState(() {
                                        isProcessing = true;
                                        statusMessage = "Adresler okunuyor...";
                                      });
                                      final adrResp = await _sendRl1Command({"com": "rl1_get_adres"});
                                      bool adrOk = false;
                                      setPopupState(() {
                                        if (adrResp != null && adrResp['com'] == 'rl1_get_adres' && adrResp['adr'] is List) {
                                          final adrList = adrResp['adr'] as List;
                                          for (int i = 0; i < 5 && i < adrList.length; i++) {
                                            final v = adrList[i] as int?;
                                            addrControllers[i].text = (v == null || v == 255) ? "" : v.toString();
                                          }
                                          adrOk = true;
                                        }
                                      });

                                      final typeResp = await _sendRl1Command({"com": "rl1_get_tustype"});
                                      setPopupState(() {
                                        isProcessing = false;
                                        bool typeOk = false;
                                        if (typeResp != null && typeResp['com'] == 'rl1_get_tustype' && typeResp['type'] is List) {
                                          final typeList = typeResp['type'] as List;
                                          for (int i = 0; i < 5 && i < typeList.length; i++) {
                                            final v = typeList[i] as int?;
                                            tusTypeValues[i] = (v == 1) ? 1 : 0;
                                          }
                                          typeOk = true;
                                        }
                                        statusMessage = (adrOk && typeOk)
                                            ? "Adresler ve tuş tipleri okundu."
                                            : "Hata: Cihazdan yanıt alınamadı!";
                                      });
                                    },
                              child: const Text("OKU", style: TextStyle(fontSize: 11)),
                            ),
                          ),
                          ],
                        ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (isProcessing)
                  const Center(child: CircularProgressIndicator())
                else if (statusMessage.isNotEmpty)
                  Text(statusMessage, style: const TextStyle(color: Colors.cyanAccent, fontSize: 12)),
              ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text("Kapat"),
            ),
          ],
          );
        },
      ),
    );
  }

  void _showJsonPopup() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E2E),
        title: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text("Canlı Konfigürasyon", style: TextStyle(color: Colors.orangeAccent)),
            IconButton(
              icon: const Icon(Icons.copy, color: Colors.white70),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: _manager.config.toPrettyString()));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text("JSON kopyalandı!")),
                );
              },
            ),
          ],
        ),
        content: SizedBox(
          width: MediaQuery.of(context).size.width * 0.7,
          height: MediaQuery.of(context).size.height * 0.7,
          child: SingleChildScrollView(
            child: SelectableText(
              _manager.config.toPrettyString(),
              style: const TextStyle(fontFamily: 'Courier', fontSize: 13, color: Colors.lightGreenAccent),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text("Kapat"),
          ),
        ],
      ),
    );
  }

  Future<void> _loadJsonFromFile() async {
    try {
      final String? directoryPath = await FilePicker.getDirectoryPath(
        dialogTitle: 'Konfigürasyon Klasörünü Seçin',
      );

      if (directoryPath != null) {
        // 1. device.json Oku
        final deviceFile = File(p.join(directoryPath, 'device.json'));
        if (await deviceFile.exists()) {
          final content = await deviceFile.readAsString();
          _processJson(content);
        }

        // 2. room.bin Oku
        final roomFile = File(p.join(directoryPath, 'room.bin'));
        if (await roomFile.exists()) {
          final roomBytes = await roomFile.readAsBytes();
          _manager.updateRoomsFromBin(roomBytes);
        }

        // 3. irrigation.json Oku
        final irrFile = File(p.join(directoryPath, 'irrigation.json'));
        if (await irrFile.exists()) {
          final irrContent = await irrFile.readAsString();
          _manager.loadIrrigationFromJson(irrContent);
        }

        // 4. lighting.json Oku
        final lightFile = File(p.join(directoryPath, 'lighting.json'));
        if (await lightFile.exists()) {
          final lightContent = await lightFile.readAsString();
          _manager.loadLightingFromJson(lightContent);
        }

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text("Tüm proje dosyaları başarıyla yüklendi.")),
          );
          _refreshUI();
        }
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Yükleme Hatası: $e")));
    }
  }

  Future<void> _saveJsonToFile() async {
    try {
      final String? directoryPath = await FilePicker.getDirectoryPath(
        dialogTitle: 'Kaydedilecek Klasörü Seçin',
      );

      if (directoryPath != null) {
        // 1. device.json Yaz
        final deviceFile = File(p.join(directoryPath, 'device.json'));
        await deviceFile.writeAsString(_manager.config.toPrettyString());

        // 2. room.bin Yaz
        final roomFile = File(p.join(directoryPath, 'room.bin'));
        final roomBytes = _manager.generateRoomBin();
        await roomFile.writeAsBytes(roomBytes);

        // 3. irrigation.json Yaz
        final irrFile = File(p.join(directoryPath, 'irrigation.json'));
        await irrFile.writeAsString(_manager.irrigationConfig.toPrettyString());

        // 4. lighting.json Yaz
        final lightFile = File(p.join(directoryPath, 'lighting.json'));
        await lightFile.writeAsString(_manager.lightingConfig.toPrettyString());

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text("Proje klasörüne kaydedildi: $directoryPath")),
          );
        }
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Kayıt Hatası: $e")));
    }
  }

  void _processJson(String content) {
    bool success = _manager.loadFromJsonString(content);
    if (success) {
      _refreshUI();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Konfigürasyon başarıyla yüklendi!")),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Hata: Geçersiz JSON dosyası!")),
      );
    }
  }

  void _showTftpDialog() {
    final controllerIp = _manager.config.controllerInfo?['ip'];
    if (controllerIp == null) return;

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E2E),
        title: const Text("TFTP Transfer", style: TextStyle(color: Colors.blueAccent)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text("Bağlı Cihaz: $controllerIp", style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            const Text(
              "Dosya adı: device.json",
              style: TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text("İptal"),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(context);
              _receiveFromTftp(controllerIp);
            },
            child: const Text("Cihazdan Oku (Get)"),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(context);
              _sendToTftp(controllerIp);
            },
            child: const Text("Cihaza Yaz (Put)"),
          ),
        ],
      ),
    );
  }

  Future<void> _sendToTftp(String ip) async {
    try {
      final supportDir = await getApplicationSupportDirectory();
      var client = await TFtpClient.bind("0.0.0.0", 0);

      // 1. device.json Gönder
      final deviceFile = File(p.join(supportDir.path, 'device.json'));
      await deviceFile.writeAsString(_manager.config.toPrettyString());
      await client.put(deviceFile.path, "device.json", ip, 69);

      // 2. irrigation.json Gönder
      final irrigationFile = File(p.join(supportDir.path, 'irrigation.json'));
      await irrigationFile.writeAsString(_manager.irrigationConfig.toPrettyString());
      await client.put(irrigationFile.path, "irrigation.json", ip, 69);

      // 3. lighting.json Gönder
      final lightingFile = File(p.join(supportDir.path, 'lighting.json'));
      await lightingFile.writeAsString(_manager.lightingConfig.toPrettyString());
      await client.put(lightingFile.path, "lighting.json", ip, 69);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("TFTP: Konfigürasyon dosyaları başarıyla gönderildi!")),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("TFTP Gönderim Hatası: $e")),
        );
      }
    }
  }

  Future<void> _receiveFromTftp(String ip) async {
    try {
      final supportDir = await getApplicationSupportDirectory();
      var client = await TFtpClient.bind("0.0.0.0", 0);

      // 1. device.json Oku
      final deviceFile = File(p.join(supportDir.path, 'received_device.json'));
      if (await deviceFile.exists()) await deviceFile.delete();
      await client.get(deviceFile.path, "device.json", ip, 69);
      if (await deviceFile.exists()) {
        final content = await deviceFile.readAsString();
        _processJson(content);
      }

      // 2. room.bin Oku
      final roomFile = File(p.join(supportDir.path, 'room.bin'));
      if (await roomFile.exists()) await roomFile.delete();
      await client.get(roomFile.path, "room.bin", ip, 69);
      if (await roomFile.exists()) {
        final roomBytes = await roomFile.readAsBytes();
        _manager.updateRoomsFromBin(roomBytes);
      }

      // 3. irrigation.json Oku
      final irrigationFile = File(p.join(supportDir.path, 'irrigation.json'));
      if (await irrigationFile.exists()) await irrigationFile.delete();
      await client.get(irrigationFile.path, "irrigation.json", ip, 69);
      if (await irrigationFile.exists()) {
        final irrContent = await irrigationFile.readAsString();
        _manager.loadIrrigationFromJson(irrContent);
      }

      // 4. lighting.json Oku
      final lightingFile = File(p.join(supportDir.path, 'lighting.json'));
      if (await lightingFile.exists()) await lightingFile.delete();
      await client.get(lightingFile.path, "lighting.json", ip, 69);
      if (await lightingFile.exists()) {
        final lightContent = await lightingFile.readAsString();
        _manager.loadLightingFromJson(lightContent);
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("TFTP: Tüm dosyalar başarıyla okundu (JSON, Config, Room, Irrigation)")),
        );
        _refreshUI();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("TFTP Okuma Hatası: $e")),
        );
      }
    }
  }

  void _showSummaryPopup() {
    int deviceCount = _manager.config.hardwareDevices.length;
    int actionCount = _manager.config.actions.length;
    
    // Hatalı aksiyonları say
    int brokenActionCount = 0;
    for (var action in _manager.config.actions) {
      if (!_manager.isActionHardwareValid(action)) brokenActionCount++;
    }

    // Hatalı Sulama kontrolü
    int brokenIrrigationCount = 0;
    if (!_manager.isIrrigationHardwareValid()) brokenIrrigationCount = 1; // Basit sayım veya detaylandırılabilir

    // Hatalı Aydınlatma kontrolü
    int brokenLightingCount = 0;
    for (var seg in _manager.lightingConfig.hardware.segments) {
      bool exists = false;
      for (var dev in _manager.config.hardwareDevices) {
        if (dev.functions.any((f) => f.fId == seg.relayId)) { exists = true; break; }
      }
      if (!exists) brokenLightingCount++;
    }

    int totalInputs = 0;
    int totalOutputs = 0;
    int usedInputsCount = 0;
    int usedOutputsCount = 0;

    // Tüm atanan ID'leri topla (Aksiyonlar + Sulama + Aydınlatma)
    Set<int> assignedIds = {};
    
    // 1. Aksiyonlar
    for (var a in _manager.config.actions) {
      for (var o in a.mappedOutputs) assignedIds.add(o.id);
      for (var i in a.mappedInputs) assignedIds.add(i.id);
    }
    
    // 2. Sulama
    if (_manager.irrigationConfig.hardware.motor != null) assignedIds.add(_manager.irrigationConfig.hardware.motor!.id);
    for (var s in _manager.irrigationConfig.hardware.segments) assignedIds.add(s.relayId);
    
    // 3. Aydınlatma
    for (var s in _manager.lightingConfig.hardware.segments) assignedIds.add(s.relayId);

    // Donanım üzerinden sayım yap
    for (var device in _manager.config.hardwareDevices) {
      for (var fn in device.functions) {
        bool isUsed = assignedIds.contains(fn.fId);
        if (_manager.isInput(fn.fType)) {
          totalInputs++;
          if (isUsed) usedInputsCount++;
        } else if (_manager.isOutput(fn.fType)) {
          totalOutputs++;
          if (isUsed) usedOutputsCount++;
        }
      }
    }

    int freeInputs = totalInputs - usedInputsCount;
    int freeOutputs = totalOutputs - usedOutputsCount;

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E2E),
        title: const Text("Sistem Özeti", style: TextStyle(color: Colors.cyanAccent)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildSummaryRow("Fiziksel Cihaz Sayısı", deviceCount.toString()),
            _buildSummaryRow("Tanımlı Aksiyon Sayısı", actionCount.toString()),
            _buildSummaryRow("Donanımı Kayıp Aksiyonlar", brokenActionCount.toString(), color: brokenActionCount > 0 ? Colors.redAccent : Colors.greenAccent),
            _buildSummaryRow("Hatalı Sulama Bağlantıları", brokenIrrigationCount > 0 ? "VAR" : "YOK", color: brokenIrrigationCount > 0 ? Colors.redAccent : Colors.greenAccent),
            _buildSummaryRow("Hatalı Aydınlatma Grupları", brokenLightingCount.toString(), color: brokenLightingCount > 0 ? Colors.redAccent : Colors.greenAccent),
            const Divider(color: Colors.white24),
            _buildSummaryRow("Toplam Giriş (Input)", totalInputs.toString()),
            _buildSummaryRow("Kullanılan Giriş", usedInputsCount.toString(), color: Colors.orangeAccent),
            _buildSummaryRow("Boştaki Giriş", freeInputs.toString(), color: Colors.greenAccent),
            const Divider(color: Colors.white24),
            _buildSummaryRow("Toplam Çıkış (Output)", totalOutputs.toString()),
            _buildSummaryRow("Kullanılan Çıkış", usedOutputsCount.toString(), color: Colors.orangeAccent),
            _buildSummaryRow("Boştaki Çıkış", freeOutputs.toString(), color: Colors.greenAccent),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text("Kapat"),
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryRow(String label, String value, {Color color = Colors.white70}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(color: Colors.white, fontSize: 13)),
          Text(value, style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 14)),
        ],
      ),
    );
  }

  // Topbar kalabalıklaşmasın diye daha az sık kullanılan aksiyonlar buraya
  // (açılır menüye) taşındı: Yardım, DALI, Oda Düzenle, Özet, Dosya Oku/Yaz,
  // Cihaz Testi (ROLE1 fabrika testi — henüz yapım aşamasında).
  Widget _buildMoreMenu(bool isControllerConnected) {
    return PopupMenuButton<String>(
      tooltip: "Daha Fazla",
      color: const Color(0xFF252538),
      icon: const Icon(Icons.more_vert, color: Colors.white70),
      onSelected: (value) {
        switch (value) {
          case 'yardim':
            _showHelpPopup();
            break;
          case 'dali':
            if (isControllerConnected) _showDaliPopup();
            break;
          case 'oda':
            _showRoomManagementDialog();
            break;
          case 'ozet':
            _showSummaryPopup();
            break;
          case 'dosya_oku':
            _loadJsonFromFile();
            break;
          case 'dosya_yaz':
            _saveJsonToFile();
            break;
          case 'cihaz_test':
            _showDeviceTestPopup();
            break;
        }
      },
      itemBuilder: (context) => [
        const PopupMenuItem(
          value: 'yardim',
          child: Row(children: [
            Icon(Icons.help_outline, size: 18, color: Colors.white70),
            SizedBox(width: 10),
            Text("Yardım", style: TextStyle(fontSize: 13)),
          ]),
        ),
        PopupMenuItem(
          value: 'dali',
          enabled: isControllerConnected,
          child: Row(children: [
            Icon(Icons.lightbulb_outline, size: 18, color: isControllerConnected ? Colors.white70 : Colors.white24),
            const SizedBox(width: 10),
            Text("DALI", style: TextStyle(fontSize: 13, color: isControllerConnected ? Colors.white : Colors.white24)),
          ]),
        ),
        const PopupMenuItem(
          value: 'oda',
          child: Row(children: [
            Icon(Icons.room_preferences, size: 18, color: Colors.white70),
            SizedBox(width: 10),
            Text("Oda Düzenle", style: TextStyle(fontSize: 13)),
          ]),
        ),
        const PopupMenuItem(
          value: 'ozet',
          child: Row(children: [
            Icon(Icons.analytics, size: 18, color: Colors.white70),
            SizedBox(width: 10),
            Text("Özet", style: TextStyle(fontSize: 13)),
          ]),
        ),
        const PopupMenuDivider(),
        const PopupMenuItem(
          value: 'dosya_oku',
          child: Row(children: [
            Icon(Icons.file_open, size: 18, color: Colors.white70),
            SizedBox(width: 10),
            Text("Dosya Oku", style: TextStyle(fontSize: 13)),
          ]),
        ),
        const PopupMenuItem(
          value: 'dosya_yaz',
          child: Row(children: [
            Icon(Icons.save, size: 18, color: Colors.white70),
            SizedBox(width: 10),
            Text("Dosya Yaz", style: TextStyle(fontSize: 13)),
          ]),
        ),
        const PopupMenuDivider(),
        const PopupMenuItem(
          value: 'cihaz_test',
          child: Row(children: [
            Icon(Icons.fact_check_outlined, size: 18, color: Colors.white70),
            SizedBox(width: 10),
            Text("Cihaz Testi", style: TextStyle(fontSize: 13)),
          ]),
        ),
      ],
    );
  }

  // ROLE1 + ROLE_EK ortak fabrika test ekranı — adresleme ÖNCESİ, test
  // masasında kullanılır. Açılışta rl1_set_testmode ile kartı test moduna
  // alır (RS485 üzerinden rl1_tus bildirimlerini dinlemeye başlar), kapanışta
  // mutlaka geri kapatır (test modu her iki kartta da fail-safe RAM-only ama
  // biz de temiz kapatalım). frmtype==2 (ROLE_EK) okunursa "Pin Aralığı"
  // bölümü (fout/fin) ek olarak gösterilir — ROLE1'de bu alan yok.
  Future<void> _showDeviceTestPopup() async {
    final ip = _manager.config.controllerInfo?['ip'];
    if (ip == null) {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: const Color(0xFF1E1E2E),
          title: const Text("Cihaz Testi", style: TextStyle(color: Colors.white)),
          content: const Text("Önce cihaza bağlanın (BAĞLAN).", style: TextStyle(color: Colors.white70)),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("Kapat"))],
        ),
      );
      return;
    }

    await _rlSocketReady;
    final socket = _rlSocket;
    if (socket == null) return;
    final owner = InternetAddress(ip);

    void send(Map<String, dynamic> payload) {
      final cmd = {"pck": {"type": "UN", "id": "$_rlCounter"}, "payload": payload};
      socket.send(utf8.encode(jsonEncode(cmd)), owner, 53250);
      debugPrint("[RL1 TEST TX] -> $ip:53250 | ${jsonEncode(cmd)}");
      _rlCounter++;
    }

    final tusPressed = List<bool>.filled(5, false);
    String statusMessage = "Test modu açılıyor...";
    final idController = TextEditingController();
    final foutController = TextEditingController();
    final finController = TextEditingController();
    int? currentId;
    int? frmType;
    String? fwVersion;
    int? currentFout;
    int? currentFin;
    String pinRangeMessage = "";
    late void Function(void Function()) setPopupState;
    void Function(void Function())? setPinRangeState;

    send({"com": "rl1_set_testmode", "mode": 1});
    send({"com": "rl1_get_id"});
    // Ek Röle'ye (frmtype=2) özel — ROLE1 bu komutu tanımaz, sessizce yanıtsız kalır.
    send({"com": "rl1_get_pinrange"});

    // Paylaşılan soketin merkezi dinleyicisi (initState/_initRl1Socket) zaten
    // ayraçlara göre bölüp JSON parse ediyor ve "com" alanı olan her mesajı
    // burada yayınlıyor — bu popup sadece kendi ilgilendiği komutları işliyor.
    final sub = _rl1Broadcast.stream.listen((decoded) {
        if (decoded['com'] == 'rl1_set_testmode') {
          setPopupState(() => statusMessage = decoded['mode'] == 1
              ? "Test modu açık. Kartın 5 tuşuna da tek tek basın."
              : "Test modu kapatıldı.");
        } else if (decoded['com'] == 'rl1_tus') {
          final dev = int.tryParse(decoded['dev'].toString()) ?? 0;
          final durum = int.tryParse(decoded['durum'].toString()) ?? 0;
          if (dev >= 1 && dev <= 5 && durum == 1) {
            setPopupState(() {
              tusPressed[dev - 1] = true;
              statusMessage = "Tuş $dev algılandı.";
            });
          }
        } else if (decoded['com'] == 'rl1_get_id') {
          final id = int.tryParse(decoded['id'].toString());
          final type = int.tryParse(decoded['frmtype'].toString());
          setPopupState(() {
            currentId = id;
            frmType = type;
            fwVersion = decoded['fwver'] as String?;
            idController.text = (id == null || id >= 254) ? "" : id.toString();
            statusMessage = "ID okundu: ${id ?? '-'}";
          });
        } else if (decoded['com'] == 'rl1_set_id') {
          final id = int.tryParse(decoded['id'].toString());
          setPopupState(() {
            currentId = id;
            statusMessage = "ID yazıldı: ${id ?? '-'}";
          });
        } else if (decoded['com'] == 'rl1_get_pinrange') {
          final fout = int.tryParse(decoded['fout'].toString());
          final fin = int.tryParse(decoded['fin'].toString());
          currentFout = fout;
          currentFin = fin;
          foutController.text = fout?.toString() ?? "";
          finController.text = fin?.toString() ?? "";
          pinRangeMessage = "Pin aralığı okundu.";
          setPinRangeState?.call(() {});
        } else if (decoded['com'] == 'rl1_set_pinrange') {
          final fout = int.tryParse(decoded['fout'].toString());
          final fin = int.tryParse(decoded['fin'].toString());
          currentFout = fout;
          currentFin = fin;
          pinRangeMessage = "Pin aralığı yazıldı: fout=$fout, fin=$fin";
          setPinRangeState?.call(() {});
        }
    });

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) {
          setPopupState = setState;
          final allTested = tusPressed.every((e) => e);
          return AlertDialog(
            backgroundColor: const Color(0xFF1E1E2E),
            title: const Text("Cihaz Testi (Fabrika)", style: TextStyle(color: Colors.cyanAccent)),
            content: SizedBox(
              width: 420,
              child: SingleChildScrollView(
                child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text((frmType == 3 || frmType == 4) ? "Perde + Röle Testi" : "Röle Testi",
                      style: const TextStyle(color: Colors.orangeAccent, fontWeight: FontWeight.bold, fontSize: 13)),
                  if (frmType == 3) ...[
                    const SizedBox(height: 4),
                    const Text(
                      "Aç: 2 perde de açılır + lamba yanar. Kapat: 2 perde de kapanır + lamba söner.",
                      style: TextStyle(color: Colors.white38, fontSize: 11),
                    ),
                  ],
                  if (frmType == 4) ...[
                    const SizedBox(height: 4),
                    const Text(
                      "Aç: perde açılır + 3 röle de açılır. Kapat: perde kapanır + 3 röle de kapanır.",
                      style: TextStyle(color: Colors.white38, fontSize: 11),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton(
                          onPressed: () => send({"com": "rl1_status_all", "durum": 1}),
                          child: Text((frmType == 3 || frmType == 4) ? "Tümünü Aç" : "Tüm Röleleri Aç"),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ElevatedButton(
                          onPressed: () => send({"com": "rl1_status_all", "durum": 0}),
                          child: Text((frmType == 3 || frmType == 4) ? "Tümünü Kapat" : "Tüm Röleleri Kapat"),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  const Text("Tuş Testi", style: TextStyle(color: Colors.orangeAccent, fontWeight: FontWeight.bold, fontSize: 13)),
                  const SizedBox(height: 4),
                  const Text(
                    "Kartın üzerindeki 5 fiziksel tuşa tek tek basın, aşağıda işaretlensin.",
                    style: TextStyle(color: Colors.white38, fontSize: 11),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: List.generate(5, (i) {
                      final ok = tusPressed[i];
                      return Column(
                        children: [
                          Icon(
                            ok ? Icons.check_circle : Icons.radio_button_unchecked,
                            color: ok ? Colors.greenAccent : Colors.white24,
                            size: 28,
                          ),
                          const SizedBox(height: 4),
                          Text("Tuş ${i + 1}", style: const TextStyle(color: Colors.white70, fontSize: 11)),
                        ],
                      );
                    }),
                  ),
                  const SizedBox(height: 16),
                  if (allTested)
                    const Text("Tüm tuşlar test edildi ✓", style: TextStyle(color: Colors.greenAccent, fontSize: 12, fontWeight: FontWeight.bold))
                  else
                    Text(statusMessage, style: const TextStyle(color: Colors.cyanAccent, fontSize: 12)),
                  if (frmType == 1 || frmType == 3 || frmType == 4) ...[
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton(
                        onPressed: () => send({"com": "rl1_dalitst"}),
                        child: const Text("DALI Out Test"),
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  const Text("Adresleme", style: TextStyle(color: Colors.orangeAccent, fontWeight: FontWeight.bold, fontSize: 13)),
                  const SizedBox(height: 4),
                  const Text(
                    "Donanım testi bittikten sonra kartın kalıcı RS485 kimliğini buradan verin.",
                    style: TextStyle(color: Colors.white38, fontSize: 11),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      SizedBox(
                        width: 100,
                        child: TextField(
                          controller: idController,
                          keyboardType: TextInputType.number,
                          style: const TextStyle(color: Colors.white),
                          decoration: const InputDecoration(labelText: "ID (0-253)", isDense: true),
                        ),
                      ),
                      const SizedBox(width: 12),
                      ElevatedButton(
                        onPressed: () => send({"com": "rl1_get_id"}),
                        child: const Text("ID OKU"),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        onPressed: () {
                          final id = int.tryParse(idController.text);
                          if (id == null || id < 0 || id > 253) {
                            setPopupState(() => statusMessage = "Hata: ID 0-253 aralığında olmalı!");
                            return;
                          }
                          send({"com": "rl1_set_id", "id": id});
                        },
                        child: const Text("ID YAZ"),
                      ),
                    ],
                  ),
                  if (currentId != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      "Kartın şu anki ID'si: $currentId  |  "
                      "${frmType == 1 ? "Cihaz Tipi: DALI 5li Röle" : frmType == 2 ? "Cihaz Tipi: 5li Ek Röle" : frmType == 3 ? "Cihaz Tipi: Dual Blind (2 Perde+1 Lamba)" : frmType == 4 ? "Cihaz Tipi: Single Blind (1 Perde+3 Röle)" : "Cihaz Tipi: Bilinmeyen (frmtype=$frmType)"}"
                      "${fwVersion != null ? "  |  Firmware: v$fwVersion" : ""}",
                      style: const TextStyle(color: Colors.white54, fontSize: 11),
                    ),
                  ],
                  if (frmType == 2) ...[
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.pin_outlined, size: 16),
                        label: const Text("Pin Aralığı (Röle/Tuş)"),
                        onPressed: () async {
                          await showDialog(
                            context: context,
                            builder: (pctx) => StatefulBuilder(
                              builder: (pctx, setPState) {
                                setPinRangeState = setPState;
                                return AlertDialog(
                                  backgroundColor: const Color(0xFF1E1E2E),
                                  title: const Text("Pin Aralığı (Röle/Tuş)", style: TextStyle(color: Colors.orangeAccent)),
                                  content: SizedBox(
                                    width: 340,
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        const Text(
                                          "Kartın 5 rölesi fout..fout+4, 5 tuşu fin..fin+4 global pin ID'sini "
                                          "kullanır. Projedeki başka hiçbir cihazla (ana kutunun kendi anahtarları "
                                          "dahil) çakışmamalı. Sadece Ek Röle (frmtype=2) kartlarında bulunur.",
                                          style: TextStyle(color: Colors.white38, fontSize: 11),
                                        ),
                                        const SizedBox(height: 12),
                                        Row(
                                          children: [
                                            Expanded(
                                              child: TextField(
                                                controller: foutController,
                                                keyboardType: TextInputType.number,
                                                style: const TextStyle(color: Colors.white),
                                                decoration: const InputDecoration(labelText: "FOUT", isDense: true),
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: TextField(
                                                controller: finController,
                                                keyboardType: TextInputType.number,
                                                style: const TextStyle(color: Colors.white),
                                                decoration: const InputDecoration(labelText: "FIN", isDense: true),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 12),
                                        Row(
                                          children: [
                                            Expanded(
                                              child: ElevatedButton(
                                                onPressed: () => send({"com": "rl1_get_pinrange"}),
                                                child: const Text("OKU"),
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: ElevatedButton(
                                                onPressed: () {
                                                  final fout = int.tryParse(foutController.text);
                                                  final fin = int.tryParse(finController.text);
                                                  if (fout == null || fout < 0 || fout > 253 || fin == null || fin < 0 || fin > 253) {
                                                    setPState(() => pinRangeMessage = "Hata: FOUT/FIN 0-253 aralığında olmalı!");
                                                    return;
                                                  }
                                                  send({"com": "rl1_set_pinrange", "fout": fout, "fin": fin});
                                                },
                                                child: const Text("YAZ"),
                                              ),
                                            ),
                                          ],
                                        ),
                                        if (currentFout != null && currentFin != null) ...[
                                          const SizedBox(height: 10),
                                          Text(
                                            "Röle pinleri: $currentFout-${currentFout! + 4}  |  Tuş pinleri: $currentFin-${currentFin! + 4}",
                                            style: const TextStyle(color: Colors.white54, fontSize: 11),
                                          ),
                                        ],
                                        if (pinRangeMessage.isNotEmpty) ...[
                                          const SizedBox(height: 6),
                                          Text(pinRangeMessage, style: const TextStyle(color: Colors.cyanAccent, fontSize: 11)),
                                        ],
                                      ],
                                    ),
                                  ),
                                  actions: [
                                    TextButton(onPressed: () => Navigator.pop(pctx), child: const Text("Kapat")),
                                  ],
                                );
                              },
                            ),
                          );
                          setPinRangeState = null;
                        },
                      ),
                    ),
                  ],
                ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("Kapat")),
            ],
          );
        },
      ),
    );

    // Dialog nasıl kapatılırsa kapatılsın (Kapat butonu, dış tıklama, geri
    // tuşu) test modunu geri kapatıp yayın aboneliğini temizliyoruz. Soket
    // paylaşıldığı için burada KAPATILMIYOR — ekran ömrü boyunca açık kalır.
    send({"com": "rl1_set_testmode", "mode": 0});
    await Future.delayed(const Duration(milliseconds: 100));
    await sub.cancel();
    idController.dispose();
    foutController.dispose();
    finController.dispose();
  }

  Widget _buildTopAction(IconData icon, String label, VoidCallback? onTap) {
    bool isEnabled = onTap != null;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 22, color: isEnabled ? Colors.white : Colors.white24),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(fontSize: 10, color: isEnabled ? Colors.white70 : Colors.white12),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showConnectDialog() async {
    final ipController = TextEditingController(text: _tftpIp);
    bool isTesting = false;
    String statusMessage = "";

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setPopupState) => AlertDialog(
          backgroundColor: const Color(0xFF1E1E2E),
          title: const Text("Cihaza Bağlan", style: TextStyle(color: Colors.cyanAccent)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: ipController,
                decoration: const InputDecoration(
                  labelText: "Cihaz IP Adresi",
                ),
                style: const TextStyle(color: Colors.white),
              ),
              const SizedBox(height: 16),
              if (isTesting)
                const CircularProgressIndicator()
              else if (statusMessage.isNotEmpty)
                Text(statusMessage, style: const TextStyle(color: Colors.orangeAccent, fontSize: 12)),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text("Kapat"),
            ),
            ElevatedButton(
              onPressed: isTesting ? null : () async {
                setPopupState(() {
                  isTesting = true;
                  statusMessage = "Test ediliyor...";
                });

                try {
                  final ip = ipController.text;
                  final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
                  socket.send(
                    utf8.encode(jsonEncode({
                      "pck": {"type": "UN", "id": "4"},
                      "payload": {"com": "get_version", "type": 2}
                    })),
                    InternetAddress(ip),
                    53250,
                  );

                  // Yanıt bekleme süresi (timeout)
                  Datagram? dg;
                  int retries = 0;
                  while (dg == null && retries < 20) {
                    await Future.delayed(const Duration(milliseconds: 100));
                    dg = socket.receive();
                    retries++;
                  }

                  if (dg != null) {
                    String response = utf8.decode(dg.data);
                    
                    // Mesaj sonundaki '&' veya diğer geçersiz karakterleri temizle
                    int lastBrace = response.lastIndexOf('}');
                    if (lastBrace != -1) {
                      response = response.substring(0, lastBrace + 1);
                    }

                    final Map<String, dynamic> decoded = jsonDecode(response);
                    
                    if (decoded.containsKey('payload')) {
                      final Map<String, dynamic> payload = Map<String, dynamic>.from(decoded['payload']);
                      payload['ip'] = ip;
                      _manager.updateControllerInfo(payload);
                      _tftpIp = ip; // Bağlantı başarılı ise IP'yi hatırla
                      setPopupState(() {
                        statusMessage = "Başarılı: Versiyon ${payload['embeded']}";
                      });
                      _refreshUI();
                    } else {
                      setPopupState(() {
                        statusMessage = "Hata: Geçersiz yanıt formatı";
                      });
                    }
                  } else {
                    setPopupState(() {
                      statusMessage = "Hata: Cihazdan yanıt alınamadı";
                    });
                  }
                  socket.close();
                } catch (e) {
                  setPopupState(() {
                    statusMessage = "Bağlantı Hatası: $e";
                  });
                } finally {
                  setPopupState(() {
                    isTesting = false;
                  });
                }
              },
              child: const Text("Test Et"),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    bool isControllerConnected = _manager.config.controllerInfo != null;

    return DefaultTabController(
      length: 5,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('SmartQ Konfigürasyon Paneli'),
          backgroundColor: const Color(0xFF181825),
          toolbarHeight: 70, // İkon+Yazı için yüksekliği biraz artırdık
          actions: [
            _buildTopAction(Icons.wifi, "BAĞLAN", _showConnectDialog),
            _buildTopAction(
              Icons.settings_remote,
              "TFTP",
              isControllerConnected ? _showTftpDialog : null
            ),
            _buildTopAction(Icons.code, "JSON", _showJsonPopup),
            _buildMoreMenu(isControllerConnected),
            _buildTopAction(Icons.power_settings_new, "ÇIKIŞ", () => exit(0)),
            const SizedBox(width: 8),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(icon: Icon(Icons.developer_board), text: "1. FİZİKSEL CİHAZLAR"),
              Tab(icon: Icon(Icons.touch_app), text: "2. AKSİYON SİHİRBAZI"),
              Tab(icon: Icon(Icons.account_tree), text: "3. PANO GÖRÜNÜMÜ"),
              Tab(icon: Icon(Icons.water_drop), text: "4. SULAMA SİHİRBAZI"),
              Tab(icon: Icon(Icons.wb_sunny), text: "5. AYDINLATMA SİHİRBAZI"),
            ],
          ),
        ),
        body: Column(
          children: [
            Expanded(
              child: TabBarView(
                children: [
                  HardwareTab(manager: _manager, onUpdate: () => _refreshUI()),
                  ActionsTab(manager: _manager, onUpdate: ({bool actionDeleted = false}) => _refreshUI(actionDeleted: actionDeleted)),
                  VisualizationTab(manager: _manager),
                  IrrigationTab(manager: _manager, onUpdate: () => _refreshUI()),
                  LightingTab(manager: _manager, onUpdate: () => _refreshUI()),
                ],
              ),
            ),
            if (_showDeleteWarning)
              Container(
                width: double.infinity,
                color: Colors.redAccent.withOpacity(0.9),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Row(
                  children: [
                    const Icon(Icons.warning_amber_rounded, color: Colors.white),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Text(
                        "Aksiyon sildiniz. Konfigürasyonu cihaza gönderdikten sonra ana cihaz konfigürasyonundan mod format alanını işaretleyerek cihaza gönderiniz. Aksi halde sildiğiniz fonksiyon ana cihazda kalmaya devam edecektir.",
                        style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, color: Colors.white),
                      onPressed: () => setState(() => _showDeleteWarning = false),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
