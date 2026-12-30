package com.arcform.arcform_ai

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        VideoFrameExtractor.register(this, flutterEngine.dartExecutor.binaryMessenger)
        VideoHighlightExporter.register(this, flutterEngine.dartExecutor.binaryMessenger)
    }
}
