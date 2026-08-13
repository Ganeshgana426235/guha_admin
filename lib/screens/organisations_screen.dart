import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:http/http.dart' as http;
import 'package:barcode_widget/barcode_widget.dart';
import 'package:archive/archive.dart'; // Added for ZIP Generation
import 'package:file_picker/file_picker.dart'; // Added for Folder Selection
import '../navigation_sidebar.dart';

enum SortOption { numeric, alpha, newest }

class FolderModel {
  final String id;
  final String name;

  FolderModel({required this.id, required this.name});

  factory FolderModel.fromFirestore(DocumentSnapshot doc) {
    Map data = doc.data() as Map;
    return FolderModel(
      id: doc.id,
      name: data['name'] ?? '',
    );
  }
}

// Helper class for handling cross-folder exports
class StudentExportData {
  final DocumentSnapshot doc;
  final String folderName;
  StudentExportData(this.doc, this.folderName);
}

// --- GLOBAL PDF HELPERS (Moved outside to be shared by Main & Layout Editor) ---
pw.Alignment getPdfAlign(String? a) => a == 'left' ? pw.Alignment.centerLeft : a == 'right' ? pw.Alignment.centerRight : pw.Alignment.center;

pw.Widget buildPdfElementContent(Map el, Map<String, dynamic> student, double w, double h, Uint8List? imgBytes) {
  if (el['type'] == 'barcode') {
    final String bData = student[el['label']] ?? "12345678";
    return pw.Container(width: w, height: h, child: pw.BarcodeWidget(barcode: pw.Barcode.code128(), data: bData, drawText: false));
  }
  if (el['type'].contains('image')) {
    final double r = el['type'] == 'circle_image' ? 2000 : (el['borderRadius'] ?? 0).toDouble();
    return pw.Container(
      width: w, height: h,
      decoration: pw.BoxDecoration(
        borderRadius: pw.BorderRadius.circular(r),
        border: el['hasBorder'] == true ? pw.Border.all(color: PdfColor.fromInt(int.parse(el['borderColor'] ?? "0xFF000000")), width: (el['borderThickness'] ?? 1).toDouble()) : null,
      ),
      child: imgBytes == null ? null : pw.ClipRRect(horizontalRadius: r, verticalRadius: r, child: pw.Image(pw.MemoryImage(imgBytes), fit: pw.BoxFit.fill)),
    );
  }
  final val = student[el['label']]?.toString() ?? "";
  final weight = (el['fontWeightIndex'] ?? 3) >= 4 ? pw.FontWeight.bold : pw.FontWeight.normal;
  return pw.Container(width: w, height: h, child: pw.Align(alignment: getPdfAlign(el['textAlign']), child: pw.FittedBox(child: pw.Text(val, style: pw.TextStyle(fontSize: (el['fontSize'] ?? 12).toDouble(), color: PdfColor.fromInt(int.parse(el['fontColor'] ?? "0xFF000000")), fontWeight: weight)))));
}

pw.Widget buildPdfIdCard(Map<String, dynamic> student, Map<String, dynamic> template, Uint8List? bg, Map<String, Uint8List> images, String side, double rotation) {
  final elements = (template['elements'] as List).where((el) => (el['side'] ?? 'front') == side).toList();
  final double canvasW = (template['canvasWidth'] ?? 320.0).toDouble();
  final double canvasH = (template['canvasHeight'] ?? 505.0).toDouble();

  return pw.FittedBox(
    fit: pw.BoxFit.contain,
    child: pw.Transform.rotate(
      angle: rotation,
      child: pw.Container(
        width: canvasW, height: canvasH,
        decoration: pw.BoxDecoration(
          color: PdfColors.white,
          image: bg != null ? pw.DecorationImage(image: pw.MemoryImage(bg), fit: pw.BoxFit.fill) : null,
        ),
        child: pw.Stack(children: elements.map((el) {
          final double x = (el['x'] ?? 0.0).toDouble();
          final double y = (el['y'] ?? 0.0).toDouble();
          final double w = (el['width'] ?? 1.0).toDouble();
          final double h = (el['height'] ?? 1.0).toDouble();
          final double elRot = (el['rotation'] ?? 0.0).toDouble() * math.pi / 180;

          return pw.Positioned(
            left: x, top: y,
            child: pw.Transform.rotate(
              angle: elRot,
              child: buildPdfElementContent(el, student, w, h, images[el['label']])
            )
          );
        }).toList()),
      ),
    ),
  );
}


class OrganisationsScreen extends StatefulWidget {
  const OrganisationsScreen({super.key});

  @override
  State<OrganisationsScreen> createState() => _OrganisationsScreenState();
}

