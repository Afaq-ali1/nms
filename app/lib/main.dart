import 'dart:async';

import 'package:flutter/material.dart';

import 'api.dart';

const kBrand = Color(0xFFD71920);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Api.instance.load();
  runApp(const OpticsApp());
}

class OpticsApp extends StatelessWidget {
  const OpticsApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'KKN Optics',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: kBrand, useMaterial3: true),
      darkTheme: ThemeData(
          colorSchemeSeed: kBrand,
          brightness: Brightness.dark,
          useMaterial3: true),
      home: Api.instance.loggedIn ? const PopsScreen() : const LoginScreen(),
    );
  }
}

// ------------------------------------------------------------------ helpers

Color statusColor(String? s) {
  switch (s) {
    case 'ALARM':
      return Colors.red.shade600;
    case 'WARN':
      return Colors.orange.shade700;
    case 'OK':
      return Colors.green.shade600;
    default:
      return Colors.grey;
  }
}

String dbm(dynamic v) => v == null ? '—' : (v as num).toStringAsFixed(2);

const mono = TextStyle(fontFamily: 'monospace');

void goLogin(BuildContext context) {
  Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()), (_) => false);
}

class StatusBadge extends StatelessWidget {
  final String status;
  const StatusBadge(this.status, {super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 58,
      padding: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(
          color: statusColor(status), borderRadius: BorderRadius.circular(6)),
      child: Text(status,
          textAlign: TextAlign.center,
          style: const TextStyle(
              color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12)),
    );
  }
}

class ErrorView extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const ErrorView(this.message, this.onRetry, {super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.cloud_off, size: 48),
          const SizedBox(height: 12),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Retry')),
        ]),
      ),
    );
  }
}

/// Shared loading / error handling for screens that fetch from the server.
mixin Loader<T extends StatefulWidget> on State<T> {
  bool loading = true;
  String? error;

  Future<void> run(Future<void> Function() fn, {bool silent = false}) async {
    if (!silent) {
      setState(() {
        loading = true;
        error = null;
      });
    }
    try {
      await fn();
      error = null;
    } catch (e) {
      if (e is ApiException && e.status == 401) {
        if (mounted) goLogin(context);
        return;
      }
      error = friendlyError(e);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }
}

class SearchField extends StatelessWidget {
  final String hint;
  final ValueChanged<String> onChanged;
  const SearchField(this.hint, this.onChanged, {super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: TextField(
        onChanged: onChanged,
        decoration: InputDecoration(
          hintText: hint,
          prefixIcon: const Icon(Icons.search),
          border: const OutlineInputBorder(),
          isDense: true,
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ login

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _url = TextEditingController(text: Api.instance.baseUrl ?? 'http://');
  final _user = TextEditingController();
  final _pass = TextEditingController();
  bool _busy = false;
  String? _error;

  Future<void> _login() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await Api.instance.login(_url.text, _user.text, _pass.text);
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const PopsScreen()));
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(Icons.settings_input_antenna,
                    size: 56, color: kBrand),
                const SizedBox(height: 8),
                Text('KKN Optics',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineMedium),
                const SizedBox(height: 4),
                const Text('Fiber signal levels · connect VPN first',
                    textAlign: TextAlign.center),
                const SizedBox(height: 24),
                TextField(
                  controller: _url,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                      labelText: 'Server address',
                      hintText: 'http://10.x.x.x:8000',
                      border: OutlineInputBorder()),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _user,
                  autocorrect: false,
                  decoration: const InputDecoration(
                      labelText: 'Username', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _pass,
                  obscureText: true,
                  onSubmitted: (_) => _busy ? null : _login(),
                  decoration: const InputDecoration(
                      labelText: 'Password', border: OutlineInputBorder()),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!,
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error)),
                ],
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: _busy ? null : _login,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: _busy
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const Text('Log in'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ POPs

class PopsScreen extends StatefulWidget {
  const PopsScreen({super.key});
  @override
  State<PopsScreen> createState() => _PopsScreenState();
}

class _PopsScreenState extends State<PopsScreen> with Loader<PopsScreen> {
  List<dynamic> _pops = [];
  String _q = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() =>
      run(() async => _pops = await Api.instance.get('/api/pops') as List);

  Future<void> _logout() async {
    await Api.instance.logout();
    if (mounted) goLogin(context);
  }

  @override
  Widget build(BuildContext context) {
    final q = _q.toLowerCase();
    final pops = _pops
        .where((p) =>
            '${p['code']} ${p['name']}'.toLowerCase().contains(q))
        .toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('POPs'),
        actions: [
          IconButton(
              tooltip: 'Log out (${Api.instance.userName ?? ''})',
              onPressed: _logout,
              icon: const Icon(Icons.logout)),
        ],
      ),
      body: loading && _pops.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : error != null && _pops.isEmpty
              ? ErrorView(error!, _load)
              : Column(children: [
                  SearchField('Search POP (e.g. GM, Gajjumata)',
                      (v) => setState(() => _q = v)),
                  Expanded(
                    child: RefreshIndicator(
                      onRefresh: _load,
                      child: ListView.builder(
                        physics: const AlwaysScrollableScrollPhysics(),
                        itemCount: pops.length,
                        itemBuilder: (_, i) {
                          final p = pops[i];
                          final name = (p['name'] as String?) ?? '';
                          return ListTile(
                            leading: CircleAvatar(
                                child: Text('${p['code']}',
                                    style: const TextStyle(fontSize: 13))),
                            title: Text(name.isEmpty ? '${p['code']}' : name),
                            subtitle: Text(
                                '${p['devices']} device${p['devices'] == 1 ? '' : 's'}'),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                    builder: (_) => DevicesScreen(
                                        code: '${p['code']}', name: name))),
                          );
                        },
                      ),
                    ),
                  ),
                ]),
    );
  }
}

