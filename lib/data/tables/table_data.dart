import 'dart:convert';

import 'package:saber/data/list_eq.dart';

/// The contents of a table on a page: rows of typed text, all with the
/// same number of cells, and whether the first row is a header.
///
/// Saved as `{"c": [["Name", "Age"], ["Ann", "5"]], "h": true}`.
class TableData {
  /// [cells] needs at least one row and one column,
  /// and all rows must have the same number of cells.
  new({required List<List<String>> cells, this.headerRow = false})
    : assert(cells.isNotEmpty && cells.first.isNotEmpty),
      assert(cells.every((row) => row.length == cells.first.length)),
      cells = List.unmodifiable([
        for (final row in cells) List<String>.unmodifiable(row),
      ]);

  /// A table of empty cells.
  new blank(int rows, int columns, {bool headerRow = false})
    : this(
        cells: [
          for (var r = 0; r < rows; r++) [for (var c = 0; c < columns; c++) ''],
        ],
        headerRow: headerRow,
      );

  /// The most rows and columns the table editor offers.
  static const maxRows = 50;
  static const maxColumns = 12;

  static const _cellsKey = 'c';
  static const _headerRowKey = 'h';

  /// The text of each cell, row by row.
  final List<List<String>> cells;

  /// Whether the first row is a header, shown in bold on a shaded background.
  final bool headerRow;

  int get rows => cells.length;
  int get columns => cells.first.length;

  /// Reads a saved table, or returns null if [json] isn't one.
  ///
  /// Short rows are padded with empty cells,
  /// and cells that aren't text are read as empty.
  static TableData? fromJson(Object? json) {
    if (json is! Map) return null;
    final rows = json[_cellsKey];
    if (rows is! List || rows.isEmpty) return null;
    final cells = <List<String>>[];
    for (final row in rows) {
      if (row is! List) return null;
      cells.add([
        for (final cell in row)
          if (cell is String) cell else '',
      ]);
    }
    final columns = cells.fold(
      0,
      (max, row) => row.length > max ? row.length : max,
    );
    if (columns == 0) return null;
    return TableData(
      cells: [
        for (final row in cells)
          [...row, for (var c = row.length; c < columns; c++) ''],
      ],
      headerRow: json[_headerRowKey] == true,
    );
  }

  Map<String, Object> toJson() => {_cellsKey: cells, _headerRowKey: headerRow};

  /// [toJson] as JSON text, as stored in the table's PNG.
  String encode() => jsonEncode(toJson());

  /// Reads [encode]d text, or returns null if it isn't a table.
  static TableData? decode(String text) {
    try {
      return fromJson(jsonDecode(text));
    } on FormatException {
      return null;
    }
  }

  @override
  bool operator ==(Object other) {
    if (other is! TableData) return false;
    if (headerRow != other.headerRow || rows != other.rows) return false;
    for (var r = 0; r < rows; r++) {
      if (!listEq(cells[r], other.cells[r])) return false;
    }
    return true;
  }

  @override
  int get hashCode =>
      Object.hash(headerRow, Object.hashAll(cells.map(Object.hashAll)));
}
