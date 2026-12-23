import 'dart:async';

import 'package:socket_io_client/socket_io_client.dart' as io;

import '../config/environment.dart';
import '../storage/secure_session_storage.dart';

class SocketManager {
  SocketManager(this.storage);

  final SecureSessionStorage storage;
  io.Socket? _socket;
  final _messageController = StreamController<Map<String, dynamic>>.broadcast();
  final _eventController = StreamController<String>.broadcast();

  Stream<Map<String, dynamic>> get messages => _messageController.stream;
  Stream<String> get events => _eventController.stream;

  Future<void> connect() async {
    if (_socket?.connected == true) return;
    final token = await storage.getAccessToken();
    if (token == null) return;
    _socket?.dispose();
    _socket = io.io(
      Environment.socketUrl,
      io.OptionBuilder()
          .setTransports(['websocket'])
          .disableAutoConnect()
          .setAuth({'token': token})
          .build(),
    );
    _socket!
      ..onConnect((_) => _eventController.add('connected'))
      ..onConnectError((error) => _eventController.add('connect_error:${error.toString()}'))
      ..onDisconnect((reason) => _eventController.add('disconnect:$reason'))
      ..on('connection:success', (_) => _eventController.add('connection:success'))
      ..on('message:receive', (data) {
        if (data is Map) {
          _messageController.add(Map<String, dynamic>.from(data));
        }
      })
      ..on('session:expired', (_) => _eventController.add('session:expired'))
      ..on('socket:error', (_) => _eventController.add('socket:error'))
      ..on('app:pong', (_) => _eventController.add('app:pong'))
      ..connect();
  }

  Future<Map<String, dynamic>?> sendMessage({
    required int receiverId,
    required String clientMessageId,
    required String message,
  }) {
    final completer = Completer<Map<String, dynamic>?>();
    if (_socket?.connected != true) {
      completer.completeError('Not connected');
      return completer.future;
    }
    _socket!.emitWithAck(
      'message:send',
      {
        'receiverId': receiverId,
        'clientMessageId': clientMessageId,
        'message': message,
      },
      ack: (response) {
        if (response is Map) {
          completer.complete(Map<String, dynamic>.from(response));
        } else {
          completer.completeError('Invalid acknowledgement');
        }
      },
    );
    Timer(const Duration(seconds: 12), () {
      if (!completer.isCompleted) completer.completeError('Acknowledgement timeout');
    });
    return completer.future;
  }

  void ping() => _socket?.emit('app:ping');

  Future<void> reconnectWithLatestToken() async {
    await disconnect();
    await connect();
  }

  Future<void> disconnect() async {
    _socket?.dispose();
    _socket = null;
  }

  Future<void> dispose() async {
    await disconnect();
    await _messageController.close();
    await _eventController.close();
  }
}
