import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';
import '../navigation_sidebar.dart';

class SampleTag {
  final String id;
  final String name;
  final List<String> imageUrls; // Changed to support multiple images

  SampleTag({required this.id, required this.name, required this.imageUrls});

  factory SampleTag.fromFirestore(DocumentSnapshot doc) {
    Map data = doc.data() as Map;
    List<dynamic> urls = data['imageUrls'] ?? [];
    return SampleTag(
      id: doc.id,
      name: data['name'] ?? '',
      imageUrls: urls.map((e) => e.toString()).toList(),
    );
  }
}

class SampleTagsScreen extends StatefulWidget {
  const SampleTagsScreen({super.key});

  @override
  State<SampleTagsScreen> createState() => _SampleTagsScreenState();
}

class _SampleTagsScreenState extends State<SampleTagsScreen> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseStorage _storage = FirebaseStorage.instance;
  final ImagePicker _picker = ImagePicker();

  bool _isUploading = false;

  // Function to show the full tag in an interactive dialog with swiping
  void _showFullTag(SampleTag tag) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(10),
        child: StatefulBuilder(
          builder: (context, setDialogState) {
            int currentPage = 0;
            return Stack(
              alignment: Alignment.center,
              children: [
                GestureDetector(
                  onTap: () => Navigator.pop(ctx),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        height: MediaQuery.of(context).size.height * 0.7,
                        width: double.infinity,
                        child: PageView.builder(
                          itemCount: tag.imageUrls.length,
                          onPageChanged: (idx) => setDialogState(() => currentPage = idx),
                          itemBuilder: (context, index) {
                            return InteractiveViewer(
                              panEnabled: true,
                              minScale: 0.5,
                              maxScale: 4.0,
                              child: Center(
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: Image.network(
                                    tag.imageUrls[index],
                                    fit: BoxFit.contain,
                                    loadingBuilder: (context, child, loadingProgress) {
                                      if (loadingProgress == null) return child;
                                      return const Center(child: CircularProgressIndicator(color: Colors.white));
                                    },
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      if (tag.imageUrls.length > 1)
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: List.generate(
                              tag.imageUrls.length,
                              (index) => Container(
                                margin: const EdgeInsets.symmetric(horizontal: 4),
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: currentPage == index ? Colors.blue : Colors.white54,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Positioned(
                  top: 20,
                  left: 20,
                  right: 20,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.black87,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          tag.name,
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                        ),
                      ),
                      CircleAvatar(
                        backgroundColor: Colors.black87,
                        child: IconButton(
                          icon: const Icon(Icons.close, color: Colors.white),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Future<void> _uploadNewTag() async {
    final nameController = TextEditingController();
    List<Uint8List> imagesList = [];

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text("Upload Sample Tag"),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  decoration: const InputDecoration(labelText: "Tag Name", hintText: "e.g. Premium Silk Tag"),
                ),
                const SizedBox(height: 20),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text("Select Images (Max 3, Min 1)", style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.grey)),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    ...imagesList.asMap().entries.map((entry) {
                      return Stack(
                        children: [
                          Container(
                            width: 80,
                            height: 80,
                            decoration: BoxDecoration(
                              border: Border.all(color: Colors.blueAccent),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Image.memory(entry.value, fit: BoxFit.cover),
                            ),
                          ),
                          Positioned(
                            right: -5,
                            top: -5,
                            child: GestureDetector(
                              onTap: () => setDialogState(() => imagesList.removeAt(entry.key)),
                              child: const CircleAvatar(radius: 10, backgroundColor: Colors.red, child: Icon(Icons.close, size: 12, color: Colors.white)),
                            ),
                          )
                        ],
                      );
                    }),
                    if (imagesList.length < 3)
                      InkWell(
                        onTap: () async {
                          final XFile? image = await _picker.pickImage(source: ImageSource.gallery);
                          if (image != null) {
                            final bytes = await image.readAsBytes();
                            setDialogState(() => imagesList.add(bytes));
                          }
                        },
                        child: Container(
                          width: 80,
                          height: 80,
                          decoration: BoxDecoration(
                            color: Colors.grey.shade100,
                            border: Border.all(color: Colors.grey.shade300, style: BorderStyle.solid),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(Icons.add_a_photo_outlined, color: Colors.grey),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("Cancel")),
            ElevatedButton(
              onPressed: (imagesList.isEmpty || nameController.text.isEmpty)
                  ? null
                  : () => Navigator.pop(ctx, true),
              child: const Text("Upload Tag"),
            ),
          ],
        ),
      ),
    ).then((confirmed) async {
      if (confirmed == true && imagesList.isNotEmpty) {
        setState(() => _isUploading = true);
        try {
          List<String> uploadedUrls = [];
          
          // Upload each image to Firebase Storage
          for (int i = 0; i < imagesList.length; i++) {
            String fileName = "tag_${DateTime.now().millisecondsSinceEpoch}_$i.jpg";
            Reference ref = _storage.ref().child('sample_tags/$fileName');
            await ref.putData(imagesList[i]);
            String url = await ref.getDownloadURL();
            uploadedUrls.add(url);
          }

          // Save tag entry to Firestore
          await _firestore.collection('sample_tags').add({
            'name': nameController.text.trim(),
            'imageUrls': uploadedUrls,
            'createdAt': FieldValue.serverTimestamp(),
          });

          if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Tag and images uploaded successfully!")));
        } catch (e) {
          if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Error: $e")));
        } finally {
          setState(() => _isUploading = false);
        }
      }
    });
  }

  Future<void> _deleteTag(SampleTag tag) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Delete Sample Tag"),
        content: Text("Delete '${tag.name}' and its ${tag.imageUrls.length} images?"),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text("Cancel")),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text("Delete", style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );

    if (confirm == true) {
      try {
        // Delete all images from storage
        for (String url in tag.imageUrls) {
          try {
            await _storage.refFromURL(url).delete();
          } catch (e) {
            debugPrint("Failed to delete storage image: $e");
          }
        }
        // Delete document from Firestore
        await _firestore.collection('sample_tags').doc(tag.id).delete();
      } catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Error: $e")));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      bool isMobile = constraints.maxWidth < 1000;
      return Scaffold(
        appBar: AppBar(
          title: const Text("Sample Tags Gallery"),
          backgroundColor: Colors.white,
          foregroundColor: Colors.black,
          elevation: 0.5,
        ),
        drawer: isMobile ? const NavigationSidebar(currentRoute: '/sample_tags') : null,
        body: Row(
          children: [
            if (!isMobile) const SizedBox(width: 260, child: NavigationSidebar(currentRoute: '/sample_tags')),
            Expanded(
              child: Container(
                decoration: const BoxDecoration(color: Color(0xFFF8F9FA)),
                child: Stack(
                  children: [
                    StreamBuilder<QuerySnapshot>(
                      stream: _firestore.collection('sample_tags').orderBy('createdAt', descending: true).snapshots(),
                      builder: (context, snapshot) {
                        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
                        final docs = snapshot.data!.docs;

                        if (docs.isEmpty) {
                          return Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.sell_outlined, size: 64, color: Colors.grey.shade300),
                                const SizedBox(height: 16),
                                const Text("No sample tags found.", style: TextStyle(color: Colors.grey)),
                              ],
                            ),
                          );
                        }

                        return GridView.builder(
                          padding: const EdgeInsets.all(24),
                          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: isMobile ? 2 : 4,
                            crossAxisSpacing: 20,
                            mainAxisSpacing: 20,
                            childAspectRatio: 0.8,
                          ),
                          itemCount: docs.length,
                          itemBuilder: (context, i) {
                            final tag = SampleTag.fromFirestore(docs[i]);
                            return Card(
                              clipBehavior: Clip.antiAlias,
                              elevation: 2,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: Colors.grey.shade200)),
                              child: InkWell(
                                onTap: () => _showFullTag(tag),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    Expanded(
                                      child: Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          Image.network(tag.imageUrls.isNotEmpty ? tag.imageUrls[0] : '', fit: BoxFit.cover),
                                          if (tag.imageUrls.length > 1)
                                            Positioned(
                                              top: 8, right: 8,
                                              child: Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(10)),
                                                child: Text("${tag.imageUrls.length} Pics", style: const TextStyle(color: Colors.white, fontSize: 10)),
                                              ),
                                            )
                                        ],
                                      ),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 10.0, vertical: 4.0),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              tag.name, 
                                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12), 
                                              maxLines: 1, 
                                              overflow: TextOverflow.ellipsis
                                            ),
                                          ),
                                          IconButton(
                                            tooltip: "Delete Tag",
                                            icon: const Icon(Icons.delete_outline, color: Colors.red, size: 18),
                                            onPressed: () => _deleteTag(tag),
                                          )
                                        ],
                                      ),
                                    )
                                  ],
                                ),
                              ),
                            );
                          },
                        );
                      },
                    ),
                    if (_isUploading)
                      Container(
                        decoration: const BoxDecoration(color: Colors.black26),
                        child: const Center(child: CircularProgressIndicator()),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _uploadNewTag,
          backgroundColor: Colors.orange,
          foregroundColor: Colors.white,
          icon: const Icon(Icons.add_shopping_cart),
          label: const Text("Upload New Tag"),
        ),
      );
    });
  }
}