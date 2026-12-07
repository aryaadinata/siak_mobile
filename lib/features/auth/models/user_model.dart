class UserModel {
  final String id;
  final String? teacherId; // UUID resmi guru dari backend (t.teacher_id)
  final String? studentUuid; // UUID resmi siswa dari backend (s.student_id)
  final String name;
  final String identifier; // NIK / NISN / NIP / username
  final String role; // 'student' or 'teacher'
  final String? email;
  final String? nip;
  final String? nik;
  final String? nis;
  final String? nisn;
  final String? photo;
  final String? employmentStatus;
  final String? teacherType;
  final String? frontTitle;
  final String? backTitle;
  final String? className;
  final int? grade;
  final String? major;
  final List<String> allowedModules;
  final bool isHomeroom;
  final bool mustChangePassword;

  UserModel({
    required this.id,
    this.teacherId,
    this.studentUuid,
    required this.name,
    required this.identifier,
    required this.role,
    this.email,
    this.nip,
    this.nik,
    this.nis,
    this.nisn,
    this.photo,
    this.employmentStatus,
    this.teacherType,
    this.frontTitle,
    this.backTitle,
    this.className,
    this.grade,
    this.major,
    this.allowedModules = const ['siak'],
    this.isHomeroom = false,
    this.mustChangePassword = false,
  });

  factory UserModel.fromJson(Map<String, dynamic> json) {
    List<String> parseModules(dynamic mods) {
      if (mods is List) {
        return mods.map((e) => e.toString().toLowerCase()).toList();
      }
      return ['siak'];
    }

    return UserModel(
      id: json['id']?.toString() ?? '',
      teacherId: json['teacher_id']?.toString() ?? json['teacher_unique_id']?.toString(),
      studentUuid: json['student_uuid']?.toString() ?? json['student_unique_id']?.toString() ?? json['student_id']?.toString(),
      name: json['name']?.toString() ?? json['full_name']?.toString() ?? 'Pengguna',
      identifier: json['identifier']?.toString() ?? json['nisn']?.toString() ?? json['nip']?.toString() ?? json['username']?.toString() ?? '',
      role: (json['role'] ?? 'student').toString().toLowerCase(),
      email: json['email']?.toString(),
      nip: json['nip']?.toString(),
      nik: json['nik']?.toString(),
      nis: json['nis']?.toString() ?? json['studentId']?.toString(),
      nisn: json['nisn']?.toString(),
      photo: json['photo']?.toString(),
      employmentStatus: json['employment_status']?.toString(),
      teacherType: json['teacher_type']?.toString(),
      frontTitle: json['front_title']?.toString(),
      backTitle: json['back_title']?.toString(),
      className: json['class_name']?.toString() ?? json['class']?.toString() ?? json['kelas']?.toString(),
      grade: int.tryParse('${json['grade'] ?? ''}'),
      major: json['major']?.toString() ?? json['jurusan']?.toString(),
      allowedModules: parseModules(json['allowed_modules']),
      isHomeroom: json['is_homeroom'] == true || json['is_homeroom'] == 1,
      mustChangePassword: json['must_change_password'] == true || json['must_change_password'] == 1,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'teacher_id': teacherId,
      'teacher_unique_id': teacherId,
      'student_uuid': studentUuid,
      'student_unique_id': studentUuid,
      'name': name,
      'identifier': identifier,
      'role': role,
      'email': email,
      'nip': nip,
      'nik': nik,
      'nis': nis,
      'nisn': nisn,
      'photo': photo,
      'employment_status': employmentStatus,
      'teacher_type': teacherType,
      'front_title': frontTitle,
      'back_title': backTitle,
      'class_name': className,
      'class': className,
      'grade': grade,
      'major': major,
      'allowed_modules': allowedModules,
      'is_homeroom': isHomeroom,
      'must_change_password': mustChangePassword,
    };
  }

  bool get isStudent => role == 'student' || role == 'siswa';
  bool get isTeacher => role == 'teacher' || role == 'guru' || role == 'staff';
  bool get isCounselor => (teacherType ?? '').trim().toLowerCase() == 'guru_bk';

  bool hasModule(String module) {
    if (role == 'superadmin' || role == 'admin') return true;
    return allowedModules.contains(module.toLowerCase());
  }
}
