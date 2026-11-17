import 'package:cloud_firestore/cloud_firestore.dart';
class UserModel {
  final String idUser;
  final String authUid;
  final String nameUser;
  final String lastNameUser;
  final String userName;
  final String email;
  final String phoneNumber;
  final String roleUser;
  final bool statusUser;
  final bool mustChangePassword;
  final List<DocumentReference> idBranches;
  final List<String> branchIds;
  UserModel({
    required this.idUser,
    required this.authUid,
    required this.nameUser,
    required this.lastNameUser,
    required this.userName,
    this.email = '',
    required this.phoneNumber,
    required this.roleUser,
    required this.statusUser,
    this.mustChangePassword = false,
    required this.idBranches,
    required this.branchIds,
  });

  String get fullName => '$nameUser $lastNameUser'.trim();
  factory UserModel.fromDoc(DocumentSnapshot doc) {
    final data = doc.data();
    if (data == null || data is! Map<String, dynamic>) {
      throw StateError(
        'El documento ${doc.id} no contiene datos válidos.',
      );
    }
    final rawRefs = data['id_branches'];
    final rawIds = data['branch_ids'];
    final refs = rawRefs is List
        ? rawRefs.whereType<DocumentReference>().toList()
        : <DocumentReference>[];
    final ids = rawIds is List
        ? rawIds.whereType<String>().toList()
        : <String>[];
    return UserModel(
      idUser: doc.id,
      authUid: (data['authUid'] ?? '').toString(),
      nameUser: (data['name'] ?? '').toString(),
      lastNameUser: (data['lastName'] ?? '').toString(),
      userName: (data['userName'] ?? '').toString(),
      email: (data['email'] ?? '').toString(),
      phoneNumber: (
        data['phone_number'] ?? data['phone'] ?? ''
      ).toString(),
      roleUser: (data['role'] ?? '').toString(),
      statusUser: data['status'] == true,
      mustChangePassword:
          data['mustChangePassword'] == true,
      idBranches: refs,
      branchIds: ids.isNotEmpty
          ? ids
          : refs.map((ref) => ref.id).toList(),
    );
  }
}
