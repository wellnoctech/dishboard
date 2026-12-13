import 'package:dishboard_hub_protocol/dishboard_hub_protocol.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The signed-in staff member's connection to the hub. Each app overrides
/// this once someone has signed in.
final hubApiProvider = Provider<HubApi>(
  (ref) => throw StateError('Nobody is signed in'),
);

final menuProvider = FutureProvider.autoDispose<MenuDto>(
  (ref) => ref.watch(hubApiProvider).menu(),
);

final tablesProvider = FutureProvider.autoDispose<List<TableStateDto>>(
  (ref) => ref.watch(hubApiProvider).tables(),
);

final activeOrdersProvider = FutureProvider.autoDispose<List<OrderDto>>(
  (ref) => ref.watch(hubApiProvider).activeOrders(),
);

/// Live changes from the hub.
final hubEventsProvider = StreamProvider.autoDispose<HubEvent>(
  (ref) => ref.watch(hubApiProvider).events(),
);