class _OrganisationsScreenState extends State<OrganisationsScreen> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseStorage _storage = FirebaseStorage.instance;
  
  // Navigation State
  String? _selectedOrgId;
  String? _currentFolderId;
  String? _currentFolderName;
  List<Map<String, String>> _navStack = []; 
  
  // Selection State
  final Set<String> _selectedFolderIds = {}; // For multi-folder export at Org level
  final Set<String> _selectedStudentIds = {};
  List<DocumentSnapshot> _currentStudentDocs = [];

  // Template State for selected Organisation (Applied to all its folders)
  Map<String, dynamic>? _orgTemplateData;
  String? _orgTemplateId;

  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _dirSearchCtrl = TextEditingController();
  
  String _orgSearchQuery = "";
  String _dirSearchQuery = "";
  bool _isLoading = false;
  SortOption _currentSort = SortOption.numeric;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _searchCtrl.dispose();
    _dirSearchCtrl.dispose();
    super.dispose();
  }

  // --- NAVIGATION LOGIC ---

  void _goBack() {
    _selectedStudentIds.clear();
    _selectedFolderIds.clear();
    if (_navStack.isEmpty) {
      if (_selectedOrgId != null) {
        setState(() {
          _selectedOrgId = null;
          _orgTemplateId = null;
          _orgTemplateData = null;
          _dirSearchCtrl.clear();
          _dirSearchQuery = "";
        });
      }
    } else {
      setState(() {
        var last = _navStack.removeLast();
        if (last['type'] == 'folder') {
          _currentFolderId = null;
          _currentFolderName = null;
          _dirSearchCtrl.clear();
          _dirSearchQuery = "";
        } else if (last['type'] == 'org') {
          _selectedOrgId = null;
          _orgTemplateId = null;
          _orgTemplateData = null;
        }
      });
    }
  }

  // --- ACTIONS ---

  int _compareNatural(String a, String b) {
    final intA = int.tryParse(a.replaceAll(RegExp(r'[^0-9]'), ''));
    final intB = int.tryParse(b.replaceAll(RegExp(r'[^0-9]'), ''));
    if (intA != null && intB != null) return intA.compareTo(intB);
    return a.toLowerCase().compareTo(b.toLowerCase());
  }

  Future<void> _addOrganisation() async {
    String name = _nameCtrl.text.trim();
    if (name.isEmpty) return;
    setState(() => _isLoading = true);
    try {
      await _firestore.collection('organisation').doc(name).set({
        'name': name,
        'templateId': null,
        'createdAt': FieldValue.serverTimestamp(),
      });
      _nameCtrl.clear();
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Error: $e")));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _addFolder() async {
    final folderNameCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("New Folder"),
        content: TextField(controller: folderNameCtrl, decoration: const InputDecoration(hintText: "Folder Name"), autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("Cancel")),
          ElevatedButton(
            onPressed: () async {
              String name = folderNameCtrl.text.trim();
              if (name.isNotEmpty) {
                Navigator.pop(ctx);
                await _firestore.collection('organisation').doc(_selectedOrgId).collection('folders').add({
                  'name': name,
                  'createdAt': FieldValue.serverTimestamp(),
                });
              }
            },
            child: const Text("Create"),
          )
        ],
      ),
    );
  }

  Future<void> _loadOrganisationTemplate(String orgId) async {
    try {
      final doc = await _firestore.collection('organisation').doc(orgId).get();
      if (doc.exists) {
        final tId = (doc.data() as Map<String, dynamic>)['templateId'];
        if (tId != null) {
          final tDoc = await _firestore.collection('templates').doc(tId).get();
          if (tDoc.exists) {
            setState(() {
              _orgTemplateId = tId;
              _orgTemplateData = tDoc.data() as Map<String, dynamic>;
            });
            return;
          }
        }
      }
      setState(() {
        _orgTemplateId = null;
        _orgTemplateData = null;
      });
    } catch (e) { debugPrint("Org Template Load Error: $e"); }
  }

  // --- USER DETAILS DIALOG ---

  void _showUserDetails(String ownerNumber) async {
    if (ownerNumber.isEmpty) return;
    
    showDialog(
      context: context,
      builder: (ctx) => FutureBuilder<DocumentSnapshot>(
        future: _firestore.collection('users').doc(ownerNumber).get(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (!snapshot.hasData || !snapshot.data!.exists) {
            return AlertDialog(
              title: const Text("User Not Found"),
              content: const Text("The creator's profile data is no longer available."),
              actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("OK"))],
            );
          }

          final data = snapshot.data!.data() as Map<String, dynamic>;
          final String name = data['name'] ?? 'Anonymous';
          final String phone = data['phoneNumber'] ?? ownerNumber;
          final String? email = data['email'];
          final String? address = data['address'];
          final String? img = data['profileImageUrl'];

          return AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            contentPadding: EdgeInsets.zero,
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 30),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(colors: [Color(0xFF2563EB), Color(0xFF1E40AF)]),
                    borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
                  ),
                  child: Center(
                    child: CircleAvatar(
                      radius: 50,
                      backgroundColor: Colors.white,
                      backgroundImage: (img != null && img.isNotEmpty) ? NetworkImage(img) : null,
                      child: (img == null || img.isEmpty) ? const Icon(Icons.person, size: 50, color: Colors.blue) : null,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    children: [
                      Text(name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 20),
                      _userInfoRow(Icons.phone, "Phone", phone),
                      if (email != null && email.isNotEmpty) ...[
                        const Divider(),
                        _userInfoRow(Icons.email, "Email", email),
                      ],
                      if (address != null && address.isNotEmpty) ...[
                        const Divider(),
                        _userInfoRow(Icons.location_on, "Address", address),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("Close")),
            ],
          );
        },
      ),
    );
  }

  Widget _userInfoRow(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: Colors.blueAccent),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(fontSize: 11, color: Colors.grey, fontWeight: FontWeight.bold)),
                Text(value, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
              ],
            ),
          )
        ],
      ),
    );
  }

  // --- ADVANCED PDF & HD EXPORT ENGINE ---

  void _showExportOptionsDialog({required bool isFolderLevel}) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Export Options"),
        content: const Text("Choose how you want to export the selected ID cards:"),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          ElevatedButton.icon(
            onPressed: () {
              Navigator.pop(ctx);
              _startExportWorkflow(isFolderLevel: isFolderLevel, isGridPdf: true);
            },
            icon: const Icon(Icons.picture_as_pdf),
            label: const Text("A4 Grid PDF (For Printing)"),
          ),
          const SizedBox(height: 8),
          ElevatedButton.icon(
            onPressed: () {
              Navigator.pop(ctx);
              _startExportWorkflow(isFolderLevel: isFolderLevel, isGridPdf: false);
            },
            icon: const Icon(Icons.folder_zip),
            label: const Text("Download HD Images (ZIP Folder)"),
          ),
        ],
      ),
    );
  }

  Future<Map<String, dynamic>?> _askRotationDialog(bool isGridPdf) async {
    double tempFront = 0;
    double tempBack = 0;
    bool tempLandscape = false;
    bool isTwoSided = (_orgTemplateData!['sides'] ?? 1) == 2;

    return showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text("Export Settings"),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (isGridPdf) ...[
                    const Text("Page Orientation:", style: TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    DropdownButton<bool>(
                      isExpanded: true,
                      value: tempLandscape,
                      items: const [
                        DropdownMenuItem(value: false, child: Text("Portrait (For Horizontal Cards)")),
                        DropdownMenuItem(value: true, child: Text("Landscape (For Vertical Cards)")),
                      ],
                      onChanged: (v) => setDialogState(() => tempLandscape = v!),
                    ),
                    const SizedBox(height: 16),
                  ],
                  const Text("Select Rotation for Card Sides:", style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 16),
                  const Text("Front Side Rotation", style: TextStyle(fontSize: 12, color: Colors.grey)),
                  DropdownButton<double>(
                    isExpanded: true,
                    value: tempFront,
                    items: const [
                      DropdownMenuItem(value: 0, child: Text("None (0°)")),
                      DropdownMenuItem(value: math.pi / 2, child: Text("90° Right")),
                      DropdownMenuItem(value: math.pi, child: Text("180°")),
                      DropdownMenuItem(value: 3 * math.pi / 2, child: Text("90° Left (270°)")),
                    ],
                    onChanged: (v) => setDialogState(() => tempFront = v!),
                  ),
                  if (isTwoSided) ...[
                    const SizedBox(height: 16),
                    const Text("Back Side Rotation", style: TextStyle(fontSize: 12, color: Colors.grey)),
                    DropdownButton<double>(
                      isExpanded: true,
                      value: tempBack,
                      items: const [
                        DropdownMenuItem(value: 0, child: Text("None (0°)")),
                        DropdownMenuItem(value: math.pi / 2, child: Text("90° Right")),
                        DropdownMenuItem(value: math.pi, child: Text("180°")),
                        DropdownMenuItem(value: 3 * math.pi / 2, child: Text("90° Left (270°)")),
                      ],
                      onChanged: (v) => setDialogState(() => tempBack = v!),
                    ),
                  ],
                  const SizedBox(height: 12),
                  const Text("Note: You will be able to adjust layout/spacing on the next screen.", style: TextStyle(fontSize: 11, fontStyle: FontStyle.italic)),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("Cancel")),
              ElevatedButton(onPressed: () => Navigator.pop(ctx, {'front': tempFront, 'back': tempBack, 'landscape': tempLandscape}), child: const Text("Continue")),
            ],
          ),
        );
      }
    );
  }

  Future<void> _startExportWorkflow({required bool isFolderLevel, required bool isGridPdf}) async {
    if (_orgTemplateData == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Link an organisation template first.")));
      return;
    }

    setState(() => _isLoading = true);
    List<StudentExportData> allExportData = [];

    try {
      if (isFolderLevel) {
        // Fetch selected students from the current folder
        final selectedDocs = _currentStudentDocs.where((d) => _selectedStudentIds.contains(d.id)).toList();
        final fName = _currentFolderName ?? "Folder";
        allExportData = selectedDocs.map((d) => StudentExportData(d, fName)).toList();
      } else {
        // Fetch all students from all selected folders
        for (String fId in _selectedFolderIds) {
          final folderDoc = await _firestore.collection('organisation').doc(_selectedOrgId).collection('folders').doc(fId).get();
          final fName = (folderDoc.data() as Map?)?['name'] ?? fId;
          
          final snap = await _firestore.collection('organisation').doc(_selectedOrgId).collection('folders').doc(fId).collection('students').get();
          allExportData.addAll(snap.docs.map((d) => StudentExportData(d, fName)));
        }
      }
    } catch (e) {
      debugPrint("Export Data Fetch Error: $e");
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Error fetching data: $e")));
      setState(() => _isLoading = false);
      return;
    }

    setState(() => _isLoading = false);

    if (allExportData.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("No records found to export.")));
      return;
    }

    final rotationResult = await _askRotationDialog(isGridPdf);
    if (rotationResult != null) {
      if (isGridPdf) {
        // Open the Interactive Layout Editor instead of directly blindly generating
        if (mounted) {
          Navigator.push(context, MaterialPageRoute(
            builder: (ctx) => _PdfLayoutEditor(
              exportData: allExportData,
              templateData: _orgTemplateData!,
              rotFront: rotationResult['front']!,
              rotBack: rotationResult['back']!,
              isLandscape: rotationResult['landscape']!,
            ),
          ));
        }
      } else {
        await _downloadHDImages(allExportData, rotationResult['front']!, rotationResult['back']!);
      }
    }
  }

  Future<void> _downloadHDImages(List<StudentExportData> exportData, double rotFront, double rotBack) async {
    // Progress Trackers for real-time UI updates
    ValueNotifier<int> progressCount = ValueNotifier(0);
    ValueNotifier<String> progressStatus = ValueNotifier("Preparing environment...");

    // Show Progress Dialog
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        content: ValueListenableBuilder<int>(
          valueListenable: progressCount,
          builder: (context, count, child) => ValueListenableBuilder<String>(
            valueListenable: progressStatus,
            builder: (context, status, child) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CircularProgressIndicator(),
                const SizedBox(height: 20),
                Text("$count / ${exportData.length} Cards Processed", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                const SizedBox(height: 8),
                Text(status, style: const TextStyle(fontSize: 13, color: Colors.grey), textAlign: TextAlign.center),
              ],
            ),
          ),
        ),
      ),
    );

    try {
      Uint8List? bgFront;
      Uint8List? bgBack;
      bool isTwoSided = (_orgTemplateData!['sides'] ?? 1) == 2;

      progressStatus.value = "Fetching Template Backgrounds...";
      List<Future> bgFutures = [];
      if (_orgTemplateData!['frontImageUrl'] != null) {
        bgFutures.add(http.get(Uri.parse(_orgTemplateData!['frontImageUrl'])).then((resp) {
          if (resp.statusCode == 200) bgFront = resp.bodyBytes;
        }));
      }
      if (isTwoSided && _orgTemplateData!['backImageUrl'] != null) {
        bgFutures.add(http.get(Uri.parse(_orgTemplateData!['backImageUrl'])).then((resp) {
          if (resp.statusCode == 200) bgBack = resp.bodyBytes;
        }));
      }
      await Future.wait(bgFutures);

      final archive = Archive(); // Create ZIP Archive
      final double canvasW = (_orgTemplateData!['canvasWidth'] ?? 320.0).toDouble();
      final double canvasH = (_orgTemplateData!['canvasHeight'] ?? 505.0).toDouble();

      for (var student in exportData) {
        final data = student.doc.data() as Map<String, dynamic>;
        final String folderName = student.folderName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
        final String studentName = (data['name'] ?? 'Unknown').replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
        final docId = student.doc.id;

        progressStatus.value = "Downloading elements for $studentName...";
        
        // Load images for this specific student concurrently for speed
        Map<String, Uint8List> images = {};
        List<Future> elementFutures = [];
        for (var el in _orgTemplateData!['elements']) {
          if (el['type'].contains('image') && data[el['label']]?.startsWith('http') == true) {
            elementFutures.add(http.get(Uri.parse(data[el['label']])).then((resp) {
              if (resp.statusCode == 200) images[el['label']] = resp.bodyBytes;
            }));
          }
        }
        await Future.wait(elementFutures);

        progressStatus.value = "Rendering HD Raster for $studentName...";
        final singlePdf = pw.Document();
        singlePdf.addPage(pw.Page(
          pageFormat: PdfPageFormat(canvasW, canvasH),
          margin: pw.EdgeInsets.zero,
          build: (pw.Context context) => buildPdfIdCard(data, _orgTemplateData!, bgFront, images, 'front', rotFront)
        ));
        if (isTwoSided) {
          singlePdf.addPage(pw.Page(
            pageFormat: PdfPageFormat(canvasW, canvasH),
            margin: pw.EdgeInsets.zero,
            build: (pw.Context context) => buildPdfIdCard(data, _orgTemplateData!, bgBack, images, 'back', rotBack)
          ));
        }

        // Rasterize to high quality PNGs and add to Archive
        int pageIdx = 1;
        await for (var page in Printing.raster(await singlePdf.save(), pages: isTwoSided ? [0, 1] : [0], dpi: 300)) {
          final imgBytes = await page.toPng();
          final sideStr = pageIdx == 1 ? 'Front' : 'Back';
          
          // This organizes it inside the ZIP as: OrganisationName / FolderName / StudentName_ID_Side.png
          final fileName = '$_selectedOrgId/$folderName/${studentName}_${docId}_$sideStr.png';
          archive.addFile(ArchiveFile(fileName, imgBytes.length, imgBytes));
          pageIdx++;
        }
        
        progressCount.value++;
        await Future.delayed(const Duration(milliseconds: 10)); // Yield thread for smooth UI update
      }

      progressStatus.value = "Compressing to ZIP...\nThis may take a moment. Please wait.";
      await Future.delayed(const Duration(milliseconds: 50)); // Allow UI to render before blocking ZIP encode

      // Encode the archive to bytes
      final zipData = ZipEncoder().encode(archive);
      if (zipData == null) throw Exception("Failed to encode ZIP file");
      final zipBytesUint8 = Uint8List.fromList(zipData);

      if (kIsWeb) {
        // Trigger web download directly from cross_file's XFile
        final xFile = XFile.fromData(zipBytesUint8, mimeType: 'application/zip', name: '${_selectedOrgId}_HDCards.zip');
        await xFile.saveTo('${_selectedOrgId}_HDCards.zip');
        
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text("Downloading ${exportData.length} HD templates as ZIP archive..."),
            duration: const Duration(seconds: 4),
          ));
        }
      } else {
        progressStatus.value = "Please select where to save the ZIP file...";

        // Temporarily ask user to pick save location using file_picker
        String? outputFile = await FilePicker.saveFile(
          dialogTitle: 'Save HD Cards ZIP',
          fileName: '${_selectedOrgId}_HDCards.zip',
          type: FileType.custom,
          allowedExtensions: ['zip'],
        );

        if (outputFile == null) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text("Download cancelled by user."),
            ));
          }
          return;
        }

        // On some Android devices, saveFile might not add the extension
        if (!outputFile.toLowerCase().endsWith('.zip')) {
          outputFile += '.zip';
        }

        progressStatus.value = "Saving file to chosen location...";
        final zipFile = File(outputFile);
        await zipFile.writeAsBytes(zipBytesUint8);

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text("Successfully saved ${exportData.length} HD templates as ZIP to $outputFile"),
            duration: const Duration(seconds: 5),
          ));
        }
      }
    } catch (e) {
      debugPrint("HD Download Error: $e");
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Download Failed: $e")));
    } finally {
      if (mounted) Navigator.pop(context); // Close Progress Dialog
    }
  }

  // --- UI COMPONENTS ---

  void _showCurrentTemplatePreview() {
    if (_orgTemplateData == null) {
      _changeTemplateWorkflow();
      return;
    }
    showDialog(
      context: context,
      builder: (ctx) => Scaffold(
        backgroundColor: const Color(0xFF0F172A),
        appBar: AppBar(
          backgroundColor: Colors.black,
          title: const Text("Organisation Template", style: TextStyle(color: Colors.white, fontSize: 16)),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                _changeTemplateWorkflow();
              },
              child: const Text("CHANGE", style: TextStyle(color: Colors.blueAccent, fontWeight: FontWeight.bold)),
            )
          ],
        ),
        body: Center(child: _StaticPreview(templateData: _orgTemplateData!)),
      )
    );
  }

  Future<void> _changeTemplateWorkflow() async {
    String templateSearchQuery = "";
    final selectedTemplateId = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => StatefulBuilder(
        builder: (context, setPickerState) => Container(
          height: MediaQuery.of(context).size.height * 0.8,
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              const Text("Select Template for Organisation", style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 16),
              TextField(
                onChanged: (v) => setPickerState(() => templateSearchQuery = v),
                decoration: InputDecoration(hintText: "Search templates...", prefixIcon: const Icon(Icons.search), border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: StreamBuilder<QuerySnapshot>(
                  stream: _firestore.collection('templates').snapshots(),
                  builder: (context, snapshot) {
                    if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
                    final docs = snapshot.data!.docs.where((d) => d.id.toLowerCase().contains(templateSearchQuery.toLowerCase())).toList();
                    return ListView.builder(
                      itemCount: docs.length,
                      itemBuilder: (context, i) => ListTile(
                        leading: Container(width: 40, height: 40, decoration: BoxDecoration(borderRadius: BorderRadius.circular(4), image: DecorationImage(image: NetworkImage(docs[i]['frontImageUrl'] ?? ""), fit: BoxFit.cover))),
                        title: Text(docs[i].id),
                        onTap: () => Navigator.pop(ctx, docs[i].id),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (selectedTemplateId == null) return;

    try {
      final tDoc = await _firestore.collection('templates').doc(selectedTemplateId).get();
      final tData = tDoc.data() as Map<String, dynamic>;

      if (mounted) {
        final bool? confirm = await showDialog<bool>(
          context: context,
          builder: (ctx) => Scaffold(
            backgroundColor: const Color(0xFF0F172A),
            appBar: AppBar(backgroundColor: Colors.black, title: const Text("Confirm Linked Design", style: TextStyle(color: Colors.white, fontSize: 16))),
            body: Column(
              children: [
                Expanded(child: Center(child: _StaticPreview(templateData: tData))),
                Container(
                  padding: const EdgeInsets.all(20),
                  color: Colors.black,
                  child: Row(children: [
                    Expanded(child: TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text("CANCEL", style: TextStyle(color: Colors.white)))),
                    Expanded(child: ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text("LINK TO ORGANISATION"))),
                  ]),
                )
              ],
            ),
          )
        );

        if (confirm == true) {
          await _firestore.collection('organisation').doc(_selectedOrgId).update({'templateId': selectedTemplateId});
          setState(() {
            _orgTemplateId = selectedTemplateId;
            _orgTemplateData = tData;
          });
        }
      }
    } catch (e) { debugPrint("Template Swap Error: $e"); }
  }

  Future<void> _deleteStudent(String rollNo, Map<String, dynamic> data) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text("Delete ID #$rollNo?"),
        content: const Text("This will permanently remove the record and all associated images from storage."),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text("Cancel")),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text("Delete Record", style: TextStyle(color: Colors.red))),
        ],
      ),
    );

    if (confirm == true) {
      setState(() => _isLoading = true);
      try {
        final elements = _orgTemplateData?['elements'] ?? [];
        for (var el in elements) {
          if (el['type'].contains('image')) {
            String? url = data[el['label']];
            if (url != null && url.toString().contains('firebasestorage')) {
              try { await _storage.refFromURL(url).delete(); } catch (_) {}
            }
          }
        }
        await _firestore.collection('organisation').doc(_selectedOrgId).collection('folders').doc(_currentFolderId).collection('students').doc(rollNo).delete();
      } finally { setState(() => _isLoading = false); }
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      bool isMobile = constraints.maxWidth < 900;
      return PopScope(
        canPop: _selectedOrgId == null && _navStack.isEmpty,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop) _goBack();
        },
        child: Scaffold(
          drawer: isMobile ? const NavigationSidebar(currentRoute: '/organisations') : null,
          body: Row(
            children: [
              if (!isMobile) const SizedBox(width: 260, child: NavigationSidebar(currentRoute: '/organisations')),
              Expanded(
                child: Column(
                  children: [
                    _buildTopBar(isMobile),
                    Expanded(
                      child: _selectedOrgId == null 
                        ? _buildOrgList() 
                        : (_currentFolderId == null ? _buildFolderList() : _buildStudentList()),
                    ),
                  ],
                ),
              ),
            ],
          ),
          floatingActionButton: _buildFAB(),
        ),
      );
    });
  }

  Widget? _buildFAB() {
    if (_selectedOrgId == null) {
      return FloatingActionButton(onPressed: _showAddOrgDialog, child: const Icon(Icons.add), tooltip: "Add Organisation");
    } else if (_currentFolderId == null) {
      // Show Export if Folders are Selected
      if (_selectedFolderIds.isNotEmpty) {
        return FloatingActionButton.extended(
          onPressed: _isLoading ? null : () => _showExportOptionsDialog(isFolderLevel: false),
          backgroundColor: Colors.blueAccent,
          icon: _isLoading ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2)) : const Icon(Icons.download),
          label: Text("Export (${_selectedFolderIds.length} Folders)"),
        );
      }
      return FloatingActionButton(onPressed: _addFolder, backgroundColor: Colors.amber, child: const Icon(Icons.create_new_folder), tooltip: "New Folder");
    } else if (_selectedStudentIds.isNotEmpty) {
      // Show Export if Students are Selected
      return FloatingActionButton.extended(
        onPressed: _isLoading ? null : () => _showExportOptionsDialog(isFolderLevel: true),
        backgroundColor: Colors.blueAccent,
        icon: _isLoading ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2)) : const Icon(Icons.download),
        label: Text("Export (${_selectedStudentIds.length} IDs)"),
      );
    }
    return null;
  }

  Widget _buildTopBar(bool isMobile) {
    String title = "Organisations";
    if (_selectedOrgId != null) {
      title = _selectedOrgId!;
      if (_currentFolderName != null) title = _currentFolderName!;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: const BoxDecoration(color: Colors.white, border: Border(bottom: BorderSide(color: Colors.black12))),
      child: Row(
        children: [
          if (_selectedOrgId != null) 
            IconButton(icon: const Icon(Icons.arrow_back_ios, size: 18), onPressed: _goBack)
          else if (isMobile)
            Builder(
              builder: (context) => IconButton(
                icon: const Icon(Icons.menu),
                onPressed: () => Scaffold.of(context).openDrawer(),
              ),
            ),
          
          const SizedBox(width: 8),
          Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const Spacer(),
          if (_selectedOrgId != null) ...[
            if (_currentFolderId != null) 
              PopupMenuButton<SortOption>(
                icon: const Icon(Icons.sort, color: Colors.blueAccent),
                onSelected: (opt) => setState(() => _currentSort = opt),
                itemBuilder: (ctx) => [
                  const PopupMenuItem(value: SortOption.numeric, child: Text("Sort: Roll No (Numeric)")),
                  const PopupMenuItem(value: SortOption.alpha, child: Text("Sort: Name (A-Z)")),
                  const PopupMenuItem(value: SortOption.newest, child: Text("Sort: Insertion (Newest)")),
                ],
              ),
            const SizedBox(width: 8),
            InkWell(
              onTap: _showCurrentTemplatePreview,
              child: Container(
                width: 40, height: 55,
                decoration: BoxDecoration(
                  color: Colors.grey[200],
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: Colors.blue, width: 2),
                  image: _orgTemplateData != null ? DecorationImage(image: NetworkImage(_orgTemplateData!['frontImageUrl'] ?? ""), fit: BoxFit.cover) : null,
                ),
                child: _orgTemplateData == null ? const Icon(Icons.style, size: 20, color: Colors.blue) : null,
              ),
            ),
          ]
        ],
      ),
    );
  }

  Widget _buildOrgList() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16.0),
          child: TextField(
            controller: _searchCtrl,
            onChanged: (v) => setState(() => _orgSearchQuery = v),
            decoration: InputDecoration(hintText: "Search Organisations...", prefixIcon: const Icon(Icons.search), filled: true, fillColor: Colors.grey[50], border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none)),
          ),
        ),
        Expanded(
          child: StreamBuilder<QuerySnapshot>(
            stream: _firestore.collection('organisation').snapshots(),
            builder: (context, snapshot) {
              if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
              final docs = snapshot.data!.docs.where((d) => d.id.toLowerCase().contains(_orgSearchQuery.toLowerCase())).toList();
              return ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: docs.length,
                itemBuilder: (context, i) => _buildOrgCard(docs[i]),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildOrgCard(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;
    final String orgName = doc.id;
    final String ownerNumber = data['ownerNumber'] ?? "";
    final Timestamp? createdTS = data['createdAt'] as Timestamp?;
    String dateStr = "Unknown Date";
    if (createdTS != null) {
      DateTime dt = createdTS.toDate();
      dateStr = "${dt.day}/${dt.month}/${dt.year}";
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.04), blurRadius: 12, offset: const Offset(0, 4))],
      ),
      child: Column(
        children: [
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            leading: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: Colors.blue.shade50, borderRadius: BorderRadius.circular(12)),
              child: const Icon(Icons.business, color: Color(0xFF2563EB), size: 28),
            ),
            title: Text(orgName, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 4),
                Row(
                  children: [
                    const Text("Created: ", style: TextStyle(fontSize: 12, color: Colors.grey)),
                    Text(dateStr, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.grey)),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    const Text("By: ", style: TextStyle(fontSize: 12, color: Colors.grey)),
                    GestureDetector(
                      onTap: () => _showUserDetails(ownerNumber),
                      child: ownerNumber.isEmpty 
                        ? const Text("Unknown Creator", style: TextStyle(fontSize: 12, color: Colors.grey, fontWeight: FontWeight.bold))
                        : StreamBuilder<DocumentSnapshot>(
                            stream: _firestore.collection('users').doc(ownerNumber).snapshots(),
                            builder: (ctx, snap) {
                              final Map<String, dynamic>? userData = snap.data?.data() as Map<String, dynamic>?;
                              String ownerName = userData?['name'] ?? "Unknown";
                              String ownerPhone = userData?['phoneNumber'] ?? ownerNumber;
                              return Text(
                                "$ownerName ($ownerPhone)", 
                                style: const TextStyle(fontSize: 12, color: Colors.blue, fontWeight: FontWeight.bold, decoration: TextDecoration.underline)
                              );
                            },
                          ),
                    ),
                  ],
                )
              ],
            ),
            onTap: () {
              setState(() => _selectedOrgId = orgName);
              _loadOrganisationTemplate(orgName);
            },
          ),
          const Divider(height: 1, indent: 20, endIndent: 20),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _OrgQuickStats(orgId: orgName, firestore: _firestore),
                ElevatedButton(
                  onPressed: () {
                    setState(() => _selectedOrgId = orgName);
                    _loadOrganisationTemplate(orgName);
                  },
                  style: ElevatedButton.styleFrom(
                    elevation: 0,
                    backgroundColor: Colors.blue.shade50,
                    foregroundColor: const Color(0xFF2563EB),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  child: const Text("Manage Folder →", style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          )
        ],
      ),
    );
  }

  Widget _buildFolderList() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16.0),
          child: StreamBuilder<QuerySnapshot>(
            stream: _firestore.collection('organisation').doc(_selectedOrgId).collection('folders').snapshots(),
            builder: (context, snapshot) {
              final docs = snapshot.data?.docs.where((d) => (d.data() as Map)['name'].toString().toLowerCase().contains(_dirSearchQuery.toLowerCase())).toList() ?? [];
              return Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _dirSearchCtrl,
                      onChanged: (v) => setState(() => _dirSearchQuery = v),
                      decoration: InputDecoration(hintText: "Search Folders...", prefixIcon: const Icon(Icons.search), filled: true, fillColor: Colors.grey[50], border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (docs.isNotEmpty)
                    TextButton.icon(
                      onPressed: () => setState(() {
                        if (_selectedFolderIds.length == docs.length) _selectedFolderIds.clear();
                        else _selectedFolderIds.addAll(docs.map((d) => d.id));
                      }),
                      icon: Icon(_selectedFolderIds.length == docs.length ? Icons.check_box : Icons.check_box_outline_blank),
                      label: const Text("All"),
                    )
                ],
              );
            }
          ),
        ),
        Expanded(
          child: StreamBuilder<QuerySnapshot>(
            stream: _firestore.collection('organisation').doc(_selectedOrgId).collection('folders').snapshots(),
            builder: (context, snapshot) {
              if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
              final docs = snapshot.data!.docs.where((d) => (d.data() as Map)['name'].toString().toLowerCase().contains(_dirSearchQuery.toLowerCase())).toList();
              
              if (docs.isEmpty) return const Center(child: Text("No folders found."));
              
              return ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: docs.length,
                itemBuilder: (context, i) {
                  final folder = FolderModel.fromFirestore(docs[i]);
                  bool isSelected = _selectedFolderIds.contains(folder.id);
                  
                  return FutureBuilder<AggregateQuerySnapshot>(
                    future: _firestore.collection('organisation').doc(_selectedOrgId).collection('folders').doc(folder.id).collection('students').count().get(),
                    builder: (context, countSnapshot) {
                      final int idCount = countSnapshot.data?.count ?? 0;
                      return Card(
                        margin: const EdgeInsets.only(bottom: 12),
                        elevation: 0,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: Colors.grey.shade200)),
                        child: ListTile(
                          leading: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Checkbox(
                                value: isSelected,
                                activeColor: Colors.blueAccent,
                                onChanged: (v) => setState(() => v! ? _selectedFolderIds.add(folder.id) : _selectedFolderIds.remove(folder.id)),
                              ),
                              const SizedBox(width: 4),
                              const Icon(Icons.folder, color: Colors.amber, size: 36),
                            ],
                          ),
                          title: Text(folder.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                          subtitle: Text("$idCount ID Cards Issued"),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () {
                            setState(() {
                              _currentFolderId = folder.id;
                              _currentFolderName = folder.name;
                              _navStack.add({'id': folder.id, 'name': folder.name, 'type': 'folder'});
                              _dirSearchCtrl.clear();
                              _dirSearchQuery = "";
                            });
                          },
                        ),
                      );
                    },
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildStudentList() {
    return StreamBuilder<QuerySnapshot>(
      stream: _firestore.collection('organisation').doc(_selectedOrgId).collection('folders').doc(_currentFolderId).collection('students').snapshots(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
        
        final docs = snapshot.data!.docs.where((d) {
          final data = d.data() as Map<String, dynamic>;
          return d.id.toLowerCase().contains(_dirSearchQuery.toLowerCase()) || (data['name'] ?? "").toString().toLowerCase().contains(_dirSearchQuery.toLowerCase());
        }).toList();

        if (_currentSort == SortOption.numeric) {
          docs.sort((a, b) => _compareNatural(a.id, b.id));
        } else if (_currentSort == SortOption.alpha) {
          docs.sort((a, b) {
            String nameA = (a.data() as Map)['name']?.toString().toLowerCase() ?? "";
            String nameB = (b.data() as Map)['name']?.toString().toLowerCase() ?? "";
            return nameA.compareTo(nameB);
          });
        } else if (_currentSort == SortOption.newest) {
          docs.sort((a, b) {
            Timestamp? tA = (a.data() as Map)['updatedAt'] as Timestamp?;
            Timestamp? tB = (b.data() as Map)['updatedAt'] as Timestamp?;
            if (tA == null || tB == null) return 0;
            return tB.compareTo(tA);
          });
        }

        _currentStudentDocs = docs;

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _dirSearchCtrl,
                      onChanged: (v) => setState(() => _dirSearchQuery = v),
                      decoration: InputDecoration(hintText: "Search by ID or Name...", prefixIcon: const Icon(Icons.search), filled: true, fillColor: Colors.grey[50], border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (docs.isNotEmpty)
                    TextButton.icon(
                      onPressed: () => setState(() {
                        if (_selectedStudentIds.length == docs.length) _selectedStudentIds.clear();
                        else _selectedStudentIds.addAll(docs.map((d) => d.id));
                      }),
                      icon: Icon(_selectedStudentIds.length == docs.length ? Icons.check_box : Icons.check_box_outline_blank),
                      label: const Text("All"),
                    )
                ],
              ),
            ),
            Expanded(
              child: docs.isEmpty 
                ? const Center(child: Text("No records found."))
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: docs.length,
                    itemBuilder: (context, i) {
                      final s = docs[i];
                      final data = s.data() as Map<String, dynamic>;
                      bool isSelected = _selectedStudentIds.contains(s.id);
                      
                      String? avatarUrl;
                      if (_orgTemplateData != null) {
                        final imageElements = (_orgTemplateData!['elements'] as List).where((el) => el['type'].contains('image')).toList();
                        if (imageElements.isNotEmpty) avatarUrl = data[imageElements.first['label']];
                      }

                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        elevation: 0,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: Colors.grey.shade200)),
                        child: ListTile(
                          contentPadding: const EdgeInsets.only(left: 8, right: 16),
                          leading: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Checkbox(
                                value: isSelected,
                                activeColor: Colors.blueAccent,
                                onChanged: (v) => setState(() => v! ? _selectedStudentIds.add(s.id) : _selectedStudentIds.remove(s.id)),
                              ),
                              const SizedBox(width: 4),
                              CircleAvatar(
                                backgroundColor: Colors.blue[50],
                                backgroundImage: (avatarUrl != null && avatarUrl.startsWith('http')) ? NetworkImage(avatarUrl) : null,
                                child: (avatarUrl == null || !avatarUrl.startsWith('http')) ? const Icon(Icons.person, color: Colors.blue) : null,
                              ),
                            ],
                          ),
                          title: Text("${data['name'] ?? 'Record'} (#${s.id})", style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(icon: const Icon(Icons.edit_outlined, color: Colors.blue, size: 20), onPressed: () => _openEditor(i, docs)),
                              IconButton(icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 20), onPressed: () => _deleteStudent(s.id, data)),
                            ],
                          ),
                          onTap: () => _openEditor(i, docs, viewOnly: true),
                        ),
                      );
                    },
                  ),
            ),
          ],
        );
      },
    );
  }

  void _openEditor(int index, List<DocumentSnapshot> list, {bool viewOnly = false}) {
    if (_orgTemplateData == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Link an organisation template first using the style icon top-right.")));
      return;
    }
    final dataList = list.map((d) => {...(d.data() as Map<String, dynamic>), 'rollNo': d.id}).toList();
    
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.black,
      enableDrag: false,
      builder: (ctx) => _AdminIDScaffold(
        students: dataList, 
        index: index, 
        template: _orgTemplateData!, 
        org: _selectedOrgId!, 
        folder: _currentFolderId!, 
        templateId: _orgTemplateId!,
        viewOnly: viewOnly,
      ),
    );
  }

  void _showAddOrgDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("New Organisation"),
        content: TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: "Full legal name of school/college"), autofocus: true),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("Cancel")), ElevatedButton(onPressed: _addOrganisation, child: const Text("Create Record"))],
      ),
    );
  }
}

