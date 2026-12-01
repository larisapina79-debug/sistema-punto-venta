import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const Color _teal = Color(0xFF63B7C4);
const Color _borderGrey = Color(0xFFDADADA);
const Color _disabledGrey = Color(0xFF9E9E9E);
const Color _textDark = Color(0xFF212121);
const Color _secondaryText = Color(0xFF607D8B);
const Color _lightTeal = Color(0xFFE8F4F6);

class PaginationWidget extends StatefulWidget {
  final int currentPage;
  final int totalItems;
  final int itemsPerPage;
  final ValueChanged<int> onPageChanged;
  final String itemLabel;
  final bool centered;
  final bool hideSinglePage;

  const PaginationWidget({
    super.key,
    required this.currentPage,
    required this.totalItems,
    required this.itemsPerPage,
    required this.onPageChanged,
    this.itemLabel = 'registros',
    this.centered = false,
    this.hideSinglePage = false,
  })  : assert(itemsPerPage > 0),
        assert(totalItems >= 0);

  @override
  State<PaginationWidget> createState() =>
      _PaginationWidgetState();
}
class _PaginationWidgetState extends State<PaginationWidget> {
  final GlobalKey _selectorKey = GlobalKey();
  bool _menuOpen = false;
  int get _totalPages => widget.totalItems == 0
      ? 1
      : (widget.totalItems / widget.itemsPerPage).ceil();
  int get _currentPage =>
      widget.currentPage.clamp(0, _totalPages - 1).toInt();
  int get _firstItem => widget.totalItems == 0
      ? 0
      : (_currentPage * widget.itemsPerPage) + 1;
  int get _lastItem =>
      ((_currentPage + 1) * widget.itemsPerPage)
          .clamp(0, widget.totalItems)
          .toInt();
  void _changePage(int page) {
    if (page < 0 ||
        page >= _totalPages ||
        page == _currentPage) {
      return;
    }

    widget.onPageChanged(page);
  }

  Future<void> _openPageMenu() async {
    if (_menuOpen || _totalPages <= 1) return;
    final renderBox = _selectorKey.currentContext
        ?.findRenderObject() as RenderBox?;
    if (renderBox == null) return;
    final overlay = Navigator.of(
      context,
      rootNavigator: true,
    ).overlay!.context.findRenderObject() as RenderBox;
    final position = renderBox.localToGlobal(
      Offset.zero,
      ancestor: overlay,
    );
    final anchor = position & renderBox.size;
    setState(() => _menuOpen = true);
    final selectedPage = await showGeneralDialog<int>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Cerrar menú de páginas',
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 120),
      pageBuilder: (context, animation, secondaryAnimation) {
        return _PaginationMenu(
          anchor: anchor,
          currentPage: _currentPage,
          totalPages: _totalPages,
        );
      },
      transitionBuilder: (
        context,
        animation,
        secondaryAnimation,
        child,
      ) {
        return FadeTransition(
          opacity: animation,
          child: child,
        );
      },
    );
    if (!mounted) return;
    setState(() => _menuOpen = false);
    if (selectedPage != null) {
      _changePage(selectedPage);
    }
  }

  Widget _navigationButton({
    required IconData icon,
    required String tooltip,
    required bool enabled,
    required VoidCallback onPressed,
  }) {
    return Tooltip(
      message: tooltip,
      child: SizedBox(
        width: 40,
        height: 40,
        child: OutlinedButton(
          onPressed: enabled ? onPressed : null,
          style: OutlinedButton.styleFrom(
            padding: EdgeInsets.zero,
            minimumSize: const Size(40, 40),
            foregroundColor: _teal,
            disabledForegroundColor: _disabledGrey,
            backgroundColor: Colors.white,
            disabledBackgroundColor: Colors.white,
            side: const BorderSide(
              color: _borderGrey,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
            tapTargetSize:
                MaterialTapTargetSize.shrinkWrap,
          ),
          child: Icon(
            icon,
            size: 20,
          ),
        ),
      ),
    );
  }

  Widget _pageSelector() {
    return Tooltip(
       message: '',
      child: SizedBox(
        key: _selectorKey,
        height: 40,
        child: OutlinedButton(
          onPressed: _totalPages > 1
              ? _openPageMenu
              : null,
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(
              horizontal: 8,
            ),
            minimumSize: const Size(44, 40),
            backgroundColor: _lightTeal,
            disabledBackgroundColor: _lightTeal,
            foregroundColor: _textDark,
            disabledForegroundColor: _textDark,
            side: const BorderSide(color: _teal),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
            tapTargetSize:
                MaterialTapTargetSize.shrinkWrap,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${_currentPage + 1}',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(width: 2),
              Icon(
                _menuOpen
                    ? Icons.keyboard_arrow_down_rounded
                    : Icons.keyboard_arrow_up_rounded,
                color: _teal,
                size: 16,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _controls() {
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _navigationButton(
          icon: Icons.chevron_left_rounded,
          tooltip: '',
          enabled: _currentPage > 0,
          onPressed: () => _changePage(_currentPage - 1),
        ),
        const SizedBox(width: 6),
        _pageSelector(),
        const SizedBox(width: 6),
        _navigationButton(
          icon: Icons.chevron_right_rounded,
          tooltip: '',
          enabled: _currentPage < _totalPages - 1,
          onPressed: () => _changePage(_currentPage + 1),
        ),
      ],
    );
  }

  Widget _summary() {
    return Text(
      widget.totalItems == 0
          ? 'No hay ${widget.itemLabel}'
          : 'Mostrando $_firstItem–$_lastItem de '
              '${widget.totalItems} ${widget.itemLabel}',
      textAlign: TextAlign.center,
      style: const TextStyle(
        fontSize: 13,
        color: _secondaryText,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
      final compact = widget.centered;
        final showControls = widget.totalItems > 0 &&
            (!widget.hideSinglePage || _totalPages > 1);
        return Padding(
          padding: const EdgeInsets.symmetric(
            vertical: 10,
          ),
          child: compact
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (showControls) ...[
                      _controls(),
                      const SizedBox(height: 8),
                    ],
                    _summary(),
                  ],
                )
              : Row(
                  mainAxisAlignment:
                      MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(child: _summary()),
                    if (showControls) ...[
                      const SizedBox(width: 12),
                      _controls(),
                    ],
                  ],
                ),
        );
      },
    );
  }
}

