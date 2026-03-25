import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!kIsWeb) {
    await GuardDatabase.instance.initialize();
  }
  runApp(const GuardApp());
}

class GuardApp extends StatelessWidget {
  const GuardApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Guard Invoice Log',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: Colors.red,
        brightness: Brightness.light,
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: Colors.red,
        brightness: Brightness.dark,
      ),
      home: const GuardHomePage(),
    );
  }
}

class PurchaseOrder {
  final int id;
  final String poNumber;

  PurchaseOrder({required this.id, required this.poNumber});

  Map<String, dynamic> toMap() => {'id': id, 'po_number': poNumber};

  static PurchaseOrder fromMap(Map<String, dynamic> map) =>
      PurchaseOrder(id: map['id'] as int, poNumber: map['po_number'] as String);
}

class GateEntry {
  final int? id;
  final String poNumber;
  final String supplierInvoiceNumber;
  final String vehicleNumber;
  final String driverName;
  final DateTime timestamp;
  final bool synced;

  GateEntry({
    this.id,
    required this.poNumber,
    required this.supplierInvoiceNumber,
    required this.vehicleNumber,
    required this.driverName,
    required this.timestamp,
    this.synced = false,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'po_number': poNumber,
        'supplier_invoice_number': supplierInvoiceNumber,
        'vehicle_number': vehicleNumber,
        'driver_name': driverName,
        'timestamp': timestamp.toIso8601String(),
        'synced': synced ? 1 : 0,
      };

  static GateEntry fromMap(Map<String, dynamic> map) => GateEntry(
        id: map['id'] as int?,
        poNumber: map['po_number'] as String,
        supplierInvoiceNumber: map['supplier_invoice_number'] as String,
        vehicleNumber: map['vehicle_number'] as String,
        driverName: map['driver_name'] as String,
        timestamp: DateTime.parse(map['timestamp'] as String),
        synced: (map['synced'] as int) == 1,
      );
}

class GuardDatabase {
  GuardDatabase._privateConstructor();

  static final GuardDatabase instance = GuardDatabase._privateConstructor();

  static Database? _db;

