import 'package:flutter/material.dart';

/// Compact, anchored choice control for desktop and responsive workspaces.
/// Unlike DropdownButton, the menu is not centered over the selected item.
class VentioFieldMenu<T> extends StatelessWidget {
  const VentioFieldMenu({
    super.key,
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
    this.onOpen,
    this.onClose,
    this.showLabelPrefix = true,
  });

  final String label;
  final T? value;
  final List<VentioFieldMenuItem<T>> items;
  final ValueChanged<T>? onChanged;
  final VoidCallback? onOpen;
  final VoidCallback? onClose;
  final bool showLabelPrefix;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final enabled = onChanged != null && items.isNotEmpty;
    final selected = items.where((item) => item.value == value).firstOrNull;
    final radius = BorderRadius.circular(6);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.hasBoundedWidth ? constraints.maxWidth : 220.0;
        return SizedBox(
          width: width,
          child: MenuAnchor(
            onOpen: onOpen,
            onClose: onClose,
            alignmentOffset: const Offset(0, 4),
            crossAxisUnconstrained: false,
            style: MenuStyle(
              alignment: AlignmentDirectional.bottomStart,
              minimumSize: WidgetStatePropertyAll(Size(width, 0)),
              maximumSize: WidgetStatePropertyAll(Size(width, 288)),
              padding: const WidgetStatePropertyAll(EdgeInsets.all(4)),
              backgroundColor: WidgetStatePropertyAll(colors.surface),
              surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
              elevation: const WidgetStatePropertyAll(3),
              shape: WidgetStatePropertyAll(
                RoundedRectangleBorder(
                  borderRadius: radius,
                  side: BorderSide(color: colors.outlineVariant),
                ),
              ),
            ),
            menuChildren: [
              for (final item in items)
                MenuItemButton(
                  key: item.key,
                  onPressed: enabled ? () => onChanged!(item.value) : null,
                  style: ButtonStyle(
                    minimumSize: const WidgetStatePropertyAll(Size(0, 36)),
                    padding: const WidgetStatePropertyAll(
                      EdgeInsets.symmetric(horizontal: 8),
                    ),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: WidgetStatePropertyAll(
                      RoundedRectangleBorder(borderRadius: radius),
                    ),
                    backgroundColor: WidgetStateProperty.resolveWith((states) {
                      if (states.contains(WidgetState.hovered) ||
                          states.contains(WidgetState.focused)) {
                        return colors.surfaceContainerHigh;
                      }
                      return item.value == value
                          ? colors.primaryContainer
                          : Colors.transparent;
                    }),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          item.label,
                          key: item.labelKey,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ),
                      if (item.value == value)
                        Icon(Icons.check, size: 16, color: colors.primary),
                    ],
                  ),
                ),
            ],
            builder: (context, controller, child) => Semantics(
              label: label,
              child: OutlinedButton(
                onPressed: enabled
                    ? () => controller.isOpen
                          ? controller.close()
                          : controller.open()
                    : null,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.standard,
                  shape: RoundedRectangleBorder(borderRadius: radius),
                  side: BorderSide(color: colors.outlineVariant),
                  backgroundColor: colors.surface,
                  foregroundColor: colors.onSurface,
                  alignment: AlignmentDirectional.centerStart,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        selected == null ? label : showLabelPrefix ? '$label: ${selected.label}' : selected.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: enabled ? colors.onSurface : colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Icon(Icons.keyboard_arrow_down, size: 18),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class VentioFieldMenuItem<T> {
  const VentioFieldMenuItem({
    required this.value,
    required this.label,
    this.key,
    this.labelKey,
  });

  final T value;
  final String label;
  final Key? key;
  final Key? labelKey;
}
