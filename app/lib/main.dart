import 'dart:async';
import 'dart:math' as math;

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

String hms(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';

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
        .where((p) => '${p['code']} ${p['name']}'.toLowerCase().contains(q))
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

class _DevicesScreenState extends State<DevicesScreen>
    with Loader<DevicesScreen> {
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
  Timer? _liveTimer;
  bool _live = false;
  bool _liveBusy = false;

  @override
  void initState() {
    super.initState();
    _load();
    // LibreNMS polls every 5 min; re-check every minute while the screen is open.
    _timer = Timer.periodic(const Duration(seconds: 60), (_) {
      if (!_live) _load(refresh: true, silent: true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _liveTimer?.cancel();
    super.dispose();
  }

  Future<void> _load({bool refresh = false, bool silent = false}) => run(
      () async => _data = await Api.instance.get(
          '/api/devices/${widget.deviceId}/optics',
          refresh ? {'refresh': 'true'} : null) as Map<String, dynamic>,
      silent: silent);

  /// LIVE: read every optic straight from the switch every 5 s (not LibreNMS's 5-min poll).
  void _toggleLive() {
    setState(() => _live = !_live);
    _liveTimer?.cancel();
    if (_live) {
      _liveTick();
      _liveTimer =
          Timer.periodic(const Duration(seconds: 5), (_) => _liveTick());
    } else {
      _load(refresh: true, silent: true);
    }
  }

  Future<void> _liveTick() async {
    if (_liveBusy || !mounted) return;
    _liveBusy = true;
    try {
      final d = await Api.instance.get('/api/devices/${widget.deviceId}/live')
          as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _data = {...d, 'polled': 'LIVE ${hms(DateTime.now())}'};
        error = null;
      });
    } catch (e) {
      if (e is ApiException && e.status == 401) {
        if (mounted) goLogin(context);
        return;
      }
      if (mounted) setState(() => error = 'Live: ${friendlyError(e)}');
    } finally {
      _liveBusy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.deviceName, style: mono),
        actions: [
          IconButton(
              tooltip:
                  _live ? 'Stop live' : 'Live (every 5 s, from the switch)',
              onPressed: _toggleLive,
              icon: Icon(_live ? Icons.bolt : Icons.bolt_outlined,
                  color: _live ? Colors.amber : null)),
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
              child: Text(
                  '${'${data['polled']}'.startsWith('LIVE') ? '' : 'Polled '}${data['polled'] ?? '?'}',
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
      title:
          Text('${p['if']}', style: mono.copyWith(fontWeight: FontWeight.bold)),
      subtitle: Text(
        [
          if (desc.isNotEmpty) desc,
          if (why.isNotEmpty) why,
          'link ${p['link']}'
        ].join('\n'),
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

class _Sample {
  final DateTime t;
  final double v;
  _Sample(this.t, this.v);
}

class _PortScreenState extends State<PortScreen>
    with Loader<PortScreen>, WidgetsBindingObserver {
  late Map<String, dynamic> _p = widget.port;
  late final String? _polled = widget.polled;
  bool _live = true;
  bool _tickBusy = false;
  String? _liveError;
  DateTime? _liveAt;
  Timer? _timer;
  final List<_Sample> _history = [];
  static const _every = Duration(seconds: 2);

  @override
  void initState() {
    super.initState();
    loading = false;
    WidgetsBinding.instance.addObserver(this);
    _startLive();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  // Stop polling the switch while the app is in the background.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_live) _startLive();
    } else {
      _timer?.cancel();
    }
  }

  void _startLive() {
    _timer?.cancel();
    _tick();
    _timer = Timer.periodic(_every, (_) => _tick());
  }

  void _toggleLive() {
    setState(() => _live = !_live);
    if (_live) {
      _startLive();
    } else {
      _timer?.cancel();
    }
  }

  Future<void> _tick() async {
    if (_tickBusy || !mounted) return;
    _tickBusy = true;
    try {
      final d = await Api.instance.get(
              '/api/devices/${widget.deviceId}/live', {'port': '${_p['if']}'})
          as Map<String, dynamic>;
      final ports = d['ports'] as List;
      if (ports.isEmpty) throw ApiException('No readings for this port');
      final row = ports.first as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _p = row;
        _liveAt = DateTime.now();
        _liveError = null;
        final rx = row['rx'];
        if (rx is num) {
          _history.add(_Sample(_liveAt!, rx.toDouble()));
          if (_history.length > 150) _history.removeAt(0);
        }
      });
    } catch (e) {
      if (e is ApiException && e.status == 401) {
        if (mounted) goLogin(context);
        return;
      }
      if (mounted) setState(() => _liveError = friendlyError(e));
    } finally {
      _tickBusy = false;
    }
  }

  /// e.g. "▲ rising +3.2 dB in 10 s"
  String _trend() {
    if (_history.length < 3) return 'collecting…';
    final last = _history.last;
    var ref = _history.first;
    for (final s in _history) {
      if (last.t.difference(s.t).inSeconds <= 10) {
        ref = s;
        break;
      }
    }
    final secs = math.max(1, last.t.difference(ref.t).inSeconds);
    final d = last.v - ref.v;
    if (d.abs() < 0.3) return '● steady';
    return '${d > 0 ? '▲ rising' : '▼ falling'} ${d > 0 ? '+' : ''}${d.toStringAsFixed(1)} dB in $secs s';
  }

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
    final scheme = Theme.of(context).colorScheme;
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
              tooltip: _live ? 'Pause live' : 'Resume live',
              onPressed: _toggleLive,
              icon: Icon(_live ? Icons.pause_circle : Icons.play_circle,
                  color: _live ? Colors.amber : null)),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _tick,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            // LIVE indicator
            Row(children: [
              Icon(Icons.circle,
                  size: 12,
                  color: !_live
                      ? Colors.grey
                      : (_liveError != null ? Colors.red : Colors.green)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  !_live
                      ? 'Paused · LibreNMS poll ${_polled ?? '?'}'
                      : _liveError != null
                          ? 'LIVE failed: $_liveError'
                          : _liveAt == null
                              ? 'LIVE · connecting…'
                              : 'LIVE · from the switch · ${hms(_liveAt!)}',
                  style: TextStyle(
                      color: _live && _liveError != null ? scheme.error : null),
                ),
              ),
            ]),
            const SizedBox(height: 8),
            Row(children: [
              StatusBadge(status),
              const SizedBox(width: 12),
              Expanded(
                  child: Text('${p['why'] ?? ''}'.isEmpty
                      ? 'Within thresholds'
                      : '${p['why']}')),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              _big('Rx', p['rx'], statusColor(status)),
              _big('Tx', p['tx'], scheme.onSurface),
            ]),
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 8),
              child: Center(
                  child: Text('Rx ${_trend()}',
                      style: Theme.of(context).textTheme.titleMedium)),
            ),
            Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 12, 12, 8),
                child: SizedBox(
                  height: 150,
                  width: double.infinity,
                  child: CustomPaint(
                    painter: _ChartPainter(
                      samples: List.of(_history),
                      lowWarn: (rxL['low_warn'] as num?)?.toDouble(),
                      lowAlarm: (rxL['low_alarm'] as num?)?.toDouble(),
                      color: statusColor(status),
                      textColor: scheme.onSurface,
                    ),
                  ),
                ),
              ),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(p['link'] == 'up' ? Icons.link : Icons.link_off,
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
              row([
                'High alarm',
                dbm(rxL['high_alarm']),
                dbm(txL['high_alarm'])
              ]),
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
            Text(
                _live
                    ? 'Live: read directly from the switch every 2 s. Pauses when the app is in the background.'
                    : 'Paused. LibreNMS values update every 5 min.',
                style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}

/// Rolling Rx graph with the optic's low-warn / low-alarm levels as dashed lines.
class _ChartPainter extends CustomPainter {
  final List<_Sample> samples;
  final double? lowWarn;
  final double? lowAlarm;
  final Color color;
  final Color textColor;
  _ChartPainter(
      {required this.samples,
      required this.lowWarn,
      required this.lowAlarm,
      required this.color,
      required this.textColor});

  void _label(Canvas c, String t, Offset o) {
    final tp = TextPainter(
        text: TextSpan(
            text: t,
            style: TextStyle(
                fontSize: 10, color: textColor.withValues(alpha: 0.7))),
        textDirection: TextDirection.ltr)
      ..layout();
    tp.paint(c, o);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (samples.length < 2) {
      _label(canvas, 'Collecting live readings…', const Offset(8, 8));
      return;
    }
    var lo = samples.map((s) => s.v).reduce(math.min);
    var hi = samples.map((s) => s.v).reduce(math.max);
    for (final t in [lowWarn, lowAlarm]) {
      if (t != null && t > lo - 12 && t < hi + 12) {
        lo = math.min(lo, t);
        hi = math.max(hi, t);
      }
    }
    if (hi - lo < 2) {
      lo -= 1;
      hi += 1;
    }
    const left = 36.0;
    final w = size.width - left;
    final h = size.height - 4;
    final t0 = samples.first.t.millisecondsSinceEpoch.toDouble();
    final span = math.max(1.0, samples.last.t.millisecondsSinceEpoch - t0);
    double x(_Sample s) => left + (s.t.millisecondsSinceEpoch - t0) / span * w;
    double y(double v) => 2 + (hi - v) / (hi - lo) * h;

    void dashed(double v, Color col) {
      final paint = Paint()
        ..color = col
        ..strokeWidth = 1;
      final yy = y(v);
      for (double dx = left; dx < size.width; dx += 10) {
        canvas.drawLine(
            Offset(dx, yy), Offset(math.min(dx + 5, size.width), yy), paint);
      }
      _label(canvas, v.toStringAsFixed(0), Offset(0, yy - 6));
    }

    if (lowWarn != null && lowWarn! >= lo && lowWarn! <= hi) {
      dashed(lowWarn!, Colors.orange);
    }
    if (lowAlarm != null && lowAlarm! >= lo && lowAlarm! <= hi) {
      dashed(lowAlarm!, Colors.red);
    }

    final path = Path()..moveTo(x(samples.first), y(samples.first.v));
    for (final s in samples.skip(1)) {
      path.lineTo(x(s), y(s.v));
    }
    canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..strokeJoin = StrokeJoin.round);
    canvas.drawCircle(
        Offset(x(samples.last), y(samples.last.v)), 4, Paint()..color = color);
    _label(canvas, hi.toStringAsFixed(1), const Offset(0, 0));
    _label(canvas, lo.toStringAsFixed(1), Offset(0, size.height - 12));
  }

  @override
  bool shouldRepaint(covariant _ChartPainter old) => true;
}
