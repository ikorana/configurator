import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'lib/services/config_manager.dart';
import 'lib/models/smart_config_model.dart';

class FloorPlanTab extends StatefulWidget {
  final ConfigManager manager;
  final VoidCallback onUpdate;

  const FloorPlanTab({super.key, required this.manager, required this.onUpdate});

  @override
  State<FloorPlanTab> createState() => _FloorPlanTabState();
}

class _FloorPlanTabState extends State<FloorPlanTab> {
  final TransformationController _transformationController = TransformationController();
  final GlobalKey _drawingAreaKey = GlobalKey(); 
  Offset? _dragStart;
  Offset? _currentMousePos;
  dynamic _selectedItem; 
  String _mode = "view"; 
  bool _isResizing = false;
  bool _isDraggingObject = false; 

  @override
  void dispose() {
    _transformationController.dispose();
    super.dispose();
  }

  Offset _getCanvasCoordinates(Offset globalPosition) {
    final RenderBox? renderBox = _drawingAreaKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox == null) return Offset.zero;
    final Offset localOffset = renderBox.globalToLocal(globalPosition);
    return _transformationController.toScene(localOffset);
  }

  void _resetAll() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E2E),
        title: const Text("Yerleşimleri Sıfırla", style: TextStyle(color: Colors.redAccent)),
        content: const Text("Tüm oda, aksiyon ve sulama ikonlarını listeden geri çekmek istediğinize emin misiniz?"),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text("İptal")),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () {
              setState(() {
                for (var r in widget.manager.rooms) { r.isPlaced = false; }
                for (var a in widget.manager.config.actions) { a.isPlaced = false; }
                for (var s in widget.manager.irrigationConfig.hardware.segments) { s.isPlaced = false; }
                _selectedItem = null;
              });
              widget.onUpdate();
              Navigator.pop(context);
            },
            child: const Text("EVET, SIFIRLA"),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rooms = widget.manager.rooms;
    final actions = widget.manager.config.actions;
    final irrigationSegments = widget.manager.irrigationConfig.hardware.segments;
    final wallLines = widget.manager.config.wallLines;
    final elements = widget.manager.config.floorElements;

    return Scaffold(
      backgroundColor: const Color(0xFF1E1E2E),
      body: Column(
        children: [
          _buildToolbar(rooms),
          const SizedBox(height: 8),
          Expanded(
            child: Row(
              children: [
                _buildSidebar(rooms, actions, irrigationSegments),
                _buildDrawingArea(wallLines, rooms, actions, irrigationSegments, elements),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // --- UI BİLEŞENLERİ ---

  Widget _buildToolbar(List<Room> rooms) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: const Color(0xFF181825),
      child: Row(
        children: [
          _buildModeButton("view", Icons.pan_tool, "Gezinme"),
          _buildModeButton("draw", Icons.edit, "Duvar Çiz"),
          const VerticalDivider(color: Colors.white24, width: 20),
          _buildToolButton(Icons.door_front_door, "Kapı", () => _addElement(FloorElementType.door)),
          _buildToolButton(Icons.window, "Pencere", () => _addElement(FloorElementType.window)),
          const Spacer(),
          _buildToolButton(Icons.refresh, "Yerleşimleri Sıfırla", _resetAll, color: Colors.orangeAccent),
          if (_selectedItem != null) ...[
            const VerticalDivider(color: Colors.white24, width: 20),
            if (_selectedItem is SoftwareAction) _buildRoomBinder(rooms, (_selectedItem as SoftwareAction).actionRoom, (val) => setState(() => (_selectedItem as SoftwareAction).actionRoom = val)),
            if (_selectedItem is FloorElement) _buildToolButton(Icons.rotate_right, "Döndür", () { setState(() { (_selectedItem as FloorElement).rotation = ((_selectedItem as FloorElement).rotation + 90) % 360; }); widget.onUpdate(); }),
            _buildToolButton(Icons.delete, "Sil", _deleteSelectedItem, color: Colors.redAccent),
          ],
        ],
      ),
    );
  }

  Widget _buildSidebar(List<Room> rooms, List<SoftwareAction> actions, List<IrrigationSegment> segments) {
    return Container(
      width: 200,
      color: const Color(0xFF181825).withOpacity(0.5),
      child: ListView(
        padding: const EdgeInsets.all(8),
        children: [
          const Text("ODALAR", style: TextStyle(color: Colors.cyanAccent, fontWeight: FontWeight.bold, fontSize: 10)),
          const SizedBox(height: 8),
          ...rooms.where((r) => !r.isPlaced).map((room) => _buildSourceItem(room, room.name, _getRoomIcon(room.icon), Colors.blueAccent)),
          const SizedBox(height: 24),
          const Text("AKSİYONLAR", style: TextStyle(color: Colors.orangeAccent, fontWeight: FontWeight.bold, fontSize: 10)),
          const SizedBox(height: 8),
          ...actions.where((a) => !a.isPlaced).map((action) => _buildSourceItem(action, action.actionName, _getActionIcon(action.actionType), Colors.orangeAccent)),
        ],
      ),
    );
  }

  Widget _buildDrawingArea(List<WallLine> wallLines, List<Room> rooms, List<SoftwareAction> actions, List<IrrigationSegment> segments, List<FloorElement> elements) {
    return Expanded(
      child: LayoutBuilder(
        builder: (context, constraints) => DragTarget<Object>(
          onAcceptWithDetails: (details) {
            final Offset canvasPos = _getCanvasCoordinates(details.offset);
            setState(() {
              if (details.data is Room) { (details.data as Room).x = canvasPos.dx; (details.data as Room).y = canvasPos.dy; (details.data as Room).isPlaced = true; }
              else if (details.data is SoftwareAction) { (details.data as SoftwareAction).x = canvasPos.dx; (details.data as SoftwareAction).y = canvasPos.dy; (details.data as SoftwareAction).isPlaced = true; }
            });
            widget.onUpdate();
          },
          builder: (context, candidateData, rejectedData) => Container(
            key: _drawingAreaKey, color: Colors.black12,
            child: InteractiveViewer(
              transformationController: _transformationController,
              boundaryMargin: const EdgeInsets.all(500), minScale: 0.1, maxScale: 2.0,
              panEnabled: _mode == "view" && !_isDraggingObject,
              scaleEnabled: _mode == "view" && !_isDraggingObject,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => _selectedItem = null),
                onPanStart: (details) { if (_mode == "draw") setState(() => _dragStart = _transformationController.toScene(details.localPosition)); },
                onPanUpdate: (details) { if (_mode == "draw") setState(() => _currentMousePos = _transformationController.toScene(details.localPosition)); },
                onPanEnd: (details) {
                  if (_mode == "draw" && _dragStart != null && _currentMousePos != null) {
                    setState(() { wallLines.add(WallLine(startX: _dragStart!.dx, startY: _dragStart!.dy, endX: _currentMousePos!.dx, endY: _currentMousePos!.dy)); _dragStart = null; _currentMousePos = null; });
                    widget.onUpdate();
                  }
                },
                child: Container(
                  width: constraints.maxWidth, height: constraints.maxHeight,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned.fill(child: CustomPaint(painter: GridPainter())),
                      Positioned.fill(child: CustomPaint(painter: WallPainter(lines: wallLines, preview: _dragStart != null && _currentMousePos != null ? WallLine(startX: _dragStart!.dx, startY: _dragStart!.dy, endX: _currentMousePos!.dx, endY: _currentMousePos!.dy) : null, selectedLine: _selectedItem is WallLine ? _selectedItem : null))),
                      ...wallLines.map((line) => _buildWallHitBox(line)),
                      ...rooms.where((r) => r.isPlaced).map((r) => _buildDraggableRoom(r)),
                      ...actions.where((a) => a.isPlaced).map((a) => _buildDraggableAction(a)), 
                      ...elements.map((el) => _buildDraggableElement(el)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // --- YARDIMCI METODLAR ---

  void _deleteSelectedItem() {
    setState(() {
      if (_selectedItem is WallLine) widget.manager.config.wallLines.remove(_selectedItem);
      else if (_selectedItem is Room) (_selectedItem as Room).isPlaced = false;
      else if (_selectedItem is SoftwareAction) (_selectedItem as SoftwareAction).isPlaced = false;
      else if (_selectedItem is IrrigationSegment) (_selectedItem as IrrigationSegment).isPlaced = false;
      else if (_selectedItem is FloorElement) widget.manager.config.floorElements.remove(_selectedItem);
      _selectedItem = null;
    });
    widget.onUpdate();
  }

  Widget _buildDraggableIrrigation(IrrigationSegment seg) {
    bool isSelected = _selectedItem == seg;
    double scale = _transformationController.value.storage[0];
    return Positioned(
      left: seg.x, top: seg.y,
      child: Draggable<Object>(
        data: seg, dragAnchorStrategy: childDragAnchorStrategy,
        onDragStarted: () => setState(() { _isDraggingObject = true; _selectedItem = seg; }),
        feedback: Transform.scale(scale: scale, child: Material(color: Colors.transparent, child: _buildActionCircle(Icons.water_drop, Colors.lightBlueAccent, isSelected, null))),
        childWhenDragging: Container(),
        onDragEnd: (details) {
          final Offset canvasPos = _getCanvasCoordinates(details.offset);
          setState(() { _isDraggingObject = false; seg.x = canvasPos.dx; seg.y = canvasPos.dy; });
          widget.onUpdate();
        },
        child: GestureDetector(onTap: () => setState(() => _selectedItem = seg), child: _buildActionCircle(Icons.water_drop, Colors.lightBlueAccent, isSelected, seg.name)),
      ),
    );
  }

  Widget _buildActionCircle(IconData icon, Color color, bool isSelected, String? label) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(color: isSelected ? color.withOpacity(0.2) : Colors.black45, shape: BoxShape.circle, border: Border.all(color: isSelected ? Colors.white : color, width: 1.5)),
          child: Icon(icon, color: Colors.white, size: 18),
        ),
        if (label != null)
          Container(
            margin: const EdgeInsets.only(top: 2), padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
            decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(2)),
            child: Text(label, style: TextStyle(color: color, fontSize: 7, fontWeight: FontWeight.bold)),
          ),
      ],
    );
  }

  // --- GENEL UI METODLARI (Aynen Korundu / Hafif Optimize Edildi) ---
  Widget _buildSourceItem(Object item, String label, IconData icon, Color color) => Draggable<Object>(data: item, dragAnchorStrategy: childDragAnchorStrategy, feedback: Material(color: Colors.transparent, child: Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: color.withOpacity(0.8), borderRadius: BorderRadius.circular(4)), child: Icon(icon, color: Colors.white, size: 24))), child: Container(margin: const EdgeInsets.symmetric(vertical: 4), padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: Colors.white10, borderRadius: BorderRadius.circular(4)), child: Row(children: [Icon(icon, size: 16, color: Colors.white38), const SizedBox(width: 8), Expanded(child: Text(label, style: const TextStyle(color: Colors.white70, fontSize: 11), overflow: TextOverflow.ellipsis))])));
  Widget _buildModeButton(String mode, IconData icon, String label) { bool isActive = _mode == mode; return Padding(padding: const EdgeInsets.only(right: 8.0), child: ActionChip(avatar: Icon(icon, size: 14, color: isActive ? Colors.black : Colors.white70), label: Text(label, style: TextStyle(fontSize: 11, color: isActive ? Colors.black : Colors.white70)), backgroundColor: isActive ? Colors.cyanAccent : Colors.white10, onPressed: () => setState(() { _mode = mode; _selectedItem = null; }))); }
  Widget _buildToolButton(IconData icon, String label, VoidCallback onTap, {Color color = Colors.blueAccent}) => IconButton(icon: Icon(icon, color: color, size: 20), onPressed: onTap, tooltip: label);
  Widget _buildRoomBinder(List<Room> rooms, int? currentId, Function(int?) onChanged) => Row(children: [const Text("Oda: ", style: TextStyle(color: Colors.white70, fontSize: 11)), DropdownButton<int>(value: currentId, dropdownColor: const Color(0xFF181825), style: const TextStyle(color: Colors.cyanAccent, fontSize: 11), underline: Container(), hint: const Text("Bağla...", style: TextStyle(color: Colors.white24, fontSize: 11)), items: rooms.where((r) => r.isPlaced).map((r) => DropdownMenuItem(value: r.id, child: Text(r.name))).toList(), onChanged: (val) { onChanged(val); widget.onUpdate(); })]);
  void _addElement(FloorElementType type) { setState(() { widget.manager.config.floorElements.add(FloorElement(id: DateTime.now().millisecondsSinceEpoch.toString(), type: type, x: 150, y: 150)); }); widget.onUpdate(); }
  Color _getRoomColor(int roomId) { final colors = [Colors.cyanAccent, Colors.greenAccent, Colors.orangeAccent, Colors.pinkAccent, Colors.purpleAccent, Colors.yellowAccent, Colors.lightBlueAccent, Colors.limeAccent, Colors.deepOrangeAccent, Colors.indigoAccent]; return colors[roomId % colors.length]; }
  Widget _buildRoomVisual(Room room, bool isSelected) { Color roomColor = _getRoomColor(room.id); return Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: isSelected ? roomColor.withOpacity(0.2) : Colors.white.withOpacity(0.1), borderRadius: BorderRadius.circular(4), border: Border.all(color: isSelected ? Colors.white : roomColor.withOpacity(0.5), width: isSelected ? 2 : 1)), child: Column(mainAxisSize: MainAxisSize.min, children: [Icon(_getRoomIcon(room.icon), color: Colors.white, size: 24), const SizedBox(height: 4), Text(room.name, style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold))])); }
  Widget _buildDraggableRoom(Room room) { bool isSelected = _selectedItem == room; double scale = _transformationController.value.storage[0]; return Positioned(left: room.x, top: room.y, child: Draggable<Object>(data: room, dragAnchorStrategy: childDragAnchorStrategy, onDragStarted: () => setState(() { _isDraggingObject = true; _selectedItem = room; }), feedback: Transform.scale(scale: scale, child: Material(color: Colors.transparent, child: _buildRoomVisual(room, true))), childWhenDragging: Container(), onDragEnd: (details) { final Offset canvasPos = _getCanvasCoordinates(details.offset); setState(() { _isDraggingObject = false; room.x = canvasPos.dx; room.y = canvasPos.dy; }); widget.onUpdate(); }, child: GestureDetector(onTap: () => setState(() => _selectedItem = room), child: _buildRoomVisual(room, isSelected)))); }
  Widget _buildDraggableAction(SoftwareAction action) { 
    bool isSelected = _selectedItem == action; 
    double scale = _transformationController.value.storage[0]; 
    String? roomName; 
    if (action.actionRoom != null) { 
      try { 
        roomName = widget.manager.rooms.firstWhere((r) => r.id == action.actionRoom).name;
      } catch (_) {} 
    } 
    return Positioned(left: action.x, top: action.y, child: Draggable<Object>(data: action, dragAnchorStrategy: childDragAnchorStrategy, onDragStarted: () => setState(() { _isDraggingObject = true; _selectedItem = action; }), feedback: Transform.scale(scale: scale, child: Material(color: Colors.transparent, child: _buildActionVisual(action, isSelected, roomName))), childWhenDragging: Container(), onDragEnd: (details) { final Offset canvasPos = _getCanvasCoordinates(details.offset); setState(() { _isDraggingObject = false; action.x = canvasPos.dx; action.y = canvasPos.dy; }); widget.onUpdate(); }, child: GestureDetector(onTap: () => setState(() => _selectedItem = action), child: _buildActionVisual(action, isSelected, roomName)))); 
  }
  Widget _buildActionVisual(SoftwareAction action, bool isSelected, String? roomName) { 
    Color actionColor = action.actionRoom != null ? _getRoomColor(action.actionRoom!) : Colors.white38; 
    return Column(
      mainAxisSize: MainAxisSize.min, 
      children: [
        Container(
          padding: const EdgeInsets.all(6), 
          decoration: BoxDecoration(
            color: isSelected ? actionColor.withOpacity(0.2) : Colors.black45, 
            shape: BoxShape.circle, 
            border: Border.all(color: isSelected ? Colors.white : actionColor, width: 1.5)
          ), 
          child: Icon(_getActionIcon(action.actionType), color: Colors.white, size: 18)
        ), 
        if (roomName != null) Container(
          margin: const EdgeInsets.only(top: 2), 
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1), 
          decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(2)), 
          child: Text(roomName, style: TextStyle(color: actionColor, fontSize: 7, fontWeight: FontWeight.bold))
        )
      ]
    ); 
  }
  Widget _buildDraggableElement(FloorElement el) { bool isSelected = _selectedItem == el; return Positioned(left: el.x, top: el.y, child: Transform.rotate(angle: el.rotation * (math.pi / 180), child: GestureDetector(onTap: () => setState(() => _selectedItem = el), onPanUpdate: (details) { if (!_isResizing) { setState(() { double angle = el.rotation * (math.pi / 180); double cosA = math.cos(angle); double sinA = math.sin(angle); double scale = _transformationController.value.storage[0]; double dx = (details.delta.dx / scale) * cosA - (details.delta.dy / scale) * sinA; double dy = (details.delta.dx / scale) * sinA + (details.delta.dy / scale) * cosA; el.x += dx; el.y += dy; }); } }, onPanEnd: (_) => widget.onUpdate(), child: Stack(clipBehavior: Clip.none, children: [Container(width: el.width, height: el.height, decoration: BoxDecoration(color: el.type == FloorElementType.door ? Colors.orangeAccent : Colors.lightBlueAccent, borderRadius: BorderRadius.circular(1), border: Border.all(color: isSelected ? Colors.white : Colors.transparent, width: 2))), if (isSelected) Positioned(right: -15, top: -6, bottom: -6, child: GestureDetector(onPanStart: (_) => _isResizing = true, onPanEnd: (_) { _isResizing = false; widget.onUpdate(); }, onPanUpdate: (details) { setState(() { double scale = _transformationController.value.storage[0]; el.width = (el.width + (details.delta.dx / scale)).clamp(10.0, 600.0); }); }, child: Container(width: 20, decoration: const BoxDecoration(color: Colors.blueAccent, shape: BoxShape.circle), child: const Icon(Icons.compare_arrows, color: Colors.white, size: 10))))])))); }
  Widget _buildWallHitBox(WallLine line) { double width = (line.startX - line.endX).abs(); double height = (line.startY - line.endY).abs(); return Positioned(left: math.min(line.startX, line.endX) - 10, top: math.min(line.startY, line.endY) - 10, child: GestureDetector(onTap: () { if (_mode == "view") setState(() => _selectedItem = line); }, child: Container(width: math.max(width, 20), height: math.max(height, 20), color: Colors.transparent))); }
  IconData _getRoomIcon(int iconId) { switch (iconId) { case 1: return Icons.weekend; case 2: return Icons.kitchen; case 3: return Icons.bed; case 4: return Icons.bathtub; case 5: return Icons.door_front_door; case 6: return Icons.balcony; default: return Icons.room; } }
  IconData _getActionIcon(String type) { switch (type.toLowerCase()) { case 'relaylamp': return Icons.lightbulb_outline; case 'blind': return Icons.window_outlined; case 'relay': return Icons.toggle_on_outlined; case 'garage': return Icons.garage_outlined; case 'socket': return Icons.power_outlined; case 'water': return Icons.water_drop_outlined; case 'mwater': return Icons.water_drop; default: return Icons.bolt; } }
}