// ------------------------------------------------------------------ devices

class DevicesScreen extends StatefulWidget {
  final String code;
  final String name;
  const DevicesScreen({super.key, required this.code, required this.name});
  @override
  State<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends State<DevicesScreen> with Loader<DevicesScreen> {
  List<dynamic> _devices = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() => run(() async => _devices =
      await Api.instance.get('/api/pops/${widget.code}/devices') as List);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
          title: Text(widget.name.isEmpty
              ? widget.code
              : '${widget.code} · ${widget.name}')),
      body: loading && _devices.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : error != null && _devices.isEmpty
              ? ErrorView(error!, _load)
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView.builder(
                    physics: const AlwaysScrollableScrollPhysics(),
                    itemCount: _devices.length,
                    itemBuilder: (_, i) {
                      final d = _devices[i];
                      return ListTile(
                        leading: const Icon(Icons.router),
                        title: Text('${d['name']}', style: mono),
                        subtitle: Text('${d['ip'] ?? ''}'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                                builder: (_) => OpticsScreen(
                                    deviceId: d['id'] as int,
                                    deviceName: '${d['name']}'))),
                      );
                    },
                  ),
                ),
    );
  }
}

// ------------------------------------------------------------------ ports

class OpticsScreen extends StatefulWidget {
  final int deviceId;
  final String deviceName;
  const OpticsScreen(
      {super.key, required this.deviceId, required this.deviceName});
  @override
  State<OpticsScreen> createState() => _OpticsScreenState();
}

class _OpticsScreenState extends State<OpticsScreen> with Loader<OpticsScreen> {
  Map<String, dynamic>? _data;
  String _q = '';
  String? _statusFilter; // null = all
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    // LibreNMS polls every 5 min; re-check every minute while the screen is open.
    _timer = Timer.periodic(
        const Duration(seconds: 60), (_) => _load(refresh: true, silent: true));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load({bool refresh = false, bool silent = false}) => run(
      () async => _data = await Api.instance.get(
              '/api/devices/${widget.deviceId}/optics',
              refresh ? {'refresh': 'true'} : null)
          as Map<String, dynamic>,
      silent: silent);

