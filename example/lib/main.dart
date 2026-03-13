import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:wifi_aware_p2p/wifi_aware_p2p.dart';

const String kServiceName = '_wifiaware._tcp';

void main() {
  runApp(const WifiAwareP2PExampleApp());
}

class WifiAwareP2PExampleApp extends StatelessWidget {
  const WifiAwareP2PExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Wi-Fi Aware P2P Demo',
      theme: ThemeData(
        colorSchemeSeed: Colors.teal,
        useMaterial3: true,
        brightness: Brightness.light,
      ),
      darkTheme: ThemeData(
        colorSchemeSeed: Colors.teal,
        useMaterial3: true,
        brightness: Brightness.dark,
      ),
      home: const DiscoveryScreen(),
    );
  }
}

// ---------------------------------------------------------------------------
// Discovery Screen (Home)
// ---------------------------------------------------------------------------

class DiscoveryScreen extends StatefulWidget {
  const DiscoveryScreen({super.key});

  @override
  State<DiscoveryScreen> createState() => _DiscoveryScreenState();
}

class _DiscoveryScreenState extends State<DiscoveryScreen> {
  bool _isSupported = false;
  bool _isAvailable = false;
  bool _sessionActive = false;
  bool _isPublishing = false;
  bool _isSubscribing = false;
  String? _errorMessage;

  WifiAwareSession? _session;
  final Map<String, DiscoveredPeer> _peers = {};

  StreamSubscription<bool>? _availabilitySub;
  StreamSubscription<DiscoveredPeer>? _peerDiscoveredSub;
  StreamSubscription<String>? _peerLostSub;

  @override
  void initState() {
    super.initState();
    _checkSupport();
  }

  @override
  void dispose() {
    _availabilitySub?.cancel();
    _peerDiscoveredSub?.cancel();
    _peerLostSub?.cancel();
    _session?.close();
    super.dispose();
  }

  Future<void> _checkSupport() async {
    final supported = await WifiAwareP2P.isSupported();
    final available = await WifiAwareP2P.isAvailable();
    setState(() {
      _isSupported = supported;
      _isAvailable = available;
    });

    _availabilitySub = WifiAwareP2P.onAvailabilityChanged.listen(
      (available) {
        if (mounted) {
          setState(() => _isAvailable = available);
        }
      },
      onError: (_) {},
    );
  }

  Future<void> _startSession() async {
    try {
      final session = await WifiAwareP2P.startSession();
      _peerDiscoveredSub = session.onPeerDiscovered.listen((peer) {
        if (mounted) {
          setState(() => _peers[peer.peerId] = peer);
        }
      });
      _peerLostSub = session.onPeerLost.listen((peerId) {
        if (mounted) {
          setState(() => _peers.remove(peerId));
        }
      });
      setState(() {
        _session = session;
        _sessionActive = true;
        _errorMessage = null;
      });
    } on WifiAwareException catch (e) {
      setState(() => _errorMessage = e.message);
    }
  }

  Future<void> _stopSession() async {
    await _peerDiscoveredSub?.cancel();
    await _peerLostSub?.cancel();
    await _session?.close();
    setState(() {
      _session = null;
      _sessionActive = false;
      _isPublishing = false;
      _isSubscribing = false;
      _peers.clear();
    });
  }

  Future<void> _togglePublish() async {
    if (_session == null) return;
    try {
      if (_isPublishing) {
        await _session!.stopPublish();
        setState(() => _isPublishing = false);
      } else {
        await _session!.publish(
          serviceName: kServiceName,
          serviceInfo: {'device': 'flutter_demo'},
        );
        setState(() {
          _isPublishing = true;
          _errorMessage = null;
        });
      }
    } on WifiAwareException catch (e) {
      setState(() => _errorMessage = e.message);
    }
  }

