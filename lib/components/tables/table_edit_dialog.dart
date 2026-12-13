import 'dart:math';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/adaptive_alert_dialog.dart';
import 'package:saber/data/tables/table_data.dart';
import 'package:saber/i18n/strings.g.dart';

/// Asks for the size of a new table and whether it has a header row.
///
/// Pops with a [TableData] of empty cells, or null if cancelled.
class TableSizeDialog extends StatefulWidget {
  const new({super.key});

  @override
  State<TableSizeDialog> createState() => _TableSizeDialogState();
}

class _TableSizeDialogState extends State<TableSizeDialog> {
  var rows = 3;
  var columns = 3;
  var headerRow = true;

  @override
  Widget build(BuildContext context) {
    return AdaptiveAlertDialog(
      title: Text(t.tables.size.title),
      content: Column(
        mainAxisSize: .min,
        children: [
          _Stepper(
            label: t.tables.size.rows,
            fewer: t.tables.size.fewerRows,
            more: t.tables.size.moreRows,
            value: rows,
            max: TableData.maxRows,
            onChanged: (value) => setState(() => rows = value),
          ),
          _Stepper(
            label: t.tables.size.columns,
            fewer: t.tables.size.fewerColumns,
            more: t.tables.size.moreColumns,
            value: columns,
            max: TableData.maxColumns,
            onChanged: (value) => setState(() => columns = value),
          ),
          CheckboxListTile.adaptive(
            contentPadding: .zero,
            title: Text(t.tables.headerRow),
            value: headerRow,
            onChanged: (value) => setState(() => headerRow = value ?? false),
          ),
        ],
      ),
      actions: [
        CupertinoDialogAction(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(t.common.cancel),
        ),
        CupertinoDialogAction(
          isDefaultAction: true,
          onPressed: () =>
              Navigator.of(context)
                  .pop(TableData.blank(rows, columns, headerRow: headerRow)),
          child: Text(t.tables.size.create),
        ),
      ],
    );
  }
}

class _Stepper extends StatelessWidget {
  const new({
    required this.label,
    required this.fewer,
    required this.more,
    required this.value,
    required this.max,
    required this.onChanged,
  });

  final String label;
  final String fewer;
  final String more;
  final int value;
  final int max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: Text(label)),
        IconButton(
          tooltip: fewer,
          onPressed: value > 1 ? () => onChanged(value - 1) : null,
          icon: const Icon(Icons.remove),
        ),
        SizedBox(width: 32, child: Text('$value', textAlign: .center)),
        IconButton(
          tooltip: more,
          onPressed: value < max ? () => onChanged(value + 1) : null,
          icon: const Icon(Icons.add),
        ),
      ],
    );
  }
}

/// Edits the cells of a table, adds and deletes rows and columns, and
/// turns the header row on or off.
///
/// Rows and columns are added after, and deleted at, the cell that was
/// focused last, or at the end if none was. Columns are always in
/// left-to-right order, as on the page.
///
/// Pops with the edited table, or null if closed.
class TableEditDialog extends StatefulWidget {
  const new({super.key, required this.table, required this.confirmLabel});

  final TableData table;

  /// e.g. "Insert" or "Save".
  final String confirmLabel;

  /// The width of a cell's text field.
  static const cellWidth = 160.0;

  /// Opens the editor full screen and returns the edited table,
  /// or null if it was closed.
  static Future<TableData?> open(
    BuildContext context, {
    required TableData table,
    required String confirmLabel,
  }) => Navigator.of(context).push<TableData>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => TableEditDialog(table: table, confirmLabel: confirmLabel),
    ),
  );

  @override
  State<TableEditDialog> createState() => _TableEditDialogState();
}

class _TableEditDialogState extends State<TableEditDialog> {
  late final cells = [
    for (final row in widget.table.cells)
      [for (final cell in row) TextEditingController(text: cell)],
  ];
  late var headerRow = widget.table.headerRow;

  /// The cell that was focused last, or null for the last row and column.
  int? row, column;

