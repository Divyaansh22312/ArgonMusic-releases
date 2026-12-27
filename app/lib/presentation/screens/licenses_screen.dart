import 'package:flutter/material.dart';
import '../../core/theme/argon_theme.dart';
import '../../core/theme/argon_typography.dart';
import '../../core/widgets/glass_container.dart';

class LibraryLicenseItem {
  final String name;
  final String version;
  final String ecosystem; // 'Rust', 'Dart/Flutter', 'Android'
  final String license;
  final String description;
  final String fullLicenseText;

  const LibraryLicenseItem({
    required this.name,
    required this.version,
    required this.ecosystem,
    required this.license,
    required this.description,
    required this.fullLicenseText,
  });
}

class LicensesScreen extends StatefulWidget {
  const LicensesScreen({super.key});

  static void show(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const LicensesScreen()),
    );
  }

  @override
  State<LicensesScreen> createState() => _LicensesScreenState();
}

class _LicensesScreenState extends State<LicensesScreen> {
  String _selectedCategory = 'All';
  String _searchQuery = '';

  static const List<LibraryLicenseItem> _libraries = [
    // RUST CORE
    LibraryLicenseItem(
      name: 'symphonia',
      version: '0.5.4',
      ecosystem: 'Rust',
      license: 'MPL-2.0',
      description: 'Pure Rust audio decoding and media demuxing library (FLAC, MP3, AAC, Opus, Vorbis, WAV, ALAC).',
      fullLicenseText: 'Mozilla Public License Version 2.0\n\nPermissions of this weak copyleft license are conditioned on making available source code of licensed files and modifications of those files under the same license.',
    ),
    LibraryLicenseItem(
      name: 'cpal',
      version: '0.15.3',
      ecosystem: 'Rust',
      license: 'Apache-2.0',
      description: 'Cross-platform low-level audio I/O library with native WASAPI and AAudio host drivers.',
      fullLicenseText: 'Licensed under the Apache License, Version 2.0 (the "License"); you may not use this file except in compliance with the License. You may obtain a copy of the License at http://www.apache.org/licenses/LICENSE-2.0',
    ),
    LibraryLicenseItem(
      name: 'rubato',
      version: '0.16.1',
      ecosystem: 'Rust',
      license: 'MIT',
      description: 'High-performance bandlimited sinc interpolation audio sample-rate converter.',
      fullLicenseText: 'MIT License\n\nPermission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction...',
    ),
    LibraryLicenseItem(
      name: 'reqwest',
      version: '0.12.8',
      ecosystem: 'Rust',
      license: 'MIT / Apache-2.0',
      description: 'High-level asynchronous HTTP client with native TLS and connection pooling.',
      fullLicenseText: 'Dual-licensed under the MIT License and the Apache License 2.0.',
    ),
    LibraryLicenseItem(
      name: 'flutter_rust_bridge',
      version: '2.13.0',
      ecosystem: 'Rust',
      license: 'MIT / Apache-2.0',
      description: 'High-performance memory-safe FFI binding generator between Flutter and Rust.',
      fullLicenseText: 'Dual-licensed under the MIT License and the Apache License 2.0.',
    ),
    LibraryLicenseItem(
      name: 'tokio',
      version: '1.40.0',
      ecosystem: 'Rust',
      license: 'MIT',
      description: 'Event-driven, non-blocking I/O platform for writing asynchronous applications.',
      fullLicenseText: 'MIT License\n\nCopyright (c) Tokio Contributors.',
    ),
    LibraryLicenseItem(
      name: 'parking_lot',
      version: '0.12.3',
      ecosystem: 'Rust',
      license: 'MIT / Apache-2.0',
      description: 'Compact and efficient synchronization primitives (Mutex, RwLock, Condvar).',
      fullLicenseText: 'Dual-licensed under the MIT License and the Apache License 2.0.',
    ),

    // FLUTTER / DART
    LibraryLicenseItem(
      name: 'flutter',
      version: '3.38.1',
      ecosystem: 'Dart/Flutter',
      license: 'BSD-3-Clause',
      description: "Google's UI toolkit for building beautiful, natively compiled cross-platform applications.",
      fullLicenseText: 'Redistribution and use in source and binary forms, with or without modification, are permitted provided that the following conditions are met: 1. Redistributions of source code must retain the above copyright notice...',
    ),
    LibraryLicenseItem(
      name: 'drift',
      version: '2.35.3',
      ecosystem: 'Dart/Flutter',
      license: 'MIT',
      description: 'Reactive persistence library and type-safe query engine for SQLite in Dart & Flutter.',
      fullLicenseText: 'MIT License\n\nCopyright (c) 2019 Simon Binder.',
    ),
    LibraryLicenseItem(
      name: 'sqlite3_flutter_libs',
      version: '0.6.0',
      ecosystem: 'Dart/Flutter',
      license: 'MIT',
      description: 'Ships the latest SQLite binaries bundled for Windows, Linux, Android, and macOS.',
      fullLicenseText: 'MIT License\n\nCopyright (c) 2020 Simon Binder.',
    ),
    LibraryLicenseItem(
      name: 'video_player',
      version: '2.9.2',
      ecosystem: 'Dart/Flutter',
      license: 'BSD-3-Clause',
      description: 'Flutter official plugin for playing looping motion canvas video artwork.',
      fullLicenseText: 'Copyright 2013 The Flutter Authors. All rights reserved.',
    ),
    LibraryLicenseItem(
      name: 'path_provider',
      version: '2.1.6',
      ecosystem: 'Dart/Flutter',
      license: 'BSD-3-Clause',
      description: 'Flutter plugin for locating frequently used paths on Windows and Android file systems.',
      fullLicenseText: 'Copyright 2013 The Flutter Authors. All rights reserved.',
    ),
    LibraryLicenseItem(
      name: 'desktop_webview_window',
      version: '0.4.2',
      ecosystem: 'Dart/Flutter',
      license: 'MIT',
      description: 'WebView window controller for desktop platforms used for OAuth sign-in authentication.',
      fullLicenseText: 'MIT License\n\nCopyright (c) 2021 Lean.',
    ),
    LibraryLicenseItem(
      name: 'file_picker',
      version: '13.3.2',
      ecosystem: 'Dart/Flutter',
      license: 'MIT',
      description: 'Native file and folder explorer picker for local audio directory imports.',
      fullLicenseText: 'MIT License\n\nCopyright (c) 2018 Miguel Ruivo.',
    ),

    // ANDROID PLATFORM
    LibraryLicenseItem(
      name: 'androidx.core',
      version: '1.13.1',
      ecosystem: 'Android',
      license: 'Apache-2.0',
      description: 'Android Jetpack Core library for modern backward-compatible system APIs.',
      fullLicenseText: 'Licensed under the Apache License, Version 2.0 (the "License").',
    ),
    LibraryLicenseItem(
      name: 'kotlin-stdlib',
      version: '1.9.24',
      ecosystem: 'Android',
      license: 'Apache-2.0',
      description: 'The Kotlin Standard Library for JVM and Android compilation.',
      fullLicenseText: 'Licensed under the Apache License, Version 2.0 (the "License").',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);

    final filtered = _libraries.where((item) {
      if (_selectedCategory != 'All' && item.ecosystem != _selectedCategory) {
        return false;
      }
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        return item.name.toLowerCase().contains(q) ||
            item.description.toLowerCase().contains(q) ||
            item.license.toLowerCase().contains(q);
      }
      return true;
    }).toList();

