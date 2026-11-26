import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../../models/user_model.dart';
import '../../services/auth_service.dart';
import '../../services/user_services.dart';
import '../../widgets/app_header.dart';
import '../../widgets/new.dart';
import '../../widgets/search.dart';
import 'user_form_screen.dart';
import 'user_detail_screen.dart' as detail;
import '../branches/branch_screen.dart';
const _red = Color(0xFFF4512A);
const _borderGrey = Color(0xFFE0E0E0);
const _accent = Color(0xFF63B7C4);
const _blueStat = Color(0xFF1565C0);
const _fieldBg = Color(0xFFF8F8F8);
const _green = Color(0xFF1B7A2F);
const _textDark = Color(0xFF171717);
const _muted = Color(0xFF666666);
const _purple = Color(0xFF6A1B9A);
class _RoleStyle {
  final Color bg;
  final Color fg;
  final Color border;
  final Color accent;
  const _RoleStyle({
    required this.bg,
    required this.fg,
    required this.border,
    required this.accent,
  });
}
_RoleStyle _roleStyle(String role) {
  switch (role.toLowerCase()) {
    case 'administrador':
      return const _RoleStyle(
        bg: Color(0xFFE8F5E9),
        fg: Color(0xFF0F6B1F),
        border: Color(0xFF81C784),
        accent: Color(0xFF0F6B1F),
      );
    case 'supervisor':
      return const _RoleStyle(
        bg: Color(0xFFFFF3E0),
        fg: Color(0xFFE65100),
        border: Color(0xFFFFB74D),
        accent: Color(0xFFF57C00),
      );
    case 'empleado':
      return const _RoleStyle(
        bg: Color(0xFFE3F2FD),
        fg: Color(0xFF1565C0),
        border: Color(0xFF90CAF9),
        accent: Color(0xFF1E88E5),
      );
    default:
      return const _RoleStyle(
        bg: Color(0xFFF5F5F5),
        fg: Color(0xFF616161),
        border: Color(0xFFBDBDBD),
        accent: Color(0xFF9E9E9E),
      );
  }
}
class UsersScreen extends StatefulWidget {
  const UsersScreen({super.key, this.initialBranchId});
  final String? initialBranchId;
  @override
  State<UsersScreen> createState() => _UsersScreenState();
}
class _UsersScreenState extends State<UsersScreen> {
  static const int _pageSize = 5;
  final _service = UsersService();
  final _searchCtrl = TextEditingController();
  final FirebaseFirestore _db = FirebaseFirestore.instance;
  String _search = '';
  int _page = 0;
  String? _filter;

  String? _branchFilter;
  final GlobalKey _branchKey = GlobalKey();

