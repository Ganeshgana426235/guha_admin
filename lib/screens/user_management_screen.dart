import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../navigation_sidebar.dart';

class UserManagementScreen extends StatefulWidget {
  const UserManagementScreen({super.key});

  @override
  State<UserManagementScreen> createState() => _UserManagementScreenState();
}

class _UserManagementScreenState extends State<UserManagementScreen> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  // Form Controllers
  final _emailCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  
  // Search Controller
  final _userSearchCtrl = TextEditingController();
  String _userSearchQuery = "";
  
  String _selectedRole = "User";
  String _authMethod = "Phone"; // "Phone" or "Email"
  List<String> _selectedSchools = []; 
  List<String> _selectedTemplates = []; 
  
  bool _isLoading = false;
  bool _isEditing = false;
  String? _editingUserId; // Can be email or phone number

  @override
  void dispose() {
    _emailCtrl.dispose();
    _phoneCtrl.dispose();
    _passCtrl.dispose();
    _nameCtrl.dispose();
    _userSearchCtrl.dispose();
    super.dispose();
  }

  void _clearForm() {
    _emailCtrl.clear();
    _phoneCtrl.clear();
    _passCtrl.clear();
    _nameCtrl.clear();
    _selectedRole = "User";
    _authMethod = "Phone";
    _selectedSchools = [];
    _selectedTemplates = [];
    _isEditing = false;
    _editingUserId = null;
  }

  // --- ACTIONS ---

  Future<void> _sendPasswordReset(String email) async {
    if (email.isEmpty || email == 'N/A') {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("No email associated with this account.")));
      return;
    }
    try {
      await _auth.sendPasswordResetEmail(email: email);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Password reset link sent to $email"), backgroundColor: Colors.green)
        );
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Error: $e"), backgroundColor: Colors.red));
    }
  }

  Future<void> _deleteUser(String docId, String name) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Delete User"),
        content: Text("Are you sure you want to delete the record for $name? This action cannot be undone."),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text("Cancel")),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text("Delete", style: TextStyle(color: Colors.red))),
        ],
      ),
    );

    if (confirm == true) {
      try {
        await _firestore.collection('users').doc(docId).delete();
        if (mounted) {
          if (Navigator.canPop(context)) Navigator.pop(context); // Close detail view
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("User deleted successfully")));
        }
      } catch (e) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Error: $e")));
      }
    }
  }

  void _navigateToOrganisation(String orgName) {
    Navigator.pop(context); // Close the bottom sheet
    // Push to organisations screen passing the selected organisation name
    Navigator.pushNamed(
      context, 
      '/organisations', 
      arguments: orgName,
    );
  }

  // --- USER PROFILE DETAIL VIEW ---

  void _showUserDetails(String docId, Map<String, dynamic> data) {
    final List schoolList = (data['schoolNames'] is List) 
        ? data['schoolNames'] 
        : (data['schoolName'] != null ? [data['schoolName']] : []);
        
    final List templateList = (data['templates'] is List) 
        ? data['templates'] 
        : [];

    final String phone = data['phoneNumber'] ?? (docId.startsWith('+') ? docId : 'N/A');
    final String email = data['email'] ?? (docId.contains('@') ? docId : 'N/A');

    final Timestamp? createdTS = data['createdAt'] as Timestamp?;
    String dateStr = "Unknown";
    if (createdTS != null) {
      DateTime dt = createdTS.toDate();
      dateStr = "${dt.day}/${dt.month}/${dt.year}";
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        height: MediaQuery.of(context).size.height * 0.85,
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.grey[300], borderRadius: BorderRadius.circular(10)))),
            const SizedBox(height: 24),
            Row(
              children: [
                CircleAvatar(
                  radius: 35, 
                  backgroundColor: _getRoleColor(data['role']).withOpacity(0.1),
                  backgroundImage: (data['profileImageUrl'] != null && data['profileImageUrl'].toString().isNotEmpty) ? NetworkImage(data['profileImageUrl']) : null,
                  child: (data['profileImageUrl'] == null || data['profileImageUrl'].toString().isEmpty) 
                    ? Text(data['name']?[0].toUpperCase() ?? "?", style: TextStyle(fontSize: 28, color: _getRoleColor(data['role']), fontWeight: FontWeight.bold)) 
                    : null,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(data['name'] ?? 'N/A', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Icon(Icons.phone, size: 14, color: Colors.grey[600]),
                          const SizedBox(width: 4),
                          Text(phone, style: TextStyle(color: Colors.grey[600], fontSize: 13)),
                        ],
                      ),
                      if (email != 'N/A' && email.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Icon(Icons.email, size: 14, color: Colors.grey[600]),
                            const SizedBox(width: 4),
                            Text(email, style: TextStyle(color: Colors.grey[600], fontSize: 13)),
                          ],
                        ),
                      ],
                      const SizedBox(height: 2),
                      Text("Joined: $dateStr", style: TextStyle(color: Colors.grey[500], fontSize: 12)),
                    ],
                  ),
                ),
                Chip(label: Text(data['role'] ?? 'User'), backgroundColor: _getRoleColor(data['role']).withOpacity(0.1), side: BorderSide.none),
              ],
            ),
            const Divider(height: 40),
            
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text("Assigned Organisations", style: TextStyle(fontSize: 15, color: Colors.black87, fontWeight: FontWeight.bold)),
                    const Text("Click an organisation to navigate to its folder", style: TextStyle(fontSize: 12, color: Colors.grey)),
                    const SizedBox(height: 12),
                    if (schoolList.isEmpty) const Text("No organisations assigned", style: TextStyle(color: Colors.grey, fontStyle: FontStyle.italic)),
                    Wrap(
                      spacing: 8, runSpacing: 8,
                      children: schoolList.map((org) => ActionChip(
                        label: Text(org),
                        avatar: const Icon(Icons.business, size: 16, color: Colors.blueAccent),
                        backgroundColor: Colors.blue.shade50,
                        side: BorderSide(color: Colors.blue.shade100),
                        onPressed: () => _navigateToOrganisation(org),
                      )).toList(),
                    ),
                    const SizedBox(height: 32),

                    const Text("Available Templates", style: TextStyle(fontSize: 15, color: Colors.black87, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 12),
                    if (templateList.isEmpty) const Text("No specific templates assigned (or has access to all)", style: TextStyle(color: Colors.grey, fontStyle: FontStyle.italic)),
                    Wrap(
                      spacing: 8, runSpacing: 8,
                      children: templateList.map((tmpl) => FutureBuilder<DocumentSnapshot>(
                        // Fetching template image nicely for details view if needed, but simple chip is fine for speed.
                        future: _firestore.collection('templates').doc(tmpl).get(),
                        builder: (context, snapshot) {
                          String? imgUrl;
                          if (snapshot.hasData && snapshot.data!.exists) {
                            imgUrl = (snapshot.data!.data() as Map<String, dynamic>)['frontImageUrl'];
                          }
                          return Chip(
                            label: Text(tmpl),
                            avatar: imgUrl != null 
                              ? CircleAvatar(backgroundImage: NetworkImage(imgUrl))
                              : const Icon(Icons.style, size: 16, color: Colors.orange),
                            backgroundColor: Colors.orange.shade50,
                            side: BorderSide(color: Colors.orange.shade100),
                          );
                        }
                      )).toList(),
                    ),
                  ],
                ),
              ),
            ),
            
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(context);
                      _showUserDialog(docId: docId, userData: data);
                    },
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text("Edit Details"),
                  ),
                ),
                if (email != 'N/A' && email.isNotEmpty) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _sendPasswordReset(email),
                      icon: const Icon(Icons.lock_reset),
                      label: const Text("Reset Password"),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: TextButton.icon(
                onPressed: () => _deleteUser(docId, data['name']),
                style: TextButton.styleFrom(foregroundColor: Colors.red),
                icon: const Icon(Icons.delete_outline),
                label: const Text("Delete User Account"),
              ),
            ),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }

  // --- ADD / EDIT DIALOG ---

  Future<Map<String, List<Map<String, dynamic>>>> _fetchFilterOptions() async {
    final orgs = await _firestore.collection('organisation').get();
    final tmpls = await _firestore.collection('templates').get();
    return {
      'organisations': orgs.docs.map((d) => {'id': d.id}).toList(),
      'templates': tmpls.docs.map((d) => {'id': d.id, 'image': (d.data() as Map<String, dynamic>)['frontImageUrl']}).toList(),
    };
  }

  void _showUserDialog({String? docId, Map<String, dynamic>? userData}) {
    if (userData != null && docId != null) {
      _isEditing = true;
      _editingUserId = docId;
      _nameCtrl.text = userData['name'] ?? "";
      _emailCtrl.text = userData['email'] ?? "";
      _phoneCtrl.text = (userData['phoneNumber'] ?? "").replaceAll('+91', '');
      _selectedRole = userData['role'] ?? "User";
      _authMethod = docId.contains('@') ? "Email" : "Phone";
      
      if (userData['schoolNames'] is List) {
        _selectedSchools = List<String>.from(userData['schoolNames']);
      } else if (userData['schoolName'] != null) {
        _selectedSchools = [userData['schoolName']];
      } else {
        _selectedSchools = [];
      }

      if (userData['templates'] is List) {
        _selectedTemplates = List<String>.from(userData['templates']);
      } else {
        _selectedTemplates = [];
      }
    } else {
      _clearForm();
    }

    String orgSearch = "";
    String tmplSearch = "";

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) => AlertDialog(
          title: Text(_isEditing ? "Update User Access" : "Create New User"),
          content: SizedBox(
            width: 650,
            child: FutureBuilder<Map<String, List<Map<String, dynamic>>>>(
              future: _fetchFilterOptions(),
              builder: (context, snapshot) {
                if (!snapshot.hasData) return const SizedBox(height: 100, child: Center(child: CircularProgressIndicator()));
                
                // Apply internal search filters
                final orgOptions = snapshot.data!['organisations']!
                    .where((o) => o['id'].toString().toLowerCase().contains(orgSearch.toLowerCase()))
                    .toList();
                
                final templateOptions = snapshot.data!['templates']!
                    .where((t) => t['id'].toString().toLowerCase().contains(tmplSearch.toLowerCase()))
                    .toList();

                return SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Auth Method Toggle (Only when creating)
                      if (!_isEditing) ...[
                        Row(
                          children: [
                            const Text("Login Method: ", style: TextStyle(fontWeight: FontWeight.bold)),
                            Radio<String>(value: "Phone", groupValue: _authMethod, onChanged: (v) => setModalState(() => _authMethod = v!)),
                            const Text("Phone"),
                            const SizedBox(width: 16),
                            Radio<String>(value: "Email", groupValue: _authMethod, onChanged: (v) => setModalState(() => _authMethod = v!)),
                            const Text("Email"),
                          ],
                        ),
                        const SizedBox(height: 16),
                      ],

                      TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: "Full Name", border: OutlineInputBorder())),
                      const SizedBox(height: 16),

                      if (_authMethod == "Phone")
                        TextField(
                          controller: _phoneCtrl, 
                          enabled: !_isEditing, 
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(labelText: "Phone Number", prefixText: "+91 ", border: OutlineInputBorder())
                        )
                      else ...[
                        TextField(controller: _emailCtrl, enabled: !_isEditing, decoration: const InputDecoration(labelText: "Email Address", border: OutlineInputBorder())),
                        if (!_isEditing) ...[
                          const SizedBox(height: 16),
                          TextField(controller: _passCtrl, decoration: const InputDecoration(labelText: "Initial Password", border: OutlineInputBorder()), obscureText: true),
                        ]
                      ],

                      const SizedBox(height: 16),
                      DropdownButtonFormField<String>(
                        value: _selectedRole,
                        decoration: const InputDecoration(labelText: "System Role", border: OutlineInputBorder()),
                        onChanged: (v) => setModalState(() {
                          _selectedRole = v!;
                          if (_selectedRole == "Admin") _selectedSchools = ["all"];
                          else _selectedSchools.remove("all");
                        }),
                        items: ["Admin", "Manager", "User"].map((r) => DropdownMenuItem(value: r, child: Text(r))).toList(),
                      ),

                      if (_selectedRole != "Admin") ...[
                        const SizedBox(height: 24),
                        const Text("Organisation Access", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.blueGrey)),
                        const SizedBox(height: 8),
                        
                        TextField(
                          decoration: InputDecoration(
                            hintText: "Search Organisations...", 
                            prefixIcon: const Icon(Icons.search, size: 20),
                            isDense: true,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                          onChanged: (val) => setModalState(() => orgSearch = val),
                        ),
                        const SizedBox(height: 12),

                        if (_selectedRole == "Manager")
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text("Access to All Organizations", style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
                            value: _selectedSchools.contains("all"),
                            onChanged: (val) => setModalState(() => val! ? _selectedSchools = ["all"] : _selectedSchools.remove("all")),
                          ),
                        if (!_selectedSchools.contains("all"))
                          Wrap(
                            spacing: 8, runSpacing: 8,
                            children: orgOptions.map((orgMap) {
                              final String org = orgMap['id'];
                              final isSel = _selectedSchools.contains(org);
                              return FilterChip(
                                label: Text(org),
                                selected: isSel,
                                onSelected: (selected) => setModalState(() {
                                  if (_selectedRole == "User") {
                                    _selectedSchools = selected ? [org] : []; // Single org for User
                                  } else {
                                    selected ? _selectedSchools.add(org) : _selectedSchools.remove(org);
                                  }
                                }),
                              );
                            }).toList(),
                          ),

                        const SizedBox(height: 32),
                        const Text("Template Access", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.blueGrey)),
                        const Text("Select templates this user is allowed to use. Leave empty for none.", style: TextStyle(fontSize: 11, color: Colors.grey)),
                        const SizedBox(height: 8),

                        TextField(
                          decoration: InputDecoration(
                            hintText: "Search Templates...", 
                            prefixIcon: const Icon(Icons.search, size: 20),
                            isDense: true,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                          onChanged: (val) => setModalState(() => tmplSearch = val),
                        ),
                        const SizedBox(height: 12),

                        Wrap(
                          spacing: 8, runSpacing: 12,
                          children: templateOptions.map((tmplMap) {
                            final String tmplId = tmplMap['id'];
                            final String? img = tmplMap['image'];
                            final isSel = _selectedTemplates.contains(tmplId);
                            
                            return FilterChip(
                              label: Text(tmplId),
                              selected: isSel,
                              selectedColor: Colors.orange.shade100,
                              avatar: (img != null && img.isNotEmpty)
                                ? CircleAvatar(backgroundImage: NetworkImage(img))
                                : const Icon(Icons.style, size: 16),
                              onSelected: (selected) => setModalState(() {
                                selected ? _selectedTemplates.add(tmplId) : _selectedTemplates.remove(tmplId);
                              }),
                            );
                          }).toList(),
                        ),
                      ],
                    ],
                  ),
                );
              }
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("Cancel")),
            ElevatedButton(
              onPressed: _isLoading ? null : _processUser,
              style: ElevatedButton.styleFrom(backgroundColor: Colors.blueAccent, foregroundColor: Colors.white),
              child: Text(_isLoading ? "Processing..." : "Save User"),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _processUser() async {
    final name = _nameCtrl.text.trim();
    String docId = "";
    
    if (_selectedRole == "Admin") _selectedSchools = ["all"];

    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Name cannot be empty")));
      return;
    }

    if (!_isEditing) {
      if (_authMethod == "Phone") {
        if (_phoneCtrl.text.trim().length != 10) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Enter a valid 10-digit phone number")));
          return;
        }
        docId = "+91${_phoneCtrl.text.trim()}";
      } else {
        if (_emailCtrl.text.trim().isEmpty || _passCtrl.text.trim().isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Email and Password are required")));
          return;
        }
        docId = _emailCtrl.text.trim().toLowerCase();
      }
    } else {
      docId = _editingUserId!;
    }

    setState(() => _isLoading = true);
    try {
      if (_isEditing) {
        // Just update existing document fields
        await _firestore.collection('users').doc(docId).set({
          'name': name,
          'role': _selectedRole,
          'schoolNames': _selectedSchools,
          'templates': _selectedTemplates,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      } else {
        // Create new user
        final existingDoc = await _firestore.collection('users').doc(docId).get();
        if (existingDoc.exists) {
          throw Exception("A user with this ${_authMethod.toLowerCase()} already exists.");
        }

        String? uid;
        if (_authMethod == "Email") {
          UserCredential cred = await _auth.createUserWithEmailAndPassword(email: docId, password: _passCtrl.text.trim());
          uid = cred.user!.uid;
        }
        
        // For Phone Auth, we simply pre-create the Firestore doc. 
        // When they log in via OTP on the app, it will merge and act as an existing account.
        await _firestore.collection('users').doc(docId).set({
          'uid': uid, // Will be null for pre-created phone users until they log in
          'name': name,
          'email': _authMethod == "Email" ? docId : _emailCtrl.text.trim().toLowerCase(),
          'phoneNumber': _authMethod == "Phone" ? docId : "",
          'role': _selectedRole,
          'schoolNames': _selectedSchools,
          'templates': _selectedTemplates,
          'status': 'Active',
          'createdAt': FieldValue.serverTimestamp(),
        });
      }
      if (mounted) Navigator.pop(context);
      _clearForm();
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("User successfully saved!"), backgroundColor: Colors.green));
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Error: $e"), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      bool isMobile = constraints.maxWidth < 900;
      
      return Scaffold(
        appBar: isMobile ? AppBar(title: const Text("User Management"), elevation: 0) : null,
        drawer: isMobile ? const NavigationSidebar(currentRoute: '/users') : null,
        floatingActionButton: isMobile ? FloatingActionButton(
          onPressed: () => _showUserDialog(),
          child: const Icon(Icons.add),
        ) : null,
        body: Row(
          children: [
            if (!isMobile) const SizedBox(width: 260, child: NavigationSidebar(currentRoute: '/users')),
            Expanded(
              child: Padding(
                padding: EdgeInsets.all(isMobile ? 16 : 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!isMobile)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text("User Management", style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold)),
                          ElevatedButton.icon(
                            onPressed: () => _showUserDialog(), 
                            icon: const Icon(Icons.add), 
                            label: const Text("Add New User"),
                            style: ElevatedButton.styleFrom(backgroundColor: Colors.blueAccent, foregroundColor: Colors.white),
                          ),
                        ],
                      ),
                    const SizedBox(height: 24),
                    
                    // --- USER SEARCH BAR ---
                    TextField(
                      controller: _userSearchCtrl,
                      onChanged: (v) => setState(() => _userSearchQuery = v),
                      decoration: InputDecoration(
                        hintText: "Search users by name, phone, email, or org...",
                        prefixIcon: const Icon(Icons.search),
                        filled: true,
                        fillColor: Colors.grey[50],
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                      ),
                    ),
                    const SizedBox(height: 16),

                    Expanded(
                      child: Card(
                        elevation: 0,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: Colors.grey.shade200)),
                        child: StreamBuilder<QuerySnapshot>(
                          stream: _firestore.collection('users').orderBy('createdAt', descending: true).snapshots(),
                          builder: (context, snapshot) {
                            if (snapshot.hasError) return Center(child: Text("Error: ${snapshot.error}"));
                            if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
                            
                            // Apply Search Filter locally
                            final docs = snapshot.data!.docs.where((doc) {
                              if (_userSearchQuery.isEmpty) return true;
                              
                              final data = doc.data() as Map<String, dynamic>;
                              final q = _userSearchQuery.toLowerCase();
                              
                              final name = (data['name'] ?? '').toString().toLowerCase();
                              final email = (data['email'] ?? '').toString().toLowerCase();
                              final phone = (data['phoneNumber'] ?? '').toString().toLowerCase();
                              final orgs = (data['schoolNames'] is List) 
                                  ? (data['schoolNames'] as List).join(' ').toLowerCase() 
                                  : '';

                              return name.contains(q) || 
                                     email.contains(q) || 
                                     phone.contains(q) || 
                                     orgs.contains(q);
                            }).toList();

                            if (docs.isEmpty) return const Center(child: Text("No users found matching criteria."));

                            return ListView.separated(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              itemCount: docs.length,
                              separatorBuilder: (context, index) => Divider(indent: 70, endIndent: 20, color: Colors.grey[100]),
                              itemBuilder: (context, index) {
                                final docId = docs[index].id;
                                final data = docs[index].data() as Map<String, dynamic>;
                                
                                final List schools = (data['schoolNames'] is List) ? data['schoolNames'] : [];
                                final List templates = (data['templates'] is List) ? data['templates'] : [];
                                
                                // Determine primary contact info for display
                                String primaryContact = data['phoneNumber'] ?? "";
                                if (primaryContact.isEmpty) primaryContact = data['email'] ?? docId;

                                return ListTile(
                                  leading: CircleAvatar(
                                    backgroundColor: _getRoleColor(data['role']).withOpacity(0.1),
                                    backgroundImage: (data['profileImageUrl'] != null && data['profileImageUrl'].toString().isNotEmpty) ? NetworkImage(data['profileImageUrl']) : null,
                                    child: (data['profileImageUrl'] == null || data['profileImageUrl'].toString().isEmpty) 
                                      ? Text(data['name']?[0].toUpperCase() ?? "?", style: TextStyle(color: _getRoleColor(data['role']), fontWeight: FontWeight.bold))
                                      : null,
                                  ),
                                  title: Text(data['name'] ?? 'N/A', style: const TextStyle(fontWeight: FontWeight.w600)),
                                  subtitle: Text("${data['role']} • $primaryContact\n${schools.length} Orgs • ${templates.length} Templates"),
                                  isThreeLine: true,
                                  trailing: const Icon(Icons.chevron_right, size: 18),
                                  onTap: () => _showUserDetails(docId, data),
                                );
                              },
                            );
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    });
  }

  Color _getRoleColor(String? role) {
    switch (role) {
      case 'Admin': return Colors.deepPurple;
      case 'Manager': return Colors.blue;
      default: return Colors.blueGrey;
    }
  }
}