  @override
  Widget build(BuildContext context) {
    final data = _data;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.deviceName, style: mono),
        actions: [
          IconButton(
              tooltip: 'Refresh',
              onPressed: () => _load(refresh: true),
              icon: const Icon(Icons.refresh)),
        ],
      ),
      body: data == null
          ? (loading
              ? const Center(child: CircularProgressIndicator())
              : ErrorView(error ?? 'No data', _load))
          : _body(data),
    );
  }

  Widget _body(Map<String, dynamic> data) {
    final counts = (data['counts'] as Map?) ?? {};
    final q = _q.toLowerCase();
    final ports = (data['ports'] as List).where((p) {
      if (_statusFilter != null && p['status'] != _statusFilter) return false;
      return '${p['if']} ${p['desc']}'.toLowerCase().contains(q);
    }).toList();

    Widget chip(String s) {
      final selected = _statusFilter == s;
      return Padding(
        padding: const EdgeInsets.only(right: 6),
        child: FilterChip(
          selected: selected,
          showCheckmark: false,
          avatar: CircleAvatar(backgroundColor: statusColor(s), radius: 6),
          label: Text('$s ${counts[s] ?? 0}'),
          onSelected: (_) =>
              setState(() => _statusFilter = selected ? null : s),
        ),
      );
    }

    return Column(children: [
      if (error != null)
        MaterialBanner(
          content: Text(error!),
          actions: [
            TextButton(
                onPressed: () => _load(refresh: true),
                child: const Text('Retry'))
          ],
        ),
      SearchField('Search port or description', (v) => setState(() => _q = v)),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(children: [chip('ALARM'), chip('WARN'), chip('OK')]),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Row(children: [
          Expanded(
              child: Text('Polled ${data['polled'] ?? '?'}',
                  style: Theme.of(context).textTheme.bodySmall)),
          if (loading)
            const SizedBox(
                height: 14,
                width: 14,
                child: CircularProgressIndicator(strokeWidth: 2)),
        ]),
      ),
      const Divider(height: 1),
      Expanded(
        child: RefreshIndicator(
          onRefresh: () => _load(refresh: true, silent: true),
          child: ports.isEmpty
              ? ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: const [
                      Padding(
                          padding: EdgeInsets.all(32),
                          child: Center(child: Text('No matching ports')))
                    ])
              : ListView.separated(
                  physics: const AlwaysScrollableScrollPhysics(),
                  itemCount: ports.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, i) => _portTile(ports[i], data),
                ),
        ),
      ),
    ]);
  }

  Widget _portTile(dynamic p, Map<String, dynamic> data) {
    final desc = '${p['desc'] ?? ''}';
    final why = '${p['why'] ?? ''}';
    return ListTile(
      leading: StatusBadge('${p['status']}'),
      title: Text('${p['if']}',
          style: mono.copyWith(fontWeight: FontWeight.bold)),
      subtitle: Text(
        [if (desc.isNotEmpty) desc, if (why.isNotEmpty) why, 'link ${p['link']}']
            .join('\n'),
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
      ),
      isThreeLine: true,
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text('Rx ${dbm(p['rx'])}',
              style: mono.copyWith(
                  fontWeight: FontWeight.bold,
                  color: statusColor('${p['status']}'))),
          Text('Tx ${dbm(p['tx'])}', style: mono),
        ],
      ),
      onTap: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => PortScreen(
              deviceId: widget.deviceId,
              deviceName: widget.deviceName,
              port: p as Map<String, dynamic>,
              polled: data['polled'] as String?))),
    );
  }
}

// ------------------------------------------------------------------ one port

class PortScreen extends StatefulWidget {
  final int deviceId;
  final String deviceName;
  final Map<String, dynamic> port;
  final String? polled;
  const PortScreen(
      {super.key,
      required this.deviceId,
      required this.deviceName,
      required this.port,
      this.polled});
  @override
  State<PortScreen> createState() => _PortScreenState();
}