  /// Controllers of deleted cells, disposed with this state because
  /// their text fields may still be mounted until the next frame.
  final _deleted = <TextEditingController>[];

  int get rows => cells.length;
  int get columns => cells.first.length;

  void addRow() => setState(() {
    final at = (row ?? rows - 1) + 1;
    cells.insert(at, [
      for (var c = 0; c < columns; c++) TextEditingController(),
    ]);
    row = at;
  });

  void deleteRow() => setState(() {
    final at = row ?? rows - 1;
    _deleted.addAll(cells.removeAt(at));
    row = min(at, rows - 1);
  });

  void addColumn() => setState(() {
    final at = (column ?? columns - 1) + 1;
    for (final rowCells in cells) {
      rowCells.insert(at, TextEditingController());
    }
    column = at;
  });

  void deleteColumn() => setState(() {
    final at = column ?? columns - 1;
    for (final rowCells in cells) {
      _deleted.add(rowCells.removeAt(at));
    }
    column = min(at, columns - 1);
  });

  void confirm() => Navigator.of(context).pop(
    TableData(
      cells: [
        for (final row in cells) [for (final cell in row) cell.text],
      ],
      headerRow: headerRow,
    ),
  );

  @override
  void dispose() {
    for (final row in cells) {
      for (final cell in row) {
        cell.dispose();
      }
    }
    for (final cell in _deleted) {
      cell.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return Scaffold(
      appBar: AppBar(
        leading: const CloseButton(),
        title: Text(t.tables.editor.title),
        actions: [
          TextButton(onPressed: confirm, child: Text(widget.confirmLabel)),
        ],
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: .stretch,
          children: [
            Padding(
              padding: const .all(8),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: .center,
                children: [
                  FilterChip(
                    label: Text(t.tables.headerRow),
                    selected: headerRow,
                    onSelected: (value) => setState(() => headerRow = value),
                  ),
                  TextButton.icon(
                    onPressed: rows < TableData.maxRows ? addRow : null,
                    icon: const Icon(Symbols.add_row_below),
                    label: Text(t.tables.editor.addRow),
                  ),
                  TextButton.icon(
                    onPressed: rows > 1 ? deleteRow : null,
                    icon: const Icon(Icons.delete_outline),
                    label: Text(t.tables.editor.deleteRow),
                  ),
                  TextButton.icon(
                    onPressed: columns < TableData.maxColumns
                        ? addColumn
                        : null,
                    icon: const Icon(Symbols.add_column_right),
                    label: Text(t.tables.editor.addColumn),
                  ),
                  TextButton.icon(
                    onPressed: columns > 1 ? deleteColumn : null,
                    icon: const Icon(Icons.delete_outline),
                    label: Text(t.tables.editor.deleteColumn),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: SingleChildScrollView(
                padding: const .all(16),
                child: SingleChildScrollView(
                  scrollDirection: .horizontal,
                  child: Directionality(
                    textDirection: .ltr,
                    child: Table(
                      defaultColumnWidth: const FixedColumnWidth(
                        TableEditDialog.cellWidth,
                      ),
                      border: TableBorder.all(color: colorScheme.outline),
                      children: [
                        for (var r = 0; r < rows; r++)
                          TableRow(
                            decoration: r == 0 && headerRow
                                ? BoxDecoration(
                                    color: colorScheme.surfaceContainerHighest,
                                  )
                                : null,
                            children: [
                              for (var c = 0; c < columns; c++)
                                _buildCell(r, c),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCell(int r, int c) {
    final controller = cells[r][c];
    final last = r == rows - 1 && c == columns - 1;
    return Focus(
      key: ObjectKey(controller),
      // Only listens to the text field's focus.
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (focused) {
        if (!focused) return;
        row = r;
        column = c;
      },
      child: TextField(
        controller: controller,
        style: r == 0 && headerRow ? const TextStyle(fontWeight: .bold) : null,
        textInputAction: last ? .done : .next,
        decoration: const InputDecoration(
          border: InputBorder.none,
          isDense: true,
          contentPadding: .all(8),
        ),
      ),
    );
  }
}