class _OrgQuickStats extends StatelessWidget {
  final String orgId;
  final FirebaseFirestore firestore;
  const _OrgQuickStats({required this.orgId, required this.firestore});

  Future<Map<String, int>> _getStats() async {
    final folderSnap = await firestore.collection('organisation').doc(orgId).collection('folders').get();
    int studentCount = 0;
    for (var f in folderSnap.docs) {
      final agg = await f.reference.collection('students').count().get();
      studentCount += agg.count ?? 0;
    }
    return {'folders': folderSnap.docs.length, 'students': studentCount};
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map<String, int>>(
      future: _getStats(),
      builder: (context, snapshot) {
        final folders = snapshot.data?['folders'] ?? 0;
        final students = snapshot.data?['students'] ?? 0;
        return Row(
          children: [
            _statItem("Folders", folders),
            const SizedBox(width: 16),
            _statItem("ID Cards", students),
          ],
        );
      },
    );
  }

  Widget _statItem(String label, int val) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(val.toString(), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
        Text(label, style: const TextStyle(color: Colors.grey, fontSize: 10, fontWeight: FontWeight.bold)),
      ],
    );
  }
}

class _StaticPreview extends StatelessWidget {
  final Map<String, dynamic> templateData;
  const _StaticPreview({required this.templateData});
  @override
  Widget build(BuildContext context) {
    final elements = (templateData['elements'] as List).where((e) => (e['side'] ?? 'front') == 'front').toList();
    final double canvasW = (templateData['canvasWidth'] ?? 320.0).toDouble();
    final double canvasH = (templateData['canvasHeight'] ?? 505.0).toDouble();

    return Container(
      width: canvasW,
      height: canvasH,
      decoration: BoxDecoration(
        color: Colors.white, 
        image: templateData['frontImageUrl'] != null ? DecorationImage(image: NetworkImage(templateData['frontImageUrl']), fit: BoxFit.fill) : null, 
        boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 20)]
      ),
      child: Stack(
        children: elements.map((el) {
          final double rot = (el['rotation'] ?? 0).toDouble();
          return Positioned(
            left: (el['x'] ?? 0.0).toDouble(), 
            top: (el['y'] ?? 0.0).toDouble(), 
            child: Transform.rotate(
              angle: rot * math.pi / 180,
              alignment: Alignment.center,
              child: Container(
                width: (el['width'] ?? 1.0).toDouble(), 
                height: (el['height'] ?? 1.0).toDouble(), 
                decoration: BoxDecoration(border: Border.all(color: Colors.blue.withOpacity(0.3)), borderRadius: BorderRadius.circular((el['borderRadius'] ?? 0).toDouble()), color: Colors.blue.withOpacity(0.05)), 
                child: Center(child: Text(el['label'], style: const TextStyle(fontSize: 8, color: Colors.blue)))
              ),
            )
          );
        }).toList()
      ),
    );
  }
}