  Future<void> _toggleSubscribe() async {
    if (_session == null) return;
    try {
      if (_isSubscribing) {
        await _session!.stopSubscribe();
        setState(() => _isSubscribing = false);
      } else {
        await _session!.subscribe(serviceName: kServiceName);
        setState(() {
          _isSubscribing = true;
          _errorMessage = null;
        });
      }
    } on WifiAwareException catch (e) {
      setState(() => _errorMessage = e.message);
    }
  }

  void _openChat(DiscoveredPeer peer) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MessagingScreen(session: _session!, peer: peer),
      ),
    );
  }

  // -- UI --

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Wi-Fi Aware P2P Demo'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Status card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Status', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 12),
                  _StatusRow(
                    label: 'Wi-Fi Aware Supported',
                    value: _isSupported,
                  ),
                  _StatusRow(
                    label: 'Wi-Fi Aware Available',
                    value: _isAvailable,
                  ),
                  _StatusRow(
                    label: 'Session Active',
                    value: _sessionActive,
                  ),
                  if (_isPublishing)
                    const _StatusRow(label: 'Publishing', value: true),
                  if (_isSubscribing)
                    const _StatusRow(label: 'Subscribing', value: true),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),

          // Error banner
          if (_errorMessage != null)
            Card(
              color: colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Icon(Icons.error_outline, color: colorScheme.onErrorContainer),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _errorMessage!,
                        style: TextStyle(color: colorScheme.onErrorContainer),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(() => _errorMessage = null),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 8),

          // Session controls
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Controls',
                      style: Theme.of(context).textTheme.titleMedium,),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: _sessionActive ? _stopSession : _startSession,
                        icon: Icon(
                            _sessionActive ? Icons.stop : Icons.play_arrow,),
                        label:
                            Text(_sessionActive ? 'Stop Session' : 'Start Session'),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: _sessionActive ? _togglePublish : null,
                        icon: Icon(
                            _isPublishing ? Icons.stop_circle : Icons.cell_tower,),
                        label: Text(
                            _isPublishing ? 'Stop Publish' : 'Publish',),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: _sessionActive ? _toggleSubscribe : null,
                        icon: Icon(
                            _isSubscribing ? Icons.stop_circle : Icons.search,),
                        label: Text(
                            _isSubscribing ? 'Stop Subscribe' : 'Subscribe',),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),

          // Peers list
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text('Discovered Peers',
                          style: Theme.of(context).textTheme.titleMedium,),
                      const Spacer(),
                      Badge(
                        label: Text('${_peers.length}'),
                        child: const Icon(Icons.people),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (_peers.isEmpty)
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Column(
                          children: [
                            Icon(Icons.search_off,
                                size: 48,
                                color: colorScheme.onSurfaceVariant,),
                            const SizedBox(height: 8),
                            Text(
                              _isSubscribing
                                  ? 'Searching for peers...'
                                  : 'Subscribe to discover peers',
                              style: TextStyle(
                                  color: colorScheme.onSurfaceVariant,),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    ..._peers.values.map((peer) => _PeerTile(
                          peer: peer,
                          onTap: () => _openChat(peer),
                        ),),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusRow extends StatelessWidget {
  const _StatusRow({required this.label, required this.value});
  final String label;
  final bool value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(
            value ? Icons.check_circle : Icons.cancel,
            size: 18,
            color: value ? Colors.green : Colors.red,
          ),
          const SizedBox(width: 8),
          Text(label),
        ],
      ),
    );
  }
}

class _PeerTile extends StatelessWidget {
  const _PeerTile({required this.peer, required this.onTap});
  final DiscoveredPeer peer;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final distance = peer.distanceMm != null
        ? '${(peer.distanceMm! / 1000).toStringAsFixed(1)} m'
        : 'Unknown';
    final info = peer.serviceInfo?.entries
            .map((e) => '${e.key}: ${e.value}')
            .join(', ') ??
        'No info';
    return ListTile(
      leading: const CircleAvatar(child: Icon(Icons.devices)),
      title: Text(peer.peerId),
      subtitle: Text('${peer.serviceName}\n$info\nDistance: $distance'),
      isThreeLine: true,
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }
}