class WallPainter extends CustomPainter {
  final List<WallLine> lines; final WallLine? preview; final WallLine? selectedLine;
  WallPainter({required this.lines, this.preview, this.selectedLine});
  @override void paint(Canvas canvas, Size size) { final paint = Paint()..color = Colors.white..strokeWidth = 4..strokeCap = StrokeCap.round; for (var line in lines) { if (line == selectedLine) { canvas.drawLine(Offset(line.startX, line.startY), Offset(line.endX, line.endY), paint..color = Colors.cyanAccent..strokeWidth = 6); } else { canvas.drawLine(Offset(line.startX, line.startY), Offset(line.endX, line.endY), paint..color = Colors.white..strokeWidth = 4); } } if (preview != null) { canvas.drawLine(Offset(preview!.startX, preview!.startY), Offset(preview!.endX, preview!.endY), paint..color = Colors.white54..strokeWidth = 2); } }
  @override bool shouldRepaint(covariant WallPainter oldDelegate) => true;
}

class GridPainter extends CustomPainter {
  @override void paint(Canvas canvas, Size size) { final paint = Paint()..color = Colors.white.withOpacity(0.05)..strokeWidth = 1; for (double i = 0; i < size.width; i += 50) { canvas.drawLine(Offset(i, 0), Offset(i, size.height), paint); } for (double i = 0; i < size.height; i += 50) { canvas.drawLine(Offset(0, i), Offset(size.width, i), paint); } }
  @override bool shouldRepaint(covariant GridPainter oldDelegate) => false;
}
