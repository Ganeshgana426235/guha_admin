import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../navigation_sidebar.dart';

class StoreRequestsScreen extends StatefulWidget {
  const StoreRequestsScreen({super.key});

  @override
  State<StoreRequestsScreen> createState() => _StoreRequestsScreenState();
}

class _StoreRequestsScreenState extends State<StoreRequestsScreen> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = "";
  String _statusFilter = "All";
  
  // Track selected orders for bulk deletion
  final Set<String> _selectedOrderIds = {};

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  // Manual Date Formatter
  String _formatDate(DateTime date) {
    final months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    String month = months[date.month - 1];
    String day = date.day.toString().padLeft(2, '0');
    int hour = date.hour > 12 ? date.hour - 12 : (date.hour == 0 ? 12 : date.hour);
    String minute = date.minute.toString().padLeft(2, '0');
    String period = date.hour >= 12 ? "PM" : "AM";
    return "$month $day, ${date.year} • $hour:$minute $period";
  }

  // Helper to get status color
  Color _getStatusColor(String? status) {
    switch (status?.toLowerCase()) {
      case 'delivered':
        return Colors.green;
      case 'shipped':
        return Colors.blue;
      case 'confirmed':
        return Colors.teal;
      case 'rejected':
      case 'cancelled':
        return Colors.red;
      case 'pending':
      case 'ordered':
      default:
        return Colors.orange;
    }
  }

  Future<void> _updateStatus(String docId, String newStatus) async {
    try {
      await _firestore.collection('store_requests').doc(docId).update({
        'status': newStatus,
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Order marked as ${newStatus.toUpperCase()}")),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Error updating status: $e")),
        );
      }
    }
  }

  // Single Delete
  Future<void> _deleteRequest(String docId) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Delete Request?"),
        content: const Text("This will permanently remove this order from the database."),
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
      await _firestore.collection('store_requests').doc(docId).delete();
      setState(() {
        _selectedOrderIds.remove(docId); // Remove from selection if deleted individually
      });
    }
  }

  // Bulk Delete
  Future<void> _deleteSelectedOrders() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Delete Selected Orders?"),
        content: Text("This will permanently remove ${_selectedOrderIds.length} orders from the database. This action cannot be undone."),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text("Cancel")),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            child: const Text("Delete All", style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirm == true) {
      try {
        // Use a write batch for performance and safety
        final batch = _firestore.batch();
        for (String id in _selectedOrderIds) {
          batch.delete(_firestore.collection('store_requests').doc(id));
        }
        await batch.commit();

        if (mounted) {
          setState(() {
            _selectedOrderIds.clear();
          });
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text("Selected orders deleted successfully")),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text("Error deleting orders: $e")),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      bool isMobile = constraints.maxWidth < 900;

      return Scaffold(
        backgroundColor: const Color(0xFFF1F5F9),
        drawer: isMobile ? const NavigationSidebar(currentRoute: '/store_requests') : null,
        body: Row(
          children: [
            if (!isMobile)
              const SizedBox(width: 260, child: NavigationSidebar(currentRoute: '/store_requests')),
            Expanded(
              child: Column(
                children: [
                  _buildHeader(isMobile),
                  _buildFilterBar(),
                  Expanded(child: _buildRequestList()),
                ],
              ),
            ),
          ],
        ),
      );
    });
  }

  Widget _buildHeader(bool isMobile) {
    return Container(
      padding: const EdgeInsets.all(20),
      color: Colors.white,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (isMobile)
                Builder(
                  builder: (context) => IconButton(
                    icon: const Icon(Icons.menu, color: Colors.black87),
                    onPressed: () => Scaffold.of(context).openDrawer(),
                  ),
                ),
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text("Store Orders", style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                  Text("Manage incoming store purchase requests", style: TextStyle(color: Colors.grey, fontSize: 12)),
                ],
              ),
              const Spacer(),
              // Toggle between the shopping bag icon and the bulk delete button
              if (_selectedOrderIds.isNotEmpty)
                ElevatedButton.icon(
                  onPressed: _deleteSelectedOrders,
                  icon: const Icon(Icons.delete_sweep, color: Colors.white, size: 20),
                  label: Text("Delete (${_selectedOrderIds.length})", style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.red,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                )
              else
                const CircleAvatar(
                  backgroundColor: Color(0xFFE0E7FF), 
                  child: Icon(Icons.shopping_bag, color: Colors.blueAccent)
                ),
            ],
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _searchController,
            onChanged: (v) => setState(() => _searchQuery = v),
            decoration: InputDecoration(
              hintText: "Search by Order ID, Customer Name, or Phone...",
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

  Widget _buildFilterBar() {
    final filters = ["All", "Pending", "Confirmed", "Shipped", "Delivered", "Rejected", "Cancelled"];
    return Container(
      height: 60,
      color: Colors.white,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: filters.length,
        itemBuilder: (context, i) {
          final filter = filters[i];
          final isSelected = _statusFilter == filter;
          return Padding(
            padding: const EdgeInsets.only(right: 8, top: 12, bottom: 12),
            child: ChoiceChip(
              label: Text(filter, style: TextStyle(fontSize: 12, color: isSelected ? Colors.white : Colors.black87)),
              selected: isSelected,
              onSelected: (val) => setState(() {
                _statusFilter = filter;
                _selectedOrderIds.clear(); // Clear selections when changing filters to prevent confusion
              }),
              selectedColor: Colors.blueAccent,
              backgroundColor: Colors.grey[100],
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide.none),
            ),
          );
        },
      ),
    );
  }

  Widget _buildRequestList() {
    return StreamBuilder<QuerySnapshot>(
      stream: _firestore.collection('store_requests').orderBy('createdAt', descending: true).snapshots(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());

        final docs = snapshot.data!.docs.where((doc) {
          final data = doc.data() as Map<String, dynamic>;
          final rawStatus = (data['status'] ?? "pending").toString().toLowerCase();
          
          final status = (rawStatus == 'ordered') ? 'pending' : rawStatus;

          final searchLower = _searchQuery.toLowerCase();
          final matchesSearch = searchLower.isEmpty ||
              doc.id.toLowerCase().contains(searchLower) ||
              (data['customerName'] ?? "").toString().toLowerCase().contains(searchLower) ||
              (data['mobile'] ?? "").toString().toLowerCase().contains(searchLower);

          bool matchesStatus = false;
          if (_statusFilter == "All") {
            matchesStatus = true;
          } else {
            matchesStatus = status == _statusFilter.toLowerCase();
          }

          return matchesSearch && matchesStatus;
        }).toList();

        if (docs.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.inventory_rounded, size: 64, color: Colors.grey[300]),
                const SizedBox(height: 16),
                Text(
                  _searchQuery.isNotEmpty ? "No results found" : "No $_statusFilter orders found", 
                  style: const TextStyle(color: Colors.grey)
                ),
              ],
            ),
          );
        }

        return ListView.builder(
          padding: const EdgeInsets.all(20),
          itemCount: docs.length,
          itemBuilder: (context, index) {
            final doc = docs[index];
            final data = doc.data() as Map<String, dynamic>;
            return _buildOrderCard(doc.id, data);
          },
        );
      },
    );
  }

  Widget _buildOrderCard(String id, Map<String, dynamic> data) {
    final rawStatus = data['status'] ?? "pending";
    String currentStatus = rawStatus.toString().toLowerCase();
    if (currentStatus == 'ordered') currentStatus = 'pending'; 

    final items = data['items'] as List? ?? [];
    
    DateTime date;
    if (data['createdAt'] != null && data['createdAt'] is Timestamp) {
      date = (data['createdAt'] as Timestamp).toDate();
    } else {
      date = DateTime.now();
    }
    
    final formattedDate = _formatDate(date);
    
    final validStatuses = ['pending', 'confirmed', 'shipped', 'delivered', 'rejected', 'cancelled'];
    if (!validStatuses.contains(currentStatus)) currentStatus = 'pending';

    final isSelected = _selectedOrderIds.contains(id);

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: isSelected ? Colors.blueAccent.withOpacity(0.05) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: isSelected ? Colors.blueAccent.withOpacity(0.5) : Colors.transparent, width: 1.5),
        boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 10, offset: const Offset(0, 4))],
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8), // Adjusted padding to fit checkbox
          leading: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Checkbox(
                value: isSelected,
                activeColor: Colors.blueAccent,
                onChanged: (bool? value) {
                  setState(() {
                    if (value == true) {
                      _selectedOrderIds.add(id);
                    } else {
                      _selectedOrderIds.remove(id);
                    }
                  });
                },
              ),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: _getStatusColor(currentStatus).withOpacity(0.1), shape: BoxShape.circle),
                child: Icon(Icons.person, color: _getStatusColor(currentStatus), size: 20),
              ),
            ],
          ),
          title: Text(data['customerName'] ?? "Unknown Customer", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text("ID: ${id.substring(0, 8).toUpperCase()}", style: const TextStyle(fontSize: 11, color: Colors.grey, fontWeight: FontWeight.bold)),
              Text("Total: ₹${data['totalAmount'] ?? 0} • $formattedDate", style: const TextStyle(fontSize: 12)),
            ],
          ),
          trailing: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(color: _getStatusColor(currentStatus), borderRadius: BorderRadius.circular(20)),
            child: Text(currentStatus.toUpperCase(), style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.bold)),
          ),
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 20, right: 20, bottom: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Divider(height: 1),
                  const SizedBox(height: 16),
                  const Text("CUSTOMER DETAILS", style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.blueAccent, letterSpacing: 0.5)),
                  const SizedBox(height: 12),
                  _infoRow(Icons.phone_outlined, data['mobile'] ?? "N/A"),
                  _infoRow(Icons.email_outlined, data['email'] ?? "N/A"),
                  _infoRow(Icons.location_on_outlined, data['address'] ?? "N/A"),
                  const SizedBox(height: 20),
                  const Text("ORDERED ITEMS", style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.blueAccent, letterSpacing: 0.5)),
                  const SizedBox(height: 8),
                  ...items.map((item) {
                    final double price = (item['price'] ?? 0).toDouble();
                    final int quantity = (item['quantity'] ?? 0).toInt();
                    
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: ClipRRect(
                        borderRadius: BorderRadius.circular(8), 
                        child: (item['imageUrl'] != null && item['imageUrl'].toString().isNotEmpty)
                          ? Image.network(
                              item['imageUrl'], 
                              width: 44, 
                              height: 44, 
                              fit: BoxFit.cover,
                              errorBuilder: (context, error, stackTrace) => Container(color: Colors.grey[100], width: 44, height: 44, child: const Icon(Icons.image, size: 20)),
                            )
                          : Container(color: Colors.grey[100], width: 44, height: 44, child: const Icon(Icons.image, size: 20)),
                      ),
                      title: Text(item['name'] ?? "Item", style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                      subtitle: Text("Qty: $quantity x ₹$price", style: const TextStyle(fontSize: 12)),
                      trailing: Text("₹${(price * quantity).toStringAsFixed(2)}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                    );
                  }),
                  const SizedBox(height: 12),
                  const Divider(),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _actionButton(
                        icon: Icons.delete_outline,
                        label: "Delete",
                        color: Colors.red,
                        onPressed: () => _deleteRequest(id),
                      ),
                      
                      Row(
                        children: [
                          const Text("Status: ", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.grey)),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            decoration: BoxDecoration(
                              color: Colors.grey[100],
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: Colors.grey[300]!)
                            ),
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<String>(
                                value: currentStatus,
                                isDense: true,
                                icon: const Icon(Icons.arrow_drop_down, size: 20, color: Colors.blueAccent),
                                style: const TextStyle(fontSize: 13, color: Colors.black87, fontWeight: FontWeight.w700),
                                items: validStatuses.map((String statusVal) {
                                  return DropdownMenuItem<String>(
                                    value: statusVal,
                                    child: Text(statusVal[0].toUpperCase() + statusVal.substring(1)),
                                  );
                                }).toList(),
                                onChanged: (newVal) {
                                  if (newVal != null && newVal != currentStatus) {
                                    _updateStatus(id, newVal);
                                  }
                                },
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  )
                ],
              ),
            )
          ],
        ),
      ),
    );
  }

  Widget _infoRow(IconData icon, String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: Colors.grey[600]),
          const SizedBox(width: 12),
          Expanded(child: Text(text, style: TextStyle(fontSize: 13, color: Colors.grey[800]))),
        ],
      ),
    );
  }

  Widget _actionButton({required IconData icon, required String label, required Color color, required VoidCallback onPressed}) {
    return TextButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 18, color: color),
      label: Text(label, style: TextStyle(color: color, fontSize: 13)),
      style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 12)),
    );
  }
}