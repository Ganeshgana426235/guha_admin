import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../navigation_sidebar.dart';

class RequestsScreen extends StatelessWidget {
  const RequestsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final FirebaseFirestore _firestore = FirebaseFirestore.instance;

    return LayoutBuilder(
      builder: (context, constraints) {
        bool isMobile = constraints.maxWidth < 1000;

        return Scaffold(
          appBar: isMobile
              ? AppBar(
                  title: const Text("Access Requests", style: TextStyle(fontWeight: FontWeight.bold)),
                  backgroundColor: Colors.white,
                  elevation: 0.5,
                )
              : null,
          drawer: isMobile ? const NavigationSidebar(currentRoute: '/requests') : null,
          body: Row(
            children: [
              if (!isMobile)
                const SizedBox(
                  width: 260,
                  child: NavigationSidebar(currentRoute: '/requests'),
                ),
              Expanded(
                child: Container(
                  decoration: const BoxDecoration(
                    color: Color(0xFFF8FAFC),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: EdgeInsets.all(isMobile ? 16 : 32),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text("Access Requests", style: TextStyle(fontSize: 32, fontWeight: FontWeight.bold)),
                            const Text("Review and manage user credential requests", style: TextStyle(color: Colors.grey)),
                          ],
                        ),
                      ),
                      Expanded(
                        child: StreamBuilder<QuerySnapshot>(
                          stream: _firestore.collection('requests').orderBy('timestamp', descending: true).snapshots(),
                          builder: (context, snapshot) {
                            if (snapshot.connectionState == ConnectionState.waiting) {
                              return const Center(child: CircularProgressIndicator());
                            }
                            if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                              return const Center(child: Text("No requests found"));
                            }

                            final requests = snapshot.data!.docs;

                            return ListView.builder(
                              padding: EdgeInsets.symmetric(horizontal: isMobile ? 16 : 32),
                              itemCount: requests.length,
                              itemBuilder: (context, index) {
                                var doc = requests[index];
                                var data = doc.data() as Map<String, dynamic>;
                                String docId = doc.id;
                                
                                // Handling status with default 'pending'
                                String status = data['status'] ?? 'pending';
                                
                                return _buildRequestCard(context, docId, data, status, _firestore);
                              },
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildRequestCard(BuildContext context, String docId, Map<String, dynamic> data, String status, FirebaseFirestore firestore) {
    Color statusColor;
    switch (status.toLowerCase()) {
      case 'completed':
        statusColor = Colors.green;
        break;
      case 'rejected':
        statusColor = Colors.red;
        break;
      default:
        statusColor = Colors.orange; // pending
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Colors.grey.shade200),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  backgroundColor: statusColor.withOpacity(0.1),
                  child: Icon(Icons.person, color: statusColor),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(data['name'] ?? "Unknown Name", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                      Text(data['email'] ?? "No Email", style: TextStyle(color: Colors.grey.shade600, fontSize: 13)),
                      const SizedBox(height: 8),
                      Text("Org: ${data['organization'] ?? 'Not Specified'}", style: const TextStyle(fontSize: 12)),
                      Text("Phone: ${data['phone'] ?? 'N/A'}", style: const TextStyle(fontSize: 12)),
                      const SizedBox(height: 4),
                      // Added requested password display
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.blueGrey.withOpacity(0.05),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          "Requested Password: ${data['requestedPassword'] ?? 'N/A'}", 
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.blueGrey)
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: statusColor.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    status.toUpperCase(),
                    style: TextStyle(color: statusColor, fontSize: 10, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            const Divider(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                // Dropdown for Status Change (Simplified options)
                PopupMenuButton<String>(
                  onSelected: (value) async {
                    await firestore.collection('requests').doc(docId).update({'status': value});
                  },
                  itemBuilder: (context) => [
                    const PopupMenuItem(value: 'pending', child: Text("Set Pending")),
                    const PopupMenuItem(value: 'completed', child: Text("Set Completed")),
                    const PopupMenuItem(value: 'rejected', child: Text("Set Rejected")),
                  ],
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      border: Border.all(color: Colors.grey.shade300),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Row(
                      children: [
                        Text("Update Status", style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                        Icon(Icons.arrow_drop_down, size: 16),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                // Delete Action
                IconButton(
                  onPressed: () => _confirmDelete(context, docId, firestore),
                  icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 20),
                  tooltip: "Delete Request",
                ),
              ],
            )
          ],
        ),
      ),
    );
  }

  void _confirmDelete(BuildContext context, String docId, FirebaseFirestore firestore) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Delete Request?"),
        content: const Text("This action cannot be undone. Are you sure you want to remove this request?"),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text("Cancel")),
          TextButton(
            onPressed: () async {
              await firestore.collection('requests').doc(docId).delete();
              if (context.mounted) Navigator.pop(context);
            },
            child: const Text("Delete", style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }
}