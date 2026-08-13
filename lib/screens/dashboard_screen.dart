import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../navigation_sidebar.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final FirebaseFirestore _firestore = FirebaseFirestore.instance;

    return LayoutBuilder(
      builder: (context, constraints) {
        bool isMobile = constraints.maxWidth < 1000;

        return Scaffold(
          appBar: isMobile
              ? AppBar(
                  title: const Text("ID Master", style: TextStyle(fontWeight: FontWeight.bold)),
                  backgroundColor: Colors.white,
                  elevation: 0.5,
                  // Correctly triggers the drawer on mobile
                  leading: Builder(
                    builder: (context) => IconButton(
                      icon: const Icon(Icons.menu),
                      onPressed: () => Scaffold.of(context).openDrawer(),
                    ),
                  ),
                )
              : null,
          drawer: isMobile ? const NavigationSidebar(currentRoute: '/') : null,
          body: Row(
            children: [
              if (!isMobile)
                const SizedBox(
                  width: 260,
                  child: NavigationSidebar(currentRoute: '/'),
                ),
              Expanded(
                child: Container(
                  decoration: const BoxDecoration(
                    color: Color(0xFFF8FAFC),
                  ),
                  child: SingleChildScrollView(
                    padding: EdgeInsets.all(isMobile ? 16 : 32),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text("Dashboard", style: TextStyle(fontSize: 32, fontWeight: FontWeight.bold)),
                        const Text("Overview of your ID card issuance system", style: TextStyle(color: Colors.grey)),
                        const SizedBox(height: 30),

                        // Stats Grid with Nested Streams for real-time counts
                        StreamBuilder<QuerySnapshot>(
                          stream: _firestore.collection('organisation').snapshots(),
                          builder: (context, orgSnap) {
                            int orgCount = orgSnap.hasData ? orgSnap.data!.docs.length : 0;
                            
                            return StreamBuilder<QuerySnapshot>(
                              stream: _firestore.collection('requests').snapshots(),
                              builder: (context, reqSnap) {
                                int totalRequests = reqSnap.hasData ? reqSnap.data!.docs.length : 0;
                                int pendingRequests = reqSnap.hasData 
                                    ? reqSnap.data!.docs.where((doc) => (doc.data() as Map<String, dynamic>)['status'] == 'pending' || (doc.data() as Map<String, dynamic>)['status'] == null).length 
                                    : 0;

                                return StreamBuilder<QuerySnapshot>(
                                  stream: _firestore.collection('store_requests').snapshots(),
                                  builder: (context, storeReqSnap) {
                                    int totalStoreReq = storeReqSnap.hasData ? storeReqSnap.data!.docs.length : 0;
                                    int pendingStoreReq = storeReqSnap.hasData 
                                        ? storeReqSnap.data!.docs.where((doc) => (doc.data() as Map<String, dynamic>)['status'] == 'pending' || (doc.data() as Map<String, dynamic>)['status'] == null).length 
                                        : 0;

                                    // Real Count for Sample Templates
                                    return StreamBuilder<QuerySnapshot>(
                                      stream: _firestore.collection('sample_templates').snapshots(),
                                      builder: (context, templateSnap) {
                                        int templateCount = templateSnap.hasData ? templateSnap.data!.docs.length : 0;

                                        // Real Count for Sample Tags
                                        return StreamBuilder<QuerySnapshot>(
                                          stream: _firestore.collection('sample_tags').snapshots(),
                                          builder: (context, tagSnap) {
                                            int tagCount = tagSnap.hasData ? tagSnap.data!.docs.length : 0;

                                            return GridView.count(
                                              shrinkWrap: true,
                                              physics: const NeverScrollableScrollPhysics(),
                                              crossAxisCount: isMobile ? 2 : 5, 
                                              crossAxisSpacing: 16,
                                              mainAxisSpacing: 16,
                                              childAspectRatio: isMobile ? 1.2 : 1.3,
                                              children: [
                                                _statCard(context, "Organisations", orgCount.toString(), Icons.business, Colors.blue, '/organisations'),
                                                _statCard(context, "Sample Templates", templateCount.toString(), Icons.layers, Colors.purple, '/sample_templates'),
                                                _statCard(context, "Sample Tags", tagCount.toString(), Icons.sell, Colors.green, '/sample_tags'),
                                                _statCard(context, "User Requests", "$totalRequests ($pendingRequests Pending)", Icons.assignment_outlined, Colors.indigo, '/requests'),
                                                _statCard(context, "Store Requests", "$totalStoreReq ($pendingStoreReq Pending)", Icons.storefront, Colors.orange, '/store_requests'),
                                              ],
                                            );
                                          }
                                        );
                                      }
                                    );
                                  }
                                );
                              }
                            );
                          }
                        ),

                        const SizedBox(height: 40),
                        const Text("Quick Actions", style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 20),

                        GridView.count(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          crossAxisCount: isMobile ? 2 : 4,
                          crossAxisSpacing: 16,
                          mainAxisSpacing: 16,
                          childAspectRatio: 2,
                          children: [
                            _actionCard(context, "Issue New ID", Icons.add_card, Colors.blue, '/organisations'),
                            _actionCard(context, "Add Users", Icons.person_add_alt, Colors.blue, '/users'),
                            _actionCard(context, "Create Template", Icons.dashboard_customize_outlined, Colors.purple, '/templates'),
                            _actionCard(context, "Store", Icons.store_mall_directory_outlined, Colors.orange, '/store'),
                          ],
                        ),

                        const SizedBox(height: 40),
                        const Text("Recent Activity", style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 20),

                        Card(
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                            side: BorderSide(color: Colors.grey.shade200),
                          ),
                          child: SizedBox(
                            width: double.infinity,
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: DataTable(
                                columns: const [
                                  DataColumn(label: Text('User Name')),
                                  DataColumn(label: Text('ID Number')),
                                  DataColumn(label: Text('Template')),
                                  DataColumn(label: Text('Status')),
                                ],
                                rows: [
                                  _activityRow("Sarah Jenkins", "ID-2024-884", "Corporate Std", "Active", Colors.green),
                                  _activityRow("Raj Patel", "ID-2024-883", "Executive Badge", "Active", Colors.green),
                                  _activityRow("Amara Okafor", "ID-2024-882", "Visitor Pass", "Pending", Colors.orange),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _statCard(BuildContext context, String label, String value, IconData icon, Color color, String? route) {
    return InkWell(
      onTap: route != null ? () => Navigator.pushReplacementNamed(context, route) : null,
      child: Card(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: Colors.grey.shade200),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: color, size: 24),
              const SizedBox(height: 10),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(value, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              ),
              Text(label, style: const TextStyle(color: Colors.grey, fontSize: 12)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _actionCard(BuildContext context, String title, IconData icon, Color color, String? route) {
    return InkWell(
      onTap: () {
        if (route != null) Navigator.pushReplacementNamed(context, route);
      },
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.grey.shade200),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color),
            const SizedBox(width: 10),
            Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }

  DataRow _activityRow(String name, String id, String template, String status, Color statusColor) {
    return DataRow(cells: [
      DataCell(Text(name, style: const TextStyle(fontWeight: FontWeight.w500))),
      DataCell(Text(id)),
      DataCell(Text(template)),
      DataCell(Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: statusColor.withOpacity(0.1),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(status, style: TextStyle(color: statusColor, fontSize: 12, fontWeight: FontWeight.bold)),
      )),
    ]);
  }
}