class _AdminIDScaffold extends StatefulWidget {
  final List<Map<String, dynamic>> students;
  final int index;
  final Map<String, dynamic> template;
  final String org, folder, templateId;
  final bool viewOnly;

  const _AdminIDScaffold({required this.students, required this.index, required this.template, required this.org, required this.folder, required this.templateId, required this.viewOnly});

  @override
  State<_AdminIDScaffold> createState() => _AdminIDScaffoldState();
}

class _AdminIDScaffoldState extends State<_AdminIDScaffold> {
  late PageController _pageController;
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: widget.index);
  }

  @override
  void dispose() {
    _pageController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _handleKeyEvent(RawKeyEvent event) {
    if (event is RawKeyDownEvent) {
      if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
        _pageController.nextPage(duration: const Duration(milliseconds: 300), curve: Curves.easeInOut);
      } else if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
        _pageController.previousPage(duration: const Duration(milliseconds: 300), curve: Curves.easeInOut);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return RawKeyboardListener(
      focusNode: _focusNode,
      autofocus: true,
      onKey: _handleKeyEvent,
      child: SafeArea(
        child: Scaffold(
          backgroundColor: const Color(0xFF0F172A),
          appBar: AppBar(backgroundColor: Colors.transparent, leading: IconButton(icon: const Icon(Icons.close, color: Colors.white), onPressed: () => Navigator.pop(context)), title: Text(widget.viewOnly ? "Visual Preview" : "Admin ID Editor", style: const TextStyle(color: Colors.white, fontSize: 16))),
          body: PageView.builder(
            controller: _pageController,
            itemCount: widget.students.length,
            itemBuilder: (context, i) => _AdminIDEditorView(studentData: widget.students[i], templateData: widget.template, org: widget.org, folder: widget.folder, templateId: widget.templateId, viewOnly: widget.viewOnly),
          ),
        ),
      ),
    );
  }
}