  final Set<String> _updatingStatus = <String>{};
  bool get _puedeEditar {
    final rol = (Session.user?.roleUser ?? '').toLowerCase();
    return rol == 'administrador' || rol == 'supervisor';
  }
  @override
  void initState() {
    super.initState();
    _branchFilter = widget.initialBranchId;
  }
  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }
  String _iniciales(String nombre) {
    final partes = nombre
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (partes.isEmpty) return '?';
    if (partes.length == 1) {
      return partes.first.substring(0, 1).toUpperCase();
    }
    return (partes[0].substring(0, 1) + partes[1].substring(0, 1))
        .toUpperCase();
  }
  Widget _badge(String role) {
    final s = _roleStyle(role);
    return Text(
      role,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: s.fg,
      ),
    );
  }
  bool _esAdmin(UserModel u) =>
      u.roleUser.toLowerCase() == 'administrador';
  Widget _branchesButton(UserModel u) {
    final ids = u.idBranches.map((ref) => ref.id).toSet().toList();
    return SizedBox(
      width: 104,
      height: 56,
      child: OutlinedButton(
        onPressed: ids.isEmpty
            ? null
            : () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => BranchesScreen(initialBranchIds: ids),
                  ),
                );
              },
        style: OutlinedButton.styleFrom(
          padding: EdgeInsets.zero,
          foregroundColor: Colors.black,
          backgroundColor: _accent.withValues(alpha: 0.10),
          side: BorderSide(color: _accent.withValues(alpha: 0.35)),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              '${ids.length}',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            const Text('Sucursales', style: TextStyle(fontSize: 12)),
          ],
        ),
      ),
    );
  }
  void _openDialog(Widget child) {
    showDialog<void>(
      context: context,
      barrierColor: Colors.black54,
      builder: (ctx) {
        final size = MediaQuery.of(ctx).size;
        return Dialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 24,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            width: size.width > 948 ? 900 : size.width - 32,
            height: size.height * 0.88,
            child: child,
          ),
        );
      },
    );
  }
  void _openDetail(String id) => _openDialog(
        detail.UserDetailScreen(
          userId: id,
          isOwnProfile: false,
          canEdit: _puedeEditar,
        ),
      );
  void _openForm() => _openDialog(const UserFormScreen());
  Future<void> _setStatus(String id, bool value) async {
    if (!_puedeEditar || id.isEmpty || _updatingStatus.contains(id)) return;
    setState(() => _updatingStatus.add(id));
    try {
      await _db.collection('users').doc(id).update({'status': value});
    } catch (e) {
      debugPrint('Error al cambiar estado del usuario: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No se pudo cambiar el estado del usuario.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _updatingStatus.remove(id));
    }
  }
  Widget _titulo(bool compact) {
    return Column(
      children: [
        Text(
          'Usuarios',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: compact ? 26 : 32,
            fontWeight: FontWeight.w800,
            color: const Color(0xFF111111),
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'Consulta y administra los usuarios de tu negocio.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14, color: Color(0xFF555555)),
        ),
      ],
    );
  }
  Widget _searchField() {
    return Search(
      controller: _searchCtrl,
      hintText: 'Buscar por nombre o usuario...',
      primaryColor: _accent,
      backgroundColor: _fieldBg,
      borderColor: _borderGrey,
      height: 48,
      borderRadius: 28,
      fontSize: 15,
      hintFontSize: 14,
      onChanged: (value) {
        setState(() {
          _search = value.trim().toLowerCase();
          _page = 0;
        });
      },
    );
  }


Widget _branchDropdown(Map<String, String> branches) {
  final nombre = _branchFilter == null
      ? 'Sucursales'
      : branches[_branchFilter] ?? 'Sucursal';
  return LayoutBuilder(
    builder: (context, constraints) {
      final ancho = constraints.maxWidth;
      return SizedBox(
        height: 48,
        child: PopupMenuButton<String>(
          tooltip: '',
          padding: EdgeInsets.zero,
          offset: const Offset(0, 48),
          constraints: BoxConstraints(
            minWidth: ancho,
            maxWidth: ancho,
          ),
          color: Colors.white,
          elevation: 8,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: _accent, width: 1.5),
          ),
          onSelected: (value) {
            setState(() {
              _branchFilter = value == '__all__' ? null : value;
              _page = 0;
            });
          },
          itemBuilder: (context) {
            return [
              _branchOption('__all__', 'Todas'),
              ...branches.entries.map(
                (entry) => _branchOption(entry.key, entry.value),
              ),
            ];
          },
          child: Container(
            key: _branchKey,
            width: double.infinity,
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: _accent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _accent, width: 1.5),
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Text(
                    nombre,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Colors.black,
                    ),
                  ),
                ),
                const Align(
                  alignment: Alignment.centerRight,
                  child: Icon(
                    Icons.keyboard_arrow_down_rounded,
                    color: _accent,
                    size: 19,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}


PopupMenuItem<String> _branchOption(String id, String nombre) {
  final selected = id == '__all__'
      ? _branchFilter == null
      : _branchFilter == id;
  return PopupMenuItem<String>(
    value: id,
    child: Row(
      children: [
        Container(
          width: 30,
          height: 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: selected ? _accent : Colors.white,
            border: selected
                ? null
                : Border.all(
                    color: const Color(0xFFDADADA),
                    width: 2.5,
                  ),
          ),
          child: selected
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
            nombre,
            style: const TextStyle(fontSize: 14),
          ),
        ),
      ],
    ),
  );
}
  Widget _nuevoButton() {
    return SizedBox(
      height: 48,
      child: NuevoButton(onPressed: _openForm),
    );
  }
    Widget _barraBusquedaYRegistro() {
      return _searchField();
  }

  Widget _barraSucursalesYRegistro() {
  return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
    stream: _db.collection('branches').snapshots(),
    builder: (context, branchSnap) {
      final nombresSucursales = <String, String>{};
      if (branchSnap.hasData) {
        for (final doc in branchSnap.data!.docs) {
          final data = doc.data();
          final nombre = data['name_branch'] ??
              data['branch_name'] ??
              data['nameBranch'] ??
              data['name'] ??
              doc.id;
          nombresSucursales[doc.id] = nombre.toString();
        }
      }
      if (!_puedeEditar) {
        return _branchDropdown(nombresSucursales);
      }
      return Row(
        children: [
          Expanded(
            child: _branchDropdown(nombresSucursales),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _nuevoButton(),
          ),
        ],
      );
    },
  );
}
  Widget _pillSwitch({
    required bool active,
    required ValueChanged<bool> onChanged,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onChanged(!active),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeInOut,
        width: 52,
        height: 30,
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: active ? _green : _red,
          borderRadius: BorderRadius.circular(30),
        ),
        child: AnimatedAlign(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeInOut,
          alignment: active ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.16),
                  blurRadius: 3,
                  offset: const Offset(0, 1),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
  Widget _statusControl(String id, bool active) {
    final color = active ? _green : _red;
    final updating = _updatingStatus.contains(id);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          active ? Icons.check_circle_outline : Icons.cancel_outlined,
          size: 18,
          color: color,
        ),
        const SizedBox(width: 5),
        Text(
          active ? 'Activado' : 'Desactivado',
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: _textDark,
          ),
        ),
        const SizedBox(width: 8),
        IgnorePointer(
          ignoring: updating,
          child: Opacity(
            opacity: updating ? 0.5 : 1,
            child: _pillSwitch(
              active: active,
              onChanged: (value) => _setStatus(id, value),
            ),
          ),
        ),
      ],
    );
  }
  Widget _summaryCard({
    required String filtro,
    required Color color,
    required String label,
    required int value,
    required String note,
  }) {
    final selected = _filter == filtro;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () {
        setState(() {
          _filter = selected ? null : filtro;
          _page = 0;
        });
      },
      child: Container(
        height: 104,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? color : _borderGrey,
            width: selected ? 1.6 : 1,
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(13),
          child: Row(
            children: [
              Container(width: 4, color: color),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        label,
                        maxLines: 1,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: _textDark,
                        ),
                      ),
                      Text(
                        '$value',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 27,
                          fontWeight: FontWeight.w800,
                          color: color,
                        ),
                      ),
                      Text(
                        note,
                        maxLines: 1,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 10,
                          color: Colors.black45,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
  Widget _summaryCards(List<UserModel> all) {
    final total = all.length;
    final active = all.where((u) => u.statusUser).length;
    final admins = all
        .where((u) => u.roleUser.toLowerCase() == 'administrador')
        .length;
    final supervisors = all
        .where((u) => u.roleUser.toLowerCase() == 'supervisor')
        .length;
    final employees = all
        .where((u) => u.roleUser.toLowerCase() == 'empleado')
        .length;
    final cards = [
      _summaryCard(
        filtro: 'activos',
        color: _green,
        label: 'Usuarios activos',
        value: active,
        note: 'de $total usuarios',
      ),
      _summaryCard(
        filtro: 'inactivos',
        color: _red,
        label: 'Usuarios inactivos',
        value: total - active,
        note: 'de $total usuarios',
      ),
      _summaryCard(
        filtro: 'todos',
        color: _blueStat,
        label: 'Total de usuarios',
        value: total,
        note: 'registrados',
      ),
      _summaryCard(
        filtro: 'admins',
        color: const Color(0xFFE65100),
        label: 'Administradores',
        value: admins,
        note: 'con acceso total',
      ),
      _summaryCard(
        filtro: 'supervisores',
        color: _purple,
        label: 'Supervisores',
        value: supervisors,
        note: 'con acceso parcial',
      ),
      _summaryCard(
        filtro: 'empleados',
        color: _accent,
        label: 'Empleados',
        value: employees,
        note: 'acceso básico',
      ),
    ];
    Widget fila(List<Widget> items) {
      return Row(
        children: [
          for (int i = 0; i < items.length; i++) ...[
            if (i > 0) const SizedBox(width: 10),
            Expanded(child: items[i]),
          ],
        ],
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 760) {
          return fila(cards);
        }
        return Column(
          children: [
            fila(cards.sublist(0, 3)),
            const SizedBox(height: 10),
            fila(cards.sublist(3, 6)),
          ],
        );
      },
    );
  }
  Widget _avatarBox(String nombre) {
    return Container(
      width: 72,
      height: 72,
      decoration: BoxDecoration(
        color: _accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _borderGrey),
      ),
      alignment: Alignment.center,
      child: Text(
        _iniciales(nombre),
        style: const TextStyle(
          color: _accent,
          fontWeight: FontWeight.w800,
          fontSize: 24,
        ),
      ),
    );
  }