// ---------------------------------------------------------------------------
// Messaging Screen
// ---------------------------------------------------------------------------

class MessagingScreen extends StatefulWidget {
  const MessagingScreen({
    super.key,
    required this.session,
    required this.peer,
  });

  final WifiAwareSession session;
  final DiscoveredPeer peer;

  @override
  State<MessagingScreen> createState() => _MessagingScreenState();
}

class _ChatMessage {
  _ChatMessage({required this.text, required this.isSent, required this.time});
  final String text;
  final bool isSent;
  final DateTime time;
}

class _MessagingScreenState extends State<MessagingScreen> {
  final TextEditingController _controller = TextEditingController();
  final List<_ChatMessage> _messages = [];
  StreamSubscription<PeerMessage>? _messageSub;

  // File transfer state
  DataConnection? _connection;
  double _sendProgress = 0;
  double _receiveProgress = 0;
  bool _isSending = false;
  bool _isConnecting = false;

  StreamSubscription<DataConnection>? _incomingConnSub;
  StreamSubscription<double>? _sendProgressSub;
  StreamSubscription<TransferProgress>? _receiveProgressSub;

  @override
  void initState() {
    super.initState();
    _messageSub = widget.session.onMessageReceived.listen((msg) {
      if (msg.peerId == widget.peer.peerId && mounted) {
        setState(() {
          _messages.add(_ChatMessage(
            text: utf8.decode(msg.data),
            isSent: false,
            time: msg.receivedAt,
          ),);
        });
      }
    });
    _incomingConnSub = widget.session.onIncomingConnection.listen((conn) {
      if (conn.peerId == widget.peer.peerId && mounted) {
        _setupConnection(conn);
      }
    });
  }