class _AdminIDEditorView extends StatefulWidget {
  final Map<String, dynamic> studentData, templateData;
  final String org, folder, templateId;
  final bool viewOnly;
  const _AdminIDEditorView({required this.studentData, required this.templateData, required this.org, required this.folder, required this.templateId, required this.viewOnly});
  @override
  State<_AdminIDEditorView> createState() => _AdminIDEditorViewState();
}

class _AdminIDEditorViewState extends State<_AdminIDEditorView> {
  late Map<String, dynamic> localData;
  bool isSaving = false, _showingFront = true;
  final ImagePicker _picker = ImagePicker();

  @override
  void initState() { super.initState(); localData = Map<String, dynamic>.from(widget.studentData); }

  Future<void> _save() async {
    setState(() => isSaving = true);
    try {
      final elements = widget.templateData['elements'] as List;
      for (var el in elements) {
        if (el['type'].contains('image') && localData[el['label']] != null && !localData[el['label']].startsWith('http')) {
          Uint8List imageBytes;
          if (kIsWeb) {
            final response = await http.get(Uri.parse(localData[el['label']]));
            imageBytes = response.bodyBytes;
          } else {
            File f = File(localData[el['label']]);
            imageBytes = await f.readAsBytes();
          }
          String path = "student_ids/${widget.org}/${localData['rollNo']}/${el['label'].replaceAll(' ', '_')}.jpg";
          Reference ref = FirebaseStorage.instance.ref().child(path);
          await ref.putData(imageBytes);
          localData[el['label']] = await ref.getDownloadURL();
        }
      }
      await FirebaseFirestore.instance.collection('organisation').doc(widget.org).collection('folders').doc(widget.folder).collection('students').doc(localData['rollNo'].toString()).set({...localData, 'templateId': widget.templateId, 'updatedAt': FieldValue.serverTimestamp()}, SetOptions(merge: true));
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("ID Updated Successfully")));
    } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Error: $e"))); }
    finally { if (mounted) setState(() => isSaving = false); }
  }

  @override
  Widget build(BuildContext context) {
    final elements = (widget.templateData['elements'] as List).where((el) => (el['side'] ?? 'front') == (_showingFront ? 'front' : 'back')).toList();
    final double canvasW = (widget.templateData['canvasWidth'] ?? 350.0).toDouble().clamp(1.0, 1000.0);
    final double canvasH = (widget.templateData['canvasHeight'] ?? 500.0).toDouble().clamp(1.0, 1000.0);
    final String bg = _showingFront ? (widget.templateData['frontImageUrl'] ?? "") : (widget.templateData['backImageUrl'] ?? "");

    return SingleChildScrollView(
      child: Column(children: [
        Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text("ID # ${localData['rollNo']}", style: const TextStyle(color: Colors.white70, fontSize: 13)),
          Row(children: [
            if (widget.templateData['sides'] == 2) IconButton(icon: const Icon(Icons.flip, color: Colors.blueAccent), onPressed: () => setState(() => _showingFront = !_showingFront)),
            if (!widget.viewOnly) ElevatedButton(onPressed: isSaving ? null : _save, child: Text(isSaving ? "..." : "Save Record")),
          ])
        ])),
        InteractiveViewer(child: Center(child: Stack(children: [
          Container(
            width: canvasW, height: canvasH,
            decoration: BoxDecoration(
              color: Colors.white, 
              image: bg.isNotEmpty ? DecorationImage(image: NetworkImage(bg), fit: BoxFit.fill) : null, 
              boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 20)]
            ),
            child: Stack(children: elements.map((el) {
              final double w = (el['width'] ?? 1.0).toDouble();
              final double h = (el['height'] ?? 1.0).toDouble();
              final double rot = (el['rotation'] ?? 0.0).toDouble();
              
              Border? border = el['hasBorder'] == true ? Border.all(color: Color(int.parse(el['borderColor'] ?? "0xFF000000")), width: (el['borderThickness'] ?? 1.0).toDouble()) : (!widget.viewOnly ? Border.all(color: Colors.blue.withOpacity(0.2)) : null);
              
              return Positioned(left: (el['x'] ?? 0.0).toDouble(), top: (el['y'] ?? 0.0).toDouble(), child: Transform.rotate(
                angle: rot * math.pi / 180,
                alignment: Alignment.center,
                child: GestureDetector(
                  onTap: widget.viewOnly ? null : () {
                    if (el['type'] == 'barcode') _editBarcodeData(el['label']);
                    else if (el['type'].contains('image')) _pickImg(el['label'], w, h, (el['borderRadius'] ?? 0).toDouble(), el['type'] == 'circle_image');
                    else _editText(el['label']);
                  },
                  child: Container(
                    width: w, height: h,
                    decoration: BoxDecoration(border: border, borderRadius: el['type'] == 'circle_image' ? BorderRadius.circular(2000) : BorderRadius.circular((el['borderRadius'] ?? 0).toDouble()), color: widget.viewOnly ? null : Colors.blue.withOpacity(0.02)),
                    child: _buildElementContent(el),
                  ),
                ),
              ));
            }).toList()),
          ),
          if (isSaving) Positioned.fill(child: Container(color: Colors.black54, child: const Center(child: Column(mainAxisSize: MainAxisSize.min, children: [CircularProgressIndicator(color: Colors.white), SizedBox(height: 16), Text("Updating Cloud...", style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold))])))),
        ]))),
        const SizedBox(height: 50),
      ]),
    );
  }

  Widget _buildElementContent(Map el) {
    final type = el['type'];
    final label = el['label'];
    if (type == 'barcode') {
      return BarcodeWidget(barcode: Barcode.code128(), data: localData[label] ?? "12345678", drawText: false);
    }
    if (type.contains('image')) return _buildPhoto(label, el);
    return _buildText(label, el);
  }

  Widget _buildPhoto(String label, Map el) {
    final val = localData[label];
    if (val == null || val.toString().isEmpty) return const Icon(Icons.add_a_photo, size: 14, color: Colors.blue);
    final r = el['type'] == 'circle_image' ? 2000.0 : (el['borderRadius'] ?? 0).toDouble();

    // Fix: Properly handle both web blob URLs and regular HTTP URLs
    bool isNetworkOrBlob = val.toString().startsWith('http') || val.toString().startsWith('blob:');

    return ClipRRect(
      borderRadius: BorderRadius.circular(r), 
      child: isNetworkOrBlob
          ? Image.network(val, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Icon(Icons.broken_image)) 
          : (kIsWeb ? Image.network(val, fit: BoxFit.cover) : Image.file(File(val), fit: BoxFit.cover))
    );
  }

  Widget _buildText(String label, Map el) {
    final textAlign = el['textAlign'] == 'left' ? Alignment.centerLeft : (el['textAlign'] == 'right' ? Alignment.centerRight : Alignment.center);
    return Align(
      alignment: textAlign, 
      child: FittedBox(
        fit: BoxFit.scaleDown, 
        alignment: textAlign, 
        child: Text(
          localData[label] ?? (widget.viewOnly ? "" : label), 
          textAlign: el['textAlign'] == 'left' ? TextAlign.left : (el['textAlign'] == 'right' ? TextAlign.right : TextAlign.center), 
          maxLines: el['isMultiLine'] == true ? null : 1, 
          style: TextStyle(
            fontSize: (el['fontSize'] ?? 12).toDouble(), 
            color: Color(int.parse(el['fontColor'] ?? "0xFF000000")), 
            fontWeight: [FontWeight.w100, FontWeight.w200, FontWeight.w300, FontWeight.w400, FontWeight.w500, FontWeight.w600, FontWeight.w700, FontWeight.w800, FontWeight.w900][(el['fontWeightIndex'] ?? 3).clamp(0, 8)], 
            fontFamily: el['fontFamily']
          )
        )
      )
    );
  }

  Future<void> _editBarcodeData(String label) async {
    final ctrl = TextEditingController(text: localData[label] ?? "");
    await showDialog(context: context, builder: (ctx) => AlertDialog(title: Text("Enter Barcode for $label"), content: TextField(controller: ctrl, autofocus: true), actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("Cancel")), ElevatedButton(onPressed: () { setState(() => localData[label] = ctrl.text); Navigator.pop(ctx); }, child: const Text("Apply"))]));
  }

  Future<void> _editText(String label) async {
    final ctrl = TextEditingController(text: localData[label] ?? "");
    await showDialog(context: context, builder: (ctx) => AlertDialog(title: Text("Enter $label"), content: TextField(controller: ctrl, autofocus: true, maxLines: null), actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("Cancel")), ElevatedButton(onPressed: () { setState(() => localData[label] = ctrl.text); Navigator.pop(ctx); }, child: const Text("Apply"))]));
  }

  Future<void> _pickImg(String label, double w, double h, double r, bool isCircle) async {
    final source = await showModalBottomSheet<ImageSource>(context: context, builder: (ctx) => Column(mainAxisSize: MainAxisSize.min, children: [ListTile(leading: const Icon(Icons.camera_alt), title: const Text("Camera"), onTap: () => Navigator.pop(ctx, ImageSource.camera)), ListTile(leading: const Icon(Icons.photo_library), title: const Text("Gallery"), onTap: () => Navigator.pop(ctx, ImageSource.gallery))]));
    if (source != null) { 
      final img = await _picker.pickImage(source: source, imageQuality: 85); 
      if (img != null) {
        final cropped = await ImageCropper().cropImage(
          sourcePath: img.path,
          aspectRatio: CropAspectRatio(ratioX: w, ratioY: h),
          uiSettings: [
            AndroidUiSettings(toolbarTitle: 'Crop Image', toolbarColor: const Color(0xFF1E40AF), toolbarWidgetColor: Colors.white, lockAspectRatio: true, cropStyle: isCircle ? CropStyle.circle : CropStyle.rectangle),
            IOSUiSettings(title: 'Crop Image', aspectRatioLockEnabled: true, cropStyle: isCircle ? CropStyle.circle : CropStyle.rectangle),
          ],
        );
        if (cropped != null) setState(() => localData[label] = cropped.path);
      }
    }
  }
}

