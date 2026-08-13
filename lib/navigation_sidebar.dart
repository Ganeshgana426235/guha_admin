import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';

class NavigationSidebar extends StatelessWidget {
  final String currentRoute;
  const NavigationSidebar({super.key, required this.currentRoute});

  @override
  Widget build(BuildContext context) {
    return Drawer(
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
      child: Column(
        children: [
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(24.0),
              child: Row(
                children: [
                  const Icon(Icons.badge, color: Colors.blue, size: 30),
                  const SizedBox(width: 10),
                  const Text("ID Master", 
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                ],
              ),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _sectionHeader("CORE"),
                  _buildMenuItem(context, Icons.dashboard_outlined, "Dashboard", "/dashboard"),
                  _buildMenuItem(context, Icons.business_outlined, "Organisations", "/organisations"),
                  _buildMenuItem(context, Icons.people_outline, "Users", "/users"),
                  _buildMenuItem(context, Icons.assignment_outlined, "ID Requests", "/requests"),
                  
                  const Divider(),
                  _sectionHeader("DESIGN"),
                  _buildMenuItem(context, Icons.layers_outlined, "Templates", "/templates"),
                  _buildMenuItem(context, Icons.collections_bookmark_outlined, "Sample Templates", "/sample_templates"),
                  _buildMenuItem(context, Icons.sell_outlined, "Sample Tags", "/sample_tags"),
                  
                  const Divider(),
                  _sectionHeader("STORE"),
                  _buildMenuItem(context, Icons.storefront_outlined, "Store Inventory", "/store"),
                  _buildMenuItem(context, Icons.shopping_bag_outlined, "Store Orders", "/store_requests"),
                ],
              ),
            ),
          ),
          const Divider(),
          _buildMenuItem(context, Icons.settings_outlined, "Settings", "/settings"),
          ListTile(
            leading: const Icon(Icons.logout, color: Colors.redAccent),
            title: const Text("Logout", style: TextStyle(color: Colors.redAccent)),
            onTap: () async {
              final confirm = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text("Logout"),
                  content: const Text("Are you sure you want to sign out?"),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text("Cancel")),
                    TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text("Logout")),
                  ],
                ),
              );
              if (confirm == true) {
                await FirebaseAuth.instance.signOut();
              }
            },
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }

  Widget _sectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 24, top: 16, bottom: 8),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.bold,
          color: Colors.grey.shade600,
          letterSpacing: 1.2,
        ),
      ),
    );
  }

  Widget _buildMenuItem(BuildContext context, IconData icon, String title, String route) {
    // Check for both exact match and default root path
    bool isSelected = currentRoute == route || (currentRoute == '/' && route == '/dashboard');
    
    return ListTile(
      leading: Icon(icon, color: isSelected ? Colors.blue : Colors.grey.shade600),
      title: Text(title, 
        style: TextStyle(
          color: isSelected ? Colors.blue : Colors.black87, 
          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
          fontSize: 14)),
      onTap: () {
        if (Scaffold.of(context).isDrawerOpen) Navigator.pop(context);
        if (currentRoute != route) Navigator.pushReplacementNamed(context, route);
      },
      selected: isSelected,
      selectedTileColor: Colors.blue.withOpacity(0.05),
      dense: true,
      visualDensity: VisualDensity.compact,
    );
  }
}