Widget _sucursalesUsuario(
  UserModel u,
  Map<String, String> nombresSucursales,
) {
  if (_esAdmin(u)) return const SizedBox.shrink();
  final nombres = u.idBranches
      .map((ref) => nombresSucursales[ref.id])
      .whereType<String>()
      .where((nombre) => nombre.trim().isNotEmpty)
      .toSet()
      .toList()
    ..sort();
  final texto = nombres.isEmpty
      ? 'Sin sucursal asignada'
      : nombres.join(', ');
  return SizedBox(
    width: 125,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'Sucursal',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14,
            color: _muted,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          texto,
          textAlign: TextAlign.center,
          softWrap: true,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: _textDark,
          ),
        ),
      ],
    ),
  );
}
  Widget _userCard(
  UserModel u,
  Map<String, String> nombresSucursales,
) {
    final active = u.statusUser;
    final info = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          u.fullName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: _textDark,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          u.userName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 13, color: _muted),
        ),
      ],
    );
    return _PressableCard(
      onTap: () => _openDetail(u.idUser),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(13),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 760;
            final barra = DecoratedBox(
              decoration: BoxDecoration(
                color: active ? _accent : _red,
                borderRadius: BorderRadius.circular(4),
              ),
            );
            if (wide) {
              return Stack(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(54, 12, 12, 12),
                      child: Row(
                        children: [
                          _avatarBox(u.fullName),
                          const SizedBox(width: 20),
                          Expanded(
                            flex: 3,
                            child: info,
                          ),
                          if (!_esAdmin(u)) ...[
                            SizedBox(
                              width: 125,
                              child: Transform.translate(
                                offset: const Offset(-25, 0),
                                child: _sucursalesUsuario(u, nombresSucursales),
                              ),
                            ),
                            const SizedBox(width: 8),
                            _branchesButton(u),
                          ],
                          const SizedBox(width: 12),
                          SizedBox(
                            width: 110,
                            child: Center(child: _badge(u.roleUser)),
                          ),
                          const SizedBox(width: 12),
                          SizedBox(
                            width: 160,
                            child: Center(
                              child: _puedeEditar
                                  ? _statusControl(u.idUser, active)
                                  : const SizedBox.shrink(),
                            ),
                          ),
                          const SizedBox(width: 12),
                          const Text(
                            'Ver detalles',
                            style: TextStyle(
                              color: _accent,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const Icon(
                            Icons.chevron_right_rounded,
                            color: _accent,
                            size: 22,
                          ),
                        ],
                      ),
                  ),
                  Positioned(
                    left: 26,
                    top: 24,
                    bottom: 24,
                    width: 4,
                    child: barra,
                  ),
                ],
              );
            }
            return Stack(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(30, 12, 12, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _avatarBox(u.fullName),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                info,
                                if (!_esAdmin(u)) ...[
                                  const SizedBox(height: 10),
                                  _branchesButton(u),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Text(
                                    'Ver detalles',
                                    style: TextStyle(
                                      color: _accent,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  const Icon(
                                    Icons.chevron_right_rounded,
                                    color: _accent,
                                    size: 22,
                                  ),
                                ],
                              ),
                              if (!_esAdmin(u)) ...[
                                const SizedBox(height: 10),
                                SizedBox(
                                  width: 125,
                                  child: _sucursalesUsuario(u, nombresSucursales),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          if (!_puedeEditar) {
                            return Align(
                              alignment: Alignment.centerLeft,
                              child: _badge(u.roleUser),
                            );
                          }
                          if (constraints.maxWidth < 320) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _badge(u.roleUser),
                                const SizedBox(height: 10),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: _statusControl(u.idUser, active),
                                ),
                              ],
                            );
                          }
                          return Row(
                            children: [
                              Expanded(child: _badge(u.roleUser)),
                              const SizedBox(width: 12),
                              _statusControl(u.idUser, active),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
                Positioned(
                  left: 12,
                  top: 12,
                  bottom: 12,
                  width: 4,
                  child: barra,
                ),
              ],
            );
          },
        ),
      ),
    );
  }
  Widget _pageButton(
    String label, {
    bool selected = false,
    VoidCallback? onTap,
  }) {
    final isArrow = label == '‹' || label == '›';
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: 36,
        height: 36,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? _accent.withValues(alpha: 0.12) : Colors.transparent,
          border: Border.all(
            color: selected
                ? _accent
                : isArrow
                    ? _borderGrey
                    : Colors.transparent,
            width: 1.5,
          ),
          borderRadius: BorderRadius.circular(12),
        ),
        child: isArrow
            ? Icon(
                label == '‹'
                    ? Icons.chevron_left_rounded
                    : Icons.chevron_right_rounded,
                size: 23,
                color: onTap == null ? Colors.black26 : Colors.black,
              )
            : Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                  color: Colors.black,
                ),
              ),
      ),
    );
  }
  Widget _pagination(int total, int totalPages, int start, int end) {
    final canPrev = _page > 0;
    final canNext = _page < totalPages - 1;
    const visible = 5;
    final maxStart = totalPages > visible ? totalPages - visible : 0;
    final first = (_page - 2).clamp(0, maxStart).toInt();
    final last = (first + visible) < totalPages
        ? first + visible
        : totalPages;
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 12,
      children: [
        Text(
          total == 0
              ? 'Mostrando 0 usuarios'
              : 'Mostrando ${start + 1} - $end de $total usuarios',
          style: const TextStyle(
            color: Color(0xFF8A8A8A),
            fontSize: 13,
          ),
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _pageButton(
              '‹',
              onTap: canPrev ? () => setState(() => _page--) : null,
            ),
            for (int i = first; i < last; i++) ...[
              const SizedBox(width: 5),
              _pageButton(
                '${i + 1}',
                selected: i == _page,
                onTap: () => setState(() => _page = i),
              ),
            ],
            const SizedBox(width: 5),
            _pageButton(
              '›',
              onTap: canNext ? () => setState(() => _page++) : null,
            ),
          ],
        ),
      ],
    );
  }
  Widget _emptyUsers() {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 60),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(height: 12),
            Text(
              'No se encontraron usuarios',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: _muted,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
            SizedBox(height: 5),
            Text(
              'Prueba con otra búsqueda o cambia el filtro.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.black45, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
  @override
  Widget build(BuildContext context) {
    final isMobile = MediaQuery.of(context).size.width < 600;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppHeader(currentRoute: '/usuarios'),
      drawer: AppDrawer(currentRoute: '/usuarios'),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1100),
            child: StreamBuilder<List<UserModel>>(
              stream: _service.getUsers(),
              builder: (context, snap) {
                if (snap.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'No se pudieron cargar los usuarios.\n${snap.error}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: _red),
                      ),
                    ),
                  );
                }
                if (!snap.hasData) {
                  return const Center(
                    child: CircularProgressIndicator(color: _accent),
                  );
                }
                final todos = snap.data!;
                final all = _branchFilter == null
                    ? todos
                    : todos.where((u) {
                        return u.branchIds.contains(_branchFilter);
                      }).toList();
                final users = all.where((u) {
                  final matches =
                      u.fullName.toLowerCase().contains(_search) ||
                      u.userName.toLowerCase().contains(_search);
                  if (!matches) return false;
                  if (_filter == 'activos' && !u.statusUser) return false;
                  if (_filter == 'inactivos' && u.statusUser) return false;
                  if (_filter == 'admins' &&
                      u.roleUser.toLowerCase() != 'administrador') {
                    return false;
                  }
                  if (_filter == 'supervisores' &&
                      u.roleUser.toLowerCase() != 'supervisor') {
                    return false;
                  }
                  if (_filter == 'empleados' &&
                      u.roleUser.toLowerCase() != 'empleado') {
                    return false;
                  }
                  return true;
                }).toList()
                  ..sort(
                    (a, b) => a.fullName
                        .toLowerCase()
                        .compareTo(b.fullName.toLowerCase()),
                  );
                final total = users.length;
                final totalPages = total == 0 ? 1 : (total / _pageSize).ceil();
                if (_page >= totalPages) _page = totalPages - 1;
                final start = _page * _pageSize;
                final end = start + _pageSize > total
                    ? total
                    : start + _pageSize;
                final pageUsers = users.sublist(start, end);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: ListView(
                        padding: EdgeInsets.fromLTRB(
                          isMobile ? 12 : 24,
                          20,
                          isMobile ? 12 : 24,
                          12,
                        ),
                        children: [
                          _titulo(isMobile),
                          const SizedBox(height: 22),
                          _barraBusquedaYRegistro(),
                          const SizedBox(height: 10),
                          _barraSucursalesYRegistro(),
                          const SizedBox(height: 18),
                          _summaryCards(all),
                          const SizedBox(height: 18),
                          if (pageUsers.isEmpty)
                            _emptyUsers()
                          else
                            StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                              stream: _db.collection('branches').snapshots(),
                              builder: (context, branchSnap) {
                                final nombresSucursales = <String, String>{};
                                if (branchSnap.hasData) {
                                  for (final doc in branchSnap.data!.docs) {
                                    final data = doc.data();
                                    final nombre = data['name_branch'] ??
                                        data['branch_name'] ??
                                        data['nameBranch'] ??
                                        data['name'] ??
                                        doc.id;
                                    nombresSucursales[doc.id] = nombre.toString();
                                  }
                                }
                                return Column(
                                  children: pageUsers
                                      .map((u) => _userCard(u, nombresSucursales))
                                      .toList(),
                                );
                              },
                            ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        isMobile ? 12 : 24,
                        8,
                        isMobile ? 12 : 24,
                        14,
                      ),
                      child: _pagination(
                        total,
                        totalPages,
                        start,
                        end,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
class _PressableCard extends StatefulWidget {
  const _PressableCard({
    required this.onTap,
    required this.child,
  });
  final VoidCallback onTap;
  final Widget child;
  @override
  State<_PressableCard> createState() => _PressableCardState();
}
class _PressableCardState extends State<_PressableCard> {
  bool _pressed = false;
  void _set(bool value) {
    if (_pressed != value) {
      setState(() => _pressed = value);
    }
  }
  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 80),
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: _pressed ? _accent : _borderGrey,
              width: _pressed ? 1.5 : 1,
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x0F000000),
                blurRadius: 6,
                offset: Offset(0, 2),
              ),
            ],
          ),
          child: widget.child,
        ),
      ),
    );
  }
}