class _PortScreenState extends State<PortScreen> with Loader<PortScreen> {
  late Map<String, dynamic> _p = widget.port;
  late String? _polled = widget.polled;

  @override
  void initState() {
    super.initState();
    loading = false;
  }

  Future<void> _refresh() => run(() async {
        final d = await Api.instance.get(
            '/api/devices/${widget.deviceId}/optics',
            {'refresh': 'true'}) as Map<String, dynamic>;
        final match = (d['ports'] as List)
            .cast<Map<String, dynamic>>()
            .where((x) => x['if'] == _p['if']);
        if (match.isEmpty) throw ApiException('Port no longer has readings');
        _p = match.first;
        _polled = d['polled'] as String?;
      }, silent: true);

  Widget _big(String label, dynamic value, Color color) {
    return Expanded(
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(children: [
            Text(label, style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 4),
            Text(dbm(value),
                style: Theme.of(context)
                    .textTheme
                    .headlineMedium
                    ?.copyWith(color: color, fontWeight: FontWeight.bold)),
            const Text('dBm'),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    final status = '${p['status']}';
    final rxL = (p['rx_limits'] as Map?) ?? {};
    final txL = (p['tx_limits'] as Map?) ?? {};
    final lanes = (p['lanes'] as List?) ?? [];

    TableRow row(List<String> cells, {bool header = false}) => TableRow(
          children: cells
              .map((c) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Text(c,
                        style: header
                            ? const TextStyle(fontWeight: FontWeight.bold)
                            : mono),
                  ))
              .toList(),
        );

    return Scaffold(
      appBar: AppBar(
        title: Text('${p['if']}', style: mono),
        actions: [
          IconButton(
              tooltip: 'Refresh',
              onPressed: loading ? null : _refresh,
              icon: const Icon(Icons.refresh)),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(error!,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            Row(children: [
              StatusBadge(status),
              const SizedBox(width: 12),
              Expanded(
                  child: Text('${p['why'] ?? ''}'.isEmpty
                      ? 'Within thresholds'
                      : '${p['why']}')),
              if (loading)
                const SizedBox(
                    height: 16,
                    width: 16,
                    child: CircularProgressIndicator(strokeWidth: 2)),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              _big('Rx', p['rx'], statusColor(status)),
              _big('Tx', p['tx'], Theme.of(context).colorScheme.onSurface),
            ]),
            const SizedBox(height: 12),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                  p['link'] == 'up' ? Icons.link : Icons.link_off,
                  color: p['link'] == 'up' ? Colors.green : Colors.red),
              title: Text('Link ${p['link']}'),
              subtitle: Text('${widget.deviceName}\n${p['desc'] ?? ''}'),
              isThreeLine: true,
            ),
            const Divider(),
            Text('Thresholds (dBm)',
                style: Theme.of(context).textTheme.titleMedium),
            Table(children: [
              row(['', 'Rx', 'Tx'], header: true),
              row(['High alarm', dbm(rxL['high_alarm']), dbm(txL['high_alarm'])]),
              row(['High warn', dbm(rxL['high_warn']), dbm(txL['high_warn'])]),
              row(['Low warn', dbm(rxL['low_warn']), dbm(txL['low_warn'])]),
              row(['Low alarm', dbm(rxL['low_alarm']), dbm(txL['low_alarm'])]),
            ]),
            if (lanes.isNotEmpty) ...[
              const Divider(),
              Text('Lanes', style: Theme.of(context).textTheme.titleMedium),
              Table(children: [
                row(['Lane', 'Rx', 'Tx'], header: true),
                for (final l in lanes)
                  row(['${l['lane']}', dbm(l['rx']), dbm(l['tx'])]),
              ]),
            ],
            const SizedBox(height: 16),
            Text('Polled by LibreNMS at ${_polled ?? '?'} (every 5 min)',
                style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}
