package com.flettra.app

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // The route film's video encoder (see RouteFilmEncoder.kt).
        RouteFilmEncoderChannel.register(flutterEngine.dartExecutor.binaryMessenger, this)
    }
}