    return Scaffold(
      backgroundColor: theme.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(
          "Open Source Licences & Credits",
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: theme.textPrimary,
            fontFamily: ArgonTypography.fontFamily,
          ),
        ),
        leading: IconButton(
          icon: Icon(Icons.arrow_back_rounded, color: theme.textPrimary),
          onPressed: () => Navigator.of(context).pop(),
        ),
        actions: [
          TextButton.icon(
            icon: Icon(Icons.description_outlined, size: 16, color: theme.accent),
            label: Text("Flutter Licences", style: TextStyle(color: theme.accent, fontSize: 12)),
            onPressed: () => showLicensePage(
              context: context,
              applicationName: "ArgonMusic",
              applicationVersion: "2.0.0",
              applicationIcon: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.asset('assets/images/logo.png', width: 48, height: 48),
              ),
              applicationLegalese: "Open-source personal music player with 32-bit float audio engine",
            ),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              "Argon Music is built upon foundational open-source technologies across Dart, Rust, and Android.",
              style: TextStyle(color: theme.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 16),

            // Search Bar
            TextField(
              onChanged: (val) => setState(() => _searchQuery = val),
              style: TextStyle(fontSize: 13, color: theme.textPrimary),
              decoration: InputDecoration(
                hintText: "Search dependencies or licenses (e.g. symphonia, MIT, cpal)...",
                hintStyle: TextStyle(color: theme.textMuted, fontSize: 13),
                prefixIcon: Icon(Icons.search_rounded, size: 18, color: theme.textMuted),
                filled: true,
                fillColor: theme.isLight ? Colors.black.withValues(alpha: 0.04) : Colors.white.withValues(alpha: 0.05),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: theme.borderLight),
                ),
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              ),
            ),
            const SizedBox(height: 14),

            // Category Filter Chips
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: ['All', 'Rust', 'Dart/Flutter', 'Android'].map((cat) {
                  final isSelected = _selectedCategory == cat;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(cat),
                      selected: isSelected,
                      selectedColor: theme.navSelectedBackground,
                      backgroundColor: theme.isLight ? Colors.black.withValues(alpha: 0.03) : Colors.white.withValues(alpha: 0.04),
                      labelStyle: TextStyle(
                        color: isSelected ? theme.accent : theme.textSecondary,
                        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                        fontSize: 12,
                      ),
                      side: BorderSide(color: isSelected ? theme.navSelectedBorder : theme.borderSubtle),
                      onSelected: (selected) {
                        if (selected) setState(() => _selectedCategory = cat);
                      },
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 16),

            // Dependency License Cards
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: filtered.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final lib = filtered[index];
                return GlassContainer(
                  useBackdropFilter: false,
                  padding: const EdgeInsets.all(16),
                  borderRadius: ArgonRadii.radiusMd,
                  child: ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: const EdgeInsets.only(top: 8),
                    title: Row(
                      children: [
                        Text(
                          lib.name,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: theme.textPrimary,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          "v${lib.version}",
                          style: TextStyle(fontSize: 12, color: theme.textMuted),
                        ),
                        const Spacer(),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: theme.badgeBackground,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: theme.badgeBorder),
                          ),
                          child: Text(
                            lib.license,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: theme.badgeText,
                            ),
                          ),
                        ),
                      ],
                    ),
                    subtitle: Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        "${lib.ecosystem} • ${lib.description}",
                        style: TextStyle(fontSize: 12, color: theme.textSecondary),
                      ),
                    ),
                    children: [
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: theme.isLight ? Colors.black.withValues(alpha: 0.03) : Colors.black26,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: theme.borderSubtle),
                        ),
                        child: Text(
                          lib.fullLicenseText,
                          style: TextStyle(
                            fontSize: 11,
                            color: theme.textSecondary,
                            fontFamily: 'Consolas',
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
