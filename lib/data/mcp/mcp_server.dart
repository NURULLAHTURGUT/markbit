import 'dart:convert';

import 'package:crypto/crypto.dart';

class McpServer {
  const McpServer(
    this.id,
    this.name,
    this.url, {
    this.brand,
    this.description = '',
    this.category = 'Other',
    this.isPublic = false,
  });

  factory McpServer.custom(Uri url) {
    final digest = sha256.convert(utf8.encode(url.toString())).toString();
    return McpServer('custom-$digest', url.authority, url.toString());
  }

  factory McpServer.fromJson(Map json) => McpServer(
    json['id'] as String,
    json['name'] as String,
    json['url'] as String,
    brand: json['brand'] as String?,
    description: json['description'] as String? ?? '',
    category: json['category'] as String? ?? 'Other',
    isPublic: json['public'] == true,
  );

  final String id;
  final String name;
  final String url;
  final String? brand;
  final String description;
  final String category;
  final bool isPublic;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'url': url,
    'brand': brand,
    'description': description,
    'category': category,
    'public': isPublic,
  };
}
