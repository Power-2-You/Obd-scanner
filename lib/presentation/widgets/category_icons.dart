import 'package:flutter/material.dart' show IconData, Icons;

import '../../obd/metric_catalog.dart' show MetricCategory;

/// A muted icon for each kind of reading, shown before tile labels, on
/// section headings, on a reading's own page and in reports – one mapping
/// everywhere, so the speedometer always means the engine.
IconData categoryIcon(MetricCategory c) => switch (c) {
  MetricCategory.driving => Icons.directions_car_outlined,
  MetricCategory.engine => Icons.speed_rounded,
  MetricCategory.temperatures => Icons.thermostat_rounded,
  MetricCategory.fuel => Icons.local_gas_station_outlined,
  MetricCategory.air => Icons.air_rounded,
  MetricCategory.electrical => Icons.bolt_rounded,
  MetricCategory.emissions => Icons.eco_outlined,
  MetricCategory.sinceCleared => Icons.history_rounded,
  MetricCategory.vehicle => Icons.info_outline_rounded,
  MetricCategory.trip => Icons.route_rounded,
};
