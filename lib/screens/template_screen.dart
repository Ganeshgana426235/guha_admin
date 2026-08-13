import 'dart:typed_data';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';
import 'package:barcode_widget/barcode_widget.dart';
import '../navigation_sidebar.dart';

// Enhanced Model for Template Elements
class TemplateElement {
  String id;
  String type; // 'text', 'image', 'circle_image', 'barcode'
  String label;
  double borderRadius;
  double x;
  double y;
  double width;
  double height;
  String side; // 'front' or 'back'
  double rotation; // Rotation in degrees (-180 to 180)
  
  // Typography properties
  double fontSize;
  String fontColor; // Hex string e.g. "0xFF000000"
  String textAlign; // 'left', 'center', 'right'
  int fontWeightIndex; // 0 to 8 corresponding to FontWeight.w100 to w900
  String fontFamily;
  bool isMultiLine;

  // Border properties for Photo fields
  bool hasBorder;
  String borderColor;
  double borderThickness;

  // Barcode specific
  String barcodeData;

  TemplateElement({
    required this.id,
    required this.type,
    required this.label,
    this.borderRadius = 0.0,
    this.x = 20,
    this.y = 20,
    this.width = 150,
    this.height = 40,
    this.side = 'front',
    this.rotation = 0.0,
    this.fontSize = 12.0,
    this.fontColor = "0xFF000000",
    this.textAlign = "center",
    this.fontWeightIndex = 3, 
    this.fontFamily = "Roboto",
    this.isMultiLine = false,
    this.hasBorder = false,
    this.borderColor = "0xFF000000",
    this.borderThickness = 1.0,
    this.barcodeData = "123456789",
  });

  Map<String, dynamic> toMap() => {
    'id': id, 
    'type': type, 
    'label': label, 
    'borderRadius': borderRadius,
    'x': x, 
    'y': y, 
    'width': width, 
    'height': height,
    'side': side,
    'rotation': rotation,
    'fontSize': fontSize,
    'fontColor': fontColor,
    'textAlign': textAlign,
    'fontWeightIndex': fontWeightIndex,
    'fontFamily': fontFamily,
    'isMultiLine': isMultiLine,
    'hasBorder': hasBorder,
    'borderColor': borderColor,
    'borderThickness': borderThickness,
    'barcodeData': barcodeData,
  };

  factory TemplateElement.fromMap(Map<String, dynamic> map) => TemplateElement(
    id: map['id'] ?? '',
    type: map['type'] ?? 'text',
    label: map['label'] ?? '',
    borderRadius: (map['borderRadius'] ?? 0.0).toDouble(),
    x: (map['x'] ?? 0.0).toDouble(),
    y: (map['y'] ?? 0.0).toDouble(),
    width: (map['width'] ?? 150.0).toDouble(),
    height: (map['height'] ?? 40.0).toDouble(),
    side: map['side'] ?? 'front',
    rotation: (map['rotation'] ?? 0.0).toDouble(),
    fontSize: (map['fontSize'] ?? 12.0).toDouble(),
    fontColor: map['fontColor'] ?? "0xFF000000",
    textAlign: map['textAlign'] ?? "center",
    fontWeightIndex: map['fontWeightIndex'] ?? 3,
    fontFamily: map['fontFamily'] ?? "Roboto",
    isMultiLine: map['isMultiLine'] ?? false,
    hasBorder: map['hasBorder'] ?? false,
    borderColor: map['borderColor'] ?? "0xFF000000",
    borderThickness: (map['borderThickness'] ?? 1.0).toDouble(),
    barcodeData: map['barcodeData'] ?? "123456789",
  );

  TemplateElement copy() => TemplateElement.fromMap(toMap());
}

class TemplateScreen extends StatelessWidget {
  const TemplateScreen({super.key});
  @override
  Widget build(BuildContext context) => const TemplateView();
}

class TemplateView extends StatefulWidget {
  const TemplateView({super.key});
  @override
  State<TemplateView> createState() => _TemplateViewState();
}

