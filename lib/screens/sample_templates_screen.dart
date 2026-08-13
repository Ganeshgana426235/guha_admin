import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';
import '../navigation_sidebar.dart';

// --- Model for Template Elements ---
class TemplateElement {
  String id;
  String type; // 'text', 'image', or 'circle_image'
  String label;
  double borderRadius;
  double x;
  double y;
  double width;
  double height;
  String side; // 'front' or 'back'
  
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
    this.fontSize = 12.0,
    this.fontColor = "0xFF000000",
    this.textAlign = "center",
    this.fontWeightIndex = 3,
    this.fontFamily = "Roboto",
    this.isMultiLine = false,
    this.hasBorder = false,
    this.borderColor = "0xFF000000",
    this.borderThickness = 1.0,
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
    'fontSize': fontSize,
    'fontColor': fontColor,
    'textAlign': textAlign,
    'fontWeightIndex': fontWeightIndex,
    'fontFamily': fontFamily,
    'isMultiLine': isMultiLine,
    'hasBorder': hasBorder,
    'borderColor': borderColor,
    'borderThickness': borderThickness,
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
    fontSize: (map['fontSize'] ?? 12.0).toDouble(),
    fontColor: map['fontColor'] ?? "0xFF000000",
    textAlign: map['textAlign'] ?? "center",
    fontWeightIndex: map['fontWeightIndex'] ?? 3,
    fontFamily: map['fontFamily'] ?? "Roboto",
    isMultiLine: map['isMultiLine'] ?? false,
    hasBorder: map['hasBorder'] ?? false,
    borderColor: map['borderColor'] ?? "0xFF000000",
    borderThickness: (map['borderThickness'] ?? 1.0).toDouble(),
  );

  TemplateElement copy() => TemplateElement.fromMap(toMap());
}

class SampleTemplatesScreen extends StatefulWidget {
  const SampleTemplatesScreen({super.key});

  @override
  State<SampleTemplatesScreen> createState() => _SampleTemplatesScreenState();
}

