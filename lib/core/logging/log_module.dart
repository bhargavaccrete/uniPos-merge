/// The part of the app a log entry belongs to. A fixed list, so entries can
/// be filtered by module and a typo cannot invent a new one. See
/// docs/modules/logging.md for which stores and screens map to each.
enum LogModule {
  billing,
  checkout,
  saleReturn,
  exchange,
  eod,
  cashDrawer,
  product,
  inventory,
  purchase,
  customer,
  staff,
  report,
  print,
  import,
  backup,
  licence,
  auth,
  settings,
  startup,
  app;

  /// Upper snake case, as saved and shared ("CASH_DRAWER", "RETURN").
  String get label => switch (this) {
        LogModule.saleReturn => 'RETURN',
        LogModule.cashDrawer => 'CASH_DRAWER',
        _ => name.toUpperCase(),
      };
}