// ============================================================================
// NEW: INTERACTIVE PDF LAYOUT EDITOR (10 EXACT DIVISIONS)
// ============================================================================
class _PdfLayoutEditor extends StatefulWidget {
  final List<StudentExportData> exportData;
  final Map<String, dynamic> templateData;
  final double rotFront, rotBack;
  final bool isLandscape;

  const _PdfLayoutEditor({
    required this.exportData,
    required this.templateData,
    required this.rotFront,
    required this.rotBack,
    required this.isLandscape,
  });

  @override
  State<_PdfLayoutEditor> createState() => _PdfLayoutEditorState();
}

class _PdfLayoutEditorState extends State<_PdfLayoutEditor> {
  bool _isLoadingPreview = true;
  bool _isGeneratingPdf = false;
  int _processedPdfItems = 0; // Tracks progress for PDF generation
  Uint8List? _previewFrontBytes;
  
  double _cardScale = 0.90; // Default 90% to leave cut lines
  double _offsetX = 0.0;
  double _offsetY = 0.0;

  @override
  void initState() {
    super.initState();
    _loadPreviewImage();
  }

  Future<void> _loadPreviewImage() async {
    try {
      final firstStudent = widget.exportData.first.doc.data() as Map<String, dynamic>;
      
      Uint8List? bgFront;
      if (widget.templateData['frontImageUrl'] != null) {
        final resp = await http.get(Uri.parse(widget.templateData['frontImageUrl']));
        if (resp.statusCode == 200) bgFront = resp.bodyBytes;
      }

      Map<String, Uint8List> images = {};
      final elements = widget.templateData['elements'] as List;
      List<Future> fetchFutures = [];
      
      for (var el in elements) {
        if (el['type'].contains('image') && firstStudent[el['label']] != null && firstStudent[el['label']].startsWith('http')) {
          fetchFutures.add(http.get(Uri.parse(firstStudent[el['label']])).then((resp) {
            if (resp.statusCode == 200) images[el['label']] = resp.bodyBytes;
          }));
        }
      }
      await Future.wait(fetchFutures);

      final double canvasW = (widget.templateData['canvasWidth'] ?? 320.0).toDouble();
      final double canvasH = (widget.templateData['canvasHeight'] ?? 505.0).toDouble();

      final singlePdf = pw.Document();
      singlePdf.addPage(pw.Page(
        pageFormat: PdfPageFormat(canvasW, canvasH),
        margin: pw.EdgeInsets.zero,
        build: (pw.Context context) => buildPdfIdCard(firstStudent, widget.templateData, bgFront, images, 'front', widget.rotFront)
      ));

      await for (var page in Printing.raster(await singlePdf.save(), dpi: 150)) {
        _previewFrontBytes = await page.toPng();
        break; // Just need front page
      }
    } catch(e) {
      debugPrint("Preview Gen Error: $e");
    } finally {
      if (mounted) setState(() => _isLoadingPreview = false);
    }
  }

