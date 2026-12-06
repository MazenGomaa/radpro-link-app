import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'debug_log.dart';

class DebugLogScreen extends StatelessWidget {
  const DebugLogScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Debug log'),
        actions: [
          IconButton(
            tooltip: 'Copy',
            icon: const Icon(Icons.copy),
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              await Clipboard.setData(ClipboardData(text: debugLog.exportText()));
              messenger.showSnackBar(SnackBar(
                  content: Text('Copied ${debugLog.lines.length} lines')));
            },
          ),
          IconButton(
            tooltip: 'Save as text file',
            icon: const Icon(Icons.save_alt),
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              try {
                final uri = await FilePicker.saveFile(
                  dialogTitle: 'Save debug log',
                  fileName: debugLogFileName(DateTime.now()),
                  mimeType: 'text/plain',
                  bytes: Uint8List.fromList(utf8.encode(debugLog.exportText())),
                );
                messenger.showSnackBar(SnackBar(
                    content: Text(uri == null ? 'Save cancelled' : 'Saved: $uri')));
              } catch (e) {
                debugLog.add('ERR', 'save log failed: $e');
                messenger.showSnackBar(SnackBar(content: Text('Save failed: $e')));
              }
            },
          ),
          IconButton(
            tooltip: 'Clear',
            icon: const Icon(Icons.delete_outline),
            onPressed: debugLog.clear,
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: debugLog,
        builder: (context, _) {
          final lines = debugLog.lines;
          return ListView.builder(
            reverse: true,
            padding: const EdgeInsets.all(8),
            itemCount: lines.length,
            itemBuilder: (context, i) => Text(
              lines[lines.length - 1 - i],
              style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
            ),
          );
        },
      ),
    );
  }
}
