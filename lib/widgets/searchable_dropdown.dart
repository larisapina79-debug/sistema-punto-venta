import 'package:flutter/material.dart';

class SearchableDropdown extends StatefulWidget {
  final String text;
  final String searchHint;
  final List<MapEntry<String, String>> options;
  final Set<String> selectedValues;
  final ValueChanged<Set<String>> onChanged;
  final bool multiple;
  final bool enabled;
  final bool showSearch;
  final double? width;
  final double height;
  final double maxMenuHeight;
  final bool inline;
  const SearchableDropdown({
  super.key,
  required this.text,
  required this.options,
  required this.selectedValues,
  required this.onChanged,
  this.searchHint = 'Buscar...',
  this.multiple = false,
  this.enabled = true,
  this.showSearch = true,
  this.width,
  this.height = 44,
  this.maxMenuHeight = 350,
  this.inline = false,
});

  @override
  State<SearchableDropdown> createState() =>
      _SearchableDropdownState();
}

class _SearchableDropdownState
    extends State<SearchableDropdown> {
  static const Color _teal = Color(0xFF63B7C4);
  static const Color _background = Color(0xFFECF6F8);
  static const Color _border = Color(0xFFDADADA);
  static const Color _text = Color(0xFF212121);
  static const Color _hint = Color(0xFF9E9E9E);

  final GlobalKey _buttonKey = GlobalKey();

  final OverlayPortalController _portal = OverlayPortalController();
  final LayerLink _link = LayerLink();
  final Object _tapGroup = Object();
  final TextEditingController searchController = TextEditingController();
  bool _isOpen = false;
  String query = '';

 void _openMenu() {
  if (!widget.enabled) return;
  if (_isOpen) {
    _closeMenu();
    return;
  }
  searchController.clear();
  setState(() {
    query = '';
    _isOpen = true;
  });
  if (!widget.inline) {
    _portal.show();
  }
}

void _closeMenu() {
  if (!_isOpen || !mounted) return;
  if (!widget.inline) {
    _portal.hide();
  }
  setState(() => _isOpen = false);
}

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }

  Widget _buildMenu(BuildContext context) {
    final box = _buttonKey.currentContext?.findRenderObject();
    if (!widget.enabled) return const SizedBox.shrink();
    bool openAbove = false;
    double maxHeight = widget.maxMenuHeight;
    if (!widget.inline) {
      if (box is! RenderBox || !box.hasSize) {
        return const SizedBox.shrink();
      }
      final media = MediaQuery.of(context);
      final position = box.localToGlobal(Offset.zero);
      final below = media.size.height - media.viewInsets.bottom - position.dy - box.size.height - 14;
      final above = position.dy - media.padding.top - 14;
      openAbove = below < 160 && above > below;
      maxHeight = (openAbove ? above : below).clamp(0.0, widget.maxMenuHeight).toDouble();
      if (maxHeight < 100) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _closeMenu());
        return const SizedBox.shrink();
      }
    }
    final selected = Set<String>.from(widget.selectedValues);
            final filtered = widget.options.where((option) {
              return option.value
                  .toLowerCase()
                  .contains(query);
            }).toList();
            Widget optionItem(
              MapEntry<String, String> option,
            ) {
              final isSelected =
                  selected.contains(option.key);
              return InkWell(
                onTap: () {
                  if (widget.multiple) {
                    setState(() {
                      if (isSelected) {
                        selected.remove(option.key);
                      } else {
                        selected.add(option.key);
                      }
                    });
                    widget.onChanged(
                      Set<String>.from(selected),
                    );
                  } else {
                    _closeMenu();
                    widget.onChanged({option.key});
                  }
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 29,
                        height: 29,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: isSelected
                              ? _teal
                              : Colors.white,
                          border: isSelected
                              ? null
                              : Border.all(
                                  color: _border,
                                  width: 2.5,
                                ),
                        ),
                        child: isSelected
                            ? const Icon(
                                Icons.check_rounded,
                                color: Colors.white,
                                size: 20,
                              )
                            : null,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          option.value,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: _text,
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }
            final menu = Material(
              color: Colors.white,
              elevation: 8,
              borderRadius: BorderRadius.circular(14),
              clipBehavior: Clip.antiAlias,
              child: Container(
                constraints: BoxConstraints(
                  maxHeight: maxHeight,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: _teal,
                    width: 1.5,
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.showSearch)
                      Padding(
                        padding: const EdgeInsets.all(10),
                        child: TextField(
                          controller: searchController,
                          cursorColor: _teal,
                          onChanged: (value) {
                            setState(() {
                              query = value
                                  .trim()
                                  .toLowerCase();
                            });
                          },
                          style: const TextStyle(
                            color: _text,
                            fontSize: 14,
                          ),
                          decoration: InputDecoration(
                            hintText: widget.searchHint,
                            hintStyle: const TextStyle(
                              color: _hint,
                              fontSize: 13,
                            ),
                            prefixIcon: const Icon(
                              Icons.search_rounded,
                              color: _teal,
                              size: 21,
                            ),
                            filled: true,
                            fillColor: Colors.white,
                            isDense: true,
                            contentPadding:
                                const EdgeInsets.symmetric(
                              vertical: 12,
                            ),
                            border: OutlineInputBorder(
                              borderRadius:
                                  BorderRadius.circular(12),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius:
                                  BorderRadius.circular(12),
                              borderSide: const BorderSide(
                                color: _border,
                                width: 1.5,
                              ),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius:
                                  BorderRadius.circular(12),
                              borderSide: const BorderSide(
                                color: _teal,
                                width: 1.5,
                              ),
                            ),
                          ),
                        ),
                      ),
                    Flexible(
                      child: filtered.isEmpty
                          ? const Padding(
                              padding: EdgeInsets.all(16),
                              child: Text(
                                'No se encontraron resultados.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: _hint,
                                  fontSize: 13,
                                ),
                              ),
                            )
                          : ListView.builder(
                              shrinkWrap: true,
                               primary: false,
                              padding: const EdgeInsets.only(
                                bottom: 8,
                              ),
                              itemCount: filtered.length,
                              itemBuilder: (context, index) {
                                return optionItem(
                                  filtered[index],
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
            );
    if (widget.inline) return menu;
    return Positioned(
      left: 0,
      top: 0,
      width: (box as RenderBox).size.width,
      child: CompositedTransformFollower(
        link: _link,
        showWhenUnlinked: false,
        targetAnchor: openAbove ? Alignment.topLeft : Alignment.bottomLeft,
        followerAnchor: openAbove ? Alignment.bottomLeft : Alignment.topLeft,
        offset: Offset(0, openAbove ? -6 : 6),
        child: TapRegion(
          groupId: _tapGroup,
          onTapOutside: (_) => _closeMenu(),
          child: menu,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final button = SizedBox(
      key: _buttonKey,
      width: widget.width,
      height: widget.height,
      child: Material(
        color: widget.enabled
            ? _background
            : const Color(0xFFF5F5F5),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: widget.enabled ? _teal : _border,
            width: 1.5,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.enabled ? _openMenu : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 12,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.text,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: widget.enabled ? _text : _hint,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Icon(
                  _isOpen
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  color: widget.enabled ? _teal : _hint,
                  size: 22,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (widget.inline) {
      return TapRegion(
        groupId: _tapGroup,
        onTapOutside: (_) => _closeMenu(),
        child: SizedBox(
          width: widget.width,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              button,
              if (_isOpen && widget.enabled) ...[
                const SizedBox(height: 6),
                _buildMenu(context),
              ],
            ],
          ),
        ),
      );
    }
    return OverlayPortal(
      controller: _portal,
      overlayChildBuilder: _buildMenu,
      child: CompositedTransformTarget(
        link: _link,
        child: TapRegion(
          groupId: _tapGroup,
          child: button,
        ),
      ),
    );
  }
}
