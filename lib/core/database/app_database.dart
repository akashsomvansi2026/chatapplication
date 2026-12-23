import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

class AppDatabase {
  AppDatabase();
  Database? _database;

  Future<Database> get database async {
    if (_database != null) return _database!;
    final dir = await getApplicationDocumentsDirectory();
    final file = p.join(dir.path, 'connectly.sqlite');
    _database = await openDatabase(
      file,
      version: 1,
      onCreate: (db, _) async {
        await db.execute(
          'CREATE TABLE conversations(accountId TEXT, id TEXT, receiverId INTEGER, '
          'receiverName TEXT, lastMessage TEXT, lastMessageAt TEXT, '
          'PRIMARY KEY(accountId, id))',
        );
        await db.execute(
          'CREATE TABLE messages(accountId TEXT, id TEXT, conversationId TEXT, '
          'senderId INTEGER, receiverId INTEGER, clientMessageId TEXT, '
          'message TEXT, createdAt TEXT, status TEXT, '
          'PRIMARY KEY(accountId, id))',
        );
        await db.execute(
          'CREATE UNIQUE INDEX messages_account_client '
          'ON messages(accountId, clientMessageId)',
        );
      },
    );
    return _database!;
  }

  Future<void> clearAccount(String accountId) async {
    final db = await database;
    await db.delete('messages', where: 'accountId = ?', whereArgs: [accountId]);
    await db.delete('conversations', where: 'accountId = ?', whereArgs: [accountId]);
  }

  Future<void> replaceConversations(
    String accountId,
    List<Map<String, dynamic>> conversations,
  ) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete('conversations', where: 'accountId = ?', whereArgs: [accountId]);
      for (final item in conversations) {
        await txn.insert('conversations', {
          'accountId': accountId,
          'id': item['id'],
          'receiverId': item['receiverId'],
          'receiverName': item['receiverName'],
          'lastMessage': item['lastMessage'],
          'lastMessageAt': item['lastMessageAt'],
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
  }

  Future<void> upsertMessage(
    String accountId,
    Map<String, dynamic> message,
  ) async {
    final db = await database;
    await db.insert('messages', {
      'accountId': accountId,
      'id': message['id'],
      'conversationId': message['conversationId'],
      'senderId': message['senderId'],
      'receiverId': message['receiverId'],
      'clientMessageId': message['clientMessageId'],
      'message': message['message'],
      'createdAt': message['createdAt'],
      'status': message['status'] ?? 'saved',
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<Map<String, dynamic>>> getMessages(
    String accountId,
    String conversationId,
  ) async {
    final db = await database;
    return db.query(
      'messages',
      where: 'accountId = ? AND conversationId = ?',
      whereArgs: [accountId, conversationId],
      orderBy: 'createdAt ASC',
    );
  }
}