class _TemplateViewState extends State<TemplateView> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseStorage _storage = FirebaseStorage.instance;
  final ImagePicker _picker = ImagePicker();
  
  bool _isDesigning = false;
  bool _isSaving = false;
  bool _showingFront = true;
  String _tempName = "";
  int _tempSides = 1;
  List<TemplateElement> _designElements = [];
  TemplateElement? _selectedElement;

  final List<List<TemplateElement>> _history = [];

  Uint8List? _frontImageBytes;
  Uint8List? _backImageBytes;
  String? _savedFrontUrl;
  String? _savedBackUrl;

  Size _canvasSize = const Size(320, 505); 
  final TransformationController _transformController = TransformationController();
  final TextEditingController _searchController = TextEditingController();
  String _searchText = "";

  final List<String> _fontFamilies = [
    "Roboto", "Montserrat", "Open Sans", "Lato", "Oswald", 
    "Raleway", "Poppins", "Merriweather", "Playfair Display", "Nunito",
    "Ubuntu", "Lora", "Quicksand", "Dancing Script", "Pacifico",
    "Bebas Neue", "Arvo", "Kanit", "Josefin Sans", "Anton",
    "Times New Roman", "Satisfy", "Courgette", "Great Vibes"
  ];

  CollectionReference get _templatesCollection => _firestore.collection('templates');

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _saveHistory() {
    final snapshot = _designElements.map((e) => e.copy()).toList();
    setState(() {
      _history.add(snapshot);
      if (_history.length > 20) _history.removeAt(0);
    });
  }

  void _undo() {
    if (_history.isEmpty) return;
    setState(() {
      _designElements = _history.removeLast();
      _selectedElement = null; 
    });
  }

  // --- Canvas Global Manipulation ---

  void _zoomCanvas(double scaleDelta) {
    setState(() {
      final Matrix4 matrix = Matrix4.copy(_transformController.value);
      final double currentScale = matrix.getMaxScaleOnAxis();
      final double newScale = (currentScale + scaleDelta).clamp(0.1, 5.0);
      final double factor = newScale / currentScale;
      matrix.scale(factor, factor);
      _transformController.value = matrix;
    });
  }

  void _nudgeCanvas(double dx, double dy) {
    setState(() {
      final Matrix4 matrix = Matrix4.copy(_transformController.value);
      matrix.translate(dx, dy);
      _transformController.value = matrix;
    });
  }

  void _resetCanvas() {
    setState(() {
      _transformController.value = Matrix4.identity();
    });
  }

  // ------------------------------------

  Future<void> _pickImage(bool isFront, StateSetter setModalState) async {
    final XFile? image = await _picker.pickImage(source: ImageSource.gallery);
    if (image != null) {
      final bytes = await image.readAsBytes();
      setModalState(() {
        if (isFront) {
          _frontImageBytes = bytes;
        } else {
          _backImageBytes = bytes;
        }
      });
      setState(() {}); 
    }
  }

  void _onResizeUpdate(DragUpdateDetails details, TemplateElement el, bool isRight, bool isBottom) {
    setState(() {
      if (isRight) el.width = (el.width + details.delta.dx).clamp(5.0, 2000.0);
      if (isBottom) el.height = (el.height + details.delta.dy).clamp(5.0, 2000.0);
    });
  }

  TextAlign _getTextAlign(String align) {
    switch (align) {
      case 'left': return TextAlign.left;
      case 'right': return TextAlign.right;
      default: return TextAlign.center;
    }
  }

  Alignment _getAlignmentGeometry(String align) {
    switch (align) {
      case 'left': return Alignment.centerLeft;
      case 'right': return Alignment.centerRight;
      default: return Alignment.center;
    }
  }

  FontWeight _getFontWeight(int index) {
    List<FontWeight> weights = [
      FontWeight.w100, FontWeight.w200, FontWeight.w300, 
      FontWeight.w400, FontWeight.w500, FontWeight.w600, 
      FontWeight.w700, FontWeight.w800, FontWeight.w900
    ];
    return weights[index.clamp(0, 8)];
  }

  Future<void> _deleteTemplate(String id) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Delete Template"),
        content: Text("Are you sure you want to delete '$id'?"),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text("Cancel")),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text("Delete", style: TextStyle(color: Colors.red))),
        ],
      ),
    );

    if (confirm == true) {
      try {
        DocumentSnapshot doc = await _templatesCollection.doc(id).get();
        if (doc.exists) {
          Map<String, dynamic> data = doc.data() as Map<String, dynamic>;
          if (data['frontImageUrl'] != null) await _storage.refFromURL(data['frontImageUrl']).delete().catchError((_){});
          if (data['backImageUrl'] != null) await _storage.refFromURL(data['backImageUrl']).delete().catchError((_){});
        }
        await _templatesCollection.doc(id).delete();
      } catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Error: $e")));
      }
    }
  }

  Future<void> _saveTemplate() async {
    if (_isSaving) return;
    setState(() => _isSaving = true);
    try {
      String? fUrl = _savedFrontUrl;
      String? bUrl = _savedBackUrl;

      if (_frontImageBytes != null) {
        final ref = _storage.ref().child('template_backgrounds/front_${DateTime.now().millisecondsSinceEpoch}.jpg');
        await ref.putData(_frontImageBytes!);
        fUrl = await ref.getDownloadURL();
      }
      if (_backImageBytes != null) {
        final ref = _storage.ref().child('template_backgrounds/back_${DateTime.now().millisecondsSinceEpoch}.jpg');
        await ref.putData(_backImageBytes!);
        bUrl = await ref.getDownloadURL();
      }

      await _templatesCollection.doc(_tempName).set({
        'name': _tempName,
        'sides': _tempSides,
        'elements': _designElements.map((e) => e.toMap()).toList(),
        'canvasWidth': _canvasSize.width,
        'canvasHeight': _canvasSize.height,
        'frontImageUrl': fUrl,
        'backImageUrl': bUrl,
        'updatedAt': FieldValue.serverTimestamp(),
      });

      setState(() { _isDesigning = false; _isSaving = false; _history.clear(); });
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Template Saved!")));
    } catch (e) {
      setState(() => _isSaving = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Error: $e")));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isDesigning) return _buildDesignerBoard();
    
    double screenWidth = MediaQuery.of(context).size.width;
    int crossAxisCount = screenWidth > 1200 ? 5 : screenWidth > 800 ? 3 : 2;

    return Scaffold(
      appBar: AppBar(
        title: const Text("ID Master Templates"),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(60),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
            child: TextField(
              controller: _searchController,
              onChanged: (v) => setState(() => _searchText = v),
              decoration: InputDecoration(
                hintText: "Search templates...",
                prefixIcon: const Icon(Icons.search),
                isDense: true,
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(30), borderSide: BorderSide.none),
              ),
            ),
          ),
        ),
      ),
      drawer: const NavigationSidebar(currentRoute: '/templates'),
      body: StreamBuilder<QuerySnapshot>(
        stream: _templatesCollection.snapshots(),
        builder: (context, snapshot) {
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
          final docs = snapshot.data!.docs.where((d) => d.id.toLowerCase().contains(_searchText.toLowerCase())).toList();

          return GridView.builder(
            padding: const EdgeInsets.all(16),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: crossAxisCount, childAspectRatio: 0.75, crossAxisSpacing: 16, mainAxisSpacing: 16
            ),
            itemCount: docs.length + 1,
            itemBuilder: (context, i) {
              if (i == 0) return _buildAddCard();
              final doc = docs[i - 1];
              return _buildTemplateItem(doc.id, doc.data() as Map<String, dynamic>);
            },
          );
        },
      ),
    );
  }

  Widget _buildAddCard() => InkWell(
    onTap: _startCreationWizard, 
    child: Card(
      elevation: 0,
      color: Colors.blue.withOpacity(0.05), 
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: Colors.blue.withOpacity(0.2))),
      child: const Column(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(Icons.add_photo_alternate, size: 40, color: Colors.blue), SizedBox(height: 8), Text("New Template", style: TextStyle(color: Colors.blue, fontWeight: FontWeight.bold, fontSize: 12))])
    )
  );

  Widget _buildTemplateItem(String id, Map<String, dynamic> data) {
    return Card(
      elevation: 2,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Column(children: [
        Expanded(
          child: InkWell(
            onTap: () {
              setState(() {
                _isDesigning = true;
                _tempName = id;
                _tempSides = data['sides'] ?? 1;
                _designElements = (data['elements'] as List).map((e) => TemplateElement.fromMap(e)).toList();
                _savedFrontUrl = data['frontImageUrl'];
                _savedBackUrl = data['backImageUrl'];
                _canvasSize = Size((data['canvasWidth'] ?? 320.0).toDouble(), (data['canvasHeight'] ?? 505.0).toDouble());
                _selectedElement = null;
                _showingFront = true;
                _frontImageBytes = null;
                _backImageBytes = null;
                _history.clear();
              });
            },
            child: data['frontImageUrl'] != null 
              ? Image.network(data['frontImageUrl'], fit: BoxFit.cover, width: double.infinity) 
              : Container(color: Colors.grey.shade200, child: const Icon(Icons.image, size: 40, color: Colors.grey)),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: Row(
            children: [
              Expanded(child: Text(id, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11), maxLines: 1)),
              IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.delete_outline, color: Colors.red, size: 18), onPressed: () => _deleteTemplate(id)),
            ],
          ),
        )
      ]),
    );
  }

  Widget _buildDesignerBoard() {
    return LayoutBuilder(
      builder: (context, constraints) {
        bool isMobile = constraints.maxWidth < 950;
        return Scaffold(
          backgroundColor: const Color(0xFF121212),
          appBar: AppBar(
            backgroundColor: Colors.black,
            elevation: 0,
            leading: IconButton(icon: const Icon(Icons.arrow_back, color: Colors.white), onPressed: () => setState(() => _isDesigning = false)),
            title: Text(_tempName, style: const TextStyle(color: Colors.white, fontSize: 14)),
            actions: [
              IconButton(
                icon: Icon(Icons.undo, color: _history.isNotEmpty ? Colors.white : Colors.white24), 
                onPressed: _history.isNotEmpty ? _undo : null,
                tooltip: "Undo",
              ),
              const VerticalDivider(color: Colors.white24, width: 20, indent: 15, endIndent: 15),
              if (_tempSides == 2)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.only(right: 8.0),
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(side: const BorderSide(color: Colors.blueAccent)),
                      onPressed: () => setState(() { _showingFront = !_showingFront; _selectedElement = null; }),
                      child: Text(_showingFront ? "To Back" : "To Front", style: const TextStyle(color: Colors.white, fontSize: 11)),
                    ),
                  ),
                ),
              IconButton(icon: const Icon(Icons.text_fields, size: 20), onPressed: () => _addElement('text'), tooltip: "Text"),
              IconButton(icon: const Icon(Icons.portrait, size: 20), onPressed: () => _addElement('image'), tooltip: "Image"),
              IconButton(icon: const Icon(Icons.circle_outlined, size: 20), onPressed: () => _addElement('circle_image'), tooltip: "Circle Photo"),
              IconButton(icon: const Icon(Icons.qr_code, size: 20), onPressed: () => _addElement('barcode'), tooltip: "Barcode"),
              const SizedBox(width: 8),
              ElevatedButton(onPressed: _isSaving ? null : _saveTemplate, child: Text(_isSaving ? "..." : "Save")),
              const SizedBox(width: 10),
            ],
          ),
          body: Row(
            children: [
              if (!isMobile) _buildSidebar(),
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() => _selectedElement = null),
                  child: Container(
                    color: const Color(0xFF1A1A1A),
                    child: InteractiveViewer(
                      transformationController: _transformController,
                      boundaryMargin: const EdgeInsets.all(2000),
                      minScale: 0.1, 
                      maxScale: 5.0,
                      child: OverflowBox(
                        minWidth: 4000,
                        maxWidth: 4000,
                        minHeight: 4000,
                        maxHeight: 4000,
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                                decoration: BoxDecoration(color: Colors.blue.withOpacity(0.2), borderRadius: BorderRadius.circular(4)),
                                child: Text(_showingFront ? "FRONT SIDE" : "BACK SIDE", style: const TextStyle(color: Colors.blue, fontWeight: FontWeight.bold, fontSize: 10, letterSpacing: 1)),
                              ),
                              const SizedBox(height: 20),
                              _buildCanvas(isBack: !_showingFront),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (isMobile && _selectedElement != null) 
                Positioned(bottom: 20, right: 20, child: FloatingActionButton(onPressed: _showMobileProperties, child: const Icon(Icons.tune)))
            ],
          ),
        );
      }
    );
  }

  void _showMobileProperties() {
    showModalBottomSheet(
      context: context, 
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => Container(
        height: MediaQuery.of(context).size.height * 0.8,
        padding: const EdgeInsets.all(16),
        child: SingleChildScrollView(child: _buildSelectedProperties()),
      )
    );
  }

  Widget _buildCanvas({bool isBack = false}) {
    final bytes = isBack ? _backImageBytes : _frontImageBytes;
    final url = isBack ? _savedBackUrl : _savedFrontUrl;
    ImageProvider? bg = bytes != null ? MemoryImage(bytes) : (url != null ? NetworkImage(url) : null);
    final sideElements = _designElements.where((el) => el.side == (isBack ? 'back' : 'front')).toList();

    return Container(
      width: _canvasSize.width,
      height: _canvasSize.height,
      decoration: BoxDecoration(
        color: Colors.white,
        image: bg != null ? DecorationImage(image: bg, fit: BoxFit.fill) : null,
        boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 30, spreadRadius: 5)],
      ),
      child: Stack(clipBehavior: Clip.none, children: sideElements.map((el) => _buildDraggableElement(el)).toList()),
    );
  }

  Widget _buildDraggableElement(TemplateElement el) {
    bool isSelected = _selectedElement == el;
    Color elColor = Color(int.parse(el.fontColor));
    Color bColor = Color(int.parse(el.borderColor));

    return Positioned(
      left: el.x, top: el.y,
      child: Transform.rotate(
        angle: el.rotation * math.pi / 180,
        alignment: Alignment.center,
        child: GestureDetector(
          onPanStart: (_) => _saveHistory(),
          onPanUpdate: (d) { if (isSelected) setState(() { el.x += d.delta.dx; el.y += d.delta.dy; }); },
          onTap: () => setState(() => _selectedElement = el),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: el.width, height: el.height,
                decoration: BoxDecoration(
                  border: isSelected 
                    ? Border.all(color: Colors.blue, width: 2) 
                    : (el.type != 'text' && el.type != 'barcode' && el.hasBorder 
                        ? Border.all(color: bColor, width: el.borderThickness) 
                        : null),
                  borderRadius: el.type == 'circle_image' ? BorderRadius.circular(2000) : BorderRadius.circular(el.borderRadius),
                  color: (el.type != 'text' && el.type != 'barcode') ? Colors.blue.withOpacity(0.05) : Colors.transparent,
                ),
                child: ClipRRect(
                  borderRadius: el.type == 'circle_image' ? BorderRadius.circular(2000) : BorderRadius.circular(el.borderRadius),
                  child: Align(
                    alignment: _getAlignmentGeometry(el.textAlign),
                    child: _buildElementContent(el, elColor),
                  ),
                ),
              ),
              if (isSelected) ...[
                Positioned(right: -8, bottom: -8, child: _resizer(el, true, true)),
                Positioned(right: -8, top: el.height/2 - 9, child: _resizer(el, true, false)),
                Positioned(bottom: -8, left: el.width/2 - 9, child: _resizer(el, false, true)),
              ]
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildElementContent(TemplateElement el, Color elColor) {
    if (el.type == 'text') {
      return Text(
        el.label, 
        maxLines: el.isMultiLine ? null : 1,
        softWrap: el.isMultiLine,
        style: TextStyle(
          fontSize: el.fontSize, 
          color: elColor, 
          fontWeight: _getFontWeight(el.fontWeightIndex), 
          fontFamily: el.fontFamily
        ), 
        textAlign: _getTextAlign(el.textAlign)
      );
    } else if (el.type == 'barcode') {
      return BarcodeWidget(
        barcode: Barcode.code128(),
        data: el.barcodeData,
        width: el.width,
        height: el.height,
        drawText: false,
      );
    } else {
      return const Icon(Icons.portrait, color: Colors.blue, size: 24);
    }
  }

  Widget _resizer(TemplateElement el, bool isRight, bool isBottom) {
    return GestureDetector(
      onPanStart: (_) => _saveHistory(),
      onPanUpdate: (d) => _onResizeUpdate(d, el, isRight, isBottom),
      child: Container(
        width: 18, 
        height: 18, 
        decoration: BoxDecoration(
          color: Colors.blue, 
          shape: BoxShape.circle, 
          border: Border.all(color: Colors.white, width: 2),
          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 4)]
        )
      ),
    );
  }

  Widget _buildSidebar() {
    final currentSide = _showingFront ? 'front' : 'back';
    final sideElements = _designElements.where((el) => el.side == currentSide).toList();

    return Container(
      width: 300, 
      decoration: const BoxDecoration(color: Colors.white, border: Border(right: BorderSide(color: Colors.black12))),
      child: Column(children: [
        const Padding(padding: EdgeInsets.all(16.0), child: Text("PROPERTIES", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, letterSpacing: 0.5))),
        const Divider(height: 1),
        Expanded(
          child: SingleChildScrollView(
            child: Column(
              children: [
                if (_selectedElement != null) 
                  _buildSelectedProperties() 
                else 
                  _buildCanvasGlobalControls(),
                const Divider(),
                Padding(padding: const EdgeInsets.all(16), child: Align(alignment: Alignment.centerLeft, child: Text("${currentSide.toUpperCase()} LAYERS", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 10, color: Colors.blue)))),
                ...sideElements.map((el) => ListTile(
                  dense: true,
                  selected: _selectedElement == el,
                  leading: Icon(_getLayerIcon(el.type), size: 16),
                  title: Text(el.label, style: const TextStyle(fontSize: 12), maxLines: 1, overflow: TextOverflow.ellipsis),
                  onTap: () => setState(() => _selectedElement = el),
                  trailing: IconButton(icon: const Icon(Icons.delete_outline, size: 16, color: Colors.redAccent), onPressed: () {
                    _saveHistory();
                    setState(() { _designElements.remove(el); _selectedElement = null; });
                  }),
                )),
                const SizedBox(height: 40),
              ],
            ),
          ),
        ),
      ]),
    );
  }

  Widget _buildCanvasGlobalControls() {
    return Padding(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text("CANVAS CONTROLS", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11, color: Colors.grey)),
          const SizedBox(height: 20),
          const Text("Zoom View", style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () => _zoomCanvas(0.2),
                  icon: const Icon(Icons.zoom_in, size: 18),
                  label: const Text("In", style: TextStyle(fontSize: 12)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () => _zoomCanvas(-0.2),
                  icon: const Icon(Icons.zoom_out, size: 18),
                  label: const Text("Out", style: TextStyle(fontSize: 12)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          const Text("Pan View (Nudge Canvas)", style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
          const SizedBox(height: 10),
          Center(
            child: Column(
              children: [
                _nudgeBtn(Icons.keyboard_arrow_up, () => _nudgeCanvas(0, 50)),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _nudgeBtn(Icons.keyboard_arrow_left, () => _nudgeCanvas(50, 0)),
                    const SizedBox(width: 40),
                    _nudgeBtn(Icons.keyboard_arrow_right, () => _nudgeCanvas(-50, 0)),
                  ],
                ),
                _nudgeBtn(Icons.keyboard_arrow_down, () => _nudgeCanvas(0, -50)),
              ],
            ),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _resetCanvas,
              icon: const Icon(Icons.center_focus_strong, size: 18),
              label: const Text("Reset View", style: TextStyle(fontSize: 12)),
            ),
          ),
          const SizedBox(height: 10),
          const Text("Tip: You can also use mouse wheel or touch gestures to zoom and pan.", style: TextStyle(fontSize: 10, color: Colors.grey, fontStyle: FontStyle.italic)),
        ],
      ),
    );
  }

  IconData _getLayerIcon(String type) {
    switch (type) {
      case 'text': return Icons.text_fields;
      case 'circle_image': return Icons.circle;
      case 'barcode': return Icons.qr_code;
      default: return Icons.portrait;
    }
  }

  Widget _buildSelectedProperties() {
    final el = _selectedElement!;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SizedBox(height: 10),
        // Rotation Control
        const Text("Rotation (Center Point)", style: TextStyle(fontSize: 11, color: Colors.grey, fontWeight: FontWeight.bold)),
        Row(
          children: [
            Expanded(
              child: Slider(
                value: el.rotation, 
                min: -180, max: 180, 
                divisions: 360,
                label: "${el.rotation.toInt()}°",
                onChangeStart: (_) => _saveHistory(),
                onChanged: (v) => setState(() => el.rotation = v)
              ),
            ),
            SizedBox(
              width: 40,
              child: Text("${el.rotation.toInt()}°", style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold), textAlign: TextAlign.right)
            ),
          ],
        ),
        const Divider(),
        // Nudging Controls
        const Text("Position (Nudge)", style: TextStyle(fontSize: 11, color: Colors.grey, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _nudgeBtn(Icons.keyboard_arrow_left, () { _saveHistory(); setState(() => el.x -= 1); }),
            Column(
              children: [
                _nudgeBtn(Icons.keyboard_arrow_up, () { _saveHistory(); setState(() => el.y -= 1); }),
                const SizedBox(height: 4),
                _nudgeBtn(Icons.keyboard_arrow_down, () { _saveHistory(); setState(() => el.y += 1); }),
              ],
            ),
            _nudgeBtn(Icons.keyboard_arrow_right, () { _saveHistory(); setState(() => el.x += 1); }),
          ],
        ),
        const SizedBox(height: 20),
        // Size Controls Adjustment
        const Text("Dimensions Adjustment", style: TextStyle(fontSize: 11, color: Colors.grey, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text("W", style: TextStyle(fontSize: 10)),
            Row(children: [
              _tinyBtn(Icons.remove, () { _saveHistory(); setState(() => el.width = (el.width - 1).clamp(5, 2000)); }),
              _tinyBtn(Icons.add, () { _saveHistory(); setState(() => el.width = (el.width + 1).clamp(5, 2000)); }),
            ]),
            const Text("H", style: TextStyle(fontSize: 10)),
            Row(children: [
              _tinyBtn(Icons.remove, () { _saveHistory(); setState(() => el.height = (el.height - 1).clamp(5, 2000)); }),
              _tinyBtn(Icons.add, () { _saveHistory(); setState(() => el.height = (el.height + 1).clamp(5, 2000)); }),
            ]),
          ],
        ),
        const SizedBox(height: 16),
        TextField(
          decoration: const InputDecoration(labelText: "Label / Placeholder", isDense: true, border: OutlineInputBorder()),
          style: const TextStyle(fontSize: 12),
          controller: TextEditingController(text: el.label)..selection = TextSelection.collapsed(offset: el.label.length),
          onChanged: (v) => setState(() => el.label = v),
        ),
        
        if (el.type == 'barcode') ...[
          const SizedBox(height: 12),
          TextField(
            decoration: const InputDecoration(labelText: "Barcode Data", isDense: true, border: OutlineInputBorder()),
            style: const TextStyle(fontSize: 12),
            controller: TextEditingController(text: el.barcodeData)..selection = TextSelection.collapsed(offset: el.barcodeData.length),
            onChanged: (v) => setState(() => el.barcodeData = v),
          ),
        ],

        if (el.type == 'text') ...[
          const SizedBox(height: 12),
          SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: const Text("Multi-line Text", style: TextStyle(fontSize: 11)),
            value: el.isMultiLine,
            onChanged: (v) { _saveHistory(); setState(() => el.isMultiLine = v); },
          ),
          _buildTypographyControls(el),
        ] else if (el.type != 'barcode') ...[
          const SizedBox(height: 12),
          SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: const Text("Photo Border", style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
            value: el.hasBorder,
            onChanged: (v) { _saveHistory(); setState(() => el.hasBorder = v); },
          ),
          if (el.hasBorder) ...[
            const Text("Border Thickness", style: TextStyle(fontSize: 11, color: Colors.grey)),
            Row(
              children: [
                Expanded(child: Slider(value: el.borderThickness.clamp(0.1, 20), min: 0.1, max: 20, onChangeStart: (_)=>_saveHistory(), onChanged: (v) => setState(() => el.borderThickness = v))),
                Text(el.borderThickness.toStringAsFixed(1), style: const TextStyle(fontSize: 10)),
              ],
            ),
            _buildColorPalette((c) { _saveHistory(); setState(() => el.borderColor = c); }, el.borderColor),
          ],
        ],
        
        const SizedBox(height: 16),
        const Text("Coordinates & Sizes", style: TextStyle(fontSize: 11, color: Colors.grey, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: _miniInput("X", el.x, (v) { _saveHistory(); el.x = v; })),
          const SizedBox(width: 8),
          Expanded(child: _miniInput("Y", el.y, (v) { _saveHistory(); el.y = v; })),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: _miniInput("Width", el.width, (v) { _saveHistory(); el.width = v; })),
          const SizedBox(width: 8),
          Expanded(child: _miniInput("Height", el.height, (v) { _saveHistory(); el.height = v; })),
        ]),
        const SizedBox(height: 16),
        if (el.type != 'circle_image') ...[
          const Text("Corners Radius", style: TextStyle(fontSize: 11, color: Colors.grey, fontWeight: FontWeight.bold)),
          Slider(
            value: el.borderRadius.clamp(0, 100), 
            min: 0, max: 100, 
            onChangeStart: (_)=>_saveHistory(),
            onChanged: (v) => setState(() => el.borderRadius = v)
          ),
        ],
        const SizedBox(height: 30),
      ]),
    );
  }

  Widget _buildTypographyControls(TemplateElement el) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text("Font Family", style: TextStyle(fontSize: 11, color: Colors.grey, fontWeight: FontWeight.bold)),
        DropdownButton<String>(
          value: el.fontFamily,
          isExpanded: true,
          style: const TextStyle(fontSize: 12, color: Colors.black),
          onChanged: (v) { _saveHistory(); setState(() => el.fontFamily = v!); },
          items: _fontFamilies.map((f) => DropdownMenuItem(
            value: f, 
            child: Text(f, style: TextStyle(fontFamily: f))
          )).toList(),
        ),
        const SizedBox(height: 12),
        const Text("Font Weight", style: TextStyle(fontSize: 11, color: Colors.grey, fontWeight: FontWeight.bold)),
        DropdownButton<int>(
          value: el.fontWeightIndex,
          isExpanded: true,
          onChanged: (v) { _saveHistory(); setState(() => el.fontWeightIndex = v!); },
          items: List.generate(9, (i) => DropdownMenuItem(
            value: i, 
            child: Text("Weight ${(i+1)*100}", style: TextStyle(fontWeight: _getFontWeight(i), fontSize: 13))
          )),
        ),
        const SizedBox(height: 12),
        const Text("Font Size", style: TextStyle(fontSize: 11, color: Colors.grey, fontWeight: FontWeight.bold)),
        Row(
          children: [
            Expanded(child: Slider(value: el.fontSize.clamp(4, 150), min: 4, max: 150, onChangeStart: (_)=>_saveHistory(), onChanged: (v) => setState(() => el.fontSize = v))),
            SizedBox(
              width: 40,
              child: TextField(
                decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), contentPadding: EdgeInsets.all(4)),
                keyboardType: TextInputType.number,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 11),
                controller: TextEditingController(text: el.fontSize.toInt().toString()),
                onSubmitted: (v) {
                  double? d = double.tryParse(v);
                  if (d != null) { _saveHistory(); setState(() => el.fontSize = d.clamp(4, 200)); }
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        const Text("Alignment", style: TextStyle(fontSize: 11, color: Colors.grey, fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        ToggleButtons(
          isSelected: [el.textAlign == 'left', el.textAlign == 'center', el.textAlign == 'right'],
          onPressed: (idx) { _saveHistory(); setState(() => el.textAlign = ['left', 'center', 'right'][idx]); },
          constraints: const BoxConstraints(minHeight: 30, minWidth: 40),
          children: const [Icon(Icons.format_align_left, size: 16), Icon(Icons.format_align_center, size: 16), Icon(Icons.format_align_right, size: 16)],
        ),
        const SizedBox(height: 12),
        const Text("Text Color", style: TextStyle(fontSize: 11, color: Colors.grey, fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        _buildColorPalette((c) { _saveHistory(); setState(() => el.fontColor = c); }, el.fontColor),
        const SizedBox(height: 10),
        TextField(
          decoration: const InputDecoration(labelText: "Hex Color (0xFF...)", isDense: true, labelStyle: TextStyle(fontSize: 10)),
          style: const TextStyle(fontSize: 11),
          controller: TextEditingController(text: el.fontColor),
          onSubmitted: (v) {
            if (v.startsWith("0xFF") && v.length == 10) { _saveHistory(); setState(() => el.fontColor = v); }
          },
        ),
      ],
    );
  }

  Widget _buildColorPalette(Function(String) onColorSelect, String currentColor) {
    final List<String> colors = [
      "0xFF000000", "0xFFFFFFFF", "0xFF808080", "0xFFF44336", "0xFFE91E63", "0xFF9C27B0", 
      "0xFF2196F3", "0xFF00BCD4", "0xFF4CAF50", "0xFFFFEB3B", "0xFFFF9800", "0xFF795548", 
    ];
    return Wrap(
      spacing: 4, runSpacing: 4,
      children: colors.map((c) => InkWell(
        onTap: () => onColorSelect(c),
        child: Container(
          width: 20, height: 20, 
          decoration: BoxDecoration(
            color: Color(int.parse(c)), 
            shape: BoxShape.circle, 
            border: Border.all(color: currentColor == c ? Colors.blue : Colors.black12, width: currentColor == c ? 2 : 1)
          ),
        ),
      )).toList(),
    );
  }

  Widget _nudgeBtn(IconData icon, VoidCallback onTap) => IconButton(
    visualDensity: VisualDensity.compact,
    icon: Icon(icon, size: 24, color: Colors.blueAccent),
    onPressed: onTap,
  );

  Widget _tinyBtn(IconData icon, VoidCallback onTap) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 1),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: Colors.blue.withOpacity(0.05), borderRadius: BorderRadius.circular(4)),
        child: Icon(icon, size: 14, color: Colors.blueAccent),
      ),
    ),
  );

  Widget _miniInput(String label, double val, Function(double) onChg) => TextField(
    decoration: InputDecoration(labelText: label, isDense: true, border: const OutlineInputBorder()),
    keyboardType: TextInputType.number,
    style: const TextStyle(fontSize: 11),
    controller: TextEditingController(text: val.toInt().toString()),
    onChanged: (v) { double? d = double.tryParse(v); if (d != null) setState(() => onChg(d)); },
  );

  void _addElement(String type) {
    _saveHistory();
    setState(() {
      final el = TemplateElement(
        id: DateTime.now().millisecondsSinceEpoch.toString(), 
        type: type, 
        label: _getDefaultLabel(type),
        side: _showingFront ? 'front' : 'back',
        width: type == 'barcode' ? 120 : (type == 'text' ? 150 : 100), 
        height: type == 'barcode' ? 40 : (type == 'text' ? 25 : 100),
        x: 20, y: 20,
      );
      _designElements.add(el);
      _selectedElement = el;
    });
  }

  String _getDefaultLabel(String type) {
    switch (type) {
      case 'text': return "Sample Text";
      case 'circle_image': return "Round Photo";
      case 'barcode': return "ID Barcode";
      default: return "Photo Field";
    }
  }

  void _startCreationWizard() {
    final nameCtrl = TextEditingController();
    int sides = 1;
    bool isPortrait = true; 
    _frontImageBytes = null;
    _backImageBytes = null;

    showDialog(context: context, builder: (ctx) => StatefulBuilder(builder: (context, setMS) => AlertDialog(
      title: const Text("New ID Template"),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: "Template Name", hintText: "e.g. Student Card 2024")),
            const SizedBox(height: 16),
            const Text("Layout Style", style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
            Row(children: [
              Expanded(child: RadioListTile<bool>(title: const Text("Vertical", style: TextStyle(fontSize: 11)), value: true, groupValue: isPortrait, onChanged: (v)=>setMS(()=>isPortrait=v!))),
              Expanded(child: RadioListTile<bool>(title: const Text("Horizontal", style: TextStyle(fontSize: 11)), value: false, groupValue: isPortrait, onChanged: (v)=>setMS(()=>isPortrait=v!))),
            ]),
            const SizedBox(height: 8),
            const Text("Number of Sides", style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
            Row(children: [
              Expanded(child: RadioListTile<int>(title: const Text("1 Side", style: TextStyle(fontSize: 11)), value: 1, groupValue: sides, onChanged: (v)=>setMS(()=>sides=v!))),
              Expanded(child: RadioListTile<int>(title: const Text("2 Sides", style: TextStyle(fontSize: 11)), value: 2, groupValue: sides, onChanged: (v)=>setMS(()=>sides=v!))),
            ]),
            const Divider(height: 32),
            const Text("Step 1: Front Background", style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.blue)),
            const SizedBox(height: 8),
            InkWell(
              onTap: () => _pickImage(true, setMS), 
              child: Container(
                height: 80, width: double.infinity,
                decoration: BoxDecoration(color: Colors.grey.shade50, border: Border.all(color: Colors.grey.shade300, style: BorderStyle.solid), borderRadius: BorderRadius.circular(8)),
                child: _frontImageBytes == null ? const Icon(Icons.upload_file, color: Colors.grey) : Image.memory(_frontImageBytes!, fit: BoxFit.contain)
              )
            ),
            if (sides == 2) ...[
              const SizedBox(height: 16),
              const Text("Step 2: Back Background", style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.blue)),
              const SizedBox(height: 8),
              InkWell(
                onTap: () => _pickImage(false, setMS), 
                child: Container(
                  height: 80, width: double.infinity,
                  decoration: BoxDecoration(color: Colors.grey.shade50, border: Border.all(color: Colors.grey.shade300, style: BorderStyle.solid), borderRadius: BorderRadius.circular(8)),
                  child: _backImageBytes == null ? const Icon(Icons.upload_file, color: Colors.grey) : Image.memory(_backImageBytes!, fit: BoxFit.contain)
                )
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("Cancel")),
        ElevatedButton(onPressed: () {
          if (nameCtrl.text.isEmpty || _frontImageBytes == null) return;
          if (sides == 2 && _backImageBytes == null) return;
          
          Navigator.pop(ctx);
          setState(() { 
            _isDesigning = true; 
            _tempName = nameCtrl.text; 
            _tempSides = sides; 
            _designElements = []; 
            _selectedElement = null; 
            _history.clear(); 
            _showingFront = true;
            // Standard ID CR80 Ratio is 85.60 x 53.98 mm (~1.58 ratio)
            if (isPortrait) {
              _canvasSize = const Size(320, 505);
            } else {
              _canvasSize = const Size(505, 320);
            }
          });
        }, child: const Text("Create Template")),
      ],
    )));
  }
}