  Future<void> initialize({bool inMemory = false}) async {
    if (kIsWeb) return;
    if (_db != null) return;

    try {
      String path;
      if (inMemory) {
        path = inMemoryDatabasePath;
      } else {
        final databasesPath = await getDatabasesPath();
        path = p.join(databasesPath, 'guard_log.db');
      }

      _db = await openDatabase(
        path,
        version: 1,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE purchase_orders(
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              po_number TEXT NOT NULL UNIQUE
            )
          ''');

          await db.execute('''
            CREATE TABLE gate_entries(
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              po_number TEXT NOT NULL,
              supplier_invoice_number TEXT NOT NULL,
              vehicle_number TEXT,
              driver_name TEXT,
              timestamp TEXT NOT NULL,
              synced INTEGER NOT NULL
            )
          ''');

          // Insert sample data for testing
          await db.insert('purchase_orders', {'po_number': 'PO-SAMPLE-001'});
          await db.insert('purchase_orders', {'po_number': 'PO-SAMPLE-002'});
          await db.insert('purchase_orders', {'po_number': 'PO-SAMPLE-003'});
        },
      );
    } catch (e) {
      debugPrint('Database initialization failed: $e');
    }
  }

  Future<void> clearPurchaseOrders() async {
    await _db?.delete('purchase_orders');
  }

  Future<void> upsertPurchaseOrder(PurchaseOrder po) async {
    await _db?.insert(
      'purchase_orders',
      po.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<PurchaseOrder>> getPurchaseOrders() async {
    if (_db == null) return [];
    final maps = await _db!.query('purchase_orders');
    return maps.map((m) => PurchaseOrder.fromMap(m)).toList();
  }

  Future<int> addGateEntry(GateEntry entry) async {
    return await _db?.insert('gate_entries', entry.toMap()) ?? -1;
  }

  Future<List<GateEntry>> getAllEntries() async {
    if (_db == null) return [];
    final maps = await _db!.query('gate_entries', orderBy: 'timestamp DESC');
    return maps.map((m) => GateEntry.fromMap(m)).toList();
  }

  Future<List<GateEntry>> getUnsyncedEntries() async {
    if (_db == null) return [];
    final maps = await _db!.query(
      'gate_entries',
      where: 'synced = ?',
      whereArgs: [0],
      orderBy: 'timestamp DESC',
    );
    return maps.map((m) => GateEntry.fromMap(m)).toList();
  }

  Future<int> markEntriesSync(List<int> entryIds) async {
    if (_db == null || entryIds.isEmpty) return 0;
    return await _db!.update('gate_entries', {
      'synced': 1,
    }, where: 'id IN (${entryIds.join(',')})');
  }
}

class RemoteApi {
  static Future<List<PurchaseOrder>> fetchTodayPurchaseOrders() async {
    await Future.delayed(const Duration(seconds: 1));
    final today = DateTime.now();
    return List.generate(8, (index) {
      final poNumber =
          'PO-${today.month.toString().padLeft(2, '0')}${today.day.toString().padLeft(2, '0')}-${100 + index}';
      return PurchaseOrder(id: index + 1, poNumber: poNumber);
    });
  }

  static Future<bool> syncGateEntries(List<GateEntry> entries) async {
    await Future.delayed(const Duration(seconds: 1));
    return true;
  }
}

class GuardHomePage extends StatefulWidget {
  const GuardHomePage({super.key});

  @override
  State<GuardHomePage> createState() => _GuardHomePageState();
}

class _GuardHomePageState extends State<GuardHomePage> {
  final _formKey = GlobalKey<FormState>();
  final _poController = TextEditingController();
  final _supplierInvoiceController = TextEditingController();
  final _vehicleNumberController = TextEditingController();
  final _driverNameController = TextEditingController();

  bool _online = false;
  bool _loading = false;

  List<PurchaseOrder> _purchaseOrders = [];
  List<GateEntry> _entries = [];

  StreamSubscription<ConnectivityResult>? _connectivitySubscription;

  @override
  void initState() {
    super.initState();
    _listenConnectivity();
    _loadLocalData();
  }

  @override
  void dispose() {
    _poController.dispose();
    _supplierInvoiceController.dispose();
    _vehicleNumberController.dispose();
    _driverNameController.dispose();
    _connectivitySubscription?.cancel();
    super.dispose();
  }

  Future<void> _listenConnectivity() async {
    final connectivity = Connectivity();
    final result = await connectivity.checkConnectivity();
    _online = result != ConnectivityResult.none;
    setState(() {});

    _connectivitySubscription = connectivity.onConnectivityChanged.listen((
      result,
    ) {
      final newOnline = result != ConnectivityResult.none;
      if (newOnline != _online) {
        setState(() {
          _online = newOnline;
        });
      }
    });
  }

  Future<void> _loadLocalData() async {
    final pos = await GuardDatabase.instance.getPurchaseOrders();
    final entries = await GuardDatabase.instance.getAllEntries();

    setState(() {
      _purchaseOrders = pos;
      _entries = entries;
    });
  }

  Future<void> _syncMorning() async {
    if (kIsWeb) {
      _showMessage('Morning sync requires local persistence (Android/iOS).');
      return;
    }

    if (!_online) {
      _showMessage('Offline: connect to internet to sync.');
      return;
    }

    setState(() => _loading = true);

    try {
      final remotePos = await RemoteApi.fetchTodayPurchaseOrders();
      await GuardDatabase.instance.clearPurchaseOrders();
      for (final po in remotePos) {
        await GuardDatabase.instance.upsertPurchaseOrder(po);
      }
      await _loadLocalData();
      _showMessage('Morning sync complete.');
    } catch (e) {
      _showMessage('Morning sync failed: $e');
    } finally {
      setState(() => _loading = false);
    }
  }

  Future<void> _syncEndDay() async {
    if (kIsWeb) {
      _showMessage('Persistence not supported on Web.');
      return;
    }

    if (!_online) {
      _showMessage('Offline: connect to internet to sync.');
      return;
    }

    setState(() => _loading = true);

    try {
      final unsynced = await GuardDatabase.instance.getUnsyncedEntries();
      if (unsynced.isEmpty) {
        _showMessage('No unsynced entries.');
      } else {
        final ok = await RemoteApi.syncGateEntries(unsynced);
        if (ok) {
          await GuardDatabase.instance.markEntriesSync(
            unsynced.map((e) => e.id!).toList(),
          );
          _showMessage('Sync complete: ${unsynced.length} entries uploaded.');
          await _loadLocalData();
        } else {
          _showMessage('Sync failed server response.');
        }
      }
    } catch (e) {
      _showMessage('Sync error: $e');
    } finally {
      setState(() => _loading = false);
    }
  }

  Future<void> _addEntry() async {
    if (kIsWeb) {
      _showMessage('Persistence not supported on Web.');
      return;
    }

    if (!_formKey.currentState!.validate()) return;

    final poValue = _poController.text.trim();
    if (poValue.isEmpty) {
      _showMessage('Enter or select a Purchase Order.');
      return;
    }

    final entry = GateEntry(
      poNumber: poValue,
      supplierInvoiceNumber: _supplierInvoiceController.text.trim(),
      vehicleNumber: _vehicleNumberController.text.trim(),
      driverName: _driverNameController.text.trim(),
      timestamp: DateTime.now(),
      synced: false,
    );

    await GuardDatabase.instance.addGateEntry(entry);
    await _loadLocalData();

    _poController.clear();
    _supplierInvoiceController.clear();
    _vehicleNumberController.clear();
    _driverNameController.clear();

    _showMessage('Entry saved locally.');
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final receivedByPo = <String, int>{};
    for (final entry in _entries) {
      receivedByPo[entry.poNumber] = (receivedByPo[entry.poNumber] ?? 0) + 1;
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Guard Invoice Log'),
        centerTitle: true,
        actions: [
          IconButton(
            icon: Icon(
              _online ? Icons.cloud_done : Icons.cloud_off,
              color: _online ? Colors.green : Colors.red,
            ),
            onPressed: () => _showMessage(_online ? 'Online' : 'Offline'),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _loadLocalData,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (kIsWeb)
                    Card(
                      color: Theme.of(context).colorScheme.errorContainer,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(
                          'Web demo: Data persistence is disabled.',
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.onErrorContainer,
                          ),
                        ),
                      ),
                    ),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _syncMorning,
                          icon: const Icon(Icons.download),
                          label: const Text('Morning Sync'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _syncEndDay,
                          icon: const Icon(Icons.upload),
                          label: const Text('End-of-day Sync'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'Capture Entry',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          children: [
                            Autocomplete<String>(
                              optionsBuilder: (TextEditingValue textEditingValue) {
                                if (textEditingValue.text == '') {
                                  return _purchaseOrders.map((po) => po.poNumber);
                                }
                                return _purchaseOrders
                                    .map((po) => po.poNumber)
                                    .where((String option) {
                                  return option.toLowerCase().contains(
                                      textEditingValue.text.toLowerCase());
                                });
                              },
                              onSelected: (String selection) {
                                _poController.text = selection;
                              },
                              fieldViewBuilder: (context, controller, focusNode,
                                  onFieldSubmitted) {
                                // Sync the controllers
                                if (_poController.text != controller.text &&
                                    _poController.text.isNotEmpty &&
                                    controller.text.isEmpty) {
                                  controller.text = _poController.text;
                                }
                                controller.addListener(() {
                                  _poController.text = controller.text;
                                });

                                return TextFormField(
                                  controller: controller,
                                  focusNode: focusNode,
                                  decoration: const InputDecoration(
                                    labelText: 'Purchase Order (Manual or Search)',
                                    border: OutlineInputBorder(),
                                    prefixIcon: Icon(Icons.assignment),
                                    hintText: 'Type PO number...',
                                  ),
                                  validator: (v) =>
                                      v!.isEmpty ? 'Enter PO number' : null,
                                );
                              },
                            ),
                            const SizedBox(height: 16),
                            TextFormField(
                              controller: _supplierInvoiceController,
                              decoration: const InputDecoration(
                                labelText: 'Invoice Number',
                                border: OutlineInputBorder(),
                                prefixIcon: Icon(Icons.receipt),
                              ),
                              validator: (v) => v!.isEmpty ? 'Enter invoice' : null,
                            ),
                            const SizedBox(height: 16),
                            Row(
                              children: [
                                Expanded(
                                  child: TextFormField(
                                    controller: _vehicleNumberController,
                                    decoration: const InputDecoration(
                                      labelText: 'Vehicle #',
                                      border: OutlineInputBorder(),
                                      prefixIcon: Icon(Icons.local_shipping),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 16),
                                Expanded(
                                  child: TextFormField(
                                    controller: _driverNameController,
                                    decoration: const InputDecoration(
                                      labelText: 'Driver',
                                      border: OutlineInputBorder(),
                                      prefixIcon: Icon(Icons.person),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 20),
                            SizedBox(
                              width: double.infinity,
                              height: 50,
                              child: FilledButton(
                                onPressed: _addEntry,
                                child: const Text('Save Entry'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 32),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Recent Entries',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      Text(
                        'Total: ${_entries.length}',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (_entries.isEmpty)
                    const Center(
                      child: Padding(
                        padding: EdgeInsets.all(32),
                        child: Text('No entries found'),
                      ),
                    )
                  else
                    ..._entries.map((entry) => Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: ListTile(
                            leading: CircleAvatar(
                              backgroundColor: entry.synced
                                  ? Colors.green.withValues(alpha: 0.2)
                                  : Colors.orange.withValues(alpha: 0.2),
                              child: Icon(
                                entry.synced ? Icons.check : Icons.sync_problem,
                                color: entry.synced ? Colors.green : Colors.orange,
                              ),
                            ),
                            title: Text(entry.poNumber),
                            subtitle: Text(
                                'Invoice: ${entry.supplierInvoiceNumber}\nDriver: ${entry.driverName}'),
                            trailing: Text(
                              '${entry.timestamp.hour}:${entry.timestamp.minute.toString().padLeft(2, '0')}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            isThreeLine: true,
                          ),
                        )),
                ],
              ),
            ),
    );
  }
}
