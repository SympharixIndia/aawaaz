import 'package:flutter/material.dart';

/// App-wide route observer so screens can react to being covered/revealed
/// (e.g. the kiosk stops its camera while the manager flow is on top).
final RouteObserver<ModalRoute<void>> routeObserver =
    RouteObserver<ModalRoute<void>>();