  Future<void> _generateFullPdfAndPrint() async {
    setState(() {
      _isGeneratingPdf = true;
      _processedPdfItems = 0;
    });
    
    final pdf = pw.Document();

    try {
      final PdfPageFormat pageFormat = widget.isLandscape ? PdfPageFormat.a4.landscape : PdfPageFormat.a4;
      final int columns = widget.isLandscape ? 5 : 2;
      final int rows = widget.isLandscape ? 2 : 5;
      
      final double cellW = pageFormat.width / columns;
      final double cellH = pageFormat.height / rows;

      Uint8List? bgFront, bgBack;
      bool isTwoSided = (widget.templateData['sides'] ?? 1) == 2;

      List<Future> bgFutures = [];
      if (widget.templateData['frontImageUrl'] != null) {
        bgFutures.add(http.get(Uri.parse(widget.templateData['frontImageUrl'])).then((resp) {
          if (resp.statusCode == 200) bgFront = resp.bodyBytes;
        }));
      }
      if (isTwoSided && widget.templateData['backImageUrl'] != null) {
        bgFutures.add(http.get(Uri.parse(widget.templateData['backImageUrl'])).then((resp) {
          if (resp.statusCode == 200) bgBack = resp.bodyBytes;
        }));
      }
      await Future.wait(bgFutures);

      int studentsPerPage = isTwoSided ? 5 : 10;
      
      // Sort before building
      widget.exportData.sort((a, b) {
        final intA = int.tryParse(a.doc.id.replaceAll(RegExp(r'[^0-9]'), ''));
        final intB = int.tryParse(b.doc.id.replaceAll(RegExp(r'[^0-9]'), ''));
        if (intA != null && intB != null) return intA.compareTo(intB);
        return a.doc.id.toLowerCase().compareTo(b.doc.id.toLowerCase());
      });

      for (int i = 0; i < widget.exportData.length; i += studentsPerPage) {
        final end = (i + studentsPerPage) < widget.exportData.length ? i + studentsPerPage : widget.exportData.length;
        final chunk = widget.exportData.sublist(i, end);
        
        Map<String, Map<String, Uint8List>> chunkImages = {}; 
        
        for (var student in chunk) {
          final data = student.doc.data() as Map<String, dynamic>;
          chunkImages[student.doc.id] = {};
          
          // Concurrent element fetching for each student
          List<Future> imgFutures = [];
          for (var el in widget.templateData['elements']) {
            if (el['type'].contains('image')) {
              String? url = data[el['label']];
              if (url != null && url.isNotEmpty) {
                if (url.startsWith('http')) {
                  imgFutures.add(http.get(Uri.parse(url)).then((resp) {
                    if (resp.statusCode == 200) chunkImages[student.doc.id]![el['label']] = resp.bodyBytes;
                  }).catchError((_) {}));
                } else if (!kIsWeb) {
                  final f = File(url);
                  if (f.existsSync()) {
                    imgFutures.add(f.readAsBytes().then((bytes) {
                       chunkImages[student.doc.id]![el['label']] = bytes;
                    }).catchError((_) {}));
                  }
                }
              }
            }
          }
          await Future.wait(imgFutures);
          
          // Increment progress safely and yield thread for UI update
          if (mounted) {
            setState(() => _processedPdfItems++);
            await Future.delayed(const Duration(milliseconds: 5));
          }
        }

        // Build exact 10 division page!
        pdf.addPage(
          pw.Page(
            pageFormat: pageFormat,
            margin: pw.EdgeInsets.zero, // Zero page margin to force exact mathematical division
            build: (pw.Context context) {
              List<pw.Widget> exactPositionedChildren = [];
              int cellIndex = 0;

              for (var student in chunk) {
                final doc = student.doc;
                final data = doc.data() as Map<String, dynamic>;
                final images = chunkImages[doc.id] ?? {};
                
                // Add FRONT Side
                int cFront = cellIndex % columns;
                int rFront = cellIndex ~/ columns;
                exactPositionedChildren.add(
                  pw.Positioned(
                    left: cFront * cellW, top: rFront * cellH,
                    child: pw.SizedBox(
                      width: cellW, height: cellH,
                      child: pw.Center(
                        child: pw.Transform.translate(
                          offset: PdfPoint(_offsetX, -_offsetY), // negative dy maps screen dragging to PDF coordinates
                          child: pw.Transform.scale(
                            scale: _cardScale,
                            child: pw.SizedBox(
                              width: cellW, height: cellH, // Forces child FittedBox to constrain to cell dimensions
                              child: buildPdfIdCard(data, widget.templateData, bgFront, images, 'front', widget.rotFront)
                            )
                          )
                        )
                      )
                    )
                  )
                );
                cellIndex++;

                // Add BACK Side if enabled
                if (isTwoSided) {
                  int cBack = cellIndex % columns;
                  int rBack = cellIndex ~/ columns;
                  exactPositionedChildren.add(
                    pw.Positioned(
                      left: cBack * cellW, top: rBack * cellH,
                      child: pw.SizedBox(
                        width: cellW, height: cellH,
                        child: pw.Center(
                          child: pw.Transform.translate(
                            offset: PdfPoint(_offsetX, -_offsetY),
                            child: pw.Transform.scale(
                              scale: _cardScale,
                              child: pw.SizedBox(
                                width: cellW, height: cellH,
                                child: buildPdfIdCard(data, widget.templateData, bgBack, images, 'back', widget.rotBack)
                              )
                            )
                          )
                        )
                      )
                    )
                  );
                  cellIndex++;
                }
              }

              return pw.Stack(children: exactPositionedChildren);
            },
          ),
        );
      }

      if (mounted) {
        Navigator.pushReplacement(context, MaterialPageRoute(
          builder: (ctx) => Scaffold(
            appBar: AppBar(title: const Text("Final PDF Print Preview"), backgroundColor: const Color(0xFF0F172A), foregroundColor: Colors.white),
            body: Column(
              children: [
                Container(
                  padding: const EdgeInsets.all(12), color: Colors.amber.shade100,
                  child: const Row(
                    children: [
                      Icon(Icons.warning_amber_rounded, color: Colors.orange), SizedBox(width: 12),
                      Expanded(child: Text("IMPORTANT: In the Print Dialog, choose 'A4' Paper, 'None' for Margins, and '100% / Default' for Scale. Do NOT select Fit to Page.", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.brown))),
                    ],
                  ),
                ),
                Expanded(
                  child: PdfPreview(
                    build: (format) => pdf.save(),
                    allowPrinting: true, allowSharing: true, canChangeOrientation: false, canChangePageFormat: false,
                    initialPageFormat: pageFormat, // Exactly lock it to A4!
                  ),
                ),
              ],
            ),
          ),
        ));
      }
    } catch (e) {
      debugPrint("Layout Gen Error: $e");
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Error: $e")));
    } finally {
      if (mounted) setState(() => _isGeneratingPdf = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF1F5F9),
      appBar: AppBar(
        title: const Text("A4 ID Layout Adjustments", style: TextStyle(color: Colors.white, fontSize: 16)),
        backgroundColor: const Color(0xFF0F172A),
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: _isLoadingPreview 
        ? const Center(child: CircularProgressIndicator())
        : Stack(
            children: [
              LayoutBuilder(builder: (context, constraints) {
                bool isMobile = constraints.maxWidth < 750;
                if (isMobile) {
                  return Column(
                    children: [
                      _buildControlPanel(),
                      Expanded(child: _buildVisualA4Grid(context)),
                    ],
                  );
                }
                return Row(
                  children: [
                    SizedBox(width: 320, child: _buildControlPanel()),
                    Expanded(child: _buildVisualA4Grid(context)),
                  ],
                );
              }),
              if (_isGeneratingPdf)
                Positioned.fill(
                  child: Container(
                    color: Colors.black87, 
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min, 
                        children: [
                          const CircularProgressIndicator(color: Colors.white), 
                          const SizedBox(height: 16), 
                          Text("$_processedPdfItems / ${widget.exportData.length} Cards Prepared", style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 8),
                          const Text("Generating Final 10-Part PDF...", style: TextStyle(color: Colors.grey, fontWeight: FontWeight.bold))
                        ]
                      )
                    )
                  )
                )
            ],
          ),
    );
  }

  Widget _buildControlPanel() {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text("Visual Adjustments", style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const Text("Position the ID card within the 1/10th block boundary.", style: TextStyle(fontSize: 12, color: Colors.grey)),
          const SizedBox(height: 24),
          
          _sliderRow("Size Scale (Leave space to cut)", _cardScale, 0.4, 1.2, (v) => setState(() => _cardScale = v)),
          const SizedBox(height: 16),
          _sliderRow("X Offset (Left / Right)", _offsetX, -100, 100, (v) => setState(() => _offsetX = v)),
          const SizedBox(height: 16),
          _sliderRow("Y Offset (Up / Down)", _offsetY, -100, 100, (v) => setState(() => _offsetY = v)),

          const Spacer(),
          SizedBox(
            width: double.infinity, height: 50,
            child: ElevatedButton.icon(
              onPressed: _generateFullPdfAndPrint,
              icon: const Icon(Icons.print),
              label: const Text("Generate & Print PDF", style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              style: ElevatedButton.styleFrom(backgroundColor: Colors.blueAccent, foregroundColor: Colors.white),
            ),
          )
        ],
      ),
    );
  }

  Widget _sliderRow(String label, double value, double min, double max, ValueChanged<double> onChanged) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
            Text(value.toStringAsFixed(2), style: const TextStyle(color: Colors.blueAccent, fontWeight: FontWeight.bold, fontSize: 13)),
          ],
        ),
        Slider(
          value: value, min: min, max: max,
          activeColor: Colors.blueAccent,
          onChanged: onChanged,
        )
      ],
    );
  }

  Widget _buildVisualA4Grid(BuildContext context) {
    // Standard A4 aspect ratios
    final double aspectR = widget.isLandscape ? (842 / 595) : (595 / 842);
    final int cols = widget.isLandscape ? 5 : 2;
    final int rows = widget.isLandscape ? 2 : 5;
    
    // Physical math mimicking the PDF rendering logic exactly
    final double pageW = widget.isLandscape ? 842.0 : 595.0;
    final double pageH = widget.isLandscape ? 595.0 : 842.0;
    final double cellW = pageW / cols;
    final double cellH = pageH / rows;
    final double cellAspectR = cellW / cellH;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: AspectRatio(
          aspectRatio: aspectR,
          child: Container(
            decoration: BoxDecoration(color: Colors.white, boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 20)]),
            child: GridView.builder(
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                childAspectRatio: cellAspectR,
              ),
              itemCount: 10,
              itemBuilder: (context, index) {
                return Container(
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.grey.shade400, style: BorderStyle.solid, width: 1), // Cut Lines Preview
                  ),
                  child: Center(
                    child: Transform.translate(
                      offset: Offset(_offsetX, _offsetY),
                      child: Transform.scale(
                        scale: _cardScale,
                        child: _previewFrontBytes != null 
                            ? Image.memory(_previewFrontBytes!, fit: BoxFit.contain)
                            : const CircularProgressIndicator()
                      )
                    )
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}