class _SampleTemplatesScreenState extends State<SampleTemplatesScreen> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseStorage _storage = FirebaseStorage.instance;
  final ImagePicker _picker = ImagePicker();

  // Design State
  bool _isDesigning = false;
  bool _isSaving = false;
  bool _showingFront = true;
  String _tempName = "";
  int _tempSides = 1;
  String _tempCategory = "Student";
  List<TemplateElement> _designElements = [];
  TemplateElement? _selectedElement;
  final List<List<TemplateElement>> _history = [];

  Uint8List? _frontImageBytes;
  Uint8List? _backImageBytes;
  String? _savedFrontUrl;
  String? _savedBackUrl;

  Size _canvasSize = const Size(350, 500); 
  final TransformationController _transformController = TransformationController();
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = "";
  String _selectedFilterCategory = "All";

  final List<String> _categories = [
    "Student",
    "Professional",
    "College",
    "Corporate",
    "Visitor",
    "Healthcare",
    "Event",
    "Others"
  ];

  final List<String> _fontFamilies = [
    "Roboto", "Montserrat", "Open Sans", "Lato", "Oswald", 
    "Raleway", "Poppins", "Merriweather", "Playfair Display", "Nunito",
    "Ubuntu", "Lora", "Quicksand", "Dancing Script", "Pacifico",
    "Bebas Neue", "Arvo", "Kanit", "Josefin Sans", "Anton",
    "Times New Roman", "Satisfy", "Courgette", "Great Vibes"
  ];

  CollectionReference get _collection => _firestore.collection('sample_templates');

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  // --- Designer Logic ---

  void _saveHistory() {
    final snapshot = _designElements.map((e) => e.copy()).toList();
    setState(() {
      _history.add(snapshot);
      if (_history.length > 10) _history.removeAt(0);
    });
  }

  void _undo() {
    if (_history.isEmpty) return;
    setState(() {
      _designElements = _history.removeLast();
      _selectedElement = null;
    });
  }

  Future<void> _pickBackground(bool isFront, StateSetter setModalState) async {
    final XFile? image = await _picker.pickImage(source: ImageSource.gallery);
    if (image != null) {
      final bytes = await image.readAsBytes();
      final decodedImage = await decodeImageFromList(bytes);
      setModalState(() {
        if (isFront) {
          _frontImageBytes = bytes;
          double baseWidth = 400; 
          double ratioHeight = (decodedImage.height / decodedImage.width) * baseWidth;
          _canvasSize = Size(baseWidth, ratioHeight);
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

  Future<void> _deleteSample(String id, String name) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Delete Sample Template"),
        content: Text("Are you sure you want to delete '$name'?"),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text("Cancel")),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text("Delete", style: TextStyle(color: Colors.red))),
        ],
      ),
    );

    if (confirm == true) {
      try {
        DocumentSnapshot doc = await _collection.doc(id).get();
        if (doc.exists) {
          Map<String, dynamic> data = doc.data() as Map<String, dynamic>;
          if (data['frontImageUrl'] != null) await _storage.refFromURL(data['frontImageUrl']).delete().catchError((_){});
          if (data['backImageUrl'] != null) await _storage.refFromURL(data['backImageUrl']).delete().catchError((_){});
        }
        await _collection.doc(id).delete();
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

      String timestamp = DateTime.now().millisecondsSinceEpoch.toString();

      if (_frontImageBytes != null) {
        final ref = _storage.ref().child('sample_templates/front_$timestamp.jpg');
        await ref.putData(_frontImageBytes!);
        fUrl = await ref.getDownloadURL();
      }
      if (_backImageBytes != null) {
        final ref = _storage.ref().child('sample_templates/back_$timestamp.jpg');
        await ref.putData(_backImageBytes!);
        bUrl = await ref.getDownloadURL();
      }

      final data = {
        'name': _tempName,
        'sides': _tempSides,
        'category': _tempCategory,
        'elements': _designElements.map((e) => e.toMap()).toList(),
        'canvasWidth': _canvasSize.width,
        'canvasHeight': _canvasSize.height,
        'frontImageUrl': fUrl,
        'backImageUrl': bUrl,
        'updatedAt': FieldValue.serverTimestamp(),
      };

      await _collection.doc(_tempName).set(data);

      setState(() { 
        _isDesigning = false; 
        _isSaving = false; 
        _history.clear(); 
        _frontImageBytes = null;
        _backImageBytes = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Sample Template Saved!")));
    } catch (e) {
      setState(() => _isSaving = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Error: $e")));
    }
  }

  // --- UI Builders ---

  @override
  Widget build(BuildContext context) {
    if (_isDesigning) return _buildDesignerBoard();

    return LayoutBuilder(builder: (context, constraints) {
      bool isMobile = constraints.maxWidth < 1000;
      int crossAxisCount = constraints.maxWidth > 1200 ? 5 : constraints.maxWidth > 800 ? 3 : 2;

      return Scaffold(
        appBar: AppBar(
          title: const Text("Sample Templates"),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(100),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 4.0),
                  child: TextField(
                    controller: _searchController,
                    onChanged: (val) => setState(() => _searchQuery = val.toLowerCase()),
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
                _buildCategoryFilterBar(),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
        drawer: isMobile ? const NavigationSidebar(currentRoute: '/sample_templates') : null,
        body: Row(
          children: [
            if (!isMobile) const SizedBox(width: 260, child: NavigationSidebar(currentRoute: '/sample_templates')),
            Expanded(
              child: StreamBuilder<QuerySnapshot>(
                stream: _collection.orderBy('updatedAt', descending: true).snapshots(),
                builder: (context, snapshot) {
                  if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
                  
                  final docs = snapshot.data!.docs.where((doc) {
                    final data = doc.data() as Map<String, dynamic>;
                    final name = data['name']?.toString().toLowerCase() ?? "";
                    final cat = data['category'] ?? "Others";
                    
                    final matchesSearch = name.contains(_searchQuery);
                    final matchesCategory = _selectedFilterCategory == "All" || cat == _selectedFilterCategory;
                    
                    return matchesSearch && matchesCategory;
                  }).toList();

                  return GridView.builder(
                    padding: const EdgeInsets.all(16),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: crossAxisCount,
                      childAspectRatio: 0.75,
                      crossAxisSpacing: 16,
                      mainAxisSpacing: 16,
                    ),
                    itemCount: docs.length + 1,
                    itemBuilder: (context, i) {
                      if (i == 0) return _buildAddCard();
                      final doc = docs[i - 1];
                      final data = doc.data() as Map<String, dynamic>;
                      return _buildTemplateItem(doc.id, data);
                    },
                  );
                },
              ),
            ),
          ],
        ),
      );
    });
  }

  Widget _buildCategoryFilterBar() {
    return SizedBox(
      height: 40,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: _categories.length + 1,
        itemBuilder: (context, i) {
          final cat = i == 0 ? "All" : _categories[i - 1];
          final isSelected = _selectedFilterCategory == cat;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: Text(cat, style: TextStyle(fontSize: 12, color: isSelected ? Colors.white : Colors.black87)),
              selected: isSelected,
              onSelected: (s) => setState(() => _selectedFilterCategory = cat),
              selectedColor: Colors.green,
              backgroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: isSelected ? Colors.transparent : Colors.grey.shade300)),
            ),
          );
        },
      ),
    );
  }

  Widget _buildAddCard() => InkWell(
    onTap: _startCreationWizard, 
    child: Card(
      elevation: 0,
      color: Colors.green.withOpacity(0.05), 
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: Colors.green.withOpacity(0.2))),
      child: const Column(
        mainAxisAlignment: MainAxisAlignment.center, 
        children: [
          Icon(Icons.add_photo_alternate, size: 40, color: Colors.green), 
          SizedBox(height: 8), 
          Text("New Sample", style: TextStyle(color: Colors.green, fontWeight: FontWeight.bold, fontSize: 12))
        ]
      )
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
                _tempCategory = data['category'] ?? "Student";
                _designElements = ((data['elements'] ?? []) as List).map((e) => TemplateElement.fromMap(e)).toList();
                _savedFrontUrl = data['frontImageUrl'];
                _savedBackUrl = data['backImageUrl'];
                _canvasSize = Size((data['canvasWidth'] ?? 350.0).toDouble(), (data['canvasHeight'] ?? 500.0).toDouble());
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
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(id, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11), maxLines: 1),
                    Text(data['category'] ?? "Uncategorized", style: const TextStyle(fontSize: 9, color: Colors.green)),
                  ],
                )
              ),
              IconButton(
                visualDensity: VisualDensity.compact, 
                icon: const Icon(Icons.delete_outline, color: Colors.red, size: 18), 
                onPressed: () => _deleteSample(id, data['name'] ?? id)
              ),
            ],
          ),
        )
      ]),
    );
  }

  Widget _buildDesignerBoard() {
    return LayoutBuilder(builder: (context, constraints) {
      bool isMobile = constraints.maxWidth < 950;
      return Scaffold(
        backgroundColor: const Color(0xFF121212),
        appBar: AppBar(
          backgroundColor: Colors.black,
          elevation: 0,
          leading: IconButton(icon: const Icon(Icons.arrow_back, color: Colors.white), onPressed: () => setState(() => _isDesigning = false)),
          title: Text("Designing: $_tempName", style: const TextStyle(color: Colors.white, fontSize: 14)),
          actions: [
            IconButton(
              icon: Icon(Icons.undo, color: _history.isNotEmpty ? Colors.white : Colors.white24), 
              onPressed: _history.isNotEmpty ? _undo : null,
            ),
            if (_tempSides == 2)
              Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8.0),
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(side: const BorderSide(color: Colors.blueAccent)),
                    onPressed: () => setState(() { _showingFront = !_showingFront; _selectedElement = null; }),
                    child: Text(_showingFront ? "To Back" : "To Front", style: const TextStyle(color: Colors.white, fontSize: 11)),
                  ),
                ),
              ),
            IconButton(icon: const Icon(Icons.text_fields, size: 20), onPressed: () => _addElement('text'), tooltip: "Add Text"),
            IconButton(icon: const Icon(Icons.portrait, size: 20), onPressed: () => _addElement('image'), tooltip: "Add Image Area"),
            IconButton(icon: const Icon(Icons.circle_outlined, size: 20), onPressed: () => _addElement('circle_image'), tooltip: "Add Circle Photo"),
            const SizedBox(width: 8),
            ElevatedButton(onPressed: _isSaving ? null : _saveTemplate, child: Text(_isSaving ? "..." : "Save Sample")),
            const SizedBox(width: 10),
          ],
        ),
        body: Row(
          children: [
            if (!isMobile) _buildSidebar(),
            Expanded(
              child: GestureDetector(
                onTap: () => setState(() => _selectedElement = null),
                child: InteractiveViewer(
                  transformationController: _transformController,
                  panEnabled: _selectedElement == null,
                  scaleEnabled: _selectedElement == null,
                  boundaryMargin: const EdgeInsets.all(1000),
                  minScale: 0.1, maxScale: 5.0,
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_showingFront ? "FRONT DESIGN" : "BACK DESIGN", style: const TextStyle(color: Colors.white24, fontWeight: FontWeight.bold, fontSize: 12)),
                        const SizedBox(height: 10),
                        _buildCanvas(isBack: !_showingFront),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    });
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
        boxShadow: const [BoxShadow(color: Colors.black87, blurRadius: 40, spreadRadius: 10)],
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
                  : (el.type != 'text' && el.hasBorder 
                      ? Border.all(color: bColor, width: el.borderThickness) 
                      : null),
                borderRadius: el.type == 'circle_image' ? BorderRadius.circular(2000) : BorderRadius.circular(el.borderRadius),
                color: el.type != 'text' ? Colors.blue.withOpacity(0.1) : Colors.transparent,
              ),
              child: ClipRRect(
                borderRadius: el.type == 'circle_image' ? BorderRadius.circular(2000) : BorderRadius.circular(el.borderRadius),
                child: Align(
                  alignment: _getAlignmentGeometry(el.textAlign),
                  child: el.type == 'text' 
                    ? Text(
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
                      )
                    : Icon(el.type == 'circle_image' ? Icons.circle_outlined : Icons.portrait, color: Colors.blue),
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
    );
  }

  Widget _resizer(TemplateElement el, bool isRight, bool isBottom) {
    return GestureDetector(
      onPanStart: (_) => _saveHistory(),
      onPanUpdate: (d) => _onResizeUpdate(d, el, isRight, isBottom),
      child: Container(
        width: 18, 
        height: 18, 
        decoration: BoxDecoration(color: Colors.blue, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2))
      ),
    );
  }

  Widget _buildSidebar() {
    final currentSide = _showingFront ? 'front' : 'back';
    final sideElements = _designElements.where((el) => el.side == currentSide).toList();

    return Container(
      width: 320, 
      decoration: const BoxDecoration(color: Colors.white, border: Border(right: BorderSide(color: Colors.black12))),
      child: Column(children: [
        const Padding(padding: EdgeInsets.all(16.0), child: Text("SAMPLE PROPERTIES", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13))),
        const Divider(height: 1),
        Expanded(
          child: SingleChildScrollView(
            child: Column(
              children: [
                if (_selectedElement != null) _buildSelectedProperties() 
                else const Padding(padding: EdgeInsets.all(40.0), child: Text("Select element to edit", style: TextStyle(color: Colors.grey, fontSize: 12))),
                const Divider(),
                Padding(padding: const EdgeInsets.all(16), child: Align(alignment: Alignment.centerLeft, child: Text("${currentSide.toUpperCase()} LAYERS", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11)))),
                ...sideElements.map((el) => ListTile(
                  dense: true,
                  selected: _selectedElement == el,
                  leading: Icon(el.type == 'text' ? Icons.text_fields : (el.type == 'circle_image' ? Icons.circle : Icons.portrait), size: 16),
                  title: Text(el.label, style: const TextStyle(fontSize: 12)),
                  onTap: () => setState(() => _selectedElement = el),
                  trailing: IconButton(icon: const Icon(Icons.delete_outline, size: 16), onPressed: () {
                    _saveHistory();
                    setState(() { _designElements.remove(el); _selectedElement = null; });
                  }),
                )),
              ],
            ),
          ),
        ),
      ]),
    );
  }

  Widget _buildSelectedProperties() {
    final el = _selectedElement!;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SizedBox(height: 10),
        const Text("Nudge Position", style: TextStyle(fontSize: 11, color: Colors.grey, fontWeight: FontWeight.bold)),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _nudgeBtn(Icons.keyboard_arrow_left, () { _saveHistory(); setState(() => el.x -= 1); }),
            Column(children: [
                _nudgeBtn(Icons.keyboard_arrow_up, () { _saveHistory(); setState(() => el.y -= 1); }),
                _nudgeBtn(Icons.keyboard_arrow_down, () { _saveHistory(); setState(() => el.y += 1); }),
            ]),
            _nudgeBtn(Icons.keyboard_arrow_right, () { _saveHistory(); setState(() => el.x += 1); }),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          decoration: const InputDecoration(labelText: "Text / Label", isDense: true, border: OutlineInputBorder()),
          style: const TextStyle(fontSize: 13),
          controller: TextEditingController(text: el.label)..selection = TextSelection.collapsed(offset: el.label.length),
          onChanged: (v) => setState(() => el.label = v),
        ),
        if (el.type == 'text') ...[
          const SizedBox(height: 12),
          SwitchListTile(
            dense: true, contentPadding: EdgeInsets.zero,
            title: const Text("Multi-line", style: TextStyle(fontSize: 12)),
            value: el.isMultiLine,
            onChanged: (v) { _saveHistory(); setState(() => el.isMultiLine = v); },
          ),
          _buildTypographyControls(el),
        ] else ...[
          const SizedBox(height: 12),
          SwitchListTile(
            dense: true, contentPadding: EdgeInsets.zero,
            title: const Text("Show Border", style: TextStyle(fontSize: 12)),
            value: el.hasBorder,
            onChanged: (v) { _saveHistory(); setState(() => el.hasBorder = v); },
          ),
          if (el.hasBorder) ...[
            const Text("Thickness", style: TextStyle(fontSize: 11)),
            Slider(value: el.borderThickness.clamp(0.1, 10), min: 0.1, max: 10, onChanged: (v) => setState(() => el.borderThickness = v)),
            _buildColorPalette((c) { _saveHistory(); setState(() => el.borderColor = c); }, el.borderColor),
          ]
        ],
        const SizedBox(height: 10),
        const Text("Rounded Corners", style: TextStyle(fontSize: 11)),
        Slider(value: el.borderRadius.clamp(0, 100), min: 0, max: 100, onChanged: (v) => setState(() => el.borderRadius = v)),
        const SizedBox(height: 40),
      ]),
    );
  }

  Widget _buildTypographyControls(TemplateElement el) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 10),
      DropdownButton<String>(
        value: el.fontFamily, isExpanded: true,
        onChanged: (v) { _saveHistory(); setState(() => el.fontFamily = v!); },
        items: _fontFamilies.map((f) => DropdownMenuItem(value: f, child: Text(f, style: TextStyle(fontFamily: f, fontSize: 13)))).toList(),
      ),
      Row(children: [
        const Text("Size: "),
        Expanded(child: Slider(value: el.fontSize.clamp(4, 100), min: 4, max: 100, onChanged: (v) => setState(() => el.fontSize = v))),
      ]),
      const Text("Alignment"),
      ToggleButtons(
        isSelected: [el.textAlign == 'left', el.textAlign == 'center', el.textAlign == 'right'],
        onPressed: (idx) { _saveHistory(); setState(() => el.textAlign = ['left', 'center', 'right'][idx]); },
        constraints: const BoxConstraints(minHeight: 30, minWidth: 40),
        children: const [Icon(Icons.format_align_left, size: 16), Icon(Icons.format_align_center, size: 16), Icon(Icons.format_align_right, size: 16)],
      ),
      const SizedBox(height: 10),
      _buildColorPalette((c) { _saveHistory(); setState(() => el.fontColor = c); }, el.fontColor),
    ]);
  }

  Widget _buildColorPalette(Function(String) onColorSelect, String currentColor) {
    final List<String> colors = ["0xFF000000", "0xFFFFFFFF", "0xFFF44336", "0xFF2196F3", "0xFF4CAF50", "0xFFFFEB3B"];
    return Wrap(spacing: 6, children: colors.map((c) => InkWell(
      onTap: () => onColorSelect(c),
      child: Container(
        width: 24, height: 24, 
        decoration: BoxDecoration(color: Color(int.parse(c)), shape: BoxShape.circle, border: Border.all(color: currentColor == c ? Colors.blue : Colors.black12, width: currentColor == c ? 2 : 1)),
      ),
    )).toList());
  }

  // --- Helper Methods ---

  TextAlign _getTextAlign(String align) => align == 'left' ? TextAlign.left : (align == 'right' ? TextAlign.right : TextAlign.center);
  Alignment _getAlignmentGeometry(String align) => align == 'left' ? Alignment.centerLeft : (align == 'right' ? Alignment.centerRight : Alignment.center);
  FontWeight _getFontWeight(int index) => [FontWeight.w100, FontWeight.w200, FontWeight.w300, FontWeight.w400, FontWeight.w500, FontWeight.w600, FontWeight.w700, FontWeight.w800, FontWeight.w900][index.clamp(0, 8)];
  
  Widget _nudgeBtn(IconData icon, VoidCallback onTap) => IconButton(visualDensity: VisualDensity.compact, icon: Icon(icon, size: 24, color: Colors.blueAccent), onPressed: onTap);

  void _addElement(String type) {
    _saveHistory();
    setState(() {
      final el = TemplateElement(
        id: DateTime.now().millisecondsSinceEpoch.toString(), 
        type: type, 
        label: type == 'text' ? "New Text" : (type == 'circle_image' ? "Circle Photo" : "Photo Area"),
        side: _showingFront ? 'front' : 'back',
        width: type == 'text' ? 150 : 100, height: type == 'text' ? 30 : 100,
        x: 50, y: 50,
      );
      _designElements.add(el);
      _selectedElement = el;
    });
  }

  void _startCreationWizard() {
    final nameCtrl = TextEditingController();
    int sides = 1;
    String selectedCategory = _categories.first;

    showDialog(context: context, builder: (ctx) => StatefulBuilder(builder: (context, setMS) => AlertDialog(
      title: const Text("New Sample Template"),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: "Template Name")),
            const SizedBox(height: 12),
            const Text("Category", style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
            DropdownButtonFormField<String>(
              value: selectedCategory,
              decoration: const InputDecoration(isDense: true),
              items: _categories.map((c) => DropdownMenuItem(value: c, child: Text(c, style: const TextStyle(fontSize: 14)))).toList(),
              onChanged: (v) => setMS(() => selectedCategory = v!),
            ),
            const SizedBox(height: 12),
            const Text("Sides", style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
            Row(children: [
              Expanded(child: RadioListTile<int>(title: const Text("1 Side", style: TextStyle(fontSize: 12)), value: 1, groupValue: sides, onChanged: (v)=>setMS(()=>sides=v!), contentPadding: EdgeInsets.zero)),
              Expanded(child: RadioListTile<int>(title: const Text("2 Sides", style: TextStyle(fontSize: 12)), value: 2, groupValue: sides, onChanged: (v)=>setMS(()=>sides=v!), contentPadding: EdgeInsets.zero)),
            ]),
            const SizedBox(height: 12),
            const Text("Upload Front Background", style: TextStyle(fontSize: 12)),
            const SizedBox(height: 8),
            InkWell(
              onTap: () => _pickBackground(true, setMS), 
              child: Container(
                height: 120, width: double.infinity,
                decoration: BoxDecoration(border: Border.all(color: Colors.grey.shade300), borderRadius: BorderRadius.circular(8)),
                child: _frontImageBytes == null ? const Icon(Icons.add_a_photo, size: 40, color: Colors.grey) : Image.memory(_frontImageBytes!, fit: BoxFit.contain)
              )
            ),
            if (sides == 2) ...[
              const SizedBox(height: 10),
              const Text("Upload Back Background", style: TextStyle(fontSize: 12)),
              InkWell(
                onTap: () => _pickBackground(false, setMS), 
                child: Container(
                  height: 120, width: double.infinity,
                  decoration: BoxDecoration(border: Border.all(color: Colors.grey.shade300), borderRadius: BorderRadius.circular(8)),
                  child: _backImageBytes == null ? const Icon(Icons.add_a_photo, size: 40, color: Colors.grey) : Image.memory(_backImageBytes!, fit: BoxFit.contain)
                )
              ),
            ]
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("Cancel")),
        ElevatedButton(onPressed: () {
          if (nameCtrl.text.isEmpty || _frontImageBytes == null) return;
          Navigator.pop(ctx);
          setState(() { 
            _isDesigning = true; 
            _tempName = nameCtrl.text; 
            _tempSides = sides; 
            _tempCategory = selectedCategory;
            _designElements = []; 
            _selectedElement = null; 
            _history.clear(); 
            _savedFrontUrl = null;
            _savedBackUrl = null;
          });
        }, child: const Text("Start Design")),
      ],
    )));
  }
}