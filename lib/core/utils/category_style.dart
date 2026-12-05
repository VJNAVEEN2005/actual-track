import 'package:flutter/material.dart';

/// One shared palette for envelope colours and icons, used by the add dialog,
/// the edit dialog and AI-created envelopes so they always agree.
class CategoryStyle {
  static const List<Color> colors = [
    Color(0xFF2563EB), // Cobalt
    Color(0xFF059669), // Emerald
    Color(0xFF10B981), // Mint
    Color(0xFF7C3AED), // Violet
    Color(0xFF8B5CF6), // Purple
    Color(0xFFF43F5E), // Coral
    Color(0xFFE11D48), // Rose
    Color(0xFFD97706), // Amber
    Color(0xFFF59E0B), // Gold
    Color(0xFF0D9488), // Teal
    Color(0xFF06B6D4), // Cyan
    Color(0xFF0891B2), // Ocean
    Color(0xFF4F46E5), // Indigo
    Color(0xFFEA580C), // Orange
    Color(0xFFEC4899), // Pink
    Color(0xFF64748B), // Slate
  ];

  static const List<IconData> icons = [
    Icons.shopping_basket_outlined,
    Icons.restaurant_outlined,
    Icons.home_outlined,
    Icons.directions_car_outlined,
    Icons.shopping_bag_outlined,
    Icons.devices_outlined,
    Icons.medical_services_outlined,
    Icons.flight_takeoff_outlined,
    Icons.fitness_center_outlined,
    Icons.school_outlined,
    Icons.pets_outlined,
    Icons.coffee_outlined,
    Icons.celebration_outlined,
    Icons.movie_outlined,
    Icons.wifi_outlined,
    Icons.savings_outlined,
    Icons.bolt_outlined,
    Icons.phone_android_outlined,
    Icons.local_gas_station_outlined,
    Icons.receipt_long_outlined,
    Icons.credit_card_outlined,
    Icons.card_giftcard_outlined,
    Icons.child_care_outlined,
    Icons.all_inbox_outlined,
  ];

  static const List<String> defaultGroups = [
    'Essentials',
    'Lifestyle',
    'Health & Wellness',
    'Savings & Goals',
    'Debt & Bills',
    'Other',
  ];

  static const Map<String, IconData> _keywordIcons = {
    'grocer': Icons.shopping_basket_outlined,
    'food': Icons.restaurant_outlined,
    'dining': Icons.restaurant_outlined,
    'restaurant': Icons.restaurant_outlined,
    'swiggy': Icons.restaurant_outlined,
    'zomato': Icons.restaurant_outlined,
    'rent': Icons.home_outlined,
    'home': Icons.home_outlined,
    'house': Icons.home_outlined,
    'fuel': Icons.local_gas_station_outlined,
    'petrol': Icons.local_gas_station_outlined,
    'transport': Icons.directions_car_outlined,
    'travel': Icons.flight_takeoff_outlined,
    'uber': Icons.directions_car_outlined,
    'ola': Icons.directions_car_outlined,
    'shop': Icons.shopping_bag_outlined,
    'amazon': Icons.shopping_bag_outlined,
    'flipkart': Icons.shopping_bag_outlined,
    'cloth': Icons.shopping_bag_outlined,
    'electronic': Icons.devices_outlined,
    'gadget': Icons.devices_outlined,
    'health': Icons.medical_services_outlined,
    'medic': Icons.medical_services_outlined,
    'pharma': Icons.medical_services_outlined,
    'doctor': Icons.medical_services_outlined,
    'gym': Icons.fitness_center_outlined,
    'fitness': Icons.fitness_center_outlined,
    'school': Icons.school_outlined,
    'educat': Icons.school_outlined,
    'course': Icons.school_outlined,
    'pet': Icons.pets_outlined,
    'coffee': Icons.coffee_outlined,
    'cafe': Icons.coffee_outlined,
    'party': Icons.celebration_outlined,
    'movie': Icons.movie_outlined,
    'entertain': Icons.movie_outlined,
    'netflix': Icons.movie_outlined,
    'subscri': Icons.movie_outlined,
    'internet': Icons.wifi_outlined,
    'wifi': Icons.wifi_outlined,
    'broadband': Icons.wifi_outlined,
    'saving': Icons.savings_outlined,
    'invest': Icons.savings_outlined,
    'emergency': Icons.savings_outlined,
    'electric': Icons.bolt_outlined,
    'utilit': Icons.bolt_outlined,
    'mobile': Icons.phone_android_outlined,
    'recharge': Icons.phone_android_outlined,
    'phone': Icons.phone_android_outlined,
    'bill': Icons.receipt_long_outlined,
    'emi': Icons.credit_card_outlined,
    'loan': Icons.credit_card_outlined,
    'credit': Icons.credit_card_outlined,
    'gift': Icons.card_giftcard_outlined,
    'child': Icons.child_care_outlined,
    'kid': Icons.child_care_outlined,
  };

  /// Picks a sensible icon from an envelope name (used for AI-created envelopes).
  static IconData iconForName(String name) {
    final lower = name.toLowerCase();
    for (final e in _keywordIcons.entries) {
      if (lower.contains(e.key)) return e.value;
    }
    return Icons.all_inbox_outlined;
  }

  /// Stable colour from a name, so the same envelope always gets the same colour.
  static Color colorForName(String name) {
    var hash = 0;
    for (final c in name.toLowerCase().codeUnits) {
      hash = (hash * 31 + c) & 0x7fffffff;
    }
    return colors[hash % colors.length];
  }

  /// Icons list that is guaranteed to contain [current], so an existing
  /// envelope's icon is always shown as selected in the edit dialog.
  static List<IconData> iconsIncluding(int current) {
    if (icons.any((i) => i.codePoint == current)) return icons;
    return [IconData(current, fontFamily: 'MaterialIcons'), ...icons];
  }

  static List<Color> colorsIncluding(int current) {
    if (colors.any((c) => c.toARGB32() == current)) return colors;
    return [Color(current), ...colors];
  }
}
