import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';
import '../navigation_sidebar.dart';

class StoreScreen extends StatefulWidget {
  const StoreScreen({super.key});

  @override
  State<StoreScreen> createState() => _StoreScreenState();
}

class _StoreScreenState extends State<StoreScreen> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseStorage _storage = FirebaseStorage.instance;
  final ImagePicker _picker = ImagePicker();

  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = "";
  String _selectedFilterCategory = "All";
  bool _isUploading = false;

  // Updated Categories to match User Store Page (excluding "All" for product assignment)
  final List<String> _categories = [
    "Books", 
    "Shoes", 
    "Uniforms", 
    "Dairies", 
    "Pens",
    "Kurkure",
    "Chocolates",
    "Biscuits",
    "Soaps",
    "Oils",
    "Pulses",
    "Flour",
    "Groceries",
    "Instant Cooking",
    "Kiranam Items",
    "Others"
  ];

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  // --- CRUD OPERATIONS ---

  Future<void> _openItemDialog({String? docId, Map<String, dynamic>? existingData}) async {
    final isEditing = docId != null;
    final nameCtrl = TextEditingController(text: existingData?['name'] ?? "");
    final priceCtrl = TextEditingController(text: existingData?['price']?.toString() ?? "");
    String selectedCategory = existingData?['category'] ?? _categories.first;
    Uint8List? imageBytes;
    String? currentImageUrl = existingData?['imageUrl'];

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) => AlertDialog(
          title: Text(isEditing ? "Edit Product" : "Add New Product"),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                GestureDetector(
                  onTap: () async {
                    final XFile? image = await _picker.pickImage(
                      source: ImageSource.gallery,
                      imageQuality: 70,
                    );
                    if (image != null) {
                      final bytes = await image.readAsBytes();
                      setModalState(() => imageBytes = bytes);
                    }
                  },
                  child: Container(
                    height: 160,
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: Colors.grey[100],
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.grey[300]!),
                    ),
                    child: imageBytes != null
                        ? ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Image.memory(imageBytes!, fit: BoxFit.cover),
                          )
                        : (currentImageUrl != null
                            ? ClipRRect(
                                borderRadius: BorderRadius.circular(12),
                                child: Image.network(currentImageUrl, fit: BoxFit.cover),
                              )
                            : const Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.add_photo_alternate_rounded, size: 40, color: Colors.blueAccent),
                                  SizedBox(height: 8),
                                  Text("Upload Product Image", style: TextStyle(fontSize: 12, color: Colors.grey)),
                                ],
                              )),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: "Product Name", border: OutlineInputBorder(), isDense: true),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: priceCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: "Price", prefixText: "₹ ", border: OutlineInputBorder(), isDense: true),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: _categories.contains(selectedCategory) ? selectedCategory : _categories.last,
                  decoration: const InputDecoration(labelText: "Category", border: OutlineInputBorder(), isDense: true),
                  items: _categories.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(),
                  onChanged: (v) => setModalState(() => selectedCategory = v!),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("Cancel")),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.blueAccent, foregroundColor: Colors.white),
              onPressed: _isUploading
                  ? null
                  : () async {
                      if (nameCtrl.text.isEmpty || priceCtrl.text.isEmpty || (imageBytes == null && currentImageUrl == null)) {
                        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Please fill all details and upload an image")));
                        return;
                      }
                      Navigator.pop(ctx);
                      _processItem(
                        id: docId,
                        name: nameCtrl.text,
                        price: double.tryParse(priceCtrl.text) ?? 0.0,
                        category: selectedCategory,
                        newImage: imageBytes,
                        oldImageUrl: currentImageUrl,
                      );
                    },
              child: Text(isEditing ? "Update Product" : "Save Product"),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _processItem({
    String? id,
    required String name,
    required double price,
    required String category,
    Uint8List? newImage,
    String? oldImageUrl,
  }) async {
    setState(() => _isUploading = true);
    try {
      String imageUrl = oldImageUrl ?? "";

      if (newImage != null) {
        // Cleanup old image if replacing
        if (oldImageUrl != null && oldImageUrl.isNotEmpty) {
          try { await _storage.refFromURL(oldImageUrl).delete(); } catch (e) { debugPrint("Old image delete error: $e"); }
        }

        final fileName = "item_${DateTime.now().millisecondsSinceEpoch}.jpg";
        final ref = _storage.ref().child("store_items/$fileName");
        await ref.putData(newImage);
        imageUrl = await ref.getDownloadURL();
      }

      final data = {
        'name': name,
        'price': price,
        'category': category,
        'imageUrl': imageUrl,
        'updatedAt': FieldValue.serverTimestamp(),
      };

      if (id == null) {
        data['createdAt'] = FieldValue.serverTimestamp();
        await _firestore.collection('store').add(data);
      } else {
        await _firestore.collection('store').doc(id).update(data);
      }

      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(id == null ? "Product Added Successfully!" : "Product Updated!")));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Action failed: $e")));
    } finally {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  Future<void> _deleteItem(String id, String imageUrl) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Delete Product?"),
        content: const Text("This action is permanent and will remove the item from the store."),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text("Cancel")),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true), 
            child: const Text("Delete Forever", style: TextStyle(color: Colors.white))
          ),
        ],
      ),
    );

    if (confirm == true) {
      setState(() => _isUploading = true);
      try {
        await _firestore.collection('store').doc(id).delete();
        if (imageUrl.isNotEmpty) {
          try { await _storage.refFromURL(imageUrl).delete(); } catch (_) {}
        }
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Product removed from inventory")));
      } catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Error: $e")));
      } finally {
        if (mounted) setState(() => _isUploading = false);
      }
    }
  }

  // --- UI BUILDING ---

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      bool isMobile = constraints.maxWidth < 900;
      return Scaffold(
        backgroundColor: const Color(0xFFF8FAFC),
        drawer: isMobile ? const NavigationSidebar(currentRoute: '/store') : null,
        body: Row(
          children: [
            if (!isMobile) const SizedBox(width: 260, child: NavigationSidebar(currentRoute: '/store')),
            Expanded(
              child: Column(
                children: [
                  _buildHeader(isMobile),
                  _buildCategoryFilter(),
                  Expanded(child: _buildItemGrid(isMobile, constraints)),
                ],
              ),
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => _openItemDialog(),
          backgroundColor: const Color(0xFF2563EB),
          icon: const Icon(Icons.add_rounded, color: Colors.white),
          label: const Text("Add New Product", style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        ),
      );
    });
  }

  Widget _buildHeader(bool isMobile) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (isMobile) 
                Builder(
                  builder: (context) => IconButton(
                    icon: const Icon(Icons.menu, color: Color(0xFF1E293B)),
                    onPressed: () => Scaffold.of(context).openDrawer(),
                  ),
                ),
              const Icon(Icons.inventory_2_outlined, color: Color(0xFF2563EB)),
              const SizedBox(width: 12),
              const Text("Store Inventory", style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: Color(0xFF1E293B))),
              const Spacer(),
              if (_isUploading) const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF2563EB))),
            ],
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _searchController,
            onChanged: (v) => setState(() => _searchQuery = v),
            decoration: InputDecoration(
              hintText: "Search by product name...",
              prefixIcon: const Icon(Icons.search, color: Color(0xFF64748B)),
              isDense: true,
              filled: true,
              fillColor: const Color(0xFFF1F5F9),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCategoryFilter() {
    return Container(
      height: 60,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        itemCount: _categories.length + 1,
        itemBuilder: (context, i) {
          final cat = i == 0 ? "All" : _categories[i - 1];
          final isSelected = _selectedFilterCategory == cat;
          return Padding(
            padding: const EdgeInsets.only(right: 10),
            child: ChoiceChip(
              label: Text(cat, style: TextStyle(fontSize: 13, fontWeight: isSelected ? FontWeight.bold : FontWeight.normal, color: isSelected ? Colors.white : const Color(0xFF475569))),
              selected: isSelected,
              onSelected: (s) => setState(() => _selectedFilterCategory = cat),
              selectedColor: const Color(0xFF2563EB),
              backgroundColor: const Color(0xFFF1F5F9),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide.none),
            ),
          );
        },
      ),
    );
  }

  Widget _buildItemGrid(bool isMobile, BoxConstraints constraints) {
    return StreamBuilder<QuerySnapshot>(
      stream: _firestore.collection('store').snapshots(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());

        final docs = snapshot.data!.docs.where((doc) {
          final data = doc.data() as Map<String, dynamic>;
          final name = (data['name'] ?? "").toString().toLowerCase();
          final matchesSearch = name.contains(_searchQuery.toLowerCase());
          final matchesCategory = _selectedFilterCategory == "All" || data['category'] == _selectedFilterCategory;
          return matchesSearch && matchesCategory;
        }).toList();

        // Sort by updatedAt/createdAt descending manually
        docs.sort((a, b) {
          Timestamp? tA = (a.data() as Map)['createdAt'] as Timestamp?;
          Timestamp? tB = (b.data() as Map)['createdAt'] as Timestamp?;
          if (tA == null) return 1;
          if (tB == null) return -1;
          return tB.compareTo(tA);
        });

        if (docs.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.shopping_cart_outlined, size: 64, color: Colors.grey[300]),
                const SizedBox(height: 16),
                const Text("No items found in your inventory", style: TextStyle(color: Colors.grey, fontSize: 16)),
              ],
            ),
          );
        }

        return GridView.builder(
          padding: const EdgeInsets.all(24),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: isMobile ? 2 : (constraints.maxWidth > 1400 ? 5 : 4),
            crossAxisSpacing: 20,
            mainAxisSpacing: 20,
            childAspectRatio: 0.72,
          ),
          itemCount: docs.length,
          itemBuilder: (context, index) {
            final doc = docs[index];
            final data = doc.data() as Map<String, dynamic>;
            return _buildProductCard(doc.id, data);
          },
        );
      },
    );
  }

  Widget _buildProductCard(String id, Map<String, dynamic> data) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.04), blurRadius: 15, offset: const Offset(0, 4))],
        border: Border.all(color: const Color(0xFFF1F5F9)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Stack(
              children: [
                ClipRRect(
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
                  child: Image.network(
                    data['imageUrl'] ?? "",
                    width: double.infinity,
                    height: double.infinity,
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stackTrace) => Container(
                      width: double.infinity,
                      color: const Color(0xFFF8FAFC), 
                      child: const Icon(Icons.image_not_supported_outlined, color: Colors.grey)
                    ),
                  ),
                ),
                Positioned(
                  top: 8, right: 8,
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.9),
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.1), blurRadius: 4)],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.edit_rounded, size: 18, color: Colors.blue),
                          onPressed: () => _openItemDialog(docId: id, existingData: data),
                        ),
                        const SizedBox(width: 4),
                        IconButton(
                          icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Colors.red),
                          onPressed: () => _deleteItem(id, data['imageUrl'] ?? ""),
                        ),
                      ],
                    ),
                  ),
                )
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  data['category']?.toString().toUpperCase() ?? "OTHERS",
                  style: const TextStyle(color: Color(0xFF2563EB), fontSize: 9, fontWeight: FontWeight.w800, letterSpacing: 0.8),
                ),
                const SizedBox(height: 4),
                Text(
                  data['name'] ?? "Unnamed Item",
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: Color(0xFF1E293B)),
                ),
                const SizedBox(height: 8),
                Text(
                  "₹${(data['price'] ?? 0.0).toStringAsFixed(2)}",
                  style: const TextStyle(fontWeight: FontWeight.w900, color: Color(0xFF1E293B), fontSize: 17),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}