  @override
  void dispose() {
    _messageSub?.cancel();
    _incomingConnSub?.cancel();
    _sendProgressSub?.cancel();
    _receiveProgressSub?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _setupConnection(DataConnection connection) {
    _sendProgressSub?.cancel();
    _receiveProgressSub?.cancel();

    _connection = connection;
    _sendProgressSub = connection.onSendProgress.listen((progress) {
      if (mounted) {
        setState(() {
          _sendProgress = progress;
          if (progress >= 1.0) _isSending = false;
        });
      }
    });
    _receiveProgressSub = connection.onReceiveProgress.listen((progress) {
      if (mounted) {
        setState(() {
          _receiveProgress = progress.progress;
        });
      }
    });

    if (mounted) setState(() {});
  }

  Future<void> _sendMessage() async {
    final text = _controller.text.trim();
    if (text.isEmpty) return;

    final data = Uint8List.fromList(utf8.encode(text));
    if (data.length > 255) {
      _showSnackBar('Message too long (max 255 bytes). Use shorter text.');
      return;
    }

    try {
      await widget.session.sendMessage(widget.peer.peerId, data);
      _controller.clear();
      setState(() {
        _messages.add(_ChatMessage(
          text: text,
          isSent: true,
          time: DateTime.now(),
        ),);
      });
    } on WifiAwareException catch (e) {
      _showSnackBar('Send failed: ${e.message}');
    }
  }

  Future<void> _openConnection() async {
    if (_isConnecting) return;
    setState(() => _isConnecting = true);
    try {
      final connection =
          await widget.session.openConnection(widget.peer.peerId);
      _setupConnection(connection);
      _showSnackBar('Connection established');
    } on WifiAwareException catch (e) {
      _showSnackBar('Connection failed: ${e.message}');
    } finally {
      if (mounted) setState(() => _isConnecting = false);
    }
  }

  Future<void> _sendTestPayload() async {
    if (_connection == null) {
      _showSnackBar('Open a connection first');
      return;
    }
    setState(() {
      _isSending = true;
      _sendProgress = 0;
    });
    try {
      // Generate a 100KB test payload
      final payload = Uint8List(100 * 1024);
      for (int i = 0; i < payload.length; i++) {
        payload[i] = i % 256;
      }
      await _connection!.sendStream(payload);
    } on WifiAwareException catch (e) {
      _showSnackBar('Transfer failed: ${e.message}');
      setState(() => _isSending = false);
    }
  }

  void _showSnackBar(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.peer.peerId),
        actions: [
          // Connection status indicator
          if (_connection != null && !_connection!.isClosed)
            const Padding(
              padding: EdgeInsets.only(right: 8),
              child: Icon(Icons.link, color: Colors.green),
            )
          else
            const Padding(
              padding: EdgeInsets.only(right: 8),
              child: Icon(Icons.link_off, color: Colors.grey),
            ),
        ],
      ),
      body: Column(
        children: [
          // Transfer section
          Card(
            margin: const EdgeInsets.all(8),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('File Transfer',
                      style: Theme.of(context).textTheme.titleSmall,),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      FilledButton.tonalIcon(
                        onPressed: _connection == null && !_isConnecting
                            ? _openConnection
                            : null,
                        icon: _isConnecting
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.link),
                        label: const Text('Connect'),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        onPressed:
                            _connection != null && !_isSending
                                ? _sendTestPayload
                                : null,
                        icon: const Icon(Icons.upload_file),
                        label: const Text('Send 100KB'),
                      ),
                    ],
                  ),
                  if (_isSending || _sendProgress > 0) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        const Text('Send: '),
                        Expanded(
                          child: LinearProgressIndicator(
                              value: _sendProgress,),
                        ),
                        const SizedBox(width: 8),
                        Text('${(_sendProgress * 100).toStringAsFixed(0)}%'),
                      ],
                    ),
                  ],
                  if (_receiveProgress > 0) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        const Text('Recv: '),
                        Expanded(
                          child: LinearProgressIndicator(
                              value: _receiveProgress,),
                        ),
                        const SizedBox(width: 8),
                        Text(
                            '${(_receiveProgress * 100).toStringAsFixed(0)}%',),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),

          // Messages list
          Expanded(
            child: _messages.isEmpty
                ? Center(
                    child: Text(
                      'No messages yet.\nSend a message below.',
                      textAlign: TextAlign.center,
                      style:
                          TextStyle(color: colorScheme.onSurfaceVariant),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 8,),
                    itemCount: _messages.length,
                    itemBuilder: (context, index) {
                      final msg = _messages[index];
                      return _MessageBubble(message: msg);
                    },
                  ),
          ),

          // Input bar
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHighest,
            ),
            child: SafeArea(
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      decoration: const InputDecoration(
                        hintText: 'Type a message (max 255 bytes)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      onSubmitted: (_) => _sendMessage(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: _sendMessage,
                    icon: const Icon(Icons.send),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({required this.message});
  final _ChatMessage message;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final alignment =
        message.isSent ? CrossAxisAlignment.end : CrossAxisAlignment.start;
    final bgColor = message.isSent
        ? colorScheme.primaryContainer
        : colorScheme.secondaryContainer;
    final textColor = message.isSent
        ? colorScheme.onPrimaryContainer
        : colorScheme.onSecondaryContainer;
    final time =
        '${message.time.hour.toString().padLeft(2, '0')}:${message.time.minute.toString().padLeft(2, '0')}';

    return Column(
      crossAxisAlignment: alignment,
      children: [
        Container(
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          constraints: BoxConstraints(
            maxWidth: MediaQuery.of(context).size.width * 0.75,
          ),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(message.text, style: TextStyle(color: textColor)),
              const SizedBox(height: 2),
              Text(
                time,
                style: TextStyle(
                  fontSize: 10,
                  color: textColor.withValues(alpha: 0.6),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