class _PaginationMenu extends StatefulWidget {
  final Rect anchor;
  final int currentPage;
  final int totalPages;

  const _PaginationMenu({
    required this.anchor,
    required this.currentPage,
    required this.totalPages,
  });

  @override
  State<_PaginationMenu> createState() =>
      _PaginationMenuState();
}

class _PaginationMenuState extends State<_PaginationMenu> {
  final TextEditingController _searchController =
      TextEditingController();
  late final ScrollController _scrollController;
  static const double _itemHeight = 38;
  String _query = '';
  bool get _showSearch => widget.totalPages > 10;
  int? get _searchedPage {
    final page = int.tryParse(_query);
    if (page == null ||
        page < 1 ||
        page > widget.totalPages) {
      return null;
    }
    return page - 1;
  }
  int get _filteredCount {
    if (_query.isEmpty) return widget.totalPages;
    return _searchedPage == null ? 0 : 1;
  }
  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController(
      initialScrollOffset:
          (widget.currentPage * _itemHeight - 76)
              .clamp(
                0.0,
                ((widget.totalPages - 5) * _itemHeight)
                    .clamp(0.0, double.infinity)
                    .toDouble(),
              )
              .toDouble(),
    );
  }
  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }
  void _updateSearch(String value) {
    setState(() => _query = value.trim());
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
  }
  void _clearSearch() {
    _searchController.clear();
    _updateSearch('');
  }
  void _selectPage(int page) {
    Navigator.of(context).pop(page);
  }
  Widget _searchField() {
    return SizedBox(
      height: 36,
      child: TextField(
        controller: _searchController,
        keyboardType: TextInputType.number,
        textInputAction: TextInputAction.go,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
        ],
        cursorColor: _teal,
        style: const TextStyle(
          fontSize: 12,
          color: _textDark,
        ),
        onChanged: _updateSearch,
        onSubmitted: (_) {
          final page = _searchedPage;
          if (page != null) {
            _selectPage(page);
          }
        },
        decoration: InputDecoration(
          hintText: 'Buscar página...',
          hintStyle: const TextStyle(
            color: _disabledGrey,
            fontSize: 12,
          ),
          filled: true,
          fillColor: const Color(0xFFF5F5F5),
          isDense: true,
          prefixIcon: const Icon(
            Icons.search_rounded,
            color: _teal,
            size: 18,
          ),
          prefixIconConstraints: const BoxConstraints(
            minWidth: 30,
            minHeight: 30,
          ),
          suffixIcon: _query.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Limpiar búsqueda',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 28,
                    minHeight: 28,
                  ),
                  icon: const Icon(
                    Icons.close_rounded,
                    color: _teal,
                    size: 16,
                  ),
                  onPressed: _clearSearch,
                ),
          suffixIconConstraints: const BoxConstraints(
            minWidth: 28,
            minHeight: 28,
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 8,
            vertical: 8,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(28),
            borderSide: const BorderSide(
              color: Color(0xFFBDBDBD),
            ),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(28),
            borderSide: const BorderSide(
              color: _teal,
              width: 1.5,
            ),
          ),
        ),
      ),
    );
  }

  Widget _pageItem(int page) {
    final selected = page == widget.currentPage;
    return Padding(
      padding: const EdgeInsets.only(
        bottom: 3,
        right: 4,
      ),
      child: Material(
        color: selected
            ? _lightTeal
            : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          hoverColor: _teal.withValues(alpha: 0.08),
          onTap: () => _selectPage(page),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 10,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Página ${page + 1}',
                    style: TextStyle(
                      fontSize: 13,
                      color: selected
                          ? const Color(0xFF2999AC)
                          : _textDark,
                      fontWeight: selected
                          ? FontWeight.w600
                          : FontWeight.normal,
                    ),
                  ),
                ),
                if (selected)
                  const Icon(
                    Icons.check_rounded,
                    color: _teal,
                    size: 17,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final screenWidth = media.size.width;
    final screenHeight = media.size.height;
    final count = _filteredCount;
    final menuWidth =
        180.0.clamp(0.0, screenWidth - 16).toDouble();
    final left = (widget.anchor.center.dx - menuWidth / 2)
        .clamp(8.0, screenWidth - menuWidth - 8)
        .toDouble();
    final availableAbove =
        (widget.anchor.top - media.padding.top - 14)
            .clamp(0.0, screenHeight)
            .toDouble();
    final searchHeight = _showSearch ? 44.0 : 0.0;
    final desiredListHeight = count == 0
        ? 42.0
        : (count * _itemHeight)
            .clamp(38.0, 190.0)
            .toDouble();
    final desiredHeight =
        desiredListHeight + searchHeight + 18;
    final visibleBottom =
        screenHeight - media.viewInsets.bottom;
    final menuHeight = desiredHeight
        .clamp(
          0.0,
          (visibleBottom - media.padding.top - 16)
              .clamp(0.0, screenHeight)
              .toDouble(),
        )
        .toDouble();
    final preferredTop = availableAbove >= menuHeight
        ? widget.anchor.top - menuHeight - 6
        : widget.anchor.bottom + 6;
    final top = preferredTop
        .clamp(
          media.padding.top + 8,
          (visibleBottom - menuHeight - 8)
              .clamp(
                media.padding.top + 8,
                screenHeight,
              )
              .toDouble(),
        )
        .toDouble();
    return Stack(
      children: [
        Positioned(
          left: left,
          top: top,
          width: menuWidth,
          height: menuHeight,
          child: Material(
            color: Colors.white,
            elevation: 8,
            shadowColor: const Color(0x33000000),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: const BorderSide(color: _teal),
            ),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                children: [
                  if (_showSearch) ...[
                    _searchField(),
                    const SizedBox(height: 8),
                  ],
                  Expanded(
                    child: count == 0
                        ? const Center(
                            child: Text(
                              'Página no encontrada',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 12,
                                color: _secondaryText,
                              ),
                            ),
                          )
                        : Scrollbar(
                            controller: _scrollController,
                            thumbVisibility: count > 5,
                            child: ListView.builder(
                              controller: _scrollController,
                              padding: EdgeInsets.zero,
                              itemExtent: _itemHeight,
                              itemCount: count,
                              itemBuilder: (context, index) {
                                final page = _query.isEmpty
                                    ? index
                                    : _searchedPage!;
                                return _pageItem(page);
                              },
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}